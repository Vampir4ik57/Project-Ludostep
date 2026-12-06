import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/core/database/local_database.dart';
import 'package:mobile/features/resources/models/resource_snapshot.dart';
import 'package:mobile/features/resources/repositories/resource_cache.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';
import 'package:mobile/features/step_tracking/repositories/step_repository.dart';
import 'package:mobile/features/step_tracking/repositories/step_sync_repository.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const user = -900021, other = -900022, date = '2026-12-05';
  final cache = ResourceCache.instance;
  late Database db;
  final now = DateTime.utc(2026, 12, 5, 12);
  ResourceSnapshot snapshot(int version, int balance, {int credited = 0}) => ResourceSnapshot(
    balance: balance, earnTotal: balance, spentTotal: 0, stepsPerResource: 100,
    version: version, days: credited == 0 ? {} : {date: ResourceDay(stepDate: date,
      stepCount: credited * 100, exchangeRate: 100, multiplierHundredths: 100,
      creditedResource: credited)});
  Future<void> clean() async {
    for (final table in ['local_daily_steps', ResourceCache.table]) {
      await db.delete(table, where: 'user_id IN (?, ?)', whereArgs: [user, other]);
    }
  }
  setUp(() async { db = await LocalDatabase.instance.database; await clean(); });
  tearDown(clean);

  testWidgets('resource cache is per user; dirty flag survives ACK', (_) async {
    final generation = await cache.markDirty(user);
    await cache.save(user, snapshot(0, 1000), generation);
    expect(await cache.needsRefresh(user), isFalse);
    expect(await cache.displayBalance(other), isNull);
    final day = await StepRepository.instance.save(DailySteps(userId: user, date: date,
      count: 5000, updatedAt: now, source: 'health_connect'));
    expect(await cache.displayBalance(user), 1050);
    expect(await StepSyncRepository().confirm(day, 5000, now), isTrue);
    expect(await cache.needsRefresh(user), isTrue);
    expect(await cache.displayBalance(user), 1050);
    final next = await cache.markDirty(user);
    await cache.save(user, snapshot(1, 1050, credited: 50), next);
    expect(await cache.needsRefresh(user), isFalse);
    expect(await cache.displayBalance(user), 1050);
  });
  testWidgets('out-of-order responses cannot roll back balance or clear newer dirty state', (_) async {
    final older = await cache.markDirty(user);
    final newer = await cache.markDirty(user);
    await cache.save(user, snapshot(2, 900), newer);
    await cache.save(user, snapshot(1, 1000), older);
    expect(await cache.displayBalance(user), 900);
    expect(await cache.needsRefresh(user), isFalse);
    final pending = await cache.markDirty(user);
    await cache.save(user, snapshot(2, 900), newer);
    expect(await cache.needsRefresh(user), isTrue);
    await cache.save(user, snapshot(3, 910), pending);
    expect(await cache.needsRefresh(user), isFalse);
  });
  testWidgets('pending resources from several dates survive midnight and separate ACKs', (_) async {
    final generation = await cache.markDirty(user);
    await cache.save(user, snapshot(0, 1000), generation);
    final yesterday = await StepRepository.instance.save(DailySteps(userId: user, date: date,
      count: 8550, updatedAt: now, source: 'health_connect'));
    final today = await StepRepository.instance.save(DailySteps(userId: user, date: '2026-12-06',
      count: 150, updatedAt: now.add(const Duration(days: 1)), source: 'health_connect'));
    expect(await cache.displayBalance(user), 1086);
    expect(await StepSyncRepository().confirm(yesterday, 8550, now), isTrue);
    expect(await cache.displayBalance(user), 1086);
    final first = await cache.markDirty(user);
    await cache.save(user, ResourceSnapshot(balance: 1085, earnTotal: 1085, spentTotal: 0,
      stepsPerResource: 100, version: 1, days: {date: const ResourceDay(stepDate: date,
        stepCount: 8550, exchangeRate: 100, multiplierHundredths: 100, creditedResource: 85)}), first);
    expect(await cache.displayBalance(user), 1086);
    expect(await StepSyncRepository().confirm(today, 150, now.add(const Duration(days: 1))), isTrue);
    final second = await cache.markDirty(user);
    await cache.save(user, ResourceSnapshot(balance: 1086, earnTotal: 1086, spentTotal: 0,
      stepsPerResource: 100, version: 2, days: {
        date: const ResourceDay(stepDate: date, stepCount: 8550, exchangeRate: 100,
          multiplierHundredths: 100, creditedResource: 85),
        '2026-12-06': const ResourceDay(stepDate: '2026-12-06', stepCount: 150, exchangeRate: 100,
          multiplierHundredths: 100, creditedResource: 1),
      }), second);
    expect(await cache.displayBalance(user), 1086);
  });

}
