import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config.dart';
import 'theme/t.dart';
import 'services/sync_service.dart';
import 'services/subscription_service.dart';
import 'screens/auth_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/all_screens.dart';
import 'screens/payment_screen.dart';
import 'screens/license_upload_screen.dart';
import 'screens/subscription_screen.dart';
import 'screens/printer_screen.dart';
import 'services/printer_service.dart';
import 'services/db.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));

  // FIX 4 — Supabase configured from config.dart
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    anonKey: AppConfig.supabaseAnonKey,
    authOptions: const FlutterAuthClientOptions(
      authFlowType: AuthFlowType.implicit,
      autoRefreshToken: true,
    ),
    realtimeClientOptions: const RealtimeClientOptions(eventsPerSecond: 2),
  );

  // FIX 1 — Start background sync service
  await SyncService().init();

  runApp(const SP360App());
}

class SP360App extends StatelessWidget {
  const SP360App({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'StockPharm360',
    debugShowCheckedModeBanner: false,
    theme: T.theme(),
    // FIX 3 — AuthGate wraps app, auto-redirects based on session
    home: AuthGate(app: const MainShell()),
  );
}

// ──────────────────────────────────────────────
// NAV ITEMS
// ──────────────────────────────────────────────
enum Nav {
  dashboard, stock, addMedicine, expiry, outOfStock,
  invoice, savedInvoices, salesHistory, creditLedger,
  profitLoss, purchaseLedger, distributors, shopProfile, subscription, printer,
}

const _navMeta = <Nav, (String, IconData)>{
  Nav.dashboard:     ('Dashboard',        Icons.dashboard_outlined),
  Nav.stock:         ('Stock Management', Icons.inventory_2_outlined),
  Nav.addMedicine:   ('Add Medicine',     Icons.add_circle_outline),
  Nav.expiry:        ('Expiry Tracker',   Icons.hourglass_empty_rounded),
  Nav.outOfStock:    ('Out of Stock',     Icons.warning_amber_outlined),
  Nav.invoice:       ('Generate Invoice', Icons.receipt_long_outlined),
  Nav.savedInvoices: ('Saved Invoices',   Icons.folder_outlined),
  Nav.salesHistory:  ('Sales History',    Icons.bar_chart_rounded),
  Nav.creditLedger:  ('Credit Ledger',    Icons.account_balance_wallet_outlined),
  Nav.profitLoss:    ('Profit & Loss',    Icons.trending_up_rounded),
  Nav.purchaseLedger:('Purchase Ledger',  Icons.local_shipping_outlined),
  Nav.distributors:  ('Distributors',     Icons.business_outlined),
  Nav.shopProfile:   ('Shop Profile',     Icons.store_outlined),
  Nav.subscription:  ('Subscription',      Icons.workspace_premium_rounded),
  Nav.printer:       ('Bluetooth Printer',  Icons.print_rounded),
};

// ──────────────────────────────────────────────
// MAIN SHELL
// ──────────────────────────────────────────────
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  Nav _current = Nav.dashboard;
  UserProfile? _profile;
  DashboardStats? _stats;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final p = await SubscriptionService.getProfile();
    final s = await DbService.getDashboardStats();
    if (mounted) setState(() { _profile = p; _stats = s; });
    // Prompt license upload if missing and not exempt
    if (p != null && p.needsLicense && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Navigator.push(context, MaterialPageRoute(
            builder: (_) => const LicenseUploadScreen(canSkip: true)));
      });
    }
  }

  void _go(Nav n) { setState(() => _current = n); Navigator.pop(context); }
  String get _title => _navMeta[_current]?.$1 ?? 'StockPharm360';

  void _showNotifications(BuildContext ctx) {
    showModalBottomSheet(
      context: ctx,
      backgroundColor: T.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(color: T.border, borderRadius: BorderRadius.circular(2))),
          Row(children: [
            const Icon(Icons.notifications_rounded, color: T.teal, size: 20),
            const SizedBox(width: 10),
            Text('Notifications', style: GoogleFonts.nunito(
                fontSize: 18, fontWeight: FontWeight.w800, color: T.t1)),
          ]),
          const SizedBox(height: 16),
          if ((_stats?.expiringSoon ?? 0) > 0)
            _NotifTile(Icons.hourglass_empty_rounded, T.orange,
                '${_stats!.expiringSoon} medicines expiring within 90 days',
                'Check Expiry Tracker', () { Navigator.pop(ctx); _go(Nav.expiry); }),
          if ((_stats?.outOfStock ?? 0) > 0)
            _NotifTile(Icons.warning_amber_rounded, T.red,
                '${_stats!.outOfStock} medicines out of stock',
                'Check Stock', () { Navigator.pop(ctx); _go(Nav.stock); }),
          if ((_stats?.expiringSoon ?? 0) == 0 && (_stats?.outOfStock ?? 0) == 0)
            Padding(padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(children: [
                const Icon(Icons.check_circle_outline_rounded, size: 48, color: T.tealM),
                const SizedBox(height: 8),
                Text('All clear! No alerts.', style: GoogleFonts.nunito(
                    fontSize: 14, color: T.t3)),
              ])),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  void _showProfileMenu(BuildContext ctx) {
    final sb    = Supabase.instance.client;
    final email = sb.auth.currentUser?.email ?? '';
    showModalBottomSheet(
      context: ctx,
      backgroundColor: T.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(color: T.border, borderRadius: BorderRadius.circular(2))),
          // Avatar + name
          Row(children: [
            Container(width: 52, height: 52,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [T.teal, T.tealM]),
                borderRadius: BorderRadius.circular(26)),
              alignment: Alignment.center,
            child: Builder(builder: (_) {
              final name = _profile?.ownerName ?? '';
              return Text(
                name.isNotEmpty ? name[0].toUpperCase() : 'NC',
                style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800,
                    color: T.sidebarActive));
            }),
            ),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Builder(builder: (_) {
                final name = _profile?.ownerName ?? '';
                return Text(name.isNotEmpty ? name : AppConfig.shopName,
                  style: GoogleFonts.nunito(fontSize: 16, fontWeight: FontWeight.w800, color: T.t1));
              }),
              Text(email, style: GoogleFonts.nunito(fontSize: 12, color: T.t3)),
              Container(margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: T.tealL, borderRadius: BorderRadius.circular(10)),
                child: Text(
                  _profile?.plan.toUpperCase() ?? 'FREE',
                  style: GoogleFonts.nunito(fontSize: 10, fontWeight: FontWeight.w800, color: T.teal))),
            ])),
          ]),
          const SizedBox(height: 20),
          const Divider(color: T.border),
          ListTile(
            leading: const Icon(Icons.store_outlined, color: T.teal),
            title: Text('Shop Profile', style: GoogleFonts.nunito(fontWeight: FontWeight.w700)),
            onTap: () { Navigator.pop(ctx); _go(Nav.shopProfile); },
          ),
          ListTile(
            leading: const Icon(Icons.workspace_premium_rounded, color: T.orange),
            title: Text('Subscription', style: GoogleFonts.nunito(fontWeight: FontWeight.w700)),
            onTap: () { Navigator.pop(ctx); _go(Nav.subscription); },
          ),
          ListTile(
            leading: const Icon(Icons.logout_rounded, color: T.red),
            title: Text('Logout', style: GoogleFonts.nunito(
                fontWeight: FontWeight.w700, color: T.red)),
            onTap: () async {
              Navigator.pop(ctx);
              await Supabase.instance.client.auth.signOut();
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  Widget _screen() => switch (_current) {
    Nav.dashboard      => const DashboardScreen(),
    Nav.stock          => const StockScreen(),
    Nav.addMedicine    => const AddMedicineScreen(),
    Nav.expiry         => const ExpiryScreen(),
    Nav.outOfStock     => const OutOfStockScreen(),
    Nav.invoice        => const InvoiceScreen(),
    Nav.savedInvoices  => const SavedInvoicesScreen(),
    Nav.salesHistory   => const SalesHistoryScreen(),
    Nav.creditLedger   => const CreditLedgerScreen(),
    Nav.profitLoss     => const ProfitLossScreen(),
    Nav.purchaseLedger => const PurchaseLedgerScreen(),
    Nav.distributors   => const DistributorsScreen(),
    Nav.shopProfile    => const ShopProfileScreen(),
    Nav.subscription   => const SubscriptionScreen(),
    Nav.printer        => const PrinterScreen(),
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: T.bg,
    appBar: AppBar(
      backgroundColor: T.white,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      titleSpacing: 0,
      leading: Builder(builder: (ctx) => IconButton(
        icon: const Icon(Icons.menu_rounded, color: T.t2),
        onPressed: () => Scaffold.of(ctx).openDrawer(),
      )),
      title: Text(_title, style: GoogleFonts.nunito(
          fontSize: 16, fontWeight: FontWeight.w800, color: T.t1)),
      actions: [
        // Upgrade button if on free plan
        if (_profile != null && !_profile!.isPro)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: GestureDetector(
              onTap: () => Navigator.push(context, MaterialPageRoute(
                  builder: (_) => const PaymentScreen(initialPlan: 'pro'))),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFF7C5CBF), Color(0xFF5B9E6E)]),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.workspace_premium_rounded, size: 13, color: Colors.white),
                  const SizedBox(width: 4),
                  Text('Pro', style: GoogleFonts.nunito(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
                ]),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Center(child: ValueListenableBuilder<bool>(
            valueListenable: SyncService().isOnline,
            builder: (_, online, __) => ValueListenableBuilder<int>(
              valueListenable: SyncService().syncCount,
              builder: (_, count, __) => GestureDetector(
                onTap: () => SyncService().syncNow(),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 8, height: 8, decoration: BoxDecoration(
                    color: online ? T.greenD : T.red, shape: BoxShape.circle)),
                  if (count > 0) ...[
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: T.orange, borderRadius: BorderRadius.circular(8)),
                      child: Text('$count', style: GoogleFonts.nunito(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white)),
                    ),
                  ],
                ]),
              ),
            ),
          )),
        ),
        IconButton(
          icon: const Icon(Icons.notifications_outlined, color: T.t2, size: 22),
          onPressed: () => _showNotifications(context),
        ),
        // Printer status icon — live via ValueNotifier
        ValueListenableBuilder<bool>(
          valueListenable: PrinterService().connectionState,
          builder: (_, connected, __) => GestureDetector(
            onTap: () { setState(() => _current = Nav.printer); },
            child: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Container(
                width: 32, height: 32,
                decoration: BoxDecoration(
                  color: connected ? T.tealL : T.bg,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: connected ? T.teal.withOpacity(.4) : T.border),
                ),
                child: Stack(children: [
                  Center(child: Icon(Icons.print_rounded, size: 16,
                      color: connected ? T.teal : T.t4)),
                  if (connected)
                    Positioned(top: 3, right: 3, child: Container(
                      width: 6, height: 6,
                      decoration: const BoxDecoration(color: T.greenD, shape: BoxShape.circle),
                    )),
                ]),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: GestureDetector(
            onTap: () => _showProfileMenu(context),
            child: Container(
              width: 32, height: 32,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [T.teal, T.tealM],
                    begin: Alignment.topLeft, end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(16),
              ),
              alignment: Alignment.center,
              child: Builder(builder: (_) {
                final name = _profile?.ownerName ?? '';
                return Text(
                  name.isNotEmpty ? name[0].toUpperCase() : 'NC',
                  style: GoogleFonts.nunito(
                      fontSize: 11, fontWeight: FontWeight.w800, color: T.sidebarActive));
              }),
            ),
          ),
        ),
      ],
    ),
    drawer: _AppDrawer(current: _current, onNav: _go),
    body: SafeArea(
      top: false,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: KeyedSubtree(key: ValueKey(_current), child: _screen()),
      ),
    ),
  );
}

// ── Notification tile helper ──────────────────
class _NotifTile extends StatelessWidget {
  final IconData icon; final Color color;
  final String title, subtitle; final VoidCallback onTap;
  const _NotifTile(this.icon, this.color, this.title, this.subtitle, this.onTap);
  @override
  Widget build(BuildContext context) => ListTile(
    leading: Container(width: 36, height: 36,
      decoration: BoxDecoration(color: color.withOpacity(.1),
          borderRadius: BorderRadius.circular(10)),
      child: Icon(icon, color: color, size: 18)),
    title: Text(title, style: GoogleFonts.nunito(
        fontSize: 13, fontWeight: FontWeight.w700, color: T.t1)),
    subtitle: Text(subtitle, style: GoogleFonts.nunito(fontSize: 11, color: T.teal)),
    onTap: onTap,
  );
}

// ──────────────────────────────────────────────
// APP DRAWER
// ──────────────────────────────────────────────
class _AppDrawer extends StatelessWidget {
  final Nav current;
  final ValueChanged<Nav> onNav;
  const _AppDrawer({required this.current, required this.onNav});

  @override
  Widget build(BuildContext context) => Drawer(
    backgroundColor: T.sidebarBg,
    child: SafeArea(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // Logo header
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Row(children: [
          Container(width: 46, height: 46, decoration: BoxDecoration(
            color: const Color(0xFF081A14), borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFC9A84C), width: 1.5),
            boxShadow: [BoxShadow(color: const Color(0xFFC9A84C).withOpacity(.15), blurRadius: 10)],
          ), child: const Icon(Icons.local_pharmacy_rounded, color: Color(0xFFF0D97A), size: 24)),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            RichText(text: TextSpan(
              style: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white),
              children: [
                const TextSpan(text: 'StockPharm'),
                TextSpan(text: ' 360', style: TextStyle(color: T.sidebarActive)),
              ],
            )),
            Text('Pharmacy Suite', style: GoogleFonts.nunito(fontSize: 10, color: T.sidebarSection, fontWeight: FontWeight.w600)),
          ]),
        ]),
      ),

      // Shop chip
      Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.03), borderRadius: BorderRadius.circular(11),
          border: Border.all(color: Colors.white.withOpacity(.06)),
        ),
        child: Row(children: [
          Container(width: 28, height: 28,
            decoration: BoxDecoration(
                gradient: LinearGradient(colors: [T.sidebarActive, const Color(0xFF6B9E40)]),
                borderRadius: BorderRadius.circular(8)),
            alignment: Alignment.center,
            child: Text('NC', style: GoogleFonts.nunito(
                fontSize: 11, fontWeight: FontWeight.w800, color: T.sidebarActiveText))),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(AppConfig.shopName, style: GoogleFonts.nunito(
                fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
            Text(AppConfig.shopAddress.split(',').last.trim(),
                style: GoogleFonts.nunito(fontSize: 10, color: T.sidebarSection)),
          ]),
        ]),
      ),

      Expanded(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SidebarSection('OVERVIEW'),
        SidebarItem(icon: Icons.dashboard_outlined, label: 'Dashboard',
            active: current == Nav.dashboard, onTap: () => onNav(Nav.dashboard)),
        const SidebarSection('INVENTORY'),
        SidebarItem(icon: Icons.inventory_2_outlined, label: 'Stock Management',
            active: current == Nav.stock, onTap: () => onNav(Nav.stock)),
        SidebarItem(icon: Icons.add_circle_outline, label: 'Add Medicine',
            active: current == Nav.addMedicine, onTap: () => onNav(Nav.addMedicine)),
        SidebarItem(icon: Icons.hourglass_empty_rounded, label: 'Expiry Tracker',
            active: current == Nav.expiry, onTap: () => onNav(Nav.expiry)),
        SidebarItem(icon: Icons.warning_amber_outlined, label: 'Out of Stock',
            active: current == Nav.outOfStock, onTap: () => onNav(Nav.outOfStock)),
        const SidebarSection('BILLING'),
        SidebarItem(icon: Icons.receipt_long_outlined, label: 'Generate Invoice',
            active: current == Nav.invoice, onTap: () => onNav(Nav.invoice)),
        SidebarItem(icon: Icons.folder_outlined, label: 'Saved Invoices',
            active: current == Nav.savedInvoices, onTap: () => onNav(Nav.savedInvoices)),
        SidebarItem(icon: Icons.bar_chart_rounded, label: 'Sales History',
            active: current == Nav.salesHistory, onTap: () => onNav(Nav.salesHistory)),
        SidebarItem(icon: Icons.account_balance_wallet_outlined, label: 'Credit Ledger',
            active: current == Nav.creditLedger, onTap: () => onNav(Nav.creditLedger)),
        const SidebarSection('REPORTS'),
        SidebarItem(icon: Icons.trending_up_rounded, label: 'Profit & Loss',
            active: current == Nav.profitLoss, onTap: () => onNav(Nav.profitLoss)),
        SidebarItem(icon: Icons.local_shipping_outlined, label: 'Purchase Ledger',
            active: current == Nav.purchaseLedger, onTap: () => onNav(Nav.purchaseLedger)),
        SidebarItem(icon: Icons.business_outlined, label: 'Distributors',
            active: current == Nav.distributors, onTap: () => onNav(Nav.distributors)),
        SidebarItem(icon: Icons.store_outlined, label: 'Shop Profile',
            active: current == Nav.shopProfile, onTap: () => onNav(Nav.shopProfile)),
        SidebarItem(icon: Icons.workspace_premium_rounded, label: 'Subscription',
            active: current == Nav.subscription, onTap: () => onNav(Nav.subscription)),
        SidebarItem(icon: Icons.print_rounded, label: 'Bluetooth Printer',
            active: current == Nav.printer, onTap: () => onNav(Nav.printer)),
        const SizedBox(height: 16),
      ]))),

      // ── Subscription badge ──────────────────────────────────
      FutureBuilder<UserProfile?>(
        future: SubscriptionService.getProfile(),
        builder: (_, snap) {
          final p = snap.data;
          if (p == null) return const SizedBox.shrink();
          return GestureDetector(
            onTap: p.isPro ? null : () {
              Navigator.pop(context);
              Navigator.push(context, MaterialPageRoute(
                  builder: (_) => const PaymentScreen(initialPlan: 'pro')));
            },
            child: Container(
              margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: p.isPro ? const Color(0xFF7C5CBF).withOpacity(.12) : Colors.white.withOpacity(.04),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.isPro
                    ? const Color(0xFF7C5CBF).withOpacity(.3) : Colors.white.withOpacity(.07)),
              ),
              child: p.isPro
                  ? Row(children: [
                      const Icon(Icons.workspace_premium_rounded, color: Color(0xFFB39DDB), size: 16),
                      const SizedBox(width: 8),
                      Text(p.isUnlimited ? 'Unlimited' : 'Pro Plan',
                          style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFFD4BBFF))),
                      const Spacer(),
                      FutureBuilder<int>(
                        future: SubscriptionService.getTotalRemainingCredits(),
                        builder: (_, s) => Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.auto_awesome_rounded, size: 12, color: Color(0xFFF59E0B)),
                          const SizedBox(width: 3),
                          Text(s.data == null ? '' : s.data! >= 999999 ? '∞ AI' : '${s.data} AI',
                              style: GoogleFonts.nunito(fontSize: 11, fontWeight: FontWeight.w800, color: const Color(0xFFF59E0B))),
                        ]),
                      ),
                    ])
                  : Row(children: [
                      const Icon(Icons.rocket_launch_rounded, color: T.sidebarActive, size: 15),
                      const SizedBox(width: 8),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Free Plan', style: GoogleFonts.nunito(fontSize: 10, color: T.sidebarText)),
                        Text('Upgrade to Pro →', style: GoogleFonts.nunito(
                            fontSize: 11, fontWeight: FontWeight.w800, color: T.sidebarActive)),
                      ])),
                    ]),
            ),
          );
        },
      ),

      // Logout
      Container(
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: T.sidebarBorder))),
        child: SidebarItem(icon: Icons.logout_rounded, label: 'Logout', active: false,
            onTap: () async {
              Navigator.pop(context);
              await Future.delayed(const Duration(milliseconds: 200));
              // AuthGate will automatically redirect to LoginScreen
              // when session is cleared
              final sb = Supabase.instance.client;
              await sb.auth.signOut();
            }),
      ),
    ])),
  );
}
