import 'package:sqflite_sqlcipher/sqflite.dart';

import '../../core/database/local_database.dart';
import '../../core/network/api_client.dart';
import '../../core/network/server_config.dart';
import '../inventory/services/bonus_inventory_service.dart';
import '../resources/repositories/resource_cache.dart';

class DeveloperRequest {
  const DeveloperRequest(this.bonusId, this.delta, this.operationId);
  final int? bonusId;
  final int delta;
  final String operationId;
  factory DeveloperRequest.fromRow(Map<String, Object?> row) => DeveloperRequest(
    row['bonus_id'] as int?, row['delta'] as int, row['operation_id'] as String);
}

/// One outstanding test economy operation per account. A lost response is
/// reconciled by explicitly retrying the same UUID, not repeating a delta.
class DeveloperAdjustments {
  DeveloperAdjustments({ApiClient? api, Future<Database> Function()? openDatabase,
    ResourceCache? resources}) : _api = api ?? ApiClient.instance,
      _openDatabase = openDatabase ?? (() => LocalDatabase.instance.database),
      _resources = resources ?? ResourceCache.instance;
  static final instance = DeveloperAdjustments();
  static const _table = 'local_developer_request';
  final ApiClient _api;
  final Future<Database> Function() _openDatabase;
  final ResourceCache _resources;
  bool _busy = false;

  Future<DeveloperRequest?> pending(int userId) async {
    final db = await _openDatabase();
    final rows = await db.query(_table, where: 'user_id=?', whereArgs: [userId]);
    return rows.isEmpty ? null : DeveloperRequest.fromRow(rows.single);
  }

  Future<void> _online(int userId) async {
    if (!developerModeEnabled || _api.currentUser?.id != userId ||
        !await _api.verifyOnline(userId) || _api.currentUser?.id != userId) {
      throw const ApiException('Необходима действующая серверная сессия.');
    }
  }

  Future<void> adjust(int userId, int? bonusId, int delta) => _exclusive(() async {
    if (delta == 0 || delta.abs() > 1000000000 || (bonusId != null && bonusId <= 0)) {
      throw ArgumentError('Некорректное количество');
    }
    await _online(userId);
    final request = DeveloperRequest(bonusId, delta, newBonusOperationId());
    final db = await _openDatabase();
    await db.transaction((txn) async {
      final existing = await txn.query(_table, where: 'user_id=?', whereArgs: [userId]);
      if (existing.isNotEmpty) throw StateError('Сначала повторите предыдущий запрос.');
      await LocalDatabase.ensureUser(txn, userId);
      await txn.insert(_table, {'user_id': userId, 'bonus_id': bonusId,
        'delta': delta, 'operation_id': request.operationId});
    });
    await _send(userId, request);
  });

  Future<void> retry(int userId) => _exclusive(() async {
    await _online(userId);
    final request = await pending(userId);
    if (request != null) await _send(userId, request);
  });

  Future<void> _exclusive(Future<void> Function() action) async {
    if (_busy) throw StateError('Операция уже выполняется.');
    _busy = true;
    try { await action(); } finally { _busy = false; }
  }

  Future<void> _clear(int userId, DeveloperRequest request) async {
    final db = await _openDatabase();
    await db.delete(_table, where: 'user_id=? AND operation_id=?',
        whereArgs: [userId, request.operationId]);
  }

  Future<void> _send(int userId, DeveloperRequest request) async {
    await _resources.markDirty(userId);
    try {
      await _api.developerAdjust(userId, request.bonusId, request.delta, request.operationId);
    } on ApiException catch (error) {
      if ([400, 409, 422].contains(error.statusCode)) await _clear(userId, request);
      // A disabled endpoint or an uncertain network response is not a success.
      // Keep the UUID; the server can safely reconcile it after it is enabled.
      rethrow;
    }
    await _clear(userId, request);
    await _resources.markDirty(userId);
  }
}
