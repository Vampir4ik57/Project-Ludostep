import 'dart:convert';
import 'package:sqflite_sqlcipher/sqflite.dart';
import '../../../core/database/local_database.dart';
import '../models/bonus_inventory.dart';

class BonusRequest {
  const BonusRequest(this.bonusId, this.startDate, this.operationId);
  final int bonusId;
  final String startDate, operationId;
  factory BonusRequest.fromRow(Map<String, Object?> row) => BonusRequest(
    row['bonus_id'] as int, row['start_date'] as String, row['operation_id'] as String);
}

class BonusCache {
  BonusCache({Future<Database> Function()? openDatabase})
    : _openDatabase = openDatabase ?? (() => LocalDatabase.instance.database);
  final Future<Database> Function() _openDatabase;
  static final instance = BonusCache();

  Future<BonusInventory?> read(int userId) async {
    final db = await _openDatabase();
    return db.transaction((txn) async {
      final state = await txn.query('local_inventory_state', where: 'user_id=?', whereArgs: [userId]);
      if (state.isEmpty) return null;
      final owned = await txn.rawQuery('''SELECT c.data_json, b.quantity FROM local_user_bonuses b
        JOIN local_bonus_catalog c ON c.bonus_id=b.bonus_id WHERE b.user_id=? ORDER BY b.bonus_id''', [userId]);
      final acts = await txn.query('local_bonus_activations', where: 'user_id=?', whereArgs: [userId]);
      return BonusInventory.fromJson({'serverDate': state.single['server_date'], 'gameZone': state.single['game_zone'],
        'bonuses': owned.map((r) => {'bonus': jsonDecode(r['data_json'] as String), 'quantity': r['quantity']}).toList(),
        'activations': acts.map((r) => jsonDecode(r['data_json'] as String)).toList()});
    });
  }

  Future<void> save(int userId, BonusInventory inventory) async {
    final db = await _openDatabase();
    await db.transaction((txn) async {
      await LocalDatabase.ensureUser(txn, userId);
      await txn.delete('local_user_bonuses', where: 'user_id=?', whereArgs: [userId]);
      await txn.delete('local_bonus_activations', where: 'user_id=?', whereArgs: [userId]);
      for (final bonus in inventory.bonuses) {
        // UPDATE rather than REPLACE: other accounts reference the shared row.
        await txn.insert('local_bonus_catalog', {'bonus_id': bonus.id, 'data_json': jsonEncode(bonus.bonus)}, conflictAlgorithm: ConflictAlgorithm.ignore);
        await txn.update('local_bonus_catalog', {'data_json': jsonEncode(bonus.bonus)}, where: 'bonus_id=?', whereArgs: [bonus.id]);
        await txn.insert('local_user_bonuses', {'user_id': userId, 'bonus_id': bonus.id, 'quantity': bonus.quantity});
      }
      for (final activation in inventory.activations) {
        // The server can retire a bonus while retaining its activation history.
        // Keep a reference-only catalog row in that case; it is not owned stock.
        await txn.insert('local_bonus_catalog', {'bonus_id': activation.bonusId,
          'data_json': jsonEncode({'id': activation.bonusId, 'code': activation.data['bonusCode']})},
          conflictAlgorithm: ConflictAlgorithm.ignore);
        await txn.insert('local_bonus_activations', {'user_id': userId, 'activation_id': activation.id,
          'bonus_id': activation.bonusId, 'data_json': jsonEncode(activation.data)});
      }
      await txn.insert('local_inventory_state', {'user_id': userId,
        'server_date': bonusDateKey(inventory.serverDate), 'game_zone': inventory.gameZone}, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<BonusRequest?> pending(int userId) async {
    final db = await _openDatabase();
    final rows = await db.query('local_bonus_request', where: 'user_id=?', whereArgs: [userId]);
    return rows.isEmpty ? null : BonusRequest.fromRow(rows.single);
  }

  Future<BonusRequest> remember(int userId, BonusRequest request) async {
    final db = await _openDatabase();
    return db.transaction((txn) async {
      await LocalDatabase.ensureUser(txn, userId);
      await txn.insert('local_bonus_request', {'user_id': userId, 'bonus_id': request.bonusId,
        'start_date': request.startDate, 'operation_id': request.operationId}, conflictAlgorithm: ConflictAlgorithm.ignore);
      final rows = await txn.query('local_bonus_request', where: 'user_id=?', whereArgs: [userId]);
      return BonusRequest.fromRow(rows.single);
    });
  }

  Future<void> clear(int userId, String operationId) async {
    final db = await _openDatabase();
    await db.delete('local_bonus_request', where: 'user_id=? AND operation_id=?', whereArgs: [userId, operationId]);
  }
}
