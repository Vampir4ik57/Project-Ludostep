import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Preferences that change the app interface on this device.
/// Values are stored separately for each authenticated account.
class AppSettingsPreferences {
  const AppSettingsPreferences({
    this.languageCode = 'ru',
    this.distanceUnit = 'km',
    this.themeMode = 'dark',
  });

  final String languageCode;
  final String distanceUnit;
  final String themeMode;

  String get distanceUnitLabel => distanceUnit == 'mi' ? 'ми' : 'км';
  String get distanceUnitTitle => distanceUnit == 'mi' ? 'Мили' : 'Километры';

  AppSettingsPreferences copyWith({
    String? languageCode,
    String? distanceUnit,
    String? themeMode,
  }) {
    return AppSettingsPreferences(
      languageCode: languageCode ?? this.languageCode,
      distanceUnit: distanceUnit ?? this.distanceUnit,
      themeMode: themeMode ?? this.themeMode,
    );
  }

  factory AppSettingsPreferences.fromJson(Map<String, dynamic> json) {
    final unit = json['distanceUnit'] as String?;
    return AppSettingsPreferences(
      // На текущем этапе поддерживаются только русский язык и тёмная тема.
      languageCode: 'ru',
      distanceUnit: unit == 'mi' ? 'mi' : 'km',
      themeMode: 'dark',
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'languageCode': languageCode,
        'distanceUnit': distanceUnit,
        'themeMode': themeMode,
      };

  bool hasSameValuesAs(AppSettingsPreferences other) {
    return languageCode == other.languageCode &&
        distanceUnit == other.distanceUnit &&
        themeMode == other.themeMode;
  }
}

class AppSettingsPreferencesStore {
  AppSettingsPreferencesStore._();

  static final AppSettingsPreferencesStore instance =
      AppSettingsPreferencesStore._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  String _keyForUser(int userId) => 'ludostep.preferences.app_settings.$userId';

  Future<AppSettingsPreferences> load(int userId) async {
    final raw = await _storage.read(key: _keyForUser(userId));
    if (raw == null || raw.isEmpty) {
      return const AppSettingsPreferences();
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AppSettingsPreferences.fromJson(decoded);
      }
    } catch (_) {
      // Corrupt local settings should not prevent the profile from opening.
    }

    return const AppSettingsPreferences();
  }

  Future<void> save(int userId, AppSettingsPreferences preferences) async {
    await _storage.write(
      key: _keyForUser(userId),
      value: jsonEncode(preferences.toJson()),
    );
  }
}
