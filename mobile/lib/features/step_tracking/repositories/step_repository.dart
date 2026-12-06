import '../../../core/database/local_database.dart';
import '../models/daily_steps.dart';

class StepRepository {
  static final StepRepository instance = StepRepository();
  static const _table = 'local_daily_steps';
  Future<DailySteps?> getDay(int userId, String date) async {
    final db = await LocalDatabase.instance.database;
    final rows = await db.query(_table,
      where: 'user_id = ? AND step_date = ?', whereArgs: [userId, date]);
    return rows.isEmpty ? null : DailySteps.fromMap(rows.first);
  }

  /// Returns the saved daily totals for one account, ordered chronologically.
  /// Used to calculate weekly challenges and the long-term expedition route.
  Future<List<DailySteps>> getAllDays(int userId) async {
    final db = await LocalDatabase.instance.database;
    final rows = await db.query(
      _table,
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'step_date ASC',
    );
    return rows.map(DailySteps.fromMap).toList(growable: false);
  }

  Future<DailySteps?> firstDayBefore(int userId, String date) async {
    final db = await LocalDatabase.instance.database;
    final rows = await db.query(_table, where: 'user_id = ? AND step_date < ?',
      whereArgs: [userId, date], orderBy: 'step_date ASC', limit: 1);
    return rows.isEmpty ? null : DailySteps.fromMap(rows.first);
  }

  Future<DailySteps> save(DailySteps day) async {
    final db = await LocalDatabase.instance.database;
    return db.transaction((txn) async {
      final args = [day.userId, day.date];
      const where = 'user_id = ? AND step_date = ?';
      final rows = await txn.query(_table, where: where, whereArgs: args);
      if (rows.isEmpty) {
        await txn.insert(_table, day.toMap());
      } else {
        final old = DailySteps.fromMap(rows.first);
        if (day.updatedAt.isBefore(old.updatedAt) ||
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
