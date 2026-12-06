import 'package:sqflite_sqlcipher/sqflite.dart';

import '../../../core/database/local_database.dart';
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
        if ((scope != null && day.count < old.count) ||
            day.updatedAt.isBefore(old.updatedAt) ||
            (old.count == day.count && old.source == day.source)) {
          return old;
        }
        await txn.update(_table, {
          'step_count': day.count,
          'source': day.source,
          'updated_at': day.updatedAt.toUtc().toIso8601String(),
          'sync_status': 'PENDING',
        }, where: where, whereArgs: args);
      }
      final saved = await txn.query(_table, where: where, whereArgs: args);
      return DailySteps.fromMap(saved.single);
    });
  }
}
