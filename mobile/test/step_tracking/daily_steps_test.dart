import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';

void main() {
  test('New records have no server acknowledgement', () {
    final day = DailySteps(userId: 1, date: '2026-12-04', count: 100,
      updatedAt: DateTime.utc(2026, 12, 4), source: 'health_connect');
    final restored = DailySteps.fromMap(day.toMap());
    expect(restored.syncStatus, StepSyncStatus.pending);
    expect(restored.syncedAt, isNull);
    expect(restored.syncedStepCount, isNull);
    expect(restored.count, 100);
    expect(restored.createdAt, day.updatedAt);
  });
  test('Date keys use local calendar components', () {
    expect(DailySteps.dateKey(DateTime(2026, 1, 2)), '2026-01-02');
  });
}
