import 'package:flutter/foundation.dart';

import '../repositories/step_sync_repository.dart';
import 'step_sync_service.dart';
import 'step_sync_transport.dart';

class StepSyncRuntime {
  // Single-flight per session within an isolate. Different isolates can send
  // the same snapshot safely: PostgreSQL UPSERT and local transactions are
  // idempotent. A new login must not wait on a previous session's batch.
  static final Map<(int, String), Future<bool>> _running = {};

  static Future<bool> run(int userId) async {
    try {
      if (userId <= 0) return true;
      if ((await StepSyncRepository().pending(userId)).isEmpty) return true;
      final session = await StepSyncSession.read(userId);
      if (session == null) {
        debugPrint('LudoStep sync: skipped (no session)');
        return false;
      }
      final key = (session.userId, session.cookie);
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
      final ok = await StepSyncService(StepSyncRepository(), send: client.send,
        ownsSession: session.isCurrent, onConfirmed: () { confirmed++; },
        onFailure: (error) {
          final code = error is StepSyncException ? error.statusCode : null;
          debugPrint('LudoStep sync: failed (${code == null ? error.runtimeType : 'HTTP $code'})');
        }).sync(session.userId);
      debugPrint('LudoStep sync: ${ok ? 'completed' : 'retry'} (confirmed: $confirmed)');
      return ok;
    } finally {
      client.close();
    }
  }
}
