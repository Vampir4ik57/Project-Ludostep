import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:workmanager/workmanager.dart';

import '../../../core/time/game_clock.dart';
import '../models/daily_steps.dart';
import '../repositories/step_repository.dart';
import '../repositories/step_attribution_repository.dart';
import '../sources/health_connect_step_source.dart';
import 'health_client.dart';
import 'step_tracking_service.dart';
import 'step_sync_runtime.dart';

const backgroundStepTask = 'ludostep.steps.refresh';
const backgroundSyncTask = 'ludostep.steps.sync.v2';
const _oldBackgroundSyncTask = 'ludostep.steps.sync.v1';
const _sessionUserKey = 'ludostep.session.user_id';
const _storage = FlutterSecureStorage();

Future<bool> _ownsSession(int userId) async =>
    await _storage.read(key: _sessionUserKey) == userId.toString();

// Collection and synchronization use separate tasks. Neither requests permissions.
@pragma('vm:entry-point')
void backgroundStepDispatcher() {
  Workmanager().executeTask((task, input) async {
    final userId = input?['userId'];
    if (userId is! int || userId <= 0) return true;
    if (task == backgroundSyncTask) return StepSyncRuntime.run(userId);
    if (task != backgroundStepTask) return true;
    final source = HealthConnectStepSource();
    final service = StepTrackingService(source, _SessionStepRepository(userId));
    await GameClock.initialize();
    return runBackgroundStepRefresh(
      userId: userId,
      now: DateTime.now().toUtc(),
      ownsSession: _ownsSession,
      canReadInBackground: () async =>
          await source.isAvailable() && await source.hasPermission() &&
          await healthClient.isHealthDataInBackgroundAvailable() &&
          await healthClient.isHealthDataInBackgroundAuthorized(),
      service: service,
    );
  });
}

/// Separates the worker logic from the scheduler for deterministic tests.
Future<bool> runBackgroundStepRefresh({
  required int userId,
  required DateTime now,
  required Future<bool> Function(int) ownsSession,
  required Future<bool> Function() canReadInBackground,
  required StepTrackingService service,
}) async {
  try {
    if (!await ownsSession(userId) || !await canReadInBackground()) return true;
    if (!await ownsSession(userId)) return true;
    await service.refreshToday(userId, now);
    if (!await ownsSession(userId)) return true;
    final complete = await service.restorePreviousDays(userId, now);
    debugPrint('LudoStep background steps: completed (history: $complete)');
    return complete;
  } catch (error) {
    debugPrint('LudoStep background steps: failed (${error.runtimeType})');
    return false;
  }
}

// Recheck ownership immediately before each write, including history writes.
class _SessionStepRepository extends StepRepository {
  _SessionStepRepository(this.userId);
  final int userId;

  @override
  Future<DailySteps> save(DailySteps day, {StepReadScope? scope}) async {
    if (day.userId != userId || !await _ownsSession(userId)) {
      throw StateError('Step collection session changed');
    }
    return super.save(day, scope: scope);
  }
}

class BackgroundStepService {
  static final instance = BackgroundStepService();
  static const interval = Duration(minutes: 15);
  static const syncInterval = Duration(hours: 1);
  Future<void>? _initializing;

  Future<void> _initialize() async {
    try {
      await (_initializing ??= Workmanager().initialize(backgroundStepDispatcher));
    } catch (_) {
      _initializing = null;
      rethrow;
    }
  }

  String _name(int userId) => '$backgroundStepTask.$userId';

  /// Call only from an active screen, after the encrypted DB is initialized.
  /// Permission prompting is explicit; denying it does not affect foreground reads.
  Future<bool> enable(int userId, {bool requestPermission = false}) async {
    if (!Platform.isAndroid || !await _ownsSession(userId)) return false;
    final source = HealthConnectStepSource();
    if (!await source.isAvailable() || !await source.hasPermission() ||
        !await healthClient.isHealthDataInBackgroundAvailable()) return false;
    if (!await healthClient.isHealthDataInBackgroundAuthorized()) {
      if (!requestPermission) return false;
      await healthClient.requestHealthDataInBackgroundAuthorization();
      if (!await healthClient.isHealthDataInBackgroundAuthorized()) return false;
    }
    await _initialize();
    if (!await _ownsSession(userId)) return false;
    await Workmanager().registerPeriodicTask(
      _name(userId), backgroundStepTask,
      frequency: interval,
      inputData: {'userId': userId},
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
    return true;
  }

  /// Sync does not depend on background Health Connect permissions.
  Future<bool> enableSync(int userId) async {
    if (!Platform.isAndroid || !await _ownsSession(userId)) return false;
    await _initialize();
    if (!await _ownsSession(userId)) return false;
    // KEEP would preserve the previously registered three-hour cadence.
    await Workmanager().cancelByUniqueName('$_oldBackgroundSyncTask.$userId');
    if (!await _ownsSession(userId)) return false;
    await Workmanager().registerPeriodicTask(
      '$backgroundSyncTask.$userId', backgroundSyncTask,
      frequency: syncInterval,
      initialDelay: syncInterval,
      constraints: Constraints(networkType: NetworkType.connected),
      inputData: {'userId': userId},
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
    return true;
  }

  Future<void> cancelSync(int userId) async {
    if (!Platform.isAndroid) return;
    await _initialize();
    await Workmanager().cancelByUniqueName('$backgroundSyncTask.$userId');
    await Workmanager().cancelByUniqueName('$_oldBackgroundSyncTask.$userId');
  }

  Future<void> cancel(int userId) async {
    if (!Platform.isAndroid) return;
    await _initialize();
    await Workmanager().cancelByUniqueName(_name(userId));
  }
}
