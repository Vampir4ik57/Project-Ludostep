
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_background.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/progress_bar.dart';

import '../../step_tracking/services/health_permission_service.dart';
import '../../../core/navigation/app_page_route.dart';
class ActivityPermissionScreen extends StatefulWidget
{
  const ActivityPermissionScreen({super.key});

  @override
  State<ActivityPermissionScreen> createState() =>
      _ActivityPermissionScreenState();
}


class _ActivityPermissionScreenState
    extends State<ActivityPermissionScreen>
{
  final HealthPermissionService _healthService =
      HealthPermissionService();

  bool _isLoading = false;
  bool _hasPermission = false;

  String? _message;


  // Запрашиваем разрешение

  Future<void> _requestPermission() async
  {
    setState(() {
      _isLoading = true;
      _message = null;
    });

    try
    {
      final result =
          await _healthService.requestStepsPermission(requestBackground: true);

      if (!mounted) return;

      setState(() {
        _hasPermission = result;

        if (result)
        {
          _message = 'Доступ к шагам успешно предоставлен!';
        }
        else
        {
          _message =
              'Доступ не предоставлен. Вы можете попробовать ещё раз.';
        }
      });
    }
    catch (error)
    {
      debugPrint('Health permission error: $error');

      if (!mounted) return;

      setState(() {
        _message =
            'Не удалось получить доступ. '
            'Проверьте настройки Health Connect.';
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
                  currentStep: 2,
                ),

                const SizedBox(height: 75),

                // Заголовок

                const Text(
                  'Доступ к шагам',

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
                  'Разрешите Ludo-Step получать '
                  'данные о вашей физической активности. '
                  'Так мы сможем учитывать ваши шаги '
                  'и продвигать вас по маршруту.',

                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),

                  textAlign: TextAlign.center,
                ),

                const Spacer(),

                // Иллюстрация

                Container(
                  width: 150,
                  height: 150,

                  decoration: BoxDecoration(
                    color: AppColors.cardBackground,
                    borderRadius: BorderRadius.circular(35),
                  ),

                  child: const Icon(
                    Icons.directions_walk,
                    color: AppColors.green,
                    size: 85,
                  ),
                ),

                const Spacer(),

                // Сообщение о результате

                if (_message != null)
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: 18,
                    ),

                    child: Text(
                      _message!,
                      textAlign: TextAlign.center,

                      style: TextStyle(
                        fontSize: 13,

                        color: _hasPermission
                            ? AppColors.green
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),

                // Кнопка

                SizedBox(
                  width: 200,
                  height: 48,

                  child: ElevatedButton(
                    onPressed: _isLoading
                        ? null
                        : _hasPermission
                            ? ()
                              {
                                ScaffoldMessenger.of(context)
                                    .showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Разрешение сохранено. '
                                      'Следующий этап — авторизация.',
                                    ),
                                  ),
                                );
                              }
                            : _requestPermission,

                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryBlue,
                      foregroundColor: Colors.white,
                      shape: const StadiumBorder(),
                    ),

                    child: _isLoading
                        ? const SizedBox(
                            width: 22,
                            height: 22,

                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : Text(
                            _hasPermission
                                ? 'Продолжить'
                                : 'Разрешить доступ',

                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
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
