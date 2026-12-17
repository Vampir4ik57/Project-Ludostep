import 'package:flutter/material.dart';
import 'activity_info_screen.dart';
import '../../../core/widgets/app_background.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/progress_bar.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/navigation/app_page_route.dart';
class WelcomeScreen extends StatelessWidget
{
  const WelcomeScreen({super.key});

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
                  currentStep: 0,
                ),

                const Expanded(
                  flex: 2,
                  child: SizedBox(),
                ),

                // Логотип с гусем

                Container(
                  width: 116,
                  height: 116,

                  decoration: BoxDecoration(
                    color: const Color(0xFF539B43),
                    borderRadius: BorderRadius.circular(24),
                  ),

                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Image.asset(
                      'assets/shared/goose_mascot.webp',
                      width: 116,
                      height: 116,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.high,
                      semanticLabel: 'Маскот LudoStep — гусь',
                    ),
                  ),
                ),

                const SizedBox(height: 48),

                // Заголовок

                const Text(
                  'Добро пожаловать',

                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),

                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 16),

                // Основное описание

                const Text(
                  'Отслеживайте свои шаги, раз за разом '
                  'достигая целей, попутно двигаясь к '
                  'основной, недостижимой и великой цели, '
                  'делая повседневную ходьбу интереснее.',

                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                    height: 1.3,
                  ),

                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 16),

                // Дополнительное описание

                const Text(
                  'В LudoStep вы можете конвертировать '
                  'ваши шаги в ресурс для кручения колеса удачи!',

                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                    height: 1.3,
                  ),

                  textAlign: TextAlign.center,
                ),

                const Expanded(
                  flex: 3,
                  child: SizedBox(),
                ),

                // Кнопка продолжения

                PrimaryButton(
                  text: 'Продолжить',

                  onPressed: ()
                  {
                    Navigator.of(context).push(
                      AppPageRoute(
                        builder: (context)
                        {
                          return const ActivityInfoScreen();
                        },
                      ),
                    );
                  },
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