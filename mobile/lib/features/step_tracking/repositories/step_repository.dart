import 'package:sqflite_sqlcipher/sqflite.dart';

import '../../../core/database/local_database.dart';
import '../../../core/time/game_clock.dart';
import '../models/daily_steps.dart';
import 'step_attribution_repository.dart';

class StepRepository {
  StepRepository({Future<Database> Function()? openDatabase})
      : _openDatabase = openDatabase ?? (() => LocalDatabase.instance.database);
  final Future<Database> Function() _openDatabase;
  static final StepRepository instance = StepRepository();
  static const _table = 'local_daily_steps';
  Future<DailySteps?> getDay(int userId, String date) async {
    final db = await _openDatabase();
    final rows = await db.query(_table,
      where: 'user_id = ? AND step_date = ?', whereArgs: [userId, date]);
    return rows.isEmpty ? null : DailySteps.fromMap(rows.first);
  }

  Future<List<DailySteps>> getAllDays(int userId) async {
    final db = await _openDatabase();
    final rows = await db.query(
      _table,
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'step_date ASC',
    );
    return rows.map(DailySteps.fromMap).toList(growable: false);
  }

  Future<DailySteps?> firstDayBefore(int userId, String date) async {
    final db = await _openDatabase();
    final rows = await db.query(_table, where: 'user_id = ? AND step_date < ?',
      whereArgs: [userId, date], orderBy: 'step_date ASC', limit: 1);
    return rows.isEmpty ? null : DailySteps.fromMap(rows.first);
  }

  /// Add only positive test steps, for the current tracking owner and game day.
  /// Persist offset and total atomically; ACK/version checks remain unchanged.
  Future<DailySteps> addDeveloperSteps(int userId, int amount, DateTime now) async {
    await GameClock.initialize();
    if (userId <= 0 || amount <= 0 || amount > 2147483647) {
      throw ArgumentError('Некорректное количество шагов');
    }
    final db = await _openDatabase();
    return db.transaction((txn) async {
      final active = await txn.query(StepAttributionRepository.table,
          where: 'ended_at IS NULL AND user_id=?', whereArgs: [userId]);
      if (active.isEmpty) throw StateError('Аккаунт изменился');
      final date = GameClock.dateKeyAt(now);
      final args = [userId, date];
      const where = 'user_id = ? AND step_date = ?';
      final rows = await txn.query(_table, where: where, whereArgs: args);
      if (rows.isEmpty) {
        await txn.insert(_table, {
          ...DailySteps(userId: userId, date: date, count: amount,
            updatedAt: now, source: 'health_connect', devSteps: amount).toMap(),
        });
      } else {
        final old = DailySteps.fromMap(rows.single);
        final total = old.count + amount;
        if (total > 2147483647) throw StateError('Превышен допустимый лимит шагов');
        final updated = now.isAfter(old.updatedAt) ? now : old.updatedAt.add(const Duration(microseconds: 1));
        await txn.update(_table, {
          'step_count': total, 'dev_steps': old.devSteps + amount,
          'updated_at': updated.toUtc().toIso8601String(), 'sync_status': 'PENDING',
        }, where: where, whereArgs: args);
      }
      return DailySteps.fromMap((await txn.query(_table, where: where, whereArgs: args)).single);
    });
  }

  Future<DailySteps> save(DailySteps day, {StepReadScope? scope}) async {
    final db = await _openDatabase();
    return db.transaction((txn) async {
      if (scope != null && !scope.matches(await StepAttributionRepository.readIntervals(
          txn, day.userId, scope.start, scope.end))) {
        throw StateError('Step collection session changed during read');
      }
      await LocalDatabase.ensureUser(txn, day.userId);
      final args = [day.userId, day.date];
      const where = 'user_id = ? AND step_date = ?';
      final rows = await txn.query(_table, where: where, whereArgs: args);
      if (rows.isEmpty) {
        await txn.insert(_table, day.toMap());
      } else {
        final old = DailySteps.fromMap(rows.first);
        // Health reads supply the real absolute count; merge the latest offset
        // INSIDE the transaction so a concurrent developer addition cannot be lost.
        final total = scope != null ? day.count + old.devSteps : day.count;
        if (total > 2147483647 || total < old.devSteps) {
          throw StateError('Недопустимое количество шагов');
        }
        final stale = day.updatedAt.isBefore(old.updatedAt);
        if ((scope != null && total < old.count) ||
            (stale && (scope == null || total <= old.count)) ||
            (old.count == total && old.source == day.source)) {
          return old;
        }
        // A DEV addition can advance updated_at while a Health Connect read
        // is in flight. Its validated, increasing real count is still useful.
        // Preserve a strictly increasing version for the sync ACK check.
        final updated = day.updatedAt.isAfter(old.updatedAt)
            ? day.updatedAt
            : old.updatedAt.add(const Duration(microseconds: 1));
        await txn.update(_table, {
          'step_count': total,
          'source': day.source,
          'updated_at': updated.toUtc().toIso8601String(),
          'sync_status': 'PENDING',
        }, where: where, whereArgs: args);
      }
      final saved = await txn.query(_table, where: where, whereArgs: args);
      return DailySteps.fromMap(saved.single);
    });
  }
}
