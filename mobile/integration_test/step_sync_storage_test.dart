import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/core/database/local_database.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';
import 'package:mobile/features/step_tracking/repositories/step_repository.dart';
import 'package:mobile/features/step_tracking/repositories/step_sync_repository.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const user = -900011, other = -900012;
  const date = '2026-12-04', table = 'local_daily_steps';
  final now = DateTime.utc(2026, 12, 4, 12);
  final repo = StepRepository.instance;
  final sync = StepSyncRepository();
  late Database db;
  DailySteps day(int count, {int id = user, int minutes = 0}) => DailySteps(
    userId: id, date: date, count: count, source: 'health_connect',
    updatedAt: now.add(Duration(minutes: minutes)));
  Future<void> clean() async {
    await db.delete(table, where: 'user_id IN (?, ?)', whereArgs: [user, other]);
    await db.delete('local_resource_state', where: 'user_id IN (?, ?)', whereArgs: [user, other]);
  }
  setUp(() async { db = await LocalDatabase.instance.database; await clean(); });
  tearDown(clean);

  testWidgets('acknowledgement records server maximum but preserves local total', (_) async {
    final d = await repo.save(day(500));
    expect(await sync.confirm(d, 800, now), isTrue);
    final result = (await repo.getDay(user, date))!;
    expect(result.count, 500); expect(result.syncedStepCount, 800);
    expect(result.syncedAt, now); expect(result.syncStatus, StepSyncStatus.synced);
    expect(await sync.pending(user), isEmpty);
  });
  testWidgets('failed and interrupted records remain eligible; accounts isolated', (_) async {
    final d = await repo.save(day(100));
    await repo.save(day(900, id: other));
    await sync.fail(d);
    expect((await repo.getDay(user, date))!.syncStatus, StepSyncStatus.failed);
    expect((await sync.pending(user)).single.count, 100);
    await db.update(table, {'sync_status': 'SYNCING'}, where: 'user_id = ?', whereArgs: [user]);
    expect((await sync.pending(user)).single.userId, user);
  });
  testWidgets('new reading during upload cannot be marked synced or failed by old request', (_) async {
    final d = await repo.save(day(100));
    await repo.save(day(200, minutes: 1));
    expect(await sync.confirm(d, 100, now), isFalse);
    await sync.fail(d);
    final result = (await repo.getDay(user, date))!;
    expect(result.count, 200); expect(result.syncStatus, StepSyncStatus.pending);
  });
  testWidgets('late failure cannot undo acknowledgement; smaller ack cannot reduce maximum', (_) async {
    final d = await repo.save(day(100));
    expect(await sync.confirm(d, 500, now), isTrue);
    await sync.fail(d);
    expect(await sync.confirm(d, 300, now), isTrue);
    final result = (await repo.getDay(user, date))!;
    expect(result.syncedStepCount, 500); expect(result.syncStatus, StepSyncStatus.synced);
  });
  testWidgets('new reading after successful upload returns to pending', (_) async {
    final d = await repo.save(day(100));
    await sync.confirm(d, 100, now);
    await repo.save(day(250, minutes: 1));
    final pending = (await sync.pending(user)).single;
    expect(pending.count, 250); expect(pending.syncedStepCount, 100);
    expect(pending.syncStatus, StepSyncStatus.pending);
  });
  testWidgets('invalid server count is never acknowledged', (_) async {
    final d = await repo.save(day(100));
    expect(await sync.confirm(d, 99, now), isFalse);
    expect((await sync.pending(user)).single.syncStatus, StepSyncStatus.pending);
  });
}
