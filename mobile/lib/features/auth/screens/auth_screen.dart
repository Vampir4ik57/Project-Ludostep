import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/server_config.dart';
import '../../developer/server_config_dialog.dart';
import '../../home/screens/home_screen.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_background.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/progress_bar.dart';
import '../../profile/screens/profile_setup_screen.dart';
import '../../../core/navigation/app_page_route.dart';
class AuthScreen extends StatefulWidget
{
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen>
    with SingleTickerProviderStateMixin
{
  // Ключи форм.
  final GlobalKey<FormState> _registerFormKey =
      GlobalKey<FormState>();

  final GlobalKey<FormState> _loginFormKey =
      GlobalKey<FormState>();

  // Контроллеры регистрации.
  final TextEditingController _usernameController =
      TextEditingController();

  final TextEditingController _emailController =
      TextEditingController();

  final TextEditingController _registerPasswordController =
      TextEditingController();

  final TextEditingController _confirmPasswordController =
      TextEditingController();

  // Контроллеры входа.
  final TextEditingController _loginController =
      TextEditingController();

  final TextEditingController _loginPasswordController =
      TextEditingController();

  // Видимость паролей.
  bool _isRegisterPasswordVisible = false;
  bool _isLoginPasswordVisible = false;
  bool _isConfirmPasswordVisible = false;

  // Текущий режим экрана.
  bool _isRegistering = true;

  // Состояния анимации.
  late final AnimationController _modeController;

  bool _isTransitioning = false;
  bool _didSwitchMode = false;

  // Направление перехода.
  bool _fromRegistering = true;
  bool _targetRegistering = true;
  bool _isSubmitting = false;

  @override
  void initState()
  {
    super.initState();

    _modeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 760),
    );

    _modeController.addListener(_handleModeAnimation);

    _modeController.addStatusListener(
      _handleModeAnimationStatus,
    );
  }

  @override
  void dispose()
  {
    _modeController.dispose();

    _usernameController.dispose();
    _emailController.dispose();
    _registerPasswordController.dispose();
    _confirmPasswordController.dispose();

    _loginController.dispose();
    _loginPasswordController.dispose();

    super.dispose();
  }

  // Переключение между регистрацией и входом.
  void _switchMode(bool isRegistering)
  {
    if (_isRegistering == isRegistering || _isTransitioning || _isSubmitting)
    {
      return;
    }

    FocusScope.of(context).unfocus();

    _fromRegistering = _isRegistering;
    _targetRegistering = isRegistering;

    _didSwitchMode = false;

    setState(()
    {
      _isTransitioning = true;

      _isRegisterPasswordVisible = false;
      _isLoginPasswordVisible = false;
      _isConfirmPasswordVisible = false;
    });

    // Запускаем анимацию с самого начала.
    _modeController.forward(from: 0);
  }

  // Переключение формы в середине анимации.
  void _handleModeAnimation()
  {
    if (!_isTransitioning || _didSwitchMode)
    {
      return;
    }

    // На отметке 50% старая форма уже уехала.
    // Теперь заменяем её новой.
    if (_modeController.value >= 0.5)
    {
      _didSwitchMode = true;

      setState(()
      {
        _isRegistering = _targetRegistering;
      });
    }
  }

  // Завершение анимации.
  void _handleModeAnimationStatus(AnimationStatus status)
  {
    if (status == AnimationStatus.completed && _isTransitioning)
    {
      setState(()
      {
        _isTransitioning = false;
      });
    }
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

  // Обработка отправки формы.
  Future<void> _handleSubmit() async
  {
    if (_isTransitioning || _isSubmitting)
    {
      return;
    }

    final formState = _isRegistering
        ? _registerFormKey.currentState
        : _loginFormKey.currentState;

    if (formState == null || !formState.validate())
    {
      return;
    }

    FocusScope.of(context).unfocus();

    setState(()
    {
      _isSubmitting = true;
    });

    try
    {
      late final Widget destination;

      if (_isRegistering)
      {
        final user = await ApiClient.instance.registerAndLogin(
          username: _usernameController.text.trim(),
          email: _emailController.text,
          password: _registerPasswordController.text,
        );

        destination = ProfileSetupScreen(userId: user.id);
      }
      else
      {
        final user = await ApiClient.instance.login(
          identifier: _loginController.text,
          password: _loginPasswordController.text,
        );

        final restored = await ApiClient.instance.restoreSession();
        if (restored == null)
        {
          throw const ApiException(
            'Не удалось подтвердить сессию. Попробуйте войти ещё раз.',
          );
        }

        destination = restored.profileCompleted
            ? const HomeScreen()
            : ProfileSetupScreen(userId: user.id);
      }

      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        AppPageRoute(
          builder: (context) => destination,
        ),
        (route) => false,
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
      debugPrint('Authentication request error: $error');
      debugPrintStack(stackTrace: stackTrace);

      if (mounted)
      {
        _showMessage('Не удалось выполнить запрос. Попробуйте ещё раз.');
      }
    }
    finally
    {
      if (mounted)
      {
        setState(()
        {
          _isSubmitting = false;
        });
      }
    }
  }

  // Восстановление пароля.
  void _forgotPassword()
  {
    _showMessage(
      'Восстановление пароля пока не реализовано на сервере.',
    );
  }

  // Общий стиль полей ввода.
  InputDecoration _inputDecoration(
    String label,
    String hint,
    IconData icon,
  )
  {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon),

      filled: true,
      fillColor: AppColors.cardBackground,

      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 18,
      ),

      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),

      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: Colors.white.withValues(alpha: 0.12),
        ),
      ),

      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: AppColors.primaryBlue,
          width: 1.5,
        ),
      ),

      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: AppColors.errorRed,
        ),
      ),

      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: AppColors.errorRed,
          width: 1.5,
        ),
      ),
    );
  }

  // Уникальный обязательный логин. Отображаемое имя заполняется позже в профиле.
  Widget _buildUsernameField()
  {
    return TextFormField(
      controller: _usernameController,

      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.next,
      textCapitalization: TextCapitalization.none,

      decoration: _inputDecoration(
        'Логин',
        'Придумайте уникальный логин',
        Icons.alternate_email,
      ),

      validator: (value)
      {
        if (value == null || value.trim().isEmpty)
        {
          return 'Введите логин';
        }

        final username = value.trim();
        if (username.length < 3 || username.length > 50)
        {
          return 'От 3 до 50 символов';
        }
        if (!RegExp(r'^[\p{L}\p{N}_.-]+$', unicode: true).hasMatch(username))
        {
          return 'Используйте буквы, цифры, точку, дефис или подчёркивание';
        }

        return null;
      },
    );
  }

  // Поле email при регистрации.
  Widget _buildEmailField()
  {
    return TextFormField(
      controller: _emailController,

      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.next,
      textCapitalization: TextCapitalization.none,

      decoration: _inputDecoration(
        'Email',
        'example@mail.com',
        Icons.email_outlined,
      ),

      validator: (value)
      {
        if (value == null || value.trim().isEmpty)
        {
          return 'Введите email';
        }

        final emailPattern =
            RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

        if (!emailPattern.hasMatch(value.trim()))
        {
          return 'Введите корректный email';
        }

        return null;
      },
    );
  }

  // Для входа можно указать email или уникальный логин.
  Widget _buildLoginField()
  {
    return TextFormField(
      controller: _loginController,

      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.next,
      textCapitalization: TextCapitalization.none,

      decoration: _inputDecoration(
        'Email или логин',
        'Введите email или логин аккаунта',
        Icons.person_outline,
      ),

      validator: (value)
      {
        if (value == null || value.trim().isEmpty)
        {
          return 'Введите email или логин';
        }

        if (value.trim().length > 254)
        {
          return 'Слишком длинный логин';
        }

        return null;
      },
    );
  }

  // Общее поле пароля.
  Widget _buildPasswordField({
    required TextEditingController controller,
    required bool isVisible,
    required VoidCallback onVisibilityPressed,
    required bool isRegistering,
  })
  {
    return TextFormField(
      controller: controller,

      obscureText: !isVisible,

      textInputAction: isRegistering
          ? TextInputAction.next
          : TextInputAction.done,

      decoration: _inputDecoration(
        'Пароль',
        'Введите пароль',
        Icons.lock_outline,
      ).copyWith(
        suffixIcon: IconButton(
          icon: Icon(
            isVisible
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
          ),

          onPressed: onVisibilityPressed,
        ),
      ),

      validator: (value)
      {
        if (value == null || value.isEmpty)
        {
          return 'Введите пароль';
        }

        if (value.length < 8)
        {
          return 'Пароль должен содержать минимум 8 символов';
        }

        return null;
      },

      onFieldSubmitted: (_)
      {
        if (!isRegistering)
        {
          _handleSubmit();
        }
      },
    );
  }

  // Подтверждение пароля.
  Widget _buildConfirmPasswordField()
  {
    return TextFormField(
      controller: _confirmPasswordController,

      obscureText: !_isConfirmPasswordVisible,
      textInputAction: TextInputAction.done,

      decoration: _inputDecoration(
        'Подтверждение пароля',
        'Повторите пароль',
        Icons.lock_outline,
      ).copyWith(
        suffixIcon: IconButton(
          icon: Icon(
            _isConfirmPasswordVisible
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
          ),

          onPressed: ()
          {
            setState(()
            {
              _isConfirmPasswordVisible =
                  !_isConfirmPasswordVisible;
            });
          },
        ),
      ),

      validator: (value)
      {
        if (value == null || value.isEmpty)
        {
          return 'Повторите пароль';
        }

        if (value != _registerPasswordController.text)
        {
          return 'Пароли не совпадают';
        }

        return null;
      },

      onFieldSubmitted: (_)
      {
        _handleSubmit();
      },
    );
  }

  // Кнопка отправки формы.
  Widget _buildSubmitButton()
  {
    return PrimaryButton(
      text: _isSubmitting
          ? (_isRegistering ? 'Создаём аккаунт...' : 'Входим...')
          : _isRegistering
              ? 'Зарегистрироваться'
              : 'Войти',

      onPressed: _isSubmitting ? null : _handleSubmit,

      backgroundColor: AppColors.primaryBlue,

      icon: _isRegistering
          ? Icons.person_add_alt_1
          : Icons.login,
    );
  }

  // Форма регистрации.
  Widget _buildRegistrationForm()
  {
    return Form(
      key: _registerFormKey,

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,

        children: [
          _buildUsernameField(),

          const SizedBox(height: 16),

          _buildEmailField(),

          const SizedBox(height: 16),

          _buildPasswordField(
            controller: _registerPasswordController,
            isVisible: _isRegisterPasswordVisible,
            isRegistering: true,

            onVisibilityPressed: ()
            {
              setState(()
              {
                _isRegisterPasswordVisible =
                    !_isRegisterPasswordVisible;
              });
            },
          ),

          const SizedBox(height: 16),

          _buildConfirmPasswordField(),

          const SizedBox(height: 24),

          _buildSubmitButton(),
        ],
      ),
    );
  }

  // Форма входа.
  Widget _buildLoginForm()
  {
    return Form(
      key: _loginFormKey,

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,

        children: [
          _buildLoginField(),

          const SizedBox(height: 16),

          _buildPasswordField(
            controller: _loginPasswordController,
            isVisible: _isLoginPasswordVisible,
            isRegistering: false,

            onVisibilityPressed: ()
            {
              setState(()
              {
                _isLoginPasswordVisible =
                    !_isLoginPasswordVisible;
              });
            },
          ),

          const SizedBox(height: 8),

          Align(
            alignment: Alignment.centerRight,

            child: TextButton(
              onPressed: _forgotPassword,

              child: const Text(
                'Забыли пароль?',
                style: TextStyle(
                  color: AppColors.mint,
                ),
              ),
            ),
          ),

          const SizedBox(height: 16),

          _buildSubmitButton(),
        ],
      ),
    );
  }

  // Анимированная форма.
  Widget _buildAnimatedForm()
  {
    return AnimatedSize(
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOutCubic,
      alignment: Alignment.topCenter,

      child: AnimatedBuilder(
        animation: _modeController,

        child: KeyedSubtree(
          key: ValueKey<String>(
            _isRegistering
                ? 'register-form'
                : 'login-form',
          ),

          child: _isRegistering
              ? _buildRegistrationForm()
              : _buildLoginForm(),
        ),

        builder: (context, child)
        {
          if (!_isTransitioning)
          {
            return child!;
          }

          final progress = _modeController.value;

          double horizontalOffset;
          double opacity;
          double scale;

          if (progress < 0.5)
          {
            // Первая половина: старая форма уезжает.
            final animationProgress =
                Curves.easeInCubic.transform(
              (progress * 2).clamp(0.0, 1.0).toDouble(),
            );

            final direction = _fromRegistering
                ? -1.0
                : 1.0;

            horizontalOffset =
                direction * animationProgress;

            opacity = 1.0 - animationProgress;

            scale = 1.0 - 0.035 * animationProgress;
          }
          else
          {
            // Вторая половина: новая форма появляется.
            final animationProgress =
                Curves.easeOutCubic.transform(
              ((progress - 0.5) * 2)
                  .clamp(0.0, 1.0)
                  .toDouble(),
            );

            final direction = _targetRegistering
                ? -1.0
                : 1.0;

            horizontalOffset =
                direction * (1.0 - animationProgress);

            opacity = animationProgress;

            scale = 0.965 + 0.035 * animationProgress;
          }

          return ClipRect(
            child: IgnorePointer(
              ignoring: true,

              child: FractionalTranslation(
                translation: Offset(
                  horizontalOffset,
                  0,
                ),

                child: Opacity(
                  opacity: opacity.clamp(0.0, 1.0),

                  child: Transform.scale(
                    scale: scale,
                    child: child,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // Содержимое верхней части экрана.
  Widget _buildHeaderContent()
  {
    return Column(
      key: ValueKey<bool>(_isRegistering),

      children: [
        // Небольшой декоративный индикатор.
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 9,
          ),

          decoration: BoxDecoration(
            color: AppColors.mint.withValues(alpha: 0.12),

            borderRadius: BorderRadius.circular(30),

            border: Border.all(
              color: AppColors.mint.withValues(alpha: 0.25),
            ),
          ),

          child: Row(
            mainAxisSize: MainAxisSize.min,

            children: [
              Icon(
                _isRegistering
                    ? Icons.explore_rounded
                    : Icons.waving_hand_rounded,

                color: AppColors.mint,
                size: 17,
              ),

              const SizedBox(width: 8),

              Text(
                _isRegistering
                    ? 'НОВОЕ ПУТЕШЕСТВИЕ'
                    : 'СНОВА В ПУТИ',

                style: const TextStyle(
                  color: AppColors.mint,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),

        // Заголовок.
        Text(
          _isRegistering
              ? 'Создать аккаунт'
              : 'С возвращением!',

          textAlign: TextAlign.center,

          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 28,
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 12),

        // Описание.
        Text(
          _isRegistering
              ? 'Зарегистрируйтесь, чтобы начать своё путешествие!'
              : 'Войдите в аккаунт, чтобы продолжить путешествие.',

          textAlign: TextAlign.center,

          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 15,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  // Анимация верхнего текста.
  Widget _buildAnimatedHeader()
  {
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOutCubic,
      alignment: Alignment.topCenter,

      child: AnimatedBuilder(
        animation: _modeController,

        child: _buildHeaderContent(),

        builder: (context, child)
        {
          if (!_isTransitioning)
          {
            return child!;
          }

          final progress = _modeController.value;

          double verticalOffset;
          double opacity;
          double scale;

          if (progress < 0.5)
          {
            // Старый заголовок уходит вверх.
            final animationProgress =
                Curves.easeInCubic.transform(
              (progress * 2).clamp(0.0, 1.0).toDouble(),
            );

            verticalOffset = -32 * animationProgress;

            opacity = 1.0 - animationProgress;

            scale = 1.0 - 0.05 * animationProgress;
          }
          else
          {
            // Новый заголовок появляется снизу.
            final rawProgress =
                ((progress - 0.5) * 2)
                    .clamp(0.0, 1.0)
                    .toDouble();

            final animationProgress =
                Curves.easeOutBack.transform(rawProgress);

            verticalOffset =
                28 * (1.0 - animationProgress);

            opacity = Curves.easeOutCubic.transform(
              rawProgress,
            );

            scale = 0.92 + 0.08 * animationProgress;
          }

          return Opacity(
            opacity: opacity.clamp(0.0, 1.0),

            child: Transform.translate(
              offset: Offset(
                0,
                verticalOffset,
              ),

              child: Transform.scale(
                scale: scale,
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }

  // Переключатель режимов.
  Widget _buildModeSelector()
  {
    return Container(
      padding: const EdgeInsets.all(4),

      decoration: BoxDecoration(
        color: AppColors.cardBackground,
        borderRadius: BorderRadius.circular(14),
      ),

      child: Row(
        children: [
          Expanded(
            child: _buildModeButton(
              title: 'Вход',

              isSelected: !_isRegistering,

              onTap: ()
              {
                _switchMode(false);
              },
            ),
          ),

          Expanded(
            child: _buildModeButton(
              title: 'Регистрация',

              isSelected: _isRegistering,

              onTap: ()
              {
                _switchMode(true);
              },
            ),
          ),
        ],
      ),
    );
  }

  // Кнопка переключателя.
  Widget _buildModeButton({
    required String title,
    required bool isSelected,
    required VoidCallback onTap,
  })
  {
    return GestureDetector(
      onTap: onTap,

      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,

        padding: const EdgeInsets.symmetric(
          vertical: 12,
        ),

        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primaryBlue
              : Colors.transparent,

          borderRadius: BorderRadius.circular(11),
        ),

        child: Center(
          child: Text(
            title,

            style: TextStyle(
              color: AppColors.textPrimary,

              fontWeight: isSelected
                  ? FontWeight.w600
                  : FontWeight.normal,
            ),
          ),
        ),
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
              if (developerModeEnabled)
                Align(alignment: Alignment.centerRight, child: IconButton(
                  tooltip: 'Настройки подключения', icon: const Icon(Icons.settings),
                  onPressed: _isSubmitting ? null : () async { await showServerConfigDialog(context); },
                )),
              // Полоска прогресса закреплена сверху.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  24,
                  12,
                  24,
                  0,
                ),

                child: const ProgressBar(
                  currentStep: 2,
                  totalSteps: 5,
                ),
              ),

              // Остальное содержимое можно прокручивать.
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: 480,
                    ),

                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        24,
                        28,
                        24,
                        20,
                      ),

                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,

                        children: [
                          // Анимированный заголовок.
                          _buildAnimatedHeader(),

                          const SizedBox(height: 30),

                          // Переключатель режимов.
                          _buildModeSelector(),

                          const SizedBox(height: 28),

                          // Анимированная форма.
                          _buildAnimatedForm(),

                          const SizedBox(height: 28),

                          // Нижняя подсказка.
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,

                            children: [
                              Text(
                                _isRegistering
                                    ? 'Уже есть аккаунт? '
                                    : 'Ещё нет аккаунта? ',

                                style: const TextStyle(
                                  color: AppColors.textSecondary,
                                ),
                              ),

                              GestureDetector(
                                onTap: ()
                                {
                                  _switchMode(!_isRegistering);
                                },

                                child: Text(
                                  _isRegistering
                                      ? 'Войти'
                                      : 'Зарегистрироваться',

                                  style: const TextStyle(
                                    color: AppColors.mint,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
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