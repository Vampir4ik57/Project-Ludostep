import '../models/daily_steps.dart';
import '../repositories/step_repository.dart';
import '../sources/step_source.dart';

class StepTrackingService {
  StepTrackingService(this.source, this.repository);
  final StepSource source;
  final StepRepository repository;

  Future<DailySteps?> cachedToday(int userId, DateTime now) =>
      repository.getDay(userId, DailySteps.dateKey(now));

  Future<void> _checkAccess() async {
    if (!await source.isAvailable()) {
      throw StateError('Health Connect недоступен');
    }
    if (!await source.hasPermission()) {
      throw StateError('Нет доступа к данным шагов');
    }
  }

  Future<DailySteps?> _readDay(int userId, DateTime start, DateTime end) async {
    final readStartedAt = DateTime.now();
    final count = await source.readSteps(start, end);
    if (count == null || count < 0) return null;
    return repository.save(DailySteps(userId: userId,
      date: DailySteps.dateKey(start), count: count,
      updatedAt: readStartedAt, source: source.id));
  }

  Future<DailySteps> refreshToday(int userId, DateTime now) async {
    await _checkAccess();
    final start = DateTime(now.year, now.month, now.day);
    final day = await _readDay(userId, start, now);
    if (day == null) throw StateError('Нет доступных данных о шагах');
    return day;
  }

  /// Re-read the last known day and missed days, within a bounded history.
  /// Do not import data before the user's first recorded day on this device.
  Future<bool> restorePreviousDays(int userId, DateTime now) async {
    final today = DateTime(now.year, now.month, now.day);
    final previous = await repository.firstDayBefore(userId, DailySteps.dateKey(today));
    if (previous == null) return true;
    await _checkAccess();
    final date = DateTime.parse(previous.date);
    final limit = DateTime(today.year, today.month, today.day - 29);
    var day = date.isBefore(limit) ? limit : date;
    var complete = true;
    while (day.isBefore(today)) {
      final next = DateTime(day.year, day.month, day.day + 1);
      final cached = await repository.getDay(userId, DailySteps.dateKey(day));
      if (cached == null || cached.updatedAt.isBefore(next) || next == today) {
        if (await _readDay(userId, day, next) == null) complete = false;
      }
      day = next;
    }
    return complete;
  }
}
