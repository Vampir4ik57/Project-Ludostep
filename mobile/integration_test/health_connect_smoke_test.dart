import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/features/step_tracking/sources/health_connect_step_source.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Real Health Connect reads today with existing permission', (_) async {
    final source = HealthConnectStepSource();
    expect(await source.isAvailable(), isTrue, reason: 'Health Connect must be available on this test phone');
    expect(await source.hasPermission(), isTrue, reason: 'Grant LudoStep step permission before running this test');
    final now = DateTime.now();
    final count = await source.readSteps(DateTime(now.year, now.month, now.day), now);
    expect(count, isNotNull, reason: 'Ensure Health Connect contains step data for today');
    expect(count!, greaterThanOrEqualTo(0));
  });
}
