import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Preferences for the notification categories shown in the profile.
/// Values are stored separately for each signed-in account on this device.
class NotificationPreferences {
  const NotificationPreferences({
    this.dailyActivity = true,
    this.streakRewards = true,
    this.gameEvents = true,
    this.appNews = false,
  });

  final bool dailyActivity;
  final bool streakRewards;
  final bool gameEvents;
  final bool appNews;

  NotificationPreferences copyWith({
    bool? dailyActivity,
    bool? streakRewards,
    bool? gameEvents,
    bool? appNews,
  }) {
    return NotificationPreferences(
      dailyActivity: dailyActivity ?? this.dailyActivity,
      streakRewards: streakRewards ?? this.streakRewards,
      gameEvents: gameEvents ?? this.gameEvents,
      appNews: appNews ?? this.appNews,
    );
  }

  factory NotificationPreferences.fromJson(Map<String, dynamic> json) {
    return NotificationPreferences(
      dailyActivity: json['dailyActivity'] as bool? ?? true,
      streakRewards: json['streakRewards'] as bool? ?? true,
      gameEvents: json['gameEvents'] as bool? ?? true,
      appNews: json['appNews'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'dailyActivity': dailyActivity,
        'streakRewards': streakRewards,
        'gameEvents': gameEvents,
        'appNews': appNews,
      };

  bool hasSameValuesAs(NotificationPreferences other) {
    return dailyActivity == other.dailyActivity &&
        streakRewards == other.streakRewards &&
        gameEvents == other.gameEvents &&
        appNews == other.appNews;
  }
}

class NotificationPreferencesStore {
  NotificationPreferencesStore._();

  static final NotificationPreferencesStore instance =
      NotificationPreferencesStore._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  String _keyForUser(int userId) => 'ludostep.preferences.notifications.$userId';

  Future<NotificationPreferences> load(int userId) async {
    final raw = await _storage.read(key: _keyForUser(userId));
    if (raw == null || raw.isEmpty) {
      return const NotificationPreferences();
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return NotificationPreferences.fromJson(decoded);
      }
    } catch (_) {
      // A damaged preference value must not prevent the profile from opening.
    }

    return const NotificationPreferences();
  }

  Future<void> save(int userId, NotificationPreferences preferences) async {
    await _storage.write(
      key: _keyForUser(userId),
      value: jsonEncode(preferences.toJson()),
    );
  }
}
