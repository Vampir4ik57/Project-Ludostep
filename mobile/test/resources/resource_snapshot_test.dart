import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/resources/models/resource_snapshot.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';

void main() {
  const date = '2026-12-05', next = '2026-12-06';
  DailySteps day(int steps, {String date = '2026-12-05', bool synced = false}) => DailySteps(
    userId: 7, date: date, count: steps, updatedAt: DateTime.utc(2026, 12, 6),
    source: 'health_connect', syncStatus: synced ? StepSyncStatus.synced : StepSyncStatus.pending,
    syncedStepCount: synced ? steps : null,
  );
  ResourceSnapshot snapshot({int balance = 1000, int rate = 100,
    Map<String, ResourceDay> days = const {}}) => ResourceSnapshot(balance: balance,
      earnTotal: balance, spentTotal: 0, stepsPerResource: rate, version: 1, days: days);
  ResourceDay credited(int steps, int amount, {int rate = 100}) => ResourceDay(
    stepDate: date, stepCount: steps, exchangeRate: rate,
    multiplierHundredths: 100, creditedResource: amount);

  test('round down only after multiplication, independent of sync frequency', () {
    expect(ResourceSnapshot.calculate(99, 100), 0);
    expect(ResourceSnapshot.calculate(8550, 100, multiplierHundredths: 150), 128);
    expect(ResourceSnapshot.calculate(50, 100, multiplierHundredths: 200), 1);
    expect(ResourceSnapshot.calculate(500, 100), 5);
  });
  test('local preview stays identical when server confirms it', () {
    expect(snapshot().displayBalance([day(5000)]), 1050);
    final after = snapshot(balance: 1050, days: {date: credited(5000, 50)});
    expect(after.displayBalance([day(5000, synced: true)]), 1050);
    expect(after.displayBalance([day(7000)]), 1070);
  });
  test('ACK from another isolate does not erase pending preview for old balance', () {
    expect(snapshot().displayBalance([day(5000, synced: true)]), 1050);
  });
  test('a server credit not acknowledged locally is never counted twice', () {
    final server = snapshot(balance: 1050, days: {date: credited(5000, 50)});
    expect(server.displayBalance([day(5000)]), 1050);
    expect(server.displayBalance([day(4000)]), 1050);
  });
  test('spent balance is not used as the basis for daily earnings', () {
    final server = snapshot(balance: 10, days: {date: credited(5000, 50)});
    expect(server.displayBalance([day(6000)]), 20);
  });
  test('remainders do not carry over between days', () {
    expect(snapshot().displayBalance([day(99), day(99, date: next)]), 1000);
    expect(snapshot().displayBalance([day(150), day(150, date: next)]), 1002);
  });
  test('existing day uses its fixed rate; new day uses current rate', () {
    final server = snapshot(rate: 200, days: {date: credited(100, 1)});
    expect(server.displayBalance([day(300), day(300, date: next)]), 1003);
  });
  test('old acknowledged day without an accrual is not silently backfilled', () {
    final server = snapshot(days: {date: const ResourceDay(stepDate: date, stepCount: 5000)});
    expect(server.displayBalance([day(5000, synced: true)]), 1000);
    expect(server.displayBalance([day(5100)]), 1051);
  });
  test('snapshot JSON round trip and invalid snapshot rejection', () {
    final original = snapshot(days: {date: credited(5000, 50)});
    expect(ResourceSnapshot.fromJson(original.toJson()).toJson(), original.toJson());
    expect(() => ResourceSnapshot.fromJson({...original.toJson(), 'stepsPerResource': 0}),
      throwsFormatException);
    expect(() => ResourceSnapshot.fromJson({...original.toJson(), 'days': [
      credited(5000, 50).toJson(), credited(5000, 50).toJson(),
    ]}), throwsFormatException);
  });
  test('scheduled multiplier applies on a new offline day without a server step row', () {
    final server = ResourceSnapshot.fromJson({...snapshot().toJson(), 'multipliers': [
      {'stepDate': date, 'multiplierHundredths': 150},
      {'stepDate': next, 'multiplierHundredths': 200},
    ]});
    expect(server.displayBalance([day(8550), day(50, date: next)]), 1129);
    expect(ResourceSnapshot.fromJson(server.toJson()).multipliers, server.multipliers);
  });
  test('credited multiplied resource is not counted twice', () {
    final server = ResourceSnapshot(balance: 128, earnTotal: 128, spentTotal: 0,
      stepsPerResource: 100, version: 2, multipliers: {date: 150}, days: {
        date: const ResourceDay(stepDate: date, stepCount: 8550, exchangeRate: 100,
          multiplierHundredths: 150, creditedResource: 128),
      });
    expect(server.displayBalance([day(8550)]), 128);
    expect(server.displayBalance([day(8600)]), 129);
  });
  test('legacy cached snapshots without multipliers remain readable', () {
    final legacy = snapshot().toJson()..remove('multipliers');
    expect(ResourceSnapshot.fromJson(legacy).multipliers, isEmpty);
    expect(() => ResourceSnapshot.fromJson({...legacy, 'multipliers': [
      {'stepDate': date, 'multiplierHundredths': 999},
    ]}), throwsFormatException);
  });

}
