import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../step_tracking/services/health_permission_service.dart';
import '../services/app_settings_preferences.dart';
import '../../../core/network/api_client.dart';

class AppSettingsPanelResult {
  const AppSettingsPanelResult({
    required this.message,
    this.isError = false,
  });

  final String message;
  final bool isError;
}

class AppSettingsPanel extends StatefulWidget {
  const AppSettingsPanel({super.key});

  @override
  State<AppSettingsPanel> createState() => _AppSettingsPanelState();
}

class _AppSettingsPanelState extends State<AppSettingsPanel> {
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

  int? _userId;
  AppSettingsPreferences _preferences = const AppSettingsPreferences();
  AppSettingsPreferences _initialPreferences =
      const AppSettingsPreferences();
  bool _isLoading = true;
  bool _isSaving = false;
  String? _loadError;
  String? _saveError;

  bool get _hasChanges =>
      !_preferences.hasSameValuesAs(_initialPreferences);

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final userId = ApiClient.instance.currentUser?.id;
    if (userId == null) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = 'Не удалось определить аккаунт. Войдите в приложение заново.';
      });
      return;
    }

    try {
      final loaded = await AppSettingsPreferencesStore.instance.load(userId);
      if (!mounted) return;
      setState(() {
        _userId = userId;
        _preferences = loaded;
        _initialPreferences = loaded;
        _isLoading = false;
        _loadError = null;
      });
    } catch (error, stackTrace) {
      debugPrint('App settings load error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = 'Не удалось загрузить настройки. Попробуйте ещё раз.';
      });
    }
  }

  Future<void> _setDistanceUnit(String unit) async {
    if (_isSaving || _isLoading || _userId == null) return;
    if (unit == _preferences.distanceUnit) return;

    final previous = _preferences;
    final updated = previous.copyWith(distanceUnit: unit);

    setState(() {
      _preferences = updated;
      _isSaving = true;
      _saveError = null;
    });

    try {
      await AppSettingsPreferencesStore.instance.save(_userId!, updated);
      if (!mounted) return;
      setState(() {
        // Keep the originally loaded value so closing the panel reports that
        // a preference changed and the home screen can refresh its distance.
        _saveError = null;
      });
    } catch (error, stackTrace) {
      debugPrint('App settings save error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      setState(() {
        _preferences = previous;
        _saveError = 'Не удалось сохранить единицы измерения. Попробуйте ещё раз.';
      });
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _close() {
    if (_isSaving) return;
    if (_hasChanges) {
      Navigator.of(context).pop(
        const AppSettingsPanelResult(
          message: 'Настройки приложения сохранены.',
        ),
      );
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _showDistanceUnits() async {
    final selected = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _surfaceLight,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Единицы расстояния',
          style: TextStyle(color: _text, fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildChoice(
              context: dialogContext,
              title: 'Километры',
              subtitle: 'км',
              value: 'km',
            ),
            const SizedBox(height: 7),
            _buildChoice(
              context: dialogContext,
              title: 'Мили',
              subtitle: 'mi',
              value: 'mi',
            ),
          ],
        ),
      ),
    );

    if (selected != null) await _setDistanceUnit(selected);
  }

  Widget _buildChoice({
    required BuildContext context,
    required String title,
    required String subtitle,
    required String value,
  }) {
    final isSelected = _preferences.distanceUnit == value;
    return Material(
      color: isSelected ? const Color(0xFF1B5941) : _surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).pop(value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: _text,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(subtitle, style: const TextStyle(color: _muted, fontSize: 11)),
              const SizedBox(width: 9),
              Icon(
                isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: isSelected ? _mint : _muted,
                size: 19,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showLanguageInfo() async {
    await _showInfoDialog(
      title: 'Язык интерфейса',
      message: 'Сейчас Ludo-Step доступен на русском языке. Другие языки появятся в следующих обновлениях.',
    );
  }

  Future<void> _showThemeInfo() async {
    await _showInfoDialog(
      title: 'Тема оформления',
      message: 'Сейчас используется тёмная тема Ludo-Step. Дополнительные варианты оформления появятся позже.',
    );
  }

  Future<void> _showPrivacyInfo() async {
    await _showInfoDialog(
      title: 'Конфиденциальность',
      message: 'Данные аккаунта и игровой прогресс сохраняются в вашей учётной записи. Настройки интерфейса хранятся на этом устройстве отдельно для каждого аккаунта. Доступ к шагам и уведомлениям можно изменить в системных настройках устройства.',
    );
  }

  Future<void> _showAbout() async {
    await _showInfoDialog(
      title: 'О приложении',
      message: 'Ludo-Step\nВерсия 1.0.0\n\nДвигайся, исследуй и открывай новые маршруты.',
    );
  }

  Future<void> _showInfoDialog({
    required String title,
    required String message,
  }) async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _surfaceLight,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          title,
          style: const TextStyle(color: _text, fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Text(
          message,
          style: const TextStyle(color: _secondary, fontSize: 12, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Понятно', style: TextStyle(color: _mintSoft)),
          ),
        ],
      ),
    );
  }

  Future<void> _showPermissions() async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (_) => const _PermissionsDialog(),
    );
  }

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
              _buildHeader(),
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator(color: _mint))
                    : _loadError != null
                        ? _buildLoadError()
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(15, 5, 15, 16),
                            physics: const BouncingScrollPhysics(),
                            children: [
                              const Text(
                                'ПЕРСОНАЛЬНЫЕ ПАРАМЕТРЫ ИНТЕРФЕЙСА',
                                style: TextStyle(
                                  color: _muted,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.65,
                                ),
                              ),
                              const SizedBox(height: 9),
                              _buildSettingsCard([
                                _SettingsTile(
                                  icon: Icons.language_rounded,
                                  title: 'Язык интерфейса',
                                  subtitle: 'Русский',
                                  onTap: _showLanguageInfo,
                                ),
                                _SettingsTile(
                                  icon: Icons.straighten_rounded,
                                  title: 'Единицы расстояния',
                                  subtitle: _preferences.distanceUnitTitle,
                                  onTap: _isSaving ? null : _showDistanceUnits,
                                ),
                                _SettingsTile(
                                  icon: Icons.dark_mode_outlined,
                                  title: 'Тема оформления',
                                  subtitle: 'Тёмная',
                                  onTap: _showThemeInfo,
                                ),
                              ]),
                              const SizedBox(height: 16),
                              const Text(
                                'СИСТЕМА',
                                style: TextStyle(
                                  color: _muted,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                ),
                              ),
                              const SizedBox(height: 9),
                              _buildSettingsCard([
                                _SettingsTile(
                                  icon: Icons.tune_rounded,
                                  title: 'Разрешения приложения',
                                  subtitle: 'Просмотр доступа к шагам и уведомлениям',
                                  onTap: _showPermissions,
                                ),
                                _SettingsTile(
                                  icon: Icons.verified_user_outlined,
                                  title: 'Конфиденциальность',
                                  subtitle: 'Данные и разрешения',
                                  onTap: _showPrivacyInfo,
                                ),
                                _SettingsTile(
                                  icon: Icons.info_outline_rounded,
                                  title: 'О приложении',
                                  subtitle: 'Версия 1.0.0',
                                  onTap: _showAbout,
                                ),
                              ]),
                              if (_saveError != null) ...[
                                const SizedBox(height: 12),
                                _buildError(_saveError!),
                              ],
                              const SizedBox(height: 10),
                              if (_isSaving)
                                const Center(
                                  child: SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: _mint,
                                    ),
                                  ),
                                ),
                            ],
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(13, 12, 14, 10),
      child: Row(
        children: [
          Material(
            color: const Color(0xFF174634),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _isSaving ? null : _close,
              child: const SizedBox(
                width: 34,
                height: 34,
                child: Icon(Icons.arrow_back_rounded, color: _secondary, size: 19),
              ),
            ),
          ),
          const SizedBox(width: 11),
          const Expanded(
            child: Text(
              'НАСТРОЙКИ ПРИЛОЖЕНИЯ',
              style: TextStyle(
                color: _text,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.55,
              ),
            ),
          ),
          if (_isSaving)
            const SizedBox(
              width: 15,
              height: 15,
              child: CircularProgressIndicator(strokeWidth: 2, color: _mint),
            ),
        ],
      ),
    );
  }

  Widget _buildSettingsCard(List<_SettingsTile> tiles) {
    return Container(
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border.withValues(alpha: 0.58)),
      ),
      child: Column(
        children: [
          for (var index = 0; index < tiles.length; index++) ...[
            tiles[index],
            if (index != tiles.length - 1)
              Divider(
                height: 1,
                thickness: 0.6,
                indent: 49,
                endIndent: 10,
                color: _border.withValues(alpha: 0.42),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildError(String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: _danger.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _danger.withValues(alpha: 0.42)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: _danger, size: 16),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: Color(0xFFFFB8AE), fontSize: 10, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, color: _danger, size: 32),
            const SizedBox(height: 10),
            Text(
              _loadError!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _secondary, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: _isLoading ? null : _loadPreferences,
              style: OutlinedButton.styleFrom(foregroundColor: _mintSoft),
              child: const Text('Повторить'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: const Color(0xFF194C38),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: const Color(0xFF45D5A0), size: 18),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Color(0xFFF0F7F2),
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Color(0xFF78998B),
                        fontSize: 8,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF78998B), size: 19),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionsDialog extends StatefulWidget {
  const _PermissionsDialog();

  @override
  State<_PermissionsDialog> createState() => _PermissionsDialogState();
}

class _PermissionsDialogState extends State<_PermissionsDialog> {
  bool _isLoading = true;
  bool? _activityGranted;
  bool? _stepsGranted;
  bool? _notificationsGranted;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      bool? activityGranted;
      if (Platform.isAndroid) {
        final status = await Permission.activityRecognition.status;
        activityGranted = status.isGranted;
      }

      final stepsGranted =
          await HealthPermissionService().hasStepsPermission();
      final notificationStatus = await Permission.notification.status;

      if (!mounted) return;
      setState(() {
        _activityGranted = activityGranted;
        _stepsGranted = stepsGranted;
        _notificationsGranted = notificationStatus.isGranted;
        _isLoading = false;
      });
    } catch (error, stackTrace) {
      debugPrint('App permissions check error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'Не удалось проверить все разрешения. Обновите статус или откройте настройки устройства.';
      });
    }
  }

  Future<void> _openSystemSettings() async {
    await openAppSettings();
  }

  Future<void> _openHealthSettings() async {
    if (Platform.isAndroid) {
      final opened = await HealthPermissionService().openHealthConnectSettings();
      if (!opened && mounted) await openAppSettings();
    } else {
      await openAppSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF10382B),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text(
        'Разрешения приложения',
        style: TextStyle(color: Color(0xFFF0F7F2), fontSize: 16, fontWeight: FontWeight.w700),
      ),
      content: SizedBox(
        width: 340,
        child: _isLoading
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 22),
                child: Center(child: CircularProgressIndicator(color: Color(0xFF45D5A0))),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (Platform.isAndroid)
                    _PermissionStatusRow(
                      icon: Icons.directions_walk_rounded,
                      title: 'Физическая активность',
                      granted: _activityGranted,
                    ),
                  _PermissionStatusRow(
                    icon: Icons.health_and_safety_outlined,
                    title: Platform.isAndroid ? 'Health Connect — шаги' : 'Доступ к данным о шагах',
                    granted: _stepsGranted,
                  ),
                  const SizedBox(height: 7),
                  _PermissionStatusRow(
                    icon: Icons.notifications_none_rounded,
                    title: 'Уведомления',
                    granted: _notificationsGranted,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: const TextStyle(color: Color(0xFFFFB8AE), fontSize: 10, height: 1.35),
                    ),
                  ],
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : _refresh,
          child: const Text('Обновить', style: TextStyle(color: Color(0xFF8AE8C2))),
        ),
        TextButton(
          onPressed: _openSystemSettings,
          child: const Text('Настройки устройства', style: TextStyle(color: Color(0xFF8AE8C2))),
        ),
        if (Platform.isAndroid)
          TextButton(
            onPressed: _openHealthSettings,
            child: const Text('Health Connect', style: TextStyle(color: Color(0xFF8AE8C2))),
          ),
      ],
    );
  }
}

class _PermissionStatusRow extends StatelessWidget {
  const _PermissionStatusRow({
    required this.icon,
    required this.title,
    required this.granted,
  });

  final IconData icon;
  final String title;
  final bool? granted;

  @override
  Widget build(BuildContext context) {
    final color = granted == true
        ? const Color(0xFF45D5A0)
        : const Color(0xFFE17064);
    final status = granted == true ? 'Разрешено' : 'Не предоставлено';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF8AE8C2), size: 19),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(color: Color(0xFFF0F7F2), fontSize: 11),
            ),
          ),
          Text(
            status,
            style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
