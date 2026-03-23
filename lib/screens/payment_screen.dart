import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../config.dart';
import '../services/subscription_service.dart';
import '../services/payment_service.dart';
import '../theme/t.dart';

const _green   = Color(0xFF5B9E6E);
const _greenL  = Color(0xFFEDF7F0);
const _purple  = Color(0xFF7C5CBF);
const _purpleL = Color(0xFFF0EBFF);
const _amber   = Color(0xFFF59E0B);
const _amberL  = Color(0xFFFFFBEB);
const _bg      = Color(0xFFF8FAFB);
const _text1   = Color(0xFF1a2e24);
const _text2   = Color(0xFF64748b);
const _border  = Color(0xFFE2E8F0);
const _card    = Colors.white;

class PaymentScreen extends StatefulWidget {
  final String? initialPlan;
  final String? initialAiPack;
  const PaymentScreen({super.key, this.initialPlan, this.initialAiPack});

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  String? _selectedPlan;
  String? _selectedPack;
  final _promoCtrl = TextEditingController();
  PromoResult? _promoResult;
  bool _validatingPromo = false;
  bool _paying = false;

  int get _planPrice  => _selectedPlan == 'pro' ? AppConfig.proMonthlyPrice : 0;
  int get _packPrice  => _selectedPack != null ? (kAiPackPrices[_selectedPack] ?? 0) : 0;
  int get _subtotal   => _planPrice + _packPrice;
  int get _discount   => _promoResult?.valid == true
      ? (_subtotal * (_promoResult!.discountPercent) / 100).round() : 0;
  int get _total      => _subtotal - _discount;

  @override
  void initState() {
    super.initState();
    _selectedPlan = widget.initialPlan;
    _selectedPack = widget.initialAiPack;
  }

  Future<void> _validatePromo() async {
    final code = _promoCtrl.text.trim();
    if (code.isEmpty) return;
    setState(() { _validatingPromo = true; _promoResult = null; });
    final result = await SubscriptionService.validatePromo(
        code, _selectedPlan ?? 'ai_pack');
    setState(() { _promoResult = result; _validatingPromo = false; });
  }

  Future<void> _pay() async {
    if (_total == 0 && _selectedPlan == null && _selectedPack == null) {
      _snack('Select a plan or AI pack first', error: true); return;
    }
    if (_total == 0 && _selectedPlan == 'free') { _snack('Free plan is already active!'); return; }

    setState(() => _paying = true);
    try {
      final order = await PaymentService.createOrder(
        amountPaise: _total * 100,
        planId:      _selectedPlan ?? 'ai_pack',
        aiPackId:    _selectedPack,
        promoCode:   _promoResult?.valid == true ? _promoResult!.code : null,
      );

      // In production: launch Razorpay SDK here
      // For now: show payment dialog
      await _showRazorpayDialog(order);
    } catch (e) {
      _snack('Payment failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  Future<void> _showRazorpayDialog(Map<String, dynamic> order) async {
    // In production, use razorpay_flutter plugin to open checkout
    // razorpay.open({'key': AppConfig.razorpayKeyId, 'amount': order['amount'], ...})
    // For demo: simulate payment
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RazorpaySimulator(
        orderId:     order['id'],
        amount:      _total.toString(),
        planId:      _selectedPlan ?? 'ai_pack',
        aiPackId:    _selectedPack,
        promoCode:   _promoResult?.valid == true ? _promoResult!.code : null,
        paymentDbId: order['payment_db_id'],
        onSuccess:   () => _onPaymentSuccess(order),
        onFailure:   () => _snack('Payment cancelled', error: true),
      ),
    );
  }

  Future<void> _onPaymentSuccess(Map<String, dynamic> order) async {
    final ok = await PaymentService.verifyAndActivate(
      paymentDbId:       order['payment_db_id'],
      razorpayPaymentId: 'pay_${DateTime.now().millisecondsSinceEpoch}',
      razorpayOrderId:   order['id'],
      razorpaySignature: 'sig_demo',
      planId:            _selectedPlan ?? 'ai_pack',
      aiPackId:          _selectedPack,
      promoCode:         _promoResult?.valid == true ? _promoResult!.code : null,
    );
    if (ok && mounted) {
      _snack('Subscription activated! 🎉');
      await Future.delayed(const Duration(seconds: 1));
      if (mounted) Navigator.pop(context, true);
    }
  }

  void _snack(String msg, {bool error = false}) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg, style: GoogleFonts.nunito(fontWeight: FontWeight.w600)),
        backgroundColor: error ? T.red : _green,
        behavior: SnackBarBehavior.floating));

  @override
  void dispose() { _promoCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _bg,
    appBar: AppBar(
      backgroundColor: Colors.white,
      elevation: 0,
      title: Text('Upgrade Plan', style: GoogleFonts.nunito(
          fontSize: 17, fontWeight: FontWeight.w800, color: _text1)),
      leading: const BackButton(color: _green),
      bottom: PreferredSize(preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: _border)),
    ),
    body: Column(children: [
      Expanded(child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

          // ── Plan selector ──────────────────────────────────────
          _SectionTitle('Choose Plan'),
          const SizedBox(height: 10),
          ...kPlans.map((plan) => _PlanCard(
            plan: plan,
            selected: _selectedPlan == plan.id,
            onTap: () => setState(() => _selectedPlan = plan.id),
          )),

          const SizedBox(height: 22),

          // ── AI pack selector ───────────────────────────────────
          _SectionTitle('AI Invoice Credits'),
          Text('Buy credits to auto-extract medicines from invoices',
              style: GoogleFonts.nunito(fontSize: 12, color: _text2)),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 10,
            shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.5,
            children: kAiPacks.map((pack) => _PackCard(
              pack: pack,
              selected: _selectedPack == pack.id,
              onTap: () => setState(() =>
                  _selectedPack = _selectedPack == pack.id ? null : pack.id),
            )).toList(),
          ),

          const SizedBox(height: 22),

          // ── Promo code ─────────────────────────────────────────
          _SectionTitle('Promo Code'),
          const SizedBox(height: 10),
          _Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: TextField(
                controller: _promoCtrl,
                textCapitalization: TextCapitalization.characters,
                style: GoogleFonts.nunito(fontSize: 14, color: _text1, letterSpacing: 1.5, fontWeight: FontWeight.w700),
                decoration: InputDecoration(
                  hintText: 'ENTER CODE',
                  hintStyle: GoogleFonts.nunito(fontSize: 13, color: _text2, letterSpacing: .5),
                  filled: true, fillColor: const Color(0xFFF8FAFB),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: _border)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: _border)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: _green, width: 1.5)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  prefixIcon: const Icon(Icons.local_offer_outlined, size: 18, color: _text2),
                ),
              )),
              const SizedBox(width: 10),
              ElevatedButton(
                onPressed: _validatingPromo ? null : _validatePromo,
                style: ElevatedButton.styleFrom(
                    backgroundColor: _green, foregroundColor: Colors.white, elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                child: _validatingPromo
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text('Apply', style: GoogleFonts.nunito(fontWeight: FontWeight.w700, fontSize: 13)),
              ),
            ]),
            if (_promoResult != null) ...[
              const SizedBox(height: 10),
              _promoResult!.valid
                  ? Container(padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: _greenL, borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: _green.withOpacity(.3))),
                      child: Row(children: [
                        const Icon(Icons.check_circle_rounded, size: 16, color: _green),
                        const SizedBox(width: 8),
                        Text('${_promoResult!.discountPercent}% discount applied!',
                            style: GoogleFonts.nunito(fontSize: 12, color: _green, fontWeight: FontWeight.w700)),
                      ]))
                  : Container(padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: T.red.withOpacity(.3))),
                      child: Row(children: [
                        const Icon(Icons.error_outline_rounded, size: 16, color: T.red),
                        const SizedBox(width: 8),
                        Expanded(child: Text(_promoResult!.errorMessage ?? '',
                            style: GoogleFonts.nunito(fontSize: 12, color: T.red))),
                      ])),
            ],
          ])),

          const SizedBox(height: 100),
        ]),
      )),

      // ── Price summary + Pay button (pinned bottom) ─────────────
      Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        decoration: BoxDecoration(color: Colors.white,
            border: const Border(top: BorderSide(color: _border)),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(.06), blurRadius: 16, offset: const Offset(0, -4))]),
        child: Column(children: [
          if (_selectedPlan != null || _selectedPack != null) ...[
            _PriceRow('Plan',     _planPrice > 0 ? '₹$_planPrice/mo' : 'Free', dim: _planPrice == 0),
            if (_selectedPack != null) _PriceRow('AI Pack',   '₹$_packPrice'),
            if (_discount > 0)         _PriceRow('Discount',  '-₹$_discount', color: _green),
            const Divider(height: 16, color: _border),
          ],
          Row(children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Total', style: GoogleFonts.nunito(fontSize: 12, color: _text2, fontWeight: FontWeight.w700)),
              Text(_total == 0 ? 'Free' : '₹$_total',
                  style: GoogleFonts.nunito(fontSize: 24, fontWeight: FontWeight.w900, color: _text1)),
            ]),
            const Spacer(),
            SizedBox(width: 160, child: ElevatedButton(
              onPressed: (_paying || _total == 0 && _selectedPlan != 'pro') ? null : _pay,
              style: ElevatedButton.styleFrom(
                backgroundColor: _total == 0 ? _green : const Color(0xFF1A73E8),
                foregroundColor: Colors.white, elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _paying
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(_total == 0 ? Icons.check_rounded : Icons.payment_rounded, size: 18),
                      const SizedBox(width: 6),
                      Text(_total == 0 ? 'Continue' : 'Pay ₹$_total',
                          style: GoogleFonts.nunito(fontSize: 14, fontWeight: FontWeight.w800)),
                    ]),
            )),
          ]),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.lock_rounded, size: 12, color: _text2),
            const SizedBox(width: 4),
            Text('Secured by Razorpay · UPI, Cards, Netbanking',
                style: GoogleFonts.nunito(fontSize: 10.5, color: _text2)),
          ]),
        ]),
      ),
    ]),
  );
}

// ════════════════════════════════════════════════════════════════
// COMPONENTS
// ════════════════════════════════════════════════════════════════

class _PlanCard extends StatelessWidget {
  final PlanInfo plan; final bool selected; final VoidCallback onTap;
  const _PlanCard({required this.plan, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: selected ? _green.withOpacity(.04) : _card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: selected ? _green : _border, width: selected ? 2 : 1),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(.04), blurRadius: 8)],
      ),
      padding: const EdgeInsets.all(16),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Radio circle
        Container(width: 22, height: 22, margin: const EdgeInsets.only(top: 1),
          decoration: BoxDecoration(shape: BoxShape.circle,
              border: Border.all(color: selected ? _green : _border, width: 2),
              color: selected ? _green : Colors.transparent),
          child: selected ? const Icon(Icons.check, size: 14, color: Colors.white) : null),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(plan.name, style: GoogleFonts.nunito(
                fontSize: 16, fontWeight: FontWeight.w800, color: _text1)),
            if (plan.recommended) ...[
              const SizedBox(width: 8),
              Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: _amber, borderRadius: BorderRadius.circular(20)),
                child: Text('POPULAR', style: GoogleFonts.nunito(
                    fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: .5))),
            ],
            const Spacer(),
            Text(plan.price, style: GoogleFonts.nunito(
                fontSize: 16, fontWeight: FontWeight.w900, color: plan.id == 'free' ? _text2 : _green)),
          ]),
          const SizedBox(height: 8),
          ...plan.features.map((f) => Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(children: [
              Icon(Icons.check_circle_rounded, size: 14, color: plan.id == 'free' ? _text2 : _green),
              const SizedBox(width: 6),
              Text(f, style: GoogleFonts.nunito(fontSize: 12.5, color: _text1)),
            ]),
          )),
        ])),
      ]),
    ),
  );
}

class _PackCard extends StatelessWidget {
  final AiPackInfo pack; final bool selected; final VoidCallback onTap;
  const _PackCard({required this.pack, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        color: selected ? _purple.withOpacity(.06) : _card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: selected ? _purple : _border, width: selected ? 2 : 1),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(.04), blurRadius: 8)],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(pack.name, style: GoogleFonts.nunito(
              fontSize: 14, fontWeight: FontWeight.w800, color: _text1)),
          const Spacer(),
          if (selected) const Icon(Icons.check_circle_rounded, size: 18, color: _purple),
        ]),
        const Spacer(),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          const Icon(Icons.auto_awesome_rounded, size: 16, color: _purple),
          const SizedBox(width: 4),
          Text('${pack.credits}', style: GoogleFonts.nunito(
              fontSize: 20, fontWeight: FontWeight.w900, color: _purple)),
          const SizedBox(width: 3),
          Padding(padding: const EdgeInsets.only(bottom: 2),
              child: Text('credits', style: GoogleFonts.nunito(fontSize: 10, color: _text2))),
        ]),
        Text(pack.price, style: GoogleFonts.nunito(
            fontSize: 13, fontWeight: FontWeight.w700, color: _text2)),
      ]),
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);
  @override
  Widget build(BuildContext context) => Text(text,
      style: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w800, color: _text1));
}

class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(.04), blurRadius: 8)]),
    padding: const EdgeInsets.all(16),
    child: child,
  );
}

class _PriceRow extends StatelessWidget {
  final String label, value;
  final Color? color;
  final bool dim;
  const _PriceRow(this.label, this.value, {this.color, this.dim = false});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [
      Text(label, style: GoogleFonts.nunito(fontSize: 13, color: _text2)),
      const Spacer(),
      Text(value, style: GoogleFonts.nunito(
          fontSize: 13, fontWeight: FontWeight.w700,
          color: color ?? (dim ? _text2 : _text1))),
    ]),
  );
}

// ── Razorpay payment simulator (replace with real SDK in prod) ─
class _RazorpaySimulator extends StatelessWidget {
  final String orderId, planId, amount;
  final String? aiPackId, promoCode, paymentDbId;
  final VoidCallback onSuccess, onFailure;

  const _RazorpaySimulator({
    required this.orderId, required String amount, required this.planId,
    required this.onSuccess, required this.onFailure,
    this.aiPackId, this.promoCode, this.paymentDbId,
  }) : amount = '₹$amount';

  @override
  Widget build(BuildContext context) => Dialog(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Image.network('https://razorpay.com/assets/razorpay-glyph.svg',
            width: 40, height: 40, errorBuilder: (_,__,___) =>
            const Icon(Icons.payment_rounded, size: 40, color: Color(0xFF1A73E8))),
        const SizedBox(height: 14),
        Text('Razorpay Checkout', style: GoogleFonts.nunito(
            fontSize: 16, fontWeight: FontWeight.w800, color: _text1)),
        Text('Order: $orderId', style: GoogleFonts.nunito(fontSize: 11, color: _text2)),
        const SizedBox(height: 6),
        Text(amount, style: GoogleFonts.nunito(
            fontSize: 28, fontWeight: FontWeight.w900, color: _text1)),
        const SizedBox(height: 20),
        Container(padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: _amberL, borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _amber.withOpacity(.3))),
          child: Text('Integration Mode: Connect Razorpay SDK for live payments.\nTap Pay to simulate success.',
              style: GoogleFonts.nunito(fontSize: 12, color: const Color(0xFF92400E)),
              textAlign: TextAlign.center)),
        const SizedBox(height: 20),
        Row(children: [
          Expanded(child: OutlinedButton(
            onPressed: () { Navigator.pop(context); onFailure(); },
            style: OutlinedButton.styleFrom(foregroundColor: T.red,
                side: BorderSide(color: T.red.withOpacity(.3)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            child: Text('Cancel', style: GoogleFonts.nunito(fontWeight: FontWeight.w700)))),
          const SizedBox(width: 12),
          Expanded(child: ElevatedButton(
            onPressed: () { Navigator.pop(context); onSuccess(); },
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1A73E8), foregroundColor: Colors.white,
                elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            child: Text('Pay Now', style: GoogleFonts.nunito(fontWeight: FontWeight.w800)))),
        ]),
      ]),
    ),
  );
}
