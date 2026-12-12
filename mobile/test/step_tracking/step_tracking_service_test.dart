import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/time/game_clock.dart';
import 'package:mobile/features/resources/models/resource_snapshot.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';
import 'package:mobile/features/step_tracking/repositories/step_repository.dart';
import 'package:mobile/features/step_tracking/repositories/step_attribution_repository.dart';
import 'package:mobile/features/step_tracking/services/step_tracking_service.dart';
import 'package:mobile/features/step_tracking/sources/step_source.dart';

class FakeSource implements StepSource {
  bool available = true;
  bool permitted = true;
  int? count = 100;
  bool failRead = false;
  int? Function(DateTime, DateTime)? resolve;
  Future<void> Function()? onRead;
  final calls = <(DateTime, DateTime)>[];
  final counts = <String, int?>{};
  @override
  String get id => 'health_connect';
  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<bool> hasPermission() async => permitted;
  @override
  Future<bool> requestPermission() async => permitted;
  @override
  Future<int?> readSteps(DateTime start, DateTime end) async {
    calls.add((start, end));
    if (failRead) throw StateError('read failed');
    if (onRead != null) await onRead!();
    if (resolve != null) return resolve!(start, end);
    final key = DailySteps.dateKey(start);
    return counts.containsKey(key) ? counts[key] : count;
  }
}

class MemoryRepository extends StepRepository {
  final rows = <(int, String), DailySteps>{};
  int saves = 0;
  @override
  Future<DailySteps?> getDay(int userId, String date) async => rows[(userId, date)];
  @override
  Future<List<DailySteps>> getAllDays(int userId) async {
    final days = rows.values.where((day) => day.userId == userId).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return days;
  }
  @override
  Future<DailySteps?> firstDayBefore(int userId, String date) async {
    final days = rows.values.where((d) => d.userId == userId && d.date.compareTo(date) < 0).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return days.isEmpty ? null : days.first;
  }
  @override
  Future<DailySteps> save(DailySteps day, {StepReadScope? scope}) async {
    saves++;
    final existing = rows[(day.userId, day.date)];
    if (scope != null && existing != null && existing.count > day.count) return existing;
    rows[(day.userId, day.date)] = day;
    return day;
  }
}

class MemoryAttribution implements StepAttribution {
  final periods = <(int, DateTime, DateTime?)>[];
  final legacy = <(int, String), int>{};
  @override
  Future<int> legacyCount(int userId, String date) async => legacy[(userId, date)] ?? 0;
  @override
  Future<List<StepInterval>> intervals(int userId, DateTime start, DateTime end) async {
    final result = <StepInterval>[];
    for (final (owner, a, b) in periods) {
      if (owner != userId) continue;
      final left = a.isAfter(start) ? a : start;
      final right = b != null && b.isBefore(end) ? b : end;
      if (left.isBefore(right)) result.add((left, right));
    }
    result.sort((a, b) => a.$1.compareTo(b.$1));
    return result;
  }
}

void main() {
  setUpAll(() {
    GameClock.setTimeZoneForTesting('UTC');
  });

  late FakeSource source;
  late MemoryRepository repo;
  late StepTrackingService service;
  late MemoryAttribution attribution;
  final now = DateTime.utc(2026, 12, 4, 12, 30);
  DailySteps record(String date, {int user = 1, int count = 80}) => DailySteps(
    userId: user, date: date, count: count, updatedAt: now, source: 'health_connect');
  setUp(() {
    source = FakeSource();
    repo = MemoryRepository();
    attribution = MemoryAttribution()..periods.add((1, DateTime.utc(2026, 12, 4), null));
    service = StepTrackingService(source, repo, attribution: attribution);
  });
  test('Reads game-day midnight to now and saves correct user and source', () async {
    final result = await service.refreshToday(1, now);
    expect(source.calls, [(DateTime.utc(2026, 12, 4), now)]);
    expect(result.toMap()['step_count'], 100);
    expect(result.source, 'health_connect');
    expect(result.userId, 1);
    expect(result.date, '2026-12-04');
    expect(await repo.getDay(1, result.date), same(result));
  });
  test('Assigns steps to Moscow game date even when device date differs', () async {
    GameClock.setTimeZoneForTesting('Europe/Moscow');
    addTearDown(() => GameClock.setTimeZoneForTesting('UTC'));

    final instant = DateTime.utc(2026, 12, 12, 21, 30); // 13 Dec, 00:30 in Moscow.
    attribution.periods
      ..clear()
      ..add((1, DateTime.utc(2026, 12, 12, 21), null));

    final result = await service.refreshToday(1, instant);

    expect(result.date, '2026-12-13');
    expect(source.calls, [(DateTime.utc(2026, 12, 12, 21), instant)]);
    expect(await repo.getDay(1, '2026-12-12'), isNull);
  });

  test('Repeated totals are not added together', () async {
    await service.refreshToday(1, now);
    source.count = 150;
    await service.refreshToday(1, now);
    expect((await service.cachedToday(1, now))!.count, 150);
    expect(repo.rows.length, 1);
  });
  test('Confirmed zero is saved', () async {
    source.count = 0;
    expect((await service.refreshToday(1, now)).count, 0);
  });
  for (final invalid in <int?>[null, -1]) {
    test('Invalid aggregate $invalid preserves cache', () async {
      await repo.save(record('2026-12-04'));
      source.count = invalid;
      await expectLater(service.refreshToday(1, now), throwsStateError);
      expect((await service.cachedToday(1, now))!.count, 80);
      expect(repo.saves, 1);
    });
  }
  test('Unavailable source does not read or write', () async {
    source.available = false;
    await expectLater(service.refreshToday(1, now), throwsStateError);
    expect(source.calls, isEmpty);
    expect(repo.saves, 0);
  });
  test('Denied permission does not read or write', () async {
    source.permitted = false;
    await expectLater(service.refreshToday(1, now), throwsStateError);
    expect(source.calls, isEmpty);
    expect(repo.saves, 0);
  });
  test('Read exception preserves cache', () async {
    await repo.save(record('2026-12-04'));
    source.failRead = true;
    await expectLater(service.refreshToday(1, now), throwsStateError);
    expect((await service.cachedToday(1, now))!.count, 80);
    expect(repo.saves, 1);
  });
  test('New calendar day creates a separate record', () async {
    await service.refreshToday(1, now);
    source.count = 7;
    await service.refreshToday(1, DateTime.utc(2026, 12, 5, 0, 1));
    expect((await repo.getDay(1, '2026-12-04'))!.count, 100);
    expect((await repo.getDay(1, '2026-12-05'))!.count, 7);
  });
  test('No history is imported before the first ownership interval', () async {
    expect(await service.restorePreviousDays(1, now), isTrue);
    expect(source.calls, isEmpty);
  });
  test('Restores missing days and refreshes yesterday', () async {
    attribution.periods..clear()..add((1, DateTime.utc(2026, 12, 1, 15), null));
    await repo.save(record('2026-12-01'));
    await repo.save(record('2026-12-03'));
    expect(await service.restorePreviousDays(1, now), isTrue);
    expect(source.calls, [(DateTime.utc(2026, 12, 1, 15), DateTime.utc(2026, 12, 2)),
      (DateTime.utc(2026, 12, 2), DateTime.utc(2026, 12, 3)),
      (DateTime.utc(2026, 12, 3), DateTime.utc(2026, 12, 4))]);
    expect((await repo.getDay(1, '2026-12-01'))!.count, 100);
    expect((await repo.getDay(1, '2026-12-03'))!.count, 100);
  });
  test('Unavailable historical aggregate leaves restoration incomplete', () async {
    attribution.periods..clear()..add((1, DateTime.utc(2026, 12, 2), null));
    await repo.save(record('2026-12-02'));
    source.counts['2026-12-03'] = null;
    expect(await service.restorePreviousDays(1, now), isFalse);
    expect(await repo.getDay(1, '2026-12-03'), isNull);
  });
  test('History is limited to 29 previous calendar days', () async {
    attribution.periods..clear()..add((1, DateTime.utc(2026, 10, 1), null));
    await repo.save(record('2026-10-01'));
    expect(await service.restorePreviousDays(1, now), isTrue);
    expect(source.calls.length, 29);
    expect(source.calls.first.$1, DateTime.utc(2026, 11, 5));
    expect(source.calls.last.$2, DateTime.utc(2026, 12, 4));
  });
  test('Another user history does not trigger import', () async {
    await repo.save(record('2026-12-01', user: 2));
    expect(await service.restorePreviousDays(1, now), isTrue);
    expect(await service.cachedToday(1, now), isNull);
    expect(source.calls, isEmpty);
  });
  test('A -> B -> A never imports another account or the logged-out gap', () async {
    final start = DateTime.utc(2026, 12, 4, 9);
    final exit = DateTime.utc(2026, 12, 4, 12);
    final bStart = DateTime.utc(2026, 12, 4, 13);
    final bEnd = DateTime.utc(2026, 12, 4, 15);
    final aAgain = DateTime.utc(2026, 12, 4, 16);
    final end = DateTime.utc(2026, 12, 4, 18);
    attribution.periods..clear()..addAll([(1, start, exit), (2, bStart, bEnd), (1, aAgain, null)]);
    source.resolve = (a, b) => <(DateTime, DateTime), int>{
      (start, exit): 1000, (bStart, bEnd): 600, (aAgain, end): 400,
    }[(a, b)];
    expect((await service.refreshToday(2, bStart)).count, 0);
    expect(source.calls, isEmpty);
    expect((await service.refreshToday(2, bEnd)).count, 600);
    expect((await service.refreshToday(1, end)).count, 1400);
    expect((await service.refreshToday(1, end)).count, 1400);
    expect((await repo.getDay(2, '2026-12-04'))!.count, 600);
    const balance = ResourceSnapshot(balance: 0, earnTotal: 0, spentTotal: 0,
      stepsPerResource: 100, version: 0, days: {});
    expect(balance.displayBalance(await repo.getAllDays(1)), 14);
    expect(balance.displayBalance(await repo.getAllDays(2)), 6);
  });
  test('Cross-midnight ownership restores history even without an existing daily row', () async {
    final start = DateTime.utc(2026, 12, 3, 23);
    final midnight = DateTime.utc(2026, 12, 4);
    attribution.periods..clear()..add((1, start, null));
    source.resolve = (a, b) =>
        a.isAtSameMomentAs(start) && b.isAtSameMomentAs(midnight) ? 750 : 250;
    expect(await service.restorePreviousDays(1, now), isTrue);
    expect((await repo.getDay(1, '2026-12-03'))!.count, 750);
    expect((await service.refreshToday(1, now)).count, 250);
    expect(source.calls, [(start, midnight), (midnight, now)]);
  });
  test('Pre-migration steps are kept but never read again from Health Connect', () async {
    final cutover = DateTime.utc(2026, 12, 4, 11);
    attribution.periods..clear()..add((1, cutover, null));
    attribution.legacy[(1, '2026-12-04')] = 1000;
    await repo.save(record('2026-12-04', count: 1000));
    source.count = 200;
    expect((await service.refreshToday(1, now)).count, 1200);
    expect((await service.refreshToday(1, now)).count, 1200);
    expect(source.calls, [(cutover, now), (cutover, now)]);
  });
  test('A changed ownership window invalidates an in-flight read', () async {
    source.onRead = () async {
      attribution.periods..clear()..add((1, DateTime.utc(2026, 12, 4), now.subtract(const Duration(minutes: 1))));
    };
    await expectLater(service.refreshToday(1, now), throwsStateError);
    expect(repo.saves, 0);
  });
  test('Unowned days are not imported, even if the device has step data', () async {
    attribution.periods..clear()..add((2, DateTime.utc(2026, 12, 1), null));
    expect(await service.restorePreviousDays(1, now), isTrue);
    expect(source.calls, isEmpty);
    expect((await service.refreshToday(1, now)).count, 0);
    expect(source.calls, isEmpty);
  });

}
