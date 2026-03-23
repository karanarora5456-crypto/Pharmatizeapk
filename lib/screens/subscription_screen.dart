import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config.dart';
import '../services/subscription_service.dart';
import '../theme/t.dart';
import 'payment_screen.dart';

// ── Color tokens
const _purple  = Color(0xFF7C5CBF);
const _purpleL = Color(0xFFF0EBFF);
const _amber   = Color(0xFFF59E0B);
const _amberL  = Color(0xFFFFFBEB);
const _bg      = Color(0xFFF8FAFB);
const _text1   = Color(0xFF1a2e24);
const _text2   = Color(0xFF64748b);
const _border  = Color(0xFFE2E8F0);

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key});
  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  UserProfile? _profile;
  List<AiCredits> _credits = [];
  bool _loading = true;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final p = await SubscriptionService.getProfile();
      final c = await SubscriptionService.getAiCredits();
      if (mounted) setState(() { _profile = p; _credits = c; _loading = false; });
    } catch (_) { if (mounted) setState(() => _loading = false); }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return kLoading;
    final p = _profile;
    final isPro = p?.isPro ?? false;
    final isUnlim = p?.isUnlimited ?? false;

    // Total AI credits remaining
    final totalCredits = _credits.fold(0, (s, c) => s + c.remaining);
    final usedCredits  = _credits.fold(0, (s, c) => s + c.used);
    final totalAlloc   = _credits.fold(0, (s, c) => s + c.total);

    return RefreshIndicator(
      color: T.teal, onRefresh: _load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

          // ── Current Plan Hero card
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight,
                colors: isUnlim ? [const Color(0xFF7C5CBF), const Color(0xFF5B4B99)]
                    : isPro  ? [T.teal, T.tealD]
                             : [const Color(0xFF334155), const Color(0xFF1e293b)],
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [BoxShadow(color: (isPro ? T.teal : _purple).withOpacity(.3),
                  blurRadius: 20, offset: const Offset(0, 6))],
            ),
            padding: const EdgeInsets.all(22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(.15),
                      borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(isUnlim ? Icons.all_inclusive_rounded
                        : isPro ? Icons.workspace_premium_rounded
                                 : Icons.person_outline_rounded,
                        size: 14, color: Colors.white),
                    const SizedBox(width: 5),
                    Text(isUnlim ? 'UNLIMITED' : isPro ? 'PRO' : 'FREE',
                        style: GoogleFonts.nunito(fontSize: 11, fontWeight: FontWeight.w800,
                            color: Colors.white, letterSpacing: .8)),
                  ])),
                const Spacer(),
                if (isPro && p?.subscriptionEnd != null)
                  Text('Renews ${_formatDate(p!.subscriptionEnd!)}',
                      style: GoogleFonts.nunito(fontSize: 11, color: Colors.white.withOpacity(.7))),
              ]),
              const SizedBox(height: 14),
              Text(isPro ? 'StockPharm360 Pro' : 'Free Plan',
                  style: GoogleFonts.nunito(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white)),
              const SizedBox(height: 4),
              Text(isPro ? 'Full access · Unlimited invoices · Reports'
                         : 'Stock & expiry tracking · ${AppConfig.freePlanInvoiceLimit} invoices/month',
                  style: GoogleFonts.nunito(fontSize: 12, color: Colors.white.withOpacity(.8))),
              if (!isPro) ...[
                const SizedBox(height: 16),
                SizedBox(width: double.infinity, child: ElevatedButton(
                  onPressed: () => _goToPayment(initialPlan: 'pro'),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.white,
                      foregroundColor: _text1, elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      padding: const EdgeInsets.symmetric(vertical: 12)),
                  child: Text('Upgrade to Pro  ₹100/mo',
                      style: GoogleFonts.nunito(fontSize: 14, fontWeight: FontWeight.w800)),
                )),
              ],
              if (isPro && !isUnlim) ...[
                const SizedBox(height: 16),
                SizedBox(width: double.infinity, child: OutlinedButton(
                  onPressed: () => _goToPayment(),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white, width: 1.5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      padding: const EdgeInsets.symmetric(vertical: 12)),
                  child: Text('Renew Plan',
                      style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w700)),
                )),
              ],
            ]),
          ),

          const SizedBox(height: 20),

          // ── Invoice usage (free plan)
          if (!isPro) ...[
            _sectionTitle('Invoice Usage'),
            _Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('This Month',
                    style: GoogleFonts.nunito(fontSize: 14, fontWeight: FontWeight.w700, color: _text1))),
                Text('${p?.invoiceCountMonth ?? 0} / ${AppConfig.freePlanInvoiceLimit}',
                    style: GoogleFonts.nunito(fontSize: 14, fontWeight: FontWeight.w800, color: T.teal)),
              ]),
              const SizedBox(height: 10),
              ClipRRect(borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: ((p?.invoiceCountMonth ?? 0) / AppConfig.freePlanInvoiceLimit).clamp(0.0, 1.0),
                  minHeight: 8, backgroundColor: _border,
                  color: (p?.invoiceCountMonth ?? 0) >= AppConfig.freePlanInvoiceLimit ? T.red : T.teal,
                )),
              const SizedBox(height: 8),
              Text('${AppConfig.freePlanInvoiceLimit - (p?.invoiceCountMonth ?? 0)} invoices remaining this month',
                  style: GoogleFonts.nunito(fontSize: 12, color: _text2)),
            ])),
            const SizedBox(height: 20),
          ],

          // ── AI Credits
          _sectionTitle('AI Invoice Credits'),
          _Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (_credits.isEmpty) ...[
              Row(children: [
                const Icon(Icons.auto_awesome_rounded, size: 20, color: _purple),
                const SizedBox(width: 10),
                Expanded(child: Text('No AI credits', style: GoogleFonts.nunito(
                    fontSize: 14, fontWeight: FontWeight.w700, color: _text1))),
                Text(isUnlim ? '∞' : '0',
                    style: GoogleFonts.nunito(fontSize: 22, fontWeight: FontWeight.w900, color: _purple)),
              ]),
              const SizedBox(height: 8),
              Text(isUnlim ? 'Unlimited AI scans included'
                           : 'Purchase a credit pack to scan invoices with AI',
                  style: GoogleFonts.nunito(fontSize: 12, color: _text2)),
            ] else ...[
              Row(children: [
                Container(width: 44, height: 44, decoration: BoxDecoration(color: _purpleL,
                    borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.auto_awesome_rounded, color: _purple, size: 22)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('$totalCredits credits remaining',
                      style: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w800, color: _text1)),
                  Text('$usedCredits used of $totalAlloc total',
                      style: GoogleFonts.nunito(fontSize: 12, color: _text2)),
                ])),
              ]),
              const SizedBox(height: 12),
              if (totalAlloc > 0) ClipRRect(borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: totalAlloc > 0 ? usedCredits / totalAlloc : 0,
                  minHeight: 6, backgroundColor: _border, color: _purple,
                )),
              const SizedBox(height: 12),
              ..._credits.map((c) => _creditRow(c)),
            ],
            const SizedBox(height: 14),
            if (!isUnlim) SizedBox(width: double.infinity, child: ElevatedButton.icon(
              onPressed: () => _goToPayment(),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: Text('Buy AI Credits', style: GoogleFonts.nunito(
                  fontSize: 13, fontWeight: FontWeight.w800)),
              style: ElevatedButton.styleFrom(backgroundColor: _purple, foregroundColor: Colors.white,
                  elevation: 0, padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
            )),
          ])),

          const SizedBox(height: 20),

          // ── AI Add-on Packs
          if (!isUnlim) ...[
            _sectionTitle('AI Add-On Packs'),
            GridView.count(
              crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 10,
              shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.45,
              children: kAiPacks.map((pack) => GestureDetector(
                onTap: () => _goToPayment(aiPack: pack.id),
                child: Container(
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _border), boxShadow: kShadow),
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Text(pack.name, style: GoogleFonts.nunito(
                          fontSize: 13, fontWeight: FontWeight.w800, color: _text1)),
                      const Spacer(),
                      Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: _amberL, borderRadius: BorderRadius.circular(20)),
                        child: Text('BUY', style: GoogleFonts.nunito(
                            fontSize: 9, fontWeight: FontWeight.w800, color: _amber, letterSpacing: .6))),
                    ]),
                    const Spacer(),
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      const Icon(Icons.auto_awesome_rounded, size: 14, color: _purple),
                      const SizedBox(width: 3),
                      Text('${pack.credits}', style: GoogleFonts.nunito(
                          fontSize: 22, fontWeight: FontWeight.w900, color: _purple)),
                    ]),
                    Text('credits', style: GoogleFonts.nunito(fontSize: 10, color: _text2)),
                    const SizedBox(height: 4),
                    Text(pack.price, style: GoogleFonts.nunito(
                        fontSize: 13, fontWeight: FontWeight.w700, color: _text2)),
                  ]),
                ),
              )).toList(),
            ),
            const SizedBox(height: 20),
          ],

          // ── Plan comparison
          _sectionTitle('Plan Comparison'),
          _Card(child: Column(children: [
            _planRow('Feature', 'Free', 'Pro', header: true),
            _planRow('Invoices/month', '${AppConfig.freePlanInvoiceLimit}', 'Unlimited'),
            _planRow('Stock Management', '✓', '✓'),
            _planRow('Expiry Tracking', '✓', '✓'),
            _planRow('Credit Ledger', '✗', '✓'),
            _planRow('Purchase Ledger', '✗', '✓'),
            _planRow('Reports & P&L', '✗', '✓'),
            _planRow('AI Credits/month', '0', '40'),
            _planRow('Thermal Printing', '✓', '✓'),
            _planRow('Price', 'Free', '₹100/mo', isLast: true),
          ])),

          const SizedBox(height: 20),

          // ── Manage subscription
          if (isPro) ...[
            _sectionTitle('Manage Subscription'),
            _Card(child: Column(children: [
              ListTile(leading: const Icon(Icons.receipt_long_outlined, color: T.teal, size: 20),
                title: Text('Billing History', style: GoogleFonts.nunito(fontWeight: FontWeight.w700)),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: _text2),
                onTap: () => _showBillingHistory(context)),
              const Divider(height: 1, color: _border),
              ListTile(leading: const Icon(Icons.cancel_outlined, color: T.red, size: 20),
                title: Text('Cancel Subscription',
                    style: GoogleFonts.nunito(fontWeight: FontWeight.w700, color: T.red)),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: _text2),
                onTap: () => _confirmCancel(context)),
            ])),
          ],

          const SizedBox(height: 32),
        ]),
      ),
    );
  }

  Widget _creditRow(AiCredits c) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(children: [
      Container(width: 8, height: 8, decoration: BoxDecoration(
          color: _purple, shape: BoxShape.circle)),
      const SizedBox(width: 8),
      Expanded(child: Text(c.packName ?? 'Credits',
          style: GoogleFonts.nunito(fontSize: 12, color: _text1))),
      Text('${c.remaining} left', style: GoogleFonts.nunito(
          fontSize: 12, fontWeight: FontWeight.w700, color: _purple)),
      const SizedBox(width: 8),
      Text('Exp: ${c.expiry != null ? _formatDate(c.expiry!) : '—'}',
          style: GoogleFonts.nunito(fontSize: 10, color: _text2)),
    ]));

  Widget _sectionTitle(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(t, style: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w800, color: _text1)));

  Widget _planRow(String label, String free, String pro,
      {bool header = false, bool isLast = false}) {
    final style = header
        ? GoogleFonts.nunito(fontSize: 11, fontWeight: FontWeight.w800, color: _text2, letterSpacing: .4)
        : GoogleFonts.nunito(fontSize: 13, color: _text1);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: header ? const Color(0xFFF8FAFB) : Colors.transparent,
        border: Border(bottom: BorderSide(color: isLast ? Colors.transparent : _border))),
      child: Row(children: [
        Expanded(child: Text(label, style: style)),
        SizedBox(width: 70, child: Text(free, textAlign: TextAlign.center,
            style: style.copyWith(color: free == '✗' ? T.red : free == '✓' ? T.greenD : _text1))),
        SizedBox(width: 70, child: Text(pro, textAlign: TextAlign.center,
            style: style.copyWith(color: pro == '✓' ? T.greenD : pro == '✗' ? T.red : _purple,
                fontWeight: FontWeight.w800))),
      ]),
    );
  }

  void _goToPayment({String? initialPlan, String? aiPack}) => Navigator.push(context,
    MaterialPageRoute(builder: (_) => PaymentScreen(
      initialPlan: initialPlan,
      initialAiPack: aiPack,
    ))).then((_) => _load());

  void _showBillingHistory(BuildContext ctx) {
    ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
      content: Text('Billing history coming soon', style: GoogleFonts.nunito()),
      backgroundColor: T.teal));
  }

  void _confirmCancel(BuildContext ctx) => showDialog(context: ctx,
    builder: (_) => AlertDialog(
      title: Text('Cancel Subscription?', style: GoogleFonts.nunito(fontWeight: FontWeight.w800)),
      content: Text('Your Pro access continues until the end of the billing period.',
          style: GoogleFonts.nunito(fontSize: 13)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx),
            child: Text('Keep Pro', style: GoogleFonts.nunito(color: T.teal, fontWeight: FontWeight.w700))),
        TextButton(onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel Plan', style: GoogleFonts.nunito(color: T.red))),
      ],
    ));

  String _formatDate(DateTime d) => '${d.day} ${['Jan','Feb','Mar','Apr','May','Jun',
    'Jul','Aug','Sep','Oct','Nov','Dec'][d.month-1]} ${d.year}';
}

class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border), boxShadow: kShadow),
    padding: const EdgeInsets.all(16),
    child: child);
}
