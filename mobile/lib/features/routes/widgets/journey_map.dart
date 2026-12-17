import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/route_snapshot.dart';

/// The map uses normalized coordinates; distances are independent of pixels.
class JourneyMap extends StatefulWidget {
  const JourneyMap({super.key, required this.route, required this.points,
    required this.projection, this.onPoint, this.onInteractionChanged, this.selectedPointId});
  final Journey route;
  final int? selectedPointId;
  final List<JourneyPoint> points;
  final RouteProjection projection;
  final ValueChanged<JourneyPoint>? onPoint;
  final ValueChanged<bool>? onInteractionChanged;

  @override
  State<JourneyMap> createState() => _JourneyMapState();
}

class _JourneyMapState extends State<JourneyMap> {
  final _transform = TransformationController();
  final _pointers = <int>{};

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent event) {
    if (_pointers.add(event.pointer) && _pointers.length == 1) {
      widget.onInteractionChanged?.call(true);
    }
  }

  void _up(PointerEvent event) {
    if (_pointers.remove(event.pointer) && _pointers.isEmpty) {
      widget.onInteractionChanged?.call(false);
    }
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: widget.route.mapWidth / widget.route.mapHeight,
    child: LayoutBuilder(builder: (context, constraints) {
      final size = Size(constraints.maxWidth, constraints.maxHeight);
      return Listener(
        onPointerDown: _down, onPointerUp: _up, onPointerCancel: _up,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            JourneyPoint? nearest;
            var distance = 18.0;
            for (final p in widget.points) {
              final center = MatrixUtils.transformPoint(_transform.value, mapOffset(p.position, size));
              final d = (details.localPosition - center).distance;
              if (d < distance) { distance = d; nearest = p; }
            }
            if (nearest != null) widget.onPoint?.call(nearest);
          },
          child: Stack(fit: StackFit.expand, children: [
            InteractiveViewer(
              transformationController: _transform,
              minScale: 1, maxScale: 8,
              child: SizedBox.fromSize(size: size, child: Stack(fit: StackFit.expand, children: [
                const ColoredBox(color: Color(0xFF163B32)),
                if (widget.route.mapImageUrl?.startsWith('assets/') == true)
                  Image.asset(widget.route.mapImageUrl!, fit: BoxFit.fill,
                    errorBuilder: (_, __, ___) => const Center(child: Text('Карта недоступна'))),
              ])),
            ),
            IgnorePointer(child: CustomPaint(painter: JourneyPathPainter(
              widget.points, widget.projection, transformation: _transform, selectedPointId: widget.selectedPointId))),
          ]),
        ),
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
  JourneyPathPainter(this.points, this.projection, {this.transformation, this.selectedPointId})
      : super(repaint: transformation);
  final TransformationController? transformation;
  final int? selectedPointId;
  Offset _position(RouteCoordinate p, Size size) {
    final offset = mapOffset(p, size);
    final matrix = transformation?.value;
    return matrix == null ? offset : MatrixUtils.transformPoint(matrix, offset);
  }
  final List<JourneyPoint> points;
  final RouteProjection projection;
  static const mint = Color(0xFF58E7B4), cream = Color(0xFFE6D9A6),
      dark = Color(0xFF14392D), provisional = Color(0xFFB9F5D6);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    const width = 2.0;
    Paint line(Color color, double w) => Paint()..color = color..strokeWidth = w
      ..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    var current = _position(points.first.position, size);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final start = _position(a.position, size);
      final path = Path()..moveTo(start.dx, start.dy);
      for (final coordinate in [...b.pathGeometry, b.position]) {
        final p = _position(coordinate, size);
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
    const radius = 3.5;
    for (final p in points) {
      final center = _position(p.position, size);
      final color = p.confirmed ? mint : projection.reached(p) ? provisional : cream;
      if (p.id == selectedPointId) {
        canvas.drawCircle(center, 15, Paint()..color = color.withAlpha(40));
        canvas.drawCircle(center, 11, Paint()..color = color.withAlpha(90));
        canvas.drawCircle(center, 7, Paint()..color = dark);
        canvas.drawCircle(center, 3.5, Paint()..color = color);
        continue;
      }
      canvas.drawCircle(center, radius + 1, Paint()..color = dark);
      canvas.drawCircle(center, radius, Paint()..color = color);
      if (!projection.reached(p)) canvas.drawCircle(center, radius * .55, Paint()..color = dark);
    }
    final pinColor = projection.provisional ? provisional : mint;
    final head = current - const Offset(0, 18);
    final pin = Path()..moveTo(current.dx, current.dy)
      ..cubicTo(current.dx - 4, current.dy - 7, head.dx - 10, head.dy + 5, head.dx - 10, head.dy)
      ..arcTo(Rect.fromCircle(center: head, radius: 10), math.pi, math.pi, false)
      ..cubicTo(head.dx + 10, head.dy + 5, current.dx + 4, current.dy - 7, current.dx, current.dy)
      ..close();
    canvas.drawPath(pin, Paint()..color = pinColor);
    canvas.drawPath(pin, line(const Color(0xFFCBF8E8), 1.5));
    canvas.drawCircle(head, 4, Paint()..color = const Color(0xFFCBF8E8));
    canvas.restore();
  }
  @override
  bool shouldRepaint(covariant JourneyPathPainter oldDelegate) =>
    oldDelegate.points != points || oldDelegate.projection != projection ||
    oldDelegate.transformation != transformation || oldDelegate.selectedPointId != selectedPointId;
}
