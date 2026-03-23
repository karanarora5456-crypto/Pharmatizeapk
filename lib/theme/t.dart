import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class T {
  // ── Sidebar — very dark teal (near-black teal)
  static const sidebarBg         = Color(0xFF021A16);
  static const sidebarBorder     = Color(0xFF051512);
  static const sidebarActive     = Color(0xFFA8C96B); // muted sage-lime
  static const sidebarActiveText = Color(0xFF061008);
  static const sidebarText       = Color(0xFF4D9080);
  static const sidebarSection    = Color(0xFF1A4A3E);
  static const sidebarHover      = Color(0xFF071E19);

  // ── App colours
  static const bg     = Color(0xFFF1F5F3);
  static const white  = Color(0xFFFFFFFF);
  static const border = Color(0xFFDDE8E4);
  static const border2= Color(0xFFC8D9D4);

  // ── Text
  static const t1 = Color(0xFF1B3A2D);
  static const t2 = Color(0xFF2A5040);
  static const t3 = Color(0xFF5C8A78);
  static const t4 = Color(0xFFA0C0B4);

  // ── Teal palette (matches sidebar, used across app)
  static const teal  = Color(0xFF1B3A2D);
  static const tealD = Color(0xFF021A16);
  static const tealM = Color(0xFF2A5040);
  static const tealL = Color(0xFFEAF2EE);

  // ── Gold (logo accents)
  static const gold  = Color(0xFFC9A84C);
  static const goldL = Color(0xFFF0D97A);

  // ── Semantic
  static const green  = Color(0xFF4ECA9D);
  static const greenD = Color(0xFF3AB589);
  static const greenL = Color(0xFFE6F8EF);
  static const red    = Color(0xFFE25555);
  static const redL   = Color(0xFFFCE8E8);
  static const orange = Color(0xFFF0902E);
  static const orangeL= Color(0xFFFFF0E0);
  static const blue   = Color(0xFF4A88D0);
  static const blueL  = Color(0xFFE4F0FC);
  static const purple = Color(0xFF9060D8);
  static const purpleL= Color(0xFFEDE8FC);

  // ── Card top-border colours
  static const cardBorderBlue   = Color(0xFF4A88D0);
  static const cardBorderRed    = Color(0xFFE25555);
  static const cardBorderOrange = Color(0xFFF0902E);
  static const cardBorderPurple = Color(0xFF9060D8);
  static const cardBorderGreen  = Color(0xFF1B3A2D); // dark teal

  static ThemeData theme() => ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: bg,
    colorScheme: const ColorScheme.light(
      primary: teal, secondary: tealM,
      surface: white, error: red,
    ),
    textTheme: GoogleFonts.nunitoTextTheme().apply(
      bodyColor: t1, displayColor: t1),
    appBarTheme: AppBarTheme(
      backgroundColor: white,
      foregroundColor: t1,
      elevation: 0,
      titleTextStyle: GoogleFonts.nunito(
          fontSize: 17, fontWeight: FontWeight.w800, color: t1),
      iconTheme: const IconThemeData(color: t2),
    ),
    drawerTheme: const DrawerThemeData(
      backgroundColor: sidebarBg,
      width: 256,
    ),
    cardTheme: CardThemeData(
      color: white, elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: border),
      ),
      margin: EdgeInsets.zero,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: bg,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: teal, width: 1.5)),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      hintStyle: GoogleFonts.nunito(color: t4, fontSize: 13),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: teal, foregroundColor: sidebarActive,
        elevation: 0, padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: GoogleFonts.nunito(fontWeight: FontWeight.w700, fontSize: 13),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: bg,
      side: const BorderSide(color: border),
      labelStyle: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w600, color: t2),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    ),
  );
}

// ── Reusable card shadow
List<BoxShadow> get kShadow => [
  BoxShadow(color: const Color(0xFF021A16).withOpacity(0.05),
      blurRadius: 4, offset: const Offset(0, 1)),
  BoxShadow(color: const Color(0xFF021A16).withOpacity(0.03),
      blurRadius: 12, offset: const Offset(0, 3)),
];

// ── Stat card with coloured top border (matching screenshots)
class StatCard extends StatelessWidget {
  final String label, value;
  final String? sub;
  final IconData icon;
  final Color topColor;
  final Color iconBg;

  const StatCard({
    super.key, required this.label, required this.value,
    this.sub, required this.icon,
    required this.topColor, required this.iconBg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: T.white, borderRadius: BorderRadius.circular(12),
        border: Border.all(color: T.border),
        boxShadow: kShadow,
      ),
      child: Column(children: [
        // Coloured top line
        Container(height: 3,
          decoration: BoxDecoration(
            color: topColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
          )),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 36, height: 36,
              decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, size: 18, color: topColor),
            ),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: GoogleFonts.nunito(
                  fontSize: 10, fontWeight: FontWeight.w700,
                  color: T.t3, letterSpacing: .4)),
              const SizedBox(height: 2),
              Text(value, style: GoogleFonts.nunito(
                  fontSize: 20, fontWeight: FontWeight.w800, color: T.t1)),
              if (sub != null)
                Text(sub!, style: GoogleFonts.nunito(
                    fontSize: 10, color: T.t3)),
            ])),
          ]),
        ),
      ]),
    );
  }
}

// ── Section title bar (like "OVERVIEW", "INVENTORY")
class SidebarSection extends StatelessWidget {
  final String title;
  const SidebarSection(this.title, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 14, 16, 4),
    child: Text(title, style: GoogleFonts.nunito(
      fontSize: 10, fontWeight: FontWeight.w800,
      color: T.sidebarSection, letterSpacing: 1.2,
    )),
  );
}

// ── Sidebar nav item
class SidebarItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final int? badge;

  const SidebarItem({
    super.key, required this.icon, required this.label,
    required this.active, required this.onTap, this.badge,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: active ? T.sidebarActive : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: active ? [
            BoxShadow(color: T.sidebarActive.withOpacity(.35),
                blurRadius: 10, offset: const Offset(0, 3)),
          ] : null,
        ),
        child: Row(children: [
          Icon(icon, size: 17,
            color: active ? T.sidebarActiveText : T.sidebarText),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: GoogleFonts.nunito(
            fontSize: 13, fontWeight: FontWeight.w700,
            color: active ? T.sidebarActiveText : T.sidebarText,
          ))),
          if (badge != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: active ? T.sidebarActiveText.withOpacity(.2) : T.red,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text('$badge', style: GoogleFonts.nunito(
                  fontSize: 10, fontWeight: FontWeight.w800, color: T.white)),
            ),
        ]),
      ),
    );
  }
}

// ── SPButton
class SPBtn extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? bg, fg;
  final bool outlined, small, loading;

  const SPBtn({
    super.key, required this.label, this.onTap,
    this.icon, this.bg, this.fg,
    this.outlined = false, this.small = false, this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final bgCol = bg ?? (outlined ? Colors.transparent : T.sidebarBg);
    final fgCol = fg ?? (outlined ? T.t2 : T.white);
    return GestureDetector(
      onTap: loading ? null : onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: small ? 12 : 16, vertical: small ? 7 : 11),
        decoration: BoxDecoration(
          color: bgCol,
          borderRadius: BorderRadius.circular(9),
          border: outlined ? Border.all(color: T.border2, width: 1.5) : null,
          boxShadow: outlined ? null : [BoxShadow(
            color: bgCol.withOpacity(.25), blurRadius: 8, offset: const Offset(0,3))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (loading)
            SizedBox(width: 14, height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: fgCol))
          else if (icon != null)
            Icon(icon, size: small ? 14 : 16, color: fgCol),
          if ((loading || icon != null)) const SizedBox(width: 6),
          Text(label, style: GoogleFonts.nunito(
            fontSize: small ? 12 : 13, fontWeight: FontWeight.w700, color: fgCol)),
        ]),
      ),
    );
  }
}

// ── Status pill
class SPill extends StatelessWidget {
  final String label;
  final Color color;
  const SPill(this.label, this.color, {super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withOpacity(.1),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withOpacity(.3)),
    ),
    child: Text(label, style: GoogleFonts.nunito(
        fontSize: 11, fontWeight: FontWeight.w700, color: color)),
  );
}

// ── Section header row (title + optional action)
class SHead extends StatelessWidget {
  final String title;
  final Widget? action;
  final Color? titleGreenWord; // like "Profit & Loss" where "Loss" is green

  const SHead(this.title, {this.action, this.titleGreenWord, super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(children: [
        Expanded(child: Text(title, style: GoogleFonts.nunito(
          fontSize: 20, fontWeight: FontWeight.w800, color: T.t1,
        ))),
        if (action != null) action!,
      ]),
    );
  }
}

// ── Table cell text
Widget tCell(String v, {bool bold=false, Color? color, double size=12.5}) =>
  Text(v, overflow: TextOverflow.ellipsis,
    style: GoogleFonts.nunito(
      fontSize: size, fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
      color: color ?? T.t2));

// ── Divider
Widget get kDiv => const Divider(color: T.border, height: 1);

// ── Loading
Widget get kLoading => const Center(child: CircularProgressIndicator(
    color: T.green, strokeWidth: 2));

// ── Empty state
Widget kEmpty(String msg, {IconData icon = Icons.inbox_outlined}) =>
  Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
    Icon(icon, size: 52, color: T.t4),
    const SizedBox(height: 10),
    Text(msg, style: GoogleFonts.nunito(fontSize: 14, color: T.t3)),
  ]));

// ── Formatted currency
String fmtRs(double v) {
  if (v >= 100000) return '₹${(v/100000).toStringAsFixed(1)}L';
  if (v >= 1000)   return '₹${(v/1000).toStringAsFixed(1)}k';
  return '₹${v.toStringAsFixed(2)}';
}
String fmtRsFull(double v) => '₹${v.toStringAsFixed(2)}';
