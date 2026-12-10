import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';

void main() {
  for (final status in StepSyncStatus.values) {
    test('Round trip preserves $status and acknowledgement', () {
      final created = DateTime.utc(2026, 12, 4, 9);
      final synced = DateTime.utc(2026, 12, 4, 10);
      final day = DailySteps(userId: 7, date: '2026-12-04', count: 250,
        source: 'health_connect', updatedAt: synced, createdAt: created,
        syncedAt: synced, syncedStepCount: 200, syncStatus: status);
      expect(DailySteps.fromMap(day.toMap()).toMap(), day.toMap());
      expect(day.toMap()['sync_status'], status.name.toUpperCase());
    });
  }

  test('Reads frozen legacy count from the database row', () {
    final day = DailySteps(userId: 7, date: '2026-12-04', count: 1250,
      source: 'health_connect', updatedAt: DateTime.utc(2026, 12, 4));
    final restored = DailySteps.fromMap({
      ...day.toMap(),
      'legacy_step_count': 1000,
    });
    expect(restored.legacyStepCount, 1000);
    expect(restored.count, 1250);
  });
  test('Timestamp is stored in UTC', () {
    final time = DateTime(2026, 12, 4, 13);
    final day = DailySteps(userId: 1, date: '2026-12-04', count: 0,
      updatedAt: time, source: 'health_connect');
    expect(day.toMap()['updated_at'], time.toUtc().toIso8601String());
  });
  test('Date keys preserve leap day and year boundary', () {
    expect(DailySteps.dateKey(DateTime(2024, 2, 29)), '2024-02-29');
    expect(DailySteps.dateKey(DateTime(2027, 1, 1)), '2027-01-01');
  });
}
