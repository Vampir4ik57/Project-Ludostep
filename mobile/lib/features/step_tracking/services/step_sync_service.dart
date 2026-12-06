import '../models/daily_steps.dart';

abstract interface class StepSyncStore {
  Future<List<DailySteps>> pending(int userId);
  Future<bool> confirm(DailySteps sent, int serverCount, DateTime at);
  Future<void> fail(DailySteps sent);
}

class StepSyncAck {
  const StepSyncAck(this.date, this.count);
  final String date;
  final int count;
}

class StepSyncException implements Exception {
  const StepSyncException({this.stopBatch = true, this.statusCode});
  final bool stopBatch;
  final int? statusCode;
}

/// Send absolute daily totals, never increments. A row is acknowledged only
/// after a valid response, and only if the local snapshot is still current.
class StepSyncService {
  StepSyncService(this.store, {required this.send, required this.ownsSession,
    DateTime Function()? clock, this.onConfirmed, this.onFailure})
      : clock = clock ?? DateTime.now;

  final StepSyncStore store;
  final Future<StepSyncAck> Function(DailySteps) send;
  final Future<bool> Function(int) ownsSession;
  final DateTime Function() clock;
  final void Function()? onConfirmed;
  final void Function(Object)? onFailure;
  final Map<int, Future<bool>> _running = {};

  Future<bool> sync(int userId) => _running.putIfAbsent(userId, () async {
    try {
      return await _sync(userId);
    } finally {
      _running.remove(userId);
    }
  });

  Future<bool> _sync(int userId) async {
    if (userId <= 0 || !await ownsSession(userId)) return true;
    var complete = true;
    for (final day in await store.pending(userId)) {
      if (!await ownsSession(userId)) return true;
      if (day.userId != userId) {
        complete = false;
        continue;
      }
      try {
        final ack = await send(day);
        if (!await ownsSession(userId)) return true;
        if (ack.date != day.date || ack.count < day.count || ack.count < 0) {
          throw const StepSyncException(stopBatch: false);
        }
        if (!await store.confirm(day, ack.count, clock().toUtc())) {
          complete = false;
        } else {
          onConfirmed?.call();
        }
      } catch (error) {
        if (!await ownsSession(userId)) return true;
        await store.fail(day);
        onFailure?.call(error);
        complete = false;
        if (error is! StepSyncException || error.stopBatch) break;
      }
    }
    return complete;
  }
}

/// In-memory foreground cadence. Opening/resuming the screen requests an
/// immediate attempt; failures are retried without increasing Health Connect reads.
class StepSyncCoordinator {
  StepSyncCoordinator(this.run, {DateTime Function()? clock})
      : clock = clock ?? DateTime.now;
  static const interval = Duration(minutes: 15);
  static const retryInterval = Duration(minutes: 5);
  final Future<bool> Function(int) run;
  final DateTime Function() clock;
  DateTime? _next;
  int? _userId;
  Future<void>? _running;
  bool _stopped = false;
  bool? _online;
  int _requestVersion = 0;

  void requestSoon() {
    _next = null;
    _requestVersion++;
  }

  /// Only an offline -> online transition bypasses the normal cadence.
  bool networkChanged(bool online) {
    if (_stopped) return false;
    final restored = _online == false && online;
    _online = online;
    if (restored) requestSoon();
    return restored;
  }
  void stop() { _stopped = true; }

  Future<void> tick(int userId) async {
    if (_stopped || userId <= 0 || _online == false) return;
    if (_running != null) return;
    if (_userId != userId) { _userId = userId; _next = null; }
    if (_next != null && clock().isBefore(_next!)) return;
    final task = _attempt(userId);
    _running = task;
    try { await task; } finally { _running = null; }
  }

  /// A deliberate UI refresh waits for any current batch and immediately
  /// handles a request made during that batch, without changing regular tick.
  Future<void> finishRequested(int userId) async {
    final running = _running;
    if (running != null) await running;
    await tick(userId);
  }

  Future<void> _attempt(int userId) async {
    final version = _requestVersion;
    var ok = false;
    try { ok = await run(userId); } catch (_) { /* Retry later. */ }
    // Do not lose a resume/reconnect that happened during the request.
    if (version == _requestVersion) {
      _next = clock().add(ok ? interval : retryInterval);
    }
  }
}
