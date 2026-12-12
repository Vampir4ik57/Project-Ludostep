import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/time/game_clock.dart';

/// Хранит цель, которая действует в текущем игровом дне, отдельно от выбранной
/// пользователем настройки. Новая настройка начинает действовать со следующего
/// игрового дня. Дата определяется по часовому поясу, полученному
/// от backend, и не зависит от настроек часового пояса телефона.
class DailyGoalScheduleSnapshot {
  const DailyGoalScheduleSnapshot({
    required this.activeGoal,
    required this.dateKey,
    required this.pendingGoal,
    required this.appliesOn,
  });

  final int activeGoal;
  final String dateKey;
  final int? pendingGoal;
  final String? appliesOn;

  bool get hasPendingChange => pendingGoal != null && appliesOn != null;
}

class DailyGoalScheduleStore {
  DailyGoalScheduleStore._();

  static final DailyGoalScheduleStore instance = DailyGoalScheduleStore._();
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  String _keyForUser(int userId) => 'ludostep.preferences.daily_goal_schedule.$userId';

  /// Возвращает цель, которая действует сегодня, и применяет ожидаемую цель,
  /// если наступила дата её вступления в силу.
  Future<DailyGoalScheduleSnapshot> loadForToday({
    required int userId,
    required int configuredGoal,
  }) async {
    _validateGoal(configuredGoal);
    await GameClock.initialize();

    final today = GameClock.todayDate();
    final todayKey = _dateKey(today);
    var state = await _read(userId);

    if (state == null) {
      // На первом запуске после обновления сохраняем старую настройку как
      // действующую на сегодня. Если пользователь меняет её из профиля,
      // scheduleGoalChange() заранее создаёт этот снимок до сохранения нового значения.
      state = _DailyGoalScheduleState(
        activeGoal: configuredGoal,
        activeDate: today,
        goalsByDate: <String, int>{todayKey: configuredGoal},
      );
    } else {
      state = _rollForward(
        state,
        today: today,
        configuredGoal: configuredGoal,
      );

      // Защита для настройки, сохранённой старой версией приложения или другим
      // экраном: не меняем текущую цель, а планируем новую на завтра.
      if (_isSameDate(state.activeDate, today) &&
          configuredGoal != state.activeGoal) {
        state.pendingGoal = configuredGoal;
        state.pendingDate = GameClock.shiftCalendarDate(today, 1);
      } else if (_isSameDate(state.activeDate, today) &&
          configuredGoal == state.activeGoal &&
          state.pendingGoal != null) {
        // Пользователь вернул настройку к текущей активной цели.
        state.pendingGoal = null;
        state.pendingDate = null;
      }
    }

    state.goalsByDate[todayKey] = state.activeGoal;
    _pruneHistory(state, today);
    await _write(userId, state);

    return DailyGoalScheduleSnapshot(
      activeGoal: state.activeGoal,
      dateKey: todayKey,
      pendingGoal: state.pendingGoal,
      appliesOn: state.pendingDate == null ? null : _dateKey(state.pendingDate!),
    );
  }

  /// Записывает изменение настройки как ожидающее до следующего дня.
  /// previousGoal — значение настройки до сохранения формы профиля.
  Future<void> scheduleGoalChange({
    required int userId,
    required int previousGoal,
    required int newGoal,
  }) async {
    _validateGoal(previousGoal);
    _validateGoal(newGoal);
    await GameClock.initialize();

    final today = GameClock.todayDate();
    final todayKey = _dateKey(today);
    var state = await _read(userId);

    if (state == null) {
      // Создаём снимок со старой целью, чтобы изменение в первый день после
      // установки этой версии приложения также не применилось немедленно.
      state = _DailyGoalScheduleState(
        activeGoal: previousGoal,
        activeDate: today,
        goalsByDate: <String, int>{todayKey: previousGoal},
      );
    } else {
      state = _rollForward(
        state,
        today: today,
        configuredGoal: previousGoal,
      );
    }

    state.goalsByDate[todayKey] = state.activeGoal;

    if (newGoal == state.activeGoal) {
      // Повторное изменение настройки на текущую цель отменяет ожидание.
      state.pendingGoal = null;
      state.pendingDate = null;
    } else {
      // Повторное изменение в тот же день заменяет ожидаемое значение, но
      // никогда не меняет цель текущего дня.
      state.pendingGoal = newGoal;
      state.pendingDate = GameClock.shiftCalendarDate(today, 1);
    }

    _pruneHistory(state, today);
    await _write(userId, state);
  }

  Future<_DailyGoalScheduleState?> _read(int userId) async {
    final raw = await _storage.read(key: _keyForUser(userId));
    if (raw == null || raw.isEmpty) return null;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;

      final activeGoal = decoded['activeGoal'];
      final activeDateRaw = decoded['activeDate'];
      final pendingGoalRaw = decoded['pendingGoal'];
      final pendingDateRaw = decoded['pendingDate'];
      final rawHistory = decoded['goalsByDate'];

      if (activeGoal is! num || activeDateRaw is! String) return null;
      final parsedActiveGoal = activeGoal.toInt();
      _validateGoal(parsedActiveGoal);
      final activeDate = _parseDate(activeDateRaw);
      if (activeDate == null) return null;

      int? pendingGoal;
      DateTime? pendingDate;
      if (pendingGoalRaw is num && pendingDateRaw is String) {
        final parsedPendingGoal = pendingGoalRaw.toInt();
        _validateGoal(parsedPendingGoal);
        pendingGoal = parsedPendingGoal;
        pendingDate = _parseDate(pendingDateRaw);
        if (pendingDate == null) {
          pendingGoal = null;
        }
      }

      final history = <String, int>{};
      if (rawHistory is Map) {
        for (final entry in rawHistory.entries) {
          if (entry.key is String && entry.value is num) {
            final goal = (entry.value as num).toInt();
            if (_isValidGoal(goal) && _parseDate(entry.key as String) != null) {
              history[entry.key as String] = goal;
            }
          }
        }
      }

      return _DailyGoalScheduleState(
        activeGoal: parsedActiveGoal,
        activeDate: activeDate,
        pendingGoal: pendingGoal,
        pendingDate: pendingDate,
        goalsByDate: history,
      );
    } catch (_) {
      // Повреждённая запись не должна блокировать главную страницу или профиль.
      return null;
    }
  }

  _DailyGoalScheduleState _rollForward(
    _DailyGoalScheduleState state, {
    required DateTime today,
    required int configuredGoal,
  }) {
    if (state.activeDate.isAfter(today)) {
      // Older versions used the phone's local date. If that date was ahead
      // of the game calendar, rebase the active snapshot to today and keep a
      // pending change for the next game day rather than applying it early.
      state.activeDate = today;
      if (state.pendingGoal != null) {
        state.pendingDate = GameClock.shiftCalendarDate(today, 1);
      }
    }

    if (today.isAfter(state.activeDate)) {
      final pendingDate = state.pendingDate;
      if (state.pendingGoal != null &&
          pendingDate != null &&
          !pendingDate.isAfter(today)) {
        state.activeGoal = state.pendingGoal!;
      } else if (state.pendingGoal == null) {
        // Если настройка была обновлена без явного расписания (например,
        // старой версией приложения), применяем её на новом дне.
        state.activeGoal = configuredGoal;
      }

      state.activeDate = today;
      if (pendingDate == null || !pendingDate.isAfter(today)) {
        state.pendingGoal = null;
        state.pendingDate = null;
      }
    }

    return state;
  }

  Future<void> _write(int userId, _DailyGoalScheduleState state) async {
    await _storage.write(
      key: _keyForUser(userId),
      value: jsonEncode(<String, dynamic>{
        'activeGoal': state.activeGoal,
        'activeDate': _dateKey(state.activeDate),
        'pendingGoal': state.pendingGoal,
        'pendingDate': state.pendingDate == null
            ? null
            : _dateKey(state.pendingDate!),
        'goalsByDate': state.goalsByDate,
      }),
    );
  }

  void _pruneHistory(_DailyGoalScheduleState state, DateTime today) {
    final cutoff = today.subtract(const Duration(days: 60));
    state.goalsByDate.removeWhere((key, _) {
      final date = _parseDate(key);
      return date == null || date.isBefore(cutoff);
    });
  }

  static void _validateGoal(int goal) {
    if (!_isValidGoal(goal)) {
      throw ArgumentError.value(goal, 'goal', 'Некорректная дневная цель');
    }
  }

  static bool _isValidGoal(int goal) =>
      goal >= 5000 && goal <= 15000 && goal % 500 == 0;

  static String _dateKey(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  static DateTime? _parseDate(String value) {
    try {
      final parsed = DateTime.parse(value);
      return DateTime.utc(parsed.year, parsed.month, parsed.day);
    } catch (_) {
      return null;
    }
  }

  static bool _isSameDate(DateTime first, DateTime second) =>
      first.year == second.year &&
      first.month == second.month &&
      first.day == second.day;
}

class _DailyGoalScheduleState {
  _DailyGoalScheduleState({
    required this.activeGoal,
    required this.activeDate,
    required this.goalsByDate,
    this.pendingGoal,
    this.pendingDate,
  });

  int activeGoal;
  DateTime activeDate;
  int? pendingGoal;
  DateTime? pendingDate;
  final Map<String, int> goalsByDate;
}
