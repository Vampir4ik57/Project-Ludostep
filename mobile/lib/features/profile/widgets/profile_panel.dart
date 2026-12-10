import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../screens/personal_data_panel.dart';
import '../screens/appearance_panel.dart';
import '../services/appearance_preferences.dart';
import '../screens/goals_reminders_panel.dart';
import '../screens/notifications_panel.dart';
import '../screens/app_settings_panel.dart';
import '../screens/help_support_panel.dart';
import 'profile_avatar.dart';
import 'profile_background_painter.dart';

/// Результат операции из вложенного экрана профиля.
class ProfilePanelFeedback {
  const ProfilePanelFeedback({
    required this.message,
    this.isError = false,
  });

  final String message;
  final bool isError;
}

/// Выезжающая справа панель профиля Ludo-Step.
///
/// Панель возвращает null при закрытии, название раздела при выборе пункта,
/// строку `logout` после подтверждения выхода или ProfilePanelFeedback
/// после завершения операций во вложенных разделах.
class ProfilePanel extends StatefulWidget {
  const ProfilePanel({
    super.key,
    required this.displayName,
    required this.email,
    required this.stepsToday,
  });

  final String displayName;
  final String email;
  final int stepsToday;

  @override
  State<ProfilePanel> createState() => _ProfilePanelState();
}

class _ProfilePanelState extends State<ProfilePanel> {
  AppearancePreferences _appearancePreferences = const AppearancePreferences();
  int? _currentStreak;
  int? _longestStreak;
  bool _isLoadingStreakSummary = true;

  @override
  void initState() {
    super.initState();
    _loadAppearancePreferences();
    _loadStreakSummary();
  }

  Future<void> _loadStreakSummary() async {
    final userId = ApiClient.instance.currentUser?.id;
    if (userId == null) {
      if (mounted) setState(() => _isLoadingStreakSummary = false);
      return;
    }

    try {
      final summary = await ApiClient.instance.getStreakSummary(userId);
      final current = summary['currentStreak'];
      final longest = summary['longestStreak'];
      if (current is! num || longest is! num) {
        throw const FormatException('Invalid streak summary response');
      }
      if (!mounted || ApiClient.instance.currentUser?.id != userId) return;
      setState(() {
        _currentStreak = current.toInt();
        _longestStreak = longest.toInt();
        _isLoadingStreakSummary = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Profile streak summary load error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted || ApiClient.instance.currentUser?.id != userId) return;
      setState(() => _isLoadingStreakSummary = false);
    }
  }

  Future<void> _loadAppearancePreferences() async {
    final userId = ApiClient.instance.currentUser?.id;
    if (userId == null) return;

    try {
      var loaded = await AppearancePreferencesStore.instance.load(userId);
      try {
        final cosmetics = await ApiClient.instance.getProfileCosmetics(userId);
        if (cosmetics['selectedFrameCode'] == 'WHEEL_FRAME_EMERALD_VINE') {
          loaded = loaded.copyWith(frameId: 'emerald_vine');
        } else if (loaded.frameId == 'emerald_vine') {
          loaded = loaded.copyWith(frameId: 'forest_energy');
        }
        if (cosmetics['selectedBackgroundCode'] == 'WHEEL_BACKGROUND_MISTY_RUINS') {
          loaded = loaded.copyWith(backgroundId: 'misty_ruins');
        } else if (loaded.backgroundId == 'misty_ruins') {
          loaded = loaded.copyWith(backgroundId: 'forest_valley');
        }
        if (cosmetics['selectedTitleCode'] == 'TITLE_LUCKY') {
          loaded = loaded.copyWith(titleId: 'lucky');
        } else if (loaded.titleId == 'lucky') {
          loaded = loaded.copyWith(titleId: 'tracker');
        }
        await AppearancePreferencesStore.instance.save(userId, loaded);
      } catch (serverError) {
        debugPrint('Server profile cosmetics unavailable: ${serverError.runtimeType}');
      }
      if (!mounted) return;
      setState(() => _appearancePreferences = loaded);
    } catch (error, stackTrace) {
      debugPrint('Appearance preferences load error: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  String get _selectedFrameName => switch (_appearancePreferences.frameId) {
        'bronze' => 'Бронза',
        'emerald_vine' => 'Изумрудная лоза',
        _ => 'Лесная энергия',
      };

  String get _selectedTitleName => switch (_appearancePreferences.titleId) {
        'novice_conqueror' => 'Покоритель новичков',
        'distant_wanderer' => 'Странник дальних земель',
        'lucky' => 'Везунчик',
        _ => 'Следопыт неизведанного',
      };

  String get _selectedBackgroundName => switch (_appearancePreferences.backgroundId) {
        'moonlit_night' => 'Лунная ночь',
        'misty_ruins' => 'Затерянные руины',
        _ => 'Лесная долина',
      };

  static const Color _background = Color(0xFF08271E);
  static const Color _surface = Color(0xFF10382B);
  static const Color _surfaceLight = Color(0xFF164333);
  static const Color _mint = Color(0xFF45D5A0);
  static const Color _mintSoft = Color(0xFF8AE8C2);
  static const Color _text = Color(0xFFF0F7F2);
  static const Color _secondary = Color(0xFFA8C1B5);
  static const Color _muted = Color(0xFF78998B);
  static const Color _border = Color(0xFF285A45);
  static const Color _danger = Color(0xFFE17064);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0B3024), Color(0xFF08271E), Color(0xFF071F18)],
          ),
          border: Border.all(color: _border.withValues(alpha: 0.95)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.38),
              blurRadius: 28,
              offset: const Offset(-8, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(25),
          child: Column(
            children: [
              _buildHeader(context),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(13, 3, 13, 16),
                  physics: const BouncingScrollPhysics(),
                  children: [
                    _buildPlayerCard(),
                    const SizedBox(height: 17),
                    _buildSectionHeading('ВНЕШНИЙ ВИД'),
                    const SizedBox(height: 8),
                    _buildMenuCard([
                      _ProfileMenuItem(
                        icon: Icons.circle_outlined,
                        title: 'Рамка аватара',
                        subtitle: _selectedFrameName,
                        onTap: () => _showAppearance(context, AppearanceCategory.avatarFrames),
                      ),
                      _ProfileMenuItem(
                        icon: Icons.workspace_premium_outlined,
                        title: 'Титул',
                        subtitle: _selectedTitleName,
                        onTap: () => _showAppearance(context, AppearanceCategory.titles),
                      ),
                      _ProfileMenuItem(
                        icon: Icons.image_outlined,
                        title: 'Фон профиля',
                        subtitle: _selectedBackgroundName,
                        onTap: () => _showAppearance(context, AppearanceCategory.backgrounds),
                      ),
                    ]),
                    const SizedBox(height: 17),
                    _buildSectionHeading('НАСТРОЙКИ'),
                    const SizedBox(height: 8),
                    _buildMenuCard([
                      _ProfileMenuItem(
                        icon: Icons.person_outline_rounded,
                        title: 'Личные данные',
                        subtitle: 'Имя, аватар и данные аккаунта',
                        onTap: () => _showPersonalData(context),
                      ),
                      _ProfileMenuItem(
                        icon: Icons.track_changes_rounded,
                        title: 'Цели и напоминания',
                        subtitle: 'Дневная цель и расписание',
                        onTap: () => _showGoalsReminders(context),
                      ),
                      _ProfileMenuItem(
                        icon: Icons.notifications_none_rounded,
                        title: 'Уведомления',
                        subtitle: 'Активность, награды и события',
                        onTap: () => _showNotifications(context),
                      ),
                      _ProfileMenuItem(
                        icon: Icons.settings_outlined,
                        title: 'Настройки приложения',
                        subtitle: 'Предпочтения и конфигурация',
                        onTap: () => _showAppSettings(context),
                      ),
                      _ProfileMenuItem(
                        icon: Icons.help_outline_rounded,
                        title: 'Помощь и поддержка',
                        subtitle: 'Вопросы и обратная связь',
                        onTap: () => _showHelpSupport(context),
                      ),
                    ]),
                    const SizedBox(height: 13),
                    _buildLogoutButton(context),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(17, 12, 12, 10),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'ПРОФИЛЬ',
              style: TextStyle(
                color: _secondary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.15,
              ),
            ),
          ),
          Material(
            color: const Color(0xFF1B4938),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.of(context).pop(),
              child: const SizedBox(
                width: 34,
                height: 34,
                child: Icon(Icons.close_rounded, color: _secondary, size: 19),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayerCard() {
    final safeName = widget.displayName.trim().isEmpty ? 'Игрок Ludo-Step' : widget.displayName.trim();

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border.withValues(alpha: 0.85)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Stack(
          children: [
            Positioned.fill(
              child: _appearancePreferences.backgroundId == 'misty_ruins'
                  ? Image.asset(
                      'assets/profile_backgrounds/misty_ruins.png',
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.high,
                    )
                  : CustomPaint(
                      painter: ProfileBackgroundPainter(
                        styleId: _appearancePreferences.backgroundId,
                      ),
                    ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      const Color(0xFF061B14).withValues(alpha: 0.55),
                      const Color(0xFF0A3023).withValues(alpha: 0.76),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 13, 12, 11),
              child: Column(
                children: [
                  Row(
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          ProfileAvatar(
                            userId: ApiClient.instance.currentUser?.id,
                            size: 62,
                            borderColor: _appearancePreferences.frameId == 'bronze'
                                ? const Color(0xFFD9A96E)
                                : _mint,
                            backgroundColor: const Color(0xFF103E2F),
                            iconColor: _mintSoft,
                            borderWidth: 2,
                            frameOverlayAsset: _appearancePreferences.frameId == 'emerald_vine'
                                ? 'assets/profile_frames/emerald_vine.png'
                                : null,
                          ),
                          Positioned(
                            right: -1,
                            bottom: 0,
                            child: Container(
                              width: 21,
                              height: 21,
                              decoration: BoxDecoration(
                                color: _mint,
                                shape: BoxShape.circle,
                                border: Border.all(color: _background, width: 2),
                              ),
                              child: const Icon(
                                Icons.edit_rounded,
                                color: Color(0xFF073023),
                                size: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              safeName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _text,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _selectedTitleName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: _mintSoft,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (widget.email.trim().isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                widget.email.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: _muted,
                                  fontSize: 8,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _ProfileStat(
                          value: _formatNumber(widget.stepsToday),
                          label: 'Шагов сегодня',
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: _ProfileStat(
                          value: _isLoadingStreakSummary
                              ? '…'
                              : _currentStreak?.toString() ?? '—',
                          label: 'Текущая серия',
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: _ProfileStat(
                          value: _isLoadingStreakSummary
                              ? '…'
                              : _longestStreak?.toString() ?? '—',
                          label: 'Макс. серия',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeading(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: const TextStyle(
          color: _muted,
          fontSize: 9,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.0,
        ),
      ),
    );
  }

  Widget _buildMenuCard(List<_ProfileMenuItem> items) {
    return Container(
      decoration: BoxDecoration(
        color: _surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _border.withValues(alpha: 0.56)),
      ),
      child: Column(
        children: [
          for (var index = 0; index < items.length; index++) ...[
            _buildMenuRow(items[index]),
            if (index != items.length - 1)
              Padding(
                padding: const EdgeInsets.only(left: 48, right: 12),
                child: Divider(
                  height: 1,
                  thickness: 0.7,
                  color: _border.withValues(alpha: 0.35),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildMenuRow(_ProfileMenuItem item) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: item.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              SizedBox(
                width: 27,
                child: Icon(item.icon, color: _mint, size: 20),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _text,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _muted, fontSize: 9),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right_rounded,
                color: _muted,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLogoutButton(BuildContext context) {
    return Material(
      color: const Color(0xFF102E25),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _confirmLogout(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _danger.withValues(alpha: 0.18)),
          ),
          child: const Row(
            children: [
              Icon(Icons.logout_rounded, color: _danger, size: 19),
              SizedBox(width: 10),
              Text(
                'Выйти из аккаунта',
                style: TextStyle(
                  color: _danger,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Spacer(),
              Icon(Icons.chevron_right_rounded, color: _danger, size: 19),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.66),
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: const Color(0xFF0B3025),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(21),
            side: BorderSide(color: _border.withValues(alpha: 0.85)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 17),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 45,
                  height: 45,
                  decoration: const BoxDecoration(
                    color: Color(0xFF164333),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.person_outline_rounded,
                    color: _mintSoft,
                    size: 25,
                  ),
                ),
                const SizedBox(height: 13),
                const Text(
                  'Выйти из аккаунта?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _text,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 7),
                const Text(
                  'Вы сможете войти снова в любое время.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _secondary,
                    fontSize: 11,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 19),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 43,
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(dialogContext).pop(false),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _mintSoft,
                            side: BorderSide(color: _border.withValues(alpha: 0.8)),
                            backgroundColor: _surfaceLight,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11),
                            ),
                          ),
                          child: const Text('Остаться', style: TextStyle(fontSize: 11)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: SizedBox(
                        height: 43,
                        child: FilledButton(
                          onPressed: () => Navigator.of(dialogContext).pop(true),
                          style: FilledButton.styleFrom(
                            backgroundColor: _danger,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11),
                            ),
                          ),
                          child: const Text('Выйти', style: TextStyle(fontSize: 11)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    if (confirmed == true && context.mounted) {
      Navigator.of(context).pop('logout');
    }
  }

  Future<void> _showPersonalData(BuildContext context) async {
    final result = await showGeneralDialog<PersonalDataPanelResult>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Закрыть личные данные',
      barrierColor: Colors.black.withValues(alpha: 0.58),
      transitionDuration: const Duration(milliseconds: 340),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final screenSize = MediaQuery.sizeOf(dialogContext);
        final safePadding = MediaQuery.paddingOf(dialogContext);
        final panelWidth = math.min(screenSize.width * 0.81, 390.0);
        final availableHeight = screenSize.height - safePadding.vertical - 64;
        final panelHeight = math.min(availableHeight, 690.0);

        return SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: SizedBox(
                width: panelWidth,
                height: panelHeight,
                child: PersonalDataPanel(
                  displayName: widget.displayName,
                  email: widget.email,
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );

        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.08, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );

    if (result != null && context.mounted) {
      Navigator.of(context).pop(
        ProfilePanelFeedback(
          message: result.message,
          isError: result.isError,
        ),
      );
    }
  }

  Future<void> _showGoalsReminders(BuildContext context) async {
    final result = await showGeneralDialog<GoalsRemindersPanelResult>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Закрыть цели и напоминания',
      barrierColor: Colors.black.withValues(alpha: 0.58),
      transitionDuration: const Duration(milliseconds: 340),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final screenSize = MediaQuery.sizeOf(dialogContext);
        final safePadding = MediaQuery.paddingOf(dialogContext);
        final panelWidth = math.min(screenSize.width * 0.81, 390.0);
        final availableHeight = screenSize.height - safePadding.vertical - 64;
        final panelHeight = math.min(availableHeight, 690.0);

        return SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: SizedBox(
                width: panelWidth,
                height: panelHeight,
                child: const GoalsRemindersPanel(),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );

        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.08, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );

    if (result != null && context.mounted) {
      Navigator.of(context).pop(
        ProfilePanelFeedback(
          message: result.message,
          isError: result.isError,
        ),
      );
    }
  }

  Future<void> _showAppSettings(BuildContext context) async {
    final result = await showGeneralDialog<AppSettingsPanelResult>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Закрыть настройки приложения',
      barrierColor: Colors.black.withValues(alpha: 0.58),
      transitionDuration: const Duration(milliseconds: 340),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final screenSize = MediaQuery.sizeOf(dialogContext);
        final safePadding = MediaQuery.paddingOf(dialogContext);
        final panelWidth = math.min(screenSize.width * 0.81, 390.0);
        final availableHeight = screenSize.height - safePadding.vertical - 64;
        final panelHeight = math.min(availableHeight, 590.0);

        return SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: SizedBox(
                width: panelWidth,
                height: panelHeight,
                child: const AppSettingsPanel(),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );

        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.08, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );

    if (result != null && context.mounted) {
      Navigator.of(context).pop(
        ProfilePanelFeedback(
          message: result.message,
          isError: result.isError,
        ),
      );
    }
  }

  Future<void> _showNotifications(BuildContext context) async {
    final result = await showGeneralDialog<NotificationsPanelResult>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Закрыть уведомления',
      barrierColor: Colors.black.withValues(alpha: 0.58),
      transitionDuration: const Duration(milliseconds: 340),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final screenSize = MediaQuery.sizeOf(dialogContext);
        final safePadding = MediaQuery.paddingOf(dialogContext);
        final panelWidth = math.min(screenSize.width * 0.81, 390.0);
        final availableHeight = screenSize.height - safePadding.vertical - 64;
        final panelHeight = math.min(availableHeight, 590.0);

        return SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: SizedBox(
                width: panelWidth,
                height: panelHeight,
                child: const NotificationsPanel(),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );

        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.08, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );

    if (result != null && context.mounted) {
      Navigator.of(context).pop(
        ProfilePanelFeedback(
          message: result.message,
          isError: result.isError,
        ),
      );
    }
  }

  Future<void> _showHelpSupport(BuildContext context) async {
    final result = await showGeneralDialog<HelpSupportPanelResult>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Закрыть помощь и поддержку',
      barrierColor: Colors.black.withValues(alpha: 0.58),
      transitionDuration: const Duration(milliseconds: 340),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final screenSize = MediaQuery.sizeOf(dialogContext);
        final safePadding = MediaQuery.paddingOf(dialogContext);
        final panelWidth = math.min(screenSize.width * 0.81, 390.0);
        final availableHeight = screenSize.height - safePadding.vertical - 64;
        final panelHeight = math.min(availableHeight, 690.0);

        return SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: SizedBox(
                width: panelWidth,
                height: panelHeight,
                child: const HelpSupportPanel(),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );

        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.08, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );

    if (result != null && context.mounted) {
      if (result.openDeveloper) {
        Navigator.of(context).pop('developer');
        return;
      }
      Navigator.of(context).pop(
        ProfilePanelFeedback(
          message: result.message,
          isError: result.isError,
        ),
      );
    }
  }

  Future<void> _showAppearance(
    BuildContext context,
    AppearanceCategory category,
  ) async {
    final result = await showGeneralDialog<AppearancePanelResult>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Закрыть раздел внешнего вида',
      barrierColor: Colors.black.withValues(alpha: 0.58),
      transitionDuration: const Duration(milliseconds: 340),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final screenSize = MediaQuery.sizeOf(dialogContext);
        final safePadding = MediaQuery.paddingOf(dialogContext);
        final panelWidth = math.min(screenSize.width * 0.81, 390.0);
        final availableHeight = screenSize.height - safePadding.vertical - 64;
        final panelHeight = math.min(availableHeight, 690.0);

        return SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: SizedBox(
                width: panelWidth,
                height: panelHeight,
                child: AppearancePanel(category: category),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.08, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );

    if (result != null && context.mounted) {
      await _loadAppearancePreferences();
      if (!context.mounted) return;
      Navigator.of(context).pop(
        ProfilePanelFeedback(
          message: result.message,
          isError: result.isError,
        ),
      );
    }
  }

  String _formatNumber(int number) {
    final value = number.toString();
    final result = StringBuffer();
    for (var index = 0; index < value.length; index++) {
      if (index > 0 && (value.length - index) % 3 == 0) {
        result.write(' ');
      }
      result.write(value[index]);
    }
    return result.toString();
  }
}

class _ProfileStat extends StatelessWidget {
  const _ProfileStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 47),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF0A2B21).withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: const Color(0xFF39745A).withValues(alpha: 0.35)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                color: Color(0xFF77E4B7),
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFA8C1B5), fontSize: 8),
          ),
        ],
      ),
    );
  }
}

class _ProfileMenuItem {
  const _ProfileMenuItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
}

