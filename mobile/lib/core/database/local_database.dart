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
  static const _version = 6;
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
        // Foreground UI and WorkManager use separate Flutter engines, so they
        // may open independent SQLCipher connections to this same file.
        // WAL allows readers while another connection writes; busy_timeout
        // gives concurrent short transactions time to finish instead of
        // failing immediately with SQLITE_BUSY / database is locked.
        await db.rawQuery('PRAGMA busy_timeout = 15000');
        await db.rawQuery('PRAGMA journal_mode = WAL');
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) => createSchema(db),
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion == 1) await _createResourceState(db);
        if (oldVersion < 3) await migrateToV3(db);
        if (oldVersion < 4) await migrateToV4(db);
        if (oldVersion < 5) await migrateToV5(db);
        if (oldVersion < 6) await migrateToV6(db);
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

  static Future<void> createSchema(DatabaseExecutor db, {int version = _version}) async {
    await _createProfileTables(db);
    await db.execute('''CREATE TABLE local_daily_steps (
      user_id INTEGER NOT NULL REFERENCES local_user_profile(user_id) ON DELETE RESTRICT,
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
    await _createResourceState(db, linked: true);
    await migrateToV4(db);
    if (version >= 5) await migrateToV5(db);
    if (version >= 6) await migrateToV6(db);
  }

  static Future<void> _createResourceState(DatabaseExecutor db, {bool linked = false}) async {
    await db.execute('''CREATE TABLE local_resource_state (
      user_id INTEGER PRIMARY KEY ${linked ? "REFERENCES local_user_profile(user_id) ON DELETE RESTRICT" : ""},
      snapshot TEXT,
      generation INTEGER NOT NULL DEFAULT 0,
      clean_generation INTEGER NOT NULL DEFAULT 0
    )''');
  }

  static Future<void> ensureUser(DatabaseExecutor db, int userId) async {
    await db.insert('local_user_profile', {'user_id': userId},
        conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> _createProfileTables(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE local_user_profile (
      user_id INTEGER PRIMARY KEY,
      profile_json TEXT,
      parameters_json TEXT,
      avatar BLOB,
      profile_completed INTEGER NOT NULL DEFAULT 0 CHECK(profile_completed IN (0,1)),
      updated_at TEXT
    )''');
    await db.execute('''CREATE TABLE local_user_settings (
      user_id INTEGER NOT NULL REFERENCES local_user_profile(user_id) ON DELETE RESTRICT,
      category TEXT NOT NULL,
      value_json TEXT NOT NULL,
      PRIMARY KEY(user_id, category)
    )''');
  }

  // Called inside sqflite's upgrade transaction. No data or ACK is discarded.
  static Future<void> migrateToV3(DatabaseExecutor db) async {
    await _createProfileTables(db);
    await db.execute('INSERT INTO local_user_profile(user_id) '
        'SELECT user_id FROM local_daily_steps UNION SELECT user_id FROM local_resource_state');
    await db.execute('DROP INDEX IF EXISTS idx_daily_steps_sync_status');
    await db.execute('ALTER TABLE local_daily_steps RENAME TO old_daily_steps_v2');
    await db.execute('''CREATE TABLE local_daily_steps (
      user_id INTEGER NOT NULL REFERENCES local_user_profile(user_id) ON DELETE RESTRICT,
      step_date TEXT NOT NULL,
      step_count INTEGER NOT NULL CHECK(step_count >= 0),
      synced_step_count INTEGER CHECK(synced_step_count >= 0),
      source TEXT NOT NULL,
      sync_status TEXT NOT NULL DEFAULT 'PENDING' CHECK(sync_status IN ('PENDING','SYNCING','SYNCED','FAILED')),
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT,
      PRIMARY KEY(user_id, step_date)
    )''');
    await db.execute('INSERT INTO local_daily_steps SELECT user_id, step_date, step_count, '
        'synced_step_count, source, sync_status, created_at, updated_at, synced_at FROM old_daily_steps_v2');
    await db.execute('DROP TABLE old_daily_steps_v2');
    await db.execute('CREATE INDEX idx_daily_steps_sync_status ON local_daily_steps(user_id, sync_status)');
    await db.execute('ALTER TABLE local_resource_state RENAME TO old_resource_state_v2');
    await _createResourceState(db, linked: true);
    await db.execute('INSERT INTO local_resource_state SELECT user_id, snapshot, generation, clean_generation FROM old_resource_state_v2');
    await db.execute('DROP TABLE old_resource_state_v2');
    if ((await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
      throw StateError('Нарушена целостность локальной базы');
    }
  }

  // Freeze legacy totals: their original ownership cannot be reconstructed.
  static Future<void> migrateToV4(DatabaseExecutor db) async {
    await db.execute('ALTER TABLE local_daily_steps ADD COLUMN legacy_step_count '
        'INTEGER NOT NULL DEFAULT 0 CHECK(legacy_step_count >= 0)');
    await db.execute('UPDATE local_daily_steps SET legacy_step_count = step_count');
    await db.execute("""CREATE TABLE local_step_tracking_sessions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id INTEGER NOT NULL REFERENCES local_user_profile(user_id) ON DELETE RESTRICT,
      started_at INTEGER NOT NULL,
      ended_at INTEGER,
      CHECK(ended_at IS NULL OR ended_at >= started_at)
    )""");
    await db.execute('CREATE UNIQUE INDEX idx_one_active_step_session '
        'ON local_step_tracking_sessions((1)) WHERE ended_at IS NULL');
    await db.execute('CREATE INDEX idx_step_session_user_time '
        'ON local_step_tracking_sessions(user_id, started_at)');
  }

  static Future<void> migrateToV5(DatabaseExecutor db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS local_bonus_catalog (
      bonus_id INTEGER PRIMARY KEY,
      data_json TEXT NOT NULL
    )''');
    await db.execute('''CREATE TABLE IF NOT EXISTS local_user_bonuses (
      user_id INTEGER NOT NULL REFERENCES local_user_profile(user_id) ON DELETE RESTRICT,
      bonus_id INTEGER NOT NULL REFERENCES local_bonus_catalog(bonus_id) ON DELETE RESTRICT,
      quantity INTEGER NOT NULL CHECK(quantity >= 0),
      PRIMARY KEY(user_id, bonus_id)
    )''');
    await db.execute('''CREATE TABLE IF NOT EXISTS local_bonus_activations (
      user_id INTEGER NOT NULL REFERENCES local_user_profile(user_id) ON DELETE RESTRICT,
      activation_id INTEGER NOT NULL,
      bonus_id INTEGER NOT NULL REFERENCES local_bonus_catalog(bonus_id) ON DELETE RESTRICT,
      data_json TEXT NOT NULL,
      PRIMARY KEY(user_id, activation_id)
    )''');
    await db.execute('''CREATE TABLE IF NOT EXISTS local_inventory_state (
      user_id INTEGER PRIMARY KEY REFERENCES local_user_profile(user_id) ON DELETE RESTRICT,
      server_date TEXT NOT NULL,
      game_zone TEXT NOT NULL
    )''');
    // An uncertain online request can be retried with exactly the same UUID.
    // This is not a queue for initiating offline activations.
    await db.execute('''CREATE TABLE IF NOT EXISTS local_bonus_request (
      user_id INTEGER PRIMARY KEY REFERENCES local_user_profile(user_id) ON DELETE RESTRICT,
      bonus_id INTEGER NOT NULL,
      start_date TEXT NOT NULL,
      operation_id TEXT NOT NULL
    )''');
    if ((await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
      throw StateError('Нарушена целостность локальной базы');
    }
  }

  // Developer offsets are part of the total but never written to Health Connect.
  static Future<void> migrateToV6(DatabaseExecutor db) async {
    await db.execute('ALTER TABLE local_daily_steps ADD COLUMN dev_steps '
        'INTEGER NOT NULL DEFAULT 0 CHECK(dev_steps >= 0 AND dev_steps <= step_count)');
    await db.execute('''CREATE TABLE local_developer_request (
      user_id INTEGER PRIMARY KEY REFERENCES local_user_profile(user_id) ON DELETE RESTRICT,
      bonus_id INTEGER,
      delta INTEGER NOT NULL CHECK(delta <> 0),
      operation_id TEXT NOT NULL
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
          await ensureUser(txn, row['user_id'] as int);
          await txn.insert('local_daily_steps', {
            ...row,
            'created_at': row['updated_at'],
            'legacy_step_count': row['step_count'],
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
