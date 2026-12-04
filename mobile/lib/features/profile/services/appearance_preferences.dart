import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Local appearance choices for one Ludo-Step account.
/// Unlock states are currently demo data until cosmetics are connected
/// to the backend inventory/rewards system.
class AppearancePreferences {
  const AppearancePreferences({
    this.frameId = 'forest_energy',
    this.titleId = 'tracker',
    this.backgroundId = 'forest_valley',
  });

  final String frameId;
  final String titleId;
  final String backgroundId;

  AppearancePreferences copyWith({
    String? frameId,
    String? titleId,
    String? backgroundId,
  }) {
    return AppearancePreferences(
      frameId: frameId ?? this.frameId,
      titleId: titleId ?? this.titleId,
      backgroundId: backgroundId ?? this.backgroundId,
    );
  }

  factory AppearancePreferences.fromJson(Map<String, dynamic> json) {
    return AppearancePreferences(
      frameId: _safeId(json['frameId'], 'forest_energy', const {
        'forest_energy', 'bronze',
      }),
      titleId: _safeId(json['titleId'], 'tracker', const {
        'tracker', 'novice_conqueror', 'distant_wanderer',
      }),
      backgroundId: _safeId(json['backgroundId'], 'forest_valley', const {
        'forest_valley', 'moonlit_night',
      }),
    );
  }

  Map<String, dynamic> toJson() => {
        'frameId': frameId,
        'titleId': titleId,
        'backgroundId': backgroundId,
      };

  static String _safeId(dynamic value, String fallback, Set<String> allowed) {
    return value is String && allowed.contains(value) ? value : fallback;
  }
}

class AppearancePreferencesStore {
  AppearancePreferencesStore._();

  static final AppearancePreferencesStore instance =
      AppearancePreferencesStore._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  String _keyForUser(int userId) => 'ludostep.preferences.appearance.$userId';

  Future<AppearancePreferences> load(int userId) async {
    final raw = await _storage.read(key: _keyForUser(userId));
    if (raw == null || raw.isEmpty) return const AppearancePreferences();

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AppearancePreferences.fromJson(decoded);
      }
    } catch (_) {
      // A damaged local preference must not prevent the profile from opening.
    }

    return const AppearancePreferences();
  }

  Future<void> save(int userId, AppearancePreferences preferences) async {
    await _storage.write(
      key: _keyForUser(userId),
      value: jsonEncode(preferences.toJson()),
    );
  }
}
