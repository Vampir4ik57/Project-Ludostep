import 'dart:convert';
import '../../../core/database/local_settings_cache.dart';
import '../../../core/database/local_database.dart';
import '../../../core/network/api_client.dart';
import '../../resources/models/resource_snapshot.dart';
import '../../resources/repositories/resource_cache.dart';
import '../models/achievement_snapshot.dart';

class AchievementService {
  AchievementService._();
  static final instance = AchievementService._();
  final _api = ApiClient.instance;
  final _cache = LocalSettingsCache.instance;
  Future<void> _tail = Future<void>.value();
  String _key(int userId) => 'achievements.snapshot.v1.$userId';
  String _pendingKey(int userId) => 'achievements.pending.v1.$userId';
  void _owner(int userId) {
    if (_api.currentUser?.id != userId) throw StateError('Account changed');
  }
  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }
  Future<AchievementSnapshot?> cached(int userId) async {
    _owner(userId);
    final raw = await _cache.read(userId, _key(userId));
    _owner(userId);
    return raw == null ? null : AchievementSnapshot.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }
  // A local lifetime sum is only a lower bound: other devices may have
  // contributed server days that are absent here. Never add it to server totals.
  Future<int> localSteps(int userId) async {
    _owner(userId);
    final db = await LocalDatabase.instance.database;
    final rows = await db.rawQuery('SELECT COALESCE(SUM(step_count), 0) AS total FROM local_daily_steps WHERE user_id = ?', [userId]);
    _owner(userId);
    return rows.single['total'] as int;
  }
  Future<int?> pending(int userId) async {
    _owner(userId);
    final raw = await _cache.read(userId, _pendingKey(userId));
    _owner(userId);
    return int.tryParse(raw ?? '');
  }
  Future<AchievementSnapshot> refresh(int userId) => _serial(() async {
    _owner(userId);
    final raw = await _api.getAchievements(userId);
    _owner(userId);
    return _save(userId, raw);
  });
  Future<AchievementSnapshot> _save(int userId, Map<String, dynamic> raw) async {
    final snapshot = AchievementSnapshot.fromJson(raw);
    await _cache.write(userId, _key(userId), jsonEncode(raw));
    return snapshot;
  }
  Future<({Achievement achievement, AchievementSnapshot snapshot})> claim(int userId, int id) => _serial(() async {
    _owner(userId);
    if (!await _api.verifyOnline(userId)) throw StateError('Offline');
    _owner(userId);
    final previous = await pending(userId);
    if (previous != null && previous != id) throw StateError('Pending claim');
    await _cache.write(userId, _pendingKey(userId), '$id');
    final generation = await ResourceCache.instance.markDirty(userId);
    _owner(userId);
    try {
      final raw = await _api.claimAchievement(userId, id);
      _owner(userId);
      final entry = Achievement.fromJson(raw['achievement'] as Map<String, dynamic>);
      if (entry.id != id || !entry.claimed) throw const FormatException('Invalid claim');
      final resource = ResourceSnapshot.fromJson(raw['resourceSnapshot'] as Map<String, dynamic>);
      final snapshot = await _save(userId, raw['snapshot'] as Map<String, dynamic>);
      await ResourceCache.instance.save(userId, resource, generation);
      return (achievement: entry, snapshot: snapshot);
    } on ApiException catch (e) {
      if ([400, 404, 409].contains(e.statusCode)) {
        await _cache.write(userId, _pendingKey(userId), '');
      }
      rethrow;
    }
  });
  Future<void> acknowledge(int userId, int id) => _serial(() async {
    _owner(userId);
    if (await pending(userId) == id) await _cache.write(userId, _pendingKey(userId), '');
  });
}
