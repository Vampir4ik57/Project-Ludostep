import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Локальные настройки дневной активности и напоминаний конкретного аккаунта.
/// Позже эти же поля можно синхронизировать с backend без изменения UI.
class GoalsReminderSettings {
  const GoalsReminderSettings({
    this.dailyStepGoal = 10000,
    this.reminderEnabled = false,
    this.reminderHour = 19,
    this.reminderMinute = 0,
    this.reminderWeekdays = const [1, 2, 3, 4, 5],
  });

  static const int minDailyStepGoal = 5000;
  static const int maxDailyStepGoal = 15000;
  static const int dailyStepGoalStep = 500;

  final int dailyStepGoal;
  final bool reminderEnabled;
  final int reminderHour;
  final int reminderMinute;
  final List<int> reminderWeekdays;

  factory GoalsReminderSettings.fromJson(Map<String, dynamic> json) {
    final rawWeekdays = json['reminderWeekdays'];
    final List<int> weekdays;
    if (rawWeekdays is List) {
      weekdays = rawWeekdays
          .whereType<num>()
          .map((value) => value.toInt())
          .where((day) => day >= DateTime.monday && day <= DateTime.sunday)
          .toSet()
          .toList();
      weekdays.sort();
    } else {
      weekdays = <int>[1, 2, 3, 4, 5];
    }

    final goal = (json['dailyStepGoal'] as num?)?.toInt() ?? 10000;
    final hour = (json['reminderHour'] as num?)?.toInt() ?? 19;
    final minute = (json['reminderMinute'] as num?)?.toInt() ?? 0;

    return GoalsReminderSettings(
      dailyStepGoal: goal.clamp(minDailyStepGoal, maxDailyStepGoal).toInt(),
      reminderEnabled: json['reminderEnabled'] as bool? ?? false,
      reminderHour: hour.clamp(0, 23).toInt(),
      reminderMinute: minute.clamp(0, 59).toInt(),
      reminderWeekdays: weekdays,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'dailyStepGoal': dailyStepGoal,
        'reminderEnabled': reminderEnabled,
        'reminderHour': reminderHour,
        'reminderMinute': reminderMinute,
        'reminderWeekdays': reminderWeekdays,
      };

  bool hasSameValuesAs(GoalsReminderSettings other) {
    if (dailyStepGoal != other.dailyStepGoal ||
        reminderEnabled != other.reminderEnabled ||
        reminderHour != other.reminderHour ||
        reminderMinute != other.reminderMinute ||
        reminderWeekdays.length != other.reminderWeekdays.length) {
      return false;
    }

    final currentDays = reminderWeekdays.toSet();
    return currentDays.containsAll(other.reminderWeekdays) &&
        other.reminderWeekdays.every(currentDays.contains);
  }
}

class GoalsReminderSettingsStore {
  GoalsReminderSettingsStore._();

  static final GoalsReminderSettingsStore instance =
      GoalsReminderSettingsStore._();

  static final FlutterSecureStorage _storage = FlutterSecureStorage();

  String _keyForUser(int userId) => 'ludostep.preferences.goals_reminders.$userId';

  Future<GoalsReminderSettings> load(int userId) async {
    final raw = await _storage.read(key: _keyForUser(userId));
    if (raw == null || raw.isEmpty) {
      return const GoalsReminderSettings();
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return GoalsReminderSettings.fromJson(decoded);
      }
    } catch (_) {
      // Повреждённые локальные настройки не должны блокировать профиль.
    }

    return const GoalsReminderSettings();
  }

  Future<void> save(int userId, GoalsReminderSettings settings) async {
    await _storage.write(
      key: _keyForUser(userId),
      value: jsonEncode(settings.toJson()),
    );
  }
}
