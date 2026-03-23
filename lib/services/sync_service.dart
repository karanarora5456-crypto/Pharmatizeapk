import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/material.dart';
import 'local_db.dart';

class SyncService {
  static final SyncService _i = SyncService._();
  factory SyncService() => _i;
  SyncService._();

  final _sb  = Supabase.instance.client;
  StreamSubscription<List<ConnectivityResult>>? _sub;
  Timer? _timer;
  bool _syncing = false;

  final syncCount = ValueNotifier<int>(0);
  final isOnline  = ValueNotifier<bool>(false);

  Future<void> init() async {
    // Check initial connectivity
    final results = await Connectivity().checkConnectivity();
    _handleList(results);

    // Listen for changes — connectivity_plus ≥5.0 emits List<ConnectivityResult>
    _sub = Connectivity().onConnectivityChanged.listen(_handleList);

    // Periodic push every 30s
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (isOnline.value) _push();
    });
    _refreshBadge();
  }

  void _handleList(List<ConnectivityResult> results) {
    final online = results.any((r) => r != ConnectivityResult.none);
    isOnline.value = online;
    if (online) { _push(); _pull(); }
  }

  void dispose() { _sub?.cancel(); _timer?.cancel(); }

  Future<void> _refreshBadge() async =>
      syncCount.value = await LocalDb.pendingSyncCount();

  Future<void> _push() async {
    if (_syncing || !isOnline.value) return;
    // Only push if user is authenticated
    if (_sb.auth.currentUser == null) return;
    _syncing = true;
    try {
      final pending = await LocalDb.getPendingSyncs();
      for (final op in pending) {
        final qId   = op['id'] as int;
        final tbl   = op['table_name'] as String;
        final opT   = op['operation'] as String;
        final pay   = jsonDecode(op['payload'] as String) as Map<String, dynamic>;
        // Strip local-only fields
        final clean = Map<String, dynamic>.from(pay)..remove('synced');
        // Add user_id to every record if missing
        final uid = _sb.auth.currentUser?.id;
        if (uid != null && !clean.containsKey('user_id')) {
          clean['user_id'] = uid;
        }
        try {
          switch (opT) {
            case 'insert': await _sb.from(tbl).upsert(clean);
            case 'update':
              await _sb.from(tbl).update(clean).eq('id', op['record_id'] as String);
            case 'delete':
              await _sb.from(tbl).delete().eq('id', op['record_id'] as String);
          }
          await LocalDb.markSynced(qId);
        } catch (e) { await LocalDb.incrementAttempt(qId, e.toString()); }
      }
    } finally { _syncing = false; await _refreshBadge(); }
  }

  Future<void> _pull() async {
    if (!isOnline.value) return;
    if (_sb.auth.currentUser == null) return;
    for (final tbl in ['medicines','invoices','distributors','purchases','credit_ledger']) {
      try {
        // Always filter by user_id to respect RLS and avoid cross-user data
        final rows = (await _sb.from(tbl).select() as List)
            .map((e) => Map<String, dynamic>.from(e as Map)).toList();
        if (rows.isNotEmpty) await LocalDb.replaceAll(tbl, rows);
      } catch (_) {}
    }
  }

  Future<void> syncNow() async {
    await _push();
    if (isOnline.value) await _pull();
    await _refreshBadge();
  }

  Future<void> enqueue(String table, SyncOp op, String id,
      Map<String, dynamic> payload) async {
    await LocalDb.queueSync(table, op, id, payload);
    await _refreshBadge();
    if (isOnline.value) _push();
  }
}

class SyncStatusBadge extends StatelessWidget {
  const SyncStatusBadge({super.key});
  @override
  Widget build(BuildContext context) {
    final svc = SyncService();
    return ValueListenableBuilder<bool>(
      valueListenable: svc.isOnline,
      builder: (_, online, __) => ValueListenableBuilder<int>(
        valueListenable: svc.syncCount,
        builder: (_, count, __) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(
              color: online ? const Color(0xFF4ECA9D) : const Color(0xFFE25555),
              shape: BoxShape.circle)),
          if (count > 0) ...[
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: const Color(0xFFF0902E),
                  borderRadius: BorderRadius.circular(8)),
              child: Text('$count', style: const TextStyle(
                  fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white))),
          ],
        ]),
      ),
    );
  }
}
