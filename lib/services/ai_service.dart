import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config.dart';
import 'subscription_service.dart';

final _sb = Supabase.instance.client;

class AiExtractedMedicine {
  final String name, canonicalName, batch, expiry, gst, category;
  final int qty;
  final double mrp, cost;
  AiExtractedMedicine({
    required this.name, required this.canonicalName,
    required this.batch, required this.expiry,
    required this.gst, required this.category,
    required this.qty, required this.mrp, required this.cost,
  });
}

class AiExtractionResult {
  final bool success;
  final List<AiExtractedMedicine> medicines;
  final String? error, imageHash;
  final String status; // ok, no_credits, rate_limited, duplicate, error
  AiExtractionResult({
    required this.success, required this.medicines,
    required this.status, this.error, this.imageHash,
  });
}

class AiService {
  // ── Compute image hash (for duplicate detection) ──────────────
  static String computeHash(Uint8List bytes) {
    return sha256.convert(bytes).toString();
  }

  // ── Main extraction entry point ───────────────────────────────
  static Future<AiExtractionResult> extractFromImage(Uint8List imageBytes) async {
    final imageHash = computeHash(imageBytes);

    // 1. Server-side credit check & deduction (atomic in Postgres)
    final creditResult = await SubscriptionService.deductAiCredit(imageHash);

    if (creditResult != 'ok') {
      await SubscriptionService.logAiUsage(imageHash: imageHash, status: creditResult);
      return AiExtractionResult(
        success: false, medicines: [], status: creditResult,
        imageHash: imageHash,
        error: switch (creditResult) {
          'no_credits'   => 'No AI credits remaining. Purchase a pack to continue.',
          'rate_limited' => 'Rate limit reached (20/hour). Please wait before trying again.',
          'duplicate'    => 'This invoice has already been processed.',
          _ => 'Credit check failed: $creditResult',
        },
      );
    }

    // 2. Call Gemini Vision API
    try {
      final b64 = base64Encode(imageBytes);
      final response = await http.post(
        Uri.parse('${AppConfig.geminiApiUrl}?key=${AppConfig.geminiApiKey}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'contents': [{
            'parts': [
              {'text': _buildPrompt()},
              {'inline_data': {'mime_type': 'image/jpeg', 'data': b64}},
            ]
          }],
          'generationConfig': {'temperature': 0.1, 'maxOutputTokens': 2048},
        }),
      );

      if (response.statusCode != 200) {
        await SubscriptionService.logAiUsage(imageHash: imageHash, status: 'failed');
        // Refund credit on failure
        await _refundCredit();
        return AiExtractionResult(
          success: false, medicines: [], status: 'failed',
          error: 'Gemini API error: ${response.statusCode}', imageHash: imageHash);
      }

      final json = jsonDecode(response.body);
      final text = json['candidates'][0]['content']['parts'][0]['text'] as String;

      // 3. Parse & alias-resolve medicines
      final medicines = await _parseAndResolve(text);

      if (medicines.isEmpty) {
        await SubscriptionService.logAiUsage(imageHash: imageHash, status: 'failed');
        await _refundCredit();
        return AiExtractionResult(
          success: false, medicines: [], status: 'failed',
          error: 'Could not extract medicine data from image', imageHash: imageHash);
      }

      // 4. Log success (credit already deducted)
      await SubscriptionService.logAiUsage(imageHash: imageHash, status: 'success');

      return AiExtractionResult(
        success: true, medicines: medicines,
        status: 'ok', imageHash: imageHash);

    } catch (e) {
      await SubscriptionService.logAiUsage(imageHash: imageHash, status: 'failed');
      await _refundCredit();
      return AiExtractionResult(
        success: false, medicines: [], status: 'error',
        error: 'Extraction failed: $e', imageHash: imageHash);
    }
  }

  // ── Refund credit if extraction failed ───────────────────────
  static Future<void> _refundCredit() async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return;
    // Find latest credit pack and decrement used_credits
    try {
      final pack = await _sb.from('ai_credits')
          .select()
          .eq('user_id', uid)
          .gt('expiry_date', DateTime.now().toIso8601String())
          .order('expiry_date')
          .limit(1)
          .maybeSingle();
      if (pack != null && (pack['used_credits'] as num) > 0) {
        await _sb.from('ai_credits').update({
          'used_credits': (pack['used_credits'] as num).toInt() - 1
        }).eq('id', pack['id']);
      }
    } catch (_) {}
  }

  // ── Gemini prompt ─────────────────────────────────────────────
  static String _buildPrompt() => '''
You are a pharmacy invoice OCR assistant. Extract all medicines from this invoice image.

Return ONLY valid JSON array, no markdown, no explanation:
[
  {
    "name": "medicine name exactly as printed",
    "batch": "batch number",
    "expiry": "MMM YYYY format e.g. Nov 2026",
    "qty": number of strips/units,
    "mrp": price per strip as number,
    "cost": purchase price per strip as number (if visible, else 0),
    "gst": "5%" or "12%" or "18%",
    "category": "Tablet" or "Capsule" or "Syrup" or "Injection" or "Other"
  }
]

Rules:
- Extract every line item from the invoice
- If expiry is MM/YY format, convert to MMM YYYY
- If cost not visible, set to 80% of MRP
- Return empty array [] if no medicines found
- Never include markdown code blocks
''';

  // ── Parse Gemini response & resolve aliases ───────────────────
  static Future<List<AiExtractedMedicine>> _parseAndResolve(String text) async {
    try {
      // Strip any markdown if present
      final clean = text.replaceAll('```json', '').replaceAll('```', '').trim();
      final list = jsonDecode(clean) as List;

      final result = <AiExtractedMedicine>[];
      for (final item in list) {
        final rawName = (item['name'] ?? '').toString().trim();
        if (rawName.isEmpty) continue;

        // Alias lookup — resolve to canonical name
        final canonicalName = await SubscriptionService.resolveAlias(rawName);

        result.add(AiExtractedMedicine(
          name:          rawName,
          canonicalName: canonicalName,
          batch:         item['batch']?.toString() ?? '',
          expiry:        item['expiry']?.toString() ?? '',
          gst:           item['gst']?.toString() ?? '5%',
          category:      item['category']?.toString() ?? 'Tablet',
          qty:           (item['qty'] as num?)?.toInt() ?? 1,
          mrp:           (item['mrp'] as num?)?.toDouble() ?? 0,
          cost:          (item['cost'] as num?)?.toDouble() ?? 0,
        ));
      }
      return result;
    } catch (_) { return []; }
  }
}
