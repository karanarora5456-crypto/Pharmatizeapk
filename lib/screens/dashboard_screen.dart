import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../theme/t.dart';
import '../services/db.dart' hide fmtRs;
import '../services/subscription_service.dart';
import '../config.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  DashboardStats? _stats;
  List<Invoice> _recent = [];
  bool _loading = true;
  String? _error;
  // Bug 4 fix: load real profile data
  UserProfile? _profile;

  @override
  void initState() {
    super.initState();
    _load();
    // Bug 5 fix: force a Supabase pull on every dashboard open
    DbService.forceSync();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      // Bug 4 fix: load profile for name + pharmacy name
      final results = await Future.wait([
        DbService.getDashboardStats(),
        DbService.getInvoices(),
        SubscriptionService.getProfile(),
      ]);
      if (!mounted) return;
      setState(() {
        _stats   = results[0] as DashboardStats;
        _recent  = (results[1] as List<Invoice>).take(5).toList();
        _profile = results[2] as UserProfile?;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final today = DateFormat('EEEE, d MMMM yyyy').format(DateTime.now()).toUpperCase();
    if (_loading) return kLoading;
    if (_error != null) return Center(child: Column(
      mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.cloud_off_rounded, size: 48, color: T.t4),
        const SizedBox(height: 12),
        Text('Showing local data', style: GoogleFonts.nunito(color: T.t2, fontSize: 14, fontWeight: FontWeight.w700)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 6),
          child: Text('Could not reach server. Pull down to refresh.',
              style: GoogleFonts.nunito(color: T.t3, fontSize: 12), textAlign: TextAlign.center)),
        const SizedBox(height: 16),
        ElevatedButton.icon(onPressed: _load,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: Text('Retry', style: GoogleFonts.nunito(fontWeight: FontWeight.w700))),
      ],
    ));

    final s = _stats!;
    // Bug 4 fix: use real profile data with fallback to config values
    final pharmacyName = _profile?.pharmacyName ?? AppConfig.shopName;
    final ownerName    = _profile?.ownerName ?? '';
    final maxRev = s.monthlyRevenue.isEmpty ? 1.0
        : s.monthlyRevenue.reduce((a, b) => a > b ? a : b).clamp(1.0, double.infinity);

    return RefreshIndicator(
      color: T.teal,
      onRefresh: () async { await DbService.forceSync(); await _load(); },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

          // ── Greeting banner (Bug 4: dynamic name)
          Container(color: T.white, padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(today, style: GoogleFonts.nunito(
                  fontSize: 10, fontWeight: FontWeight.w700, color: T.t3, letterSpacing: .8)),
              const SizedBox(height: 2),
              Text('$_greeting${ownerName.isNotEmpty ? ', ${ownerName.split(' ').first}' : ''} 👋',
                  style: GoogleFonts.nunito(fontSize: 17, fontWeight: FontWeight.w800, color: T.t1)),
              Text('$pharmacyName · Dashboard Overview',
                  style: GoogleFonts.nunito(fontSize: 11.5, color: T.t3)),
              if (s.expiringSoon > 0 || s.outOfStock > 0) ...[
                const SizedBox(height: 10),
                Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: T.orange.withOpacity(.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: T.orange.withOpacity(.3))),
                  child: Row(children: [
                    const Icon(Icons.warning_amber_rounded, size: 14, color: T.orange),
                    const SizedBox(width: 6),
                    Expanded(child: Text([
                      if (s.expiringSoon > 0) '${s.expiringSoon} expiring soon',
                      if (s.outOfStock > 0) '${s.outOfStock} out of stock',
                    ].join(' · '), style: GoogleFonts.nunito(
                        fontSize: 12, fontWeight: FontWeight.w700, color: T.orange))),
                  ])),
              ],
            ])),

          const SizedBox(height: 12),

          // ── Multi-color inventory donut ring
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _InventoryDonut(stats: s)),

          const SizedBox(height: 10),

          // ── Financial cards — 2-col grid (Fix 1)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(children: [
              Row(children: [
                Expanded(child: StatCard(label: 'INVENTORY VALUE', value: fmtRs(s.inventoryValue),
                    sub: 'At purchase cost', icon: Icons.account_balance_outlined,
                    topColor: T.cardBorderGreen, iconBg: T.tealL)),
                const SizedBox(width: 10),
                Expanded(child: StatCard(label: 'TOTAL REVENUE', value: fmtRs(s.totalRevenue),
                    sub: 'Incl. GST', icon: Icons.payments_outlined,
                    topColor: T.cardBorderOrange, iconBg: T.orangeL)),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: StatCard(label: 'GROSS PROFIT', value: fmtRs(s.grossProfit),
                    sub: 'Net − COGS', icon: Icons.trending_up_rounded,
                    topColor: T.cardBorderGreen, iconBg: T.tealL)),
                const SizedBox(width: 10),
                Expanded(child: StatCard(label: 'GST COLLECTED', value: fmtRs(s.gstCollected),
                    sub: 'For GST returns', icon: Icons.receipt_outlined,
                    topColor: T.cardBorderPurple, iconBg: T.purpleL)),
              ]),
            ])),

          const SizedBox(height: 12),

          // ── Monthly Revenue Chart
          Container(margin: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(12),
                border: Border.all(color: T.border), boxShadow: kShadow),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Monthly Revenue', style: GoogleFonts.nunito(
                        fontSize: 14, fontWeight: FontWeight.w800, color: T.t1)),
                    Text('Last 6 months', style: GoogleFonts.nunito(fontSize: 11, color: T.t3)),
                  ])),
                  Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: T.tealL, borderRadius: BorderRadius.circular(20)),
                    child: Text('${fmtRs(s.totalRevenue)} total',
                        style: GoogleFonts.nunito(fontSize: 11, fontWeight: FontWeight.w700, color: T.teal))),
                ])),
              Padding(padding: const EdgeInsets.fromLTRB(8, 8, 16, 12),
                child: SizedBox(height: 160,
                  child: BarChart(BarChartData(
                    maxY: maxRev * 1.2,
                    gridData: FlGridData(show: true, drawVerticalLine: false,
                      horizontalInterval: maxRev / 4,
                      getDrawingHorizontalLine: (_) => const FlLine(color: T.border, strokeWidth: 1)),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true,
                        reservedSize: 20,
                        getTitlesWidget: (v, _) {
                          final now = DateTime.now();
                          final m = DateTime(now.year, now.month - 5 + v.toInt());
                          return Text(DateFormat('MMM').format(m),
                              style: GoogleFonts.nunito(fontSize: 10, color: T.t4, fontWeight: FontWeight.w600));
                        })),
                    ),
                    barGroups: [for (int i = 0; i < 6; i++)
                      BarChartGroupData(x: i, barRods: [BarChartRodData(
                        toY: s.monthlyRevenue.length > i ? s.monthlyRevenue[i] : 0,
                        width: 28,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                        color: i == 5 ? T.teal : T.teal.withOpacity(.18),
                      )])],
                  )),
                )),
            ])),

          const SizedBox(height: 12),

          // ── Recent Invoices
          Container(margin: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(12),
                border: Border.all(color: T.border), boxShadow: kShadow),
            child: Column(children: [
              Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Row(children: [
                  Text('Recent Invoices', style: GoogleFonts.nunito(
                      fontSize: 14, fontWeight: FontWeight.w800, color: T.t1)),
                  const Spacer(),
                  Text('${_recent.length} shown', style: GoogleFonts.nunito(
                      fontSize: 12, fontWeight: FontWeight.w600, color: T.t3)),
                ])),
              Container(color: T.bg, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(children: [
                  Expanded(flex: 2, child: tCell('INVOICE #', bold: true, color: T.t3, size: 10)),
                  Expanded(flex: 2, child: tCell('PATIENT', bold: true, color: T.t3, size: 10)),
                  Expanded(flex: 2, child: tCell('TOTAL', bold: true, color: T.t3, size: 10)),
                  Expanded(flex: 2, child: tCell('STATUS', bold: true, color: T.t3, size: 10)),
                ])),
              if (_recent.isEmpty)
                Padding(padding: const EdgeInsets.all(20),
                  child: Text('No invoices yet', style: GoogleFonts.nunito(color: T.t3, fontSize: 13)))
              else
                ..._recent.map((inv) => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.border))),
                  child: Row(children: [
                    Expanded(flex: 2, child: Text(inv.number,
                        style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700, color: T.blue))),
                    Expanded(flex: 2, child: Text(inv.patientName,
                        style: GoogleFonts.nunito(fontSize: 12, color: T.t2), overflow: TextOverflow.ellipsis)),
                    Expanded(flex: 2, child: Text(fmtRs(inv.total),
                        style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700, color: T.teal))),
                    Expanded(flex: 2, child: SPill(
                        inv.status, inv.status == 'Credit' ? T.orange : T.greenD)),
                  ])),
                ),
              const SizedBox(height: 8),
            ])),

          const SizedBox(height: 24),
        ]),
      ),
    );
  }
}

// ── Multi-color inventory donut (Fix 1)
class _InventoryDonut extends StatelessWidget {
  final DashboardStats stats;
  const _InventoryDonut({required this.stats});

  @override
  Widget build(BuildContext context) {
    final total  = stats.total.clamp(1, 99999);
    final active = (stats.total - stats.expired - stats.expiringSoon - stats.outOfStock).clamp(0, total);
    final segments = [
      _DonutSeg('Active',        active,             T.teal),
      _DonutSeg('Expiring Soon', stats.expiringSoon, T.orange),
      _DonutSeg('Out of Stock',  stats.outOfStock,   T.red),
      _DonutSeg('Expired',       stats.expired,      const Color(0xFFB0BEC5)),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(14),
          border: Border.all(color: T.border), boxShadow: kShadow),
      child: Row(children: [
        // Donut
        SizedBox(width: 110, height: 110,
          child: CustomPaint(
            painter: _DonutPainter(segments: segments, total: total),
            child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${stats.total}', style: GoogleFonts.nunito(
                  fontSize: 22, fontWeight: FontWeight.w900, color: T.t1)),
              Text('Total', style: GoogleFonts.nunito(fontSize: 10, color: T.t3, fontWeight: FontWeight.w700)),
            ])),
          ),
        ),
        const SizedBox(width: 20),
        // Legend
        Expanded(child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: segments.map((seg) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(
                  color: seg.color, borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 8),
              Expanded(child: Text(seg.label, style: GoogleFonts.nunito(
                  fontSize: 12, fontWeight: FontWeight.w600, color: T.t2))),
              Text('${seg.value}', style: GoogleFonts.nunito(
                  fontSize: 13, fontWeight: FontWeight.w800, color: seg.color)),
            ]),
          )).toList(),
        )),
      ]),
    );
  }
}

class _DonutSeg {
  final String label; final int value; final Color color;
  const _DonutSeg(this.label, this.value, this.color);
}

class _DonutPainter extends CustomPainter {
  final List<_DonutSeg> segments; final int total;
  const _DonutPainter({required this.segments, required this.total});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2, cy = size.height / 2;
    final r  = (size.width - 14) / 2;
    final paint = Paint()..style = PaintingStyle.stroke..strokeWidth = 14..strokeCap = StrokeCap.butt;
    double start = -math.pi / 2;
    for (final seg in segments) {
      if (seg.value <= 0) continue;
      final sweep = (seg.value / total) * 2 * math.pi;
      paint.color = seg.color;
      canvas.drawArc(Rect.fromCircle(center: Offset(cx, cy), radius: r), start, sweep, false, paint);
      start += sweep;
    }
    // Background arc for empty space
    if (total == 0) {
      paint.color = T.border;
      canvas.drawCircle(Offset(cx, cy), r, paint);
    }
  }

  @override bool shouldRepaint(_DonutPainter o) => o.total != total;
}

class _RingCard extends StatelessWidget {
  final String label; final int value, total; final Color color; final IconData icon;
  const _RingCard({required this.label, required this.value, required this.total, required this.color, required this.icon});
  @override
  Widget build(BuildContext context) => Expanded(child: Container(
    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
    decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(14),
        border: Border.all(color: T.border), boxShadow: kShadow),
    child: Column(children: [
      SizedBox(width: 56, height: 56,
        child: CustomPaint(
          painter: _RingPainter(fraction: total > 0 ? value / total : 0,
              color: color, bg: color.withOpacity(.12)),
          child: Center(child: Icon(icon, size: 18, color: color)))),
      const SizedBox(height: 6),
      Text('$value', style: GoogleFonts.nunito(fontSize: 18, fontWeight: FontWeight.w900, color: T.t1)),
      Text(label, style: GoogleFonts.nunito(fontSize: 9, fontWeight: FontWeight.w700, color: T.t3),
          textAlign: TextAlign.center, maxLines: 2),
    ]),
  ));
}

class _RingPainter extends CustomPainter {
  final double fraction; final Color color, bg;
  const _RingPainter({required this.fraction, required this.color, required this.bg});
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2, cy = size.height / 2;
    final r = (size.width - 6) / 2;
    final p = Paint()..strokeWidth = 5..style = PaintingStyle.stroke..strokeCap = StrokeCap.round;
    p.color = bg; canvas.drawCircle(Offset(cx, cy), r, p);
    p.color = color;
    canvas.drawArc(Rect.fromCircle(center: Offset(cx, cy), radius: r),
        -math.pi / 2, fraction.clamp(0.0, 1.0) * 2 * math.pi, false, p);
  }
  @override bool shouldRepaint(_RingPainter o) => o.fraction != fraction;
}
