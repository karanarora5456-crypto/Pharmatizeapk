import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import '../config.dart';
import '../services/printer_service.dart';
import '../theme/t.dart';

class PrinterScreen extends StatefulWidget {
  const PrinterScreen({super.key});
  @override
  State<PrinterScreen> createState() => _PrinterScreenState();
}

class _PrinterScreenState extends State<PrinterScreen> {
  final _svc       = PrinterService();
  List<BluetoothInfo> _paired   = [];
  bool _scanning   = false;
  bool _connecting = false;
  String? _connectingMac;
  bool _testPrinting = false;

  @override
  void initState() { super.initState(); _scan(); }

  Future<void> _scan() async {
    setState(() => _scanning = true);
    final devs = await _svc.getPairedDevices();
    if (mounted) setState(() { _paired = devs; _scanning = false; });
  }

  Future<void> _connect(BluetoothInfo dev) async {
    setState(() { _connecting = true; _connectingMac = dev.macAdress; });
    final ok = await _svc.connect(dev);
    if (mounted) {
      setState(() { _connecting = false; _connectingMac = null; });
      _snack(ok ? 'Connected to ${dev.name}' : 'Failed to connect', error: !ok);
    }
  }

  Future<void> _disconnect() async {
    await _svc.disconnect();
    if (mounted) setState(() {});
    _snack('Printer disconnected');
  }

  Future<void> _testPrint() async {
    if (!_svc.isConnected) { _snack('Connect a printer first', error: true); return; }
    setState(() => _testPrinting = true);
    final ok = await _svc.printInvoice(
      invNumber: 'TEST-001', patientName: 'Test Patient',
      doctorName: 'Dr. Test', date: DateTime.now().toString().substring(0, 10),
      items: [
        {'medicine_name':'DOLO 650','batch':'DL001','qty':2,'mrp':50.0,'discount':0.0,'amount':95.24},
        {'medicine_name':'CALPOL 500','batch':'CP002','qty':1,'mrp':35.0,'discount':0.0,'amount':33.33},
      ],
      total: 128.57, gst: 6.09,
    );
    if (mounted) { setState(() => _testPrinting = false); _snack(ok ? 'Test printed ✓' : 'Print failed', error: !ok); }
  }

  void _snack(String msg, {bool error = false}) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg, style: GoogleFonts.nunito(fontWeight: FontWeight.w600)),
        backgroundColor: error ? T.red : T.teal,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(12),
      ));

  @override
  Widget build(BuildContext context) {
    final connected = _svc.isConnected;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

        // Header
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            RichText(text: TextSpan(children: [
              TextSpan(text: 'Bluetooth ', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.t1)),
              TextSpan(text: 'Printer', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.teal)),
            ])),
            Text('Thermal printer management', style: GoogleFonts.nunito(fontSize: 12, color: T.t3)),
          ])),
          IconButton(icon: const Icon(Icons.refresh_rounded, color: T.teal), onPressed: _scanning ? null : _scan),
        ]),
        const SizedBox(height: 14),

        // Status card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: connected ? T.tealL : T.bg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: connected ? T.teal.withOpacity(.35) : T.border),
            boxShadow: kShadow,
          ),
          child: Row(children: [
            Container(width: 48, height: 48,
              decoration: BoxDecoration(
                color: connected ? T.teal : const Color(0xFFE2E8F0),
                borderRadius: BorderRadius.circular(14)),
              child: Icon(Icons.print_rounded, color: connected ? T.sidebarActive : T.t4, size: 24)),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(connected ? (_svc.connectedName ?? 'Printer') : 'No Printer Connected',
                  style: GoogleFonts.nunito(fontSize: 14, fontWeight: FontWeight.w800,
                      color: connected ? T.teal : T.t2)),
              Row(children: [
                Container(width: 7, height: 7, decoration: BoxDecoration(
                    color: connected ? T.greenD : T.t4, shape: BoxShape.circle)),
                const SizedBox(width: 5),
                Text(connected ? 'Ready to print' : 'Not connected',
                    style: GoogleFonts.nunito(fontSize: 11.5, color: T.t3)),
              ]),
            ])),
            if (connected) Row(mainAxisSize: MainAxisSize.min, children: [
              _testPrinting
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: T.teal))
                  : GestureDetector(onTap: _testPrint,
                      child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(color: T.tealL, borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: T.teal.withOpacity(.3))),
                        child: Text('Test', style: GoogleFonts.nunito(fontSize: 11.5, fontWeight: FontWeight.w700, color: T.teal)))),
              const SizedBox(width: 8),
              GestureDetector(onTap: _disconnect,
                  child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: T.redL, borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: T.red.withOpacity(.3))),
                    child: Text('Disconnect', style: GoogleFonts.nunito(fontSize: 11.5, fontWeight: FontWeight.w700, color: T.red)))),
            ]),
          ]),
        ),

        const SizedBox(height: 20),

        // Paper width
        Text('Paper Width', style: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w800, color: T.t1)),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14),
              border: Border.all(color: T.border), boxShadow: kShadow),
          child: Column(children: [
            _PaperTile(mm: 58, chars: 32, desc: 'Compact thermal', selected: AppConfig.defaultPaperWidth == 58),
            const Divider(height: 1, color: T.border),
            _PaperTile(mm: 80, chars: 48, desc: 'Standard thermal', selected: AppConfig.defaultPaperWidth == 80),
          ]),
        ),

        const SizedBox(height: 20),

        // Paired devices
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Paired Devices', style: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w800, color: T.t1)),
          if (_scanning) const SizedBox(width: 14, height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: T.teal)),
        ]),
        const SizedBox(height: 8),

        if (!_scanning && _paired.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14),
                border: Border.all(color: T.border), boxShadow: kShadow),
            child: Column(children: [
              const Icon(Icons.bluetooth_disabled_rounded, size: 44, color: T.t4),
              const SizedBox(height: 10),
              Text('No paired devices found', style: GoogleFonts.nunito(fontSize: 14, fontWeight: FontWeight.w700, color: T.t2)),
              const SizedBox(height: 6),
              Text('Pair your thermal printer in Android Settings → Bluetooth first, then scan again.',
                  style: GoogleFonts.nunito(fontSize: 12, color: T.t3, height: 1.5), textAlign: TextAlign.center),
              const SizedBox(height: 14),
              ElevatedButton.icon(onPressed: _scan,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: Text('Scan Again', style: GoogleFonts.nunito(fontWeight: FontWeight.w700))),
            ]),
          )
        else
          Container(
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14),
                border: Border.all(color: T.border), boxShadow: kShadow),
            child: Column(children: _paired.asMap().entries.map((e) {
              final dev  = e.value;
              final last = e.key == _paired.length - 1;
              final isMe = _svc.connectedName == dev.name;
              final loading = _connectingMac == dev.macAdress;
              return Container(
                decoration: BoxDecoration(border: Border(
                    bottom: BorderSide(color: last ? Colors.transparent : T.border))),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: Container(width: 40, height: 40,
                    decoration: BoxDecoration(color: isMe ? T.tealL : T.bg, borderRadius: BorderRadius.circular(11)),
                    child: Icon(Icons.print_rounded, size: 20, color: isMe ? T.teal : T.t3)),
                  title: Text(dev.name, style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w700, color: T.t1)),
                  subtitle: Text(dev.macAdress, style: GoogleFonts.nunito(fontSize: 11, color: T.t3)),
                  trailing: loading
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: T.teal))
                      : isMe
                          ? Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(color: T.tealL, borderRadius: BorderRadius.circular(20)),
                              child: Text('Connected', style: GoogleFonts.nunito(fontSize: 11, fontWeight: FontWeight.w700, color: T.teal)))
                          : ElevatedButton(
                              onPressed: _connecting ? null : () => _connect(dev),
                              style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                  textStyle: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700)),
                              child: const Text('Connect')),
                ),
              );
            }).toList()),
          ),

        const SizedBox(height: 20),

        // How to pair
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFF59E0B).withOpacity(.3))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.help_outline_rounded, size: 16, color: Color(0xFFF59E0B)), const SizedBox(width: 8),
              Text('How to pair', style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w800, color: const Color(0xFF92400E))),
            ]),
            const SizedBox(height: 8),
            ...['1. Turn on your thermal printer',
                '2. Android Settings → Bluetooth → Pair new device',
                '3. Select your printer from the list',
                '4. Return here and tap Scan',
                '5. Tap Connect → then Test Print to verify'].map((s) => Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(s, style: GoogleFonts.nunito(fontSize: 12, color: const Color(0xFF92400E), height: 1.4)),
            )),
          ]),
        ),
        const SizedBox(height: 32),
      ]),
    );
  }
}

class _PaperTile extends StatelessWidget {
  final int mm, chars; final String desc; final bool selected;
  const _PaperTile({required this.mm, required this.chars, required this.desc, required this.selected});
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    leading: Container(width: 40, height: 40,
        decoration: BoxDecoration(color: selected ? T.tealL : T.bg, borderRadius: BorderRadius.circular(10)),
        child: Center(child: Text('${mm}mm', style: GoogleFonts.nunito(
            fontSize: 10.5, fontWeight: FontWeight.w800, color: selected ? T.teal : T.t3)))),
    title: Text('${mm}mm paper', style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w700, color: T.t1)),
    subtitle: Text('$chars chars/line · $desc', style: GoogleFonts.nunito(fontSize: 11.5, color: T.t3)),
    trailing: selected
        ? const Icon(Icons.check_circle_rounded, color: T.teal, size: 22)
        : const Icon(Icons.radio_button_unchecked_rounded, color: T.border2, size: 22),
  );
}
