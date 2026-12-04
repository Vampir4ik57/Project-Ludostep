import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../services/goals_reminder_settings.dart';
import '../services/notification_preferences.dart';
import '../services/walk_reminder_notification_service.dart';

class NotificationsPanelResult {
  const NotificationsPanelResult({
    required this.message,
    this.isError = false,
  });

  final String message;
  final bool isError;
}

/// Notification category switches. Changes are saved immediately per account.
class NotificationsPanel extends StatefulWidget {
  const NotificationsPanel({super.key});

  @override
  State<NotificationsPanel> createState() => _NotificationsPanelState();
}

class _NotificationsPanelState extends State<NotificationsPanel> {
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
  NotificationPreferences _preferences = const NotificationPreferences();
  NotificationPreferences _initialPreferences =
      const NotificationPreferences();
  bool _isLoading = true;
  bool _isSaving = false;
  String? _loadError;
  String? _inlineError;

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
      final preferences =
          await NotificationPreferencesStore.instance.load(userId);
      if (!mounted) return;
      setState(() {
        _userId = userId;
        _preferences = preferences;
        _initialPreferences = preferences;
        _isLoading = false;
        _loadError = null;
      });
    } catch (error, stackTrace) {
      debugPrint('Notification preferences load error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = 'Не удалось загрузить настройки. Попробуйте ещё раз.';
      });
    }
  }

  Future<void> _syncDailyActivitySchedule({
    required int userId,
    required bool enabled,
  }) async {
    final goals = await GoalsReminderSettingsStore.instance.load(userId);
    final shouldSchedule = enabled && goals.reminderEnabled;

    if (!shouldSchedule) {
      await WalkReminderNotificationService.instance.cancelAll();
      return;
    }

    final permissionGranted =
        await WalkReminderNotificationService.instance.requestPermission();
    if (!permissionGranted) {
      throw StateError(
        'Разрешите Ludo-Step отправлять уведомления в настройках устройства.',
      );
    }

    await WalkReminderNotificationService.instance.apply(goals);
  }

  Future<void> _updatePreference({
    required String key,
    required bool value,
  }) async {
    if (_isSaving || _isLoading || _userId == null) return;

    final userId = _userId!;
    final previous = _preferences;
    final updated = switch (key) {
      'dailyActivity' => previous.copyWith(dailyActivity: value),
      'streakRewards' => previous.copyWith(streakRewards: value),
      'gameEvents' => previous.copyWith(gameEvents: value),
      'appNews' => previous.copyWith(appNews: value),
      _ => previous,
    };

    if (updated.hasSameValuesAs(previous)) return;

    setState(() {
      _preferences = updated;
      _isSaving = true;
      _inlineError = null;
    });

    try {
      // The daily activity category is also the master switch for the
      // scheduled walk reminders configured in "Goals and reminders".
      if (key == 'dailyActivity') {
        await _syncDailyActivitySchedule(
          userId: userId,
          enabled: updated.dailyActivity,
        );
      }

      await NotificationPreferencesStore.instance.save(userId, updated);
    } catch (error, stackTrace) {
      debugPrint('Notification preferences save error: $error');
      debugPrintStack(stackTrace: stackTrace);

      // Roll back the optimistic switch and restore the previous schedule.
      try {
        if (key == 'dailyActivity') {
          await _syncDailyActivitySchedule(
            userId: userId,
            enabled: previous.dailyActivity,
          );
        }
      } catch (restoreError, restoreStackTrace) {
        debugPrint('Notification schedule rollback error: $restoreError');
        debugPrintStack(stackTrace: restoreStackTrace);
      }

      if (!mounted) return;
      setState(() {
        _preferences = previous;
        _inlineError = error is StateError
            ? error.message.toString()
            : 'Не удалось сохранить настройку. Попробуйте ещё раз.';
      });
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _close() {
    if (!mounted || _isSaving) return;
    if (_hasChanges) {
      Navigator.of(context).pop(
        const NotificationsPanelResult(
          message: 'Настройки уведомлений сохранены.',
        ),
      );
    } else {
      Navigator.of(context).pop();
    }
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
                    ? const Center(
                        child: CircularProgressIndicator(color: _mint),
                      )
                    : _loadError != null
                        ? _buildLoadError()
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(15, 5, 15, 14),
                            physics: const BouncingScrollPhysics(),
                            children: [
                              const Text(
                                'Выберите, о чём Ludo-Step будет вам напоминать',
                                style: TextStyle(
                                  color: _muted,
                                  fontSize: 10,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 14),
                              _buildPreferenceTile(
                                icon: Icons.directions_walk_rounded,
                                title: 'Ежедневная активность',
                                subtitle: 'Напоминание о прогулке',
                                value: _preferences.dailyActivity,
                                onChanged: (value) => _updatePreference(
                                  key: 'dailyActivity',
                                  value: value,
                                ),
                              ),
                              const SizedBox(height: 9),
                              _buildPreferenceTile(
                                icon: Icons.shield_outlined,
                                title: 'Серии и неполученная награда',
                                subtitle: 'Напоминания о серии и доступной награде',
                                value: _preferences.streakRewards,
                                onChanged: (value) => _updatePreference(
                                  key: 'streakRewards',
                                  value: value,
                                ),
                              ),
                              const SizedBox(height: 9),
                              _buildPreferenceTile(
                                icon: Icons.notifications_active_outlined,
                                title: 'Игровые события',
                                subtitle: 'Новые события, цели и награды',
                                value: _preferences.gameEvents,
                                onChanged: (value) => _updatePreference(
                                  key: 'gameEvents',
                                  value: value,
                                ),
                              ),
                              const SizedBox(height: 9),
                              _buildPreferenceTile(
                                icon: Icons.mail_outline_rounded,
                                title: 'Новости приложения',
                                subtitle: 'Обновления и важные объявления',
                                value: _preferences.appNews,
                                onChanged: (value) => _updatePreference(
                                  key: 'appNews',
                                  value: value,
                                ),
                              ),
                              if (_inlineError != null) ...[
                                const SizedBox(height: 11),
                                _buildInlineError(_inlineError!),
                              ],
                              const SizedBox(height: 12),
                              _buildInformationNote(),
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
              'УВЕДОМЛЕНИЯ',
              style: TextStyle(
                color: _text,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
          if (_isSaving)
            const SizedBox(
              width: 15,
              height: 15,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: _mint,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPreferenceTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 170),
      padding: const EdgeInsets.fromLTRB(11, 9, 7, 9),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: _border.withValues(alpha: 0.58)),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: const Color(0xFF194C38),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: _mint, size: 19),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: _text,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 8,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Switch(
            value: value,
            onChanged: _isSaving ? null : onChanged,
            activeColor: _mintSoft,
            activeTrackColor: const Color(0xFF287C5B),
            inactiveThumbColor: _muted,
            inactiveTrackColor: const Color(0xFF29483A),
          ),
        ],
      ),
    );
  }

  Widget _buildInformationNote() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF12392B),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: _border.withValues(alpha: 0.38)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, color: _mintSoft, size: 16),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Напоминание о прогулке настраивается в разделе «Цели и напоминания». Остальные категории будут использоваться для игровых событий и новостей приложения.',
              style: TextStyle(color: _secondary, fontSize: 9, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineError(String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: _danger.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: _danger.withValues(alpha: 0.42)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: _danger, size: 16),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xFFFFB8AE),
                fontSize: 9,
                height: 1.35,
              ),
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
              style: const TextStyle(
                color: _secondary,
                fontSize: 12,
                height: 1.4,
              ),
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
