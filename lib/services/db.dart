import 'package:intl/intl.dart';
import 'dart:developer' as dev;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'local_db.dart';

// ═══════════════════════════════════════════════════════════════════
// db.dart — COMPLETE REWRITE for web+mobile data sync
//
// Web app table    → Flutter local table  → Key column mapping
// "Medicine"       → medicines            → pp→cost, tps→tabs, gst(num)→gst(str)
// "Invoice"        → invoices             → invNo→invoice_number, patient→patient_name, grand→total
// "InvoiceItem"    → invoice_items        → invoiceId→invoice_id, name→medicine_name, price→mrp
// "Distributor"    → distributors         → contact→contact_person, drug→drug_license, gstin→gst_no
// "CustomerCredit" → credit_ledger        → totalDebit→amount, totalPaid→paid
// "CreditPayment"  → (inside recordPayment)
// "Purchase"       → purchases            → billNo→invoice_number, grand→total_amount
// "PurchaseItem"   → purchase_items       → price→mrp
// ═══════════════════════════════════════════════════════════════════

const _uuid = Uuid();
final _sb   = Supabase.instance.client;

// ─────────────────────────────────────────────────────────────────
// MODELS
// ─────────────────────────────────────────────────────────────────

class Medicine {
  final String id, name, category, batch, gst, expiry, status;
  final int strips, tabs;
  final double mrp, cost;

  Medicine({required this.id, required this.name, required this.category,
    required this.batch, required this.gst, required this.expiry,
    required this.status, required this.strips, required this.tabs,
    required this.mrp, required this.cost});

  factory Medicine.fromWeb(Map<String, dynamic> r) {
    final gstNum = (r['gst'] as num?)?.toDouble() ?? 5.0;
    return Medicine(
      id:       r['id']?.toString() ?? _uuid.v4(),
      name:     r['name']?.toString() ?? '',
      category: r['category']?.toString() ?? 'Tablet',
      batch:    r['batch']?.toString() ?? '',
      gst:      '${gstNum.toStringAsFixed(0)}%',
      expiry:   r['expiry']?.toString() ?? '',
      status:   'Active',
      strips:   (r['strips'] as num?)?.toInt() ?? 0,
      tabs:     (r['tps'] as num?)?.toInt() ?? 0,
      mrp:      (r['mrp'] as num?)?.toDouble() ?? 0,
      cost:     (r['pp'] as num?)?.toDouble() ?? 0,
    );
  }

  factory Medicine.fromMap(Map<String, dynamic> m) => Medicine(
    id:       m['id']?.toString() ?? _uuid.v4(),
    name:     m['name']?.toString() ?? '',
    category: m['category']?.toString() ?? 'Tablet',
    batch:    m['batch']?.toString() ?? '',
    gst:      m['gst']?.toString() ?? '5%',
    expiry:   m['expiry']?.toString() ?? '',
    status:   m['status']?.toString() ?? 'Active',
    strips:   (m['strips'] as num?)?.toInt() ?? 0,
    tabs:     (m['tabs'] as num?)?.toInt() ?? 0,
    mrp:      (m['mrp'] as num?)?.toDouble() ?? 0,
    cost:     (m['cost'] as num?)?.toDouble() ?? 0,
  );

  bool get isOut  => strips == 0;
  bool get isSoon => status == 'Soon';

  Map<String, dynamic> toLocal() => {
    'id': id, 'name': name, 'category': category, 'batch': batch,
    'gst': gst, 'expiry': expiry, 'status': status,
    'strips': strips, 'tabs': tabs, 'mrp': mrp, 'cost': cost,
  };
}

class Invoice {
  final String id, number, patientName, doctorName, status, date;
  final int itemCount;
  final double total, gstAmount;

  Invoice({required this.id, required this.number, required this.patientName,
    required this.doctorName, required this.status, required this.date,
    required this.itemCount, required this.total, required this.gstAmount});

  factory Invoice.fromWeb(Map<String, dynamic> r) {
    final cancelled = r['cancelled'] == true;
    final isCredit  = r['isCredit']  == true;
    return Invoice(
      id:          r['id']?.toString() ?? _uuid.v4(),
      number:      r['invNo']?.toString() ?? '',
      patientName: r['patient']?.toString() ?? '',
      doctorName:  r['doctor']?.toString() ?? '',
      status:      cancelled ? 'Cancelled' : isCredit ? 'Credit' : 'Active',
      date:        r['date']?.toString() ?? '',
      itemCount:   (r['item_count'] as num?)?.toInt() ?? 0,
      total:       (r['grand'] as num?)?.toDouble() ?? 0,
      gstAmount:   (r['gstTotal'] as num?)?.toDouble() ?? 0,
    );
  }

  factory Invoice.fromMap(Map<String, dynamic> m) => Invoice(
    id:          m['id']?.toString() ?? _uuid.v4(),
    number:      m['invoice_number']?.toString() ?? '',
    patientName: m['patient_name']?.toString() ?? '',
    doctorName:  m['doctor_name']?.toString() ?? '',
    status:      m['status']?.toString() ?? 'Active',
    date:        m['date']?.toString() ?? '',
    itemCount:   (m['item_count'] as num?)?.toInt() ?? 0,
    total:       (m['total'] as num?)?.toDouble() ?? 0,
    gstAmount:   (m['gst_amount'] as num?)?.toDouble() ?? 0,
  );
}

class Distributor {
  final String id, name, contactPerson, phone, email, address, drugLicense, gstNo;
  final int medicineCount;

  Distributor({required this.id, required this.name, required this.contactPerson,
    required this.phone, required this.email, required this.address,
    required this.drugLicense, required this.gstNo, required this.medicineCount});

  factory Distributor.fromWeb(Map<String, dynamic> r) => Distributor(
    id:            r['id']?.toString() ?? _uuid.v4(),
    name:          r['name']?.toString() ?? '',
    contactPerson: r['contact']?.toString() ?? '-',
    phone:         r['phone']?.toString() ?? '-',
    email:         r['email']?.toString() ?? '-',
    address:       r['address']?.toString() ?? '-',
    drugLicense:   r['drug']?.toString() ?? '-',
    gstNo:         r['gstin']?.toString() ?? '-',
    medicineCount: (r['medicine_count'] as num?)?.toInt() ?? 0,
  );

  factory Distributor.fromMap(Map<String, dynamic> m) => Distributor(
    id:            m['id']?.toString() ?? _uuid.v4(),
    name:          m['name']?.toString() ?? '',
    contactPerson: m['contact_person']?.toString() ?? '-',
    phone:         m['phone']?.toString() ?? '-',
    email:         m['email']?.toString() ?? '-',
    address:       m['address']?.toString() ?? '-',
    drugLicense:   m['drug_license']?.toString() ?? '-',
    gstNo:         m['gst_no']?.toString() ?? '-',
    medicineCount: (m['medicine_count'] as num?)?.toInt() ?? 0,
  );
}

class CreditEntry {
  final String id, patientName, invoiceNumber, date, status, phone;
  final double amount, paid, balance;

  CreditEntry({required this.id, required this.patientName,
    required this.invoiceNumber, required this.date, required this.status,
    required this.amount, required this.paid, required this.balance,
    this.phone = ''});

  factory CreditEntry.fromWeb(Map<String, dynamic> r) {
    final debit   = (r['totalDebit'] as num?)?.toDouble() ?? 0;
    final paid    = (r['totalPaid']  as num?)?.toDouble() ?? 0;
    final balance = (debit - paid).clamp(0.0, double.infinity);
    return CreditEntry(
      id:            r['id']?.toString() ?? _uuid.v4(),
      patientName:   r['name']?.toString() ?? '',
      invoiceNumber: '',
      date:          (r['updatedAt'] ?? r['createdAt'])
                         ?.toString().substring(0, 10) ?? '',
      status:        balance <= 0 ? 'Paid' : paid > 0 ? 'Partial' : 'Pending',
      amount:        debit,
      paid:          paid,
      balance:       balance,
      phone:         r['phone']?.toString() ?? '',
    );
  }

  factory CreditEntry.fromMap(Map<String, dynamic> m) => CreditEntry(
    id:            m['id']?.toString() ?? _uuid.v4(),
    patientName:   m['patient_name']?.toString() ?? '',
    invoiceNumber: m['invoice_number']?.toString() ?? '',
    date:          m['date']?.toString() ?? '',
    status:        m['status']?.toString() ?? 'Pending',
    amount:        (m['amount'] as num?)?.toDouble() ?? 0,
    paid:          (m['paid']   as num?)?.toDouble() ?? 0,
    balance:       (m['balance'] as num?)?.toDouble() ?? 0,
    phone:         m['phone']?.toString() ?? '',
  );
}

class PurchaseEntry {
  final String id, distributorName, date, invoiceNumber;
  final int itemCount;
  final double totalAmount;

  PurchaseEntry({required this.id, required this.distributorName,
    required this.date, required this.invoiceNumber,
    required this.itemCount, required this.totalAmount});

  factory PurchaseEntry.fromWeb(Map<String, dynamic> r) {
    final dist = r['Distributor'] as Map<String, dynamic>?;
    return PurchaseEntry(
      id:              r['id']?.toString() ?? _uuid.v4(),
      distributorName: dist?['name']?.toString() ?? '-',
      date:            r['date']?.toString() ?? '',
      invoiceNumber:   r['billNo']?.toString() ?? '',
      itemCount:       (r['item_count'] as num?)?.toInt() ?? 0,
      totalAmount:     (r['grand'] as num?)?.toDouble() ?? 0,
    );
  }

  factory PurchaseEntry.fromMap(Map<String, dynamic> m) => PurchaseEntry(
    id:              m['id']?.toString() ?? _uuid.v4(),
    distributorName: m['distributor_name']?.toString() ?? '',
    date:            m['date']?.toString() ?? '',
    invoiceNumber:   m['invoice_number']?.toString() ?? '',
    itemCount:       (m['item_count'] as num?)?.toInt() ?? 0,
    totalAmount:     (m['total_amount'] as num?)?.toDouble() ?? 0,
  );
}

class PurchaseItemDetail {
  final String medicineName, batch, distributorName, date, invoiceNumber;
  final int qty;
  final double mrp, cost;

  PurchaseItemDetail({required this.medicineName, required this.batch,
    required this.distributorName, required this.date,
    required this.invoiceNumber, required this.qty,
    required this.mrp, required this.cost});

  factory PurchaseItemDetail.fromMap(Map<String, dynamic> m) => PurchaseItemDetail(
    medicineName:    m['medicine_name']?.toString() ?? '',
    batch:           m['batch']?.toString() ?? '',
    distributorName: m['distributor_name']?.toString() ?? '',
    date:            m['date']?.toString() ?? '',
    invoiceNumber:   m['invoice_number']?.toString() ?? '',
    qty:             (m['qty'] as num?)?.toInt() ?? 0,
    mrp:             (m['mrp'] as num?)?.toDouble() ?? 0,
    cost:            (m['cost'] as num?)?.toDouble() ?? 0,
  );
}

class DashboardStats {
  final int total, expired, expiringSoon, outOfStock;
  final double inventoryValue, totalRevenue, grossProfit, gstCollected;
  final List<double> monthlyRevenue;

  DashboardStats({required this.total, required this.expired,
    required this.expiringSoon, required this.outOfStock,
    required this.inventoryValue, required this.totalRevenue,
    required this.grossProfit, required this.gstCollected,
    required this.monthlyRevenue});
}

// ─────────────────────────────────────────────────────────────────
// DB SERVICE
// ─────────────────────────────────────────────────────────────────
class DbService {
  static String? get _uid => _sb.auth.currentUser?.id;

  // Pull from web app table → transform → store in local SQLite cache
  static Future<void> _pullTable(String localTable) async {
    final uid = _uid;
    if (uid == null) return;
    try {
      switch (localTable) {

        case 'medicines':
          final rows = await _sb.from('Medicine')
              .select().eq('user_id', uid).order('name');
          final local = (rows as List).map((r) {
            final m = Medicine.fromWeb(Map<String, dynamic>.from(r as Map));
            return {...m.toLocal(), 'user_id': uid};
          }).toList();
          if (local.isNotEmpty) await LocalDb.replaceAll('medicines', local);
          break;

        case 'invoices':
          final rows = await _sb.from('Invoice')
              .select().eq('user_id', uid).neq('deleted', true)
              .order('createdAt', ascending: false);
          final invList = rows as List;
          // Count items per invoice
          final Map<String, int> counts = {};
          if (invList.isNotEmpty) {
            final ids = invList.map((r) => (r as Map)['id']).toList();
            try {
              final items = await _sb.from('InvoiceItem')
                  .select('invoiceId').inFilter('invoiceId', ids);
              for (final item in items as List) {
                final k = (item as Map)['invoiceId']?.toString() ?? '';
                counts[k] = (counts[k] ?? 0) + 1;
              }
            } catch (_) {}
          }
          final local = invList.map((r) {
            final row = Map<String, dynamic>.from(r as Map);
            final inv = Invoice.fromWeb(row);
            return {
              'id': inv.id, 'user_id': uid,
              'invoice_number': inv.number,
              'patient_name':   inv.patientName,
              'doctor_name':    inv.doctorName,
              'status':         inv.status,
              'date':           inv.date,
              'item_count':     counts[inv.id] ?? 0,
              'total':          inv.total,
              'gst_amount':     inv.gstAmount,
              'created_at':     row['createdAt']?.toString() ?? '',
            };
          }).toList();
          if (local.isNotEmpty) await LocalDb.replaceAll('invoices', local);
          break;

        case 'distributors':
          final rows = await _sb.from('Distributor')
              .select().eq('user_id', uid).order('name');
          final Map<String, int> medCounts = {};
          try {
            final meds = await _sb.from('Medicine')
                .select('distId').eq('user_id', uid);
            for (final m in meds as List) {
              final k = (m as Map)['distId']?.toString() ?? '';
              if (k.isNotEmpty) medCounts[k] = (medCounts[k] ?? 0) + 1;
            }
          } catch (_) {}
          final local = (rows as List).map((r) {
            final row  = Map<String, dynamic>.from(r as Map);
            final dist = Distributor.fromWeb(row);
            return {
              'id': dist.id, 'user_id': uid,
              'name':           dist.name,
              'contact_person': dist.contactPerson,
              'phone':          dist.phone,
              'email':          dist.email,
              'address':        dist.address,
              'drug_license':   dist.drugLicense,
              'gst_no':         dist.gstNo,
              'medicine_count': medCounts[dist.id] ?? 0,
              'created_at':     row['createdAt']?.toString() ?? '',
            };
          }).toList();
          if (local.isNotEmpty) await LocalDb.replaceAll('distributors', local);
          break;

        case 'purchases':
          // Query by BOTH user_id (UUID for Flutter records) and userId (int for web records)
          final intUid    = await _getIntUserId();
          final rowsUUID  = await _sb.from('Purchase')
              .select()
              .eq('user_id', uid)
              .order('createdAt', ascending: false);
          final rowsINT   = await _sb.from('Purchase')
              .select()
              .eq('userId', intUid)
              .order('createdAt', ascending: false);
          // Merge & deduplicate
          final seen = <int>{};
          final allRows = <Map<String, dynamic>>[];
          for (final r in [...(rowsUUID as List), ...(rowsINT as List)]) {
            final id = ((r as Map)['id'] as num).toInt();
            if (seen.add(id)) allRows.add(Map<String, dynamic>.from(r));
          }
          // Fetch distributor names separately (avoid join issues)
          final distIds = allRows
              .map((r) => r['distId'])
              .where((d) => d != null)
              .toSet()
              .toList();
          final distMap = <int, String>{};
          if (distIds.isNotEmpty) {
            try {
              final dists = await _sb.from('Distributor')
                  .select('id, name')
                  .inFilter('id', distIds);
              for (final d in dists as List) {
                distMap[(d as Map)['id'] as int] = d['name']?.toString() ?? '-';
              }
            } catch (_) {}
          }
          final local = allRows.map((row) {
            final distId   = row['distId'] as int?;
            final distName = distMap[distId] ?? '-';
            final date     = row['date']?.toString() ?? row['createdAt']?.toString() ?? '';
            return {
              'id':               row['id'].toString(),
              'user_id':          uid,
              'invoice_number':   row['billNo']?.toString() ?? '',
              'distributor_name': distName,
              'distributor_id':   distId?.toString() ?? '',
              'date':             date,
              'item_count':       0,
              'total_amount':     (row['grand'] as num?)?.toDouble() ?? 0,
              'created_at':       row['createdAt']?.toString() ?? '',
            };
          }).toList();
          if (local.isNotEmpty) await LocalDb.replaceAll('purchases', local);
          break;

        case 'credit_ledger':
          final rows = await _sb.from('CustomerCredit')
              .select().eq('user_id', uid)
              .order('updatedAt', ascending: false);
          final local = (rows as List).map((r) {
            final row = Map<String, dynamic>.from(r as Map);
            final c   = CreditEntry.fromWeb(row);
            return {
              'id': c.id, 'user_id': uid,
              'invoice_id':     '',
              'invoice_number': '',
              'patient_name':   c.patientName,
              'phone':          c.phone,
              'date':           c.date,
              'amount':         c.amount,
              'paid':           c.paid,
              'balance':        c.balance,
              'status':         c.status,
              'created_at':     row['createdAt']?.toString() ?? '',
            };
          }).toList();
          if (local.isNotEmpty) await LocalDb.replaceAll('credit_ledger', local);
          break;
      }
    } catch (e) {
      dev.log('_pullTable $localTable error: $e', name: 'DbService');
    }
  }

  static Future<void> _ensureData(String t) async {
    if (await LocalDb.count(t) == 0) await _pullTable(t);
  }

  // ══════════════════════════════════════════════════════════════
  // MEDICINES
  // ══════════════════════════════════════════════════════════════
  static Future<List<Medicine>> getMedicines({String? q, String? filter}) async {
    await _ensureData('medicines');
    final rows = await LocalDb.getMedicines(query: q, statusFilter: filter);
    return _applyExpiryStatus(rows.map(Medicine.fromMap).toList());
  }

  static Future<List<Medicine>> getExpiringSoon() async {
    await _ensureData('medicines');
    final rows = await LocalDb.getMedicines(statusFilter: 'Soon');
    return rows.map(Medicine.fromMap).toList();
  }

  static Future<List<Medicine>> getOutOfStock() async {
    await _ensureData('medicines');
    final rows = await LocalDb.getMedicines(statusFilter: 'Out of Stock');
    return rows.map(Medicine.fromMap).toList();
  }

  static Future<void> saveMedicines(List<Map<String, dynamic>> meds) async {
    final uid = _uid;
    if (uid == null) return;
    for (final m in meds) {
      try {
        final gstNum = double.tryParse(
            (m['gst'] ?? '5').toString().replaceAll('%', '')) ?? 5.0;
        final intId = await _getIntUserId();
        final now = DateTime.now().toIso8601String();
        final webRow = {
          'user_id':      uid,
          'userId':       intId,
          'name':         m['name'] ?? '',
          'batch':        m['batch'] ?? '',
          'expiry':       m['expiry'] ?? '',
          'strips':       (m['strips'] as num?)?.toDouble() ?? 0,
          'tps':          (m['tabs'] as num?)?.toInt() ?? 0,
          'mrp':          (m['mrp'] as num?)?.toDouble() ?? 0,
          'pp':           (m['cost'] as num?)?.toDouble() ?? 0,
          'gst':          gstNum,
          'category':     m['category'] ?? 'Tablet',
          'mfr':          m['mfr']?.toString() ?? '',
          'purchaseDate': m['purchaseDate']?.toString() ?? '',
          'createdAt':    now,   // ← required NOT NULL
          'updatedAt':    now,   // ← required NOT NULL
        };
        final result = await _sb.from('Medicine')
            .insert(webRow).select('id').single();
        final newId = result['id'].toString();
        await LocalDb.saveMedicines([{
          ...m, 'id': newId, 'user_id': uid, 'status': 'Active',
        }]);
      } catch (e) {
        dev.log('saveMedicine error: $e', name: 'DbService');
      }
    }
  }

  static Future<void> deleteMedicine(String id) async {
    try {
      final parsed = int.tryParse(id);
      if (parsed != null) {
        await _sb.from('Medicine').delete().eq('id', parsed);
      }
    } catch (_) {}
    await LocalDb.deleteMedicine(id);
  }

  static Future<void> updateMedicine(String id, Map<String, dynamic> data) async {
    final webData = <String, dynamic>{};
    if (data['name']     != null) webData['name']     = data['name'];
    if (data['batch']    != null) webData['batch']    = data['batch'];
    if (data['expiry']   != null) webData['expiry']   = data['expiry'];
    if (data['strips']   != null) webData['strips']   = data['strips'];
    if (data['tabs']     != null) webData['tps']      = data['tabs'];
    if (data['mrp']      != null) webData['mrp']      = data['mrp'];
    if (data['cost']     != null) webData['pp']       = data['cost'];
    if (data['category'] != null) webData['category'] = data['category'];
    if (data['gst']      != null) {
      webData['gst'] = double.tryParse(
          data['gst'].toString().replaceAll('%', '')) ?? 5.0;
    }
    if (webData.isNotEmpty) {
      try {
        final parsed = int.tryParse(id);
        if (parsed != null) {
          await _sb.from('Medicine').update(webData).eq('id', parsed);
        }
      } catch (e) {
        dev.log('updateMedicine Supabase error: $e', name: 'DbService');
      }
    }
    await LocalDb.updateMedicine(id, data);
  }

  // ══════════════════════════════════════════════════════════════
  // INVOICES
  // ══════════════════════════════════════════════════════════════
  static Future<List<Invoice>> getInvoices({String? status}) async {
    await _ensureData('invoices');
    final rows = await LocalDb.getInvoices(status: status);
    return rows.map(Invoice.fromMap).toList();
  }

  // Cache the integer userId after login (needed for Prisma tables)
  static int? _intUserId;
  // Public version so screens can call it directly
  static Future<int> getIntUserIdPublic() => _getIntUserId();
  static Future<int> _getIntUserId() async {
    if (_intUserId != null) return _intUserId!;
    final uid = _uid;
    if (uid == null) throw Exception('Not logged in');
    try {
      // First try user_profiles.legacy_int_id (most reliable)
      final profile = await _sb.from('user_profiles')
          .select('legacy_int_id').eq('id', uid).maybeSingle();
      final legacyId = profile?['legacy_int_id'];
      if (legacyId != null) {
        _intUserId = (legacyId as num).toInt();
        return _intUserId!;
      }
    } catch (_) {}
    try {
      // Fallback: query public."User" table by email
      final email = _sb.auth.currentUser?.email;
      if (email != null) {
        final row = await _sb.from('User').select('id')
            .ilike('email', email).maybeSingle();
        if (row != null) {
          _intUserId = (row['id'] as num).toInt();
          // Cache it in user_profiles for next time
          try {
            await _sb.from('user_profiles').update(
              {'legacy_int_id': _intUserId}).eq('id', uid);
          } catch (_) {}
          return _intUserId!;
        }
      }
    } catch (_) {}
    return 0; // 0 means new user with no legacy records
  }

  static Future<String> saveInvoice(
    Map<String, dynamic> invoice,
    List<Map<String, dynamic>> items, {
    bool addToCredit = false,
    String phone = '',
  }) async {
    final uid = _uid;
    if (uid == null) throw Exception('Not logged in');
    final intId   = await _getIntUserId();
    final now     = DateTime.now();
    final nowStr  = now.toIso8601String();
    final dateStr = invoice['date'] ?? DateFormat('yyyy-MM-dd').format(now);
    final total   = (invoice['total'] as num?)?.toDouble() ?? 0;
    final gstAmt  = (invoice['gst_amount'] as num?)?.toDouble() ?? 0;

    final webInv = {
      'user_id':   uid,
      'userId':    intId,
      'invNo':     invoice['invoice_number'] ?? '',
      'date':      dateStr,
      'patient':   invoice['patient_name'] ?? '',
      'phone':     phone,
      'doctor':    invoice['doctor_name'] ?? '',
      'subtotal':  total - gstAmt,
      'gstTotal':  gstAmt,
      'grand':     total,
      'unitMode':  invoice['unit_mode'] ?? 'Strips',
      'isCredit':  addToCredit,
      'deleted':   false,
      'cancelled': false,
      'adjustment': 0.0,
      'createdAt': nowStr,          // ← required NOT NULL
    };

    final result = await _sb.from('Invoice')
        .insert(webInv).select('id').single();
    final newId      = result['id'].toString();
    final invoiceIntId = int.tryParse(newId);

    // Insert InvoiceItems
    for (final item in items) {
      final gstPct   = (item['gst_pct']  as num?)?.toDouble() ?? 0;
      final qty      = (item['qty']      as num?)?.toDouble() ?? 0;
      final price    = (item['mrp']      as num?)?.toDouble() ?? 0;
      final discPct  = (item['discount'] as num?)?.toDouble() ?? 0;
      final itemTot  = (item['amount']   as num?)?.toDouble() ?? 0;
      try {
        await _sb.from('InvoiceItem').insert({
          'user_id':    uid,
          'invoiceId':  invoiceIntId,
          'name':       item['medicine_name'] ?? '',
          'batch':      item['batch'] ?? '',
          'expiry':     item['expiry'] ?? '',
          'qty':        qty,
          'price':      price,
          'unit':       item['unit'] ?? 'Strips',
          'gstPct':     gstPct,
          'gstAmt':     itemTot * gstPct / (100 + gstPct),
          'discPct':    discPct,
          'moneySaved': price * qty * discPct / 100,
          'total':      itemTot,
          'pp':         (item['cost'] as num?)?.toDouble() ?? 0,
          'tps':        (item['tps']  as num?)?.toInt() ?? 0,
        });
      } catch (_) {}

      // Deduct stock
      final medId = int.tryParse(item['medicine_id']?.toString() ?? '');
      final qtyInt = qty.toInt();
      if (medId != null && qtyInt > 0) {
        try {
          final existing = await _sb.from('Medicine')
              .select('strips').eq('id', medId).single();
          final current   = (existing['strips'] as num?)?.toInt() ?? 0;
          final newStrips = (current - qtyInt).clamp(0, current);
          await _sb.from('Medicine')
              .update({'strips': newStrips}).eq('id', medId);
        } catch (_) {}
      }
    }

    // Credit ledger
    if (addToCredit) {
      await _upsertCustomerCredit(
        uid: uid, name: invoice['patient_name'] ?? '',
        phone: phone, addAmount: total,
      );
    }

    // Cache locally
    await LocalDb.saveInvoice({
      'id': newId, 'user_id': uid,
      'invoice_number': invoice['invoice_number'] ?? '',
      'patient_name':   invoice['patient_name'] ?? '',
      'doctor_name':    invoice['doctor_name'] ?? '',
      'status':         addToCredit ? 'Credit' : 'Active',
      'date':           dateStr,
      'item_count':     items.length,
      'total':          total,
      'gst_amount':     gstAmt,
      'created_at':     now.toIso8601String(),
    }, items.map((i) => {
      ...i, 'id': i['id'] ?? _uuid.v4(), 'invoice_id': newId,
    }).toList());

    return newId;
  }

  static Future<void> cancelInvoice(String id) async {
    try {
      final parsed = int.tryParse(id);
      if (parsed != null) {
        await _sb.from('Invoice').update({
          'cancelled': true, 'cancelledAt': DateTime.now().toIso8601String(),
        }).eq('id', parsed);
      }
    } catch (_) {}
    await LocalDb.updateInvoice(id, {'status': 'Cancelled'});
  }

  static Future<void> deleteInvoice(String id) async {
    try {
      final parsed = int.tryParse(id);
      if (parsed != null) {
        await _sb.from('Invoice').update({
          'deleted': true, 'deletedAt': DateTime.now().toIso8601String(),
        }).eq('id', parsed);
      }
    } catch (_) {}
    await LocalDb.updateInvoice(id, {'status': 'Deleted'});
  }

  static Future<List<Map<String, dynamic>>> getInvoiceItems(String invoiceId) async {
    final local = await LocalDb.getInvoiceItems(invoiceId);
    if (local.isNotEmpty) return local;
    try {
      final parsed = int.tryParse(invoiceId);
      if (parsed == null) return [];
      final rows = await _sb.from('InvoiceItem')
          .select().eq('invoiceId', parsed);
      return (rows as List).map((r) {
        final row = Map<String, dynamic>.from(r as Map);
        return {
          'id':            row['id']?.toString() ?? _uuid.v4(),
          'invoice_id':    invoiceId,
          'medicine_id':   row['medicineId']?.toString() ?? '',
          'medicine_name': row['name']?.toString() ?? '',
          'batch':         row['batch']?.toString() ?? '',
          'qty':           (row['qty'] as num?)?.toInt() ?? 0,
          'mrp':           (row['price'] as num?)?.toDouble() ?? 0,
          'gst_pct':       (row['gstPct'] as num?)?.toDouble() ?? 0,
          'discount':      (row['discPct'] as num?)?.toDouble() ?? 0,
          'amount':        (row['total'] as num?)?.toDouble() ?? 0,
        };
      }).toList();
    } catch (_) { return []; }
  }

  // ══════════════════════════════════════════════════════════════
  // DISTRIBUTORS
  // ══════════════════════════════════════════════════════════════
  static Future<List<Distributor>> getDistributors() async {
    await _ensureData('distributors');
    final rows = await LocalDb.getDistributors();
    return rows.map(Distributor.fromMap).toList();
  }

  static Future<void> saveDistributor(Map<String, dynamic> data) async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final intId2 = await _getIntUserId();
      final now3 = DateTime.now().toIso8601String();
      final result = await _sb.from('Distributor').insert({
        'user_id':   uid,
        'userId':    intId2,
        'name':      data['name'] ?? '',
        'contact':   data['contact_person'] ?? '',
        'phone':     data['phone'] ?? '',
        'email':     data['email'] ?? '',
        'gstin':     data['gst_no'] ?? '',
        'drug':      data['drug_license'] ?? '',
        'address':   data['address'] ?? '',
        'createdAt': now3,          // ← required NOT NULL
      }).select('id').single();
      final newId = result['id'].toString();
      await LocalDb.saveDistributor({
        ...data, 'id': newId, 'user_id': uid, 'medicine_count': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      dev.log('saveDistributor error: $e', name: 'DbService');
    }
  }

  static Future<void> deleteDistributor(String id) async {
    try {
      final parsed = int.tryParse(id);
      if (parsed != null) {
        await _sb.from('Distributor').delete().eq('id', parsed);
      }
    } catch (_) {}
    await LocalDb.deleteDistributor(id);
  }

  // ══════════════════════════════════════════════════════════════
  // PURCHASES
  // ══════════════════════════════════════════════════════════════
  static Future<List<PurchaseEntry>> getPurchases() async {
    await _ensureData('purchases');
    final rows = await LocalDb.getPurchases();
    return rows.map(PurchaseEntry.fromMap).toList();
  }

  static Future<void> savePurchase(
    Map<String, dynamic> purchase,
    List<Map<String, dynamic>> items,
  ) async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final grand  = (purchase['total_amount'] as num?)?.toDouble() ?? 0;
      final distId = int.tryParse(purchase['distributor_id']?.toString() ?? '');
      final intIdP = await _getIntUserId();
      final now4 = DateTime.now().toIso8601String();
      final result = await _sb.from('Purchase').insert({
        'user_id':   uid,
        'userId':    intIdP,
        'distId':    distId,
        'billNo':    purchase['invoice_number'] ?? '',
        'date':      purchase['date'] ?? DateFormat('yyyy-MM-dd').format(DateTime.now()),
        'subtotal':  grand,
        'gstTotal':  0.0,
        'grand':     grand,
        'isPaied':   false,
        'createdAt': now4,          // ← required NOT NULL
      }).select('id').single();
      final newId      = result['id'].toString();
      final purchaseIntId = int.tryParse(newId);

      for (final item in items) {
        try {
          await _sb.from('PurchaseItem').insert({
            'purchaseId': purchaseIntId,
            'name':       item['medicine_name'] ?? '',
            'batch':      item['batch'] ?? '',
            'expiry':     item['expiry'] ?? '',
            'qty':        (item['qty'] as num?)?.toDouble() ?? 0,
            'price':      (item['mrp'] as num?)?.toDouble() ?? 0,
            'tps':        (item['tps'] as num?)?.toInt() ?? 0,
          });
        } catch (_) {}
      }

      await LocalDb.savePurchase({
        ...purchase, 'id': newId, 'user_id': uid,
        'item_count': items.length,
        'created_at': DateTime.now().toIso8601String(),
      }, items.map((i) => {...i, 'id': i['id'] ?? _uuid.v4(), 'purchase_id': newId}).toList());
    } catch (e) {
      dev.log('savePurchase error: $e', name: 'DbService');
    }
  }

  static Future<List<PurchaseItemDetail>> searchPurchaseItems(
      {String? medicineName, String? batch}) async {
    final rows = await LocalDb.searchPurchaseItems(
        medicineName: medicineName, batch: batch);
    return rows.map(PurchaseItemDetail.fromMap).toList();
  }

  // ══════════════════════════════════════════════════════════════
  // CREDIT LEDGER
  // ══════════════════════════════════════════════════════════════
  static Future<List<CreditEntry>> getCreditEntries() async {
    await _ensureData('credit_ledger');
    final rows = await LocalDb.getCreditEntries();
    return rows.map(CreditEntry.fromMap).toList();
  }

  static Future<void> saveCreditEntry(Map<String, dynamic> data) async {
    final uid = _uid;
    if (uid == null) return;
    await _upsertCustomerCredit(
      uid:       uid,
      name:      data['patient_name'] ?? '',
      phone:     data['phone'] ?? '',
      addAmount: (data['amount'] as num?)?.toDouble() ?? 0,
    );
    await LocalDb.saveCreditEntry({
      ...data, 'id': data['id'] ?? _uuid.v4(), 'user_id': uid,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  static Future<void> recordPayment(String id, double amount) async {
    // Update local cache
    final entries = await LocalDb.getCreditEntries();
    final row = entries.firstWhere((e) => e['id'] == id,
        orElse: () => throw Exception('Credit entry not found'));
    final prevPaid  = (row['paid']   as num?)?.toDouble() ?? 0;
    final entryAmt  = (row['amount'] as num?)?.toDouble() ?? 0;
    final newPaid   = prevPaid + amount;
    final newBal    = (entryAmt - newPaid).clamp(0.0, double.infinity);
    final update = {
      'paid': newPaid, 'balance': newBal,
      'status': newBal <= 0 ? 'Paid' : 'Partial',
    };
    await LocalDb.updateCreditEntry(id, update);

    // Update Supabase CustomerCredit + insert CreditPayment
    try {
      final parsed = int.tryParse(id);
      if (parsed != null) {
        final existing = await _sb.from('CustomerCredit')
            .select('id, totalPaid').eq('id', parsed).maybeSingle();
        if (existing != null) {
          final curPaid = (existing['totalPaid'] as num?)?.toDouble() ?? 0;
          await _sb.from('CustomerCredit')
              .update({'totalPaid': curPaid + amount}).eq('id', parsed);
          await _sb.from('CreditPayment').insert({
            'creditId': parsed,
            'amount':   amount,
            'note':     'Payment via mobile app',
            'date':     DateFormat('yyyy-MM-dd').format(DateTime.now()),
          });
        }
      }
    } catch (e) {
      dev.log('recordPayment Supabase error: $e', name: 'DbService');
    }
  }

  static Future<void> _upsertCustomerCredit({
    required String uid, required String name,
    required String phone, required double addAmount,
  }) async {
    try {
      final existing = await _sb.from('CustomerCredit')
          .select('id, totalDebit')
          .eq('user_id', uid).eq('name', name).maybeSingle();
      if (existing != null) {
        final cur = (existing['totalDebit'] as num?)?.toDouble() ?? 0;
        await _sb.from('CustomerCredit')
            .update({'totalDebit': cur + addAmount}).eq('id', existing['id']);
      } else {
        final intIdC = await _getIntUserId();
        final now5 = DateTime.now().toIso8601String();
        await _sb.from('CustomerCredit').insert({
          'user_id':    uid,
          'userId':     intIdC,
          'name':       name,
          'phone':      phone,
          'totalDebit': addAmount,
          'totalPaid':  0.0,
          'createdAt':  now5,       // ← required NOT NULL
          'updatedAt':  now5,       // ← required NOT NULL
        });
      }
    } catch (e) {
      dev.log('_upsertCustomerCredit error: $e', name: 'DbService');
    }
  }

  // ══════════════════════════════════════════════════════════════
  // SALES & REPORTS
  // ══════════════════════════════════════════════════════════════
  static Future<List<Invoice>> getSalesHistory(
      {DateTime? from, DateTime? to}) async {
    await _ensureData('invoices');
    var rows = await LocalDb.getInvoices();
    if (from != null) rows = rows.where((r) {
      try { return !DateTime.parse(r['date']).isBefore(from); } catch (_) { return true; }
    }).toList();
    if (to != null) rows = rows.where((r) {
      try { return !DateTime.parse(r['date']).isAfter(to); } catch (_) { return true; }
    }).toList();
    return rows.map(Invoice.fromMap).toList();
  }

  static Future<Map<String, double>> getProfitLoss(
      DateTime from, DateTime to) async {
    final invoices  = await getSalesHistory(from: from, to: to);
    final purchases = await getPurchases();
    final revenue      = invoices.fold(0.0, (s, i) => s + i.total);
    final gstCollected = invoices.fold(0.0, (s, i) => s + i.gstAmount);
    final netSales     = revenue - gstCollected;
    final purchaseCost = purchases.where((p) {
      try {
        final d = DateTime.parse(p.date);
        return !d.isBefore(from) && !d.isAfter(to);
      } catch (_) { return false; }
    }).fold(0.0, (s, p) => s + p.totalAmount);
    final gross = netSales - purchaseCost;
    return {
      'revenue': revenue, 'gst': gstCollected, 'net_sales': netSales,
      'purchase': purchaseCost, 'gross': gross, 'net': gross,
    };
  }

  // ══════════════════════════════════════════════════════════════
  // DASHBOARD
  // ══════════════════════════════════════════════════════════════
  static Future<DashboardStats> getDashboardStats() async {
    final medicines = await getMedicines();
    final invoices  = await getInvoices();
    final total        = medicines.length;
    final expired      = medicines.where((m) => m.status == 'Expired').length;
    final expiringSoon = medicines.where((m) => m.isSoon).length;
    final oos          = medicines.where((m) => m.isOut).length;
    final invVal       = medicines.fold(0.0, (s, m) => s + m.cost * m.strips);
    final totalRev     = invoices.fold(0.0, (s, i) => s + i.total);
    final gstColl      = invoices.fold(0.0, (s, i) => s + i.gstAmount);
    final grossProfit  = (totalRev - gstColl) - invVal;
    final now = DateTime.now();
    final monthly = List.generate(6, (i) {
      final m = DateTime(now.year, now.month - 5 + i);
      return invoices.where((inv) {
        try {
          final d = DateTime.parse(inv.date);
          return d.year == m.year && d.month == m.month;
        } catch (_) { return false; }
      }).fold(0.0, (s, inv) => s + inv.total);
    });
    return DashboardStats(
      total: total, expired: expired, expiringSoon: expiringSoon,
      outOfStock: oos, inventoryValue: invVal, totalRevenue: totalRev,
      grossProfit: grossProfit, gstCollected: gstColl, monthlyRevenue: monthly,
    );
  }

  // ══════════════════════════════════════════════════════════════
  // FORCE FULL SYNC — called on login + manual refresh
  // ══════════════════════════════════════════════════════════════
  static Future<void> forceSync() async {
    for (final tbl in [
      'medicines', 'invoices', 'distributors', 'purchases', 'credit_ledger',
    ]) { await _pullTable(tbl); }
  }
}

// ─────────────────────────────────────────────────────────────────
// HELPERS
// ─────────────────────────────────────────────────────────────────
String fmtRs(double v) {
  if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)}L';
  if (v >= 1000)   return '₹${(v / 1000).toStringAsFixed(1)}k';
  return '₹${v.toStringAsFixed(2)}';
}
String fmtRsFull(double v) => '₹${v.toStringAsFixed(2)}';

List<Medicine> _applyExpiryStatus(List<Medicine> medicines) {
  final now  = DateTime.now();
  final soon = now.add(const Duration(days: 90));
  return medicines.map((m) {
    if (m.expiry.isEmpty) return m;
    DateTime? exp;
    try {
      if (m.expiry.contains('-') && m.expiry.length >= 7) {
        exp = DateTime.parse(m.expiry.length == 7 ? '${m.expiry}-01' : m.expiry);
      } else if (m.expiry.contains('/')) {
        final parts = m.expiry.split('/');
        if (parts.length == 2) exp = DateTime(int.parse(parts[1]), int.parse(parts[0]));
      } else {
        exp = DateFormat('MMM yyyy').parse(m.expiry);
      }
    } catch (_) { return m; }
    if (exp == null) return m;
    final newStatus = exp.isBefore(now) ? 'Expired'
        : exp.isBefore(soon) ? 'Soon' : 'Active';
    if (newStatus == m.status) return m;
    LocalDb.updateMedicine(m.id, {'status': newStatus});
    return Medicine(
      id: m.id, name: m.name, category: m.category, batch: m.batch,
      gst: m.gst, expiry: m.expiry, status: newStatus,
      strips: m.strips, tabs: m.tabs, mrp: m.mrp, cost: m.cost,
    );
  }).toList();
}
