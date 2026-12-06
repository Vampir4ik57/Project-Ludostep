import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';
import 'package:mobile/features/step_tracking/repositories/step_repository.dart';
import 'package:mobile/features/step_tracking/services/step_tracking_service.dart';
import 'package:mobile/features/step_tracking/sources/step_source.dart';

class FakeSource implements StepSource {
  bool available = true;
  bool permitted = true;
  int? count = 100;
  bool failRead = false;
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
    final key = DailySteps.dateKey(start);
    return counts.containsKey(key) ? counts[key] : count;
  }
}

class MemoryRepository implements StepRepository {
  final rows = <(int, String), DailySteps>{};
  int saves = 0;
  @override
  Future<DailySteps?> getDay(int userId, String date) async => rows[(userId, date)];
  @override
  Future<List<DailySteps>> getAllDays(int userId) async {
    final days = rows.values
        .where((day) => day.userId == userId)
        .toList();
    days.sort((a, b) => a.date.compareTo(b.date));
    return days;
  }
  @override
  Future<DailySteps?> firstDayBefore(int userId, String date) async {
    final days = rows.values.where((d) => d.userId == userId && d.date.compareTo(date) < 0).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return days.isEmpty ? null : days.first;
  }
  @override
  Future<DailySteps> save(DailySteps day) async {
    saves++;
    rows[(day.userId, day.date)] = day;
    return day;
  }
}

void main() {
  late FakeSource source;
  late MemoryRepository repo;
  late StepTrackingService service;
  final now = DateTime(2026, 12, 4, 12, 30);
  DailySteps record(String date, {int user = 1, int count = 80}) => DailySteps(
    userId: user, date: date, count: count, updatedAt: now, source: 'health_connect');
  setUp(() {
    source = FakeSource();
    repo = MemoryRepository();
    service = StepTrackingService(source, repo);
  });
  test('Reads local midnight to now and saves correct user and source', () async {
    final result = await service.refreshToday(1, now);
    expect(source.calls, [(DateTime(2026, 12, 4), now)]);
    expect(result.toMap()['step_count'], 100);
    expect(result.source, 'health_connect');
    expect(result.userId, 1);
    expect(result.date, '2026-12-04');
    expect(await repo.getDay(1, result.date), same(result));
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
    await service.refreshToday(1, DateTime(2026, 12, 5, 0, 1));
    expect((await repo.getDay(1, '2026-12-04'))!.count, 100);
    expect((await repo.getDay(1, '2026-12-05'))!.count, 7);
  });
  test('No history is imported before first local record', () async {
    expect(await service.restorePreviousDays(1, now), isTrue);
    expect(source.calls, isEmpty);
  });
  test('Restores missing days and refreshes yesterday', () async {
    await repo.save(record('2026-12-01'));
    await repo.save(record('2026-12-03'));
    expect(await service.restorePreviousDays(1, now), isTrue);
    expect(source.calls, [(DateTime(2026, 12, 2), DateTime(2026, 12, 3)),
      (DateTime(2026, 12, 3), DateTime(2026, 12, 4))]);
    expect((await repo.getDay(1, '2026-12-01'))!.count, 80);
    expect((await repo.getDay(1, '2026-12-03'))!.count, 100);
  });
  test('Unavailable historical aggregate leaves restoration incomplete', () async {
    await repo.save(record('2026-12-02'));
    source.counts['2026-12-03'] = null;
    expect(await service.restorePreviousDays(1, now), isFalse);
    expect(await repo.getDay(1, '2026-12-03'), isNull);
  });
  test('History is limited to 29 previous calendar days', () async {
    await repo.save(record('2026-10-01'));
    expect(await service.restorePreviousDays(1, now), isTrue);
    expect(source.calls.length, 29);
    expect(source.calls.first.$1, DateTime(2026, 11, 5));
    expect(source.calls.last.$2, DateTime(2026, 12, 4));
  });
  test('Another user history does not trigger import', () async {
    await repo.save(record('2026-12-01', user: 2));
    expect(await service.restorePreviousDays(1, now), isTrue);
    expect(await service.cachedToday(1, now), isNull);
    expect(source.calls, isEmpty);
  });
}
