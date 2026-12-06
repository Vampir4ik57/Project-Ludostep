import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';
import 'package:mobile/features/step_tracking/services/step_sync_service.dart';

final now = DateTime.utc(2026, 12, 4, 12);
DailySteps day(int count, {int user = 1, String date = '2026-12-04'}) =>
    DailySteps(userId: user, date: date, count: count,
      updatedAt: now, source: 'health_connect');

class MemorySyncStore implements StepSyncStore {
  final rows = <DailySteps>[];
  final confirmations = <DailySteps, int>{};
  final failures = <DailySteps>[];
  bool changed = false;
  @override
  Future<List<DailySteps>> pending(int userId) async => rows
      .where((d) => d.userId == userId && !confirmations.containsKey(d)).toList();
  @override
  Future<bool> confirm(DailySteps sent, int count, DateTime at) async {
    if (changed) return false;
    confirmations[sent] = count;
    return true;
  }
  @override
  Future<void> fail(DailySteps sent) async { failures.add(sent); }
}

void main() {
  late MemorySyncStore store;
  late bool owner;
  late List<DailySteps> sent;
  late Future<StepSyncAck> Function(DailySteps) response;
  late StepSyncService service;

  setUp(() {
    store = MemorySyncStore();
    owner = true;
    sent = [];
    response = (d) async => StepSyncAck(d.date, d.count);
    service = StepSyncService(store, ownsSession: (_) async => owner,
      clock: () => now, send: (d) { sent.add(d); return response(d); });
  });

  test('sends absolute totals for all pending dates, once after success', () async {
    store.rows.addAll([day(0, date: '2026-12-03'), day(8500)]);
    expect(await service.sync(1), isTrue);
    expect(sent.map((d) => d.count), [0, 8500]);
    expect(await service.sync(1), isTrue);
    expect(sent.length, 2);
  });
  test('isolates accounts', () async {
    store.rows.addAll([day(100), day(500, user: 2)]);
    expect(await service.sync(1), isTrue);
    expect(sent.single.userId, 1);
  });
  test('no session means no requests', () async {
    store.rows.add(day(100)); owner = false;
    expect(await service.sync(1), isTrue);
    expect(sent, isEmpty);
  });
  test('network failure retains rows and retries later', () async {
    store.rows.addAll([day(100), day(200, date: '2026-12-03')]);
    response = (_) async => throw StateError('offline');
    expect(await service.sync(1), isFalse);
    expect(sent.length, 1);
    expect(store.confirmations, isEmpty);
    expect(store.failures.length, 1);
    response = (d) async => StepSyncAck(d.date, d.count);
    expect(await service.sync(1), isTrue);
    expect(store.confirmations.length, 2);
  });
  test('lost response after server commit can be retried without incrementing', () async {
    store.rows.add(day(800));
    var serverTotal = 0;
    var loseResponse = true;
    response = (d) async {
      if (d.count > serverTotal) serverTotal = d.count;
      if (loseResponse) throw StateError('response lost');
      return StepSyncAck(d.date, serverTotal);
    };
    expect(await service.sync(1), isFalse);
    expect(serverTotal, 800);
    expect(store.confirmations, isEmpty);
    loseResponse = false;
    expect(await service.sync(1), isTrue);
    expect(serverTotal, 800);
    expect(store.confirmations.values.single, 800);
  });
  test('401 stops batch and does not acknowledge', () async {
    store.rows.addAll([day(100), day(200, date: '2026-12-03')]);
    response = (_) async => throw const StepSyncException(statusCode: 401);
    expect(await service.sync(1), isFalse);
    expect(sent.length, 1);
    expect(store.confirmations, isEmpty);
  });
  test('bad row does not block later valid dates', () async {
    store.rows.addAll([day(100), day(200, date: '2026-12-03')]);
    response = (d) async {
      if (d.count == 100) throw const StepSyncException(stopBatch: false, statusCode: 400);
      return StepSyncAck(d.date, d.count);
    };
    expect(await service.sync(1), isFalse);
    expect(store.confirmations.values.single, 200);
  });
  test('server maximum is accepted without changing local reading', () async {
    final d = day(300); store.rows.add(d);
    response = (d) async => StepSyncAck(d.date, 900);
    expect(await service.sync(1), isTrue);
    expect(store.confirmations[d], 900);
    expect(d.count, 300);
  });
  test('wrong date and lower server total are not acknowledged', () async {
    store.rows.add(day(300));
    response = (_) async => const StepSyncAck('2026-12-03', 500);
    expect(await service.sync(1), isFalse);
    response = (d) async => StepSyncAck(d.date, 299);
    expect(await service.sync(1), isFalse);
    expect(store.confirmations, isEmpty);
    expect(store.failures.length, 2);
  });
  test('newer reading stays pending after delayed response', () async {
    store.rows.add(day(300)); store.changed = true;
    expect(await service.sync(1), isFalse);
    expect(store.confirmations, isEmpty);
  });
  test('account change during request prevents local acknowledgement', () async {
    store.rows.addAll([day(300), day(400, date: '2026-12-03')]);
    response = (d) async { owner = false; return StepSyncAck(d.date, d.count); };
    expect(await service.sync(1), isTrue);
    expect(store.confirmations, isEmpty);
    expect(sent.length, 1);
  });
  test('concurrent calls share one in-flight batch', () async {
    store.rows.add(day(300));
    final gate = Completer<StepSyncAck>();
    response = (_) => gate.future;
    final a = service.sync(1);
    final b = service.sync(1);
    expect(identical(a, b), isTrue);
    gate.complete(const StepSyncAck('2026-12-04', 300));
    expect(await a, isTrue);
    expect(await b, isTrue);
    expect(sent.length, 1);
  });
  test('foreground cadence: immediate, 15 minutes, resume, logout', () async {
    var time = now;
    var calls = 0;
    final c = StepSyncCoordinator((_) async { calls++; return true; }, clock: () => time);
    await c.tick(1);
    time = time.add(const Duration(minutes: 14));
    await c.tick(1); expect(calls, 1);
    time = time.add(const Duration(minutes: 1));
    await c.tick(1); expect(calls, 2);
    c.requestSoon(); await c.tick(1); expect(calls, 3);
    c.stop(); c.requestSoon(); await c.tick(1); expect(calls, 3);
  });
  test('foreground retries after five minutes, not every minute', () async {
    var time = now; var calls = 0;
    final c = StepSyncCoordinator((_) async { calls++; return false; }, clock: () => time);
    await c.tick(1);
    time = time.add(const Duration(minutes: 4));
    await c.tick(1); expect(calls, 1);
    time = time.add(const Duration(minutes: 1));
    await c.tick(1); expect(calls, 2);
  });
  test('offline skips requests; reconnect bypasses cadence once', () async {
    var calls = 0;
    final c = StepSyncCoordinator((_) async { calls++; return true; });
    c.networkChanged(false);
    await c.tick(1);
    expect(calls, 0);
    expect(c.networkChanged(true), isTrue);
    await c.tick(1);
    expect(calls, 1);
    expect(c.networkChanged(true), isFalse);
    await c.tick(1);
    expect(calls, 1);
    c.networkChanged(false);
    expect(c.networkChanged(true), isTrue);
    await c.tick(1);
    expect(calls, 2);
  });
  test('reconnect sends only pending rows, not already confirmed rows', () async {
    final store = MemorySyncStore()..rows.add(day(100));
    var sends = 0;
    final service = StepSyncService(store, ownsSession: (_) async => true,
      send: (row) async { sends++; return StepSyncAck(row.date, row.count); });
    final c = StepSyncCoordinator(service.sync);
    await c.tick(1);
    expect(sends, 1);
    c.networkChanged(false);
    c.networkChanged(true);
    await c.tick(1);
    expect(sends, 1);
    store.rows.add(day(200));
    c.networkChanged(false);
    c.networkChanged(true);
    await c.tick(1);
    expect(sends, 2);
  });
  test('reconnect during an in-flight attempt is not lost', () async {
    final gate = Completer<bool>();
    var calls = 0;
    final c = StepSyncCoordinator((_) async {
      calls++;
      return calls == 1 ? await gate.future : true;
    });
    final first = c.tick(1);
    c.networkChanged(false);
    c.networkChanged(true);
    await c.tick(1);
    expect(calls, 1);
    gate.complete(false);
    await first;
    await c.tick(1);
    expect(calls, 2);
  });
  test('explicit wheel refresh waits for current sync and then runs immediately', () async {
    final gate = Completer<bool>();
    var calls = 0;
    final c = StepSyncCoordinator((_) async {
      calls++;
      return calls == 1 ? await gate.future : true;
    });
    final first = c.tick(1);
    c.requestSoon();
    final wheel = c.finishRequested(1);
    gate.complete(true);
    await first;
    await wheel;
    expect(calls, 2);
  });
  test('stopped coordinator ignores network recovery', () async {
    var calls = 0;
    final c = StepSyncCoordinator((_) async { calls++; return true; });
    c.networkChanged(false);
    c.stop();
    expect(c.networkChanged(true), isFalse);
    await c.tick(1);
    expect(calls, 0);
  });

}
