import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config.dart';

final _sb = Supabase.instance.client;

// ── User profile model
class UserProfile {
  final String id, email, plan, subscriptionStatus, role, drugLicenseStatus;
  final String? pharmacyName, ownerName, drugLicenseNumber, drugLicenseImage;
  final DateTime? subscriptionEnd;
  final int invoiceCountMonth;

  UserProfile({
    required this.id, required this.email, required this.plan,
    required this.subscriptionStatus, required this.role,
    required this.drugLicenseStatus, required this.invoiceCountMonth,
    this.pharmacyName, this.ownerName, this.drugLicenseNumber,
    this.drugLicenseImage, this.subscriptionEnd,
  });

  factory UserProfile.fromMap(Map<String, dynamic> m) => UserProfile(
    id:                m['id']?.toString() ?? '',
    email:             m['email']?.toString() ?? '',
    plan:              m['plan']?.toString() ?? 'free',
    subscriptionStatus:m['subscription_status']?.toString() ?? 'inactive',
    role:              m['role']?.toString() ?? 'user',
    drugLicenseStatus: m['drug_license_status']?.toString() ?? 'pending',
    pharmacyName:      m['pharmacy_name']?.toString(),
    ownerName:         m['owner_name']?.toString(),
    drugLicenseNumber: m['drug_license_number']?.toString(),
    drugLicenseImage:  m['drug_license_image']?.toString(),
    invoiceCountMonth: (m['invoice_count_month'] as num?)?.toInt() ?? 0,
    subscriptionEnd:   m['subscription_end'] != null
        ? DateTime.tryParse(m['subscription_end'].toString()) : null,
  );

  bool get isExempt   => email.toLowerCase() == AppConfig.exemptEmail.toLowerCase();
  bool get isPro      => plan == 'pro' || plan == 'unlimited' || isExempt;
  bool get isUnlimited => plan == 'unlimited' || isExempt;
  bool get isActive   => subscriptionStatus == 'active' || isExempt;
  bool get needsLicense => drugLicenseStatus == 'pending' && !isExempt
      && (drugLicenseNumber == null || drugLicenseNumber!.isEmpty);
  bool get licenseVerified => drugLicenseStatus == 'verified' || isExempt;
}

// ── AI Credits model
class AiCredits {
  final int total, used;
  final DateTime? expiry;
  final String? packName;
  AiCredits({required this.total, required this.used, this.expiry, this.packName});
  int get remaining => (total - used).clamp(0, total);
  factory AiCredits.fromMap(Map<String, dynamic> m) => AiCredits(
    total:    (m['total_credits'] as num?)?.toInt() ?? 0,
    used:     (m['used_credits']  as num?)?.toInt() ?? 0,
    packName: m['pack_name']?.toString(),
    expiry:   m['expiry_date'] != null ? DateTime.tryParse(m['expiry_date'].toString()) : null,
  );
}

class SubscriptionService {
  // ── Get user profile ──────────────────────────────────────────
  static Future<UserProfile?> getProfile() async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return null;
    try {
      final data = await _sb.from('user_profiles').select().eq('id', uid).maybeSingle();
      if (data == null) {
        // Profile missing — auto-create it (handles race condition on first login)
        final email = _sb.auth.currentUser?.email ?? '';
        final isExempt = email.toLowerCase() == AppConfig.exemptEmail.toLowerCase();
        await _sb.from('user_profiles').upsert({
          'id':                 uid,
          'email':              email,
          'plan':               isExempt ? 'unlimited' : 'free',
          'subscription_status': isExempt ? 'active' : 'inactive',
          'drug_license_status': isExempt ? 'exempt' : 'pending',
          'invoice_count_month': 0,
        });
        return getProfile();
      }
      return UserProfile.fromMap(Map<String, dynamic>.from(data));
    } catch (_) { return null; }
  }

  // ── Update profile ────────────────────────────────────────────
  static Future<void> updateProfile(Map<String, dynamic> data) async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return;
    await _sb.from('user_profiles').upsert({
      'id': uid, ...data, 'updated_at': DateTime.now().toIso8601String()
    });
  }

  // ── Upload drug license image ─────────────────────────────────
  static Future<String> uploadLicenseImage(Uint8List bytes, String filename) async {
    final uid  = _sb.auth.currentUser?.id ?? 'unknown';
    final path = 'licenses/$uid/$filename';
    await _sb.storage.from('drug_licenses').uploadBinary(
      path, bytes,
      fileOptions: const FileOptions(upsert: true));
    return _sb.storage.from('drug_licenses').getPublicUrl(path);
  }

  // ── Check invoice limit (free = 10/month) ────────────────────
  static Future<bool> canCreateInvoice() async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return false;
    try {
      final result = await _sb.rpc('check_invoice_limit', params: {'p_user_id': uid});
      return result == true;
    } catch (_) {
      // Fallback: check locally
      final p = await getProfile();
      if (p == null) return false;
      if (p.isPro) return true;
      // Reset if new month
      return p.invoiceCountMonth < AppConfig.freePlanInvoiceLimit;
    }
  }

  // ── Increment invoice count (fixed — no broken RPC) ──────────
  static Future<void> incrementInvoiceCount() async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return;
    try {
      // Direct read-increment-write — reliable
      final row = await _sb.from('user_profiles')
          .select('invoice_count_month, invoice_reset_date')
          .eq('id', uid)
          .single();
      final count = (row['invoice_count_month'] as num?)?.toInt() ?? 0;
      final resetDate = row['invoice_reset_date']?.toString() ?? '';
      final now = DateTime.now();
      final thisMonth = '${now.year}-${now.month.toString().padLeft(2,'0')}-01';
      if (resetDate.compareTo(thisMonth) < 0) {
        // New month — reset
        await _sb.from('user_profiles').update({
          'invoice_count_month': 1,
          'invoice_reset_date':  thisMonth,
        }).eq('id', uid);
      } else {
        await _sb.from('user_profiles').update({
          'invoice_count_month': count + 1,
        }).eq('id', uid);
      }
    } catch (_) {}
  }

  // ── Get AI credits ────────────────────────────────────────────
  static Future<List<AiCredits>> getAiCredits() async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return [];
    try {
      final data = await _sb.from('ai_credits')
          .select()
          .eq('user_id', uid)
          .gt('expiry_date', DateTime.now().toIso8601String())
          .order('expiry_date', ascending: true);
      return (data as List).map((e) => AiCredits.fromMap(Map<String,dynamic>.from(e))).toList();
    } catch (_) { return []; }
  }

  static Future<int> getTotalRemainingCredits() async {
    final profile = await getProfile();
    if (profile?.isUnlimited == true) return 999999;
    final packs = await getAiCredits();
    return packs.fold<int>(0, (s, p) => s + p.remaining);
  }

  // ── Check & deduct AI credit (calls server function) ─────────
  static Future<String> deductAiCredit(String imageHash) async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return 'not_authenticated';
    final profile = await getProfile();
    if (profile?.isUnlimited == true) return 'ok';
    try {
      final result = await _sb.rpc('deduct_ai_credit',
          params: {'p_user_id': uid, 'p_image_hash': imageHash});
      return result?.toString() ?? 'error';
    } catch (e) { return 'error: $e'; }
  }

  // ── Log AI usage ──────────────────────────────────────────────
  static Future<void> logAiUsage({
    required String imageHash, required String status, String? invoiceId}) async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return;
    try {
      await _sb.from('ai_usage_log').insert({
        'user_id':      uid,
        'invoice_id':   invoiceId,
        'image_hash':   imageHash,
        'status':       status,
        'credits_used': status == 'success' ? 1 : 0,
      });
    } catch (_) {}
  }

  // ── Validate promo code ───────────────────────────────────────
  static Future<PromoResult> validatePromo(String code, String planId) async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return PromoResult.error('Not authenticated');
    final cleanCode = code.trim().toUpperCase();
    if (cleanCode.isEmpty) return PromoResult.error('Enter a promo code');

    try {
      // Check if already used by this user
      final used = await _sb.from('promo_usage')
          .select('id')
          .eq('user_id', uid)
          .eq('promo_code', cleanCode);
      if ((used as List).isNotEmpty) {
        return PromoResult.error('You have already used this promo code');
      }

      // Get promo details
      final promos = await _sb.from('promo_codes')
          .select()
          .eq('code', cleanCode)
          .eq('active', true)
          .limit(1);
      if ((promos as List).isEmpty) return PromoResult.error('Invalid promo code');

      final promo  = Map<String, dynamic>.from(promos.first);
      final expiry = promo['expiry_date'] != null
          ? DateTime.tryParse(promo['expiry_date'].toString()) : null;
      if (expiry != null && expiry.isBefore(DateTime.now())) {
        return PromoResult.error('Promo code has expired');
      }

      final maxUsage = (promo['max_usage'] as num?)?.toInt() ?? 1;
      final curUsage = (promo['current_usage'] as num?)?.toInt() ?? 0;
      if (curUsage >= maxUsage) {
        return PromoResult.error('Promo code has reached its usage limit');
      }

      final planType = promo['plan_type']?.toString();
      if (planType != null && planType.isNotEmpty &&
          planType != planId && planId != 'ai_pack') {
        return PromoResult.error('This code is not valid for the selected plan');
      }

      return PromoResult.valid(
        code: cleanCode,
        discountPercent: (promo['discount_percent'] as num?)?.toInt() ?? 0,
      );
    } catch (e) { return PromoResult.error('Could not verify promo code'); }
  }

  // ── Apply promo (record usage + increment counter) ────────────
  static Future<void> applyPromo(String code) async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return;
    final cleanCode = code.trim().toUpperCase();
    try {
      await _sb.from('promo_usage').insert({
        'user_id': uid, 'promo_code': cleanCode});
      // Increment usage counter
      final rows = await _sb.from('promo_codes')
          .select('current_usage').eq('code', cleanCode).limit(1);
      if ((rows as List).isNotEmpty) {
        final cur = (rows.first['current_usage'] as num?)?.toInt() ?? 0;
        await _sb.from('promo_codes')
            .update({'current_usage': cur + 1}).eq('code', cleanCode);
      }
    } catch (_) {}
  }

  // ── Activate subscription after payment ───────────────────────
  static Future<void> activateSubscription(String planType, {String? aiPack}) async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return;
    final now = DateTime.now();
    final end = DateTime(now.year, now.month + 1, now.day);

    await _sb.from('user_profiles').update({
      'plan':                planType,
      'subscription_status': 'active',
      'subscription_end':    end.toIso8601String(),
    }).eq('id', uid);

    await _sb.from('subscriptions').insert({
      'user_id':   uid, 'plan_type': planType,
      'start_date': now.toIso8601String(), 'end_date': end.toIso8601String(),
      'status':    'active',
    });

    if (planType == 'pro') {
      await _sb.from('ai_credits').insert({
        'user_id':       uid,
        'total_credits': AppConfig.proAiCreditsPerMonth,
        'used_credits':  0,
        'expiry_date':   end.toIso8601String(),
        'pack_name':     'Pro Monthly',
      });
    }

    if (aiPack != null) {
      final credits = {'starter':150,'growth':400,'power':800,'pro_ai':1500}[aiPack] ?? 0;
      final packName = {'starter':'Starter','growth':'Growth','power':'Power','pro_ai':'Pro AI'}[aiPack];
      await _sb.from('ai_credits').insert({
        'user_id':       uid,
        'total_credits': credits,
        'used_credits':  0,
        'expiry_date':   end.toIso8601String(),
        'pack_name':     packName,
      });
    }
  }

  // ── Resolve medicine alias ────────────────────────────────────
  static Future<String> resolveAlias(String name) async {
    final clean = name.trim().toUpperCase();
    try {
      final result = await _sb.from('medicine_alias')
          .select('canonical_name')
          .eq('alias_name', clean)
          .maybeSingle();
      return result?['canonical_name']?.toString() ?? name;
    } catch (_) { return name; }
  }

  // ── Check feature access ──────────────────────────────────────
  static Future<bool> canAccess(AppFeature feature) async {
    final profile = await getProfile();
    if (profile == null) return false;
    if (profile.isExempt) return true;
    switch (feature) {
      case AppFeature.stock:
      case AppFeature.expiry:
        return true;
      case AppFeature.invoice:
        return await canCreateInvoice();
      case AppFeature.creditLedger:
      case AppFeature.purchaseLedger:
      case AppFeature.reports:
      case AppFeature.aiScan:
        return profile.isPro && profile.isActive;
    }
  }
}

enum AppFeature { stock, expiry, invoice, creditLedger, purchaseLedger, reports, aiScan }

class PromoResult {
  final bool valid;
  final String? code, errorMessage;
  final int discountPercent;
  PromoResult._({required this.valid, this.code, this.errorMessage, this.discountPercent = 0});
  factory PromoResult.valid({required String code, required int discountPercent}) =>
      PromoResult._(valid: true, code: code, discountPercent: discountPercent);
  factory PromoResult.error(String msg) =>
      PromoResult._(valid: false, errorMessage: msg);
}
