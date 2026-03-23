import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:google_fonts/google_fonts.dart';
import '../config.dart';
import '../theme/t.dart';

class PrinterService {
  static final PrinterService _i = PrinterService._();
  factory PrinterService() => _i;
  PrinterService._();

  BluetoothInfo? _connected;
  String? get connectedName => _connected?.name;
  bool get isConnected => _connected != null;
  // ValueNotifier so app bar rebuilds when printer connects/disconnects
  final connectionState = ValueNotifier<bool>(false);

  Future<bool> requestPermissions() async {
    final s = await [Permission.bluetooth, Permission.bluetoothConnect,
      Permission.bluetoothScan, Permission.locationWhenInUse].request();
    return s.values.every((x) => x.isGranted || x.isLimited);
  }

  Future<List<BluetoothInfo>> getPairedDevices() async {
    if (!await requestPermissions()) return [];
    try { return await PrintBluetoothThermal.pairedBluetooths; } catch (_) { return []; }
  }

  Future<bool> connect(BluetoothInfo dev) async {
    try {
      final ok = await PrintBluetoothThermal.connect(macPrinterAddress: dev.macAdress);
      if (ok) { _connected = dev; connectionState.value = true; }
      return ok;
    } catch (_) { return false; }
  }

  Future<void> disconnect() async {
    try { await PrintBluetoothThermal.disconnect; } catch (_) {}
    _connected = null;
    connectionState.value = false;
  }

  // ESC/POS helpers
  Uint8List _e(List<int> b) => Uint8List.fromList(b);
  Uint8List get _init     => _e([0x1B,0x40]);
  Uint8List get _cut      => _e([0x1D,0x56,0x01]);
  Uint8List get _feed     => _e([0x0A]);
  Uint8List get _bold     => _e([0x1B,0x45,0x01]);
  Uint8List get _boldOff  => _e([0x1B,0x45,0x00]);
  Uint8List get _center   => _e([0x1B,0x61,0x01]);
  Uint8List get _left     => _e([0x1B,0x61,0x00]);
  Uint8List get _dbl      => _e([0x1D,0x21,0x11]);
  Uint8List get _normal   => _e([0x1D,0x21,0x00]);
  Uint8List _t(String s)  => Uint8List.fromList('$s\n'.codeUnits);

  int get _w => AppConfig.defaultPaperWidth == 58 ? 32 : 48;
  String _div() => '-' * _w;
  String _lr(String l, String r) {
    final g = _w - l.length - r.length;
    return g <= 0 ? '$l $r' : '$l${' ' * g}$r';
  }

  Future<bool> printInvoice({
    required String invNumber, required String patientName,
    required String doctorName, required String date,
    required List<Map<String,dynamic>> items, required double total,
    required double gst, String? phone,
  }) async {
    if (!isConnected) return false;
    final b = <int>[];
    void a(Uint8List x) => b.addAll(x);

    a(_init); a(_center); a(_bold); a(_dbl);
    a(_t(AppConfig.shopName));
    a(_normal); a(_boldOff);
    a(_t(AppConfig.shopAddress));
    a(_t('Ph: ${AppConfig.shopPhone}'));
    a(_t('DL: ${AppConfig.drugLicense}'));
    a(_t(_div())); a(_bold); a(_center);
    a(_t('TAX INVOICE'));
    a(_boldOff); a(_left); a(_t(_div()));
    a(_t('Invoice : $invNumber'));
    a(_t('Date    : $date'));
    a(_t('Patient : $patientName'));
    a(_t('Doctor  : $doctorName'));
    if (phone != null && phone.isNotEmpty) a(_t('Phone   : $phone'));
    a(_t(_div())); a(_bold);
    a(_t(_lr('ITEM', 'AMT')));
    a(_boldOff); a(_t(_div()));

    for (final item in items) {
      final name = (item['medicine_name'] ?? '').toString();
      final qty  = item['qty']?.toString() ?? '1';
      final mrp  = (item['mrp'] as num?)?.toDouble() ?? 0;
      final amt  = (item['amount'] as num?)?.toDouble() ?? 0;
      final disc = (item['discount'] as num?)?.toDouble() ?? 0;
      final nm   = name.length > _w - 10 ? name.substring(0, _w - 10) : name;
      a(_t(nm));
      a(_t(_lr('  ${qty}x\u20B9${mrp.toStringAsFixed(2)}${disc>0?" -${disc.toInt()}%":""}',
               '\u20B9${amt.toStringAsFixed(2)}')));
    }

    a(_t(_div()));
    a(_t(_lr('Subtotal', '\u20B9${(total-gst).toStringAsFixed(2)}')));
    a(_t(_lr('GST',      '\u20B9${gst.toStringAsFixed(2)}')));
    a(_bold);
    a(_t(_lr('GRAND TOTAL', '\u20B9${total.toStringAsFixed(2)}')));
    a(_boldOff); a(_center);
    a(_t(_div()));
    a(_t('Thank you! Get well soon :)'));
    a(_feed); a(_feed); a(_feed); a(_cut);

    try { return await PrintBluetoothThermal.writeBytes(Uint8List.fromList(b)); }
    catch (_) { return false; }
  }

  Future<bool> printStockReport(List<Map<String,dynamic>> meds) async {
    if (!isConnected) return false;
    final b = <int>[];
    void a(Uint8List x) => b.addAll(x);

    a(_init); a(_center); a(_bold);
    a(_t(AppConfig.shopName));
    a(_t('STOCK REPORT'));
    a(_boldOff); a(_left);
    a(_t('Date: ${DateTime.now().toString().substring(0,16)}'));
    a(_t(_div())); a(_bold);
    a(_t(_lr('MEDICINE', 'QTY')));
    a(_boldOff); a(_t(_div()));

    for (final m in meds) {
      final name = (m['name'] ?? '').toString();
      final nm   = name.length > _w-6 ? name.substring(0,_w-6) : name;
      a(_t(_lr(nm, m['strips']?.toString() ?? '0')));
    }

    a(_t(_div()));
    a(_t('Total: ${meds.length} medicines'));
    a(_feed); a(_feed); a(_feed); a(_cut);

    try { return await PrintBluetoothThermal.writeBytes(Uint8List.fromList(b)); }
    catch (_) { return false; }
  }
}

// ── Printer picker + print bottom sheet ───────────────────
class PrinterSheet extends StatefulWidget {
  final Future<bool> Function(PrinterService svc) onPrint;
  final VoidCallback? onClose;
  const PrinterSheet({super.key, required this.onPrint, this.onClose});

  static Future<void> show(BuildContext ctx, {required Future<bool> Function(PrinterService) onPrint}) =>
    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PrinterSheet(onPrint: onPrint, onClose: () => Navigator.pop(ctx)),
    );

  @override
  State<PrinterSheet> createState() => _PrinterSheetState();
}

class _PrinterSheetState extends State<PrinterSheet> {
  final _svc = PrinterService();
  List<BluetoothInfo> _devs = [];
  bool _scanning = false, _printing = false;
  String? _status;

  @override
  void initState() { super.initState(); _scan(); }

  Future<void> _scan() async {
    setState(() { _scanning = true; _status = null; });
    final devs = await _svc.getPairedDevices();
    setState(() {
      _devs = devs; _scanning = false;
      _status = devs.isEmpty
          ? 'No paired Bluetooth printers found.\nPair your printer in Android Settings \u2192 Bluetooth first.'
          : null;
    });
  }

  Future<void> _connectAndPrint(BluetoothInfo dev) async {
    setState(() { _printing = true; _status = 'Connecting to ${dev.name}...'; });
    final ok = await _svc.connect(dev);
    if (!ok) { setState(() { _printing = false; _status = 'Failed to connect to ${dev.name}'; }); return; }
    setState(() { _status = 'Printing...'; });
    final printed = await widget.onPrint(_svc);
    await _svc.disconnect();
    if (!mounted) return;
    setState(() { _printing = false; _status = printed ? 'Printed successfully!' : 'Print failed'; });
    if (printed) { await Future.delayed(const Duration(seconds: 1)); if (mounted) widget.onClose?.call(); }
  }

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(
          color: T.border2, borderRadius: BorderRadius.circular(2)))),
      const SizedBox(height: 16),
      Row(children: [
        const Icon(Icons.print_rounded, color: T.teal, size: 20),
        const SizedBox(width: 8),
        Text('Bluetooth Printer', style: GoogleFonts.nunito(fontSize: 16, fontWeight: FontWeight.w800, color: T.t1)),
        const Spacer(),
        if (!_printing) IconButton(icon: const Icon(Icons.refresh_rounded, color: T.t3, size: 20),
            onPressed: _scan, padding: EdgeInsets.zero, constraints: const BoxConstraints()),
      ]),
      const SizedBox(height: 4),
      Text('Select your thermal printer to connect', style: GoogleFonts.nunito(fontSize: 12, color: T.t3)),
      const SizedBox(height: 16),

      if (_scanning) const Center(child: Padding(
        padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: T.teal, strokeWidth: 2))),

      if (_status != null) Container(
        width: double.infinity, padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: _status!.contains('success') ? T.tealL : T.orangeL,
            borderRadius: BorderRadius.circular(10)),
        child: Text(_status!, style: GoogleFonts.nunito(fontSize: 12, color: T.t2), textAlign: TextAlign.center),
      ),

      if (!_scanning && _devs.isNotEmpty) ...[
        ..._devs.map((dev) => GestureDetector(
          onTap: _printing ? null : () => _connectAndPrint(dev),
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: T.bg, borderRadius: BorderRadius.circular(12),
                border: Border.all(color: T.border)),
            child: Row(children: [
              Container(width: 36, height: 36, decoration: BoxDecoration(color: T.tealL, borderRadius: BorderRadius.circular(9)),
                  child: const Icon(Icons.print_rounded, color: T.teal, size: 18)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(dev.name, style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w700, color: T.t1)),
                Text(dev.macAdress, style: GoogleFonts.nunito(fontSize: 10, color: T.t3)),
              ])),
              if (_printing) const SizedBox(width: 20, height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: T.teal))
              else const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: T.t3),
            ]),
          ),
        )),
        const SizedBox(height: 4),
        Text('Make sure your printer is turned on and in range',
            style: GoogleFonts.nunito(fontSize: 11, color: T.t4), textAlign: TextAlign.center),
      ],
    ]),
  );
}
