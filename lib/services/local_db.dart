import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'dart:convert';

enum SyncOp { insert, update, delete }

class LocalDb {
  static Database? _db;

  static Future<Database> get db async {
    _db ??= await _init();
    return _db!;
  }

  static Future<Database> _init() async {
    final dir  = await getDatabasesPath();
    final path = p.join(dir, 'sp360_local.db');
    return openDatabase(path, version: 3, onCreate: _onCreate, onUpgrade: _onUpgrade);
  }

  static Future<void> _onCreate(Database db, int v) async {
    await db.execute('''CREATE TABLE medicines (
      id TEXT PRIMARY KEY, user_id TEXT, name TEXT NOT NULL, category TEXT DEFAULT 'Tablet',
      batch TEXT NOT NULL, strips INTEGER DEFAULT 0, tabs INTEGER DEFAULT 0,
      mrp REAL DEFAULT 0, cost REAL DEFAULT 0, gst TEXT DEFAULT '5%',
      expiry TEXT NOT NULL, status TEXT DEFAULT 'Active',
      synced INTEGER DEFAULT 0, created_at TEXT)''');

    await db.execute('''CREATE TABLE invoices (
      id TEXT PRIMARY KEY, user_id TEXT, invoice_number TEXT UNIQUE NOT NULL,
      patient_name TEXT NOT NULL, doctor_name TEXT DEFAULT 'NA',
      date TEXT NOT NULL, item_count INTEGER DEFAULT 0,
      total REAL DEFAULT 0, gst_amount REAL DEFAULT 0,
      status TEXT DEFAULT 'Active', synced INTEGER DEFAULT 0, created_at TEXT)''');

    await db.execute('''CREATE TABLE invoice_items (
      id TEXT PRIMARY KEY, invoice_id TEXT NOT NULL, medicine_id TEXT,
      medicine_name TEXT NOT NULL, batch TEXT, qty INTEGER DEFAULT 1,
      mrp REAL DEFAULT 0, discount REAL DEFAULT 0, gst_pct REAL DEFAULT 5,
      amount REAL DEFAULT 0)''');

    await db.execute('''CREATE TABLE distributors (
      id TEXT PRIMARY KEY, user_id TEXT, name TEXT NOT NULL,
      contact_person TEXT DEFAULT '-', phone TEXT DEFAULT '-',
      email TEXT DEFAULT '-', address TEXT DEFAULT '-',
      drug_license TEXT DEFAULT '-', gst_no TEXT DEFAULT '-',
      medicine_count INTEGER DEFAULT 0, synced INTEGER DEFAULT 0, created_at TEXT)''');

    await db.execute('''CREATE TABLE purchases (
      id TEXT PRIMARY KEY, user_id TEXT, invoice_number TEXT NOT NULL,
      distributor_name TEXT NOT NULL, distributor_id TEXT,
      date TEXT NOT NULL, item_count INTEGER DEFAULT 0,
      total_amount REAL DEFAULT 0, synced INTEGER DEFAULT 0, created_at TEXT)''');

    // Fix 10: purchase_items to enable medicine/batch search
    await db.execute('''CREATE TABLE purchase_items (
      id TEXT PRIMARY KEY, purchase_id TEXT NOT NULL,
      medicine_name TEXT NOT NULL, batch TEXT, qty INTEGER DEFAULT 0,
      mrp REAL DEFAULT 0, cost REAL DEFAULT 0,
      FOREIGN KEY(purchase_id) REFERENCES purchases(id) ON DELETE CASCADE)''');

    await db.execute('''CREATE TABLE credit_ledger (
      id TEXT PRIMARY KEY, user_id TEXT, invoice_id TEXT,
      invoice_number TEXT NOT NULL, patient_name TEXT NOT NULL,
      phone TEXT DEFAULT '', date TEXT NOT NULL,
      amount REAL DEFAULT 0, paid REAL DEFAULT 0, balance REAL DEFAULT 0,
      status TEXT DEFAULT 'Pending', synced INTEGER DEFAULT 0, created_at TEXT)''');

    await db.execute('''CREATE TABLE sync_queue (
      id INTEGER PRIMARY KEY AUTOINCREMENT, table_name TEXT NOT NULL,
      operation TEXT NOT NULL, record_id TEXT NOT NULL, payload TEXT NOT NULL,
      created_at TEXT NOT NULL, attempts INTEGER DEFAULT 0, last_error TEXT)''');
  }

  static Future<void> _onUpgrade(Database db, int oldV, int newV) async {
    if (oldV < 3) {
      // Add user_id columns
      for (final tbl in ['medicines','invoices','distributors','purchases','credit_ledger']) {
        try { await db.execute('ALTER TABLE $tbl ADD COLUMN user_id TEXT'); } catch (_) {}
      }
      // Add phone to credit_ledger
      try { await db.execute('ALTER TABLE credit_ledger ADD COLUMN phone TEXT DEFAULT \'\''); } catch (_) {}
      // Add purchase_items table
      try {
        await db.execute('''CREATE TABLE IF NOT EXISTS purchase_items (
          id TEXT PRIMARY KEY, purchase_id TEXT NOT NULL,
          medicine_name TEXT NOT NULL, batch TEXT, qty INTEGER DEFAULT 0,
          mrp REAL DEFAULT 0, cost REAL DEFAULT 0,
          FOREIGN KEY(purchase_id) REFERENCES purchases(id) ON DELETE CASCADE)''');
      } catch (_) {}
    }
  }

  // ── MEDICINES ──────────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getMedicines({String? query, String? statusFilter}) async {
    final d = await db;
    String where = '1=1'; final args = <dynamic>[];
    if (query != null && query.isNotEmpty) {
      where += ' AND (name LIKE ? OR batch LIKE ?)';
      args.addAll(['%$query%', '%$query%']);
    }
    if (statusFilter != null && statusFilter != 'All Status') {
      if (statusFilter == 'Out of Stock') { where += ' AND strips = 0'; }
      else { where += ' AND status = ?'; args.add(statusFilter); }
    }
    return d.query('medicines', where: where, whereArgs: args.isEmpty ? null : args, orderBy: 'name');
  }

  static Future<void> saveMedicines(List<Map<String, dynamic>> list) async {
    final d = await db; final b = d.batch();
    for (final m in list) b.insert('medicines', {...m, 'synced': 0}, conflictAlgorithm: ConflictAlgorithm.replace);
    await b.commit(noResult: true);
  }

  static Future<void> deleteMedicine(String id) async =>
      (await db).delete('medicines', where: 'id = ?', whereArgs: [id]);

  static Future<void> updateMedicine(String id, Map<String, dynamic> data) async =>
      (await db).update('medicines', data, where: 'id = ?', whereArgs: [id]);

  // ── Update invoice status ─────────────────────────────────────
  static Future<void> updateInvoice(String id, Map<String, dynamic> data) async =>
      (await db).update('invoices', {...data, 'synced': 0}, where: 'id = ?', whereArgs: [id]);

  // ── INVOICES ──────────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getInvoices({String? status}) async {
    final d = await db;
    if (status != null && status != 'All') {
      return d.query('invoices', where: 'status = ?', whereArgs: [status], orderBy: 'date DESC, created_at DESC');
    }
    return d.query('invoices', orderBy: 'date DESC, created_at DESC');
  }

  static Future<void> saveInvoice(Map<String, dynamic> invoice, List<Map<String, dynamic>> items) async {
    final d = await db;
    await d.insert('invoices', {...invoice, 'synced': 0}, conflictAlgorithm: ConflictAlgorithm.replace);
    for (final item in items) {
      await d.insert('invoice_items', item, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  static Future<List<Map<String, dynamic>>> getInvoiceItems(String invoiceId) async =>
      (await db).query('invoice_items', where: 'invoice_id = ?', whereArgs: [invoiceId]);

  // ── DISTRIBUTORS ──────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getDistributors() async =>
      (await db).query('distributors', orderBy: 'name');

  static Future<void> saveDistributor(Map<String, dynamic> d) async =>
      (await db).insert('distributors', {...d, 'synced': 0}, conflictAlgorithm: ConflictAlgorithm.replace);

  static Future<void> deleteDistributor(String id) async =>
      (await db).delete('distributors', where: 'id = ?', whereArgs: [id]);

  // ── PURCHASES ─────────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getPurchases() async =>
      (await db).query('purchases', orderBy: 'date DESC');

  static Future<void> savePurchase(Map<String, dynamic> purchase,
      List<Map<String, dynamic>> items) async {
    final d = await db;
    await d.insert('purchases', {...purchase, 'synced': 0}, conflictAlgorithm: ConflictAlgorithm.replace);
    for (final item in items) {
      await d.insert('purchase_items', item, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  // FIX 6: Save purchase item with distributor info directly
  static Future<void> savePurchaseItemDirect(Map<String, dynamic> item) async {
    final db = await LocalDb.db;
    await db.execute('''CREATE TABLE IF NOT EXISTS purchase_items_detail (
      id TEXT PRIMARY KEY,
      purchase_id TEXT,
      medicine_name TEXT,
      batch TEXT,
      qty INTEGER DEFAULT 0,
      mrp REAL DEFAULT 0,
      cost REAL DEFAULT 0,
      distributor_name TEXT,
      date TEXT,
      invoice_number TEXT
    )''');
    await db.insert('purchase_items_detail', item,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // Fix 10: search purchase items by medicine name or batch
  static Future<List<Map<String, dynamic>>> searchPurchaseItems({String? medicineName, String? batch}) async {
    final d = await db;
    if (medicineName != null && medicineName.isNotEmpty) {
      return d.rawQuery('''
        SELECT pi.*, p.distributor_name, p.date, p.invoice_number
        FROM purchase_items pi
        JOIN purchases p ON pi.purchase_id = p.id
        WHERE pi.medicine_name LIKE ?
        ORDER BY pi.medicine_name, p.date DESC
      ''', ['%$medicineName%']);
    }
    if (batch != null && batch.isNotEmpty) {
      return d.rawQuery('''
        SELECT pi.*, p.distributor_name, p.date, p.invoice_number
        FROM purchase_items pi
        JOIN purchases p ON pi.purchase_id = p.id
        WHERE pi.batch LIKE ?
        ORDER BY p.date DESC
      ''', ['%$batch%']);
    }
    return d.rawQuery('''
      SELECT pi.*, p.distributor_name, p.date, p.invoice_number
      FROM purchase_items pi
      JOIN purchases p ON pi.purchase_id = p.id
      ORDER BY p.date DESC
    ''');
  }

  // ── CREDIT LEDGER ──────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getCreditEntries() async =>
      (await db).query('credit_ledger', orderBy: 'date DESC');

  static Future<void> saveCreditEntry(Map<String, dynamic> e) async =>
      (await db).insert('credit_ledger', {...e, 'synced': 0}, conflictAlgorithm: ConflictAlgorithm.replace);

  static Future<void> updateCreditEntry(String id, Map<String, dynamic> data) async =>
      (await db).update('credit_ledger', {...data, 'synced': 0}, where: 'id = ?', whereArgs: [id]);

  // ── SYNC QUEUE ────────────────────────────────────────────────
  static Future<void> queueSync(String table, SyncOp op, String id, Map<String, dynamic> payload) async {
    await (await db).insert('sync_queue', {
      'table_name': table, 'operation': op.name, 'record_id': id,
      'payload': jsonEncode(payload), 'created_at': DateTime.now().toIso8601String(), 'attempts': 0,
    });
  }

  static Future<List<Map<String, dynamic>>> getPendingSyncs() async =>
      (await db).query('sync_queue', where: 'attempts < 5', orderBy: 'created_at ASC', limit: 50);

  static Future<void> markSynced(int queueId) async =>
      (await db).delete('sync_queue', where: 'id = ?', whereArgs: [queueId]);

  static Future<void> incrementAttempt(int queueId, String error) async =>
      (await db).rawUpdate(
          'UPDATE sync_queue SET attempts = attempts + 1, last_error = ? WHERE id = ?', [error, queueId]);

  static Future<int> pendingSyncCount() async {
    final res = await (await db).rawQuery('SELECT COUNT(*) as cnt FROM sync_queue WHERE attempts < 5');
    return (res.first['cnt'] as int?) ?? 0;
  }

  static Future<void> replaceAll(String table, List<Map<String, dynamic>> rows) async {
    final d = await db; final b = d.batch();
    b.delete(table);
    for (final row in rows) {
      b.insert(table, {...row, 'synced': 1}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await b.commit(noResult: true);
  }

  static Future<int> count(String table) async {
    final res = await (await db).rawQuery('SELECT COUNT(*) as c FROM $table');
    return (res.first['c'] as int?) ?? 0;
  }
}
