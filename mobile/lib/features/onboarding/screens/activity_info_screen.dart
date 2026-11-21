import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_background.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/progress_bar.dart';

import '../../step_tracking/services/health_permission_service.dart';


class ActivityInfoScreen extends StatefulWidget
{
  const ActivityInfoScreen({super.key});

  @override
  State<ActivityInfoScreen> createState() =>
      _ActivityInfoScreenState();
}


class _ActivityInfoScreenState extends State<ActivityInfoScreen>
{
  final HealthPermissionService _healthService =
      HealthPermissionService();

  bool _isLoading = false;
  bool _hasPermission = false;

  String? _errorMessage;


  // Запрос системного разрешения

  Future<void> _requestPermission() async
  {
    if (_isLoading || _hasPermission) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try
    {
      final result =
          await _healthService.requestStepsPermission();

      if (!mounted) return;

      setState(() {
        _hasPermission = result;
      });

      if (!result)
      {
        setState(() {
          _errorMessage =
              'Доступ к шагам не предоставлен. '
              'Попробуйте ещё раз.';
        });

        return;
      }

      // Пока показываем подтверждение.
      // Позже здесь добавим переход к авторизации.

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Доступ к физической активности предоставлен!',
          ),
        ),
      );
    }
    catch (error)
    {
      debugPrint('Permission error: $error');

      if (!mounted) return;

      setState(() {
        _errorMessage = error
            .toString()
            .replaceFirst('Exception: ', '');
      });
    }
    finally
    {
      if (mounted)
      {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }


  @override
  Widget build(BuildContext context)
  {
    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 28,
              vertical: 16,
            ),

            child: Column(
              children: [

                // Индикатор прогресса

                const ProgressBar(
                  currentStep: 1,
                ),

                const SizedBox(height: 85),

                // Заголовок

                const Text(
                  'Датчик движения',

                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),

                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 22),

                // Описание

                const Text(
                  'Чтобы подсчитывать ваши шаги, '
                  'нам нужно ваше разрешение на доступ '
                  'к движениям и занятиям фитнесом.',

                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                    height: 1.3,
                  ),

                  textAlign: TextAlign.center,
                ),

                const Spacer(),

                // Наша анимированная дорожка

                const FootstepsTrail(),

                const Spacer(),

                // Ошибка или сообщение

                if (_errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: 12,
                    ),

                    child: Text(
                      _errorMessage!,

                      textAlign: TextAlign.center,

                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.orangeAccent,
                      ),
                    ),
                  ),

                // Кнопка вызова системного разрешения

                PrimaryButton(
                  text: _isLoading
                      ? 'Загрузка...'
                      : _hasPermission
                          ? 'Разрешено'
                          : 'Продолжить',

                  onPressed: _requestPermission,
                ),

                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


// ======================================================
// АНИМИРОВАННАЯ ДОРОЖКА ИЗ ГУСИНЫХ СЛЕДОВ
// ======================================================

class FootstepsTrail extends StatefulWidget
{
  const FootstepsTrail({super.key});

  // Последние согласованные координаты

  static const List<Offset> positions = [

    // Нижняя часть дорожки

    Offset(0.00, 0.87), // 1
    Offset(0.07, 0.70), // 2

    Offset(0.18, 0.87), // 3
    Offset(0.24, 0.70), // 4

    Offset(0.34, 0.87), // 5
    Offset(0.40, 0.69), // 6

    // Средняя часть

    Offset(0.50, 0.81), // 7
    Offset(0.54, 0.62), // 8

    Offset(0.69, 0.72), // 9
    Offset(0.67, 0.51), // 10

    // Верхняя часть

    Offset(0.83, 0.54), // 11
    Offset(0.80, 0.32), // 12

    Offset(0.93, 0.40), // 13
    Offset(0.92, 0.19), // 14
  ];

  @override
  State<FootstepsTrail> createState() => _FootstepsTrailState();
}


class _FootstepsTrailState extends State<FootstepsTrail>
    with SingleTickerProviderStateMixin
{
  late final AnimationController _controller;

  @override
  void initState()
  {
    super.initState();

    // Создаём общий контроллер анимации

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    );

    // Запускаем анимацию

    _controller.forward();
  }

  @override
  void dispose()
  {
    // Освобождаем контроллер

    _controller.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context)
  {
    return SizedBox(
      width: double.infinity,
      height: 210,

      child: LayoutBuilder(
        builder: (context, constraints)
        {
          const footWidth = 30.0;
          const footHeight = 27.0;

          return AnimatedBuilder(
            animation: _controller,

            builder: (context, child)
            {
              return Stack(
                children: List.generate(
                  FootstepsTrail.positions.length,
                  (index)
                  {
                    final position =
                        FootstepsTrail.positions[index];

                    // Время начала анимации каждой лапки

                    // Общее количество шагов

                    final stepCount = FootstepsTrail.positions.length;

                    // Начало анимации конкретной лапки

                    final start = index / stepCount;

                    // Окончание анимации

                    final end = ((index + 1.15) / stepCount)
                        .clamp(0.0, 1.0)
                        .toDouble();

                    // Индивидуальный прогресс лапки

                    final progress = Interval(
                      start,
                      end,
                      curve: Curves.easeOutCubic,
                    ).transform(_controller.value);


                    // =================================
                    // 1. ПОЯВЛЕНИЕ
                    // =================================

                    final opacity = Curves.easeOut
                        .transform(progress);


                    // =================================
                    // 2. ПРИЗЕМЛЕНИЕ И МАСШТАБИРОВАНИЕ
                    // =================================

                    final scale = TweenSequence<double>([
                      TweenSequenceItem(
                        tween: Tween<double>(
                          begin: 0.92,
                          end: 1.04,
                        ).chain(
                          CurveTween(
                            curve: Curves.easeOut,
                          ),
                        ),

                        weight: 70,
                      ),

                      TweenSequenceItem(
                        tween: Tween<double>(
                          begin: 1.04,
                          end: 1.0,
                        ).chain(
                          CurveTween(
                            curve: Curves.easeInOut,
                          ),
                        ),

                        weight: 30,
                      ),
                    ]).transform(progress);


                    // =================================
                    // 3. ДВИЖЕНИЕ СВЕРХУ ВНИЗ
                    // =================================

                    final verticalOffset = TweenSequence<double>([
                      TweenSequenceItem(
                        tween: Tween<double>(
                          begin: -7.0,
                          end: 1.5,
                        ).chain(
                          CurveTween(
                            curve: Curves.easeIn,
                          ),
                        ),

                        weight: 75,
                      ),

                      TweenSequenceItem(
                        tween: Tween<double>(
                          begin: 1.5,
                          end: 0.0,
                        ).chain(
                          CurveTween(
                            curve: Curves.easeOut,
                          ),
                        ),

                        weight: 25,
                      ),
                    ]).transform(progress);


                    // =================================
                    // 4. ОТОБРАЖЕНИЕ ЛАПКИ
                    // =================================

                    return Positioned(
                      left: position.dx *
                          (constraints.maxWidth - footWidth),

                      top: position.dy *
                          (constraints.maxHeight - footHeight),

                      child: Opacity(
                        opacity: opacity,

                        child: Transform.translate(
                          offset: Offset(
                            0,
                            verticalOffset,
                          ),

                          child: Transform.scale(
                            scale: scale,

                            child: const CustomPaint(
                              size: Size(
                                footWidth,
                                footHeight,
                              ),

                              painter: GooseFootprintPainter(),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}


// ======================================================
// РИСОВАНИЕ ОДНОЙ ГУСИНОЙ ЛАПКИ
// ======================================================

class GooseFootprintPainter extends CustomPainter
{
  const GooseFootprintPainter();

  @override
  void paint(Canvas canvas, Size size)
  {
    final w = size.width;
    final h = size.height;

    // Основная форма лапки

    final paint = Paint()
      ..color = AppColors.green
      ..style = PaintingStyle.fill;

    final path = Path();

    // Левый нижний край

    path.moveTo(
      w * 0.05,
      h * 0.72,
    );

    // Верхний заострённый палец

    path.cubicTo(
      w * 0.14, h * 0.48,
      w * 0.31, h * 0.12,
      w * 0.46, h * 0.02,
    );

    // Верхушка и переход к правой части

    path.cubicTo(
      w * 0.55, h * 0.00,
      w * 0.63, h * 0.12,
      w * 0.65, h * 0.31,
    );

    // Удлинённый средний палец

    path.lineTo(
      w * 0.89,
      h * 0.20,
    );

    path.cubicTo(
      w * 1.00, h * 0.22,
      w * 1.02, h * 0.39,
      w * 0.87, h * 0.54,
    );

    // Внутренняя выемка справа

    path.cubicTo(
      w * 0.76, h * 0.59,
      w * 0.77, h * 0.68,
      w * 0.84, h * 0.79,
    );

    // Нижняя правая часть

    path.cubicTo(
      w * 0.91, h * 0.92,
      w * 0.79, h * 0.99,
      w * 0.65, h * 0.97,
    );

    // Нижняя граница

    path.cubicTo(
      w * 0.44, h * 0.95,
      w * 0.19, h * 0.88,
      w * 0.05, h * 0.72,
    );

    path.close();

    canvas.drawPath(path, paint);


    // ==========================================
    // ВНУТРЕННИЙ РЕЛЬЕФ ЛАПКИ
    // ==========================================

    final reliefPaint = Paint()
      ..color = AppColors.footprintRelief
      ..style = PaintingStyle.fill;

    final reliefPath = Path();

    reliefPath.moveTo(
      w * 0.20,
      h * 0.72,
    );

    reliefPath.cubicTo(
      w * 0.32, h * 0.77,
      w * 0.50, h * 0.80,
      w * 0.70, h * 0.77,
    );

    reliefPath.cubicTo(
      w * 0.62, h * 0.89,
      w * 0.44, h * 0.90,
      w * 0.29, h * 0.82,
    );

    reliefPath.cubicTo(
      w * 0.25, h * 0.79,
      w * 0.22, h * 0.75,
      w * 0.20, h * 0.72,
    );

    reliefPath.close();

    canvas.drawPath(
      reliefPath,
      reliefPaint,
    );
  }

  @override
  bool shouldRepaint(
    covariant GooseFootprintPainter oldDelegate
  )
  {
    return false;
  }
}
