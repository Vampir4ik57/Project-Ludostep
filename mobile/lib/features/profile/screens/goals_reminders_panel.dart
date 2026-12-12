import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../services/goals_reminder_settings.dart';
import '../services/daily_goal_schedule.dart';
import '../services/notification_preferences.dart';
import '../services/walk_reminder_notification_service.dart';

class GoalsRemindersPanelResult {
  const GoalsRemindersPanelResult({
    required this.message,
    this.isError = false,
  });

  final String message;
  final bool isError;
}

/// Экран дневной цели и расписания локальных напоминаний.
class GoalsRemindersPanel extends StatefulWidget {
  const GoalsRemindersPanel({super.key});

  @override
  State<GoalsRemindersPanel> createState() => _GoalsRemindersPanelState();
}

class _GoalsRemindersPanelState extends State<GoalsRemindersPanel> {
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

  static const List<String> _weekdayLabels = [
    'ПН',
    'ВТ',
    'СР',
    'ЧТ',
    'ПТ',
    'СБ',
    'ВС',
  ];

  int? _userId;
  int _dailyGoal = 10000;
  bool _reminderEnabled = true;
  int _reminderHour = 19;
  int _reminderMinute = 0;
  Set<int> _selectedWeekdays = {1, 2, 3, 4, 5};

  GoalsReminderSettings _initialSettings = const GoalsReminderSettings();
  bool _isLoading = true;
  bool _isSaving = false;
  String? _loadError;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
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
      final settings = await GoalsReminderSettingsStore.instance.load(userId);
      if (!mounted) return;
      setState(() {
        _userId = userId;
        _applyToForm(settings);
        _initialSettings = settings;
        _isLoading = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Goals settings load error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = 'Не удалось загрузить настройки. Попробуйте ещё раз.';
      });
    }
  }

  void _applyToForm(GoalsReminderSettings settings) {
    _dailyGoal = settings.dailyStepGoal;
    _reminderEnabled = settings.reminderEnabled;
    _reminderHour = settings.reminderHour;
    _reminderMinute = settings.reminderMinute;
    _selectedWeekdays = settings.reminderWeekdays.toSet();
  }

  GoalsReminderSettings get _currentSettings => GoalsReminderSettings(
        dailyStepGoal: _dailyGoal,
        reminderEnabled: _reminderEnabled,
        reminderHour: _reminderHour,
        reminderMinute: _reminderMinute,
        reminderWeekdays: (_selectedWeekdays.toList()..sort()),
      );

  bool get _hasChanges => !_currentSettings.hasSameValuesAs(_initialSettings);

  String get _formattedTime =>
      '${_reminderHour.toString().padLeft(2, '0')}:${_reminderMinute.toString().padLeft(2, '0')}';

  String _formatNumber(int value) {
    final text = value.toString();
    final result = StringBuffer();
    for (var index = 0; index < text.length; index++) {
      if (index > 0 && (text.length - index) % 3 == 0) {
        result.write(' ');
      }
      result.write(text[index]);
    }
    return result.toString();
  }

  Future<void> _selectReminderTime() async {
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _reminderHour, minute: _reminderMinute),
      builder: (dialogContext, child) {
        final theme = Theme.of(dialogContext);
        return Theme(
          data: theme.copyWith(
            colorScheme: theme.colorScheme.copyWith(
              primary: _mint,
              onPrimary: const Color(0xFF06251A),
              surface: _surface,
              onSurface: _text,
            ),
            timePickerTheme: const TimePickerThemeData(
              backgroundColor: _background,
              hourMinuteColor: _surfaceLight,
              hourMinuteTextColor: _text,
              dialHandColor: _mint,
              dialBackgroundColor: _surfaceLight,
              dayPeriodColor: _surfaceLight,
              dayPeriodTextColor: _text,
              entryModeIconColor: _mintSoft,
            ),
          ),
          child: MediaQuery(
            data: MediaQuery.of(dialogContext).copyWith(
              alwaysUse24HourFormat: true,
            ),
            child: child!,
          ),
        );
      },
    );

    if (selected == null || !mounted) return;
    setState(() {
      _reminderHour = selected.hour;
      _reminderMinute = selected.minute;
      _inlineError = null;
    });
  }

  void _toggleWeekday(int weekday) {
    setState(() {
      if (_selectedWeekdays.contains(weekday)) {
        _selectedWeekdays.remove(weekday);
      } else {
        _selectedWeekdays.add(weekday);
      }
      _inlineError = null;
    });
  }

  void _finish(String message, {bool isError = false}) {
    if (!mounted) return;
    Navigator.of(context).pop(
      GoalsRemindersPanelResult(message: message, isError: isError),
    );
  }

  Future<void> _syncWalkReminderSchedule({
    required GoalsReminderSettings settings,
    required bool dailyActivityEnabled,
  }) async {
    if (!dailyActivityEnabled || !settings.reminderEnabled) {
      await WalkReminderNotificationService.instance.cancelAll();
      return;
    }

    await WalkReminderNotificationService.instance.apply(settings);
  }

  Future<void> _saveSettings() async {
    if (_isSaving || _isLoading) return;

    if (!_hasChanges) {
      _finish('Вы не изменили настройки целей и напоминаний.', isError: true);
      return;
    }

    if (_reminderEnabled && _selectedWeekdays.isEmpty) {
      setState(() {
        _inlineError = 'Выберите хотя бы один день для напоминания.';
      });
      return;
    }

    final userId = _userId;
    if (userId == null) {
      _finish('Не удалось определить аккаунт.', isError: true);
      return;
    }

    setState(() {
      _isSaving = true;
      _inlineError = null;
    });

    final settings = _currentSettings;
    final goalChanged = settings.dailyStepGoal != _initialSettings.dailyStepGoal;
    var settingsSaved = false;
    var goalScheduleAttempted = false;

    try {
      final notificationPreferences =
          await NotificationPreferencesStore.instance.load(userId);
      final shouldScheduleWalkReminder =
          settings.reminderEnabled && notificationPreferences.dailyActivity;

      if (shouldScheduleWalkReminder) {
        final permissionGranted =
            await WalkReminderNotificationService.instance.requestPermission();
        if (!permissionGranted) {
          if (!mounted) return;
          setState(() {
            _isSaving = false;
            _inlineError =
                'Разрешите Ludo-Step отправлять уведомления в настройках устройства или отключите напоминание.';
          });
          return;
        }
      }

      // Планируем новую цель ДО обновления пользовательской настройки.
      // Так HomeScreen не сможет успеть прочитать уже новое значение и
      // ошибочно применить его к текущему дню, пока расписание ещё не записано.
      if (goalChanged) {
        goalScheduleAttempted = true;
        await DailyGoalScheduleStore.instance.scheduleGoalChange(
          userId: userId,
          previousGoal: _initialSettings.dailyStepGoal,
          newGoal: settings.dailyStepGoal,
        );
      }

      await GoalsReminderSettingsStore.instance.save(userId, settings);
      settingsSaved = true;

      try {
        await _syncWalkReminderSchedule(
          settings: settings,
          dailyActivityEnabled: notificationPreferences.dailyActivity,
        );
      } catch (error, stackTrace) {
        debugPrint('Walk reminder scheduling error: $error');
        debugPrintStack(stackTrace: stackTrace);

        // If scheduling fails, restore both the previous form values and
        // the previous pending-goal state.
        await GoalsReminderSettingsStore.instance.save(userId, _initialSettings);
        if (goalChanged) {
          try {
            await DailyGoalScheduleStore.instance.scheduleGoalChange(
              userId: userId,
              previousGoal: settings.dailyStepGoal,
              newGoal: _initialSettings.dailyStepGoal,
            );
          } catch (restoreGoalError, restoreGoalStackTrace) {
            debugPrint('Daily goal schedule rollback error: $restoreGoalError');
            debugPrintStack(stackTrace: restoreGoalStackTrace);
          }
        }
        try {
          await _syncWalkReminderSchedule(
            settings: _initialSettings,
            dailyActivityEnabled: notificationPreferences.dailyActivity,
          );
        } catch (_) {
          // Keep the original scheduling error for the user.
        }
        _finish(
          'Не удалось настроить напоминания. Проверьте разрешения устройства.',
          isError: true,
        );
        return;
      }

      _finish(
        goalChanged
            ? 'Новая дневная цель сохранена и начнёт действовать завтра. До конца сегодняшнего дня главная страница и задания используют прежнюю цель.'
            : 'Цель и расписание напоминаний сохранены.',
      );
    } catch (error, stackTrace) {
      debugPrint('Goals settings save error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (settingsSaved || goalScheduleAttempted) {
        try {
          if (settingsSaved) {
            await GoalsReminderSettingsStore.instance.save(userId, _initialSettings);
          }
          if (goalScheduleAttempted) {
            await DailyGoalScheduleStore.instance.scheduleGoalChange(
              userId: userId,
              previousGoal: settings.dailyStepGoal,
              newGoal: _initialSettings.dailyStepGoal,
            );
          }
        } catch (restoreError, restoreStackTrace) {
          debugPrint('Goals settings rollback error: $restoreError');
          debugPrintStack(stackTrace: restoreStackTrace);
        }
      }
      _finish('Не удалось сохранить настройки.', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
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
                            padding: const EdgeInsets.fromLTRB(15, 5, 15, 12),
                            physics: const BouncingScrollPhysics(),
                            children: [
                              const Text(
                                'Настройте личный режим активности',
                                style: TextStyle(
                                  color: _muted,
                                  fontSize: 10,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 13),
                              _buildDailyGoalCard(),
                              const SizedBox(height: 18),
                              _buildSectionTitle('НАПОМИНАНИЯ'),
                              const SizedBox(height: 8),
                              _buildReminderToggle(),
                              const SizedBox(height: 8),
                              _buildReminderTime(),
                              const SizedBox(height: 16),
                              _buildWeekdaySelector(),
                              if (_inlineError != null) ...[
                                const SizedBox(height: 10),
                                _buildInlineError(_inlineError!),
                              ],
                              const SizedBox(height: 11),
                              _buildInformationNote(),
                              const SizedBox(height: 8),
                            ],
                          ),
              ),
              _buildSaveButton(),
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
              onTap: _isSaving ? null : () => Navigator.of(context).pop(),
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
              'ЦЕЛИ И НАПОМИНАНИЯ',
              style: TextStyle(
                color: _text,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.55,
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
              style: const TextStyle(color: _secondary, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: _loadSettings,
              style: OutlinedButton.styleFrom(foregroundColor: _mintSoft),
              child: const Text('Повторить'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDailyGoalCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border.withValues(alpha: 0.72)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'ЕЖЕДНЕВНАЯ ЦЕЛЬ',
            style: TextStyle(
              color: _muted,
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: Text(
                    _formatNumber(_dailyGoal),
                    key: ValueKey<int>(_dailyGoal),
                    style: const TextStyle(
                      color: _text,
                      fontSize: 27,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.1,
                    ),
                  ),
                ),
              ),
              _goalStepButton(
                icon: Icons.remove_rounded,
                onPressed: _dailyGoal <= GoalsReminderSettings.minDailyStepGoal
                    ? null
                    : () => setState(() {
                          _dailyGoal = (_dailyGoal -
                                  GoalsReminderSettings.dailyStepGoalStep)
                              .clamp(
                            GoalsReminderSettings.minDailyStepGoal,
                            GoalsReminderSettings.maxDailyStepGoal,
                          )
                              .toInt();
                          _inlineError = null;
                        }),
              ),
              const SizedBox(width: 7),
              _goalStepButton(
                icon: Icons.add_rounded,
                onPressed: _dailyGoal >= GoalsReminderSettings.maxDailyStepGoal
                    ? null
                    : () => setState(() {
                          _dailyGoal = (_dailyGoal +
                                  GoalsReminderSettings.dailyStepGoalStep)
                              .clamp(
                            GoalsReminderSettings.minDailyStepGoal,
                            GoalsReminderSettings.maxDailyStepGoal,
                          )
                              .toInt();
                          _inlineError = null;
                        }),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Изменение цели вступает в силу на следующий день. До конца сегодняшнего дня главная страница и задания используют текущую цель.',
            style: TextStyle(
              color: _secondary,
              fontSize: 11,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 6),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: _mint,
              inactiveTrackColor: const Color(0xFF315B49),
              thumbColor: _mintSoft,
              overlayColor: _mint.withValues(alpha: 0.12),
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
            ),
            child: Slider(
              min: GoalsReminderSettings.minDailyStepGoal.toDouble(),
              max: GoalsReminderSettings.maxDailyStepGoal.toDouble(),
              divisions: 20,
              value: _dailyGoal.toDouble(),
              onChanged: (value) {
                setState(() {
                  _dailyGoal = value.round();
                  _inlineError = null;
                });
              },
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('5 000', style: TextStyle(color: _muted, fontSize: 9)),
                Text('15 000', style: TextStyle(color: _muted, fontSize: 9)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _goalStepButton({required IconData icon, VoidCallback? onPressed}) {
    return Material(
      color: const Color(0xFF174735),
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: _isSaving ? null : onPressed,
        child: SizedBox(
          width: 34,
          height: 32,
          child: Icon(
            icon,
            color: onPressed == null ? _muted : _mintSoft,
            size: 18,
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        color: _muted,
        fontSize: 9,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
      ),
    );
  }

  Widget _buildReminderToggle() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 9, 10),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: _border.withValues(alpha: 0.58)),
      ),
      child: Row(
        children: [
          Container(
            width: 31,
            height: 31,
            decoration: BoxDecoration(
              color: const Color(0xFF194C38),
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(Icons.directions_walk_rounded, color: _mint, size: 19),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Напоминать о прогулке',
                  style: TextStyle(color: _text, fontSize: 11, fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 3),
                Text(
                  'Ежедневное напоминание по расписанию',
                  style: TextStyle(color: _muted, fontSize: 9),
                ),
              ],
            ),
          ),
          Switch(
            value: _reminderEnabled,
            onChanged: _isSaving
                ? null
                : (value) {
                    setState(() {
                      _reminderEnabled = value;
                      _inlineError = null;
                    });
                  },
            activeColor: _mintSoft,
            activeTrackColor: const Color(0xFF287C5B),
            inactiveThumbColor: _muted,
            inactiveTrackColor: const Color(0xFF29483A),
          ),
        ],
      ),
    );
  }

  Widget _buildReminderTime() {
    return Material(
      color: _surface,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: _isSaving || !_reminderEnabled ? null : _selectReminderTime,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: _border.withValues(alpha: 0.58)),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Время напоминания о прогулке',
                  style: TextStyle(color: _secondary, fontSize: 10),
                ),
              ),
              Text(
                _formattedTime,
                style: TextStyle(
                  color: _reminderEnabled ? _mintSoft : _muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 5),
              Icon(
                Icons.chevron_right_rounded,
                color: _reminderEnabled ? _muted : _muted.withValues(alpha: 0.45),
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWeekdaySelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'ДНИ НЕДЕЛИ, В КОТОРЫЕ СТОИТ НАПОМИНАТЬ',
          style: TextStyle(
            color: _muted,
            fontSize: 8,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 9),
        Row(
          children: List.generate(7, (index) {
            final weekday = index + 1;
            final selected = _selectedWeekdays.contains(weekday);
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: index == 6 ? 0 : 5),
                child: GestureDetector(
                  onTap: _isSaving || !_reminderEnabled
                      ? null
                      : () => _toggleWeekday(weekday),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected && _reminderEnabled
                          ? const Color(0xFF258A65)
                          : const Color(0xFF14392B),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: selected && _reminderEnabled
                            ? _mint.withValues(alpha: 0.72)
                            : _border.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      _weekdayLabels[index],
                      style: TextStyle(
                        color: selected && _reminderEnabled ? _text : _muted,
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ],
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
              'Новая дневная цель применяется со следующего дня. До смены даты главный экран, серия и задания продолжают использовать прежнюю цель. Напоминания приходят в выбранные дни по местному времени устройства.',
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
              style: const TextStyle(color: Color(0xFFFFB8AE), fontSize: 9, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSaveButton() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(15, 9, 15, 14),
      child: SizedBox(
        width: double.infinity,
        height: 43,
        child: FilledButton(
          onPressed: _isLoading || _loadError != null || _isSaving
              ? null
              : _saveSettings,
          style: FilledButton.styleFrom(
            backgroundColor: _mint,
            disabledBackgroundColor: _mint.withValues(alpha: 0.45),
            foregroundColor: const Color(0xFF073023),
            disabledForegroundColor: const Color(0xFF073023).withValues(alpha: 0.7),
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
          ),
          child: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFF073023),
                  ),
                )
              : const Text(
                  'Сохранить настройки',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
        ),
      ),
    );
  }
}
