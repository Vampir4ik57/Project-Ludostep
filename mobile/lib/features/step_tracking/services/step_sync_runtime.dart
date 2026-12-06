import 'package:flutter/foundation.dart';

import '../../resources/repositories/resource_cache.dart';
import '../repositories/step_sync_repository.dart';
import 'step_sync_service.dart';
import 'step_sync_transport.dart';

class StepSyncRuntime {
  // Single-flight per session within an isolate. Different isolates can send
  // the same snapshot safely: PostgreSQL UPSERT and local transactions are
  // idempotent. A new login must not wait on a previous session's batch.
  static final Map<(int, String), Future<bool>> _running = {};
  static final _cache = ResourceCache.instance;

  static Future<bool> run(int userId, {bool refreshBalance = false}) async {
    try {
      if (userId <= 0) return true;
      final pending = await StepSyncRepository().pending(userId);
      if (pending.isEmpty && !refreshBalance && !await _cache.needsRefresh(userId)) return true;
      final session = await StepSyncSession.read(userId);
      if (session == null) {
        debugPrint('LudoStep sync: skipped (no session)');
        return false;
      }
      final key = (session.userId, session.cookie);
      final running = _running[key];
      if (running != null) {
        final ok = await running;
        if (!refreshBalance || (ok && (await StepSyncRepository().pending(userId)).isEmpty &&
            !await _cache.needsRefresh(userId))) return ok;
      }
      return await _running.putIfAbsent(key, () async {
        try {
          return await _runSession(session);
        } finally {
          _running.remove(key);
        }
      });
    } catch (error) {
      debugPrint('LudoStep sync: retry (${error.runtimeType})');
      return false;
    }
  }

  static Future<bool> _runSession(StepSyncSession session) async {
    final client = StepSyncTransport(session: session, ownsSession: session.isCurrent);
    var confirmed = 0;
    try {
      if (!await session.isCurrent(session.userId)) return false;
      await _cache.markDirty(session.userId);
      final ok = await StepSyncService(StepSyncRepository(), send: client.send,
        ownsSession: session.isCurrent, onConfirmed: () { confirmed++; },
        onFailure: (error) {
          final code = error is StepSyncException ? error.statusCode : null;
          debugPrint('LudoStep sync: failed (${code == null ? error.runtimeType : 'HTTP $code'})');
        }).sync(session.userId);
      if (!await session.isCurrent(session.userId)) return false;
      // Mark again after the uploads, including a partial batch or a lost ACK.
      final generation = await _cache.markDirty(session.userId);
      final snapshot = await client.resourceSnapshot();
      if (!await session.isCurrent(session.userId)) return false;
      await _cache.save(session.userId, snapshot, generation);
      debugPrint('LudoStep sync: ${ok ? 'completed' : 'retry'} (confirmed: $confirmed, resources: refreshed)');
      return ok;
    } finally {
      client.close();
    }
  }
}
