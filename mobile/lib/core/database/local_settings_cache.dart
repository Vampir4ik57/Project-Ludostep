import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'local_database.dart';

/// Lazy migration of existing per-account preferences; SQLCipher is authoritative.
class LocalSettingsCache {
  LocalSettingsCache({Future<Database> Function()? openDatabase,
    Future<String?> Function(String)? readLegacy})
    : _openDatabase = openDatabase ?? (() => LocalDatabase.instance.database),
      _readLegacy = readLegacy ?? ((key) => _storage.read(key: key));

  static final instance = LocalSettingsCache();
  static const _storage = FlutterSecureStorage();
  final Future<Database> Function() _openDatabase;
  final Future<String?> Function(String) _readLegacy;
  static const _table = 'local_user_settings';

  Future<String?> read(int userId, String legacyKey) async {
    final db = await _openDatabase();
    final args = [userId, legacyKey];
    const where = 'user_id = ? AND category = ?';
    final rows = await db.query(_table, where: where, whereArgs: args);
    if (rows.isNotEmpty) return rows.single['value_json'] as String;
    final legacy = await _readLegacy(legacyKey);
    if (legacy == null) return null;
    return db.transaction((txn) async {
      await LocalDatabase.ensureUser(txn, userId);
      await txn.insert(_table, {'user_id': userId, 'category': legacyKey, 'value_json': legacy},
          conflictAlgorithm: ConflictAlgorithm.ignore);
      final saved = await txn.query(_table, where: where, whereArgs: args);
      return saved.single['value_json'] as String;
    });
  }

  Future<void> write(int userId, String legacyKey, String value) async {
    final db = await _openDatabase();
    await db.transaction((txn) async {
      await LocalDatabase.ensureUser(txn, userId);
      await txn.insert(_table, {'user_id': userId, 'category': legacyKey, 'value_json': value},
          conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }
}
