import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_background.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/progress_bar.dart';
import '../../../core/navigation/app_page_route.dart';
import '../../home/screens/home_screen.dart';
class StartJourneyScreen extends StatefulWidget
{
  final String gender;
  final int height;
  final int weight;
  final DateTime birthDate;

  const StartJourneyScreen({
    super.key,
    required this.gender,
    required this.height,
    required this.weight,
    required this.birthDate,
  });

  @override
  State<StartJourneyScreen> createState() => _StartJourneyScreenState();
}

class _StartJourneyScreenState extends State<StartJourneyScreen>
{
  // Форматирование даты.
  String _formatDate(DateTime date)
  {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');

    return '$day.$month.${date.year}';
  }

  // Отображаемое название пола.
  String get _genderLabel
  {
    return widget.gender == 'male'
        ? 'Мужской'
        : 'Женский';
  }

  // Уведомление.
  void _showMessage()
  {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Row(
            children: [
              Icon(
                Icons.explore_outlined,
                color: AppColors.mint,
              ),

              SizedBox(width: 12),

              Expanded(
                child: Text(
                  'Отлично! Скоро здесь начнётся твоё путешествие.',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),

          backgroundColor: AppColors.cardBackground,
          behavior: SnackBarBehavior.floating,

          duration: const Duration(seconds: 4),

          margin: const EdgeInsets.only(
            left: 20,
            right: 20,
            bottom: 24,
          ),

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),

          elevation: 8,
        ),
      );
  }

  // Карточка профиля.
  Widget _buildProfileCard()
  {
    return Container(
      padding: const EdgeInsets.all(18),

      decoration: BoxDecoration(
        color: AppColors.cardBackground,

        borderRadius: BorderRadius.circular(20),

        border: Border.all(
          color: Colors.white.withValues(alpha: 0.08),
        ),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,

                decoration: BoxDecoration(
                  color: AppColors.mint.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),

                child: const Icon(
                  Icons.check_circle_outline,
                  color: AppColors.mint,
                ),
              ),

              const SizedBox(width: 12),

              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    Text(
                      'Профиль подготовлен',

                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    SizedBox(height: 4),

                    Text(
                      'Все настройки заполнены',

                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),

              const Icon(
                Icons.verified_rounded,
                color: AppColors.mint,
                size: 23,
              ),
            ],
          ),

          const SizedBox(height: 18),

          Wrap(
            spacing: 8,
            runSpacing: 8,

            children: [
              _buildProfileChip(
                Icons.person_outline,
                _genderLabel,
              ),

              _buildProfileChip(
                Icons.height_rounded,
                '${widget.height} см',
              ),

              _buildProfileChip(
                Icons.monitor_weight_outlined,
                '${widget.weight} кг',
              ),

              _buildProfileChip(
                Icons.calendar_today_outlined,
                _formatDate(widget.birthDate),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Небольшой элемент с данными профиля.
  Widget _buildProfileChip(
    IconData icon,
    String text,
  )
  {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 8,
      ),

      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),

        borderRadius: BorderRadius.circular(10),
      ),

      child: Row(
        mainAxisSize: MainAxisSize.min,

        children: [
          Icon(
            icon,
            color: AppColors.mint,
            size: 15,
          ),

          const SizedBox(width: 6),

          Text(
            text,

            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  // Главная карточка путешествия.
  Widget _buildJourneyCard()
  {
    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(22),

      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,

          colors: [
            AppColors.cardBackground,
            AppColors.backgroundBottom,
          ],
        ),

        borderRadius: BorderRadius.circular(24),

        border: Border.all(
          color: AppColors.mint.withValues(alpha: 0.18),
        ),

        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          // Верхняя надпись.
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,

            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),

                decoration: BoxDecoration(
                  color: AppColors.mint.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(30),
                ),

                child: const Text(
                  'ТВОЯ ПЕРВАЯ ГЛАВА',

                  style: TextStyle(
                    color: AppColors.mint,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
              ),

              const Icon(
                Icons.explore_rounded,
                color: AppColors.mint,
                size: 25,
              ),
            ],
          ),

          const SizedBox(height: 26),

          const Text(
            'Каждый шаг —\nновая история',

            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 27,
              fontWeight: FontWeight.bold,
              height: 1.2,
            ),
          ),

          const SizedBox(height: 10),

          const Text(
            'Исследуй мир, открывай интересные места '
            'и собирай награды, двигаясь вперёд.',

            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 14,
              height: 1.5,
            ),
          ),

          const SizedBox(height: 28),

          // Визуальное изображение маршрута.
          _buildRoutePreview(),
        ],
      ),
    );
  }

  // Визуальный маршрут от старта к цели.
  Widget _buildRoutePreview()
  {
    return Row(
      children: [
        _buildRoutePoint(
          icon: Icons.flag_rounded,
          label: 'Старт',
          color: AppColors.mint,
        ),

        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 20),

            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,

              children: List.generate(
                7,
                (index)
                {
                  return Container(
                    width: 5,
                    height: 5,

                    decoration: BoxDecoration(
                      color: AppColors.mint.withValues(
                        alpha: 0.3 + index * 0.08,
                      ),

                      shape: BoxShape.circle,
                    ),
                  );
                },
              ),
            ),
          ),
        ),

        _buildRoutePoint(
          icon: Icons.terrain_rounded,
          label: 'Открытия',
          color: AppColors.primaryBlue,
        ),
      ],
    );
  }

  // Точка маршрута.
  Widget _buildRoutePoint({
    required IconData icon,
    required String label,
    required Color color,
  })
  {
    return Column(
      children: [
        Container(
          width: 48,
          height: 48,

          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),

            shape: BoxShape.circle,

            border: Border.all(
              color: color.withValues(alpha: 0.5),
              width: 1.5,
            ),
          ),

          child: Icon(
            icon,
            color: color,
            size: 23,
          ),
        ),

        const SizedBox(height: 8),

        Text(
          label,

          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  // Карточка возможности приложения.
  Widget _buildFeatureCard({
    required IconData icon,
    required String title,
    required String description,
  })
  {
    return Container(
      padding: const EdgeInsets.all(16),

      decoration: BoxDecoration(
        color: AppColors.cardBackground,

        borderRadius: BorderRadius.circular(16),

        border: Border.all(
          color: Colors.white.withValues(alpha: 0.07),
        ),
      ),

      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,

            decoration: BoxDecoration(
              color: AppColors.mint.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(13),
            ),

            child: Icon(
              icon,
              color: AppColors.mint,
              size: 23,
            ),
          ),

          const SizedBox(width: 14),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  title,

                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  description,

                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Информационный блок.
  Widget _buildFeatures()
  {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        const Text(
          'Что тебя ждёт?',

          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 19,
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 14),

        _buildFeatureCard(
          icon: Icons.directions_walk_rounded,
          title: 'Двигайся вперёд',
          description: 'Твои реальные шаги помогают продвигаться по маршруту.',
        ),

        const SizedBox(height: 10),

        _buildFeatureCard(
          icon: Icons.auto_awesome_rounded,
          title: 'Открывай награды',
          description: 'Получай бонусы, предметы и новые возможности.',
        ),

        const SizedBox(height: 10),

        _buildFeatureCard(
          icon: Icons.map_outlined,
          title: 'Исследуй мир',
          description: 'Находи новые места и открывай дополнительные маршруты.',
        ),
      ],
    );
  }
  // Переход на главную страницу.
  void _startJourney()
  {
    Navigator.of(context).pushAndRemoveUntil(
      AppPageRoute(
        builder: (context) => const HomeScreen(),
      ),

      (route) => false,
    );
  }
  @override
  Widget build(BuildContext context)
  {
    return Scaffold(
      backgroundColor: Colors.transparent,

      body: AppBackground(
        child: SafeArea(
          child: Column(
            children: [
              // Закреплённый прогресс.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  24,
                  12,
                  24,
                  0,
                ),

                child: const ProgressBar(
                  currentStep: 4,
                  totalSteps: 5,
                ),
              ),

              // Прокручиваемая часть.
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: 480,
                    ),

                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context).copyWith(
                        overscroll: false,
                      ),

                      child: SingleChildScrollView(
                        physics: const ClampingScrollPhysics(),

                        padding: const EdgeInsets.fromLTRB(
                          24,
                          28,
                          24,
                          28,
                        ),

                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,

                        children: [
                          // Заголовок.
                          const Text(
                            'Пора отправляться!',

                            textAlign: TextAlign.center,

                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                            ),
                          ),

                          const SizedBox(height: 12),

                          const Text(
                            'Твой путь начинается с одного шага. '
                            'Впереди множество открытий!',

                            textAlign: TextAlign.center,

                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 15,
                              height: 1.5,
                            ),
                          ),

                          const SizedBox(height: 28),

                          // Карточка путешествия.
                          _buildJourneyCard(),

                          const SizedBox(height: 20),

                          // Сводка профиля.
                          _buildProfileCard(),

                          const SizedBox(height: 28),

                          // Возможности приложения.
                          _buildFeatures(),

                          const SizedBox(height: 28),

                          // Начало путешествия.
                          PrimaryButton(
                            text: 'Начать путешествие',

                            backgroundColor: AppColors.primaryBlue,

                            icon: Icons.rocket_launch_rounded,

                            onPressed: _startJourney,
                          ),

                          const SizedBox(height: 14),

                          const Text(
                            'Каждое большое приключение начинается с первого шага.',

                            textAlign: TextAlign.center,

                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}