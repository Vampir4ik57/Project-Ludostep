import 'package:sqflite_sqlcipher/sqflite.dart';

import '../../../core/database/local_database.dart';

/// Time windows are half-open [start, end), measured in UTC milliseconds.
typedef StepInterval = (DateTime, DateTime);

class StepReadScope {
  const StepReadScope(this.start, this.end, this.windows);
  final DateTime start, end;
  final List<StepInterval> windows;

  bool matches(List<StepInterval> other) => windows.length == other.length &&
      List.generate(windows.length, (i) => windows[i] == other[i]).every((same) => same);
}

abstract interface class StepAttribution {
  Future<List<StepInterval>> intervals(int userId, DateTime start, DateTime end);
  Future<int> legacyCount(int userId, String date);
}

class StepAttributionRepository implements StepAttribution {
  StepAttributionRepository({Future<Database> Function()? openDatabase})
      : _openDatabase = openDatabase ?? (() => LocalDatabase.instance.database);
  static final instance = StepAttributionRepository();
  final Future<Database> Function() _openDatabase;
  static const table = 'local_step_tracking_sessions';

  /// Atomically close the previous owner and start a new one. Restoring the
  /// same owner (including after a reboot) never resets the interval.
  Future<void> setOwner(int? userId, DateTime at) async {
    final db = await _openDatabase();
    await db.transaction((txn) async {
      final active = await txn.query(table, where: 'ended_at IS NULL');
      if (active.isNotEmpty && active.single['user_id'] == userId) return;
      if (active.isEmpty && userId == null) return;
      var boundary = at.millisecondsSinceEpoch;
      // Fail closed on a backward clock adjustment; never create overlaps.
      final last = await txn.rawQuery('SELECT MAX(COALESCE(ended_at, started_at)) AS last_at FROM $table');
      final lastAt = last.single['last_at'] as int?;
      if (lastAt != null && boundary < lastAt) boundary = lastAt;
      if (active.isNotEmpty) {
        await txn.update(table, {'ended_at': boundary}, where: 'ended_at IS NULL');
      }
      if (userId != null) {
        await LocalDatabase.ensureUser(txn, userId);
        await txn.insert(table, {'user_id': userId, 'started_at': boundary});
      }
    });
  }

  @override
  Future<List<StepInterval>> intervals(int userId, DateTime start, DateTime end) async =>
      readIntervals(await _openDatabase(), userId, start, end);

  static Future<List<StepInterval>> readIntervals(DatabaseExecutor db, int userId,
      DateTime start, DateTime end) async {
    final from = start.millisecondsSinceEpoch;
    final to = end.millisecondsSinceEpoch;
    if (to <= from) return [];
    final rows = await db.query(table,
      where: 'user_id = ? AND started_at < ? AND (ended_at IS NULL OR ended_at > ?)',
      whereArgs: [userId, to, from], orderBy: 'started_at');
    final result = <StepInterval>[];
    for (final row in rows) {
      final a = row['started_at'] as int;
      final b = row['ended_at'] as int? ?? to;
      final left = a > from ? a : from;
      final right = b < to ? b : to;
      if (left < right) {
        result.add((DateTime.fromMillisecondsSinceEpoch(left), DateTime.fromMillisecondsSinceEpoch(right)));
      }
    }
    return result;
  }

  @override
  Future<int> legacyCount(int userId, String date) async {
    final db = await _openDatabase();
    final rows = await db.query('local_daily_steps', columns: ['legacy_step_count'],
      where: 'user_id = ? AND step_date = ?', whereArgs: [userId, date]);
    return rows.isEmpty ? 0 : rows.single['legacy_step_count'] as int;
  }
}
