import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/core/database/local_database.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';
import 'package:mobile/features/step_tracking/repositories/step_repository.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  final repo = StepRepository.instance;
  const table = 'local_daily_steps';
  const user = -900001;
  const other = -900002;
  final t = DateTime.utc(2026, 12, 4, 10);
  DailySteps day(int count, {int id = user, String date = '2026-12-04', int minutes = 0}) => DailySteps(
    userId: id, date: date, count: count, updatedAt: t.add(Duration(minutes: minutes)), source: 'health_connect');
  Future<void> clean() async {
    await db.delete(table, where: 'user_id IN (?, ?)', whereArgs: [user, other]);
  }
  setUp(() async { db = await LocalDatabase.instance.database; await clean(); });
  tearDown(() async { await clean(); });
  testWidgets('SQLCipher is active and file has no plaintext SQLite header', (_) async {
    await repo.save(day(100));
    final cipher = await db.rawQuery('PRAGMA cipher_version');
    expect(cipher, isNotEmpty);
    expect(cipher.first.values.first.toString(), isNotEmpty);
    final file = File('${await getDatabasesPath()}/${LocalDatabase.name}');
    expect(await file.exists(), isTrue);
    final bytes = await file.open();
    try {
      final header = await bytes.read(16);
      expect(header.length, 16);
      expect(String.fromCharCodes(header), isNot('SQLite format 3\u0000'));
    } finally { await bytes.close(); }
  });
  testWidgets('Same day replaces total without duplicating row', (_) async {
    await repo.save(day(100));
    await repo.save(day(150, minutes: 1));
    final rows = await db.query(table, where: 'user_id = ?', whereArgs: [user]);
    expect(rows.length, 1);
    expect(rows.single['step_count'], 150);
  });
  testWidgets('Unchanged total and older readings preserve record', (_) async {
    await repo.save(day(150));
    await repo.save(day(150, minutes: 1));
    await repo.save(day(999, minutes: -1));
    final result = (await repo.getDay(user, '2026-12-04'))!;
    expect(result.count, 150);
    expect(result.updatedAt, t);
  });
  testWidgets('New total preserves acknowledgement and creation time', (_) async {
    await repo.save(day(100));
    await db.update(table, {'sync_status': 'SYNCED', 'synced_step_count': 100,
      'synced_at': t.toIso8601String()}, where: 'user_id = ?', whereArgs: [user]);
    final result = await repo.save(day(150, minutes: 1));
    expect(result.count, 150);
    expect(result.syncStatus, StepSyncStatus.pending);
    expect(result.syncedStepCount, 100);
    expect(result.syncedAt, t);
    expect(result.createdAt, t);
  });
  testWidgets('Users and dates are isolated', (_) async {
    await repo.save(day(100));
    await repo.save(day(200, id: other));
    await repo.save(day(300, date: '2026-12-05'));
    expect((await repo.getDay(user, '2026-12-04'))!.count, 100);
    expect((await repo.getDay(other, '2026-12-04'))!.count, 200);
    expect((await repo.firstDayBefore(user, '2026-12-06'))!.date, '2026-12-04');
  });
  testWidgets('Database rejects negative totals and invalid statuses', (_) async {
    await expectLater(repo.save(day(-1)), throwsA(isA<DatabaseException>()));
    await repo.save(day(100));
    await expectLater(db.update(table, {'sync_status': 'INVALID'}, where: 'user_id = ?', whereArgs: [user]), throwsA(isA<DatabaseException>()));
    expect((await repo.getDay(user, '2026-12-04'))!.syncStatus, StepSyncStatus.pending);
  });
  testWidgets('Composite primary key rejects duplicate insertion', (_) async {
    await repo.save(day(100));
    await expectLater(db.insert(table, day(200).toMap()), throwsA(isA<DatabaseException>()));
    expect((await repo.getDay(user, '2026-12-04'))!.count, 100);
  });
}
