import '../../../core/time/game_clock.dart';
import '../models/daily_steps.dart';
import '../repositories/step_repository.dart';
import '../repositories/step_attribution_repository.dart';
import '../sources/step_source.dart';

class StepTrackingService {
  StepTrackingService(this.source, this.repository, {StepAttribution? attribution})
      : attribution = attribution ?? StepAttributionRepository.instance;
  final StepSource source;
  final StepRepository repository;
  final StepAttribution attribution;

  /// Converts any DateTime implementation (including TZDateTime) to a native
  /// UTC DateTime while preserving the exact instant and microseconds.
  static DateTime _asUtcInstant(DateTime value) =>
      DateTime.fromMicrosecondsSinceEpoch(value.microsecondsSinceEpoch, isUtc: true);

  Future<DailySteps?> cachedToday(int userId, DateTime now) async {
    await GameClock.initialize();
    return repository.getDay(userId, GameClock.dateKeyAt(now));
  }

  Future<void> _checkAccess() async {
    if (!await source.isAvailable()) {
      throw StateError('Health Connect недоступен');
    }
    if (!await source.hasPermission()) {
      throw StateError('Нет доступа к данным шагов');
    }
  }

  Future<DailySteps?> _readDay(int userId, DateTime start, DateTime end,
      {bool createEmpty = false}) async {
    final date = DailySteps.dateKey(start);
    final readStartedAt = DateTime.now();
    final windows = await attribution.intervals(userId, start, end);
    final cached = await repository.getDay(userId, date);
    if (windows.isEmpty && !createEmpty) return cached;
    // getDay() already reads the complete row, including the frozen legacy
    // count. Reuse it instead of issuing a second SELECT against the same
    // table: another engine (WorkManager) may begin a write between those
    // reads. Keep the fallback for in-memory repositories used by tests.
    var count = cached?.legacyStepCount ??
        (cached == null ? 0 : await attribution.legacyCount(userId, date));
    for (final (from, to) in windows) {
      // Do not leak TZDateTime objects across the StepSource boundary.
      // Some plugins and test doubles compare native DateTime values, while
      // TZDateTime has its own equality semantics. Keep both bounds native UTC.
      final steps = await source.readSteps(_asUtcInstant(from), _asUtcInstant(to));
      if (steps == null || steps < 0) return null;
      count += steps;
    }
    // A logout can close an interval while Health Connect is reading it.
    // Discard the result if the attributed time windows changed.
    final scope = StepReadScope(start, end, windows);
    if (!scope.matches(await attribution.intervals(userId, start, end))) {
      return null;
    }
    // Do not decrease an already credited total (server uses GREATEST).
    if (cached != null && cached.realCount > count) count = cached.realCount;
    return repository.save(DailySteps(userId: userId, date: date, count: count,
      updatedAt: readStartedAt.toUtc(), source: source.id), scope: scope);
  }

  Future<DailySteps> refreshToday(int userId, DateTime now) async {
    await GameClock.initialize();
    await _checkAccess();
    final gameNow = GameClock.at(now);
    final start = GameClock.startOfDayAt(now);
    final day = await _readDay(userId, start, gameNow, createEmpty: true);
    if (day == null) throw StateError('Нет доступных данных о шагах');
    return day;
  }

  /// Read only owned intervals, including missed days before the first saved
  /// daily total. Old pre-migration days are left untouched.
  Future<bool> restorePreviousDays(int userId, DateTime now) async {
    await GameClock.initialize();
    final today = GameClock.startOfDayAt(now);
    final limit = GameClock.dayBoundaryOffset(today, -29);
    final windows = await attribution.intervals(userId, limit, today);
    if (windows.isEmpty) return true;
    await _checkAccess();
    var complete = true;
    var day = GameClock.startOfDayAt(windows.first.$1);
    while (day.isBefore(today)) {
      final next = GameClock.nextDayBoundary(day);
      if (windows.any((w) => w.$1.isBefore(next) && w.$2.isAfter(day))) {
        if (await _readDay(userId, day, next) == null) complete = false;
      }
      day = next;
    }
    return complete;
  }
}
