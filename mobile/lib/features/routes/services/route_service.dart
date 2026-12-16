import 'dart:convert';
import '../../../core/database/local_settings_cache.dart';
import '../../../core/network/api_client.dart';
import '../../step_tracking/repositories/step_repository.dart';
import '../../step_tracking/repositories/step_sync_repository.dart';
import '../models/route_snapshot.dart';

class RouteState {
  const RouteState(this.snapshot, this.projection);
  final RouteSnapshot snapshot;
  final RouteProjection projection;
}

class RouteService {
  RouteService._();
  static final instance = RouteService._();
  final _api = ApiClient.instance;
  final _cache = LocalSettingsCache.instance;
  Future<void> _tail = Future<void>.value();
  String _key(int id) => 'routes.snapshot.v1.$id';
  void _owner(int id) {
    if (_api.currentUser?.id != id) throw StateError('Account changed');
  }
  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }
  Future<Map<String, dynamic>?> _read(int id) async {
    _owner(id);
    final raw = await _cache.read(id, _key(id));
    _owner(id);
    return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
  }
  Future<RouteState> _state(int id, Map<String, dynamic> envelope) async {
    final snapshot = RouteSnapshot.fromJson(envelope['snapshot'] as Map<String, dynamic>);
    final days = await StepRepository.instance.getAllDays(id);
    _owner(id);
    return RouteState(snapshot, snapshot.project(id, days,
      selectionUncertain: envelope['selectionUncertain'] == true));
  }
  Future<RouteState?> cached(int id) => _serial(() async {
    final envelope = await _read(id);
    return envelope == null ? null : await _state(id, envelope);
  });
  Future<RouteState> _save(int id, Map<String, dynamic> raw) async {
    _owner(id);
    RouteSnapshot.fromJson(raw); // Validate before replacing a good cache.
    final envelope = <String, dynamic>{'snapshot': raw, 'selectionUncertain': false};
    await _cache.write(id, _key(id), jsonEncode(envelope));
    return _state(id, envelope);
  }
  Future<RouteState> refresh(int id) => _serial(() async {
    _owner(id);
    final raw = await _api.getRoutes(id);
    return _save(id, raw);
  });
  Future<RouteState> select(int id, int routeId, Future<bool> Function() prepare) => _serial(() async {
    _owner(id);
    if (!await _api.verifyOnline(id)) throw StateError('Offline');
    _owner(id);
    if (!await prepare()) throw StateError('Step sync incomplete');
    _owner(id);
    if ((await StepSyncRepository().pending(id)).isNotEmpty) {
      throw StateError('Pending steps');
    }
    // Refresh before switching: another device may have changed the selection.
    final raw = await _api.getRoutes(id);
    final current = await _save(id, raw);
    if (!current.snapshot.routes.any((r) => r.id == routeId)) throw StateError('Unknown route');
    if (current.snapshot.selectedRouteId == routeId) return current;
    _owner(id);
    // Persist uncertainty BEFORE sending the PUT. A lost response must not
    // project new steps into a potentially wrong route, even after restart.
    await _cache.write(id, _key(id), jsonEncode({'snapshot': raw, 'selectionUncertain': true}));
    _owner(id);
    final response = await _api.selectRoute(id, routeId);
    final selected = RouteSnapshot.fromJson(response);
    if (selected.selectedRouteId != routeId) throw StateError('Selection not confirmed');
    return _save(id, response);
  });
}
