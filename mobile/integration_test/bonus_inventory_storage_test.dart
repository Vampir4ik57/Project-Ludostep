import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/core/database/local_database.dart';
import 'package:mobile/features/inventory/models/bonus_inventory.dart';
import 'package:mobile/features/inventory/repositories/bonus_cache.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import '../test/fixtures/bonus_fixtures.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late String path;
  Database? db;
  const user = 101, other = 102;
  const password = 'isolated-bonus-inventory-test-key';
  Future<void> configure(Database db) async {
    expect(await db.rawQuery('PRAGMA cipher_version'), isNotEmpty);
    await db.execute('PRAGMA foreign_keys = ON');
  }
  Future<Database> open(int version) async => db = await openDatabase(path,
    password: password, singleInstance: false, version: version, onConfigure: configure,
    onCreate: (db, version) => LocalDatabase.createSchema(db, version: version),
    onUpgrade: (db, oldVersion, newVersion) async {
      if (oldVersion < 5) await LocalDatabase.migrateToV5(db);
    });
  setUp(() async {
    path = '${await getDatabasesPath()}/ludostep-inventory-${DateTime.now().microsecondsSinceEpoch}.db';
  });
  tearDown(() async {
    await db?.close(); db = null;
    await deleteDatabase(path);
  });

  testWidgets('v4 to v5 preserves profile, steps, attribution, settings and resources', (_) async {
    final old = await open(4);
    await LocalDatabase.ensureUser(old, user);
    await old.update('local_user_profile', {'profile_json': '{"id":101}', 'profile_completed': 1}, where: 'user_id=?', whereArgs: [user]);
    await old.insert('local_daily_steps', {'user_id': user, 'step_date': '2026-12-30',
      'step_count': 8550, 'legacy_step_count': 100, 'synced_step_count': 2000,
      'source': 'health_connect', 'sync_status': 'PENDING', 'created_at': '2026-12-30T12:00:00Z',
      'updated_at': '2026-12-30T12:00:00Z'});
    await old.insert('local_resource_state', {'user_id': user, 'snapshot': '{"balance":85}', 'generation': 7, 'clean_generation': 6});
    await old.insert('local_user_settings', {'user_id': user, 'category': 'appearance', 'value_json': '{}'});
    await old.insert('local_step_tracking_sessions', {'user_id': user, 'started_at': 123});
    const tables = ['local_user_profile', 'local_daily_steps', 'local_resource_state',
      'local_user_settings', 'local_step_tracking_sessions'];
    final expected = <String, List<Map<String,Object?>>>{};
    for (final table in tables) { expected[table] = await old.query(table); }
    expect(await old.rawQuery("SELECT name FROM sqlite_master WHERE name='local_bonus_catalog'"), isEmpty);
    await old.close(); db = null;
    final migrated = await open(5);
    expect(await migrated.getVersion(), 5);
    for (final table in tables) { expect(await migrated.query(table), expected[table]); }
    expect(await migrated.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    expect(await BonusCache(openDatabase: () async => migrated).read(user), isNull);
  });

  testWidgets('cache separates owners and replaces only the selected account snapshot', (_) async {
    final d = await open(5);
    final cache = BonusCache(openDatabase: () async => d);
    await cache.save(user, BonusInventory.fromJson(inventoryFixture(activations: [activationFixture()])));
    await cache.save(other, BonusInventory.fromJson(inventoryFixture(quantity: 0)));
    expect((await cache.read(user))?.count('MULTIPLIER_15_1D'), 2);
    expect((await cache.read(other))?.count('MULTIPLIER_15_1D'), 0);
    expect((await cache.read(user))?.activations, hasLength(1));
    expect((await cache.read(other))?.activations, isEmpty);
    await cache.save(other, BonusInventory.fromJson(inventoryFixture(quantity: 3)));
    expect((await cache.read(user))?.count('MULTIPLIER_15_1D'), 2);
    expect(await d.query('local_bonus_catalog'), hasLength(2));
    expect(await d.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    await expectLater(d.delete('local_user_profile', where: 'user_id=?', whereArgs: [user]), throwsA(isA<DatabaseException>()));
  });

  testWidgets('historical activation remains linked after a bonus is retired', (_) async {
    final d = await open(5);
    final cache = BonusCache(openDatabase: () async => d);
    final retired = activationFixture(bonusId: 99);
    await cache.save(user, BonusInventory.fromJson(inventoryFixture(activations: [retired])));
    final stored = await cache.read(user);
    expect(stored?.bonuses, hasLength(2));
    expect(stored?.activations.single.bonusId, 99);
    expect(await d.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  testWidgets('uncertain request survives reopening and cannot be replaced by a new UUID', (_) async {
    var d = await open(5);
    var cache = BonusCache(openDatabase: () async => d);
    const first = BonusRequest(1, '2026-12-31', 'first-uuid');
    expect((await cache.remember(user, first)).operationId, first.operationId);
    expect((await cache.remember(user, const BonusRequest(2, '2026-12-30', 'another'))).operationId, first.operationId);
    await d.close(); db = null;
    d = await open(5);
    cache = BonusCache(openDatabase: () async => d);
    expect((await cache.pending(user))?.operationId, first.operationId);
    expect(await cache.pending(other), isNull);
    await cache.clear(user, 'wrong');
    expect(await cache.pending(user), isNotNull);
    await cache.clear(user, first.operationId);
    expect(await cache.pending(user), isNull);
  });
}
