import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/core/database/local_database.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';
import 'package:mobile/features/step_tracking/repositories/step_attribution_repository.dart';
import 'package:mobile/features/step_tracking/repositories/step_repository.dart';
import 'package:mobile/features/step_tracking/services/step_tracking_service.dart';
import 'package:mobile/features/step_tracking/sources/step_source.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

class FakeHealthSource implements StepSource {
  int count = 150;
  @override String get id => 'health_connect';
  @override Future<bool> isAvailable() async => true;
  @override Future<bool> hasPermission() async => true;
  @override Future<bool> requestPermission() async => true;
  @override Future<int?> readSteps(DateTime start, DateTime end) async => count;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('v5 to v6 preserves steps and ACK; DEV offsets persist and remain account/day isolated', (tester) async {
    await tester.runAsync(() async {
      final path = '${await getDatabasesPath()}/ludostep-dev-test-${DateTime.now().microsecondsSinceEpoch}.db';
      Database? db;
      Future<Database> open(int version) => openDatabase(path, password: 'dev-storage-test-only',
          singleInstance: false, version: version,
          onConfigure: (database) async {
            expect(await database.rawQuery('PRAGMA cipher_version'), isNotEmpty);
            await database.execute('PRAGMA foreign_keys = ON');
          }, onCreate: (database, version) => LocalDatabase.createSchema(database, version: version),
          onUpgrade: (database, old, next) async {
            if (old == 5 && next == 6) await LocalDatabase.migrateToV6(database);
          });
      const user = 101, other = 102;
      final now = DateTime(2026, 1, 1, 12);
      final date = DailySteps.dateKey(now);
      final repo = StepRepository(openDatabase: () async => db!);
      final attribution = StepAttributionRepository(openDatabase: () async => db!);
      final source = FakeHealthSource();
      final service = StepTrackingService(source, repo, attribution: attribution);
      try {
        final initial = await open(5);
        db = initial;
        await attribution.setOwner(user, now.subtract(const Duration(hours: 1)));
        await repo.save(DailySteps(userId: user, date: date, count: 100,
          source: 'health_connect', updatedAt: now));
        await initial.update('local_daily_steps', {'sync_status': 'SYNCED', 'synced_step_count': 100,
          'synced_at': now.toUtc().toIso8601String()}, where: 'user_id=?', whereArgs: [user]);
        await initial.close(); db = null;
        final migratedDb = await open(6);
        db = migratedDb;
        expect((await migratedDb.rawQuery('PRAGMA user_version')).single['user_version'], 6);
        final migrated = (await repo.getDay(user, date))!;
        expect(migrated.realCount, 100);
        expect(migrated.devSteps, 0);
        expect(migrated.syncedStepCount, 100);
        expect(migrated.syncStatus, StepSyncStatus.synced);
        final added = await repo.addDeveloperSteps(user, 1000, now.add(const Duration(minutes: 1)));
        expect(added.count, 1100);
        expect(added.devSteps, 1000);
        expect(added.syncedStepCount, 100);
        expect(added.syncStatus, StepSyncStatus.pending);
        final read = await service.refreshToday(user, now.add(const Duration(minutes: 2)));
        expect(read.realCount, 150);
        expect(read.count, 1150);
        source.count = 100;
        expect((await service.refreshToday(user, now.add(const Duration(minutes: 3)))).count, 1150);
        // A real reading started before a DEV write must not be discarded
        // just because the DEV write advanced the row version.
        final readEnd = now.add(const Duration(minutes: 3));
        final scope = StepReadScope(DateTime(now.year, now.month, now.day), readEnd,
          await attribution.intervals(user, DateTime(now.year, now.month, now.day), readEnd));
        final newerDev = await repo.addDeveloperSteps(user, 100, now.add(const Duration(minutes: 4)));
        final merged = await repo.save(DailySteps(userId: user, date: date, count: 200,
          source: 'health_connect', updatedAt: readEnd), scope: scope);
        expect(merged.realCount, 200);
        expect(merged.devSteps, 1100);
        expect(merged.count, 1300);
        expect(merged.updatedAt.isAfter(newerDev.updatedAt), isTrue);
        expect(merged.syncStatus, StepSyncStatus.pending);
        await expectLater(repo.addDeveloperSteps(user, -1, now), throwsArgumentError);
        await attribution.setOwner(other, now.add(const Duration(minutes: 4)));
        await expectLater(repo.addDeveloperSteps(user, 1, now), throwsStateError);
        expect((await repo.addDeveloperSteps(other, 50, now.add(const Duration(minutes: 5)))).count, 50);
        final next = now.add(const Duration(days: 1));
        expect((await repo.addDeveloperSteps(other, 20, next)).devSteps, 20);
        await migratedDb.close(); db = null;
        final reopened = await open(6);
        db = reopened;
        expect((await repo.getDay(user, date))!.count, 1300);
        expect((await repo.getDay(user, date))!.devSteps, 1100);
        expect((await repo.getDay(other, date))!.devSteps, 50);
        expect((await repo.getDay(other, DailySteps.dateKey(next)))!.devSteps, 20);
        expect(await reopened.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      } finally {
        await db?.close();
        await deleteDatabase(path);
      }
    });
  });
}
