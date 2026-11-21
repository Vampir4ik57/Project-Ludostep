import 'dart:io';

import 'package:health/health.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter/foundation.dart';
class HealthPermissionService
{
  final Health _health = Health();

  
  Future<bool> requestStepsPermission() async
  {
    try
    {
      debugPrint('========== HEALTH DEBUG ==========');

      // 1. Инициализация

      debugPrint('[1] Initializing Health...');

      await _health.configure();

      debugPrint('[1] Health configured successfully');


      // 2. Проверяем Health Connect

      if (Platform.isAndroid)
      {
        debugPrint('[2] Checking Health Connect...');

        final status = await _health.getHealthConnectSdkStatus();

        debugPrint('[2] Health Connect status: $status');

        if (status != HealthConnectSdkStatus.sdkAvailable)
        {
          throw Exception(
            'Health Connect unavailable: $status',
          );
        }


        // 3. Проверяем разрешение на физическую активность

        debugPrint('[3] Checking Activity Recognition...');

        final currentStatus =
            await Permission.activityRecognition.status;

        debugPrint('[3] Current status: ${currentStatus.name}');

        if (!currentStatus.isGranted)
        {
          debugPrint('[3] Requesting Activity Recognition...');

          final activityPermission =
              await Permission.activityRecognition.request();

          debugPrint(
            '[3] Request result: ${activityPermission.name}',
          );

          if (!activityPermission.isGranted)
          {
            throw Exception(
              'Activity Recognition denied: ${activityPermission.name}',
            );
          }
        }
      }


      // 4. Проверяем уже выданное разрешение Health Connect

      debugPrint('[4] Checking existing Health permission...');

      final existingPermission = await _health.hasPermissions(
        [HealthDataType.STEPS],
        permissions: [HealthDataAccess.READ],
      );

      debugPrint('[4] Existing permission: $existingPermission');

      if (existingPermission == true)
      {
        debugPrint('[4] Permission already granted');

        return true;
      }


      // 5. Запрашиваем разрешение Health Connect

      debugPrint('[5] Requesting Health Connect authorization...');

      final authorized = await _health.requestAuthorization(
        [HealthDataType.STEPS],
        permissions: [HealthDataAccess.READ],
      );

      debugPrint('[5] Authorization result: $authorized');


      // 6. Проверяем результат

      debugPrint('[6] Verifying permission...');

      final verified = await _health.hasPermissions(
        [HealthDataType.STEPS],
        permissions: [HealthDataAccess.READ],
      );

      debugPrint('[6] Verified permission: $verified');

      debugPrint('========== END HEALTH DEBUG ==========');

      return authorized || verified == true;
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

}