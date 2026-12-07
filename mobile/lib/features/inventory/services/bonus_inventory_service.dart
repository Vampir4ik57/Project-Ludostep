import 'dart:math';

import '../../../core/network/api_client.dart';
import '../../resources/models/resource_snapshot.dart';
import '../../resources/repositories/resource_cache.dart';
import '../models/bonus_inventory.dart';
import '../repositories/bonus_cache.dart';

String newBonusOperationId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
}

class BonusInventoryService {
  BonusInventoryService({ApiClient? api, BonusCache? cache, ResourceCache? resources})
    : api = api ?? ApiClient.instance, cache = cache ?? BonusCache.instance,
      resources = resources ?? ResourceCache.instance;
  static final instance = BonusInventoryService();
  final ApiClient api;
  final BonusCache cache;
  final ResourceCache resources;
  // Serialize online inventory reads and writes in the UI isolate. Background
  // step synchronization never writes these tables.
  Future<void> _tail = Future.value();
  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }
  void _owner(int userId) {
    if (api.currentUser?.id != userId) throw const ApiException('Сессия изменена.');
  }
  Future<void> _online(int userId) async {
    _owner(userId);
    if (!await api.verifyOnline(userId)) {
      throw const ApiException('Для этого действия необходимо подключение к серверу.');
    }
    _owner(userId);
  }
  Future<BonusInventory> _fetch(int userId) async {
    _owner(userId);
    final inventory = BonusInventory.fromJson(await api.getBonusInventory(userId));
    _owner(userId);
    await cache.save(userId, inventory);
    return inventory;
  }
  Future<BonusInventory> refresh(int userId) => _serial(() async {
    await _online(userId);
    final inventory = await _fetch(userId);
    final pending = await cache.pending(userId);
    // Refresh the matching resource state even if the activation happened on
    // another device, or its response was lost on this device.
    final generation = await resources.markDirty(userId);
    _owner(userId);
    final snapshot = ResourceSnapshot.fromJson(await api.getResourceSnapshot(userId));
    _owner(userId);
    await resources.save(userId, snapshot, generation);
    if (pending != null && inventory.activations.any((a) =>
        a.operationId == pending.operationId && a.bonusId == pending.bonusId &&
        bonusDateKey(a.startDate) == pending.startDate)) {
      await cache.clear(userId, pending.operationId);
    }
    return inventory;
  });
  Future<Map<String, dynamic>> preview(int userId, int bonusId, String startDate) async {
    await _online(userId);
    final result = await api.previewBonus(userId, bonusId, startDate);
    _owner(userId);
    return result;
  }

  Future<void> activate(int userId, int bonusId, String startDate) => _serial(() async {
    await _online(userId);
    final pending = await cache.pending(userId);
    if (pending != null && (pending.bonusId != bonusId || pending.startDate != startDate)) {
      throw const ApiException('Сначала необходимо проверить результат предыдущего назначения.');
    }
    final request = pending ?? await cache.remember(userId,
      BonusRequest(bonusId, startDate, newBonusOperationId()));
    if (request.bonusId != bonusId || request.startDate != startDate) {
      throw const ApiException('Сначала необходимо проверить результат предыдущего назначения.');
    }
    await _send(userId, request);
  });

  // Retrying an uncertain operation is explicitly initiated online by the user.
  Future<void> retry(int userId) => _serial(() async {
    await _online(userId);
    final request = await cache.pending(userId);
    if (request != null) await _send(userId, request);
  });

  Future<void> _send(int userId, BonusRequest request) async {
    final generation = await resources.markDirty(userId);
    _owner(userId);
    Map<String, dynamic> response;
    try {
      response = await api.activateBonus(userId, request.bonusId, request.startDate, request.operationId);
    } on ApiException catch (error) {
      // Backend checks the UUID before validating dates/quantity. A definite
      // business rejection therefore allows a new operation; ambiguous errors do not.
      if ([400, 404, 409, 422].contains(error.statusCode)) {
        await cache.clear(userId, request.operationId);
      }
      rethrow;
    }
    _owner(userId);
    final activation = BonusActivation.fromJson(response['activation'] as Map<String, dynamic>);
    if (activation.operationId != request.operationId || activation.bonusId != request.bonusId ||
        bonusDateKey(activation.startDate) != request.startDate) {
      throw const FormatException('Unexpected activation response');
    }
    final snapshot = ResourceSnapshot.fromJson(response['resourceSnapshot'] as Map<String, dynamic>);
    await resources.save(userId, snapshot, generation);
    // Fetch authoritative quantities/history, never decrement a cached number.
    await _fetch(userId);
    await cache.clear(userId, request.operationId);
  }
}
