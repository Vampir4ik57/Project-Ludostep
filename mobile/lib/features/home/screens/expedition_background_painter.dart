import 'dart:math' as math;

import 'package:flutter/material.dart';

const Color _expeditionAmber = Color(0xFFD9A96E);
const Color _expeditionMintBright = Color(0xFF83EBC0);

// ==============================================
// EXPEDITION MAP BACKGROUND
// ==============================================

class ExpeditionBackgroundPainter extends CustomPainter
{
  const ExpeditionBackgroundPainter();

  // Draws a soft radial light without a hard boundary.
  void _drawGlow(
    Canvas canvas,
    Offset center,
    double radius,
    Color color,
    double opacity,
  )
  {
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: opacity),
          color.withValues(alpha: opacity * 0.48),
          Colors.transparent,
        ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(rect);

    canvas.drawCircle(center, radius, paint);
  }

  // Creates an irregular closed contour, similar to a topographic line.
  Path _contourPath(
    Offset center,
    double rx,
    double ry,
    double phase,
  )
  {
    final a = math.sin(phase) * 0.08;
    final b = math.cos(phase * 1.3) * 0.07;

    return Path()
      ..moveTo(center.dx + rx * (0.10 + a), center.dy - ry)
      ..cubicTo(
        center.dx + rx * (0.66 + b), center.dy - ry * 1.12,
        center.dx + rx * 1.12, center.dy - ry * 0.45,
        center.dx + rx * 0.86, center.dy + ry * 0.12,
      )
      ..cubicTo(
        center.dx + rx * 0.72, center.dy + ry * 0.78,
        center.dx + rx * 0.18, center.dy + ry * 1.10,
        center.dx - rx * 0.34, center.dy + ry * 0.78,
      )
      ..cubicTo(
        center.dx - rx * 1.02, center.dy + ry * 0.48,
        center.dx - rx * 1.10, center.dy - ry * 0.25,
        center.dx - rx * 0.60, center.dy - ry * 0.72,
      )
      ..cubicTo(
        center.dx - rx * 0.36, center.dy - ry * 0.95,
        center.dx - rx * 0.05, center.dy - ry * 0.91,
        center.dx + rx * (0.10 + a), center.dy - ry,
      )
      ..close();
  }

  void _drawContourGroup(
    Canvas canvas,
    Offset center,
    double baseRadiusX,
    double baseRadiusY,
    int count, {
    double opacity = 0.052,
  })
  {
    final paint = Paint()
      ..color = const Color(0xFF9AC9A9).withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85;

    for (int i = 0; i < count; i++)
    {
      final scale = 1.0 - i * 0.15;
      final path = _contourPath(
        center,
        baseRadiusX * scale,
        baseRadiusY * scale,
        i * 0.8,
      );
      canvas.drawPath(path, paint);
    }
  }

  // Dotted hiking path, drawn as small spaced markers.
  void _drawDottedRoute(
    Canvas canvas,
    Path route,
    Color color,
  )
  {
    final guidePaint = Paint()
      ..color = color.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    canvas.drawPath(route, guidePaint);

    final dotPaint = Paint()..color = color.withValues(alpha: 0.48);

    for (final metric in route.computeMetrics())
    {
      for (double distance = 0; distance < metric.length; distance += 12)
      {
        final tangent = metric.getTangentForOffset(distance);
        if (tangent == null) continue;
        canvas.drawCircle(tangent.position, 1.35, dotPaint);
      }
    }
  }

  // Open, flowing terrain lines add depth and direction to the map.
  // They are intentionally translucent so the step ring and cards stay readable.
  void _drawTerrainLines(Canvas canvas, Size size)
  {
    final mainPaint = Paint()
      ..color = const Color(0xFF9AC9A9).withValues(alpha: 0.070)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.95
      ..strokeCap = StrokeCap.round;

    final finePaint = Paint()
      ..color = const Color(0xFF83B99A).withValues(alpha: 0.048)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..strokeCap = StrokeCap.round;

    final w = size.width;
    final h = size.height;

    // Broad lines flowing horizontally, with different bends and slopes.
    final flowingLines = <Path>[
      Path()
        ..moveTo(w * -0.08, h * 0.145)
        ..cubicTo(w * 0.12, h * 0.055, w * 0.25, h * 0.205, w * 0.43, h * 0.17)
        ..cubicTo(w * 0.62, h * 0.135, w * 0.79, h * 0.055, w * 1.08, h * 0.125),
      Path()
        ..moveTo(w * -0.10, h * 0.235)
        ..cubicTo(w * 0.12, h * 0.145, w * 0.26, h * 0.29, w * 0.45, h * 0.255)
        ..cubicTo(w * 0.64, h * 0.22, w * 0.82, h * 0.13, w * 1.10, h * 0.205),
      Path()
        ..moveTo(w * -0.08, h * 0.385)
        ..cubicTo(w * 0.13, h * 0.305, w * 0.25, h * 0.425, w * 0.42, h * 0.385)
        ..cubicTo(w * 0.60, h * 0.345, w * 0.76, h * 0.265, w * 1.08, h * 0.335),
      Path()
        ..moveTo(w * 1.09, h * 0.455)
        ..cubicTo(w * 0.88, h * 0.385, w * 0.77, h * 0.50, w * 0.60, h * 0.485)
        ..cubicTo(w * 0.40, h * 0.465, w * 0.27, h * 0.585, w * -0.08, h * 0.535),
      Path()
        ..moveTo(w * -0.08, h * 0.655)
        ..cubicTo(w * 0.15, h * 0.565, w * 0.31, h * 0.70, w * 0.50, h * 0.665)
        ..cubicTo(w * 0.69, h * 0.63, w * 0.84, h * 0.545, w * 1.08, h * 0.615),
      Path()
        ..moveTo(w * 0.02, h * 0.785)
        ..cubicTo(w * 0.23, h * 0.705, w * 0.39, h * 0.825, w * 0.56, h * 0.785)
        ..cubicTo(w * 0.74, h * 0.745, w * 0.88, h * 0.685, w * 1.08, h * 0.735),
    ];

    for (final line in flowingLines)
    {
      canvas.drawPath(line, mainPaint);
    }

    // Diagonal crossings make the terrain feel less like parallel stripes.
    final crossingLines = <Path>[
      Path()
        ..moveTo(w * 0.10, h * -0.035)
        ..cubicTo(w * 0.23, h * 0.115, w * 0.14, h * 0.225, w * 0.34, h * 0.345)
        ..cubicTo(w * 0.47, h * 0.425, w * 0.39, h * 0.515, w * 0.55, h * 0.605),
      Path()
        ..moveTo(w * 0.92, h * -0.025)
        ..cubicTo(w * 0.78, h * 0.12, w * 0.88, h * 0.245, w * 0.69, h * 0.36)
        ..cubicTo(w * 0.57, h * 0.44, w * 0.66, h * 0.535, w * 0.48, h * 0.625),
      Path()
        ..moveTo(w * -0.06, h * 0.49)
        ..cubicTo(w * 0.16, h * 0.555, w * 0.20, h * 0.675, w * 0.39, h * 0.735)
        ..cubicTo(w * 0.53, h * 0.78, w * 0.54, h * 0.875, w * 0.72, h * 1.035),
      Path()
        ..moveTo(w * 1.06, h * 0.50)
        ..cubicTo(w * 0.84, h * 0.575, w * 0.80, h * 0.69, w * 0.62, h * 0.75)
        ..cubicTo(w * 0.48, h * 0.80, w * 0.47, h * 0.885, w * 0.29, h * 1.035),
    ];

    for (final line in crossingLines)
    {
      canvas.drawPath(line, finePaint);
    }
  }

  void _drawWaypoint(
    Canvas canvas,
    Offset center,
    double scale,
  )
  {
    final outerPaint = Paint()
      ..color = _expeditionAmber.withValues(alpha: 0.12)
      ..style = PaintingStyle.fill;

    final ringPaint = Paint()
      ..color = _expeditionAmber.withValues(alpha: 0.40)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final centerPaint = Paint()
      ..color = _expeditionAmber.withValues(alpha: 0.72);

    canvas.drawCircle(center, 8 * scale, outerPaint);
    canvas.drawCircle(center, 4.2 * scale, ringPaint);
    canvas.drawCircle(center, 1.5 * scale, centerPaint);
  }

  void _drawCompass(
    Canvas canvas,
    Offset center,
    double radius,
  )
  {
    final linePaint = Paint()
      ..color = _expeditionAmber.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;

    final softPaint = Paint()
      ..color = _expeditionAmber.withValues(alpha: 0.055)
      ..style = PaintingStyle.fill;

    canvas.drawCircle(center, radius, linePaint);
    canvas.drawCircle(center, radius * 0.72, linePaint);

    for (int i = 0; i < 8; i++)
    {
      final angle = -math.pi / 2 + i * math.pi / 4;
      final inner = radius * 0.28;
      final outer = radius * (i.isEven ? 0.83 : 0.65);

      final start = Offset(
        center.dx + math.cos(angle) * inner,
        center.dy + math.sin(angle) * inner,
      );

      final end = Offset(
        center.dx + math.cos(angle) * outer,
        center.dy + math.sin(angle) * outer,
      );

      canvas.drawLine(start, end, linePaint);
    }

    final north = Path()
      ..moveTo(center.dx, center.dy - radius * 0.72)
      ..lineTo(center.dx - radius * 0.12, center.dy + radius * 0.08)
      ..lineTo(center.dx, center.dy - radius * 0.08)
      ..lineTo(center.dx + radius * 0.12, center.dy + radius * 0.08)
      ..close();

    canvas.drawPath(north, softPaint);
    canvas.drawCircle(center, radius * 0.09, linePaint);
  }

  void _drawMountains(Canvas canvas, Size size)
  {
    // The lower ridges are deliberately very subtle so they
    // enrich the atmosphere without competing with the cards.
    final farRidge = Path()
      ..moveTo(0, size.height * 0.91)
      ..cubicTo(
        size.width * 0.12,
        size.height * 0.88,
        size.width * 0.18,
        size.height * 0.84,
        size.width * 0.31,
        size.height * 0.89,
      )
      ..cubicTo(
        size.width * 0.46,
        size.height * 0.94,
        size.width * 0.56,
        size.height * 0.84,
        size.width * 0.69,
        size.height * 0.88,
      )
      ..cubicTo(
        size.width * 0.83,
        size.height * 0.92,
        size.width * 0.91,
        size.height * 0.86,
        size.width,
        size.height * 0.89,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final farPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0x181B4936),
          Color(0x33101F19),
        ],
      ).createShader(
        Rect.fromLTWH(
          0,
          size.height * 0.84,
          size.width,
          size.height * 0.16,
        ),
      );

    canvas.drawPath(farRidge, farPaint);

    final nearRidge = Path()
      ..moveTo(0, size.height * 0.95)
      ..cubicTo(
        size.width * 0.18,
        size.height * 0.91,
        size.width * 0.29,
        size.height * 0.98,
        size.width * 0.45,
        size.height * 0.94,
      )
      ..cubicTo(
        size.width * 0.62,
        size.height * 0.90,
        size.width * 0.78,
        size.height * 0.98,
        size.width,
        size.height * 0.93,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final nearPaint = Paint()
      ..color = const Color(0xFF06150F).withValues(alpha: 0.22);

    canvas.drawPath(nearRidge, nearPaint);
  }

  @override
  void paint(Canvas canvas, Size size)
  {
    final bounds = Offset.zero & size;

    // 1. Deep forest base.
    final basePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF092219),
          Color(0xFF103022),
          Color(0xFF102D21),
          Color(0xFF092018),
        ],
        stops: [0.0, 0.33, 0.70, 1.0],
      ).createShader(bounds);

    canvas.drawRect(bounds, basePaint);

    // 2. Soft light is now centered behind the large ring,
    // not above it. This gives the entire upper area depth.
    _drawGlow(
      canvas,
      Offset(size.width * 0.50, size.height * 0.31),
      size.width * 0.76,
      const Color(0xFF329968),
      0.22,
    );

    // A very restrained warm glow near the top edge.
    _drawGlow(
      canvas,
      Offset(size.width * 0.50, size.height * 0.075),
      size.width * 0.48,
      const Color(0xFFC49A68),
      0.035,
    );

    // 3. Upper topographic contours frame the ring from both sides.
    // They stay in the side margins, leaving the central reading area clean.
    _drawContourGroup(
      canvas,
      Offset(size.width * -0.115, size.height * 0.185),
      size.width * 0.245,
      size.height * 0.105,
      6,
      opacity: 0.058,
    );

    _drawContourGroup(
      canvas,
      Offset(size.width * 1.115, size.height * 0.205),
      size.width * 0.245,
      size.height * 0.105,
      6,
      opacity: 0.058,
    );

    // Additional contour groups continue lower down the map.
    _drawContourGroup(
      canvas,
      Offset(size.width * -0.06, size.height * 0.43),
      size.width * 0.28,
      size.height * 0.105,
      5,
      opacity: 0.052,
    );

    _drawContourGroup(
      canvas,
      Offset(size.width * 1.04, size.height * 0.58),
      size.width * 0.24,
      size.height * 0.105,
      5,
      opacity: 0.052,
    );

    _drawContourGroup(
      canvas,
      Offset(size.width * 0.18, size.height * 0.77),
      size.width * 0.19,
      size.height * 0.065,
      4,
      opacity: 0.043,
    );

    // 4. Additional terrain strokes cross the map in several directions.
    _drawTerrainLines(canvas, size);

    // 5. Expedition trail on the left. It begins in the upper
    // map area and winds down the edge, beside the ring.
    final leftRoute = Path()
      ..moveTo(size.width * 0.075, size.height * 0.085)
      ..cubicTo(
        size.width * 0.025,
        size.height * 0.16,
        size.width * 0.12,
        size.height * 0.205,
        size.width * 0.065,
        size.height * 0.275,
      )
      ..cubicTo(
        size.width * 0.015,
        size.height * 0.345,
        size.width * 0.105,
        size.height * 0.385,
        size.width * 0.055,
        size.height * 0.445,
      )
      ..cubicTo(
        size.width * 0.015,
        size.height * 0.51,
        size.width * 0.16,
        size.height * 0.55,
        size.width * 0.15,
        size.height * 0.64,
      )
      ..cubicTo(
        size.width * 0.14,
        size.height * 0.70,
        size.width * 0.035,
        size.height * 0.72,
        size.width * 0.025,
        size.height * 0.78,
      );

    _drawDottedRoute(
      canvas,
      leftRoute,
      _expeditionAmber,
    );

    // A second trail balances the composition on the right.
    final rightRoute = Path()
      ..moveTo(size.width * 0.925, size.height * 0.105)
      ..cubicTo(
        size.width * 0.98,
        size.height * 0.17,
        size.width * 0.885,
        size.height * 0.215,
        size.width * 0.94,
        size.height * 0.285,
      )
      ..cubicTo(
        size.width * 0.99,
        size.height * 0.35,
        size.width * 0.895,
        size.height * 0.405,
        size.width * 0.955,
        size.height * 0.475,
      )
      ..cubicTo(
        size.width * 1.01,
        size.height * 0.54,
        size.width * 0.87,
        size.height * 0.595,
        size.width * 0.89,
        size.height * 0.68,
      );

    _drawDottedRoute(
      canvas,
      rightRoute,
      _expeditionMintBright,
    );

    // 6. Waypoints make the trails read as an expedition route.
    _drawWaypoint(
      canvas,
      Offset(size.width * 0.065, size.height * 0.275),
      0.85,
    );

    _drawWaypoint(
      canvas,
      Offset(size.width * 0.94, size.height * 0.285),
      0.85,
    );

    _drawWaypoint(
      canvas,
      Offset(size.width * 0.15, size.height * 0.64),
      0.9,
    );

    _drawWaypoint(
      canvas,
      Offset(size.width * 0.89, size.height * 0.68),
      0.8,
    );

    // 7. A small compass sits in the empty space between the header buttons.
    _drawCompass(
      canvas,
      Offset(size.width * 0.50, size.height * 0.067),
      size.width * 0.034,
    );

    // 8. Distant mountain silhouettes anchor the lower part of the map.
    _drawMountains(canvas, size);

    // 9. Very light edge falloff for depth.
    final vignettePaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment.center,
        radius: 1.12,
        colors: [
          Colors.transparent,
          Color(0x26000000),
        ],
        stops: [0.55, 1.0],
      ).createShader(bounds);

    canvas.drawRect(bounds, vignettePaint);
  }

  @override
  bool shouldRepaint(
    covariant ExpeditionBackgroundPainter oldDelegate,
  )
  {
    return false;
  }
}

