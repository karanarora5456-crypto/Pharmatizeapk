// Supabase Edge Function — razorpay-webhook
// Add this URL in Razorpay Dashboard → Webhooks
// URL: https://wxynircevictuhauxceo.supabase.co/functions/v1/razorpay-webhook

import { serve }         from 'https://deno.land/std@0.168.0/http/server.ts';
import { createClient }  from 'https://esm.sh/@supabase/supabase-js@2';
import { hmac }          from 'https://deno.land/x/hmac@v2.0.1/mod.ts';

const WEBHOOK_SECRET = Deno.env.get('RAZORPAY_WEBHOOK_SECRET') ?? '';
const SUPABASE_URL   = Deno.env.get('SUPABASE_URL') ?? '';
const SUPABASE_KEY   = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';

serve(async (req) => {
  const body      = await req.text();
  const signature = req.headers.get('x-razorpay-signature') ?? '';

  // Verify webhook signature
  const expected = await hmac('sha256', WEBHOOK_SECRET, body, 'utf8', 'hex');
  if (expected !== signature) {
    return new Response('Invalid signature', { status: 401 });
  }

  const event   = JSON.parse(body);
  const supabase = createClient(SUPABASE_URL, SUPABASE_KEY);

  if (event.event === 'payment.captured') {
    const payment   = event.payload.payment.entity;
    const paymentId = payment.id;
    const orderId   = payment.order_id;
    const notes     = payment.notes ?? {};

    // Update payment status
    await supabase.from('payments')
      .update({ status: 'success', razorpay_payment_id: paymentId })
      .eq('razorpay_order_id', orderId);

    // Activate subscription
    const userId = notes.user_id;
    const plan   = notes.plan ?? 'pro';
    if (userId) {
      const end = new Date();
      end.setMonth(end.getMonth() + 1);
      await supabase.from('user_profiles')
        .update({ plan, subscription_status: 'active', subscription_end: end.toISOString() })
        .eq('id', userId);
    }
  }

  if (event.event === 'payment.failed') {
    const payment = event.payload.payment.entity;
    await supabase.from('payments')
      .update({ status: 'failed' })
      .eq('razorpay_order_id', payment.order_id);
  }

  return new Response('ok', { status: 200 });
});
