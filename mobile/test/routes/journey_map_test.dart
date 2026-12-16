import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/routes/models/route_snapshot.dart';
import 'package:mobile/features/routes/widgets/journey_map.dart';
import 'route_snapshot_test.dart' as fixtures;

void main() {
  test('normalized positions retain their relative location at any size', () {
    final p = RouteCoordinate(.25, .75);
    expect(mapOffset(p, const Size(1536, 1024)), const Offset(384, 768));
    expect(mapOffset(p, const Size(384, 256)), const Offset(96, 192));
  });
  test('segment interpolation uses actual distance and clamps endpoints', () {
    expect(segmentFraction(100, 113, 121), 0);
    expect(segmentFraction(117, 113, 121), .5);
    expect(segmentFraction(121, 113, 121), 1);
    expect(segmentFraction(200, 113, 121), 1);
    expect(segmentFraction(0, 0, 0), 1);
  });
  testWidgets('map preserves aspect ratio and point hit testing', (tester) async {
    final snapshot = RouteSnapshot.fromJson(fixtures.fixture());
    final points = snapshot.pointsFor(1);
    JourneyPoint? tapped;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 300,
      child: JourneyMap(route: snapshot.selected, points: points,
        projection: snapshot.project(7, []), onPoint: (p) => tapped = p))))));
    final rect = tester.getRect(find.byType(JourneyMap));
    expect(rect.width / rect.height, closeTo(1.5, .001));
    await tester.tapAt(rect.topLeft + mapOffset(points.first.position, rect.size));
    expect(tapped?.id, points.first.id);
    expect(tester.takeException(), isNull);
  });
}
