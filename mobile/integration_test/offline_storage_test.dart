import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/core/database/local_database.dart';
import 'package:mobile/core/database/local_profile_cache.dart';
import 'package:mobile/core/database/local_settings_cache.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

const _password = 'isolated-offline-integration-test-key';
const _day = '2026-12-06';
const _time = '2026-12-06T12:00:00.000Z';
const _profile = <String, dynamic>{'id': 101, 'displayName': 'User A', 'email': 'a@example.test'};
const _parameters = <String, dynamic>{'heightCm': 170, 'weightKg': 65,
  'birthDate': '2000-01-01', 'gender': 'Мужской'};

// Exact v2 shape, deliberately without parent rows or foreign keys.
Future<void> _createV2(Database db) async {
  await db.execute('''CREATE TABLE local_daily_steps (
    user_id INTEGER NOT NULL, step_date TEXT NOT NULL,
    step_count INTEGER NOT NULL CHECK(step_count >= 0),
    synced_step_count INTEGER CHECK(synced_step_count >= 0),
    source TEXT NOT NULL, sync_status TEXT NOT NULL DEFAULT 'PENDING'
      CHECK(sync_status IN ('PENDING','SYNCING','SYNCED','FAILED')),
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT,
    PRIMARY KEY(user_id, step_date)
  )''');
  await db.execute('CREATE INDEX idx_daily_steps_sync_status ON local_daily_steps(user_id, sync_status)');
  await db.execute('''CREATE TABLE local_resource_state (
    user_id INTEGER PRIMARY KEY, snapshot TEXT,
    generation INTEGER NOT NULL DEFAULT 0, clean_generation INTEGER NOT NULL DEFAULT 0
  )''');
}

Map<String, Object?> _step(int id, {String status = 'PENDING', int count = 8550}) => {
  'user_id': id, 'step_date': _day, 'step_count': count,
  'synced_step_count': 2000, 'source': 'health_connect', 'sync_status': status,
  'created_at': _time, 'updated_at': _time, 'synced_at': _time,
};

Future<void> _configure(Database db) async {
  final cipher = await db.rawQuery('PRAGMA cipher_version');
  expect(cipher, isNotEmpty);
  await db.execute('PRAGMA foreign_keys = ON');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late String path;
  Database? db;
  setUp(() async {
    path = '${await getDatabasesPath()}/ludostep-offline-test-${DateTime.now().microsecondsSinceEpoch}.db';
  });
  tearDown(() async {
    await db?.close();
    db = null;
    await deleteDatabase(path);
  });

  Future<Database> fresh() async => db = await openDatabase(path, password: _password,
    version: 4, singleInstance: false, onConfigure: _configure,
    onCreate: (db, _) => LocalDatabase.createSchema(db, version: 4));

  testWidgets('SQLCipher v2 to v3 preserves all rows, ACKs and resource generations', (_) async {
    db = await openDatabase(path, password: _password, version: 2,
      singleInstance: false, onConfigure: _configure, onCreate: (db, _) => _createV2(db));
    final old = db!;
    final expectedSteps = [_step(101), _step(102, status: 'SYNCING'),
      _step(103, status: 'FAILED'), _step(104, status: 'SYNCED', count: 2000)];
    for (final row in expectedSteps) { await old.insert('local_daily_steps', row); }
    final expectedResources = <Map<String, Object?>>[
      {'user_id': 101, 'snapshot': '{"balance":85}', 'generation': 7, 'clean_generation': 6},
      {'user_id': 105, 'snapshot': null, 'generation': 3, 'clean_generation': 0},
    ];
    for (final row in expectedResources) { await old.insert('local_resource_state', row); }
    await old.close(); db = null;
    db = await openDatabase(path, password: _password, version: 3,
      singleInstance: false, onConfigure: _configure,
      onUpgrade: (db, _, __) => LocalDatabase.migrateToV3(db));
    final migrated = db!;
    expect(await migrated.getVersion(), 3);
    expect(await migrated.query('local_daily_steps', orderBy: 'user_id'), expectedSteps);
    expect(await migrated.query('local_resource_state', orderBy: 'user_id'), expectedResources);
    expect((await migrated.query('local_user_profile', orderBy: 'user_id')).map((r) => r['user_id']),
      [101, 102, 103, 104, 105]);
    expect((await migrated.query('local_user_profile')).every((r) => r['profile_completed'] == 0 && r['profile_json'] == null), isTrue);
    expect(await migrated.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    expect(await migrated.rawQuery('PRAGMA foreign_key_list(local_daily_steps)'), isNotEmpty);
    expect(await migrated.rawQuery('PRAGMA foreign_key_list(local_resource_state)'), isNotEmpty);
  });

  testWidgets('SQLCipher v3 to v4 freezes legacy counts and preserves ACKs and balance', (_) async {
    db = await openDatabase(path, password: _password, version: 3,
      singleInstance: false, onConfigure: _configure, onCreate: (db, _) async {
        await _createV2(db);
        await LocalDatabase.migrateToV3(db);
      });
    final old = db!;
    await LocalDatabase.ensureUser(old, 101);
    await old.insert('local_daily_steps', _step(101));
    final resource = {'user_id': 101, 'snapshot': '{"balance":85}', 'generation': 7, 'clean_generation': 6};
    await old.insert('local_resource_state', resource);
    await old.close(); db = null;
    db = await openDatabase(path, password: _password, version: 4,
      singleInstance: false, onConfigure: _configure,
      onUpgrade: (db, _, __) => LocalDatabase.migrateToV4(db));
    final migrated = db!;
    expect(await migrated.getVersion(), 4);
    expect((await migrated.query('local_daily_steps')).single,
      {..._step(101), 'legacy_step_count': 8550});
    expect((await migrated.query('local_resource_state')).single, resource);
    expect(await migrated.query('local_step_tracking_sessions'), isEmpty);
    expect(await migrated.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  testWidgets('fresh v4 enforces ownership and RESTRICT for all child tables', (_) async {
    final d = await fresh();
    await expectLater(d.insert('local_daily_steps', _step(101)), throwsA(isA<DatabaseException>()));
    await expectLater(d.insert('local_resource_state', {'user_id': 101}), throwsA(isA<DatabaseException>()));
    await expectLater(d.insert('local_user_settings', {'user_id': 101, 'category': 'a', 'value_json': '{}'}), throwsA(isA<DatabaseException>()));
    await LocalDatabase.ensureUser(d, 101);
    await d.insert('local_daily_steps', _step(101));
    await d.insert('local_resource_state', {'user_id': 101});
    await d.insert('local_user_settings', {'user_id': 101, 'category': 'a', 'value_json': '{}'});
    await expectLater(d.delete('local_user_profile', where: 'user_id = ?', whereArgs: [101]), throwsA(isA<DatabaseException>()));
    expect(await d.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  testWidgets('completing a placeholder does not replace steps or resource state', (_) async {
    final d = await fresh();
    final cache = LocalProfileCache(openDatabase: () async => d);
    await LocalDatabase.ensureUser(d, 101);
    await d.insert('local_daily_steps', _step(101));
    await d.insert('local_resource_state', {'user_id': 101, 'generation': 4});
    await cache.saveCompleteProfile(101, _profile, _parameters);
    await cache.saveAvatar(101, Uint8List.fromList([1, 2, 3]));
    final row = (await cache.read(101))!;
    expect(jsonDecode(row['profile_json'] as String), _profile);
    expect(jsonDecode(row['parameters_json'] as String), _parameters);
    expect(row['profile_completed'], 1);
    expect(row['avatar'], [1, 2, 3]);
    expect(await cache.read(102), isNull);
    expect((await d.query('local_daily_steps')).single['step_count'], 8550);
    expect((await d.query('local_resource_state')).single['generation'], 4);
    expect(await d.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  testWidgets('legacy preferences migrate once; local edits survive and accounts stay isolated', (_) async {
    final d = await fresh();
    var legacyReads = 0;
    final cache = LocalSettingsCache(openDatabase: () async => d, readLegacy: (key) async {
      legacyReads++;
      return key == 'appearance.101' ? '{"frameId":"bronze"}' : null;
    });
    expect(await cache.read(101, 'appearance.101'), '{"frameId":"bronze"}');
    expect(await cache.read(101, 'appearance.101'), '{"frameId":"bronze"}');
    expect(legacyReads, 1);
    await cache.write(101, 'appearance.101', '{"frameId":"forest_energy"}');
    expect(await cache.read(101, 'appearance.101'), '{"frameId":"forest_energy"}');
    expect(await cache.read(102, 'appearance.102'), isNull);
    await cache.write(102, 'appearance.102', '{"frameId":"bronze"}');
    expect(await cache.read(102, 'appearance.102'), '{"frameId":"bronze"}');
    expect(await cache.read(101, 'appearance.101'), '{"frameId":"forest_energy"}');
    expect(await d.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });
}
