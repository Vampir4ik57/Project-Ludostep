import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/core/database/local_database.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';
import 'package:mobile/features/step_tracking/repositories/step_attribution_repository.dart';
import 'package:mobile/features/step_tracking/repositories/step_repository.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late String path;
  late Database db;
  late StepAttributionRepository attribution;
  late StepRepository steps;
  final start = DateTime(2026, 12, 6, 9);
  DateTime at(int hour) => DateTime(2026, 12, 6, hour);

  Future<void> prepare() async {
    path = '${await getDatabasesPath()}/ludostep-attribution-test-${DateTime.now().microsecondsSinceEpoch}.db';
    print('[integration] opening isolated SQLCipher database');
    db = await openDatabase(path, password: 'isolated-attribution-test-key',
      version: 4, singleInstance: false,
      onConfigure: (db) async {
        expect(await db.rawQuery('PRAGMA cipher_version'), isNotEmpty);
        await db.execute('PRAGMA foreign_keys = ON');
      }, onCreate: (db, _) => LocalDatabase.createSchema(db, version: 4));
    attribution = StepAttributionRepository(openDatabase: () async => db);
    steps = StepRepository(openDatabase: () async => db);
  }
  Future<void> cleanup() async { await db.close(); await deleteDatabase(path); }

  // Run plugin and socket I/O while the live integration-test body is active.
  // Keep the original assertions; report which phase stalled instead of hanging.
  void deviceTest(String description, Future<void> Function() body) {
    testWidgets(description, (tester) async {
      Future<void> phase(String label, Future<void> Function() action,
          Duration limit) async {
        print('[integration] $description: $label');
        await action().timeout(limit, onTimeout: () {
          throw StateError('$description: $label timed out after ${limit.inSeconds}s');
        });
        print('[integration] $description: $label complete');
      }
      await phase('setup', prepare, const Duration(seconds: 45));
      try {
        await phase('test body', body, const Duration(seconds: 90));
      } finally {
        await phase('cleanup', cleanup, const Duration(seconds: 30));
      }
    });
  }

  deviceTest('one owner at a time; restored owner keeps period; gaps are excluded', () async {
    await attribution.setOwner(1, start);
    await attribution.setOwner(1, at(10)); // Reconnect or restart.
    await attribution.setOwner(null, at(12));
    await attribution.setOwner(2, at(13));
    await attribution.setOwner(1, at(16)); // Direct switch.
    expect(await attribution.intervals(1, at(0), at(18)), [(start, at(12)), (at(16), at(18))]);
    expect(await attribution.intervals(2, at(0), at(18)), [(at(13), at(16))]);
    final active = await db.query('local_step_tracking_sessions', where: 'ended_at IS NULL');
    expect(active.single['user_id'], 1);
    await expectLater(db.insert('local_step_tracking_sessions', {'user_id': 2, 'started_at': at(17).millisecondsSinceEpoch}),
      throwsA(isA<DatabaseException>()));
    await expectLater(db.delete('local_user_profile', where: 'user_id = ?', whereArgs: [1]),
      throwsA(isA<DatabaseException>()));
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  deviceTest('late save is rejected atomically when its attribution window has changed', () async {
    await attribution.setOwner(1, start);
    final scope = StepReadScope(at(0), at(12), await attribution.intervals(1, at(0), at(12)));
    await attribution.setOwner(2, at(11));
    final day = DailySteps(userId: 1, date: '2026-12-06', count: 1000, updatedAt: at(12), source: 'health_connect');
    await expectLater(steps.save(day, scope: scope), throwsStateError);
    expect(await steps.getDay(1, day.date), isNull);
    final valid = StepReadScope(at(0), at(12), await attribution.intervals(1, at(0), at(12)));
    expect((await steps.save(day, scope: valid)).count, 1000);
    expect(await steps.getDay(2, day.date), isNull);
  });

  deviceTest('clock moving backward does not create overlapping periods', () async {
    await attribution.setOwner(1, start);
    await attribution.setOwner(2, at(8));
    expect(await attribution.intervals(1, at(0), at(12)), isEmpty);
    expect(await attribution.intervals(2, at(0), at(12)), [(start, at(12))]);
  });
}
