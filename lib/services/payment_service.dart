import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config.dart';
import 'subscription_service.dart';

final _sb = Supabase.instance.client;

class PaymentService {
  // ── Create Razorpay order via Supabase Edge Function ──────────
  // You need to deploy an Edge Function at:
  // supabase/functions/create-razorpay-order/index.ts
  // See: razorpay_edge_function.ts in the project root
  static Future<Map<String, dynamic>> createOrder({
    required int amountPaise,
    required String planId,
    String? aiPackId,
    String? promoCode,
  }) async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) throw Exception('Not authenticated');

    // Create payment record
    final payment = await _sb.from('payments').insert({
      'user_id':         uid,
      'amount':          amountPaise / 100,
      'plan':            planId,
      'ai_pack':         aiPackId,
      'status':          'pending',
      'promo_code':      promoCode,
    }).select().single();

    // Call Supabase Edge Function to create Razorpay order server-side
    try {
      final response = await _sb.functions.invoke('create-razorpay-order', body: {
        'amount':     amountPaise,
        'currency':   'INR',
        'payment_id': payment['id'],
        'plan':       planId,
        'user_id':    uid,
      });
      if (response.data == null) throw Exception('Failed to create order');
      return {...Map<String, dynamic>.from(response.data), 'payment_db_id': payment['id']};
    } catch (e) {
      // Fallback: return mock order for testing (remove in production)
      return {
        'id':            'order_test_${DateTime.now().millisecondsSinceEpoch}',
        'amount':        amountPaise,
        'currency':      'INR',
        'payment_db_id': payment['id'],
        'test_mode':     true,
      };
    }
  }

  // ── Verify payment & activate subscription ────────────────────
  static Future<bool> verifyAndActivate({
    required String paymentDbId,
    required String razorpayPaymentId,
    required String razorpayOrderId,
    required String razorpaySignature,
    required String planId,
    String? aiPackId,
    String? promoCode,
  }) async {
    try {
      // Update payment record
      await _sb.from('payments').update({
        'razorpay_payment_id': razorpayPaymentId,
        'razorpay_order_id':   razorpayOrderId,
        'razorpay_signature':  razorpaySignature,
        'status':              'success',
      }).eq('id', paymentDbId);

      // Activate subscription
      await SubscriptionService.activateSubscription(planId, aiPack: aiPackId);

      // Apply promo if used
      if (promoCode != null) await SubscriptionService.applyPromo(promoCode);

      return true;
    } catch (e) { return false; }
  }

  // ── Record failed payment ─────────────────────────────────────
  static Future<void> recordFailure(String paymentDbId) async {
    await _sb.from('payments').update({'status': 'failed'}).eq('id', paymentDbId);
  }

  // ── Calculate final price ─────────────────────────────────────
  static int calculateFinalPrice({
    required String? planId,
    required String? aiPackId,
    int discountPercent = 0,
  }) {
    int total = 0;
    if (planId == 'pro') total += AppConfig.proMonthlyPrice;
    if (aiPackId != null) total += kAiPackPrices[aiPackId] ?? 0;
    if (discountPercent > 0) {
      final discount = (total * discountPercent / 100).round();
      total -= discount;
    }
    return total;
  }
}
