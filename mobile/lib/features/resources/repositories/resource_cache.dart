import 'dart:convert';

import 'package:sqflite_sqlcipher/sqflite.dart';

import '../../../core/database/local_database.dart';
import '../../step_tracking/models/daily_steps.dart';
import '../models/resource_snapshot.dart';

class ResourceCache {
  ResourceCache({Future<Database> Function()? openDatabase})
    : _openDatabase = openDatabase ?? (() => LocalDatabase.instance.database);
  final Future<Database> Function() _openDatabase;
  static final instance = ResourceCache();
  static const table = 'local_resource_state';

  Future<Map<String, Object?>?> _row(DatabaseExecutor db, int userId) async {
    final rows = await db.query(table, where: 'user_id = ?', whereArgs: [userId]);
    return rows.isEmpty ? null : rows.single;
  }

  ResourceSnapshot? _decode(Map<String, Object?>? row) {
    final encoded = row?['snapshot'];
    return encoded == null ? null : ResourceSnapshot.fromJson(
        jsonDecode(encoded as String) as Map<String, dynamic>);
  }

  Future<bool> needsRefresh(int userId) async {
    final db = await _openDatabase();
    final row = await _row(db, userId);
    return row == null || row['snapshot'] == null || row['generation'] != row['clean_generation'];
  }

  // Persistent across isolates and process restarts; an interrupted request
  // leaves the balance dirty even if the steps themselves were acknowledged.
  Future<int> markDirty(int userId) async {
    final db = await _openDatabase();
    return db.transaction((txn) => markDirtyInTransaction(txn, userId));
  }

  // Called in the SAME transaction as a step ACK. This also covers a process
  // dying just after the ACK but before the runtime can fetch its snapshot.
  Future<int> markDirtyInTransaction(DatabaseExecutor txn, int userId) async {
    await LocalDatabase.ensureUser(txn, userId);
    await txn.insert(table, {'user_id': userId}, conflictAlgorithm: ConflictAlgorithm.ignore);
    await txn.rawUpdate('UPDATE $table SET generation = generation + 1 WHERE user_id = ?', [userId]);
    return (await _row(txn, userId))!['generation'] as int;
  }

  Future<void> save(int userId, ResourceSnapshot snapshot, int generation) async {
    final db = await _openDatabase();
    await db.transaction((txn) async {
      final row = await _row(txn, userId);
      if (row == null) return;
      final previous = _decode(row);
      // A late foreground response must never replace a newer background one.
      if (previous != null && previous.version > snapshot.version) return;
      await txn.update(table, {
        'snapshot': jsonEncode(snapshot.toJson()),
        if (row['generation'] == generation) 'clean_generation': generation,
      }, where: 'user_id = ?', whereArgs: [userId]);
    });
  }

  Future<ResourceSnapshot?> readSnapshot(int userId) async =>
      _decode(await _row(await _openDatabase(), userId));

  Future<int?> displayBalance(int userId) async {
    final db = await _openDatabase();
    return db.transaction((txn) async {
      final snapshot = _decode(await _row(txn, userId));
      if (snapshot == null) return null;
      final rows = await txn.query('local_daily_steps', where: 'user_id = ?', whereArgs: [userId]);
      return snapshot.displayBalance(rows.map(DailySteps.fromMap));
    });
  }
}
