import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/time/game_clock.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';
import 'package:mobile/features/step_tracking/services/background_step_service.dart';
import 'package:mobile/features/step_tracking/services/step_tracking_service.dart';

import 'step_tracking_service_test.dart' show FakeSource, MemoryRepository, MemoryAttribution;

void main() {
  setUpAll(() {
    GameClock.setTimeZoneForTesting('UTC');
  });
  final now = DateTime.utc(2026, 12, 4, 12);
  late FakeSource source;
  late MemoryRepository repo;
  late StepTrackingService service;
  late MemoryAttribution attribution;
  late bool ownsSession;
  late bool allowed;

  setUp(() {
    source = FakeSource();
    repo = MemoryRepository();
    attribution = MemoryAttribution()..periods.add((1, DateTime.utc(2026, 12, 4), null));
    service = StepTrackingService(source, repo, attribution: attribution);
    ownsSession = true;
    allowed = true;
  });

  Future<bool> run() => runBackgroundStepRefresh(
    userId: 1,
    now: now,
    ownsSession: (_) async => ownsSession,
    canReadInBackground: () async => allowed,
    service: service,
  );

  test('Background refresh persists total for the active account', () async {
    expect(await run(), isTrue);
    expect((await repo.getDay(1, '2026-12-04'))!.count, 100);
    source.count = 150;
    expect(await run(), isTrue);
    expect((await repo.getDay(1, '2026-12-04'))!.count, 150);
    expect(repo.rows.length, 1);
  });

  test('Logged out or different account skips reads and writes', () async {
    ownsSession = false;
    expect(await run(), isTrue);
    expect(source.calls, isEmpty);
    expect(repo.saves, 0);
  });

  test('Missing or revoked background permission skips reads and writes', () async {
    allowed = false;
    expect(await run(), isTrue);
    expect(source.calls, isEmpty);
    expect(repo.saves, 0);
  });

  test('Source failure returns retry and does not erase cache', () async {
    expect(await run(), isTrue);
    source.failRead = true;
    expect(await run(), isFalse);
    expect((await repo.getDay(1, '2026-12-04'))!.count, 100);
  });

  test('Missed days and partial old day are refreshed', () async {
    attribution.periods..clear()..add((1, DateTime.utc(2026, 12, 1), null));
    await repo.save(DailySteps(userId: 1, date: '2026-12-01', count: 10,
      updatedAt: DateTime.utc(2026, 12, 1, 13), source: 'health_connect'));
    source.counts['2026-12-01'] = 300;
    expect(await run(), isTrue);
    expect((await repo.getDay(1, '2026-12-01'))!.count, 300);
    expect((await repo.getDay(1, '2026-12-02'))!.count, 100);
    expect((await repo.getDay(1, '2026-12-03'))!.count, 100);
    expect((await repo.getDay(1, '2026-12-04'))!.count, 100);
  });

  test('Unavailable historical data requests retry but saves today', () async {
    attribution.periods..clear()..add((1, DateTime.utc(2026, 12, 2), null));
    await repo.save(DailySteps(userId: 1, date: '2026-12-02', count: 10,
      updatedAt: DateTime.utc(2026, 12, 3), source: 'health_connect'));
    source.counts['2026-12-03'] = null;
    expect(await run(), isFalse);
    expect((await repo.getDay(1, '2026-12-04'))!.count, 100);
    expect(await repo.getDay(1, '2026-12-03'), isNull);
  });
}
