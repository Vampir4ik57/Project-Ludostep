import '../../../core/database/local_database.dart';
import '../../resources/repositories/resource_cache.dart';
import '../models/daily_steps.dart';
import '../services/step_sync_service.dart';

class StepSyncRepository implements StepSyncStore {
  static const _table = 'local_daily_steps';
  static const _key = 'user_id = ? AND step_date = ?';

  bool _sameSnapshot(DailySteps current, DailySteps sent) =>
      current.count == sent.count && current.source == sent.source &&
      current.updatedAt.isAtSameMomentAs(sent.updatedAt);

  @override
  Future<List<DailySteps>> pending(int userId) async {
    final db = await LocalDatabase.instance.database;
    final rows = await db.query(_table,
      where: 'user_id = ? AND (sync_status != ? OR synced_step_count IS NULL '
          'OR step_count > synced_step_count)',
      whereArgs: [userId, 'SYNCED'], orderBy: 'step_date ASC');
    return rows.map(DailySteps.fromMap).toList();
  }

  @override
  Future<bool> confirm(DailySteps sent, int serverCount, DateTime at) async {
    if (serverCount < sent.count || serverCount < 0) return false;
    final db = await LocalDatabase.instance.database;
    // Collection can update the row while a request is in flight. Compare the
    // version and update acknowledgement atomically, never the local total.
    return db.transaction((txn) async {
      final args = [sent.userId, sent.date];
      final rows = await txn.query(_table, where: _key, whereArgs: args);
      if (rows.isEmpty) return false;
      final current = DailySteps.fromMap(rows.single);
      if (!_sameSnapshot(current, sent)) return false;
      final previous = current.syncedStepCount;
      final previousAt = current.syncedAt;
      await txn.update(_table, {
        'sync_status': 'SYNCED',
        'synced_step_count': previous != null && previous > serverCount
            ? previous : serverCount,
        'synced_at': (previousAt != null && previousAt.isAfter(at)
            ? previousAt : at).toUtc().toIso8601String(),
      }, where: _key, whereArgs: args);
      await ResourceCache.instance.markDirtyInTransaction(txn, sent.userId);
      return true;
    });
  }

  @override
  Future<void> fail(DailySteps sent) async {
    final db = await LocalDatabase.instance.database;
    await db.transaction((txn) async {
      final args = [sent.userId, sent.date];
      final rows = await txn.query(_table, where: _key, whereArgs: args);
      if (rows.isEmpty) return;
      final current = DailySteps.fromMap(rows.single);
      // A late failure cannot undo another worker's acknowledgement or
      // mark a newer reading failed.
      if (!_sameSnapshot(current, sent) ||
          current.syncStatus == StepSyncStatus.synced) return;
      await txn.update(_table, {'sync_status': 'FAILED'},
        where: _key, whereArgs: args);
    });
  }
}
