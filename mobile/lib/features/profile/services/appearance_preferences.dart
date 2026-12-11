import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import '../../../core/network/api_client.dart';

import '../../../core/database/local_settings_cache.dart';

/// Local appearance choices for one Ludo-Step account.
/// Includes the local representation of server-owned cosmetics.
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
        'forest_energy', 'bronze', 'emerald_vine',
      }),
      titleId: _safeId(json['titleId'], 'tracker', const {
        'tracker', 'novice_conqueror', 'distant_wanderer', 'lucky',
      }),
      backgroundId: _safeId(json['backgroundId'], 'forest_valley', const {
        'forest_valley', 'moonlit_night', 'misty_ruins',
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

/// One encrypted, per-account snapshot. Pending fields are stored together
/// with their local choices, so a process death cannot lose an offline edit.
class AppearanceSnapshot {
  const AppearanceSnapshot({required this.preferences,
    this.owned = const {}, this.pending = const {}});

  final AppearancePreferences preferences;
  final Map<String, int> owned;
  final Set<String> pending;

  factory AppearanceSnapshot.fromJson(Map<String, dynamic> json) {
    final owned = json['owned'];
    final pending = json['pending'];
    return AppearanceSnapshot(
      preferences: AppearancePreferences.fromJson(json),
      owned: owned is Map<String, dynamic> ? {
        for (final entry in owned.entries)
          if (entry.value is int) entry.key: entry.value as int,
      } : const {},
      pending: pending is List ? pending.whereType<String>()
          .where((field) => const {'frame', 'background', 'title'}.contains(field)).toSet() : const {},
    );
  }

  Map<String, dynamic> toJson() => {
    ...preferences.toJson(), 'owned': owned, 'pending': pending.toList(),
  };
}

class AppearancePreferencesStore {
  AppearancePreferencesStore({ApiClient? api, LocalSettingsCache? settings})
      : _api = api ?? ApiClient.instance,
        _settings = settings ?? LocalSettingsCache.instance;
  static final instance = AppearancePreferencesStore();
  final ApiClient _api;
  final LocalSettingsCache _settings;
  final Map<int, Future<void>> _tails = {};
  static const _frameCode = 'WHEEL_FRAME_EMERALD_VINE';
  static const _backgroundCode = 'WHEEL_BACKGROUND_MISTY_RUINS';
  static const _titleCode = 'TITLE_LUCKY';

  String _keyForUser(int userId) => 'ludostep.preferences.appearance.$userId';

  Future<T> _serial<T>(int userId, Future<T> Function() work) {
    final result = (_tails[userId] ?? Future<void>.value()).then((_) => work());
    final tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    _tails[userId] = tail;
    unawaited(tail.whenComplete(() {
      if (identical(_tails[userId], tail)) _tails.remove(userId);
    }));
    return result;
  }

  Future<AppearanceSnapshot> _read(int userId) async {
    final raw = await _settings.read(userId, _keyForUser(userId));
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) return AppearanceSnapshot.fromJson(decoded);
      } catch (_) { /* A damaged preference must not block profile access. */ }
    }
    return const AppearanceSnapshot(preferences: AppearancePreferences());
  }

  Future<void> _write(int userId, AppearanceSnapshot snapshot) =>
      _settings.write(userId, _keyForUser(userId), jsonEncode(snapshot.toJson()));

  Future<AppearanceSnapshot> cached(int userId) => _serial(userId, () => _read(userId));

  Future<AppearanceSnapshot> refresh(int userId) => _serial(userId, () => _refresh(userId));

  bool _online(int userId) => _api.currentUser?.id == userId &&
      _api.connection == SessionConnection.online;

  /// Update just one field, preserving local edits in the other categories.
  /// Ownership is checked against the last authoritative cached collection.
  Future<AppearanceSnapshot> select(int userId, String field, String id) =>
      _serial(userId, () async {
    if (_api.currentUser?.id != userId) throw StateError('Account changed');
    final old = await _read(userId);
    if (_api.currentUser?.id != userId) throw StateError('Account changed');
    final allowed = switch (field) {
      'frame' => const {'forest_energy', 'bronze', 'emerald_vine'},
      'background' => const {'forest_valley', 'moonlit_night', 'misty_ruins'},
      'title' => const {'tracker', 'novice_conqueror', 'distant_wanderer', 'lucky'},
      _ => const <String>{},
    };
    if (!allowed.contains(id)) throw ArgumentError.value(id);
    final code = switch ((field, id)) {
      ('frame', 'emerald_vine') => _frameCode,
      ('background', 'misty_ruins') => _backgroundCode,
      ('title', 'lucky') => _titleCode,
      _ => null,
    };
    if (code != null && !old.owned.containsKey(code)) {
      throw const ApiException('Предмет не подтверждён сервером.');
    }
    final preferences = switch (field) {
      'frame' => old.preferences.copyWith(frameId: id),
      'background' => old.preferences.copyWith(backgroundId: id),
      'title' => old.preferences.copyWith(titleId: id),
      _ => throw ArgumentError.value(field),
    };
    final snapshot = AppearanceSnapshot(preferences: preferences, owned: old.owned,
        pending: {...old.pending, field});
    await _write(userId, snapshot);
    return _refresh(userId);
  });

  Map<String, int> _owned(Map<String, dynamic> response) {
    final rows = response['ownedItems'];
    if (rows is! List || !response.containsKey('selectedFrameItemId') ||
        !response.containsKey('selectedBackgroundItemId') ||
        !response.containsKey('selectedTitleItemId')) {
      throw const FormatException('Incomplete cosmetic snapshot');
    }
    return {
      for (final raw in rows)
        if (raw is Map<String, dynamic> && raw['code'] is String && raw['itemId'] is int)
          raw['code'] as String: raw['itemId'] as int,
    };
  }

  AppearancePreferences _merge(AppearancePreferences local, Map<String, dynamic> server,
      Set<String> pending, Map<String, int> owned) => AppearancePreferences(
    frameId: pending.contains('frame') ? local.frameId :
        server['selectedFrameCode'] == _frameCode && owned.containsKey(_frameCode) ? 'emerald_vine' :
        local.frameId == 'emerald_vine' ? 'forest_energy' : local.frameId,
    backgroundId: pending.contains('background') ? local.backgroundId :
        server['selectedBackgroundCode'] == _backgroundCode && owned.containsKey(_backgroundCode) ? 'misty_ruins' :
        local.backgroundId == 'misty_ruins' ? 'forest_valley' : local.backgroundId,
    titleId: pending.contains('title') ? local.titleId :
        server['selectedTitleCode'] == _titleCode && owned.containsKey(_titleCode) ? 'lucky' :
        local.titleId == 'lucky' ? 'tracker' : local.titleId,
  );

  Future<AppearanceSnapshot> _refresh(int userId) async {
    var snapshot = await _read(userId);
    if (!_online(userId)) return snapshot;
    try {
      var server = await _api.getProfileCosmetics(userId);
      if (!_online(userId)) return snapshot;
      final owned = _owned(server);
      final pending = {...snapshot.pending};
      // Revoked items cannot be equipped, even if an old offline cache owned them.
      var local = snapshot.preferences;
      if (local.frameId == 'emerald_vine' && !owned.containsKey(_frameCode)) {
        local = local.copyWith(frameId: 'forest_energy'); pending.remove('frame');
      }
      if (local.backgroundId == 'misty_ruins' && !owned.containsKey(_backgroundCode)) {
        local = local.copyWith(backgroundId: 'forest_valley'); pending.remove('background');
      }
      if (local.titleId == 'lucky' && !owned.containsKey(_titleCode)) {
        local = local.copyWith(titleId: 'tracker'); pending.remove('title');
      }
      snapshot = AppearanceSnapshot(preferences: _merge(local, server, pending, owned),
          owned: owned, pending: {...pending});
      await _write(userId, snapshot);
      if (pending.isEmpty || !_online(userId)) return snapshot;
      // Confirm one field at a time. A lost response leaves that field pending;
      // repeating a slot assignment is safe and cannot change the other slots.
      for (final field in pending.toList()) {
        if (!_online(userId)) return snapshot;
        final prefs = snapshot.preferences;
        final itemId = switch (field) {
          'frame' => prefs.frameId == 'emerald_vine' ? snapshot.owned[_frameCode] : null,
          'background' => prefs.backgroundId == 'misty_ruins' ? snapshot.owned[_backgroundCode] : null,
          'title' => prefs.titleId == 'lucky' ? snapshot.owned[_titleCode] : null,
          _ => throw StateError('Unknown cosmetic slot'),
        };
        server = await _api.updateProfileCosmeticSlot(userId: userId, slot: field, itemId: itemId);
        if (!_online(userId)) return snapshot;
        final latestOwned = _owned(server);
        final selectedKey = switch (field) {
          'frame' => 'selectedFrameItemId',
          'background' => 'selectedBackgroundItemId',
          _ => 'selectedTitleItemId',
        };
        if (server[selectedKey] != itemId) {
          throw const FormatException('Cosmetic selection was not confirmed');
        }
        pending.remove(field);
        final confirmed = AppearanceSnapshot(
          preferences: _merge(prefs, server, pending, latestOwned),
          owned: latestOwned, pending: {...pending});
        await _write(userId, confirmed);
        snapshot = confirmed;
      }
      return snapshot;
    } catch (error) {
      // Keep pending edits on network failure, expired session or lost response.
      debugPrint('Appearance refresh deferred: ${error.runtimeType}');
      return snapshot;
    }
  }
}
