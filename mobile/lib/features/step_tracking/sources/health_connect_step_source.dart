import 'dart:io';
import 'package:health/health.dart';
import '../services/health_client.dart';
import '../services/health_permission_service.dart';
import 'step_source.dart';

class HealthConnectStepSource implements StepSource {
  final _permissions = HealthPermissionService();
  @override
  String get id => 'health_connect';
  @override
  Future<bool> isAvailable() async => Platform.isAndroid &&
      await healthClient.getHealthConnectSdkStatus() ==
          HealthConnectSdkStatus.sdkAvailable;
  @override
  Future<bool> hasPermission() => _permissions.hasStepsPermission();
  @override
  Future<bool> requestPermission() => _permissions.requestStepsPermission();
  @override
  Future<int?> readSteps(DateTime start, DateTime end) =>
      healthClient.getTotalStepsInInterval(start, end);
}
