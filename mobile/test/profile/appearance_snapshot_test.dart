import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/database/local_settings_cache.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/features/profile/services/appearance_preferences.dart';

class _Settings implements LocalSettingsCache {
  final Map<(int, String), String> rows = {};
  @override
  Future<String?> read(int userId, String legacyKey) async => rows[(userId, legacyKey)];
  @override
  Future<void> write(int userId, String legacyKey, String value) async {
    rows[(userId, legacyKey)] = value;
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Api implements ApiClient {
  @override
  LudoUser? currentUser = const LudoUser(id: 1, email: 'test@example.test', displayName: 'Test');
  @override
  SessionConnection connection = SessionConnection.online;
  final owned = <String, int>{'WHEEL_FRAME_EMERALD_VINE': 41, 'TITLE_LUCKY': 42};
  final selected = <String, int?>{'frame': null, 'background': null, 'title': null};
  final writes = <(String, int?)>[];
  bool loseResponse = false;

  String? code(int? id) {
    for (final entry in owned.entries) {
      if (entry.value == id) return entry.key;
    }
    return null;
  }
  @override
  Future<Map<String, dynamic>> getProfileCosmetics(int userId) async => {
    'ownedItems': [for (final entry in owned.entries) {'code': entry.key, 'itemId': entry.value}],
    'selectedFrameItemId': selected['frame'],
    'selectedBackgroundItemId': selected['background'],
    'selectedTitleItemId': selected['title'],
    'selectedFrameCode': code(selected['frame']),
    'selectedBackgroundCode': code(selected['background']),
    'selectedTitleCode': code(selected['title']),
  };
  @override
  Future<Map<String, dynamic>> updateProfileCosmeticSlot({required int userId,
      required String slot, required int? itemId}) async {
    writes.add((slot, itemId));
    selected[slot] = itemId;
    if (loseResponse) {
      loseResponse = false;
      throw const ApiException('Lost reply', isNetworkFailure: true);
    }
    return getProfileCosmetics(userId);
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('legacy appearance preferences remain readable', () {
    final snapshot = AppearanceSnapshot.fromJson({
      'frameId': 'bronze', 'titleId': 'tracker', 'backgroundId': 'moonlit_night',
    });
    expect(snapshot.preferences.frameId, 'bronze');
    expect(snapshot.preferences.backgroundId, 'moonlit_night');
    expect(snapshot.pending, isEmpty);
    expect(snapshot.owned, isEmpty);
  });

  test('owned cosmetics and pending offline choices survive JSON round trip', () {
    const snapshot = AppearanceSnapshot(
      preferences: AppearancePreferences(frameId: 'emerald_vine', titleId: 'lucky'),
      owned: {'WHEEL_FRAME_EMERALD_VINE': 41, 'TITLE_LUCKY': 42},
      pending: {'frame', 'title'},
    );
    final restored = AppearanceSnapshot.fromJson(
        jsonDecode(jsonEncode(snapshot.toJson())) as Map<String, dynamic>);
    expect(restored.preferences.toJson(), snapshot.preferences.toJson());
    expect(restored.owned, snapshot.owned);
    expect(restored.pending, snapshot.pending);
  });

  test('offline edit survives reopening and does not overwrite another slot', () async {
    final settings = _Settings();
    final api = _Api();
    var store = AppearancePreferencesStore(api: api, settings: settings);
    expect((await store.refresh(1)).owned['WHEEL_FRAME_EMERALD_VINE'], 41);
    api.connection = SessionConnection.offline;
    final local = await store.select(1, 'frame', 'emerald_vine');
    expect(local.pending, {'frame'});
    expect(local.preferences.frameId, 'emerald_vine');
    expect(api.writes, isEmpty);
    store = AppearancePreferencesStore(api: api, settings: settings);
    expect((await store.refresh(1)).preferences.frameId, 'emerald_vine');
    expect((await store.cached(2)).owned, isEmpty);
    expect((await store.cached(2)).pending, isEmpty);
    await expectLater(store.select(2, 'title', 'lucky'), throwsStateError);
    // Another device equips a title while this device is offline.
    api.selected['title'] = 42;
    api.connection = SessionConnection.online;
    final confirmed = await store.refresh(1);
    expect(confirmed.pending, isEmpty);
    expect(confirmed.preferences.frameId, 'emerald_vine');
    expect(confirmed.preferences.titleId, 'lucky');
    expect(api.writes, [('frame', 41)]);
  });

  test('lost reply keeps the local choice and retries the same slot', () async {
    final settings = _Settings();
    final api = _Api();
    final store = AppearancePreferencesStore(api: api, settings: settings);
    await store.refresh(1);
    api.loseResponse = true;
    expect((await store.select(1, 'title', 'lucky')).pending, {'title'});
    expect(api.selected['title'], 42);
    expect((await store.refresh(1)).pending, isEmpty);
    expect(api.writes, [('title', 42), ('title', 42)]);
    api.connection = SessionConnection.offline;
    expect((await store.select(1, 'title', 'tracker')).pending, {'title'});
    api.connection = SessionConnection.online;
    expect((await store.refresh(1)).preferences.titleId, 'tracker');
    expect(api.selected['title'], isNull);
  });

  test('revoked cosmetic is no longer offered after reconnect', () async {
    final api = _Api();
    final store = AppearancePreferencesStore(api: api, settings: _Settings());
    await store.refresh(1);
    api.connection = SessionConnection.offline;
    await store.select(1, 'frame', 'emerald_vine');
    api.owned.remove('WHEEL_FRAME_EMERALD_VINE');
    api.connection = SessionConnection.online;
    final snapshot = await store.refresh(1);
    expect(snapshot.preferences.frameId, 'forest_energy');
    expect(snapshot.owned.containsKey('WHEEL_FRAME_EMERALD_VINE'), isFalse);
    expect(snapshot.pending, isEmpty);
    expect(api.writes, isEmpty);
  });
}
