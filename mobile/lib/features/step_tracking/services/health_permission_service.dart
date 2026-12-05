
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:health/health.dart';
import 'package:permission_handler/permission_handler.dart';
import 'health_client.dart';


class HealthPermissionService
{
  // Канал связи Flutter с нативным Android-кодом

  static const MethodChannel _channel =
      MethodChannel('com.example.mobile/health_connect');


  // ======================================================
  // ЗАПРОС РАЗРЕШЕНИЯ НА ЧТЕНИЕ ШАГОВ
  // ======================================================

  Future<bool> requestStepsPermission({bool requestBackground = false}) async
  {
    try
    {
      debugPrint('========== HEALTH DEBUG ==========');

      // 1. Проверяем доступность Health Connect

      if (Platform.isAndroid)
      {
        debugPrint('[1] Checking Health Connect...');

        final status =
            await healthClient.getHealthConnectSdkStatus();

        debugPrint('[1] Health Connect status: $status');

        if (status != HealthConnectSdkStatus.sdkAvailable)
        {
          throw Exception(
            'Health Connect недоступен: $status',
          );
        }


        // 2. Проверяем разрешение на физическую активность

        debugPrint('[2] Checking Activity Recognition...');

        final currentStatus =
            await Permission.activityRecognition.status;

        debugPrint(
          '[2] Current status: ${currentStatus.name}',
        );

        if (!currentStatus.isGranted)
        {
          debugPrint('[2] Requesting Activity Recognition...');

          final activityPermission =
              await Permission.activityRecognition.request();

          debugPrint(
            '[2] Request result: ${activityPermission.name}',
          );

          if (!activityPermission.isGranted)
          {
            throw Exception(
              'Доступ к физической активности не предоставлен.',
            );
          }
        }
      }


      // 3. Проверяем существующее разрешение Health Connect

      debugPrint('[3] Checking existing Health permission...');

      final existingPermission =
          await hasStepsPermission();

      debugPrint(
        '[3] Existing permission: $existingPermission',
      );

      if (existingPermission)
      {
        debugPrint('[3] Permission already granted');

        if (requestBackground) await requestBackgroundPermission();
        return true;
      }


      // 4. Запрашиваем разрешение на чтение шагов

      debugPrint('[4] Requesting Health Connect authorization...');

      final authorized =
          await healthClient.requestAuthorization(
        [HealthDataType.STEPS],
        permissions: [HealthDataAccess.READ],
      );

      debugPrint(
        '[4] Authorization result: $authorized',
      );


      // 5. Повторно проверяем наличие разрешения

      debugPrint('[5] Verifying permission...');

      final verified =
          await hasStepsPermission();

      debugPrint(
        '[5] Verified permission: $verified',
      );

      debugPrint('========== END HEALTH DEBUG ==========');

      if (verified && requestBackground) await requestBackgroundPermission();
      return verified;
    }
    catch (error, stackTrace)
    {
      debugPrint('========== HEALTH ERROR ==========');
      debugPrint('Error: $error');
      debugPrint('Stack trace: $stackTrace');
      debugPrint('==================================');

      rethrow;
    }
  }


  // ======================================================
  // ПРОВЕРКА НАЛИЧИЯ РАЗРЕШЕНИЯ
  // ======================================================

  /// Optional: denial must never invalidate the foreground step permission.
  Future<bool> requestBackgroundPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      if (!await healthClient.isHealthDataInBackgroundAvailable()) return false;
      if (!await healthClient.isHealthDataInBackgroundAuthorized()) {
        await healthClient.requestHealthDataInBackgroundAuthorization();
      }
      return await healthClient.isHealthDataInBackgroundAuthorized();
    } catch (error) {
      debugPrint('Background Health permission unavailable: ${error.runtimeType}');
      return false;
    }
  }

  Future<bool> hasStepsPermission() async
  {
    final result = await healthClient.hasPermissions(
      [HealthDataType.STEPS],
      permissions: [HealthDataAccess.READ],
    );

    return result == true;
  }


  // ======================================================
  // ОТКРЫТИЕ НАСТРОЕК HEALTH CONNECT
  // ======================================================

  Future<bool> openHealthConnectSettings() async
  {
    // Пока реализуем переход для Android

    if (!Platform.isAndroid)
    {
      debugPrint(
        'Health Connect settings are available only on Android',
      );

      return false;
    }

    try
    {
      debugPrint('[SETTINGS] Opening Health Connect settings...');

      final result = await _channel.invokeMethod<bool>(
        'openHealthConnectSettings',
      );

      debugPrint('[SETTINGS] Result: $result');

      return result ?? false;
    }
    catch (error)
    {
      debugPrint(
        '[SETTINGS] Error opening Health Connect settings: $error',
      );

      return false;
    }
  }
}
