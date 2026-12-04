import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as timezone_data;
import 'package:timezone/timezone.dart' as tz;

import 'goals_reminder_settings.dart';

/// Планирует локальные еженедельные напоминания о прогулке.
/// Используется неточный режим Android: отдельное разрешение на exact alarms
/// пользователю выдавать не требуется, время может отличаться на несколько минут.
class WalkReminderNotificationService {
  WalkReminderNotificationService._();

  static final WalkReminderNotificationService instance =
      WalkReminderNotificationService._();

  static const int _notificationIdBase = 7100;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _isInitialized = false;

  Future<void> _ensureInitialized() async {
    if (_isInitialized) return;

    timezone_data.initializeTimeZones();
    final timezoneInfo = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(timezoneInfo.identifier));

    const initializationSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );

    await _plugin.initialize(settings: initializationSettings);
    _isInitialized = true;
  }

  /// Запрашивает разрешение только в момент, когда пользователь сохраняет
  /// включённое напоминание.
  Future<bool> requestPermission() async {
    await _ensureInitialized();

    if (Platform.isAndroid) {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      return await android?.requestNotificationsPermission() ?? false;
    }

    if (Platform.isIOS) {
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      return await ios?.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    }

    return true;
  }

  Future<void> cancelAll() async {
    await _ensureInitialized();
    await _cancelAllWalkReminders();
  }

  Future<void> apply(GoalsReminderSettings settings) async {
    await _ensureInitialized();
    await _cancelAllWalkReminders();

    if (!settings.reminderEnabled) return;
    if (settings.reminderWeekdays.isEmpty) {
      throw StateError('Для напоминания нужно выбрать хотя бы один день.');
    }

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'ludostep_walk_reminders',
        'Напоминания о прогулке',
        channelDescription: 'Напоминания о ежедневной прогулке по расписанию',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      ),
      iOS: DarwinNotificationDetails(),
    );

    for (final weekday in settings.reminderWeekdays) {
      final scheduledDate = _nextWeekdayOccurrence(
        weekday: weekday,
        hour: settings.reminderHour,
        minute: settings.reminderMinute,
      );

      await _plugin.zonedSchedule(
        id: _notificationIdBase + weekday,
        title: 'Время прогуляться!',
        body: 'Небольшая прогулка приблизит тебя к дневной цели.',
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        payload: 'ludostep_walk_reminder',
      );
    }
  }

  Future<void> _cancelAllWalkReminders() async {
    for (var weekday = DateTime.monday; weekday <= DateTime.sunday; weekday++) {
      await _plugin.cancel(id: _notificationIdBase + weekday);
    }
  }

  tz.TZDateTime _nextWeekdayOccurrence({
    required int weekday,
    required int hour,
    required int minute,
  }) {
    final now = tz.TZDateTime.now(tz.local);
    var candidate = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );

    while (candidate.weekday != weekday || !candidate.isAfter(now)) {
      candidate = candidate.add(const Duration(days: 1));
    }

    return candidate;
  }
}
