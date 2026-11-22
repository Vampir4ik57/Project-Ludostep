import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

class AppPageRoute<T> extends PageRouteBuilder<T>
{
  AppPageRoute({
    required WidgetBuilder builder,
  }) : super(
    opaque: false,

    pageBuilder: (
      context,
      animation,
      secondaryAnimation,
    )
    {
      return builder(context);
    },

    transitionDuration: const Duration(
      milliseconds: 900,
    ),

    reverseTransitionDuration: const Duration(
      milliseconds: 750,
    ),

    transitionsBuilder: (
      context,
      animation,
      secondaryAnimation,
      child,
    )
    {
      return AnimatedBuilder(
        animation: Listenable.merge([
          animation,
          secondaryAnimation,
        ]),

        builder: (context, _)
        {
          final enterProgress = animation.value
              .clamp(0.0, 1.0)
              .toDouble();

          final coverProgress = secondaryAnimation.value
              .clamp(0.0, 1.0)
              .toDouble();

          // Появление или закрытие портала.
          if (animation.status != AnimationStatus.completed)
          {
            final progress = Curves.easeInOutCubic.transform(
              enterProgress,
            );

            return Stack(
              fit: StackFit.expand,

              children: [
                // Раскрытие нового экрана.
                ClipPath(
                  clipper: _PortalRevealClipper(
                    progress: progress,
                  ),

                  child: child,
                ),

                // Энергетические эффекты портала.
                IgnorePointer(
                  child: CustomPaint(
                    painter: _PortalGlowPainter(
                      progress: progress,
                    ),
                  ),
                ),
              ],
            );
          }

          // Предыдущий экран уходит на задний план.
          if (coverProgress > 0)
          {
            final progress = Curves.easeInOutCubic.transform(
              coverProgress,
            );

            final scale = 1.0 - 0.035 * progress;

            final opacity = 1.0 - 0.12 * progress;

            return Transform.scale(
              scale: scale,

              child: Stack(
                fit: StackFit.expand,

                children: [
                  Opacity(
                    opacity: opacity,
                    child: child,
                  ),

                  Positioned.fill(
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: Colors.black.withValues(
                          alpha: 0.16 * progress,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }

          return child;
        },
      );
    },
  );
}


// =====================================================
// КРУГОВОЕ РАСКРЫТИЕ ПОРТАЛА
// =====================================================

class _PortalRevealClipper extends CustomClipper<Path>
{
  final double progress;

  _PortalRevealClipper({
    required this.progress,
  });

  @override
  Path getClip(Size size)
  {
    final center = Offset(
      size.width * 0.5,
      size.height * 0.78,
    );

    final farthestX = math.max(
      center.dx,
      size.width - center.dx,
    );

    final farthestY = math.max(
      center.dy,
      size.height - center.dy,
    );

    final maxRadius = math.sqrt(
      farthestX * farthestX +
      farthestY * farthestY,
    );

    final radius = maxRadius * progress;

    return Path()
      ..addOval(
        Rect.fromCircle(
          center: center,
          radius: radius,
        ),
      );
  }

  @override
  bool shouldReclip(
    covariant _PortalRevealClipper oldClipper,
  )
  {
    return oldClipper.progress != progress;
  }
}


// =====================================================
// СВЕЧЕНИЕ И ЭНЕРГЕТИЧЕСКИЕ ЭФФЕКТЫ
// =====================================================

class _PortalGlowPainter extends CustomPainter
{
  final double progress;

  _PortalGlowPainter({
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size)
  {
    final center = Offset(
      size.width * 0.5,
      size.height * 0.78,
    );

    final farthestX = math.max(
      center.dx,
      size.width - center.dx,
    );

    final farthestY = math.max(
      center.dy,
      size.height - center.dy,
    );

    final maxRadius = math.sqrt(
      farthestX * farthestX +
      farthestY * farthestY,
    );

    final radius = maxRadius * progress;

    final fade = (1.0 - progress)
        .clamp(0.0, 1.0)
        .toDouble();

    // 1. Центральное свечение.
    _drawCentralGlow(
      canvas,
      center,
      fade,
      progress,
    );

    // 2. Внешнее свечение портала.
    if (radius > 2)
    {
      _drawOuterGlow(
        canvas,
        center,
        radius,
        fade,
      );
    }

    // 3. Несколько энергетических колец.
    if (radius > 8)
    {
      _drawEnergyRings(
        canvas,
        center,
        radius,
        fade,
      );
    }

    // 4. Вращающиеся энергетические дуги.
    if (radius > 20)
    {
      _drawEnergyArcs(
        canvas,
        center,
        radius,
        fade,
        progress,
      );
    }

    // 5. Светящиеся частицы.
    _drawParticles(
      canvas,
      center,
      progress,
      fade,
    );
  }


  // ===================================================
  // ЦЕНТРАЛЬНОЕ СВЕЧЕНИЕ
  // ===================================================

  void _drawCentralGlow(
    Canvas canvas,
    Offset center,
    double fade,
    double progress,
  )
  {
    if (fade <= 0)
    {
      return;
    }

    final glowRadius = 65 + progress * 100;

    final rect = Rect.fromCircle(
      center: center,
      radius: glowRadius,
    );

    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          AppColors.mint.withValues(
            alpha: 0.35 * fade,
          ),

          AppColors.primaryBlue.withValues(
            alpha: 0.16 * fade,
          ),

          Colors.transparent,
        ],

        stops: const [
          0.0,
          0.45,
          1.0,
        ],
      ).createShader(rect);

    canvas.drawCircle(
      center,
      glowRadius,
      glowPaint,
    );
  }


  // ===================================================
  // ВНЕШНЕЕ СВЕЧЕНИЕ
  // ===================================================

  void _drawOuterGlow(
    Canvas canvas,
    Offset center,
    double radius,
    double fade,
  )
  {
    final glowPaint = Paint()
      ..color = AppColors.mint.withValues(
        alpha: 0.45 * fade,
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 20
      ..maskFilter = const MaskFilter.blur(
        BlurStyle.normal,
        18,
      );

    canvas.drawCircle(
      center,
      radius,
      glowPaint,
    );

    // Второй слой свечения.
    final secondGlow = Paint()
      ..color = AppColors.primaryBlue.withValues(
        alpha: 0.25 * fade,
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 36
      ..maskFilter = const MaskFilter.blur(
        BlurStyle.normal,
        24,
      );

    canvas.drawCircle(
      center,
      radius,
      secondGlow,
    );

    // Яркий внутренний ободок.
    final ringPaint = Paint()
      ..color = Colors.white.withValues(
        alpha: 0.75 * fade,
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    canvas.drawCircle(
      center,
      radius - 2,
      ringPaint,
    );
  }


  // ===================================================
  // ЭНЕРГЕТИЧЕСКИЕ КОЛЬЦА
  // ===================================================

  void _drawEnergyRings(
    Canvas canvas,
    Offset center,
    double radius,
    double fade,
  )
  {
    // Основное кольцо.
    final mainRing = Paint()
      ..color = AppColors.mint.withValues(
        alpha: 0.55 * fade,
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    canvas.drawCircle(
      center,
      radius - 10,
      mainRing,
    );

    // Внешнее тонкое кольцо.
    final outerRing = Paint()
      ..color = AppColors.primaryBlue.withValues(
        alpha: 0.45 * fade,
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    canvas.drawCircle(
      center,
      radius + 9,
      outerRing,
    );
  }


  // ===================================================
  // ВРАЩАЮЩИЕСЯ ЭНЕРГЕТИЧЕСКИЕ ДУГИ
  // ===================================================

  void _drawEnergyArcs(
    Canvas canvas,
    Offset center,
    double radius,
    double fade,
    double progress,
  )
  {
    final rect = Rect.fromCircle(
      center: center,
      radius: radius + 4,
    );

    final rotation = progress * math.pi * 3;

    // Части кольца с градиентным свечением.
    final arcPaint = Paint()
      ..shader = SweepGradient(
        startAngle: rotation,
        endAngle: rotation + math.pi * 2,

        colors: [
          Colors.transparent,

          AppColors.mint.withValues(
            alpha: 0.0,
          ),

          AppColors.mint.withValues(
            alpha: 0.9 * fade,
          ),

          Colors.white.withValues(
            alpha: 0.95 * fade,
          ),

          AppColors.primaryBlue.withValues(
            alpha: 0.8 * fade,
          ),

          Colors.transparent,
        ],

        stops: const [
          0.0,
          0.12,
          0.20,
          0.25,
          0.38,
          1.0,
        ],
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(
      center,
      radius + 4,
      arcPaint,
    );

    // Дополнительная короткая дуга.
    final secondArc = Paint()
      ..color = AppColors.mint.withValues(
        alpha: 0.8 * fade,
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(
        center: center,
        radius: radius - 15,
      ),

      rotation + 0.8,
      math.pi / 3,

      false,
      secondArc,
    );
  }


  // ===================================================
  // СВЕТЯЩИЕСЯ ЧАСТИЦЫ
  // ===================================================

  void _drawParticles(
    Canvas canvas,
    Offset center,
    double progress,
    double fade,
  )
  {
    if (fade <= 0)
    {
      return;
    }

    const particleCount = 12;

    for (int i = 0; i < particleCount; i++)
    {
      final angle =
          (math.pi * 2 * i / particleCount) +
          progress * 1.8;

      final distance = 25 + progress * 125;

      final particlePosition = Offset(
        center.dx + math.cos(angle) * distance,
        center.dy + math.sin(angle) * distance,
      );

      final particleOpacity = fade *
          (0.55 + 0.45 * math.sin(progress * math.pi));

      final particleColor = i.isEven
          ? AppColors.mint
          : Colors.white;

      // Мягкое свечение частицы.
      final glowPaint = Paint()
        ..color = particleColor.withValues(
          alpha: particleOpacity * 0.7,
        )
        ..maskFilter = const MaskFilter.blur(
          BlurStyle.normal,
          7,
        );

      canvas.drawCircle(
        particlePosition,
        5,
        glowPaint,
      );

      // Яркое ядро частицы.
      final particlePaint = Paint()
        ..color = particleColor.withValues(
          alpha: particleOpacity,
        );

      canvas.drawCircle(
        particlePosition,
        2,
        particlePaint,
      );

      // Четырёхлучевая искра.
      _drawSparkle(
        canvas,
        particlePosition,
        5,
        particleOpacity,
        particleColor,
      );
    }
  }


  // ===================================================
  // РИСОВАНИЕ ИСКРЫ
  // ===================================================

  void _drawSparkle(
    Canvas canvas,
    Offset center,
    double size,
    double opacity,
    Color color,
  )
  {
    final paint = Paint()
      ..color = color.withValues(
        alpha: opacity,
      )
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(center.dx - size, center.dy),
      Offset(center.dx + size, center.dy),
      paint,
    );

    canvas.drawLine(
      Offset(center.dx, center.dy - size),
      Offset(center.dx, center.dy + size),
      paint,
    );
  }


  @override
  bool shouldRepaint(
    covariant _PortalGlowPainter oldDelegate,
  )
  {
    return oldDelegate.progress != progress;
  }
}