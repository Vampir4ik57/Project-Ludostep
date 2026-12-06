import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

/// Shared encrypted application database. Never regenerate a lost key for an
/// existing database or silently fall back to plaintext.
class LocalDatabase {
  LocalDatabase._();
  static final instance = LocalDatabase._();
  static const name = 'ludostep-local.db';
  static const _keyName = 'ludostep.local.database.key.v1';
  static const _version = 2;
  final _storage = FlutterSecureStorage();
  Future<Database>? _opening;

  Future<Database> get database => _opening ??= _openWithRetry();

  Future<Database> _openWithRetry() async {
    try {
      return await _open();
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  Future<Database> _open() async {
    final directory = await getDatabasesPath();
    final path = '$directory/$name';
    var key = await _storage.read(key: _keyName);
    if (key == null || key.isEmpty) {
      if (await databaseExists(path)) {
        throw StateError('Ключ локальной базы недоступен');
      }
      final random = Random.secure();
      key = base64UrlEncode(List.generate(32, (_) => random.nextInt(256)));
      await _storage.write(key: _keyName, value: key);
    }
    final db = await openDatabase(path, password: key, version: _version,
      onConfigure: (db) async {
        final cipher = await db.rawQuery('PRAGMA cipher_version');
        if (cipher.isEmpty || cipher.first.values.first.toString().isEmpty) {
          throw StateError('SQLCipher недоступен');
        }
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''CREATE TABLE local_daily_steps (
          user_id INTEGER NOT NULL,
          step_date TEXT NOT NULL,
          step_count INTEGER NOT NULL CHECK(step_count >= 0),
          synced_step_count INTEGER CHECK(synced_step_count >= 0),
          source TEXT NOT NULL,
          sync_status TEXT NOT NULL DEFAULT 'PENDING'
            CHECK(sync_status IN ('PENDING','SYNCING','SYNCED','FAILED')),
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL,
          synced_at TEXT,
          PRIMARY KEY(user_id, step_date)
        )''');
        await db.execute('CREATE INDEX idx_daily_steps_sync_status '
            'ON local_daily_steps(user_id, sync_status)');
        await _createResourceState(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion == 1 && newVersion == 2) {
          await _createResourceState(db);
        } else {
          throw UnsupportedError('Нет миграции $oldVersion → $newVersion');
        }
      },
    );
    try {
      await _importLegacy(db, '$directory/ludostep_steps.db');
      return db;
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  Future<void> _createResourceState(Database db) async {
    await db.execute('''CREATE TABLE local_resource_state (
      user_id INTEGER PRIMARY KEY,
      snapshot TEXT,
      generation INTEGER NOT NULL DEFAULT 0,
      clean_generation INTEGER NOT NULL DEFAULT 0
    )''');
  }

  /// Copy the old development database before removing its plaintext files.
  /// Re-running after an interruption does not overwrite existing records.
  Future<void> _importLegacy(Database db, String path) async {
    if (!await databaseExists(path)) return;
    final old = await openDatabase(path, readOnly: true, singleInstance: false);
    try {
      final rows = await old.query('local_daily_steps');
      await db.transaction((txn) async {
        for (final row in rows) {
          await txn.insert('local_daily_steps', {
            ...row,
            'created_at': row['updated_at'],
            'sync_status': 'PENDING',
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      });
    } finally {
      await old.close();
    }
    await deleteDatabase(path);
  }
}
