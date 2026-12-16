import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/route_snapshot.dart';

/// The map uses normalized coordinates; distances are independent of pixels.
class JourneyMap extends StatelessWidget {
  const JourneyMap({super.key, required this.route, required this.points,
    required this.projection, this.onPoint, this.onExpand});
  final Journey route;
  final List<JourneyPoint> points;
  final RouteProjection projection;
  final ValueChanged<JourneyPoint>? onPoint;
  final VoidCallback? onExpand;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: route.mapWidth / route.mapHeight,
    child: LayoutBuilder(builder: (context, constraints) {
      final size = Size(constraints.maxWidth, constraints.maxHeight);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          if (onPoint == null || points.isEmpty) { onExpand?.call(); return; }
          JourneyPoint? nearest;
          var distance = 18.0;
          for (final p in points) {
            final d = (details.localPosition - mapOffset(p.position, size)).distance;
            if (d < distance) { distance = d; nearest = p; }
          }
          if (nearest != null) { onPoint!(nearest); } else { onExpand?.call(); }
        },
        child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Color(0xFF163B32)),
          if (route.mapImageUrl?.startsWith('assets/') == true)
            Image.asset(route.mapImageUrl!, fit: BoxFit.fill,
              errorBuilder: (_, __, ___) => const Center(child: Text('Карта недоступна'))),
          CustomPaint(painter: JourneyPathPainter(points, projection)),
          if (onExpand != null) Positioned(right: 8, bottom: 8,
            child: Material(color: const Color(0xDD092820), borderRadius: BorderRadius.circular(10),
              child: IconButton(tooltip: 'Развернуть карту', onPressed: onExpand,
                icon: const Icon(Icons.fullscreen, color: Colors.white)))),
        ]),
      );
    }),
  );
}

Offset mapOffset(RouteCoordinate p, Size size) => Offset(p.x * size.width, p.y * size.height);

/// Fraction of the incoming segment reached, measured in actual kilometres.
double segmentFraction(double distance, double start, double end) =>
    end <= start ? (distance >= end ? 1.0 : 0.0) :
    ((distance - start) / (end - start)).clamp(0.0, 1.0).toDouble();

class JourneyPathPainter extends CustomPainter {
  JourneyPathPainter(this.points, this.projection);
  final List<JourneyPoint> points;
  final RouteProjection projection;
  static const mint = Color(0xFF58E7B4), cream = Color(0xFFE6D9A6),
      dark = Color(0xFF14392D), provisional = Color(0xFFB9F5D6);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final width = (size.width / 180).clamp(1.6, 5.0).toDouble();
    Paint line(Color color, double w) => Paint()..color = color..strokeWidth = w
      ..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    var current = mapOffset(points.first.position, size);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final start = mapOffset(a.position, size);
      final path = Path()..moveTo(start.dx, start.dy);
      for (final coordinate in [...b.pathGeometry, b.position]) {
        final p = mapOffset(coordinate, size);
        path.lineTo(p.dx, p.dy);
      }
      for (final metric in path.computeMetrics()) {
        final length = metric.length;
        final done = length * segmentFraction(projection.distance, a.distanceFromStart, b.distanceFromStart);
        final confirmed = math.min(done, length * segmentFraction(projection.route.progressDistance,
          a.distanceFromStart, b.distanceFromStart));
        canvas.drawPath(path, line(dark.withAlpha(160), width + 1.8));
        for (var at = done; at < length; at += width * 4) {
          canvas.drawPath(metric.extractPath(at, math.min(length, at + width * 2)), line(cream, width));
        }
        if (confirmed > 0) canvas.drawPath(metric.extractPath(0, confirmed), line(mint, width));
        if (done > confirmed) canvas.drawPath(metric.extractPath(confirmed, done), line(provisional, width));
        if (done > 0) current = metric.getTangentForOffset(done)?.position ?? current;
      }
    }
    final radius = (size.width / 120).clamp(2.7, 7.0).toDouble();
    for (final p in points) {
      final center = mapOffset(p.position, size);
      final color = p.confirmed ? mint : projection.reached(p) ? provisional : cream;
      canvas.drawCircle(center, radius + 1, Paint()..color = dark);
      canvas.drawCircle(center, radius, Paint()..color = color);
      if (!projection.reached(p)) canvas.drawCircle(center, radius * .55, Paint()..color = dark);
    }
    canvas.drawCircle(current, radius + 3, Paint()..color = dark);
    canvas.drawCircle(current, radius + 2, line(projection.provisional ? provisional : mint, 1.6));
    canvas.drawCircle(current, radius * .65, Paint()..color = Colors.white);
  }
  @override
  bool shouldRepaint(covariant JourneyPathPainter oldDelegate) =>
    oldDelegate.points != points || oldDelegate.projection != projection;
}
