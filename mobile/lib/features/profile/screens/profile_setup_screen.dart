import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_background.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/progress_bar.dart';
import '../../onboarding/screens/start_journey_screen.dart';
import '../../../core/navigation/app_page_route.dart';
class ProfileSetupScreen extends StatefulWidget
{
  final int userId;

  const ProfileSetupScreen({
    super.key,
    required this.userId,
  });

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen>
{
  // Выбранный пол.
  String? _selectedGender;

  // Рост в сантиметрах.
  double _height = 175;

  // Вес в килограммах.
  double _weight = 70;

  // Дата рождения.
  DateTime? _birthDate;

  // Показывать ли ошибки заполнения.
  bool _showValidationErrors = false;
  bool _isSaving = false;

  // Форматирование даты.
  String _formatDate(DateTime date)
  {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = date.year.toString();

    return '$day.$month.$year';
  }

  // Универсальное уведомление.
  void _showMessage(String message)
  {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(
                Icons.info_outline,
                color: AppColors.mint,
              ),

              const SizedBox(width: 12),

              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(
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

  // Выбор даты рождения.
  Future<void> _selectBirthDate() async
  {
    final now = DateTime.now();

    final selectedDate = await showDatePicker(
      context: context,

      initialDate: _birthDate ?? DateTime(2000, 1, 1),

      firstDate: DateTime(1900),
      lastDate: now,

      helpText: 'Выберите дату рождения',
      cancelText: 'Отмена',
      confirmText: 'Выбрать',

      builder: (context, child)
      {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
              primary: AppColors.primaryBlue,
              onPrimary: Colors.white,
              surface: AppColors.cardBackground,
              onSurface: AppColors.textPrimary,
            ),
          ),

          child: child!,
        );
      },
    );

    if (selectedDate != null)
    {
      setState(()
      {
        _birthDate = selectedDate;
      });
    }
  }

  // Проверка и сохранение профиля на сервере.
  Future<void> _handleContinue() async
  {
    if (_isSaving)
    {
      return;
    }

    setState(()
    {
      _showValidationErrors = true;
    });

    if (_selectedGender == null)
    {
      _showMessage('Пожалуйста, выберите пол.');
      return;
    }

    if (_birthDate == null)
    {
      _showMessage('Укажите дату рождения.');
      return;
    }

    FocusScope.of(context).unfocus();

    setState(()
    {
      _isSaving = true;
    });

    try
    {
      await ApiClient.instance.updateParameters(
        userId: widget.userId,
        heightCm: _height,
        weightKg: _weight,
        birthDate: _birthDate!,
        gender: _selectedGender!,
      );

      if (!mounted) return;

      Navigator.of(context).push(
        AppPageRoute(
          builder: (context) => StartJourneyScreen(
            gender: _selectedGender!,
            height: _height.round(),
            weight: _weight.round(),
            birthDate: _birthDate!,
          ),
        ),
      );
    }
    on ApiException catch (error)
    {
      if (mounted)
      {
        _showMessage(error.message);
      }
    }
    catch (error, stackTrace)
    {
      debugPrint('Profile save error: $error');
      debugPrintStack(stackTrace: stackTrace);

      if (mounted)
      {
        _showMessage('Не удалось сохранить профиль. Попробуйте ещё раз.');
      }
    }
    finally
    {
      if (mounted)
      {
        setState(()
        {
          _isSaving = false;
        });
      }
    }
  }
  // Заголовок секции.
  Widget _buildSectionTitle(
    String title,
    String subtitle,
  )
  {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),

        const SizedBox(height: 5),

        Text(
          subtitle,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 13,
          ),
        ),
      ],
    );
  }

  // Общая карточка секции.
  Widget _buildSectionCard({
    required Widget child,
  })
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

      child: child,
    );
  }

  // Выбор пола.
  Widget _buildGenderSelector()
  {
    final hasError =
        _showValidationErrors && _selectedGender == null;

    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          _buildSectionTitle(
            'Ваш пол',
            'Выберите подходящий вариант',
          ),

          const SizedBox(height: 18),

          Row(
            children: [
              Expanded(
                child: _buildGenderOption(
                  title: 'Мужской',
                  icon: Icons.male,
                  value: 'male',
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: _buildGenderOption(
                  title: 'Женский',
                  icon: Icons.female,
                  value: 'female',
                ),
              ),
            ],
          ),

          if (hasError) ...[
            const SizedBox(height: 10),

            const Text(
              'Пожалуйста, выберите пол',
              style: TextStyle(
                color: AppColors.errorRed,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // Отдельная кнопка выбора пола.
  Widget _buildGenderOption({
    required String title,
    required IconData icon,
    required String value,
  })
  {
    final isSelected = _selectedGender == value;

    return GestureDetector(
      onTap: ()
      {
        setState(()
        {
          _selectedGender = value;
        });
      },

      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,

        padding: const EdgeInsets.symmetric(
          vertical: 18,
          horizontal: 8,
        ),

        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primaryBlue.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.035),

          borderRadius: BorderRadius.circular(16),

          border: Border.all(
            color: isSelected
                ? AppColors.mint
                : Colors.white.withValues(alpha: 0.10),

            width: isSelected ? 1.5 : 1,
          ),
        ),

        child: Column(
          children: [
            Icon(
              icon,
              size: 34,

              color: isSelected
                  ? AppColors.mint
                  : AppColors.textSecondary,
            ),

            const SizedBox(height: 9),

            Text(
              title,

              style: TextStyle(
                color: AppColors.textPrimary,

                fontSize: 14,

                fontWeight: isSelected
                    ? FontWeight.w600
                    : FontWeight.normal,
              ),
            ),

            const SizedBox(height: 7),

            AnimatedContainer(
              duration: const Duration(milliseconds: 200),

              width: 18,
              height: 18,

              decoration: BoxDecoration(
                shape: BoxShape.circle,

                color: isSelected
                    ? AppColors.mint
                    : Colors.transparent,

                border: Border.all(
                  color: isSelected
                      ? AppColors.mint
                      : AppColors.textSecondary,

                  width: 1.5,
                ),
              ),

              child: isSelected
                  ? const Icon(
                      Icons.check,
                      color: Colors.white,
                      size: 12,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  // Настройка роста.
  Widget _buildHeightSelector()
  {
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,

            children: [
              _buildSectionTitle(
                'Ваш рост',
                'Укажите рост в сантиметрах',
              ),

              Text(
                '${_height.round()} см',

                style: const TextStyle(
                  color: AppColors.mint,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: AppColors.primaryBlue,
              inactiveTrackColor: AppColors.progressBackground,
              thumbColor: AppColors.mint,

              overlayColor: AppColors.mint.withValues(alpha: 0.15),

              trackHeight: 5,

              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 9,
              ),

              overlayShape: const RoundSliderOverlayShape(
                overlayRadius: 18,
              ),
            ),

            child: Slider(
              min: 120,
              max: 220,
              divisions: 100,
              value: _height,

              onChanged: (value)
              {
                setState(()
                {
                  _height = value;
                });
              },
            ),
          ),

          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,

            children: [
              Text(
                '120 см',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),

              Text(
                '220 см',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Настройка веса.
  Widget _buildWeightSelector()
  {
    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,

            children: [
              _buildSectionTitle(
                'Ваш вес',
                'Укажите вес в килограммах',
              ),

              Text(
                '${_weight.round()} кг',

                style: const TextStyle(
                  color: AppColors.mint,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: AppColors.primaryBlue,
              inactiveTrackColor: AppColors.progressBackground,
              thumbColor: AppColors.mint,

              overlayColor: AppColors.mint.withValues(alpha: 0.15),

              trackHeight: 5,

              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 9,
              ),

              overlayShape: const RoundSliderOverlayShape(
                overlayRadius: 18,
              ),
            ),

            child: Slider(
              min: 30,
              max: 200,
              divisions: 170,
              value: _weight,

              onChanged: (value)
              {
                setState(()
                {
                  _weight = value;
                });
              },
            ),
          ),

          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,

            children: [
              Text(
                '30 кг',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),

              Text(
                '200 кг',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Выбор даты рождения.
  Widget _buildBirthDateSelector()
  {
    final hasError =
        _showValidationErrors && _birthDate == null;

    return _buildSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          _buildSectionTitle(
            'Дата рождения',
            'Укажите свою дату рождения',
          ),

          const SizedBox(height: 16),

          GestureDetector(
            onTap: _selectBirthDate,

            child: Container(
              width: double.infinity,

              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 17,
              ),

              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.035),

                borderRadius: BorderRadius.circular(14),

                border: Border.all(
                  color: hasError
                      ? AppColors.errorRed
                      : Colors.white.withValues(alpha: 0.10),
                ),
              ),

              child: Row(
                children: [
                  const Icon(
                    Icons.calendar_month_outlined,
                    color: AppColors.mint,
                  ),

                  const SizedBox(width: 12),

                  Expanded(
                    child: Text(
                      _birthDate == null
                          ? 'Выберите дату'
                          : _formatDate(_birthDate!),

                      style: TextStyle(
                        color: _birthDate == null
                            ? AppColors.textSecondary
                            : AppColors.textPrimary,

                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),

                  const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),

          if (hasError) ...[
            const SizedBox(height: 10),

            const Text(
              'Пожалуйста, укажите дату рождения',
              style: TextStyle(
                color: AppColors.errorRed,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // Информационная подсказка.
  Widget _buildInfoMessage()
  {
    return Container(
      padding: const EdgeInsets.all(14),

      decoration: BoxDecoration(
        color: AppColors.mint.withValues(alpha: 0.08),

        borderRadius: BorderRadius.circular(14),

        border: Border.all(
          color: AppColors.mint.withValues(alpha: 0.15),
        ),
      ),

      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Icon(
            Icons.info_outline,
            color: AppColors.mint,
            size: 20,
          ),

          SizedBox(width: 10),

          Expanded(
            child: Text(
              'Эти данные помогут нам лучше настроить '
              'ваше путешествие и персонализировать приложение.',

              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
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
              // Закреплённый индикатор прогресса.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  24,
                  12,
                  24,
                  0,
                ),

                child: const ProgressBar(
                  currentStep: 3,
                  totalSteps: 5,
                ),
              ),

              // Прокручиваемая часть экрана.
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
                          24,
                        ),

                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,

                        children: [
                          // Заголовок.
                          const Text(
                            'Настроим профиль',

                            textAlign: TextAlign.center,

                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                            ),
                          ),

                          const SizedBox(height: 12),

                          const Text(
                            'Для точных подсчётов и регулирования физической активности, '
                            'мы бы хотели немного узнать о вас.',

                            textAlign: TextAlign.center,

                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 15,
                              height: 1.5,
                            ),
                          ),

                          const SizedBox(height: 30),

                          // Пол.
                          _buildGenderSelector(),

                          const SizedBox(height: 16),

                          // Рост.
                          _buildHeightSelector(),

                          const SizedBox(height: 16),

                          // Вес.
                          _buildWeightSelector(),

                          const SizedBox(height: 16),

                          // Дата рождения.
                          _buildBirthDateSelector(),

                          const SizedBox(height: 20),

                          // Информационная подсказка.
                          _buildInfoMessage(),

                          const SizedBox(height: 28),

                          // Продолжение.
                          PrimaryButton(
                            text: _isSaving
                                ? 'Сохраняем...'
                                : 'Продолжить',

                            backgroundColor: AppColors.primaryBlue,

                            icon: _isSaving
                                ? Icons.cloud_upload_outlined
                                : Icons.arrow_forward_rounded,

                            onPressed: _isSaving ? null : _handleContinue,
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