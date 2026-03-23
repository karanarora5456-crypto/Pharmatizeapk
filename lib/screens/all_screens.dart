// ═══════════════════════════════════════════════════════════════
// ALL SCREENS — fully wired to DbService
// ═══════════════════════════════════════════════════════════════
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config.dart';
import '../theme/t.dart';
import '../services/db.dart';
import '../services/local_db.dart';
import '../services/sync_service.dart';
import '../services/subscription_service.dart';
import '../services/printer_service.dart';
import 'payment_screen.dart';

// ── Global PDF Constants & Helpers ────────────────────────────
final cTeal   = PdfColor.fromHex('#1B7A5A');
final cTealL  = PdfColor.fromHex('#EAF5EE');
final cGrey   = PdfColor.fromHex('#64748B');
final cDark   = PdfColor.fromHex('#1A2E24');
final cRed    = PdfColor.fromHex('#DC2626');
final cOrange = PdfColor.fromHex('#D97706');
const cWhite  = PdfColors.white;

pw.Widget _pdfTblCell(String text, PdfColor color, double size) =>
  pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 9),
    child: pw.Text(text, style: pw.TextStyle(fontSize: size, color: color)));

pw.Widget _pdfTotLine(String label, String value, PdfColor lc, PdfColor vc, bool bold) =>
  pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Text(label, style: pw.TextStyle(fontSize: 9, color: lc, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
      pw.Text(value, style: pw.TextStyle(fontSize: 9, color: vc, fontWeight: pw.FontWeight.bold)),
    ]));

String _pdfAmountInWords(double amount) {
  final ones = ['','One','Two','Three','Four','Five','Six','Seven','Eight','Nine','Ten','Eleven','Twelve','Thirteen','Fourteen','Fifteen','Sixteen','Seventeen','Eighteen','Nineteen'];
  final tens = ['','','Twenty','Thirty','Forty','Fifty','Sixty','Seventy','Eighty','Ninety'];
  int n = amount.round();
  if (n == 0) return 'Zero Rupees Only';
  String words = '';
  if (n >= 1000) { words += '${ones[n ~/ 1000]} Thousand '; n %= 1000; }
  if (n >= 100) { words += '${ones[n ~/ 100]} Hundred '; n %= 100; }
  if (n >= 20) { words += '${tens[n ~/ 10]} '; n %= 10; }
  if (n > 0) words += '${ones[n]} ';
  return '${words.trim()} Rupees Only';
}

// ── Invoice data model for PDF generation
class _InvoiceData {
  final String invNumber, date, patientName, phone, doctorName;
  final List<_InvRow> rows;
  final double subtotal, totalGst, grand;
  const _InvoiceData({required this.invNumber, required this.date,
      required this.patientName, required this.phone, required this.doctorName,
      required this.rows, required this.subtotal, required this.totalGst, required this.grand});
}

String _fmt(double v) => '₹${v.toStringAsFixed(2)}';

// ─── Shared: date picker helper ───────────────────────────────
Future<DateTime?> _pickDate(BuildContext ctx, {DateTime? initial}) =>
    showDatePicker(
      context: ctx,
      initialDate: initial ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
      builder: (c, child) => Theme(
        data: Theme.of(c).copyWith(
          colorScheme: const ColorScheme.light(
              primary: T.teal, onPrimary: T.white,
              onSurface: T.t1),
        ),
        child: child!,
      ),
    );

// ─── Shared: snackbar ─────────────────────────────────────────
void _snack(BuildContext ctx, String msg, {bool error = false}) =>
    ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
      content: Text(msg, style: GoogleFonts.nunito(fontWeight: FontWeight.w600)),
      backgroundColor: error ? T.red : T.teal,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      margin: const EdgeInsets.all(12),
    ));

// ─── Shared: confirm dialog ───────────────────────────────────
Future<bool> _confirm(BuildContext ctx, String title, String body) async {
  final r = await showDialog<bool>(
    context: ctx,
    builder: (_) => AlertDialog(
      title: Text(title, style: GoogleFonts.nunito(fontWeight: FontWeight.w800)),
      content: Text(body, style: GoogleFonts.nunito()),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: GoogleFonts.nunito(color: T.t3))),
        ElevatedButton(onPressed: () => Navigator.pop(ctx, true),
            child: Text('Confirm', style: GoogleFonts.nunito(fontWeight: FontWeight.w700))),
      ],
    ),
  );
  return r ?? false;
}

// ─── Shared: CSV export ───────────────────────────────────────
Future<void> _exportCsv(String filename, List<String> headers,
    List<List<String>> rows, BuildContext ctx) async {
  try {
    final buf = StringBuffer();
    buf.writeln(headers.join(','));
    for (final r in rows) {
      buf.writeln(r.map((c) => '"${c.replaceAll('"', '""')}"').join(','));
    }
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$filename.csv');
    await file.writeAsString(buf.toString());
    await Share.shareXFiles([XFile(file.path)], text: filename);
  } catch (e) {
    if (ctx.mounted) _snack(ctx, 'Export failed: $e', error: true);
  }
}

// ═══════════════════════════════════════════════════════════════
// STOCK MANAGEMENT SCREEN
// ═══════════════════════════════════════════════════════════════
class StockScreen extends StatefulWidget {
  const StockScreen({super.key});
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  String _q = '';
  String _filter = 'All Status';
  List<Medicine> _meds = [];
  bool _loading = true;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final data = await DbService.getMedicines();
      if (mounted) setState(() { _meds = data; _loading = false; });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); _snack(context, '$e', error: true); }
    }
  }

  Future<void> _delete(Medicine m) async {
    if (!await _confirm(context, 'Delete Medicine',
        'Delete "${m.name}" (Batch: ${m.batch})? This cannot be undone.')) return;
    try {
      await DbService.deleteMedicine(m.id);
      _snack(context, '${m.name} deleted');
      _load();
    } catch (e) { _snack(context, '$e', error: true); }
  }

  Future<void> _exportCsvStock(List<Medicine> list) async {
    await _exportCsv('stock_${DateFormat('yyyyMMdd').format(DateTime.now())}',
        ['Name','Category','Batch','Strips','Tabs','MRP','Cost','GST','Expiry','Status'],
        list.map((m) => [m.name,m.category,m.batch,'${m.strips}',
            '${m.tabs}','${m.mrp}','${m.cost}',m.gst,m.expiry,m.status]).toList(),
        context);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _meds.where((m) {
      final matchQ = m.name.toLowerCase().contains(_q.toLowerCase()) ||
          m.batch.toLowerCase().contains(_q.toLowerCase());
      final matchF = _filter == 'All Status' ||
          (_filter == 'Out of Stock' ? m.isOut : m.status == _filter);
      return matchQ && matchF;
    }).toList();

    final groupedMap = <String, List<Medicine>>{};
    for (final m in filtered) {
      groupedMap.putIfAbsent(m.name, () => []).add(m);
    }
    final groupedKeys = groupedMap.keys.toList()..sort();

    return Column(children: [
      Container(
        color: T.white,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(children: [
          Row(children: [
            Expanded(child: Text('Stock Management',
              style: GoogleFonts.nunito(fontSize: 18, fontWeight: FontWeight.w800, color: T.t1))),
            SPBtn(label: 'CSV', icon: Icons.download_outlined, outlined: true, small: true,
                onTap: () => _exportCsvStock(filtered)),
            const SizedBox(width: 8),
            SPBtn(label: '+ Add', small: true, onTap: () => _showAddDialog()),
          ]),
          const SizedBox(height: 4),
          Text('${filtered.length} batches in inventory',
              style: GoogleFonts.nunito(fontSize: 11.5, color: T.t3)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(
              onChanged: (v) => setState(() => _q = v),
              decoration: const InputDecoration(
                hintText: 'Search medicine or batch...',
                prefixIcon: Icon(Icons.search_rounded, size: 18, color: T.t4),
                contentPadding: EdgeInsets.symmetric(vertical: 10),
              ),
            )),
            const SizedBox(width: 8),
            DropdownButtonHideUnderline(child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: T.bg, border: Border.all(color: T.border),
                  borderRadius: BorderRadius.circular(10)),
              child: DropdownButton<String>(
                value: _filter,
                style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w600, color: T.t2),
                items: ['All Status','Active','Soon','Out of Stock']
                    .map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                onChanged: (v) => setState(() => _filter = v!),
              ),
            )),
          ]),
        ]),
      ),
      if (_loading) const Expanded(child: Center(child: CircularProgressIndicator(color: T.teal)))
      else Expanded(child: RefreshIndicator(
        color: T.teal, onRefresh: _load,
        child: groupedKeys.isEmpty
            ? ListView(children: [
                SizedBox(height: MediaQuery.of(context).size.height * .25),
                Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.inventory_2_outlined, size: 52, color: T.t4),
                  const SizedBox(height: 10),
                  Text('No stock results', style: GoogleFonts.nunito(
                      fontSize: 14, fontWeight: FontWeight.w700, color: T.t3)),
                ])),
              ])
            : ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(12),
                itemCount: groupedKeys.length,
                itemBuilder: (_, i) {
                  final name = groupedKeys[i];
                  final items = groupedMap[name]!;
                  return _StockGroupCard(
                    name: name,
                    category: items.first.category,
                    items: items,
                    onEdit: _showEditDialog,
                    onDelete: _delete,
                  );
                },
              ),
      )),
    ]);
  }

  void _showAddDialog() {
    final nameC = TextEditingController();
    final batchC = TextEditingController();
    final mrpC = TextEditingController();
    final costC = TextEditingController();
    final stripsC = TextEditingController();
    final expiryC = TextEditingController(text: DateFormat('MMM yyyy').format(DateTime.now().add(const Duration(days: 365))));
    showModalBottomSheet(context: context, isScrollControlled: true, backgroundColor: T.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(padding: const EdgeInsets.all(20), child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Add Medicine', style: GoogleFonts.nunito(fontSize: 18, fontWeight: FontWeight.w800, color: T.t1)),
          const SizedBox(height: 16),
          _dlgField('Medicine Name *', nameC),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _dlgField('Batch *', batchC)),
            const SizedBox(width: 10),
            Expanded(child: _dlgField('Strips', stripsC, num: true)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _dlgField('MRP/Strip *', mrpC, num: true)),
            const SizedBox(width: 10),
            Expanded(child: _dlgField('Cost/Strip *', costC, num: true)),
          ]),
          const SizedBox(height: 10),
          _dlgField('Expiry (e.g. Nov 2026)', expiryC),
          const SizedBox(height: 16),
          SizedBox(width: double.infinity, child: ElevatedButton(
            onPressed: () async {
              if (nameC.text.isEmpty || batchC.text.isEmpty) return;
              try {
                await DbService.saveMedicines([{
                  'name': nameC.text.trim(), 'batch': batchC.text.trim(),
                  'mrp': double.tryParse(mrpC.text) ?? 0,
                  'cost': double.tryParse(costC.text) ?? 0,
                  'strips': int.tryParse(stripsC.text) ?? 0,
                  'expiry': expiryC.text.trim(), 'gst': '5%',
                  'category': 'Tablet', 'status': 'Active',
                }]);
                if (ctx.mounted) Navigator.pop(ctx);
                _snack(context, '${nameC.text} added to stock');
                _load();
              } catch (e) { if (ctx.mounted) _snack(ctx, '$e', error: true); }
            },
            child: Text('Save to Stock', style: GoogleFonts.nunito(fontWeight: FontWeight.w800)),
          )),
          const SizedBox(height: 8),
        ])),
      ),
    );
  }

  void _showEditDialog(Medicine m) {
    final nameC   = TextEditingController(text: m.name);
    final batchC  = TextEditingController(text: m.batch);
    final catC    = TextEditingController(text: m.category);
    final stripsC = TextEditingController(text: '${m.strips}');
    final tabsC   = TextEditingController(text: '${m.tabs}');
    final mrpC    = TextEditingController(text: '${m.mrp}');
    final costC   = TextEditingController(text: '${m.cost}');
    final gstC    = TextEditingController(text: m.gst.replaceAll('%', ''));
    final expiryC = TextEditingController(text: m.expiry);
    String status = m.status;
    showModalBottomSheet(context: context, isScrollControlled: true, backgroundColor: T.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(padding: const EdgeInsets.all(20), child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Edit Medicine', style: GoogleFonts.nunito(fontSize: 16, fontWeight: FontWeight.w800, color: T.t1))),
            Text(m.batch.length > 10 ? m.batch.substring(0,10) : m.batch,
                style: GoogleFonts.nunito(fontSize: 11, color: T.t3)),
          ]),
          const SizedBox(height: 14),
          _dlgField('Medicine Name', nameC),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _dlgField('Batch No.', batchC)),
            const SizedBox(width: 10),
            Expanded(child: _dlgField('Category', catC)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _dlgField('Strips', stripsC, num: true)),
            const SizedBox(width: 10),
            Expanded(child: _dlgField('Tabs/Strip', tabsC, num: true)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _dlgField('MRP / Strip (₹)', mrpC, num: true)),
            const SizedBox(width: 10),
            Expanded(child: _dlgField('Cost / Strip (₹)', costC, num: true)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _dlgField('GST %', gstC, num: true)),
            const SizedBox(width: 10),
            Expanded(child: _dlgField('Expiry (e.g. Nov 2026)', expiryC)),
          ]),
          const SizedBox(height: 10),
          Text('STATUS', style: GoogleFonts.nunito(fontSize: 10, fontWeight: FontWeight.w800, color: T.t3)),
          const SizedBox(height: 6),
          Row(children: [
            for (final s in ['Active', 'Soon', 'Expired'])
              GestureDetector(
                onTap: () => ss(() => status = s),
                child: Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: status == s ? T.teal : T.bg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: status == s ? T.teal : T.border),
                  ),
                  child: Text(s, style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700,
                      color: status == s ? T.sidebarActive : T.t2)),
                ),
              ),
          ]),
          const SizedBox(height: 16),
          SizedBox(width: double.infinity, child: ElevatedButton(
            onPressed: () async {
              try {
                await DbService.updateMedicine(m.id, {
                  'name':     nameC.text.trim(),
                  'batch':    batchC.text.trim(),
                  'category': catC.text.trim(),
                  'strips':   int.tryParse(stripsC.text) ?? m.strips,
                  'tabs':     int.tryParse(tabsC.text) ?? m.tabs,
                  'mrp':      double.tryParse(mrpC.text) ?? m.mrp,
                  'cost':     double.tryParse(costC.text) ?? m.cost,
                  'gst':      '${gstC.text.trim()}%',
                  'expiry':   expiryC.text.trim(),
                  'status':   status,
                });
                if (ctx.mounted) Navigator.pop(ctx);
                _snack(context, '${nameC.text} updated');
                _load();
              } catch (e) { if (ctx.mounted) _snack(ctx, '$e', error: true); }
            },
            child: Text('Save Changes', style: GoogleFonts.nunito(fontWeight: FontWeight.w800)),
          )),
          const SizedBox(height: 8),
        ])),
      )),
    );
  }
}

Widget _dlgField(String label, TextEditingController c, {bool num = false}) {
  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(label, style: GoogleFonts.nunito(fontSize: 10, fontWeight: FontWeight.w800, color: T.t3)),
    const SizedBox(height: 4),
    TextField(controller: c, keyboardType: num ? TextInputType.number : TextInputType.text,
        style: GoogleFonts.nunito(fontSize: 13),
        decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10))),
  ]);
}

class _StockGroupCard extends StatefulWidget {
  final String name, category;
  final List<Medicine> items;
  final void Function(Medicine) onEdit, onDelete;
  const _StockGroupCard({
    required this.name, required this.category,
    required this.items, required this.onEdit, required this.onDelete,
  });
  @override State<_StockGroupCard> createState() => _StockGroupCardState();
}

class _StockGroupCardState extends State<_StockGroupCard> {
  bool _expanded = false;
  @override
  Widget build(BuildContext context) {
    int totalStrips = widget.items.fold(0, (s, m) => s + m.strips);
    
    // Sort items by minimum expiry
    final sorted = List<Medicine>.from(widget.items)..sort((a,b) {
      if (a.isOut != b.isOut) return a.isOut ? -1 : 1;
      return a.expiry.compareTo(b.expiry);
    });

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: T.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: T.border), boxShadow: kShadow),
      child: Column(children: [
        GestureDetector(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(width: 40, height: 40,
                decoration: BoxDecoration(color: T.tealL,
                    borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.vaccines_outlined,
                    color: T.teal, size: 20)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.name, style: GoogleFonts.nunito(
                      fontSize: 14, fontWeight: FontWeight.w800, color: T.t1)),
                  Text('${widget.category}  ·  ${widget.items.length} batch${widget.items.length != 1 ? "es" : ""}',
                      style: GoogleFonts.nunito(fontSize: 11, color: T.t3)),
                ])),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('$totalStrips', style: GoogleFonts.nunito(
                    fontSize: 16, fontWeight: FontWeight.w800, color: totalStrips <= 0 ? T.red : T.teal)),
                Text('strips in stock', style: GoogleFonts.nunito(
                    fontSize: 9, color: T.t4)),
              ]),
              const SizedBox(width: 8),
              Icon(_expanded ? Icons.keyboard_arrow_up_rounded
                             : Icons.keyboard_arrow_down_rounded,
                  size: 20, color: T.t3),
            ]),
          ),
        ),
        if (_expanded) ...[
          Container(height: 1, color: T.border),
          // Scrollable table for batches
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(T.bg),
              headingTextStyle: GoogleFonts.nunito(fontSize: 9.5, fontWeight: FontWeight.w800, color: T.t3),
              dataTextStyle: GoogleFonts.nunito(fontSize: 11, color: T.t2),
              columnSpacing: 14, dataRowMaxHeight: 50,
              columns: const [
                DataColumn(label: Text('BATCH')),
                DataColumn(label: Text('EXPIRY')),
                DataColumn(label: Text('QTY'), numeric: true),
                DataColumn(label: Text('MRP'), numeric: true),
                DataColumn(label: Text('COST'), numeric: true),
                DataColumn(label: Text('STATUS')),
                DataColumn(label: Text('ACT')),
              ],
              rows: sorted.map((m) {
                final sc = m.isOut ? T.red : m.isSoon ? T.orange : T.greenD;
                final sb = m.isOut ? T.redL : m.isSoon ? T.orangeL : T.greenL;
                return DataRow(cells: [
                  DataCell(Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(color: T.blueL, borderRadius: BorderRadius.circular(6)),
                    child: Text(m.batch.length > 8 ? m.batch.substring(0,8) : m.batch,
                        style: GoogleFonts.nunito(fontSize: 10, fontWeight: FontWeight.w700, color: T.blue)),
                  )),
                  DataCell(Text(m.expiry, style: GoogleFonts.nunito(color: m.isSoon ? T.orange : T.t2, fontWeight: m.isSoon ? FontWeight.w700 : FontWeight.normal))),
                  DataCell(Text('${m.strips}', style: GoogleFonts.nunito(fontWeight: FontWeight.w700, color: m.isOut ? T.red : T.t1))),
                  DataCell(Text(_fmt(m.mrp), style: GoogleFonts.nunito(fontWeight: FontWeight.w700))),
                  DataCell(Text(_fmt(m.cost))),
                  DataCell(Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: sb, borderRadius: BorderRadius.circular(20)),
                    child: Text(m.isOut ? 'Out' : m.status, style: GoogleFonts.nunito(fontSize: 9.5, fontWeight: FontWeight.w700, color: sc)),
                  )),
                  DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(icon: const Icon(Icons.edit_outlined, size: 14, color: T.t3),
                        onPressed: () => widget.onEdit(m), padding: EdgeInsets.zero, constraints: const BoxConstraints()),
                    const SizedBox(width: 8),
                    IconButton(icon: const Icon(Icons.delete_outline_rounded, size: 14, color: T.red),
                        onPressed: () => widget.onDelete(m), padding: EdgeInsets.zero, constraints: const BoxConstraints()),
                  ])),
                ]);
              }).toList(),
            ),
          ),
        ],
      ]),
    );
  }
}


// ═══════════════════════════════════════════════════════════════
// ADD MEDICINE SCREEN
// ═══════════════════════════════════════════════════════════════
class AddMedicineScreen extends StatefulWidget {
  const AddMedicineScreen({super.key});
  @override
  State<AddMedicineScreen> createState() => _AddMedicineScreenState();
}

class _AddMedicineScreenState extends State<AddMedicineScreen> {
  int _rows = 1;
  final _distC   = TextEditingController();
  final _dateC   = TextEditingController(text: DateFormat('dd-MM-yyyy').format(DateTime.now()));
  final _billNoC = TextEditingController();
  final List<Map<String, TextEditingController>> _rowCtrl = [];
  bool _saving   = false;
  bool _scanning = false;

  // Dropdown data
  List<Distributor> _distributors   = [];
  List<String>      _medicineNames  = [];
  Distributor?      _selectedDist;

  @override
  void initState() {
    super.initState();
    _addRow();
    _loadDropdowns();
  }

  // Load existing distributors and medicine names for dropdowns
  Future<void> _loadDropdowns() async {
    try {
      final dists = await DbService.getDistributors();
      final meds  = await DbService.getMedicines();
      if (mounted) setState(() {
        _distributors  = dists;
        _medicineNames = meds.map((m) => m.name).toSet().toList()..sort();
      });
    } catch (_) {}
  }

  void _addRow() {
    _rowCtrl.add({
      'name':   TextEditingController(),
      'batch':  TextEditingController(),
      'strips': TextEditingController(),
      'tabs':   TextEditingController(),
      'mrp':    TextEditingController(),
      'cost':   TextEditingController(),
      'expiry': TextEditingController(),
      'gst':    TextEditingController(text: '5'),
      'cat':    TextEditingController(text: 'Tablet'),
      'mfr':    TextEditingController(),
    });
    setState(() => _rows = _rowCtrl.length);
  }

  String _parseDateToISO(String ddmmyyyy) {
    try {
      final parts = ddmmyyyy.split('-');
      if (parts.length == 3 && parts[2].length == 4) {
        return '${parts[2]}-${parts[1]}-${parts[0]}';
      }
    } catch (_) {}
    return ddmmyyyy;
  }

  Future<void> _save() async {
    final validRows = _rowCtrl.where((r) =>
        r['name']!.text.isNotEmpty &&
        r['batch']!.text.isNotEmpty &&
        r['mrp']!.text.isNotEmpty).toList();
    if (validRows.isEmpty) {
      _snack(context, 'Fill at least Name, Batch and MRP', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final sb       = Supabase.instance.client;
      final uid      = sb.auth.currentUser?.id;
      if (uid == null) throw Exception('Not logged in');

      // Get integer userId from public.User
      final intUserId = await DbService.getIntUserIdPublic();
      final purchaseDate = _parseDateToISO(_dateC.text);

      // Get distId if distributor selected
      int? distId;
      if (_selectedDist != null) {
        distId = int.tryParse(_selectedDist!.id);
      } else if (_distC.text.trim().isNotEmpty) {
        // Distributor typed but not selected from dropdown — find by name
        try {
          final row = await sb.from('Distributor')
              .select('id').ilike('name', _distC.text.trim()).maybeSingle();
          distId = row?['id'] as int?;
        } catch (_) {}
      }

      // Insert each medicine into "Medicine" table
      final savedIds = <String>[];
      for (final r in validRows) {
        final gstNum = double.tryParse(r['gst']!.text.replaceAll('%','')) ?? 5.0;
        try {
          final nowMed = DateTime.now().toIso8601String();
          final result = await sb.from('Medicine').insert({
            'user_id':      uid,
            'userId':       intUserId,
            'name':         r['name']!.text.trim(),
            'batch':        r['batch']!.text.trim(),
            'expiry':       r['expiry']!.text.trim(),
            'strips':       (double.tryParse(r['strips']!.text) ?? 0),
            'tps':          int.tryParse(r['tabs']!.text) ?? 0,
            'mrp':          double.tryParse(r['mrp']!.text) ?? 0,
            'pp':           double.tryParse(r['cost']!.text) ?? 0,
            'gst':          gstNum,
            'category':     r['cat']!.text.trim().isEmpty ? 'Tablet' : r['cat']!.text.trim(),
            'mfr':          r['mfr']!.text.trim(),
            'distId':       distId,
            'purchaseDate': purchaseDate,
            'createdAt':    nowMed,   // ← required NOT NULL
            'updatedAt':    nowMed,   // ← required NOT NULL
          }).select('id').single();
          savedIds.add(result['id'].toString());
          // Cache locally
          await LocalDb.saveMedicines([{
            'id':       result['id'].toString(),
            'user_id':  uid,
            'name':     r['name']!.text.trim(),
            'batch':    r['batch']!.text.trim(),
            'expiry':   r['expiry']!.text.trim(),
            'strips':   int.tryParse(r['strips']!.text) ?? 0,
            'tabs':     int.tryParse(r['tabs']!.text) ?? 0,
            'mrp':      double.tryParse(r['mrp']!.text) ?? 0,
            'cost':     double.tryParse(r['cost']!.text) ?? 0,
            'gst':      '${gstNum.toStringAsFixed(0)}%',
            'category': r['cat']!.text.trim().isEmpty ? 'Tablet' : r['cat']!.text.trim(),
            'status':   'Active',
          }]);
        } catch (e) {
          _snack(context, 'Error saving ${r['name']!.text}: \$e', error: true);
        }
      }

      // Save Purchase record if distributor provided
      final distName = _selectedDist?.name ?? _distC.text.trim();
      if (distName.isNotEmpty && savedIds.isNotEmpty) {
        final totalCost = validRows.fold(0.0, (s, r) =>
          s + (double.tryParse(r['cost']!.text) ?? 0) * (double.tryParse(r['strips']!.text) ?? 0));
        try {
          final nowPur = DateTime.now().toIso8601String();
          final pResult = await sb.from('Purchase').insert({
            'user_id':   uid,
            'userId':    intUserId,
            'distId':    distId,
            'billNo':    _billNoC.text.trim().isEmpty
                ? 'PUR-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}'
                : _billNoC.text.trim(),
            'date':      purchaseDate,
            'subtotal':  totalCost,
            'gstTotal':  0.0,
            'grand':     totalCost,
            'isPaied':   false,
            'createdAt': nowPur,   // ← required NOT NULL
          }).select('id').single();

          final purchaseId = pResult['id'] as int;
          for (final r in validRows) {
            await sb.from('PurchaseItem').insert({
              'purchaseId': purchaseId,
              'name':       r['name']!.text.trim(),
              'batch':      r['batch']!.text.trim(),
              'expiry':     r['expiry']!.text.trim(),
              'qty':        double.tryParse(r['strips']!.text) ?? 0,
              'price':      double.tryParse(r['mrp']!.text) ?? 0,
              'tps':        int.tryParse(r['tabs']!.text) ?? 0,
            });
          }
        } catch (e) {
          _snack(context, 'Purchase record failed: \$e', error: true);
        }
      }

      if (mounted) {
        _snack(context, '${savedIds.length} medicine${savedIds.length != 1 ? 's' : ''} saved'
            '${distName.isNotEmpty ? ' + purchase logged' : ''}');
        setState(() {
          _rowCtrl.clear(); _rows = 0;
          _distC.clear(); _billNoC.clear();
          _selectedDist = null;
        });
        _addRow();
        _loadDropdowns(); // Refresh dropdown lists
      }
    } catch (e) {
      if (mounted) _snack(context, 'Save failed: \$e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // Fix 4: AI scan from camera/gallery using Gemini
  Future<void> _scanImage(ImageSource src) async {
    try {
      final picker = ImagePicker();
      final file   = await picker.pickImage(source: src, imageQuality: 85, maxWidth: 1200);
      if (file == null) return;
      setState(() => _scanning = true);

      final bytes = await file.readAsBytes();
      final b64   = base64Encode(bytes);

      final res = await http.post(
        Uri.parse('${AppConfig.geminiUrl}?key=${AppConfig.geminiApiKey}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'contents': [{
            'parts': [
              {'text': '''Extract ALL medicines from this pharmacy purchase invoice image.
Return ONLY a JSON array — no markdown, no explanation, no code fences.
Format:
[{"name":"medicine name","batch":"batch no","strips":2,"tabs":10,"mrp":120.00,"cost":92.00,"expiry":"Nov 2026","gst":"5","category":"Tablet"}]
Rules:
- category: Tablet / Capsule / Syrup / Injection / Other
- gst: number only (5, 12, or 18)
- If cost not visible, set to 80% of mrp
- If expiry is MM/YY convert to MMM YYYY
- Return [] if no medicines found'''},
              {'inline_data': {'mime_type': 'image/jpeg', 'data': b64}},
            ]
          }],
          'generationConfig': {'temperature': 0.1, 'maxOutputTokens': 2048},
        }),
      );

      // Retry with fallback model if 404
      http.Response finalRes = res;
      if (res.statusCode == 404 || res.statusCode == 400) {
        finalRes = await http.post(
          Uri.parse('${AppConfig.geminiUrl2}?key=${AppConfig.geminiApiKey}'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [{'parts': [
              {'text': '''Extract ALL medicines from this pharmacy purchase invoice image.
Return ONLY a JSON array — no markdown, no explanation, no code fences.
Format:
[{"name":"medicine name","batch":"batch no","strips":2,"tabs":10,"mrp":120.00,"cost":92.00,"expiry":"Nov 2026","gst":"5","category":"Tablet"}]
Rules:
- category: Tablet / Capsule / Syrup / Injection / Other
- gst: number only (5, 12, or 18)
- If cost not visible, set to 80% of mrp
- If expiry is MM/YY convert to MMM YYYY
- Return [] if no medicines found'''},
              {'inline_data': {'mime_type': 'image/jpeg', 'data': b64}},
            ]}],
            'generationConfig': {'temperature': 0.1, 'maxOutputTokens': 2048},
          }),
        ).timeout(const Duration(seconds: 30));
      }
      if (finalRes.statusCode != 200) {
        throw Exception('Scan failed: server returned ${finalRes.statusCode}. Ensure Gemini API key is valid.');
      }

      final json   = jsonDecode(finalRes.body);
      final text   = json['candidates'][0]['content']['parts'][0]['text'] as String;
      final clean  = text.replaceAll('```json', '').replaceAll('```', '').trim();
      final items  = jsonDecode(clean) as List;

      if (items.isEmpty) { _snack(context, 'No medicines found in image', error: true); return; }

      // Clear existing rows and fill with AI results
      setState(() {
        _rowCtrl.clear(); _rows = 0;
        for (final item in items) {
          _rowCtrl.add({
            'name':   TextEditingController(text: item['name']?.toString() ?? ''),
            'batch':  TextEditingController(text: item['batch']?.toString() ?? ''),
            'strips': TextEditingController(text: '${item['strips'] ?? 0}'),
            'tabs':   TextEditingController(text: '${item['tabs'] ?? 0}'),
            'mrp':    TextEditingController(text: '${item['mrp'] ?? 0}'),
            'cost':   TextEditingController(text: '${item['cost'] ?? 0}'),
            'expiry': TextEditingController(text: item['expiry']?.toString() ?? ''),
            'gst':    TextEditingController(text: '${item['gst'] ?? 5}'),
            'cat':    TextEditingController(text: item['category']?.toString() ?? 'Tablet'),
          });
        }
        _rows = _rowCtrl.length;
      });
      _snack(context, '${items.length} medicines extracted — review and save');
    } catch (e) {
      if (mounted) _snack(context, 'Scan failed: ${e.toString().replaceAll('Exception: ', '')}', error: true);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _showScanOptions() {
    showModalBottomSheet(context: context, backgroundColor: T.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Scan Invoice with AI', style: GoogleFonts.nunito(fontSize: 16, fontWeight: FontWeight.w800, color: T.t1)),
        const SizedBox(height: 4),
        Text('Gemini AI will extract all medicine details automatically',
            style: GoogleFonts.nunito(fontSize: 12, color: T.t3), textAlign: TextAlign.center),
        const SizedBox(height: 20),
        Row(children: [
          Expanded(child: _ScanBtn(Icons.camera_alt_rounded, 'Camera',
              () { Navigator.pop(context); _scanImage(ImageSource.camera); })),
          const SizedBox(width: 12),
          Expanded(child: _ScanBtn(Icons.photo_library_rounded, 'Gallery',
              () { Navigator.pop(context); _scanImage(ImageSource.gallery); })),
        ]),
        const SizedBox(height: 8),
      ])));
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('+ Add Medicine', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.t1)),
            Text('Add new medicines to stock', style: GoogleFonts.nunito(fontSize: 12, color: T.t3)),
          ])),
          // Fix 4: AI scan button
          if (_scanning)
            const SizedBox(width: 20, height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: T.teal))
          else
            ElevatedButton.icon(
              onPressed: _showScanOptions,
              icon: const Icon(Icons.document_scanner_rounded, size: 16),
              label: Text('Scan Invoice', style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF7C5CBF), foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            ),
        ]),
        if (_scanning) ...[
          const SizedBox(height: 12),
          Container(padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFF0EBFF), borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF7C5CBF).withOpacity(.3))),
            child: Row(children: [
              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF7C5CBF))),
              const SizedBox(width: 12),
              Text('Gemini AI scanning invoice...', style: GoogleFonts.nunito(fontSize: 13, color: const Color(0xFF7C5CBF), fontWeight: FontWeight.w600)),
            ])),
        ],
        const SizedBox(height: 14),

        // Distributor info with dropdown
        Container(
          decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(12),
              border: Border.all(color: T.border), boxShadow: kShadow),
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.local_shipping_outlined, size: 14, color: T.teal),
              const SizedBox(width: 6),
              Text('Distributor & Purchase Info', style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w800, color: T.t1)),
            ]),
            const SizedBox(height: 12),
            // Distributor dropdown
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('DISTRIBUTOR', style: GoogleFonts.nunito(fontSize: 10, fontWeight: FontWeight.w800, color: T.t3)),
              const SizedBox(height: 4),
              DropdownButtonFormField<String>(
                value: _selectedDist?.id,
                isExpanded: true,
                decoration: InputDecoration(
                  hintText: 'Select distributor...',
                  hintStyle: GoogleFonts.nunito(color: T.t4, fontSize: 13),
                  filled: true, fillColor: T.bg,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: T.border)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: T.border)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: T.teal)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                  suffixIcon: _selectedDist != null
                    ? GestureDetector(onTap: () => setState(() { _selectedDist = null; _distC.clear(); }),
                        child: const Icon(Icons.close_rounded, size: 16, color: T.t3))
                    : null,
                ),
                items: [
                  const DropdownMenuItem(value: '__manual__',
                    child: Text('+ Type manually', style: TextStyle(color: T.teal, fontStyle: FontStyle.italic, fontSize: 13))),
                  ..._distributors.map((d) => DropdownMenuItem(value: d.id,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(d.name, style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w700, color: T.t1)),
                      if (d.phone != '-') Text(d.phone, style: GoogleFonts.nunito(fontSize: 10, color: T.t3)),
                    ]))),
                ],
                onChanged: (val) {
                  if (val == '__manual__') {
                    setState(() => _selectedDist = null);
                  } else {
                    final dist = _distributors.firstWhere((d) => d.id == val, orElse: () => _distributors.first);
                    setState(() { _selectedDist = dist; _distC.text = dist.name; });
                  }
                },
              ),
              if (_selectedDist == null) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _distC,
                  style: GoogleFonts.nunito(fontSize: 13, color: T.t1),
                  decoration: InputDecoration(
                    hintText: 'Or type distributor name...',
                    hintStyle: GoogleFonts.nunito(color: T.t4, fontSize: 13),
                    filled: true, fillColor: T.bg,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: T.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: T.border)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('BILL / INVOICE NO.', style: GoogleFonts.nunito(fontSize: 10, fontWeight: FontWeight.w800, color: T.t3)),
                const SizedBox(height: 4),
                TextField(
                  controller: _billNoC,
                  style: GoogleFonts.nunito(fontSize: 13, color: T.t1),
                  decoration: InputDecoration(
                    hintText: 'e.g. BILL-2025-001',
                    hintStyle: GoogleFonts.nunito(color: T.t4, fontSize: 12),
                    filled: true, fillColor: T.bg,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: T.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: T.border)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                  ),
                ),
              ])),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('PURCHASE DATE', style: GoogleFonts.nunito(fontSize: 10, fontWeight: FontWeight.w800, color: T.t3)),
                const SizedBox(height: 4),
                GestureDetector(
                  onTap: () async {
                    final d = await _pickDate(context);
                    if (d != null) setState(() => _dateC.text = DateFormat('dd-MM-yyyy').format(d));
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                    decoration: BoxDecoration(color: T.bg, borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: T.border)),
                    child: Row(children: [
                      Expanded(child: Text(_dateC.text, style: GoogleFonts.nunito(fontSize: 13, color: T.t1))),
                      const Icon(Icons.calendar_today_outlined, size: 15, color: T.t3),
                    ]),
                  ),
                ),
              ])),
            ]),
          ]),
        ),
        const SizedBox(height: 12),

        // Medicine entry table
        Container(
          decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(12),
              border: Border.all(color: T.border), boxShadow: kShadow),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Row(children: [
                const Icon(Icons.edit_note_rounded, size: 16, color: T.teal),
                const SizedBox(width: 6),
                Expanded(child: Text('Medicine Entry Table',
                    style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w800, color: T.t1))),
                TextButton.icon(
                  onPressed: _addRow,
                  icon: const Icon(Icons.add_rounded, size: 16, color: T.teal),
                  label: Text('+ Row', style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700, color: T.teal)),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('* Required: Name, Batch, MRP', style: GoogleFonts.nunito(fontSize: 10.5, color: T.red)),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(children: [
                Container(color: T.bg, padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(children: [
                    for (final h in ['MEDICINE NAME *','BATCH *','STRIPS','TABS','MRP *','PURCHASE','EXPIRY','GST%','CATEGORY',''])
                      SizedBox(
                        width: h.contains('MEDICINE') ? 140 : h == '' ? 32 : 80,
                        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(h, style: GoogleFonts.nunito(fontSize: 9.5, fontWeight: FontWeight.w800, color: T.t3))),
                      ),
                  ]),
                ),
                for (int i = 0; i < _rowCtrl.length; i++)
                  Padding(padding: const EdgeInsets.only(top: 6),
                    child: Row(children: [
                      // Medicine name — autocomplete existing + allow new names
                      SizedBox(width: 150, child: Padding(padding: const EdgeInsets.only(left: 4),
                        child: _MedNameField(
                          controller: _rowCtrl[i]['name']!,
                          allNames: _medicineNames,
                        ))),
                      _tblCell(_rowCtrl[i]['batch']!, 80, 'Batch no.'),
                      _tblCell(_rowCtrl[i]['strips']!, 80, '0', num: true),
                      _tblCell(_rowCtrl[i]['tabs']!, 80, '0', num: true),
                      _tblCell(_rowCtrl[i]['mrp']!, 80, '0.00', num: true),
                      _tblCell(_rowCtrl[i]['cost']!, 80, '0.00', num: true),
                      // Expiry with calendar picker
                      SizedBox(width: 80, child: Padding(padding: const EdgeInsets.only(left: 4),
                        child: GestureDetector(
                          onTap: () async {
                            final d = await showDatePicker(
                              context: context,
                              initialDate: DateTime.now().add(const Duration(days: 365)),
                              firstDate: DateTime.now(),
                              lastDate: DateTime(2035),
                              builder: (c, child) => Theme(
                                data: Theme.of(c).copyWith(
                                  colorScheme: const ColorScheme.light(primary: T.teal, onPrimary: T.white)),
                                child: child!),
                            );
                            if (d != null) {
                              setState(() => _rowCtrl[i]['expiry']!.text =
                                  DateFormat('MMM yyyy').format(d));
                            }
                          },
                          child: Container(
                            height: 38,
                            decoration: BoxDecoration(border: Border.all(color: T.border),
                                borderRadius: BorderRadius.circular(8), color: T.bg),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Row(children: [
                              Expanded(child: Text(
                                _rowCtrl[i]['expiry']!.text.isEmpty
                                    ? 'Expiry' : _rowCtrl[i]['expiry']!.text,
                                style: GoogleFonts.nunito(fontSize: 11,
                                    color: _rowCtrl[i]['expiry']!.text.isEmpty ? T.t4 : T.t1),
                                overflow: TextOverflow.ellipsis,
                              )),
                              const Icon(Icons.calendar_month_rounded, size: 12, color: T.t4),
                            ]),
                          ),
                        ))),
                      _tblCell(_rowCtrl[i]['gst']!, 80, '5', num: true),
                      _tblCell(_rowCtrl[i]['cat']!, 80, 'Tablet'),
                      SizedBox(width: 32, child: IconButton(
                        icon: const Icon(Icons.close_rounded, size: 14, color: T.red),
                        onPressed: () { if (_rowCtrl.length > 1) setState(() { _rowCtrl.removeAt(i); _rows = _rowCtrl.length; }); },
                        padding: EdgeInsets.zero, constraints: const BoxConstraints(),
                      )),
                    ]),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
              child: SizedBox(width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving ? const SizedBox(width: 14, height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: T.sidebarActive))
                      : const Icon(Icons.save_rounded, size: 16),
                  label: Text(_saving ? 'Saving...' : 'Save All to Stock',
                      style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w800)),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 24),
      ]),
    );
  }
}

// ── Medicine Name Field with smart autocomplete (Fix 8)
// Shows existing names as suggestions — new names are accepted as-is
class _MedNameField extends StatefulWidget {
  final TextEditingController controller;
  final List<String> allNames;
  const _MedNameField({required this.controller, required this.allNames});
  @override
  State<_MedNameField> createState() => _MedNameFieldState();
}

class _MedNameFieldState extends State<_MedNameField> {
  final _focus   = FocusNode();
  List<String> _suggestions = [];
  bool _showDropdown = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
    _focus.addListener(() {
      if (!_focus.hasFocus) setState(() => _showDropdown = false);
    });
  }

  void _onTextChanged() {
    final q = widget.controller.text.trim().toLowerCase();
    if (q.isEmpty) {
      setState(() { _suggestions = []; _showDropdown = false; });
      return;
    }
    final matches = widget.allNames
        .where((n) => n.toLowerCase().contains(q))
        .take(6)
        .toList();
    setState(() {
      _suggestions   = matches;
      _showDropdown  = true;
    });
  }

  void _select(String name) {
    widget.controller.text = name;
    widget.controller.selection = TextSelection.collapsed(offset: name.length);
    setState(() => _showDropdown = false);
    _focus.unfocus();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final typed     = widget.controller.text.trim();
    final isNew     = typed.isNotEmpty &&
        !widget.allNames.any((n) => n.toLowerCase() == typed.toLowerCase());
    final showNew   = isNew && _showDropdown;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          height: 38,
          decoration: BoxDecoration(
            border: Border.all(color: _focus.hasFocus ? T.teal : T.border, width: _focus.hasFocus ? 1.5 : 1),
            borderRadius: BorderRadius.circular(8),
            color: T.bg,
          ),
          child: TextField(
            controller: widget.controller,
            focusNode: _focus,
            style: GoogleFonts.nunito(fontSize: 12, color: T.t1),
            decoration: InputDecoration(
              hintText: 'Medicine name...',
              hintStyle: GoogleFonts.nunito(fontSize: 11.5, color: T.t4),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              suffixIcon: widget.controller.text.isNotEmpty
                ? GestureDetector(
                    onTap: () { widget.controller.clear(); setState(() => _showDropdown = false); },
                    child: const Icon(Icons.close_rounded, size: 14, color: T.t4))
                : null,
            ),
          ),
        ),
        // Dropdown
        if (_showDropdown && (_suggestions.isNotEmpty || showNew))
          Container(
            width: 200,
            margin: const EdgeInsets.only(top: 2),
            constraints: const BoxConstraints(maxHeight: 220),
            decoration: BoxDecoration(
              color: T.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: T.border),
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(.08), blurRadius: 12, offset: const Offset(0, 4))],
            ),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 4), children: [
              // Existing matches
              ..._suggestions.map((name) => InkWell(
                onTap: () => _select(name),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Row(children: [
                    const Icon(Icons.medication_outlined, size: 14, color: T.teal),
                    const SizedBox(width: 8),
                    Expanded(child: Text(name,
                        style: GoogleFonts.nunito(fontSize: 13, color: T.t1, fontWeight: FontWeight.w600))),
                  ]),
                ),
              )),
              // Divider if both sections present
              if (_suggestions.isNotEmpty && showNew)
                const Divider(height: 1, color: T.border),
              // "Add new" option when name not in DB
              if (showNew)
                InkWell(
                  onTap: () => _select(typed),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    child: Row(children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: T.tealL,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text('NEW', style: GoogleFonts.nunito(
                            fontSize: 9, fontWeight: FontWeight.w800, color: T.teal)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text('"$typed"',
                          style: GoogleFonts.nunito(fontSize: 13, color: T.teal, fontWeight: FontWeight.w700))),
                    ]),
                  ),
                ),
            ]),
          ),
      ]);
  }
}

Widget _tblCell(TextEditingController c, double w, String hint,
    {bool num = false, ValueChanged<String>? onChange}) =>
    SizedBox(width: w, child: Padding(padding: const EdgeInsets.only(left: 4),
      child: Container(
        height: 38,
        decoration: BoxDecoration(border: Border.all(color: T.border),
            borderRadius: BorderRadius.circular(8), color: T.bg),
        child: TextField(controller: c,
          style: GoogleFonts.nunito(fontSize: 12, color: T.t1),
          keyboardType: num ? TextInputType.number : TextInputType.text,
          onChanged: onChange,
          decoration: InputDecoration(hintText: hint,
              hintStyle: GoogleFonts.nunito(fontSize: 11.5, color: T.t4),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10))))));

// ═══════════════════════════════════════════════════════════════
// EXPIRY TRACKER SCREEN
// ═══════════════════════════════════════════════════════════════
class ExpiryScreen extends StatefulWidget {
  const ExpiryScreen({super.key});
  @override
  State<ExpiryScreen> createState() => _ExpiryScreenState();
}

class _ExpiryScreenState extends State<ExpiryScreen> {
  List<Medicine> _expiring = [];
  bool _loading = true;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final all = await DbService.getMedicines();
      if (mounted) setState(() {
        _expiring = all.where((m) => m.isSoon || m.status == 'Expired').toList();
        _loading = false;
      });
    } catch (e) { if (mounted) setState(() => _loading = false); }
  }

  int _daysLeft(String expiry) {
    try {
      final d = DateFormat('MMM yyyy').parse(expiry);
      final end = DateTime(d.year, d.month + 1, 0);
      return end.difference(DateTime.now()).inDays.clamp(0, 9999);
    } catch (_) { return 0; }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator(color: T.teal));
    final expired = _expiring.where((m) => m.status == 'Expired').toList();
    final soon = _expiring.where((m) => m.isSoon).toList();

    return RefreshIndicator(color: T.teal, onRefresh: _load,
      child: SingleChildScrollView(physics: const AlwaysScrollableScrollPhysics(),
        child: Column(children: [
          Container(color: T.white, padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.hourglass_full_rounded, size: 18, color: T.orange),
                const SizedBox(width: 8),
                RichText(text: TextSpan(children: [
                  TextSpan(text: 'Expiry ', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.t1)),
                  TextSpan(text: 'Tracker', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.teal)),
                ])),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                _ExpiryStatCard('EXPIRED', '${expired.length}', T.red, Icons.cancel_outlined, 'Remove immediately'),
                const SizedBox(width: 10),
                _ExpiryStatCard('EXPIRING SOON', '${soon.length}', T.orange, Icons.alarm_rounded, 'Within 90 days'),
                const SizedBox(width: 10),
                FutureBuilder<List<Medicine>>(
                  future: DbService.getMedicines(),
                  builder: (_, snap) {
                    final total  = snap.data?.length ?? 0;
                    final active = total - (snap.data?.where((m) => m.status == 'Expired' || m.isSoon || m.isOut).length ?? 0);
                    return _ExpiryStatCard('ACTIVE', '${active}', T.greenD, Icons.check_circle_outlined, 'Healthy stock');
                  },
                ),
              ]),
            ]),
          ),
          const SizedBox(height: 12),

          // Expired
          Padding(padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Container(
              decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: T.border), boxShadow: kShadow),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(padding: const EdgeInsets.all(14), child: Row(children: [
                  Container(width: 8, height: 8, decoration: const BoxDecoration(color: T.red, shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Text('Expired Medicines (${expired.length})', style: GoogleFonts.nunito(fontSize: 14, fontWeight: FontWeight.w800, color: T.t1)),
                ])),
                if (expired.isEmpty)
                  Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    child: Center(child: Column(children: [
                      const Icon(Icons.check_circle_outline_rounded, size: 36, color: T.tealM),
                      const SizedBox(height: 8),
                      Text('No expired medicines ✅', style: GoogleFonts.nunito(fontSize: 13, color: T.t3)),
                    ])))
                else
                  ...expired.map((m) => _expiryRow(m, T.red, _daysLeft(m.expiry))),
              ]),
            ),
          ),
          const SizedBox(height: 12),

          // Expiring soon
          Padding(padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Container(
              decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: T.border), boxShadow: kShadow),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(padding: const EdgeInsets.all(14), child: Row(children: [
                  Container(width: 8, height: 8, decoration: const BoxDecoration(color: T.orange, shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Text('Expiring Within 90 Days (${soon.length})', style: GoogleFonts.nunito(fontSize: 14, fontWeight: FontWeight.w800, color: T.t1)),
                ])),
                Container(color: T.bg, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(children: [
                    Expanded(flex: 3, child: tCell('MEDICINE', bold: true, color: T.t3, size: 10)),
                    Expanded(flex: 2, child: tCell('BATCH', bold: true, color: T.t3, size: 10)),
                    const Expanded(child: Text('STRIPS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: T.t3))),
                    Expanded(flex: 2, child: tCell('EXPIRY', bold: true, color: T.t3, size: 10)),
                    Expanded(flex: 2, child: tCell('DAYS LEFT', bold: true, color: T.t3, size: 10)),
                  ]),
                ),
                if (soon.isEmpty)
                  Padding(padding: const EdgeInsets.all(16),
                    child: Text('No medicines expiring soon', style: GoogleFonts.nunito(fontSize: 13, color: T.t3)))
                else
                  ...soon.map((m) => _expiryRow(m, T.orange, _daysLeft(m.expiry))),
                const SizedBox(height: 8),
              ]),
            ),
          ),
          const SizedBox(height: 24),
        ]),
      ),
    );
  }

  Widget _expiryRow(Medicine m, Color col, int days) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    child: Row(children: [
      Expanded(flex: 3, child: Text(m.name, style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700, color: T.t1), overflow: TextOverflow.ellipsis)),
      Expanded(flex: 2, child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: T.blueL, borderRadius: BorderRadius.circular(5)),
        child: Text(m.batch.length > 8 ? m.batch.substring(0,8) : m.batch,
            style: GoogleFonts.nunito(fontSize: 10, fontWeight: FontWeight.w700, color: T.blue)),
      )),
      Expanded(child: Text('${m.strips}', style: GoogleFonts.nunito(fontSize: 12))),
      Expanded(flex: 2, child: Text(m.expiry, style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700, color: col))),
      Expanded(flex: 2, child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: col.withOpacity(.1), borderRadius: BorderRadius.circular(20)),
        child: Text('$days days', style: GoogleFonts.nunito(fontSize: 10.5, fontWeight: FontWeight.w700, color: col)),
      )),
    ]),
  );
}

class _ExpiryStatCard extends StatelessWidget {
  final String label, value; final Color color; final IconData icon; final String sub;
  const _ExpiryStatCard(this.label, this.value, this.color, this.icon, this.sub);
  @override
  Widget build(BuildContext context) => Expanded(child: Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(.3)), boxShadow: kShadow),
    child: Column(children: [
      Icon(icon, size: 20, color: color), const SizedBox(height: 6),
      Text(label, style: GoogleFonts.nunito(fontSize: 9, fontWeight: FontWeight.w700, color: T.t3, letterSpacing: .4), textAlign: TextAlign.center),
      Text(value, style: GoogleFonts.nunito(fontSize: 26, fontWeight: FontWeight.w800, color: color)),
      Text(sub, style: GoogleFonts.nunito(fontSize: 9.5, color: T.t3), textAlign: TextAlign.center),
    ]),
  ));
}

// ═══════════════════════════════════════════════════════════════
// OUT OF STOCK SCREEN
// ═══════════════════════════════════════════════════════════════
class OutOfStockScreen extends StatefulWidget {
  const OutOfStockScreen({super.key});
  @override
  State<OutOfStockScreen> createState() => _OutOfStockScreenState();
}

class _OutOfStockScreenState extends State<OutOfStockScreen> {
  List<Medicine> _oos = [];
  bool _loading = true;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final data = await DbService.getOutOfStock();
      if (mounted) setState(() { _oos = data; _loading = false; });
    } catch (e) { if (mounted) setState(() => _loading = false); }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Container(color: T.white, padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.block_rounded, size: 18, color: T.red), const SizedBox(width: 8),
              RichText(text: TextSpan(children: [
                TextSpan(text: 'Out of ', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.t1)),
                TextSpan(text: 'Stock', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.teal)),
              ])),
            ]),
            const SizedBox(height: 2),
            Text('Reorder List (${_oos.length} medicines)', style: GoogleFonts.nunito(fontSize: 12, color: T.t3)),
          ])),
          SPBtn(label: 'Export', icon: Icons.download_outlined, outlined: true, small: true,
            onTap: () async {
              await _exportCsv('out_of_stock', ['Name','Category','Batch','MRP','Cost','Expiry'],
                  _oos.map((m) => [m.name,m.category,m.batch,'${m.mrp}','${m.cost}',m.expiry]).toList(), context);
            }),
        ]),
      ),
      if (_loading) const Expanded(child: Center(child: CircularProgressIndicator(color: T.teal)))
      else if (_oos.isEmpty)
        Expanded(child: kEmpty('All medicines in stock!', icon: Icons.inventory_2_outlined))
      else
        Expanded(child: RefreshIndicator(color: T.teal, onRefresh: _load,
          child: SingleChildScrollView(physics: const AlwaysScrollableScrollPhysics(),
            child: SingleChildScrollView(scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(12),
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(T.bg),
                headingTextStyle: GoogleFonts.nunito(fontSize: 10, fontWeight: FontWeight.w800, color: T.t3),
                columns: const [
                  DataColumn(label: Text('MEDICINE')), DataColumn(label: Text('CATEGORY')),
                  DataColumn(label: Text('BATCH')), DataColumn(label: Text('MRP'), numeric: true),
                  DataColumn(label: Text('LAST COST'), numeric: true), DataColumn(label: Text('EXPIRY')),
                ],
                rows: _oos.map((m) => DataRow(cells: [
                  DataCell(Text(m.name, style: GoogleFonts.nunito(fontWeight: FontWeight.w700, color: T.t1))),
                  DataCell(Text(m.category)),
                  DataCell(Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(color: T.blueL, borderRadius: BorderRadius.circular(6)),
                    child: Text(m.batch, style: GoogleFonts.nunito(fontSize: 10.5, fontWeight: FontWeight.w700, color: T.blue)),
                  )),
                  DataCell(Text(_fmt(m.mrp), style: GoogleFonts.nunito(fontWeight: FontWeight.w700))),
                  DataCell(Text(_fmt(m.cost), style: GoogleFonts.nunito(color: T.t3))),
                  DataCell(Text(m.expiry)),
                ])).toList(),
              ),
            ),
          ),
        )),
    ]);
  }
}

// ═══════════════════════════════════════════════════════════════
// INVOICE SCREEN
// ═══════════════════════════════════════════════════════════════
class InvoiceScreen extends StatefulWidget {
  const InvoiceScreen({super.key});
  @override
  State<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends State<InvoiceScreen> {
  bool _isStrips = true, _addToCredit = false, _saving = false;
  final _patientC = TextEditingController();
  final _phoneC = TextEditingController();
  final _doctorC = TextEditingController();
  final _dateC = TextEditingController(text: DateFormat('dd-MM-yyyy').format(DateTime.now()));
  int _rows = 1;
  final List<_InvRow> _invRows = [];
  List<Medicine> _stock = [];

  @override
  void initState() {
    super.initState();
    _addInvRow();
    _loadStock();
  }

  Future<void> _loadStock() async {
    try {
      final meds = await DbService.getMedicines();
      if (mounted) setState(() => _stock = meds.where((m) => !m.isOut).toList());
    } catch (_) {}
  }

  void _addInvRow() {
    _invRows.add(_InvRow());
    setState(() => _rows = _invRows.length);
  }

  double get _subtotal => _invRows.fold(0, (s, r) => s + r.total);
  double get _totalGst => _invRows.fold(0, (s, r) => s + r.gstAmt);
  double get _grand => _subtotal;

  @override
  void dispose() {
    _patientC.dispose(); _phoneC.dispose(); _doctorC.dispose(); _dateC.dispose();
    for (final row in _invRows) { row.nameC.dispose(); row.batchC.dispose(); row.qtyC.dispose(); row.mrpC.dispose(); row.discC.dispose(); }
    super.dispose();
  }

  void _showPrinterOptions() {
    final validRows = _invRows.where((r) => r.nameC.text.isNotEmpty).toList();
    if (validRows.isEmpty) { _snack(context, 'Add medicines first', error: true); return; }
    final invNum = 'INV-PREVIEW-${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}';
    PrinterSheet.show(context, onPrint: (svc) => svc.printInvoice(
      invNumber:   invNum,
      patientName: _patientC.text.isEmpty ? 'Patient' : _patientC.text,
      doctorName:  _doctorC.text.isEmpty  ? 'NA' : _doctorC.text,
      date:        _dateC.text,
      items: validRows.map((r) => {
        'medicine_name': r.nameC.text, 'batch': r.batchC.text,
        'qty': r.qty.toInt(), 'mrp': r.mrp,
        'discount': r.disc, 'amount': r.total,
      }).toList(),
      total: _grand,
      gst:   _totalGst,
      phone: _phoneC.text,
    ));
  }

  void _showUpgradeDialog() {
    showDialog(context: context, builder: (_) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(children: [
        const Icon(Icons.workspace_premium_rounded, color: Color(0xFF7C5CBF), size: 22),
        const SizedBox(width: 8),
        Text('Invoice Limit Reached', style: GoogleFonts.nunito(fontWeight: FontWeight.w800, fontSize: 16)),
      ]),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Free plan allows ${AppConfig.freePlanInvoiceLimit} invoices per month. '
            'Upgrade to Pro for unlimited invoices + credit ledger + reports.',
            style: GoogleFonts.nunito(fontSize: 13, color: const Color(0xFF64748b), height: 1.5)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context),
            child: Text('Later', style: GoogleFonts.nunito(color: const Color(0xFF64748b)))),
        ElevatedButton(
          onPressed: () {
            Navigator.pop(context);
            Navigator.push(context, MaterialPageRoute(
                builder: (_) => const PaymentScreen(initialPlan: 'pro')));
          },
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF7C5CBF), foregroundColor: Colors.white),
          child: Text('Upgrade to Pro  ₹100/mo', style: GoogleFonts.nunito(fontWeight: FontWeight.w800, fontSize: 13)),
        ),
      ],
    ));
  }

  Future<void> _saveInvoice() async {
    if (_patientC.text.isEmpty) { _snack(context, 'Patient name is required', error: true); return; }
    if (_invRows.every((r) => r.nameC.text.isEmpty)) { _snack(context, 'Add at least one medicine', error: true); return; }

    // Fix 12: Check invoice limit for free plan
    final canCreate = await SubscriptionService.canCreateInvoice();
    if (!canCreate) {
      _showUpgradeDialog();
      return;
    }

    setState(() => _saving = true);
    try {
      final invNum = 'INV-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
      final items = _invRows.where((r) => r.nameC.text.isNotEmpty).map((r) => {
        'medicine_name': r.nameC.text, 'batch': r.batchC.text,
        'qty': int.tryParse(r.qtyC.text) ?? 1,
        'mrp': double.tryParse(r.mrpC.text) ?? 0,
        'discount': double.tryParse(r.discC.text) ?? 0,
        'gst_pct': r.gstPct, 'amount': r.total,
      }).toList();
      await DbService.saveInvoice({
        'invoice_number': invNum, 'patient_name': _patientC.text.trim(),
        'doctor_name': _doctorC.text.isEmpty ? 'NA' : _doctorC.text.trim(),
        'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
        'item_count': items.length, 'total': _grand,
        'gst_amount': _totalGst,
        'status': _addToCredit ? 'Credit' : 'Active',
      }, items, addToCredit: _addToCredit, phone: _phoneC.text.trim());
      _snack(context, 'Invoice $invNum saved');
      await SubscriptionService.incrementInvoiceCount(); // Fix 12: track usage
      await _generatePdf(invNum);
      if (mounted) setState(() { _invRows.clear(); _addInvRow(); _patientC.clear(); _doctorC.clear(); });
    } catch (e) { if (mounted) _snack(context, '$e', error: true); }
    finally { if (mounted) setState(() => _saving = false); }
  }

  // ── Fix 3+4: Generate PDF matching exact invoice layout from attachment
  Future<void> _generatePdf(String invNum) async {
    final validRows = _invRows.where((r) => r.nameC.text.isNotEmpty).toList();

    // Build invoice data model
    final invoiceData = _InvoiceData(
      invNumber:   invNum,
      date:        _dateC.text,
      patientName: _patientC.text,
      phone:       _phoneC.text,
      doctorName:  _doctorC.text.isEmpty ? 'NA' : _doctorC.text,
      rows:        validRows,
      subtotal:    _subtotal - _totalGst,
      totalGst:    _totalGst,
      grand:       _grand,
    );

    // Check if thermal printer is connected
    final printer = PrinterService();
    if (printer.isConnected) {
      // Print to thermal printer
      final ok = await printer.printInvoice(
        invNumber:   invNum,
        patientName: _patientC.text,
        doctorName:  invoiceData.doctorName,
        date:        _dateC.text,
        items: validRows.map((r) => {
          'medicine_name': r.nameC.text,
          'batch':         r.batchC.text,
          'qty':           r.qty.toInt(),
          'mrp':           r.mrp,
          'discount':      r.disc,
          'amount':        r.total,
        }).toList(),
        total: _grand,
        gst:   _totalGst,
        phone: _phoneC.text,
      );
      if (ok && mounted) _snack(context, 'Printed to ${printer.connectedName}');
      return;
    }

    // Generate A4 PDF — exact match to web app invoice layout
    final doc    = pw.Document();

    // Compute totals
    double totalSaved = 0;
    for (final r in validRows) { totalSaved += (r.mrp * r.qty) - r.total; }
    final baseAmt  = _grand - _totalGst;

    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(30, 30, 30, 30),
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [

          // ── 1. HEADER ──────────────────────────────────────────
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Left: Shop info
              pw.Expanded(child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(AppConfig.shopName,
                      style: pw.TextStyle(fontSize: 22,
                          fontWeight: pw.FontWeight.bold, color: cDark)),
                  pw.SizedBox(height: 4),
                  pw.Text(AppConfig.shopAddress,
                      style: pw.TextStyle(fontSize: 9, color: cGrey)),
                  pw.SizedBox(height: 1),
                  pw.Text('Phone: ${AppConfig.shopPhone}',
                      style: pw.TextStyle(fontSize: 9, color: cGrey)),
                  pw.SizedBox(height: 1),
                  pw.Text('DL: ${AppConfig.drugLicense}',
                      style: pw.TextStyle(fontSize: 9, color: cGrey)),
                ],
              )),
              // Right: StockPharm 360 logo box
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: cTeal, width: 1.5),
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Container(
                      width: 28, height: 28,
                      decoration: pw.BoxDecoration(
                        borderRadius: pw.BorderRadius.circular(14),
                        border: pw.Border.all(color: cTeal, width: 2),
                      ),
                      child: pw.Center(child: pw.Text('Rx',
                          style: pw.TextStyle(fontSize: 10,
                              fontWeight: pw.FontWeight.bold, color: cTeal))),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
                      pw.Text('StockPharm',
                          style: pw.TextStyle(fontSize: 11,
                              fontWeight: pw.FontWeight.bold, color: cDark)),
                    ]),
                    pw.Text('360',
                        style: pw.TextStyle(fontSize: 11,
                            fontWeight: pw.FontWeight.bold, color: cTeal)),
                  ],
                ),
              ),
            ],
          ),

          pw.SizedBox(height: 12),

          // ── 2. TAX INVOICE BANNER ──────────────────────────────
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(vertical: 8),
            decoration: pw.BoxDecoration(
              color: cTeal,
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Center(child: pw.Text('TAX INVOICE',
                style: pw.TextStyle(
                    fontSize: 13, fontWeight: pw.FontWeight.bold,
                    color: cWhite, letterSpacing: 2))),
          ),

          pw.SizedBox(height: 12),

          // ── 3. INVOICE NO + PATIENT boxes ─────────────────────
          pw.Row(children: [
            // Invoice No box
            pw.Expanded(child: pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300, width: .8),
                borderRadius: pw.BorderRadius.circular(5),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('INVOICE NO.',
                      style: pw.TextStyle(fontSize: 8, color: cTeal,
                          fontWeight: pw.FontWeight.bold, letterSpacing: 1)),
                  pw.SizedBox(height: 5),
                  pw.Text(invNum,
                      style: pw.TextStyle(fontSize: 16,
                          fontWeight: pw.FontWeight.bold, color: cDark)),
                  pw.SizedBox(height: 4),
                  pw.Text('Date: ${_dateC.text}',
                      style: pw.TextStyle(fontSize: 9, color: cGrey)),
                ],
              ),
            )),
            pw.SizedBox(width: 12),
            // Patient box
            pw.Expanded(child: pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300, width: .8),
                borderRadius: pw.BorderRadius.circular(5),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('PATIENT',
                      style: pw.TextStyle(fontSize: 8, color: cTeal,
                          fontWeight: pw.FontWeight.bold, letterSpacing: 1)),
                  pw.SizedBox(height: 5),
                  pw.Text(_patientC.text,
                      style: pw.TextStyle(fontSize: 16,
                          fontWeight: pw.FontWeight.bold, color: cDark)),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    [
                      if (_phoneC.text.isNotEmpty)  'Ph: ${_phoneC.text}',
                      if (_doctorC.text.isNotEmpty) 'Dr. ${_doctorC.text}',
                    ].join('  |  '),
                    style: pw.TextStyle(fontSize: 9, color: cGrey),
                  ),
                ],
              ),
            )),
          ]),

          pw.SizedBox(height: 12),

          // ── 4. MEDICINE TABLE ──────────────────────────────────
          pw.Table(
            columnWidths: {
              0: const pw.FixedColumnWidth(20),    // #
              1: const pw.FlexColumnWidth(3.2),     // Medicine Name
              2: const pw.FlexColumnWidth(1.6),     // Batch
              3: const pw.FixedColumnWidth(46),     // Expiry
              4: const pw.FixedColumnWidth(50),     // Qty
              5: const pw.FixedColumnWidth(55),     // MRP
              6: const pw.FixedColumnWidth(32),     // GST%
              7: const pw.FixedColumnWidth(60),     // Saved
              8: const pw.FixedColumnWidth(60),     // Amount
            },
            children: [
              // Header row
              pw.TableRow(
                decoration: pw.BoxDecoration(color: cTeal),
                children: [
                  for (final h in ['#','Medicine Name','Batch','Expiry',
                                   'Qty','MRP','GST%','Saved','Amount'])
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 5, vertical: 7),
                      child: pw.Text(h,
                          style: pw.TextStyle(fontSize: 8.5,
                              fontWeight: pw.FontWeight.bold,
                              color: cWhite)),
                    ),
                ],
              ),
              // Data rows
              ...validRows.asMap().entries.map((entry) {
                final idx  = entry.key;
                final r    = entry.value;
                final saved = (r.mrp * r.qty - r.total).abs();
                final bg   = idx.isOdd ? cTealL : cWhite;
                return pw.TableRow(
                  decoration: pw.BoxDecoration(color: bg),
                  children: [
                    // #
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 5, vertical: 9),
                      child: pw.Text('${idx + 1}',
                          style: pw.TextStyle(fontSize: 9, color: cGrey)),
                    ),
                    // Medicine Name — bold
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 5, vertical: 9),
                      child: pw.Text(r.nameC.text,
                          style: pw.TextStyle(fontSize: 9,
                              fontWeight: pw.FontWeight.bold,
                              color: cDark)),
                    ),
                    // Batch
                    _pdfTblCell(r.batchC.text, cGrey, 9),
                    // Expiry
                    _pdfTblCell(r.selectedMed?.expiry ?? '', cGrey, 9),
                    // Qty
                    _pdfTblCell(
                        '${r.qty.toStringAsFixed(0)} strips',
                        cDark, 9),
                    // MRP
                    _pdfTblCell(
                        'Rs.${r.mrp.toStringAsFixed(2)}',
                        cDark, 9),
                    // GST%
                    _pdfTblCell(
                        '${r.gstPct.toStringAsFixed(0)}%',
                        cGrey, 9),
                    // Saved — red
                    _pdfTblCell(
                        '-Rs.${saved.toStringAsFixed(2)}',
                        cRed, 9),
                    // Amount — teal bold
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 5, vertical: 9),
                      child: pw.Text(
                          'Rs.${r.total.toStringAsFixed(2)}',
                          style: pw.TextStyle(fontSize: 9,
                              fontWeight: pw.FontWeight.bold,
                              color: cTeal)),
                    ),
                  ],
                );
              }),
            ],
          ),

          pw.SizedBox(height: 16),

          // ── 5. AMOUNT IN WORDS + TOTALS BOX ───────────────────
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Left: amount in words
              pw.Expanded(child: pw.Padding(
                padding: const pw.EdgeInsets.only(top: 4, right: 16),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Amount in words:',
                        style: pw.TextStyle(fontSize: 9, color: cGrey)),
                    pw.SizedBox(height: 5),
                    pw.Text(_pdfAmountInWords(_grand),
                        style: pw.TextStyle(
                            fontSize: 10,
                            fontWeight: pw.FontWeight.bold,
                            color: cDark)),
                  ],
                ),
              )),
              // Right: totals box
              pw.Container(
                width: 230,
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(
                      color: PdfColors.grey300, width: .8),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Column(children: [
                  _pdfTotLine('Base Amount (excl. GST):',
                      'Rs.${baseAmt.toStringAsFixed(2)}',
                      cGrey, cDark, false),
                  pw.Divider(color: PdfColors.grey300, height: .5),
                  _pdfTotLine('Total GST:',
                      'Rs.${_totalGst.toStringAsFixed(2)}',
                      cGrey, cDark, false),
                  pw.Divider(color: PdfColors.grey300, height: .5),
                  _pdfTotLine('Adjustment:', 'Rs.0.00',
                      cGrey, cDark, false),
                  pw.Divider(color: PdfColors.grey300, height: .5),
                  // Total Savings — orange label, red value
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    child: pw.Row(
                      mainAxisAlignment:
                          pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('Total Savings:',
                            style: pw.TextStyle(
                                fontSize: 9, color: cOrange)),
                        pw.Text(
                            '-Rs.${totalSaved.toStringAsFixed(2)}',
                            style: pw.TextStyle(
                                fontSize: 9,
                                fontWeight: pw.FontWeight.bold,
                                color: cRed)),
                      ],
                    ),
                  ),
                  // Grand Total — green background
                  pw.Container(
                    decoration: pw.BoxDecoration(
                      color: cTeal,
                      borderRadius: const pw.BorderRadius.only(
                        bottomLeft: pw.Radius.circular(3),
                        bottomRight: pw.Radius.circular(3),
                      ),
                    ),
                    padding: const pw.EdgeInsets.symmetric(
                        horizontal: 10, vertical: 9),
                    child: pw.Row(
                      mainAxisAlignment:
                          pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('GRAND TOTAL',
                            style: pw.TextStyle(
                                fontSize: 12,
                                fontWeight: pw.FontWeight.bold,
                                color: cWhite)),
                        pw.Text(
                            'Rs.${_grand.toStringAsFixed(2)}',
                            style: pw.TextStyle(
                                fontSize: 14,
                                fontWeight: pw.FontWeight.bold,
                                color: cWhite)),
                      ],
                    ),
                  ),
                ]),
              ),
            ],
          ),

          pw.Spacer(),

          // ── 6. FOOTER ──────────────────────────────────────────
          pw.Divider(color: PdfColors.grey300, height: 1),
          pw.SizedBox(height: 6),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Medicines once sold are not returned '
                'without valid prescription / reason.',
                style: pw.TextStyle(fontSize: 7.5, color: cGrey),
              ),
              pw.Text('Authorised Signatory',
                  style: pw.TextStyle(
                      fontSize: 8,
                      fontWeight: pw.FontWeight.bold,
                      color: cDark)),
            ],
          ),
          pw.SizedBox(height: 6),
          pw.Center(child: pw.Text(
            'Thank you for your trust  •  Get Well Soon  '
            '•  Powered by StockPharm 360',
            style: pw.TextStyle(fontSize: 8, color: cTeal),
          )),
        ],
      ),
    ));

    await Printing.sharePdf(bytes: await doc.save(), filename: '$invNum.pdf');
  }

  // ── PDF helper: table cell
  // ── PDF table cell helper
pw.Widget _tblCell(String text, PdfColor color, double size) =>
  pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 9),
    child: pw.Text(text, style: pw.TextStyle(fontSize: size, color: color)));

// ── PDF totals line helper
pw.Widget _totLine(String label, String value,
    PdfColor lc, PdfColor vc, bool bold) =>
  pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label, style: pw.TextStyle(fontSize: 9, color: lc,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        pw.Text(value, style: pw.TextStyle(fontSize: 9, color: vc,
            fontWeight: pw.FontWeight.bold)),
      ]));

// ── PDF helper: total row ─────────────────────────────────────
pw.Widget _pdfTotRow(String label, String value, PdfColor lc, PdfColor vc) =>
  pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Text(label, style: pw.TextStyle(fontSize: 9, color: lc)),
      pw.Text(value, style: pw.TextStyle(fontSize: 9, color: vc, fontWeight: pw.FontWeight.bold)),
    ]));

pw.Widget _pdfTotRowColored(String label, String value, PdfColor lc, PdfColor vc) =>
  pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Text(label, style: pw.TextStyle(fontSize: 9, color: lc)),
      pw.Text(value, style: pw.TextStyle(fontSize: 9, color: vc, fontWeight: pw.FontWeight.bold)),
    ]));

pw.Widget _divider() => pw.Divider(color: PdfColors.grey300, height: 1);


pw.Widget _cell(String text, {bool bold = false, PdfColor? color}) =>
    pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
      child: pw.Text(text,
          style: pw.TextStyle(fontSize: 8.5,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              color: color ?? PdfColor.fromHex('#1A2E24'))));

  pw.Widget _summaryRow(String l, String v, PdfColor lc, PdfColor vc, {bool bigRight = false}) =>
    pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 3), child: pw.Row(children: [
      pw.Expanded(child: pw.Text(l, style: pw.TextStyle(fontSize: bigRight ? 10 : 9, color: lc,
          fontWeight: bigRight ? pw.FontWeight.bold : pw.FontWeight.normal))),
      pw.Text(v, style: pw.TextStyle(fontSize: bigRight ? 12 : 9,
          fontWeight: bigRight ? pw.FontWeight.bold : pw.FontWeight.normal, color: vc)),
    ]));

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            RichText(text: TextSpan(children: [
              TextSpan(text: 'Generate ', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.t1)),
              TextSpan(text: 'Invoice', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.teal)),
            ])),
            Text('Create a GST tax invoice', style: GoogleFonts.nunito(fontSize: 12, color: T.t3)),
          ])),
          Container(padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(color: T.bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: T.border)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _ToggleBtn('Strips', _isStrips, () => setState(() => _isStrips = true)),
              _ToggleBtn('Tablets', !_isStrips, () => setState(() => _isStrips = false)),
            ])),
        ]),
        const SizedBox(height: 12),

        // Patient details
        Container(
          decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(12),
              border: Border.all(color: T.border), boxShadow: kShadow),
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.person_outline_rounded, size: 15, color: T.teal), const SizedBox(width: 6),
              Text('Patient & Invoice Details', style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w800, color: T.t1)),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: _Fld('PATIENT NAME *', 'Full name', ctrl: _patientC)),
              const SizedBox(width: 10),
              Expanded(child: _Fld('WHATSAPP NUMBER', '10-digit mobile', ctrl: _phoneC, num: true)),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _Fld('DOCTOR NAME', 'Prescribing doctor', ctrl: _doctorC)),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('INVOICE DATE *', style: GoogleFonts.nunito(fontSize: 10, fontWeight: FontWeight.w800, color: T.t3)),
                const SizedBox(height: 4),
                GestureDetector(
                  onTap: () async {
                    final d = await _pickDate(context);
                    if (d != null) setState(() => _dateC.text = DateFormat('dd-MM-yyyy').format(d));
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    decoration: BoxDecoration(color: T.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: T.border)),
                    child: Row(children: [
                      Expanded(child: Text(_dateC.text, style: GoogleFonts.nunito(fontSize: 13, color: T.t1))),
                      const Icon(Icons.calendar_today_outlined, size: 15, color: T.t3),
                    ]),
                  ),
                ),
              ])),
            ]),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () => setState(() => _addToCredit = !_addToCredit),
              child: Row(children: [
                Checkbox(value: _addToCredit, onChanged: (v) => setState(() => _addToCredit = v!),
                    activeColor: T.teal, side: const BorderSide(color: T.border2)),
                const Icon(Icons.account_balance_wallet_outlined, size: 14, color: T.t3), const SizedBox(width: 6),
                Text('Add to Customer Credit Account', style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w600, color: T.t2)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 12),

        // Medicine table
        Container(
          decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(12),
              border: Border.all(color: T.border), boxShadow: kShadow),
          child: Column(children: [
            SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(12),
              child: Column(children: [
                Container(color: T.bg, padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                  child: Row(children: [
                    for (final h in ['MEDICINE','BATCH','QTY','MRP/UNIT','GST%','DISC%','BASE','GST AMT','TOTAL',''])
                      SizedBox(width: h == 'MEDICINE' ? 130 : h == '' ? 32 : 72,
                        child: Text(h, style: GoogleFonts.nunito(fontSize: 9.5, fontWeight: FontWeight.w800, color: T.t3))),
                  ]),
                ),
                for (int i = 0; i < _invRows.length; i++)
                  _invRows[i].buildRow(context, _isStrips, _stock, () {
                    if (_invRows.length > 1) setState(() { _invRows.removeAt(i); _rows = _invRows.length; });
                  }, () => setState(() {})),
              ]),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
              child: Row(children: [
                TextButton.icon(onPressed: _addInvRow,
                  icon: const Icon(Icons.add_rounded, size: 16, color: T.teal),
                  label: Text('+ Medicine', style: GoogleFonts.nunito(fontSize: 12.5, fontWeight: FontWeight.w700, color: T.teal))),
                const Spacer(),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  _flTotRow('SUBTOTAL', _fmt(_subtotal - _totalGst), T.t3, T.t1),
                  _flTotRow('GST', _fmt(_totalGst), T.t3, T.red),
                  _flTotRow('GRAND TOTAL', _fmt(_grand), T.t1, T.teal, big: true),
                ]),
              ]),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Column(children: [
                SizedBox(width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _saving ? null : _saveInvoice,
                    icon: _saving ? const SizedBox(width: 14, height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: T.sidebarActive))
                        : const Icon(Icons.picture_as_pdf_rounded, size: 16),
                    label: Text(_saving ? 'Saving...' : 'Save & Download PDF',
                        style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(height: 8),
                // Fix 3: Bluetooth print button
                SizedBox(width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _showPrinterOptions(),
                    icon: const Icon(Icons.print_rounded, size: 16, color: T.teal),
                    label: Text('Print via Bluetooth Printer',
                        style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w700, color: T.teal)),
                    style: OutlinedButton.styleFrom(foregroundColor: T.teal,
                        side: const BorderSide(color: T.teal),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 12)),
                  ),
                ),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 24),
      ]),
    );
  }
}

Widget _flTotRow(String l, String v, Color lc, Color vc, {bool big = false}) =>
    Row(children: [
      Text(l, style: GoogleFonts.nunito(fontSize: big ? 12 : 11, fontWeight: FontWeight.w700, color: lc)),
      const SizedBox(width: 16),
      Text(v, style: GoogleFonts.nunito(fontSize: big ? 16 : 13, fontWeight: FontWeight.w800, color: vc)),
    ]);

class _InvRow {
  final nameC = TextEditingController();
  final batchC = TextEditingController();
  final qtyC   = TextEditingController(text: '1');
  final mrpC   = TextEditingController();
  final discC  = TextEditingController(text: '0');
  double gstPct = 5;
  Medicine? selectedMed;

  double get mrp    => double.tryParse(mrpC.text) ?? 0;
  double get qty    => double.tryParse(qtyC.text) ?? 1;
  double get disc   => double.tryParse(discC.text) ?? 0;
  double get base   => (mrp / (1 + gstPct / 100)) * qty * (1 - disc / 100);
  double get gstAmt => base * gstPct / 100;
  double get total  => base + gstAmt;

  void fillFromMedicine(Medicine m) {
    selectedMed = m;
    nameC.text  = m.name;
    batchC.text = m.batch;
    mrpC.text   = m.mrp.toStringAsFixed(2);
    gstPct      = double.tryParse(m.gst.replaceAll('%', '')) ?? 5;
  }

  Widget buildRow(BuildContext ctx, bool strips, List<Medicine> stock,
      VoidCallback onRemove, VoidCallback onChange) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [

        // ── Medicine name with autocomplete ──────────────────────
        SizedBox(width: 160, child: _MedAutoComplete(
          ctrl:     nameC,
          stock:    stock,
          onSelect: (m) { fillFromMedicine(m); onChange(); },
          onChange: (v) { if (v.isEmpty) { selectedMed = null; } onChange(); },
        )),

        // Batch (auto-filled, still editable)
        SizedBox(width: 80, child: _tblCell(batchC, 80, 'Batch')),

        // Qty
        SizedBox(width: 60, child: _tblCell(qtyC, 60, '1', num: true, onChange: (_) => onChange())),

        // MRP
        SizedBox(width: 72, child: _tblCell(mrpC, 72, '0.00', num: true, onChange: (_) => onChange())),

        // GST dropdown
        SizedBox(width: 72, child: DropdownButtonHideUnderline(child: Container(
          width: 68, margin: const EdgeInsets.only(left: 4),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(border: Border.all(color: T.border),
              borderRadius: BorderRadius.circular(8), color: T.bg),
          child: DropdownButton<double>(
            value: gstPct,
            style: GoogleFonts.nunito(fontSize: 12, color: T.t2),
            items: [0.0, 5.0, 12.0, 18.0].map((g) =>
                DropdownMenuItem(value: g, child: Text('${g.toStringAsFixed(0)}%'))).toList(),
            onChanged: (v) { gstPct = v ?? 5; onChange(); }),
        ))),

        // Discount
        SizedBox(width: 60, child: _tblCell(discC, 60, '0', num: true, onChange: (_) => onChange())),

        // Calculated read-only fields
        SizedBox(width: 72, child: _readCell(_fmt(base))),
        SizedBox(width: 72, child: _readCell(_fmt(gstAmt))),
        SizedBox(width: 72, child: _readCell(_fmt(total), bold: true)),

        // Remove button
        SizedBox(width: 32, child: IconButton(
          icon: const Icon(Icons.close_rounded, size: 14, color: T.red),
          onPressed: onRemove,
          padding: EdgeInsets.zero, constraints: const BoxConstraints())),
      ]),
    );
  }
}

// ── Medicine autocomplete widget ─────────────────────────────────
class _MedAutoComplete extends StatefulWidget {
  final TextEditingController ctrl;
  final List<Medicine> stock;
  final ValueChanged<Medicine> onSelect;
  final ValueChanged<String> onChange;

  const _MedAutoComplete({
    required this.ctrl, required this.stock,
    required this.onSelect, required this.onChange,
  });

  @override
  State<_MedAutoComplete> createState() => _MedAutoCompleteState();
}

class _MedAutoCompleteState extends State<_MedAutoComplete> {
  List<Medicine> _suggestions = [];
  final _focusNode = FocusNode();
  bool _showDrop = false;
  OverlayEntry? _overlay;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      if (!_focusNode.hasFocus) _hideDrop();
    });
  }

  void _onChanged(String q) {
    widget.onChange(q);
    if (q.isEmpty) { _hideDrop(); return; }
    final lower = q.toLowerCase();
    final matches = widget.stock
        .where((m) => m.name.toLowerCase().contains(lower) ||
                      m.batch.toLowerCase().contains(lower))
        .take(6)
        .toList();
    setState(() => _suggestions = matches);
    if (matches.isNotEmpty) _showDropdown();
    else _hideDrop();
  }

  void _showDropdown() {
    _hideDrop();
    if (!mounted) return;
    final rb = context.findRenderObject() as RenderBox?;
    if (rb == null) return;
    final offset = rb.localToGlobal(Offset.zero);
    final size   = rb.size;

    _overlay = OverlayEntry(builder: (_) => Positioned(
      left:  offset.dx,
      top:   offset.dy + size.height + 2,
      width: 260,
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(maxHeight: 220),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: T.border),
          ),
          child: ListView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            itemCount: _suggestions.length,
            itemBuilder: (_, i) {
              final m = _suggestions[i];
              final isLast = i == _suggestions.length - 1;
              return InkWell(
                borderRadius: i == 0
                    ? const BorderRadius.vertical(top: Radius.circular(12))
                    : isLast
                        ? const BorderRadius.vertical(bottom: Radius.circular(12))
                        : BorderRadius.zero,
                onTap: () {
                  widget.onSelect(m);
                  _hideDrop();
                  _focusNode.unfocus();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    border: isLast ? null : const Border(
                        bottom: BorderSide(color: T.border, width: 0.5))),
                  child: Row(children: [
                    // Stock indicator dot
                    Container(
                      width: 6, height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: m.isOut ? T.red : m.isSoon ? T.orange : T.greenD),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      // Highlight matched part
                      _HighlightText(
                        text:    m.name,
                        query:   widget.ctrl.text,
                        style:   GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w700, color: T.t1),
                        hlStyle: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w800, color: T.teal),
                      ),
                      Text(
                        '${m.category} · Batch: ${m.batch} · ₹${m.mrp.toStringAsFixed(2)}',
                        style: GoogleFonts.nunito(fontSize: 10.5, color: T.t3),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ])),
                    const SizedBox(width: 8),
                    // Stock count badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: m.isOut ? T.redL : m.isSoon ? T.orangeL : T.tealL,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        m.isOut ? 'Out' : '${m.strips} strips',
                        style: GoogleFonts.nunito(
                          fontSize: 10, fontWeight: FontWeight.w700,
                          color: m.isOut ? T.red : m.isSoon ? T.orange : T.teal),
                      ),
                    ),
                  ]),
                ),
              );
            },
          ),
        ),
      ),
    ));
    Overlay.of(context).insert(_overlay!);
    setState(() => _showDrop = true);
  }

  void _hideDrop() {
    _overlay?.remove();
    _overlay = null;
    if (mounted) setState(() => _showDrop = false);
  }

  @override
  void dispose() {
    _hideDrop();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      margin: const EdgeInsets.only(left: 4),
      decoration: BoxDecoration(
        border: Border.all(color: _showDrop ? T.teal : T.border, width: _showDrop ? 1.5 : 1),
        borderRadius: BorderRadius.circular(8),
        color: T.bg,
      ),
      child: TextField(
        controller: widget.ctrl,
        focusNode:  _focusNode,
        onChanged:  _onChanged,
        style:      GoogleFonts.nunito(fontSize: 12, color: T.t1),
        decoration: InputDecoration(
          hintText:     'Search medicine...',
          hintStyle:    GoogleFonts.nunito(fontSize: 11.5, color: T.t4),
          border:       InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          suffixIcon: widget.ctrl.text.isNotEmpty
              ? GestureDetector(
                  onTap: () {
                    widget.ctrl.clear();
                    widget.onChange('');
                    _hideDrop();
                  },
                  child: const Icon(Icons.close_rounded, size: 14, color: T.t4))
              : const Icon(Icons.search_rounded, size: 14, color: T.t4),
        ),
      ),
    );
  }
}

// ── Highlight matching text in suggestion ─────────────────────────
class _HighlightText extends StatelessWidget {
  final String text, query;
  final TextStyle style, hlStyle;
  const _HighlightText({required this.text, required this.query,
      required this.style, required this.hlStyle});

  @override
  Widget build(BuildContext context) {
    if (query.isEmpty) return Text(text, style: style, overflow: TextOverflow.ellipsis);
    final lower   = text.toLowerCase();
    final qLower  = query.toLowerCase();
    final idx     = lower.indexOf(qLower);
    if (idx < 0) return Text(text, style: style, overflow: TextOverflow.ellipsis);
    return RichText(
      overflow: TextOverflow.ellipsis,
      text: TextSpan(children: [
        if (idx > 0) TextSpan(text: text.substring(0, idx), style: style),
        TextSpan(text: text.substring(idx, idx + qLower.length), style: hlStyle),
        if (idx + qLower.length < text.length)
          TextSpan(text: text.substring(idx + qLower.length), style: style),
      ]),
    );
  }
}

Widget _readCell(String v, {bool bold = false}) => Container(
  width: 68, height: 38, margin: const EdgeInsets.only(left: 4),
  padding: const EdgeInsets.symmetric(horizontal: 6),
  decoration: BoxDecoration(border: Border.all(color: T.border), borderRadius: BorderRadius.circular(8), color: T.bg),
  alignment: Alignment.centerLeft,
  child: Text(v, style: GoogleFonts.nunito(fontSize: 11.5, color: bold ? T.teal : T.t2, fontWeight: bold ? FontWeight.w700 : FontWeight.normal)));

class _ToggleBtn extends StatelessWidget {
  final String label; final bool active; final VoidCallback onTap;
  const _ToggleBtn(this.label, this.active, this.onTap);
  @override
  Widget build(BuildContext context) => GestureDetector(onTap: onTap,
    child: Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(color: active ? T.white : Colors.transparent,
          borderRadius: BorderRadius.circular(7), boxShadow: active ? kShadow : null),
      child: Text(label, style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700,
          color: active ? T.t1 : T.t3))));
}

class _Fld extends StatelessWidget {
  final String label, hint; final bool readOnly, num; final Widget? suffix; final TextEditingController? ctrl;
  const _Fld(this.label, this.hint, {this.readOnly = false, this.num = false, this.suffix, this.ctrl});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(label, style: GoogleFonts.nunito(fontSize: 10, fontWeight: FontWeight.w800, color: T.t3, letterSpacing: .4)),
    const SizedBox(height: 4),
    TextField(controller: ctrl, readOnly: readOnly, style: GoogleFonts.nunito(fontSize: 13),
        keyboardType: num ? TextInputType.number : TextInputType.text,
        decoration: InputDecoration(hintText: hint, suffixIcon: suffix)),
  ]);
}

// ═══════════════════════════════════════════════════════════════
// SAVED INVOICES SCREEN
// ═══════════════════════════════════════════════════════════════
class SavedInvoicesScreen extends StatefulWidget {
  const SavedInvoicesScreen({super.key});
  @override
  State<SavedInvoicesScreen> createState() => _SavedInvoicesScreenState();
}

class _SavedInvoicesScreenState extends State<SavedInvoicesScreen> {
  String _filter = 'All';
  List<Invoice> _invoices = [];
  bool _loading = true;
  DateTime? _from, _to;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final data = await DbService.getInvoices();
      if (mounted) setState(() { _invoices = data; _loading = false; });
    } catch (e) { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _printInvoice(Invoice inv) async {
    final items = await DbService.getInvoiceItems(inv.id);
    if (!mounted) return;
    PrinterSheet.show(context, onPrint: (svc) => svc.printInvoice(
      invNumber:   inv.number,
      patientName: inv.patientName,
      doctorName:  inv.doctorName,
      date:        inv.date,
      items:       items.map((i) => Map<String, dynamic>.from(i)).toList(),
      total:       inv.total,
      gst:         inv.gstAmount,
    ));
  }

  Future<void> _cancel(Invoice inv) async {
    if (!await _confirm(context, 'Cancel Invoice', 'Cancel ${inv.number}? This cannot be undone.')) return;
    try {
      // BUG 3 FIX: actually update status in DB
      await LocalDb.updateInvoice(inv.id, {'status': 'Cancelled'});
      await SyncService().enqueue('invoices', SyncOp.update, inv.id,
          {'id': inv.id, 'status': 'Cancelled'});
      _snack(context, '${inv.number} cancelled');
      _load();
    } catch (e) { _snack(context, '$e', error: true); }
  }

  Future<void> _downloadInvoice(Invoice inv) async {
    try {
      final doc   = await _buildInvoicePdf(inv);
      final bytes = await doc.save();
      await Printing.sharePdf(bytes: bytes, filename: '${inv.number}.pdf');
      if (mounted) _snack(context, 'Invoice downloaded');
    } catch (e) {
      if (mounted) _snack(context, 'Download failed: \$e', error: true);
    }
  }

  Future<void> _whatsapp(Invoice inv) async {
    // Build PDF and share as file (Fix 4)
    try {
      final doc  = await _buildInvoicePdf(inv);
      final bytes = await doc.save();
      final dir  = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/${inv.number}.pdf');
      await file.writeAsBytes(bytes);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/pdf')],
        text: '🏥 *New Charu Medicos*\nInvoice ${inv.number}\nPatient: ${inv.patientName}\nTotal: ${_fmt(inv.total)}',
      );
    } catch (e) {
      // Fallback to text if PDF fails
      final msg = '🏥 *New Charu Medicos*\nInvoice: ${inv.number}\nPatient: ${inv.patientName}\nTotal: ${_fmt(inv.total)}\nDate: ${inv.date}\n\nThank you!';
      await Share.share(msg);
    }
  }

  // Build PDF for a saved invoice (Fix 4)
  Future<pw.Document> _buildInvoicePdf(Invoice inv) async {
    final items = await DbService.getInvoiceItems(inv.id);
    final doc    = pw.Document();

    double totalSaved = 0;
    double grandTotal = inv.total;
    double gstTotal   = inv.gstAmount;
    double baseAmt    = grandTotal - gstTotal;
    for (final item in items) {
      final mrp  = (item['mrp']    as num?)?.toDouble() ?? 0;
      final qty  = (item['qty']    as num?)?.toDouble() ?? 0;
      final amt  = (item['amount'] as num?)?.toDouble() ?? 0;
      totalSaved += (mrp * qty) - amt;
    }

    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(30, 30, 30, 30),
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          // Header
          pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(AppConfig.shopName, style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: cDark)),
              pw.SizedBox(height: 4),
              pw.Text(AppConfig.shopAddress, style: pw.TextStyle(fontSize: 9, color: cGrey)),
              pw.Text('Phone: ${AppConfig.shopPhone}', style: pw.TextStyle(fontSize: 9, color: cGrey)),
              pw.Text('DL: ${AppConfig.drugLicense}',  style: pw.TextStyle(fontSize: 9, color: cGrey)),
            ])),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: pw.BoxDecoration(border: pw.Border.all(color: cTeal, width: 1.5), borderRadius: pw.BorderRadius.circular(8)),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
                pw.Text('StockPharm', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: cDark)),
                pw.Text('360', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: cTeal)),
              ]),
            ),
          ]),
          pw.SizedBox(height: 12),
          pw.Container(width: double.infinity, padding: const pw.EdgeInsets.symmetric(vertical: 8),
            decoration: pw.BoxDecoration(color: cTeal, borderRadius: pw.BorderRadius.circular(6)),
            child: pw.Center(child: pw.Text('TAX INVOICE', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: cWhite, letterSpacing: 2)))),
          pw.SizedBox(height: 12),
          pw.Row(children: [
            pw.Expanded(child: pw.Container(padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey300, width: .8), borderRadius: pw.BorderRadius.circular(5)),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text('INVOICE NO.', style: pw.TextStyle(fontSize: 8, color: cTeal, fontWeight: pw.FontWeight.bold, letterSpacing: 1)),
                pw.SizedBox(height: 5),
                pw.Text(inv.number, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: cDark)),
                pw.SizedBox(height: 4),
                pw.Text('Date: ${inv.date}', style: pw.TextStyle(fontSize: 9, color: cGrey)),
              ]))),
            pw.SizedBox(width: 12),
            pw.Expanded(child: pw.Container(padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey300, width: .8), borderRadius: pw.BorderRadius.circular(5)),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text('PATIENT', style: pw.TextStyle(fontSize: 8, color: cTeal, fontWeight: pw.FontWeight.bold, letterSpacing: 1)),
                pw.SizedBox(height: 5),
                pw.Text(inv.patientName, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: cDark)),
                pw.SizedBox(height: 4),
                pw.Text('Dr. ${inv.doctorName}', style: pw.TextStyle(fontSize: 9, color: cGrey)),
              ]))),
          ]),
          pw.SizedBox(height: 12),
          pw.Table(
            columnWidths: {0: const pw.FixedColumnWidth(20), 1: const pw.FlexColumnWidth(3.2), 2: const pw.FlexColumnWidth(1.6), 3: const pw.FixedColumnWidth(46), 4: const pw.FixedColumnWidth(50), 5: const pw.FixedColumnWidth(55), 6: const pw.FixedColumnWidth(32), 7: const pw.FixedColumnWidth(60), 8: const pw.FixedColumnWidth(60)},
            children: [
              pw.TableRow(decoration: pw.BoxDecoration(color: cTeal), children: [
                for (final h in ['#','Medicine Name','Batch','Expiry','Qty','MRP','GST%','Saved','Amount'])
                  pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 7),
                    child: pw.Text(h, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: cWhite))),
              ]),
              ...items.asMap().entries.map((e) {
                final i = e.key; final item = e.value;
                final mrp  = (item['mrp']    as num?)?.toDouble() ?? 0;
                final qty  = (item['qty']    as num?)?.toDouble() ?? 0;
                final gst  = (item['gst_pct']as num?)?.toDouble() ?? 0;
                final amt  = (item['amount'] as num?)?.toDouble() ?? 0;
                final saved = (mrp * qty - amt).abs();
                final bg = i.isOdd ? cTealL : cWhite;
                return pw.TableRow(decoration: pw.BoxDecoration(color: bg), children: [
                  _pdfTblCell('${i+1}', cGrey, 9),
                  pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 9),
                    child: pw.Text(item['medicine_name']?.toString() ?? '', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: cDark))),
                  _pdfTblCell(item['batch']?.toString() ?? '', cGrey, 9),
                  _pdfTblCell('', cGrey, 9),
                  _pdfTblCell('${qty.toStringAsFixed(0)} strips', cDark, 9),
                  _pdfTblCell('Rs.${mrp.toStringAsFixed(2)}', cDark, 9),
                  _pdfTblCell('${gst.toStringAsFixed(0)}%', cGrey, 9),
                  _pdfTblCell('-Rs.${saved.toStringAsFixed(2)}', cRed, 9),
                  pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 9),
                    child: pw.Text('Rs.${amt.toStringAsFixed(2)}', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: cTeal))),
                ]);
              }),
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Expanded(child: pw.Padding(padding: const pw.EdgeInsets.only(top: 4, right: 16),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text('Amount in words:', style: pw.TextStyle(fontSize: 9, color: cGrey)),
                pw.SizedBox(height: 5),
                pw.Text(_pdfAmountInWords(grandTotal), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: cDark)),
              ]))),
            pw.Container(width: 230,
              decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey300, width: .8), borderRadius: pw.BorderRadius.circular(4)),
              child: pw.Column(children: [
                _pdfTotLine('Base Amount (excl. GST):', 'Rs.${baseAmt.toStringAsFixed(2)}', cGrey, cDark, false),
                pw.Divider(color: PdfColors.grey300, height: .5),
                _pdfTotLine('Total GST:', 'Rs.${gstTotal.toStringAsFixed(2)}', cGrey, cDark, false),
                pw.Divider(color: PdfColors.grey300, height: .5),
                _pdfTotLine('Adjustment:', 'Rs.0.00', cGrey, cDark, false),
                pw.Divider(color: PdfColors.grey300, height: .5),
                pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                    pw.Text('Total Savings:', style: pw.TextStyle(fontSize: 9, color: cOrange)),
                    pw.Text('-Rs.${totalSaved.toStringAsFixed(2)}', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: cRed)),
                  ])),
                pw.Container(
                  decoration: pw.BoxDecoration(color: cTeal, borderRadius: const pw.BorderRadius.only(bottomLeft: pw.Radius.circular(3), bottomRight: pw.Radius.circular(3))),
                  padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                    pw.Text('GRAND TOTAL', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: cWhite)),
                    pw.Text('Rs.${grandTotal.toStringAsFixed(2)}', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: cWhite)),
                  ])),
              ])),
          ]),
          pw.Spacer(),
          pw.Divider(color: PdfColors.grey300, height: 1),
          pw.SizedBox(height: 6),
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text('Medicines once sold are not returned without valid prescription / reason.', style: pw.TextStyle(fontSize: 7.5, color: cGrey)),
            pw.Text('Authorised Signatory', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: cDark)),
          ]),
          pw.SizedBox(height: 6),
          pw.Center(child: pw.Text('Thank you for your trust  •  Get Well Soon  •  Powered by StockPharm 360', style: pw.TextStyle(fontSize: 8, color: cTeal))),
        ],
      ),
    ));
    return doc;
  }


  pw.Widget _totRow2(String label, String val, PdfColor lc, PdfColor vc, {bool bold = false}) =>
    pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text(label, style: pw.TextStyle(fontSize: 9, color: lc, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        pw.Text(val,   style: pw.TextStyle(fontSize: 9, color: vc, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
      ]));

  List<Invoice> get _filtered {
    return _invoices.where((i) {
      if (_filter != 'All' && i.status != _filter) return false;
      if (_from != null) {
        try { if (DateTime.parse(i.date).isBefore(_from!)) return false; } catch (_) {}
      }
      if (_to != null) {
        try { if (DateTime.parse(i.date).isAfter(_to!)) return false; } catch (_) {}
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    final totalRev = list.fold(0.0, (s, i) => s + i.total);
    final gst = list.fold(0.0, (s, i) => s + i.gstAmount);

    return Column(children: [
      Container(color: T.white, padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(children: [
          Row(children: [
            Expanded(child: RichText(text: TextSpan(children: [
              TextSpan(text: 'Saved ', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.t1)),
              TextSpan(text: 'Invoices', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.teal)),
            ]))),
            SPBtn(label: 'CSV', icon: Icons.download_outlined, small: true,
              onTap: () async {
                await _exportCsv('invoices', ['Invoice#','Date','Patient','Doctor','Items','GST','Total','Status'],
                    list.map((i) => [i.number,i.date,i.patientName,i.doctorName,'${i.itemCount}',_fmt(i.gstAmount),_fmt(i.total),i.status]).toList(), context);
              }),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            _InvStat('INVOICES', '${list.length}', T.teal),
            _InvStat('REVENUE', _fmt(totalRev), T.orange),
            _InvStat('GST\nCOLLECTED', _fmt(gst), T.purple),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            const Icon(Icons.date_range_outlined, size: 13, color: T.t3), const SizedBox(width: 6),
            Text('FROM:', style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700, color: T.t3)),
            const SizedBox(width: 4),
            Expanded(child: GestureDetector(
              onTap: () async { final d = await _pickDate(context, initial: _from); if (d != null) setState(() => _from = d); },
              child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: BoxDecoration(color: T.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: T.border)),
                child: Text(_from == null ? 'Any date' : DateFormat('dd-MM-yyyy').format(_from!),
                    style: GoogleFonts.nunito(fontSize: 12, color: _from == null ? T.t4 : T.t1))),
            )),
            const SizedBox(width: 6),
            Text('TO:', style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700, color: T.t3)),
            const SizedBox(width: 4),
            Expanded(child: GestureDetector(
              onTap: () async { final d = await _pickDate(context, initial: _to); if (d != null) setState(() => _to = d); },
              child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: BoxDecoration(color: T.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: T.border)),
                child: Text(_to == null ? 'Any date' : DateFormat('dd-MM-yyyy').format(_to!),
                    style: GoogleFonts.nunito(fontSize: 12, color: _to == null ? T.t4 : T.t1))),
            )),
            if (_from != null || _to != null) ...[
              const SizedBox(width: 6),
              GestureDetector(onTap: () => setState(() { _from = null; _to = null; }),
                child: const Icon(Icons.clear_rounded, size: 18, color: T.t3)),
            ],
          ]),
          const SizedBox(height: 8),
          SingleChildScrollView(scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final f in ['All','Active','Cancelled','Credit'])
                GestureDetector(
                  onTap: () => setState(() => _filter = f),
                  child: Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: _filter == f ? T.sidebarBg : T.bg,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: _filter == f ? T.sidebarBg : T.border)),
                    child: Text(f, style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700,
                        color: _filter == f ? T.sidebarActive : T.t2)),
                  ),
                ),
            ]),
          ),
        ]),
      ),
      if (_loading) const Expanded(child: Center(child: CircularProgressIndicator(color: T.teal)))
      else if (list.isEmpty) Expanded(child: kEmpty('No invoices found'))
      else Expanded(child: RefreshIndicator(color: T.teal, onRefresh: _load,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          itemCount: list.length,
          itemBuilder: (_, i) {
            final inv = list[i];
            Color sc = inv.status == 'Credit' ? T.orange : inv.status == 'Active' ? T.greenD : T.red;
            // Fix 7: whole card is tappable → shows detail sheet
            return GestureDetector(
              onTap: () => _showInvoiceDetail(inv),
              child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: T.border), boxShadow: kShadow),
              child: Column(children: [
                Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(inv.number, style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w800, color: T.blue)),
                      Text('${inv.patientName}  ·  ${inv.doctorName}', style: GoogleFonts.nunito(fontSize: 12, color: T.t2), overflow: TextOverflow.ellipsis),
                      Text('${inv.itemCount} items  ·  GST ${_fmt(inv.gstAmount)}', style: GoogleFonts.nunito(fontSize: 11, color: T.t3)),
                    ])),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(_fmt(inv.total), style: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w800, color: T.teal)),
                      SPill(inv.status, sc),
                      Text(inv.date, style: GoogleFonts.nunito(fontSize: 10.5, color: T.t3)),
                    ]),
                  ]),
                ),
                Container(padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                  decoration: const BoxDecoration(border: Border(top: BorderSide(color: T.border))),
                  child: Row(children: [
                    _InvAction(Icons.visibility_outlined, 'View', T.t3, () => _showInvoiceDetail(inv)),
                    _InvAction(Icons.download_outlined, 'Download', T.blue, () => _downloadInvoice(inv)),
                    _InvAction(Icons.message_rounded, 'WhatsApp', const Color(0xFF25D366), () => _whatsapp(inv)),
                    _InvAction(Icons.print_rounded, 'Print', T.teal, () => _printInvoice(inv)),
                    const Spacer(),
                    if (inv.status == 'Active')
                      _InvAction(Icons.cancel_outlined, 'Cancel', T.red, () => _cancel(inv)),
                  ]),
                ),
              ]),
            ));
          },
        ),
      )),
    ]);
  }

  // Fix 7: Invoice detail bottom sheet
  void _showInvoiceDetail(Invoice inv) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: T.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => DraggableScrollableSheet(
        expand: false, initialChildSize: .75, maxChildSize: .95, minChildSize: .5,
        builder: (_, ctrl) => _InvoiceDetailSheet(invoice: inv, scrollCtrl: ctrl),
      ),
    );
  }
}

class _InvStat extends StatelessWidget {
  final String label, value; final Color color;
  const _InvStat(this.label, this.value, this.color);
  @override
  Widget build(BuildContext context) => Expanded(child: Container(
    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
    margin: const EdgeInsets.only(right: 6),
    decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(10),
        border: Border(top: BorderSide(color: color, width: 2.5)), boxShadow: kShadow),
    child: Column(children: [
      Text(label, style: GoogleFonts.nunito(fontSize: 8.5, fontWeight: FontWeight.w700, color: T.t3), textAlign: TextAlign.center),
      const SizedBox(height: 3),
      Text(value, style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w800, color: color), overflow: TextOverflow.ellipsis),
    ]),
  ));
}

class _InvAction extends StatelessWidget {
  final IconData icon; final String label; final Color color; final VoidCallback onTap;
  const _InvAction(this.icon, this.label, this.color, this.onTap);
  @override
  Widget build(BuildContext context) => GestureDetector(onTap: onTap,
    child: Padding(padding: const EdgeInsets.only(right: 12),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: color), const SizedBox(width: 3),
        Text(label, style: GoogleFonts.nunito(fontSize: 11.5, fontWeight: FontWeight.w700, color: color)),
      ])));
}

// Fix 7: Invoice detail sheet ────────────────────────────────────
class _InvoiceDetailSheet extends StatefulWidget {
  final Invoice invoice;
  final ScrollController scrollCtrl;
  const _InvoiceDetailSheet({required this.invoice, required this.scrollCtrl});
  @override
  State<_InvoiceDetailSheet> createState() => _InvoiceDetailSheetState();
}
class _InvoiceDetailSheetState extends State<_InvoiceDetailSheet> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  @override
  void initState() { super.initState(); _loadItems(); }
  Future<void> _loadItems() async {
    final data = await DbService.getInvoiceItems(widget.invoice.id);
    if (mounted) setState(() { _items = data; _loading = false; });
  }
  @override
  Widget build(BuildContext context) {
    final inv = widget.invoice;
    final sc = inv.status == 'Credit' ? T.orange : inv.status == 'Active' ? T.greenD : T.red;
    return ListView(controller: widget.scrollCtrl, padding: const EdgeInsets.all(20), children: [
      Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(
          color: T.border2, borderRadius: BorderRadius.circular(2)))),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(inv.number, style: GoogleFonts.nunito(fontSize: 18, fontWeight: FontWeight.w900, color: T.blue)),
          Text('New Charu Medicos', style: GoogleFonts.nunito(fontSize: 12, color: T.t3)),
        ])),
        SPill(inv.status, sc),
      ]),
      const SizedBox(height: 14),
      Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(
          color: T.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: T.border)),
        child: Column(children: [
          _detRow('Patient', inv.patientName),
          _detRow('Doctor', inv.doctorName),
          _detRow('Date', inv.date),
          _detRow('Items', '${inv.itemCount}'),
          _detRow('GST', _fmt(inv.gstAmount), valColor: T.red),
          _detRow('Total', _fmt(inv.total), valColor: T.teal, bold: true),
        ])),
      const SizedBox(height: 16),
      Text('Items', style: GoogleFonts.nunito(fontSize: 14, fontWeight: FontWeight.w800, color: T.t1)),
      const SizedBox(height: 8),
      if (_loading) const Center(child: CircularProgressIndicator(color: T.teal, strokeWidth: 2))
      else if (_items.isEmpty) Text('No item details available', style: GoogleFonts.nunito(color: T.t3))
      else ..._items.map((item) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(10),
            border: Border.all(color: T.border), boxShadow: kShadow),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item['medicine_name']?.toString() ?? '', style: GoogleFonts.nunito(
                fontSize: 13, fontWeight: FontWeight.w700, color: T.t1)),
            Text('Batch: ${item['batch'] ?? '—'}  ·  Qty: ${item['qty'] ?? 1}  ·  MRP: ${_fmt((item['mrp'] as num?)?.toDouble() ?? 0)}',
                style: GoogleFonts.nunito(fontSize: 11, color: T.t3)),
            if ((item['discount'] as num?)?.toDouble() != 0)
              Text('Discount: ${item['discount']}%', style: GoogleFonts.nunito(fontSize: 11, color: T.orange)),
          ])),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(_fmt((item['amount'] as num?)?.toDouble() ?? 0),
                style: GoogleFonts.nunito(fontSize: 14, fontWeight: FontWeight.w800, color: T.teal)),
            Text('GST ${item['gst_pct'] ?? 5}%', style: GoogleFonts.nunito(fontSize: 10, color: T.t3)),
          ]),
        ]),
      )),
      const SizedBox(height: 24),
    ]);
  }
  Widget _detRow(String l, String v, {Color? valColor, bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      SizedBox(width: 70, child: Text(l, style: GoogleFonts.nunito(fontSize: 12, color: T.t3))),
      Expanded(child: Text(v, style: GoogleFonts.nunito(fontSize: 13,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
          color: valColor ?? T.t1))),
    ]));
}

// Fix 4: Scan button widget
class _ScanBtn extends StatelessWidget {
  final IconData icon; final String label; final VoidCallback onTap;
  const _ScanBtn(this.icon, this.label, this.onTap);
  @override
  Widget build(BuildContext context) => GestureDetector(onTap: onTap,
    child: Container(padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(color: const Color(0xFFF0EBFF), borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF7C5CBF).withOpacity(.3))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 28, color: const Color(0xFF7C5CBF)),
        const SizedBox(height: 8),
        Text(label, style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w700,
            color: const Color(0xFF7C5CBF))),
      ])));
}

// ═══════════════════════════════════════════════════════════════
// SALES HISTORY SCREEN
// ═══════════════════════════════════════════════════════════════
class SalesHistoryScreen extends StatefulWidget {
  const SalesHistoryScreen({super.key});
  @override
  State<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends State<SalesHistoryScreen> {
  List<Invoice> _invoices = [];
  bool _loading = true;
  DateTime? _from, _to;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final data = await DbService.getSalesHistory(from: _from, to: _to);
      if (mounted) setState(() { _invoices = data.where((i) => i.status != 'Cancelled').toList(); _loading = false; });
    } catch (e) { if (mounted) setState(() => _loading = false); }
  }

  @override
  Widget build(BuildContext context) {
    final revenue = _invoices.fold(0.0, (s, i) => s + i.total);
    final gst = _invoices.fold(0.0, (s, i) => s + i.gstAmount);
    final avg = _invoices.isEmpty ? 0.0 : revenue / _invoices.length;

    return Column(children: [
      Container(color: T.white, padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(children: [
          Row(children: [
            Expanded(child: RichText(text: TextSpan(children: [
              TextSpan(text: 'Sales ', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.t1)),
              TextSpan(text: 'History', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.teal)),
            ]))),
            SPBtn(label: 'Export', icon: Icons.download_outlined, small: true,
              onTap: () async {
                await _exportCsv('sales_history', ['Invoice','Date','Patient','Doctor','Items','GST','Total'],
                    _invoices.map((i) => [i.number,i.date,i.patientName,i.doctorName,'${i.itemCount}',_fmt(i.gstAmount),_fmt(i.total)]).toList(), context);
              }),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            _SaleStat('REVENUE', _fmt(revenue), T.teal),
            _SaleStat('GST', _fmt(gst), T.blue),
            _SaleStat('INVOICES', '${_invoices.length}', T.orange),
            _SaleStat('AVG', _fmt(avg), T.purple),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: GestureDetector(
              onTap: () async { final d = await _pickDate(context, initial: _from); if (d != null) setState(() { _from = d; _load(); }); },
              child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: BoxDecoration(color: T.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: T.border)),
                child: Text(_from == null ? 'From date' : DateFormat('dd-MM-yyyy').format(_from!),
                    style: GoogleFonts.nunito(fontSize: 12, color: _from == null ? T.t4 : T.t1))),
            )),
            const SizedBox(width: 8),
            Expanded(child: GestureDetector(
              onTap: () async { final d = await _pickDate(context, initial: _to); if (d != null) setState(() { _to = d; _load(); }); },
              child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: BoxDecoration(color: T.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: T.border)),
                child: Text(_to == null ? 'To date' : DateFormat('dd-MM-yyyy').format(_to!),
                    style: GoogleFonts.nunito(fontSize: 12, color: _to == null ? T.t4 : T.t1))),
            )),
            if (_from != null || _to != null) ...[
              const SizedBox(width: 8),
              GestureDetector(onTap: () => setState(() { _from = null; _to = null; _load(); }),
                child: const Icon(Icons.clear_rounded, size: 18, color: T.t3)),
            ],
          ]),
        ]),
      ),
      if (_loading) const Expanded(child: Center(child: CircularProgressIndicator(color: T.teal)))
      else if (_invoices.isEmpty) Expanded(child: kEmpty('No sales records'))
      else Expanded(child: RefreshIndicator(color: T.teal, onRefresh: _load,
        child: SingleChildScrollView(physics: const AlwaysScrollableScrollPhysics(),
          child: Container(margin: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: T.border), boxShadow: kShadow),
            child: SingleChildScrollView(scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(T.bg),
                headingTextStyle: GoogleFonts.nunito(fontSize: 10, fontWeight: FontWeight.w800, color: T.t3),
                dataTextStyle: GoogleFonts.nunito(fontSize: 12, color: T.t2),
                columnSpacing: 14,
                columns: const [
                  DataColumn(label: Text('INVOICE')), DataColumn(label: Text('DATE')),
                  DataColumn(label: Text('PATIENT')), DataColumn(label: Text('DOCTOR')),
                  DataColumn(label: Text('ITEMS'), numeric: true), DataColumn(label: Text('GST')),
                  DataColumn(label: Text('TOTAL')),
                ],
                rows: _invoices.map((r) => DataRow(cells: [
                  DataCell(Text(r.number, style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700, color: T.blue))),
                  DataCell(Text(r.date)),
                  DataCell(Text(r.patientName, style: GoogleFonts.nunito(fontWeight: FontWeight.w700))),
                  DataCell(Text(r.doctorName)),
                  DataCell(Text('${r.itemCount}')),
                  DataCell(Text(_fmt(r.gstAmount), style: GoogleFonts.nunito(color: T.red))),
                  DataCell(Text(_fmt(r.total), style: GoogleFonts.nunito(fontWeight: FontWeight.w700, color: T.teal))),
                ])).toList(),
              ),
            ),
          ),
        ),
      )),
    ]);
  }
}

class _SaleStat extends StatelessWidget {
  final String label, value; final Color color;
  const _SaleStat(this.label, this.value, this.color);
  @override
  Widget build(BuildContext context) => Expanded(child: Container(
    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
    margin: const EdgeInsets.only(right: 6),
    decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(10),
        border: Border(top: BorderSide(color: color, width: 2.5)), boxShadow: kShadow),
    child: Column(children: [
      Text(label, style: GoogleFonts.nunito(fontSize: 8, fontWeight: FontWeight.w700, color: T.t3), textAlign: TextAlign.center, maxLines: 2),
      Text(value, style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w800, color: T.t1), overflow: TextOverflow.ellipsis),
    ]),
  ));
}

// ═══════════════════════════════════════════════════════════════
// CREDIT LEDGER SCREEN
// ═══════════════════════════════════════════════════════════════
class CreditLedgerScreen extends StatefulWidget {
  const CreditLedgerScreen({super.key});
  @override
  State<CreditLedgerScreen> createState() => _CreditLedgerScreenState();
}

class _CreditLedgerScreenState extends State<CreditLedgerScreen> {
  List<CreditEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final data = await DbService.getCreditEntries();
      if (mounted) setState(() { _entries = data; _loading = false; });
    } catch (e) { if (mounted) setState(() => _loading = false); }
  }

  void _addCustomerDialog() {
    final nameC  = TextEditingController();
    final phoneC = TextEditingController();
    final amtC   = TextEditingController();
    final noteC  = TextEditingController();
    showModalBottomSheet(context: context, isScrollControlled: true, backgroundColor: T.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(padding: const EdgeInsets.all(20), child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Add Customer Account', style: GoogleFonts.nunito(fontSize: 18, fontWeight: FontWeight.w800, color: T.t1)),
          const SizedBox(height: 4),
          Text('Create a manual credit entry for a customer', style: GoogleFonts.nunito(fontSize: 12, color: T.t3)),
          const SizedBox(height: 16),
          _dlgField('Customer / Patient Name *', nameC),
          const SizedBox(height: 10),
          _dlgField('Phone / WhatsApp', phoneC, num: true),
          const SizedBox(height: 10),
          _dlgField('Outstanding Amount (₹) *', amtC, num: true),
          const SizedBox(height: 10),
          _dlgField('Note / Invoice Reference', noteC),
          const SizedBox(height: 16),
          SizedBox(width: double.infinity, child: ElevatedButton(
            onPressed: () async {
              if (nameC.text.trim().isEmpty) return;
              final amt = double.tryParse(amtC.text) ?? 0;
              if (amt <= 0) { _snack(ctx, 'Enter a valid amount', error: true); return; }
              try {
                await DbService.saveCreditEntry({
                  'patient_name':   nameC.text.trim(),
                  'phone':          phoneC.text.trim(),
                  'invoice_number': noteC.text.trim().isEmpty
                      ? 'MANUAL-${DateFormat('ddMMMyyyy').format(DateTime.now())}'
                      : noteC.text.trim(),
                  'date':   DateFormat('yyyy-MM-dd').format(DateTime.now()),
                  'amount': amt, 'paid': 0, 'balance': amt, 'status': 'Pending',
                });
                if (ctx.mounted) Navigator.pop(ctx);
                _snack(context, '${nameC.text} added to credit ledger');
                _load();
              } catch (e) { if (ctx.mounted) _snack(ctx, '$e', error: true); }
            },
            child: Text('Add Customer', style: GoogleFonts.nunito(fontWeight: FontWeight.w800)),
          )),
          const SizedBox(height: 8),
        ])),
      ),
    );
  }

  void _collectDialog(CreditEntry e) {
    final amtC = TextEditingController();
    showModalBottomSheet(context: context, isScrollControlled: true, backgroundColor: T.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Collect Payment', style: GoogleFonts.nunito(fontSize: 18, fontWeight: FontWeight.w800, color: T.t1)),
          const SizedBox(height: 4),
          Text('${e.patientName} — Balance: ${_fmt(e.balance)}', style: GoogleFonts.nunito(fontSize: 13, color: T.t3)),
          const SizedBox(height: 16),
          _dlgField('Amount Received (₹)', amtC, num: true),
          const SizedBox(height: 16),
          SizedBox(width: double.infinity, child: ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: T.orange, foregroundColor: T.white),
            onPressed: () async {
              final amt = double.tryParse(amtC.text) ?? 0;
              if (amt <= 0) return;
              try {
                await DbService.recordPayment(e.id, amt);
                if (ctx.mounted) Navigator.pop(ctx);
                _snack(context, '${_fmt(amt)} collected from ${e.patientName}');
                _load();
              } catch (err) { if (ctx.mounted) _snack(ctx, '$err', error: true); }
            },
            child: Text('Collect ${amtC.text.isEmpty ? '' : _fmt(double.tryParse(amtC.text) ?? 0)}',
                style: GoogleFonts.nunito(fontWeight: FontWeight.w800)),
          )),
          const SizedBox(height: 8),
        ])),
      ),
    );
  }

  // FIX 5: Credit statement / history per customer
  void _showStatement(CreditEntry e) {
    showModalBottomSheet(
      context: context, isScrollControlled: true,
      backgroundColor: T.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false, initialChildSize: .7, maxChildSize: .95, minChildSize: .4,
        builder: (_, ctrl) => Column(children: [
          Container(width: 40, height: 4, margin: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(color: T.border, borderRadius: BorderRadius.circular(2))),
          Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.patientName, style: GoogleFonts.nunito(fontSize: 17, fontWeight: FontWeight.w800, color: T.t1)),
                Text('Credit Statement', style: GoogleFonts.nunito(fontSize: 12, color: T.t3)),
              ])),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('Balance Due', style: GoogleFonts.nunito(fontSize: 10, color: T.t3)),
                Text(_fmt(e.balance), style: GoogleFonts.nunito(
                    fontSize: 18, fontWeight: FontWeight.w900,
                    color: e.balance <= 0 ? T.greenD : T.red)),
              ]),
            ])),
          const Divider(height: 1, color: T.border),
          // Summary row
          Container(color: T.bg, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              _StatChip('Total Credit', _fmt(e.amount), T.orange),
              const SizedBox(width: 8),
              _StatChip('Total Paid', _fmt(e.paid), T.greenD),
              const SizedBox(width: 8),
              _StatChip('Outstanding', _fmt(e.balance), e.balance > 0 ? T.red : T.greenD),
            ])),
          // Transaction list
          Expanded(child: ListView(controller: ctrl, padding: const EdgeInsets.all(14), children: [
            // Initial credit entry
            _TxnRow(
              icon: Icons.receipt_long_outlined, iconColor: T.orange,
              title: 'Credit Issued',
              subtitle: e.invoiceNumber.isNotEmpty ? 'Inv: ${e.invoiceNumber}' : 'Manual entry',
              date: e.date,
              amount: '+${_fmt(e.amount)}',
              amtColor: T.red,
            ),
            if (e.paid > 0)
              _TxnRow(
                icon: Icons.payments_rounded, iconColor: T.greenD,
                title: 'Payment Received',
                subtitle: 'Via mobile app',
                date: e.date,
                amount: '-${_fmt(e.paid)}',
                amtColor: T.greenD,
              ),
            const SizedBox(height: 12),
            Container(padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: e.balance <= 0 ? T.tealL : T.orangeL,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: e.balance <= 0 ? T.teal.withOpacity(.3) : T.orange.withOpacity(.3))),
              child: Row(children: [
                Icon(e.balance <= 0 ? Icons.check_circle_rounded : Icons.pending_rounded,
                    size: 16, color: e.balance <= 0 ? T.greenD : T.orange),
                const SizedBox(width: 8),
                Text(e.balance <= 0 ? 'Account fully cleared ✓'
                    : 'Outstanding balance: ${_fmt(e.balance)}',
                    style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w700,
                        color: e.balance <= 0 ? T.greenD : T.orange)),
              ])),
          ])),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalDue = _entries.fold(0.0, (s, e) => s + e.balance);
    final totalInvoiced = _entries.fold(0.0, (s, e) => s + e.amount);
    final totalCollected = _entries.fold(0.0, (s, e) => s + e.paid);

    return SingleChildScrollView(child: Column(children: [
      Container(color: T.white, padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(children: [
          Row(children: [
            Expanded(child: RichText(text: TextSpan(children: [
              TextSpan(text: 'Credit ', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.t1)),
              TextSpan(text: 'Ledger', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.teal)),
            ]))),
            // Fix 8: Add new customer
            SPBtn(label: '+ Customer', small: true, onTap: _addCustomerDialog),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            _CLStat('CUSTOMERS', '${_entries.length}', T.blue),
            _CLStat('INVOICED', _fmt(totalInvoiced), T.orange),
            _CLStat('COLLECTED', _fmt(totalCollected), T.greenD),
            _CLStat('OUTSTANDING', _fmt(totalDue), T.red),
          ]),
        ]),
      ),
      if (_loading) const Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator(color: T.teal))
      else if (_entries.isEmpty) kEmpty('No credit entries')
      else Padding(padding: const EdgeInsets.all(12),
        child: Column(children: _entries.map((c) {
          final cleared = c.balance <= 0;
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(12),
                border: Border.all(color: T.border), boxShadow: kShadow),
            child: Column(children: [
              Padding(padding: const EdgeInsets.all(14), child: Row(children: [
                Container(width: 40, height: 40,
                  decoration: BoxDecoration(gradient: const LinearGradient(colors: [T.teal, T.tealM]),
                      borderRadius: BorderRadius.circular(12)),
                  alignment: Alignment.center,
                  child: Text(c.patientName.isNotEmpty ? c.patientName[0].toUpperCase() : '?',
                      style: GoogleFonts.nunito(fontSize: 16, fontWeight: FontWeight.w800, color: T.white)),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.patientName, style: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w800, color: T.t1)),
                  Text('${c.invoiceNumber} · ${c.date}', style: GoogleFonts.nunito(fontSize: 11, color: T.t3)),
                ])),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('BALANCE DUE', style: GoogleFonts.nunito(fontSize: 9, color: T.t3)),
                  Text(_fmt(c.balance), style: GoogleFonts.nunito(fontSize: 16, fontWeight: FontWeight.w800,
                      color: cleared ? T.greenD : T.red)),
                ]),
              ])),
              Container(padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: T.border))),
                child: Row(children: [
                  if (!cleared) ...[
                    Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: T.orangeL, borderRadius: BorderRadius.circular(20), border: Border.all(color: T.orange.withOpacity(.3))),
                      child: Text('Due ${_fmt(c.balance)}', style: GoogleFonts.nunito(fontSize: 11, fontWeight: FontWeight.w700, color: T.orange)),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: () => _collectDialog(c),
                      icon: const Icon(Icons.payments_rounded, size: 14),
                      label: Text('Collect', style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700)),
                      style: ElevatedButton.styleFrom(backgroundColor: T.orange, foregroundColor: T.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8)),
                    ),
                  ] else ...[
                    const Icon(Icons.check_circle_rounded, size: 16, color: T.tealM), const SizedBox(width: 4),
                    Text('Cleared', style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w700, color: T.tealM)),
                  ],
                  const Spacer(),
                  GestureDetector(
                    onTap: () => _showStatement(c),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.history_rounded, size: 14, color: T.teal),
                      const SizedBox(width: 3),
                      Text('Statement', style: GoogleFonts.nunito(fontSize: 11, fontWeight: FontWeight.w700, color: T.teal)),
                    ]),
                  ),
                ])),
            ]),
          );
        }).toList()),
      ),
    ]));
  }
}

class _CLStat extends StatelessWidget {
  final String label, value; final Color color;
  const _CLStat(this.label, this.value, this.color);
  @override
  Widget build(BuildContext context) => Expanded(child: Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    margin: const EdgeInsets.only(right: 6),
    decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(10),
        border: Border(top: BorderSide(color: color, width: 2.5)), boxShadow: kShadow),
    child: Column(children: [
      Text(label, style: GoogleFonts.nunito(fontSize: 8.5, fontWeight: FontWeight.w700, color: T.t3), textAlign: TextAlign.center, maxLines: 2),
      Text(value, style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w800, color: color), overflow: TextOverflow.ellipsis),
    ]),
  ));
}

// ═══════════════════════════════════════════════════════════════
// PURCHASE LEDGER SCREEN — Fix 10
// ═══════════════════════════════════════════════════════════════
// FIX 5: Statement helper widgets
class _StatChip extends StatelessWidget {
  final String label, value; final Color color;
  const _StatChip(this.label, this.value, this.color);
  @override
  Widget build(BuildContext context) => Expanded(child: Container(
    padding: const EdgeInsets.symmetric(vertical: 8),
    decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(8),
        border: Border(top: BorderSide(color: color, width: 2)), boxShadow: kShadow),
    child: Column(children: [
      Text(label, style: GoogleFonts.nunito(fontSize: 9, color: T.t3, fontWeight: FontWeight.w700), textAlign: TextAlign.center),
      Text(value, style: GoogleFonts.nunito(fontSize: 12, fontWeight: FontWeight.w800, color: color), overflow: TextOverflow.ellipsis),
    ]),
  ));
}

class _TxnRow extends StatelessWidget {
  final IconData icon; final Color iconColor;
  final String title, subtitle, date, amount; final Color amtColor;
  const _TxnRow({required this.icon, required this.iconColor, required this.title,
    required this.subtitle, required this.date, required this.amount, required this.amtColor});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(10),
        border: Border.all(color: T.border), boxShadow: kShadow),
    child: Row(children: [
      Container(width: 36, height: 36, decoration: BoxDecoration(
          color: iconColor.withOpacity(.1), borderRadius: BorderRadius.circular(10)),
        child: Icon(icon, size: 18, color: iconColor)),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: GoogleFonts.nunito(fontSize: 13, fontWeight: FontWeight.w700, color: T.t1)),
        Text(subtitle, style: GoogleFonts.nunito(fontSize: 11, color: T.t3)),
        Text(date, style: GoogleFonts.nunito(fontSize: 10, color: T.t4)),
      ])),
      Text(amount, style: GoogleFonts.nunito(fontSize: 14, fontWeight: FontWeight.w800, color: amtColor)),
    ]),
  );
}

class PurchaseLedgerScreen extends StatefulWidget {
  const PurchaseLedgerScreen({super.key});
  @override
  State<PurchaseLedgerScreen> createState() => _PurchaseLedgerScreenState();
}

class _PurchaseLedgerScreenState extends State<PurchaseLedgerScreen> {
  int _tab = 0;
  final _qCtrl = TextEditingController();
  String _q = '';

  // Grouped by purchaseDate + distId → list of medicine batches
  List<Map<String, dynamic>> _groups      = [];
  List<Map<String, dynamic>> _searchResults = [];
  bool _loading = true;
  bool _searched = false;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() { _loading = true; _error = null; });
    try {
      final sb  = Supabase.instance.client;
      final uid = sb.auth.currentUser?.id;
      if (uid == null) throw Exception('Not logged in');

      // Fetch ALL medicines for this user that have a purchaseDate
      final rows = await sb.from('Medicine')
          .select('id, name, batch, expiry, strips, tps, mrp, pp, gst, purchaseDate, distId')
          .eq('user_id', uid)
          .not('purchaseDate', 'is', null)
          .neq('purchaseDate', '')
          .order('purchaseDate', ascending: false);

      // Also get medicines by integer userId (legacy records)
      final intId = await DbService.getIntUserIdPublic();
      List legacyRows = [];
      if (intId > 0) {
        legacyRows = await sb.from('Medicine')
            .select('id, name, batch, expiry, strips, tps, mrp, pp, gst, purchaseDate, distId')
            .eq('userId', intId)
            .not('purchaseDate', 'is', null)
            .neq('purchaseDate', '')
            .order('purchaseDate', ascending: false);
      }

      // Merge + deduplicate by id
      final seen = <int>{};
      final allMeds = <Map>[];
      for (final r in [...(rows as List), ...(legacyRows as List)]) {
        final id = ((r as Map)['id'] as num).toInt();
        if (seen.add(id)) allMeds.add(r);
      }

      // Fetch all unique distIds → distributor names
      final distIds = allMeds
          .map((m) => m['distId'])
          .where((d) => d != null)
          .map((d) => (d as num).toInt())
          .toSet().toList();

      final distMap = <int, String>{};
      if (distIds.isNotEmpty) {
        try {
          final dists = await sb.from('Distributor')
              .select('id, name').inFilter('id', distIds);
          for (final d in (dists as List)) {
            final dm = d as Map;
            distMap[(dm['id'] as num).toInt()] = dm['name']?.toString() ?? '-';
          }
        } catch (_) {}
      }

      // Group medicines by purchaseDate + distId
      // Key = "purchaseDate||distId"
      final groupMap = <String, Map<String, dynamic>>{};
      for (final m in allMeds) {
        final date   = m['purchaseDate']?.toString() ?? '';
        final distId = m['distId'] != null ? (m['distId'] as num).toInt() : 0;
        final key    = '$date||$distId';

        if (!groupMap.containsKey(key)) {
          groupMap[key] = {
            'date':      date,
            'distId':    distId,
            'distName':  distMap[distId] ?? '-',
            'items':     <Map>[],
            'total':     0.0,
            'itemCount': 0,
          };
        }

        final cost  = (m['pp']     as num?)?.toDouble() ?? 0;
        final qty   = (m['strips'] as num?)?.toDouble() ?? 0;
        final lineTotal = cost * qty;

        (groupMap[key]!['items'] as List).add({
          'name':   m['name']?.toString() ?? '',
          'batch':  m['batch']?.toString() ?? '',
          'expiry': m['expiry']?.toString() ?? '',
          'qty':    qty,
          'strips': (m['strips'] as num?)?.toDouble() ?? 0,
          'tps':    (m['tps'] as num?)?.toInt() ?? 0,
          'mrp':    (m['mrp'] as num?)?.toDouble() ?? 0,
          'cost':   cost,
          'gst':    (m['gst'] as num?)?.toDouble() ?? 0,
        });
        groupMap[key]!['total']     = (groupMap[key]!['total'] as double) + lineTotal;
        groupMap[key]!['itemCount'] = (groupMap[key]!['itemCount'] as int) + 1;
      }

      final groups = groupMap.values.toList()
        ..sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));

      if (mounted) setState(() { _groups = groups; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  // Search by medicine name OR batch across all stock
  Future<void> _search() async {
    final q = _q.trim();
    if (q.isEmpty) return;
    if (_groups.isEmpty && !_loading) await _load();
    setState(() { _loading = true; _searched = true; });
    try {
      final sb  = Supabase.instance.client;
      final uid = sb.auth.currentUser?.id;
      if (uid == null) throw Exception('Not logged in');
      final intId = await DbService.getIntUserIdPublic();

      List rowsA = [], rowsB = [];

      if (_tab == 0) {
        rowsA = await sb.from('Medicine')
            .select('id, name, batch, expiry, strips, tps, mrp, pp, gst, purchaseDate, distId')
            .eq('user_id', uid)
            .ilike('name', '%$q%');
        if (intId > 0) {
          rowsB = await sb.from('Medicine')
              .select('id, name, batch, expiry, strips, tps, mrp, pp, gst, purchaseDate, distId')
              .eq('userId', intId)
              .ilike('name', '%$q%');
        }
      } else {
        rowsA = await sb.from('Medicine')
            .select('id, name, batch, expiry, strips, tps, mrp, pp, gst, purchaseDate, distId')
            .eq('user_id', uid)
            .ilike('batch', '%$q%');
        if (intId > 0) {
          rowsB = await sb.from('Medicine')
              .select('id, name, batch, expiry, strips, tps, mrp, pp, gst, purchaseDate, distId')
              .eq('userId', intId)
              .ilike('batch', '%$q%');
        }
      }

      // Deduplicate
      final seen = <int>{};
      final allRows = <Map>[];
      for (final r in [...rowsA, ...rowsB]) {
        final id = ((r as Map)['id'] as num).toInt();
        if (seen.add(id)) allRows.add(r);
      }

      // Get distributor names for results
      final distIds = allRows.map((m) => m['distId'])
          .where((d) => d != null).map((d) => (d as num).toInt()).toSet().toList();
      final distMap = <int, String>{};
      if (distIds.isNotEmpty) {
        try {
          final dists = await sb.from('Distributor')
              .select('id, name').inFilter('id', distIds);
          for (final d in (dists as List)) {
            final dm = d as Map;
            distMap[(dm['id'] as num).toInt()] = dm['name']?.toString() ?? '-';
          }
        } catch (_) {}
      }

      final results = allRows.map((m) {
        final distId = m['distId'] != null ? (m['distId'] as num).toInt() : 0;
        return {
          'name':      m['name']?.toString() ?? '',
          'batch':     m['batch']?.toString() ?? '',
          'expiry':    m['expiry']?.toString() ?? '',
          'qty':       (m['strips'] as num?)?.toDouble() ?? 0,
          'mrp':       (m['mrp'] as num?)?.toDouble() ?? 0,
          'cost':      (m['pp'] as num?)?.toDouble() ?? 0,
          'gst':       (m['gst'] as num?)?.toDouble() ?? 0,
          'distName':  distMap[distId] ?? '-',
          'date':      m['purchaseDate']?.toString() ?? '',
        };
      }).toList();

      if (mounted) setState(() { _searchResults = results; _loading = false; });
    } catch (e) {
      if (mounted) {
        _snack(context, 'Search failed: $e', error: true);
        setState(() => _loading = false);
      }
    }
  }

  @override
  void dispose() { _qCtrl.dispose(); super.dispose(); }

  @override
  @override
  Widget build(BuildContext context) {
    // Total = sum of (cost × qty) across all groups
    double total = 0;
    for (final g in _groups) {
      total += (g['total'] as double);
    }

    return Column(children: [
      // ── Header ────────────────────────────────────────────
      Container(color: T.white, padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: RichText(text: TextSpan(children: [
              TextSpan(text: 'Purchase ', style: GoogleFonts.nunito(
                  fontSize: 20, fontWeight: FontWeight.w800, color: T.t1)),
              TextSpan(text: 'Ledger', style: GoogleFonts.nunito(
                  fontSize: 20, fontWeight: FontWeight.w800, color: T.teal)),
            ]))),
            Text('Total: ${_fmt(total)}', style: GoogleFonts.nunito(
                fontSize: 12, fontWeight: FontWeight.w700, color: T.teal)),
          ]),
          const SizedBox(height: 10),
          // Tabs
          Row(children: [
            Expanded(child: GestureDetector(
              onTap: () => setState(() {
                _tab = 0; _searched = false;
                _searchResults = []; _q = ''; _qCtrl.clear();
              }),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: _tab == 0 ? T.teal : T.bg,
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(10)),
                  border: Border.all(color: T.border),
                ),
                alignment: Alignment.center,
                child: Text('By Medicine Name', style: GoogleFonts.nunito(
                    fontSize: 12.5, fontWeight: FontWeight.w700,
                    color: _tab == 0 ? T.sidebarActive : T.t2)),
              ))),
            Expanded(child: GestureDetector(
              onTap: () => setState(() {
                _tab = 1; _searched = false;
                _searchResults = []; _q = ''; _qCtrl.clear();
              }),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: _tab == 1 ? T.teal : T.bg,
                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(10)),
                  border: Border.all(color: T.border),
                ),
                alignment: Alignment.center,
                child: Text('By Batch Number', style: GoogleFonts.nunito(
                    fontSize: 12.5, fontWeight: FontWeight.w700,
                    color: _tab == 1 ? T.sidebarActive : T.t2)),
              ))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(
              controller: _qCtrl,
              onChanged: (v) => setState(() => _q = v),
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: _tab == 0 ? 'Search medicine name...' : 'Search batch number...',
                prefixIcon: const Icon(Icons.search_rounded, size: 18, color: T.t4),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                suffixIcon: _q.isNotEmpty ? GestureDetector(
                  onTap: () { _qCtrl.clear(); setState(() {
                    _q = ''; _searched = false; _searchResults = [];
                  }); },
                  child: const Icon(Icons.close_rounded, size: 16, color: T.t3)) : null,
              ),
            )),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _search,
              child: Text('Search', style: GoogleFonts.nunito(
                  fontSize: 13, fontWeight: FontWeight.w700))),
          ]),
        ]),
      ),

      // ── Body ──────────────────────────────────────────────
      if (_loading)
        const Expanded(child: Center(child: CircularProgressIndicator(color: T.teal)))
      else if (_error != null)
        Expanded(child: Center(child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.wifi_off_rounded, size: 48, color: T.t4),
            const SizedBox(height: 12),
            Text('Could not load', style: GoogleFonts.nunito(
                fontSize: 14, fontWeight: FontWeight.w700, color: T.t2)),
            const SizedBox(height: 4),
            Text(_error!, style: GoogleFonts.nunito(fontSize: 11, color: T.t3),
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: Text('Retry', style: GoogleFonts.nunito(
                  fontWeight: FontWeight.w700))),
          ],
        )))

      // ── All purchases — grouped by date + distributor ──────
      else if (!_searched)
        Expanded(child: RefreshIndicator(
          color: T.teal,
          onRefresh: _load,
          child: _groups.isEmpty
              ? ListView(children: [
                  SizedBox(height: MediaQuery.of(context).size.height * .25),
                  Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.receipt_long_outlined, size: 52, color: T.t4),
                    const SizedBox(height: 10),
                    Text('No purchase records', style: GoogleFonts.nunito(
                        fontSize: 14, fontWeight: FontWeight.w700, color: T.t3)),
                    const SizedBox(height: 6),
                    Text('Add medicines with a purchase date to see them here',
                        style: GoogleFonts.nunito(fontSize: 12, color: T.t4),
                        textAlign: TextAlign.center),
                  ])),
                ])
              : ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(12),
                  itemCount: _groups.length,
                  itemBuilder: (_, i) {
                    final g     = _groups[i];
                    final items = g['items'] as List;
                    return _PurchaseGroupCard(
                      date:      g['date']?.toString() ?? '',
                      distName:  g['distName']?.toString() ?? '-',
                      itemCount: g['itemCount'] as int,
                      total:     g['total'] as double,
                      items:     items.cast<Map>(),
                    );
                  },
                ),
        ))

      // ── Search results ─────────────────────────────────────
      else if (_searchResults.isEmpty)
        Expanded(child: RefreshIndicator(
          color: T.teal,
          onRefresh: () async { setState(() { _searched = false; _searchResults = []; }); },
          child: ListView(children: [
            SizedBox(height: MediaQuery.of(context).size.height * .3),
            Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.search_off_rounded, size: 48, color: T.t4),
              const SizedBox(height: 10),
              Text('No results for "$_q"', style: GoogleFonts.nunito(
                  fontSize: 13, color: T.t3)),
            ])),
          ])))
      else
        Expanded(child: RefreshIndicator(
          color: T.teal,
          onRefresh: () async { setState(() { _searched = false; _searchResults = []; }); },
          child: ListView(padding: const EdgeInsets.all(12), children: [
            Container(
              padding: const EdgeInsets.all(10),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(color: T.tealL,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: T.teal.withOpacity(.2))),
              child: Text(
                '${_searchResults.length} result${_searchResults.length != 1 ? "s" : ""} for "$_q"',
                style: GoogleFonts.nunito(fontSize: 13,
                    fontWeight: FontWeight.w700, color: T.teal))),
            ..._searchResults.map((r) => Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: T.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: T.border), boxShadow: kShadow),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(r['name']?.toString() ?? '',
                      style: GoogleFonts.nunito(fontSize: 14,
                          fontWeight: FontWeight.w800, color: T.t1))),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('MRP: ${_fmt((r['mrp'] as num?)?.toDouble() ?? 0)}',
                        style: GoogleFonts.nunito(fontSize: 12,
                            fontWeight: FontWeight.w700, color: T.teal)),
                    Text('Cost: ${_fmt((r['cost'] as num?)?.toDouble() ?? 0)}',
                        style: GoogleFonts.nunito(fontSize: 11, color: T.t3)),
                  ]),
                ]),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  _PTag('Batch: ${r['batch']}',  T.blue),
                  _PTag('Exp: ${r['expiry']}',    T.orange),
                  _PTag('Qty: ${(r['qty'] as num?)?.toStringAsFixed(0)}', T.teal),
                  _PTag('GST: ${(r['gst'] as num?)?.toStringAsFixed(0)}%', T.purple),
                  if ((r['distName'] as String?) != '-')
                    _PTag('Dist: ${r['distName']}', T.t3),
                  if ((r['date'] as String?)?.isNotEmpty == true && !(r['date'] as String).contains('parts['))
                    _PTag('Date: ${r['date']}', T.t4),
                ]),
              ]),
            )),
          ]))),
    ]);
  }
}

// ── Purchase Group Card — expandable ──────────────────────────
class _PurchaseGroupCard extends StatefulWidget {
  final String date, distName;
  final int itemCount;
  final double total;
  final List<Map> items;
  const _PurchaseGroupCard({
    required this.date, required this.distName,
    required this.itemCount, required this.total, required this.items,
  });
  @override
  State<_PurchaseGroupCard> createState() => _PurchaseGroupCardState();
}

class _PurchaseGroupCardState extends State<_PurchaseGroupCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    decoration: BoxDecoration(color: T.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: T.border), boxShadow: kShadow),
    child: Column(children: [
      // Header row — always visible
      GestureDetector(
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(width: 40, height: 40,
              decoration: BoxDecoration(color: T.tealL,
                  borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.local_shipping_outlined,
                  color: T.teal, size: 20)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.distName, style: GoogleFonts.nunito(
                    fontSize: 13, fontWeight: FontWeight.w800, color: T.t1)),
                Text('${widget.date}  ·  ${widget.itemCount} medicine${widget.itemCount != 1 ? "s" : ""}',
                    style: GoogleFonts.nunito(fontSize: 11, color: T.t3)),
              ])),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(_fmt(widget.total), style: GoogleFonts.nunito(
                  fontSize: 14, fontWeight: FontWeight.w800, color: T.teal)),
              Text('purchase cost', style: GoogleFonts.nunito(
                  fontSize: 9, color: T.t4)),
            ]),
            const SizedBox(width: 8),
            Icon(_expanded ? Icons.keyboard_arrow_up_rounded
                           : Icons.keyboard_arrow_down_rounded,
                size: 20, color: T.t3),
          ]),
        ),
      ),
      // Expanded items
      if (_expanded) ...[
        Container(height: 1, color: T.border),
        // Table header
        Container(color: T.bg,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(children: [
            Expanded(flex: 3, child: Text('MEDICINE', style: GoogleFonts.nunito(
                fontSize: 9.5, fontWeight: FontWeight.w800, color: T.t3))),
            SizedBox(width: 56, child: Text('BATCH', style: GoogleFonts.nunito(
                fontSize: 9.5, fontWeight: FontWeight.w800, color: T.t3))),
            SizedBox(width: 40, child: Text('QTY', style: GoogleFonts.nunito(
                fontSize: 9.5, fontWeight: FontWeight.w800, color: T.t3),
                textAlign: TextAlign.center)),
            SizedBox(width: 56, child: Text('MRP', style: GoogleFonts.nunito(
                fontSize: 9.5, fontWeight: FontWeight.w800, color: T.t3),
                textAlign: TextAlign.right)),
            SizedBox(width: 56, child: Text('COST', style: GoogleFonts.nunito(
                fontSize: 9.5, fontWeight: FontWeight.w800, color: T.t3),
                textAlign: TextAlign.right)),
          ])),
        ...widget.items.map((item) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: T.border))),
          child: Row(children: [
            Expanded(flex: 3, child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item['name']?.toString() ?? '',
                    style: GoogleFonts.nunito(fontSize: 12,
                        fontWeight: FontWeight.w700, color: T.t1)),
                Text('Exp: ${item['expiry']}',
                    style: GoogleFonts.nunito(fontSize: 10, color: T.t4)),
              ])),
            SizedBox(width: 56, child: Text(item['batch']?.toString() ?? '',
                style: GoogleFonts.nunito(fontSize: 11, color: T.blue))),
            SizedBox(width: 40, child: Text(
                '${(item['strips'] as num?)?.toStringAsFixed(0)}',
                style: GoogleFonts.nunito(fontSize: 11, color: T.t2),
                textAlign: TextAlign.center)),
            SizedBox(width: 56, child: Text(
                _fmt((item['mrp'] as num?)?.toDouble() ?? 0),
                style: GoogleFonts.nunito(fontSize: 11,
                    fontWeight: FontWeight.w700, color: T.teal),
                textAlign: TextAlign.right)),
            SizedBox(width: 56, child: Text(
                _fmt((item['cost'] as num?)?.toDouble() ?? 0),
                style: GoogleFonts.nunito(fontSize: 11, color: T.t3),
                textAlign: TextAlign.right)),
          ]),
        )),
        const SizedBox(height: 4),
      ],
    ]),
  );
}


class _PTag extends StatelessWidget {
  final String text;
  final Color color;
  const _PTag(this.text, this.color, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Text(text, style: GoogleFonts.nunito(
          fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
    );
  }
}

class ShopProfileScreen extends StatelessWidget {
  const ShopProfileScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Center(child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.storefront_outlined, size: 64, color: T.teal),
        const SizedBox(height: 16),
        Text('Shop Profile', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.t1)),
        const SizedBox(height: 8),
        Text('Your shop profile details will be configurable soon.', style: GoogleFonts.nunito(fontSize: 14, color: T.t3), textAlign: TextAlign.center),
      ],
    ));
  }
}

class ProfitLossScreen extends StatelessWidget {
  const ProfitLossScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Center(child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.analytics_outlined, size: 64, color: T.teal),
        const SizedBox(height: 16),
        Text('Profit & Loss', style: GoogleFonts.nunito(fontSize: 20, fontWeight: FontWeight.w800, color: T.t1)),
        const SizedBox(height: 8),
        Text('Detailed P&L reports arriving soon.', style: GoogleFonts.nunito(fontSize: 14, color: T.t3)),
      ],
    ));
  }
}

class DistributorsScreen extends StatefulWidget {
  const DistributorsScreen({super.key});
  @override
  State<DistributorsScreen> createState() => _DistributorsScreenState();
}

class _DistributorsScreenState extends State<DistributorsScreen> {
  List<Distributor> _dists = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await DbService.getDistributors();
      if (mounted) {
        setState(() {
          _dists = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Container(color: T.white, padding: const EdgeInsets.all(16),
        child: Row(children: [
          Expanded(child: Text('Distributors', style: GoogleFonts.nunito(fontSize: 18, fontWeight: FontWeight.w800, color: T.t1))),
        ])),
      Expanded(child: _loading ? const Center(child: CircularProgressIndicator(color: T.teal))
        : _dists.isEmpty ? Center(child: Text('No distributors added', style: GoogleFonts.nunito(fontSize: 14, color: T.t3)))
        : ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: _dists.length,
            itemBuilder: (c,i) {
              final d = _dists[i];
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(color: T.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: T.border)),
                child: ListTile(
                  leading: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: T.tealL, borderRadius: BorderRadius.circular(8)), child: const Icon(Icons.local_shipping_outlined, color: T.teal)),
                  title: Text(d.name, style: GoogleFonts.nunito(fontSize: 15, fontWeight: FontWeight.w700)),
                  subtitle: Text(d.phone.isNotEmpty ? '📞 ${d.phone}' : 'No phone number', style: GoogleFonts.nunito(fontSize: 12, color: T.t3)),
                ),
              );
            })),
    ]);
  }
}
