import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/routes/models/route_snapshot.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';

Map<String, dynamic> fixture({int steps = 1200, double distance = 1,
  String status = 'in_progress', int selected = 1}) => {
  'selectedRouteId': selected, 'stepLengthCm': 65,
  'routes': [for (final id in [1, 2]) {
    'id': id, 'code': 'route$id', 'name': 'Route $id', 'routeType': 'main',
    'totalDistance': 3, 'mapWidth': 1536, 'mapHeight': 1024,
    'defaultRoute': id == 1, 'selected': id == selected,
    'creditedSteps': id == 1 ? steps : 0,
    'progressDistance': id == 1 ? distance : 0,
    'distanceCm': id == 1 ? (distance * 100000).round() : 0,
    'status': id == 1 ? status : 'in_progress',
  }],
  'points': [for (final id in [1, 2]) for (var order = 1; order <= 3; order++) {
    'id': id * 10 + order, 'routeId': id, 'code': 'p$order', 'name': 'Point $order',
    'pointOrder': order, 'pointType': 'location', 'distanceFromStart': [0, 2, 3][order-1],
    'positionX': 0.1 * order, 'positionY': 0.5,
    'pathGeometry': order == 2 ? [{'x': 0.15, 'y': 0.4}] : [],
    'unlockedAt': order == 1 ? '2026-12-14T00:00:00Z' : null,
  }],
  'days': [{'stepDate': '2026-12-14', 'processedSteps': 1200}],
};
DailySteps day(int count, {int owner = 7, String date = '2026-12-14', int? ack}) => DailySteps(
  userId: owner, date: date, count: count, updatedAt: DateTime.utc(2026, 12, 14),
  source: 'health_connect', syncedStepCount: ack);

void main() {
  test('global watermark prevents duplicate credit, including acknowledged local steps', () {
    final s = RouteSnapshot.fromJson(fixture());
    expect(s.project(7, [day(1200)]).distance, 1);
    expect(s.project(7, [day(2400, ack: 2400)]).distance, 1.78);
    expect(s.project(7, [day(600)]).distance, 1);
  });
  test('new days and account isolation', () {
    final s = RouteSnapshot.fromJson(fixture());
    final p = s.project(7, [day(1200), day(1200, date: '2026-12-13'), day(99999, owner: 8)]);
    expect(p.distance, 1.78);
    expect(p.additionalSteps, 1200);
    expect(p.reached(s.pointsFor(1)[1]), isFalse);
    expect(p.reached(s.pointsFor(2)[0]), isFalse);
    expect(s.pointsFor(1)[1].confirmed, isFalse);
    expect(s.pointsFor(1)[1].pathGeometry.single.x, 0.15);
  });
  test('switch preserves global watermark and credits only selected route', () {
    final s = RouteSnapshot.fromJson(fixture(selected: 2));
    expect(s.project(7, [day(2400)]).distance, 0.78);
    expect(s.routes.first.progressDistance, 1);
  });
  test('completion cap and no projection on completed journey', () {
    final s = RouteSnapshot.fromJson(fixture());
    expect(s.project(7, [day(100000)]).distance, 3);
    final completed = RouteSnapshot.fromJson(fixture(steps: 3600, distance: 3, status: 'completed'));
    expect(completed.project(7, [day(100000)]).additionalSteps, 0);
  });
  test('uncertain selection freezes projection but retains confirmed points', () {
    final s = RouteSnapshot.fromJson(fixture());
    final p = s.project(7, [day(99999)], selectionUncertain: true);
    expect(p.distance, 1);
    expect(p.reached(s.pointsFor(1).first), isTrue);
    expect(p.reached(s.pointsFor(1)[1]), isFalse);
  });
  test('fractional distance is truncated and not rounded up', () {
    final s = RouteSnapshot.fromJson(fixture());
    expect(s.project(7, [day(2738)]).distance, 1.999);
    expect(s.project(7, [day(2738)]).reached(s.pointsFor(1)[1]), isFalse);
  });
  test('old cached snapshot preserves distance and applies 65 cm to pending steps', () {
    final j = fixture()..remove('stepLengthCm');
    j['stepsPerKilometer'] = 1200;
    for (final route in j['routes'] as List) {
      (route as Map).remove('distanceCm');
    }
    final s = RouteSnapshot.fromJson(j);
    expect(s.project(7, [day(1202)]).distance, 1.001);
  });
  test('invalid snapshot rejected', () {
    final j = fixture()..['selectedRouteId'] = 999;
    expect(() => RouteSnapshot.fromJson(j), throwsFormatException);
  });
}
