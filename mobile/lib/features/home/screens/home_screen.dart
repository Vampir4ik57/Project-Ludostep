import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/server_config.dart';
import '../../developer/developer_screen.dart';
import '../../onboarding/screens/welcome_screen.dart';
import '../../profile/widgets/profile_panel.dart';
import '../../profile/services/app_settings_preferences.dart';
import '../../profile/services/goals_reminder_settings.dart';
import '../../profile/services/walk_reminder_notification_service.dart';
import '../../step_tracking/services/step_tracking_service.dart';
import '../../step_tracking/services/background_step_service.dart';
import '../../step_tracking/services/step_sync_service.dart';
import '../../step_tracking/services/step_sync_runtime.dart';
import '../../step_tracking/sources/health_connect_step_source.dart';
import '../../step_tracking/repositories/step_repository.dart';
import '../../step_tracking/repositories/step_attribution_repository.dart';
import '../../step_tracking/models/daily_steps.dart';
import '../../tasks/screens/tasks_screen.dart';
import '../../inventory/screens/inventory_screen.dart';
import '../../inventory/services/bonus_inventory_service.dart';
import '../../resources/repositories/resource_cache.dart';
import '../../streaks/models/streak_status.dart';

// ==============================================
// LUDO-STEP DESIGN SYSTEM
// ==============================================

class _HomeColors
{
  static const background = Color(0xFF071C16);
  static const surface = Color(0xFF102E24);
  static const surfaceLight = Color(0xFF15382C);
  static const surfaceDark = Color(0xFF0B251C);

  static const mint = Color(0xFF51DCA7);
  static const mintBright = Color(0xFF83EBC0);
  static const amber = Color(0xFFD9A96E);

  static const text = Color(0xFFF1F7F3);
  static const secondary = Color(0xFFA5BDB1);
  static const muted = Color(0xFF789588);

  static const border = Color(0xFF285442);
  static const track = Color(0xFF204234);
  static const navigation = Color(0xFF172720);
}

// ==============================================
// HOME SCREEN
// ==============================================

class HomeScreen extends StatefulWidget
{
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin
{
  // 0 — задания, 1 — колесо, 2 — главная,
  // 3 — награды, 4 — карта.
  int _selectedIndex = 2;
  int _tasksRevision = 0;

  final ScrollController _scrollController = ScrollController(
    initialScrollOffset: 0,
    keepScrollOffset: false,
  );

  late final _stepService = StepTrackingService(
    HealthConnectStepSource(), _ForegroundStepRepository((id) =>
      mounted && !_isLoggingOut && ApiClient.instance.currentUser?.id == id),
  );

  Timer? _stepTimer;
  StreamSubscription<List<ConnectivityResult>>? _networkSubscription;
  int _networkRevision = 0;
  bool _networkActive = true;
  late final _stepSync = StepSyncCoordinator(_syncStepsAndResources);
  int? _resourceBalance;
  int _resourceReadRevision = 0;
  Future<void>? _stepRefresh;
  bool _syncScheduled = false;
  bool _schedulingSync = false;
  bool _backgroundScheduled = false;
  bool _backgroundChecked = false;
  bool _configuringBackground = false;
  String? _lastStepHistoryDate;
  int? _lastStepHistoryUser;
  int _stepsToday = 0;
  bool _isLoadingSteps = true;
  String? _stepsError;

  // Cached daily totals used by the real weekly activity chart.
  List<DailySteps> _weeklyStepHistory = const [];
  bool _isLoadingWeeklyHistory = true;
  int _weeklyHistoryRequest = 0;
  int _selectedWeeklyDayIndex = 6;
  bool _homeScrollPauseReached = false;
  bool _allowHomeScrollPastPause = false;
  bool _isLoggingOut = false;
  bool _reauthDialogOpen = false;
  late final AnimationController _operationFeedbackController;
  OverlayEntry? _operationFeedbackEntry;
  Timer? _operationFeedbackTimer;

  int _dailyGoal = GoalsReminderSettings().dailyStepGoal;
  Future<void>? _dailyGoalReady;
  bool _streakCheckInFlight = false;
  bool _streakDialogOpen = false;
  bool _streakHistoryReady = true;
  String _distanceUnit = 'km';

  double get _progress =>
      (_stepsToday / _dailyGoal).clamp(0.0, 1.0).toDouble();

  @override
  void initState()
  {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _operationFeedbackController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 430),
    );
    _networkSubscription = Connectivity().onConnectivityChanged.listen(
      _onNetworkChanged, onError: (Object error) {
        debugPrint('LudoStep connectivity: ${error.runtimeType}');
      },
    );
    _dailyGoalReady = _loadDailyGoal();
    unawaited(_refreshNetworkAndSteps());
    _loadAppSettings();
    _startStepTimer();
  }

  void _onNetworkChanged(List<ConnectivityResult> results) {
    _networkRevision++;
    if (!mounted || _isLoggingOut || !_networkActive) return;
    final online = results.any((r) => r != ConnectivityResult.none);
    if (!online) {
      ApiClient.instance.networkLost();
      setState(() {});
    }
    if (_stepSync.networkChanged(online)) {
      unawaited(_finishStepRefresh());
    }
  }

  Future<void> _refreshNetworkAndSteps() async {
    final revision = _networkRevision;
    try {
      final results = await Connectivity().checkConnectivity();
      if (mounted && !_isLoggingOut && _networkActive &&
          revision == _networkRevision) {
        final online = results.any((r) => r != ConnectivityResult.none);
        if (!online) {
          ApiClient.instance.networkLost();
          setState(() {});
        }
        _stepSync.networkChanged(online);
      }
    } catch (error) {
      debugPrint('LudoStep connectivity: ${error.runtimeType}');
    }
    if (mounted && !_isLoggingOut && _networkActive) await _finishStepRefresh();
  }

  void _stopNetworkListener() {
    _networkActive = false;
    _networkRevision++;
    final subscription = _networkSubscription;
    _networkSubscription = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  void _startStepTimer() {
    _stepTimer?.cancel();

    _stepTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _loadSteps(),
    );
  }

  @override
  void dispose()
  {
    _stepTimer?.cancel();
    _stepSync.stop();
    _stopNetworkListener();
    WidgetsBinding.instance.removeObserver(this);
    _operationFeedbackTimer?.cancel();
    _operationFeedbackEntry?.remove();
    _operationFeedbackEntry = null;
    _operationFeedbackController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state)
  {
    if (state == AppLifecycleState.resumed && !_isLoggingOut)
    {
      _networkActive = true;
      _stepSync.requestSoon();
      // Do not reset background collection flags on every foreground return.
      // The background task is already registered for this account; enabling
      // it again can create unnecessary repeated setup work.
      unawaited(_refreshNetworkAndSteps());
      _startStepTimer();
    } else {
      _networkActive = false;
      _networkRevision++;
      _stepTimer?.cancel();
    }
  }

  Future<void> _loadAppSettings() async
  {
    final userId = ApiClient.instance.currentUser?.id;
    if (userId == null) return;
    try
    {
      final preferences =
          await AppSettingsPreferencesStore.instance.load(userId);
      if (!mounted) return;
      if (_distanceUnit != preferences.distanceUnit)
      {
        setState(()
        {
          _distanceUnit = preferences.distanceUnit;
        });
      }
    }
    catch (error, stackTrace)
    {
      debugPrint('App settings restore error: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> _loadDailyGoal() async
  {
    final userId = ApiClient.instance.currentUser?.id;
    if (userId == null) return;

    try
    {
      final settings = await GoalsReminderSettingsStore.instance.load(userId);
      if (!mounted) return;
      if (_dailyGoal != settings.dailyStepGoal)
      {
        setState(()
        {
          _dailyGoal = settings.dailyStepGoal;
        });
      }

      // Восстанавливаем расписание текущего пользователя после запуска приложения
      // или переключения аккаунта. Разрешение повторно не запрашивается.
      try
      {
        await WalkReminderNotificationService.instance.apply(settings);
      }
      catch (notificationError, notificationStackTrace)
      {
        debugPrint('Walk reminder restore error: $notificationError');
        debugPrintStack(stackTrace: notificationStackTrace);
      }
    }
    catch (error, stackTrace)
    {
      debugPrint('Daily goal loading error: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  // ==========================================
  // HEALTH CONNECT
  // ==========================================

  Future<void> _loadSteps() {
    if (!mounted || _isLoggingOut) return Future<void>.value();
    return _stepRefresh ??= _loadStepsOnce().whenComplete(() {
      _stepRefresh = null;
    });
  }

  Future<void> _finishStepRefresh() async {
    await _loadSteps();
    final userId = ApiClient.instance.currentUser?.id;
    if (mounted && !_isLoggingOut && _networkActive && userId != null) {
      await _stepSync.finishRequested(userId);
    }
  }

  Future<bool> _syncStepsAndResources(int userId) async {
    // Refresh on every scheduled foreground attempt, even if all steps
    // were already acknowledged (e.g. resource changes on another device).
    final api = ApiClient.instance;
    if (api.connection == SessionConnection.expired) {
      debugPrint('LudoStep sync: skipped (reauthentication required)');
      return false;
    }
    if (api.connection != SessionConnection.online) {
      try {
        if (!await api.recoverConnection(userId)) {
          if (mounted && !_isLoggingOut) setState(() {});
          if (api.currentUser == null && mounted && !_isLoggingOut) await _logout();
          return false;
        }
      } catch (_) {
        if (mounted && !_isLoggingOut) setState(() {});
        return false;
      }
    }
    if (!mounted || _isLoggingOut || api.currentUser?.id != userId) return false;
    debugPrint('LudoStep foreground sync: starting');
    final ok = await StepSyncRuntime.run(userId, refreshBalance: true);
    debugPrint('LudoStep foreground sync: ${ok ? 'completed' : 'retry'}');
    if (!ok && mounted && !_isLoggingOut && api.currentUser?.id == userId) {
      // Dedicated background transport does not modify interactive cookies.
      // Verify an unsuccessful batch to distinguish an expired session from a retry.
      try { await api.recoverConnection(userId); } catch (_) { /* Retry later. */ }
      if (api.currentUser == null && mounted && !_isLoggingOut) await _logout();
    }
    if (mounted && !_isLoggingOut) setState(() {});
    await _refreshDisplayedResource(userId);
    if (ok && _streakHistoryReady && mounted && !_isLoggingOut &&
        api.currentUser?.id == userId) {
      await _checkStreak(userId);
    }
    return ok;
  }

  Future<void> _checkStreak(int userId) async {
    if (_streakCheckInFlight || !mounted || _isLoggingOut ||
        ApiClient.instance.currentUser?.id != userId) {
      return;
    }

    _streakCheckInFlight = true;
    try {
      await _dailyGoalReady;
      if (!mounted || _isLoggingOut || ApiClient.instance.currentUser?.id != userId) return;

      final json = await ApiClient.instance.checkStreak(
        userId: userId,
        dailyGoal: _dailyGoal,
      );
      if (!mounted || _isLoggingOut || ApiClient.instance.currentUser?.id != userId) return;

      final status = StreakStatus.fromJson(json);
      if (status.requiresRestoreChoice || status.requiresResetNotice) {
        await _showStreakDialog(userId, status);
      }
    } catch (error, stackTrace) {
      // A streak check must never block the home screen or step tracking.
      debugPrint('LudoStep streak check failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      _streakCheckInFlight = false;
    }
  }

  Future<void> _showStreakDialog(int userId, StreakStatus initialStatus) async {
    if (_streakDialogOpen || !mounted || _isLoggingOut) return;
    _streakDialogOpen = true;
    var status = initialStatus;
    var restoredAny = false;
    var resetAny = false;
    var spentFreezes = 0;

    try {
      // The first foreground sync can finish before the initial frame has been
      // painted. Wait so the dialog is presented over the normal Home screen.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _isLoggingOut || ApiClient.instance.currentUser?.id != userId) return;

      // A user can return after another gap elapsed while an earlier decision
      // was pending. The server may therefore return another prompt after each
      // resolution. Keep handling those states without dropping the new event.
      while (mounted && !_isLoggingOut && ApiClient.instance.currentUser?.id == userId) {
        if (status.requiresRestoreChoice) {
          final decision = await showDialog<_StreakDialogDecision>(
            context: context,
            barrierDismissible: false,
            builder: (_) => _StreakRestoreDialog(status: status),
          );
          if (decision == null || !mounted || ApiClient.instance.currentUser?.id != userId) return;

          final wasRestore = decision == _StreakDialogDecision.restore;
          final requiredForDecision = status.requiredFreezes;
          final json = await ApiClient.instance.resolveStreak(
            userId: userId,
            dailyGoal: _dailyGoal,
            decision: wasRestore ? 'restore' : 'reset',
          );
          if (!mounted || ApiClient.instance.currentUser?.id != userId) return;
          status = StreakStatus.fromJson(json);

          if (wasRestore && !status.requiresResetNotice) {
            restoredAny = true;
            spentFreezes += requiredForDecision;
          } else if (!wasRestore) {
            resetAny = true;
          }
          continue;
        }

        if (status.requiresResetNotice) {
          final nextStatus = await _showStreakResetNotice(userId, status);
          if (nextStatus == null) break;
          status = nextStatus;
          continue;
        }

        break;
      }

      if (!mounted || _isLoggingOut || ApiClient.instance.currentUser?.id != userId) return;

      if (restoredAny) {
        try {
          await BonusInventoryService.instance.refresh(userId);
        } catch (error, stackTrace) {
          debugPrint('Streak freeze inventory refresh failed: $error');
          debugPrintStack(stackTrace: stackTrace);
        }
        if (!mounted || ApiClient.instance.currentUser?.id != userId) return;
        await _refreshDisplayedResource(userId);
        setState(() => _tasksRevision++);
      }

      if (restoredAny && resetAny) {
        _showOperationFeedback(
          'Часть серии сохранена, затем началась новая. Потрачено заморозок: $spentFreezes.',
        );
      } else if (restoredAny) {
        _showOperationFeedback(
          'Серия сохранена. Потрачено заморозок: $spentFreezes.',
        );
      } else if (resetAny) {
        _showOperationFeedback('Началась новая серия. Продолжай идти к цели.');
      }
    } catch (error) {
      if (mounted && ApiClient.instance.currentUser?.id == userId) {
        _showMessage(error is ApiException
            ? error.message
            : 'Не удалось сохранить решение по серии. Попробуй ещё раз.');
      }
    } finally {
      _streakDialogOpen = false;
    }
  }

  Future<StreakStatus?> _showStreakResetNotice(int userId, StreakStatus status) async {
    final acknowledged = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _StreakResetDialog(status: status),
    );
    if (acknowledged != true || !mounted || ApiClient.instance.currentUser?.id != userId) {
      return null;
    }

    try {
      final json = await ApiClient.instance.acknowledgeStreakReset(
        userId: userId,
        dailyGoal: _dailyGoal,
      );
      if (!mounted || ApiClient.instance.currentUser?.id != userId) return null;
      return StreakStatus.fromJson(json);
    } catch (error) {
      if (mounted && ApiClient.instance.currentUser?.id == userId) {
        _showMessage(error is ApiException
            ? error.message
            : 'Не удалось подтвердить уведомление. Оно появится снова при следующем входе.');
      }
      return null;
    }
  }

  Future<void> _refreshDisplayedResource(int userId) async {
    final revision = ++_resourceReadRevision;
    try {
      final balance = await ResourceCache.instance.displayBalance(userId);
      if (mounted && !_isLoggingOut && revision == _resourceReadRevision &&
          ApiClient.instance.currentUser?.id == userId && balance != _resourceBalance) {
        setState(() => _resourceBalance = balance);
      }
    } catch (error) {
      debugPrint('LudoStep resources cache: ${error.runtimeType}');
    }
  }

  Future<void> _loadStepsOnce() async {
    if (!mounted || _isLoggingOut) return;
    final userId = ApiClient.instance.currentUser?.id;
    if (userId == null) {
      setState(() { _isLoadingSteps = false; _stepsError = 'Нет пользователя'; });
      await _logout();
      return;
    }
    final now = DateTime.now();
    final historyDate = DailySteps.dateKey(now);
    if (_lastStepHistoryDate != historyDate || _lastStepHistoryUser != userId) {
      _streakHistoryReady = false;
    }
    bool isCurrent() => mounted && !_isLoggingOut && ApiClient.instance.currentUser?.id == userId &&
        DailySteps.dateKey(DateTime.now()) == DailySteps.dateKey(now);
    try {
      final cached = await _stepService.cachedToday(userId, now);
      if (!isCurrent()) return;
      setState(() {
        _stepsToday = cached?.count ?? 0;
        _isLoadingSteps = cached == null;
      });
      unawaited(_loadWeeklyHistory(userId));
      unawaited(_refreshDisplayedResource(userId));
      final day = await _stepService.refreshToday(userId, now);
      if (!isCurrent()) return;
      setState(() { _stepsToday = day.count; _stepsError = null; });
      if (!_backgroundChecked && !_configuringBackground) {
        unawaited(_configureBackground(userId));
      }
      final date = DailySteps.dateKey(now);
      if (_lastStepHistoryDate != date || _lastStepHistoryUser != userId) {
        _streakHistoryReady = false;
        try {
          final restored = await _stepService.restorePreviousDays(userId, now);
          _streakHistoryReady = restored;
          if (restored) {
            _lastStepHistoryDate = date;
            _lastStepHistoryUser = userId;
            // Run the streak reconciliation immediately after the historical
            // step upload, rather than waiting for the regular sync cadence.
            _stepSync.requestSoon();
          }
        } catch (_) {
          _streakHistoryReady = false;
          // Retry history on the next foreground refresh without hiding today.
        }
      }
      await _loadWeeklyHistory(userId);
    } catch (error) {
      debugPrint('LudoStep foreground steps: failed (${error.runtimeType})');
      if (isCurrent()) {
        setState(() { _stepsError = 'Данные не обновлены'; });
      }
    } finally {
      if (mounted) setState(() { _isLoadingSteps = false; });
      if (mounted && !_isLoggingOut && ApiClient.instance.currentUser?.id == userId) {
        await _refreshDisplayedResource(userId);
        if (mounted && !_isLoggingOut && _networkActive) {
          unawaited(_stepSync.tick(userId));
        }
        if (mounted && !_isLoggingOut && !_syncScheduled && !_schedulingSync) {
          unawaited(_scheduleStepSync(userId));
        }
      }
    }
  }

  Future<void> _scheduleStepSync(int userId) async {
    _schedulingSync = true;
    try {
      // Initialize the encrypted database before another engine can open it.
      await _stepService.cachedToday(userId, DateTime.now());
      if (!mounted || _isLoggingOut || ApiClient.instance.currentUser?.id != userId) return;
      _syncScheduled = await BackgroundStepService.instance.enableSync(userId);
      if (_isLoggingOut && _syncScheduled) {
        await BackgroundStepService.instance.cancelSync(userId);
        _syncScheduled = false;
      }
    } catch (_) {
      // Retry registration on the next foreground read.
    } finally {
      _schedulingSync = false;
    }
  }

  Future<void> _configureBackground(int userId, {bool request = false}) async {
    if (_configuringBackground || _isLoggingOut) return;
    _configuringBackground = true;
    _backgroundChecked = true;
    try {
      // Ensure the encryption key and schema exist before starting another engine.
      await _stepService.cachedToday(userId, DateTime.now());
      if (!mounted || _isLoggingOut || ApiClient.instance.currentUser?.id != userId) return;
      _backgroundScheduled = await BackgroundStepService.instance.enable(
        userId, requestPermission: request,
      );
      if (_isLoggingOut && _backgroundScheduled) {
        await BackgroundStepService.instance.cancel(userId);
        _backgroundScheduled = false;
      }
      if (mounted && !_isLoggingOut && ApiClient.instance.currentUser?.id == userId) {
        setState(() {});
      }
      if (request && mounted && !_isLoggingOut) {
        _showMessage(_backgroundScheduled
            ? 'Фоновое обновление шагов включено'
            : 'Фоновое чтение недоступно или не разрешено');
      }
    } catch (_) {
      if (request && mounted) _showMessage('Не удалось включить фоновое чтение');
    } finally {
      _configuringBackground = false;
    }
  }

  Future<void> _loadWeeklyHistory(int userId) async {
    final request = ++_weeklyHistoryRequest;
    try {
      final history = await StepRepository.instance.getAllDays(userId);
      if (!mounted || request != _weeklyHistoryRequest ||
          ApiClient.instance.currentUser?.id != userId) {
        return;
      }
      setState(() {
        _weeklyStepHistory = history;
        _isLoadingWeeklyHistory = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Weekly chart history error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted || request != _weeklyHistoryRequest) return;
      setState(() => _isLoadingWeeklyHistory = false);
    }
  }

  List<_WeeklyChartDay> get _weeklyChartDays {
    final today = DateTime.now();
    final todayOnly = DateTime(today.year, today.month, today.day);
    final byDate = <String, DailySteps>{
      for (final day in _weeklyStepHistory) day.date: day,
    };

    return List<_WeeklyChartDay>.generate(7, (index) {
      final date = todayOnly.subtract(Duration(days: 6 - index));
      final key = DailySteps.dateKey(date);
      final stored = byDate[key];

      // Days without a stored reading are represented as zero, not as gaps.
      var steps = stored?.count ?? 0;

      if (index == 6) {
        if (stored != null) {
          steps = math.max(stored.count, _stepsToday).toInt();
        } else if (_stepsError == null && !_isLoadingSteps) {
          steps = _stepsToday;
        }
      }

      return _WeeklyChartDay(
        date: date,
        steps: steps,
        isToday: index == 6,
      );
    });
  }

  String _weekdayShort(DateTime date) {
    const names = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
    return names[date.weekday - 1];
  }

  String _shortDate(DateTime date) {
    const months = [
      'янв', 'фев', 'мар', 'апр', 'мая', 'июн',
      'июл', 'авг', 'сен', 'окт', 'ноя', 'дек',
    ];
    return '${date.day} ${months[date.month - 1]}';
  }

  // ==========================================
  // FORMATTING
  // ==========================================

  String _formatNumber(int number)
  {
    final value = number.toString();
    final result = StringBuffer();

    for (int i = 0; i < value.length; i++)
    {
      if (i > 0 && (value.length - i) % 3 == 0)
      {
        result.write(' ');
      }
      result.write(value[i]);
    }

    return result.toString();
  }

  String _getTodayDate()
  {
    const months = [
      'января', 'февраля', 'марта', 'апреля',
      'мая', 'июня', 'июля', 'августа',
      'сентября', 'октября', 'ноября', 'декабря',
    ];

    final now = DateTime.now();
    return '${now.day} ${months[now.month - 1]} ${now.year}';
  }

  String _getShortDate()
  {
    const months = [
      'янв.', 'фев.', 'мар.', 'апр.', 'мая', 'июня',
      'июля', 'авг.', 'сен.', 'окт.', 'нояб.', 'дек.',
    ];

    final now = DateTime.now();
    return '${now.day} ${months[now.month - 1]}';
  }

  String _getProgressLabel()
  {
    if (_stepsError != null) return 'Не обновлено';
    final percent = _progress * 100;
    return '${percent.toStringAsFixed(1).replaceAll('.', ',')}%';
  }

  // Временные приблизительные показатели.
  int get _calories => (_stepsToday * 0.048).round();
  String get _distance
  {
    final kilometers = _stepsToday / 1200;
    final value = _distanceUnit == 'mi' ? kilometers * 0.621371 : kilometers;
    return value.toStringAsFixed(1);
  }

  String get _distanceUnitLabel => _distanceUnit == 'mi' ? 'ми' : 'км';
  int get _activeMinutes => (_stepsToday / 91).round();

  // ==========================================
  // MESSAGES AND NAVIGATION
  // ==========================================

  void _showMessage(String message)
  {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: const TextStyle(color: _HomeColors.text),
          ),
          backgroundColor: _HomeColors.surfaceLight,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
      );
  }

  void _showOperationFeedback(String message, {bool isError = false})
  {
    final backgroundColor = isError
        ? const Color(0xFFD95F58)
        : const Color(0xFF45D5A0);
    final foregroundColor = isError
        ? Colors.white
        : const Color(0xFF073023);
    final icon = isError
        ? Icons.error_outline_rounded
        : Icons.check_circle_outline_rounded;

    // Replace a previous notice cleanly if another operation finishes quickly.
    _operationFeedbackTimer?.cancel();
    _operationFeedbackEntry?.remove();
    _operationFeedbackEntry = null;
    _operationFeedbackController
      ..stop()
      ..reset();

    final slideAnimation = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(1.25, 0),
    ).animate(
      CurvedAnimation(
        parent: _operationFeedbackController,
        curve: Curves.easeInCubic,
      ),
    );
    final fadeAnimation = Tween<double>(
      begin: 1,
      end: 0.12,
    ).animate(
      CurvedAnimation(
        parent: _operationFeedbackController,
        curve: Curves.easeInCubic,
      ),
    );

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) {
        final bottomInset = MediaQuery.viewPaddingOf(overlayContext).bottom;
        return Positioned(
          left: 16,
          right: 16,
          bottom: bottomInset + 76,
          child: IgnorePointer(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: SlideTransition(
                  position: slideAnimation,
                  child: FadeTransition(
                    opacity: fadeAnimation,
                    child: Material(
                      color: backgroundColor,
                      elevation: 4,
                      borderRadius: BorderRadius.circular(13),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 13,
                        ),
                        child: Row(
                          children: [
                            Icon(icon, color: foregroundColor, size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                message,
                                style: TextStyle(
                                  color: foregroundColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    _operationFeedbackEntry = entry;
    Overlay.of(context, rootOverlay: true).insert(entry);

    _operationFeedbackTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || !identical(_operationFeedbackEntry, entry)) return;

      _operationFeedbackController.forward().whenCompleteOrCancel(() {
        if (!mounted || !identical(_operationFeedbackEntry, entry)) return;
        entry.remove();
        _operationFeedbackEntry = null;
        _operationFeedbackController.reset();
      });
    });
  }

  // Открывает профиль выезжающей панелью справа.
  Future<void> _showProfilePanel() async
  {
    final user = ApiClient.instance.currentUser;
    final displayName = user == null || user.displayName.trim().isEmpty
        ? 'Пользователь'
        : user.displayName.trim();
    final email = user?.email ?? '';

    final result = await showGeneralDialog<Object?>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Закрыть профиль',
      barrierColor: Colors.black.withValues(alpha: 0.62),
      transitionDuration: const Duration(milliseconds: 550),
      pageBuilder: (dialogContext, animation, secondaryAnimation)
      {
        final screenSize = MediaQuery.sizeOf(dialogContext);
        final safePadding = MediaQuery.paddingOf(dialogContext);
        final panelWidth = math.min(screenSize.width * 0.89, 430.0);
        final panelHeight = screenSize.height - safePadding.vertical - 16;

        return SafeArea(
          child: Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 7, top: 8, bottom: 8),
              child: SizedBox(
                width: panelWidth,
                height: panelHeight,
                child: ProfilePanel(
                  displayName: displayName,
                  email: email,
                  stepsToday: _stepsToday,
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (dialogContext, animation, secondaryAnimation, child)
      {
        final curvedAnimation = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );

        return FadeTransition(
          opacity: curvedAnimation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.24, 0),
              end: Offset.zero,
            ).animate(curvedAnimation),
            child: child,
          ),
        );
      },
    );

    if (!mounted) return;

    if (result == 'logout')
    {
      await _logout();
    }
    else if (result == 'developer' && developerModeEnabled)
    {
      final userId = ApiClient.instance.currentUser?.id;
      if (userId == null) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DeveloperScreen(
        userId: userId,
        readHealth: () async {
          await _loadSteps();
          return mounted && ApiClient.instance.currentUser?.id == userId && _stepsError == null;
        },
        syncSteps: () => _syncStepsAndResources(userId),
        reauthenticate: _requestReauthentication,
      )));
      if (mounted && !_isLoggingOut && ApiClient.instance.currentUser?.id == userId) {
        await _loadSteps();
        await _refreshDisplayedResource(userId);
        if (mounted) setState(() => _tasksRevision++);
      }
    }
    else if (result is ProfilePanelFeedback)
    {
      _dailyGoalReady = _loadDailyGoal();
      await _dailyGoalReady;
      await _loadAppSettings();
      if (!mounted) return;
      _showOperationFeedback(result.message, isError: result.isError);
    }
    else if (result is String)
    {
      _showMessage('Раздел «$result» добавим на следующем этапе.');
    }
  }

  Future<void> _requestReauthentication() async {
    final api = ApiClient.instance;
    final user = api.currentUser;
    if (user == null || _isLoggingOut || _reauthDialogOpen) return;
    _reauthDialogOpen = true;
    try {
      final success = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _ReauthenticationDialog(user: user),
      );
      if (!mounted || _isLoggingOut || api.currentUser?.id != user.id) return;
      setState(() {});
      if (success == true) {
        _stepSync.requestSoon();
        await _refreshNetworkAndSteps();
      }
    } finally {
      _reauthDialogOpen = false;
    }
  }

  // Завершает серверную сессию, удаляет её с устройства и возвращает
  // пользователя на начальный экран приложения.
  Future<void> _logout() async
  {
    if (_isLoggingOut) return;

    setState(() {
      _isLoggingOut = true;
    });

    final messenger = ScaffoldMessenger.of(context);
    final stepUserId = ApiClient.instance.currentUser?.id;
    _stepTimer?.cancel();
    _stepSync.stop();
    _stopNetworkListener();
    if (stepUserId != null) {
      try {
        await BackgroundStepService.instance.cancelSync(stepUserId);
      } catch (_) {
        // The worker verifies the saved session before sending.
      }
    }
    if (stepUserId != null) {
      try {
        await BackgroundStepService.instance.cancel(stepUserId);
      } catch (_) {
        // The worker also verifies the persisted account before reading/writing.
      }
    }
    String? warning;

    try
    {
      await WalkReminderNotificationService.instance.cancelAll();
    }
    catch (error, stackTrace)
    {
      debugPrint('Walk reminder cancellation error during logout: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    try
    {
      await ApiClient.instance.logout();
    }
    catch (error, stackTrace)
    {
      debugPrint('Logout error: $error');
      debugPrintStack(stackTrace: stackTrace);
      warning = 'Локальная сессия удалена, но сервер не подтвердил выход. '
          'Проверьте подключение к backend.';
    }

    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => const WelcomeScreen(),
      ),
      (route) => false,
    );

    if (warning != null)
    {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(warning!),
            backgroundColor: const Color(0xFF75453D),
            behavior: SnackBarBehavior.floating,
          ),
        );
      });
    }
  }

  Future<void> _openInventory() async
  {
    final userId = ApiClient.instance.currentUser?.id;
    if (userId == null)
    {
      _showMessage('Войдите в аккаунт, чтобы открыть инвентарь.');
      return;
    }

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Закрыть инвентарь',
      barrierColor: Colors.black.withValues(alpha: 0.62),
      transitionDuration: const Duration(milliseconds: 550),
      pageBuilder: (dialogContext, animation, secondaryAnimation)
      {
        final screenSize = MediaQuery.sizeOf(dialogContext);
        final safePadding = MediaQuery.paddingOf(dialogContext);
        final panelWidth = math.min(screenSize.width * 0.89, 430.0);
        final panelHeight = screenSize.height - safePadding.vertical - 16;

        return SafeArea(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 7, top: 8, bottom: 8),
              child: SizedBox(
                width: panelWidth,
                height: panelHeight,
                child: InventoryScreen(userId: userId),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (dialogContext, animation, secondaryAnimation, child)
      {
        final curvedAnimation = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );

        return FadeTransition(
          opacity: curvedAnimation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(-0.24, 0),
              end: Offset.zero,
            ).animate(curvedAnimation),
            child: child,
          ),
        );
      },
    );

    // Refresh the tasks tab only if the same account is still active.
    if (mounted && ApiClient.instance.currentUser?.id == userId) {
      await _refreshDisplayedResource(userId);
      if (mounted && !_isLoggingOut && ApiClient.instance.currentUser?.id == userId) {
        setState(() => _tasksRevision++);
      }
    }
  }

  void _selectTab(int index)
  {
    final enteringWheel = index == 1 && _selectedIndex != 1;
    // The home scroll pause belongs to the home tab only. Reset both flags
    // whenever the user changes tabs so a previous pause/continue gesture
    // cannot leak into the next visit to the home page.
    if (index != _selectedIndex)
    {
      _homeScrollPauseReached = false;
      _allowHomeScrollPastPause = false;
    }

    setState(()
    {
      _selectedIndex = index;
    });

    if (enteringWheel) {
      _stepSync.requestSoon();
      unawaited(_finishStepRefresh());
    }
    if (index == 2)
    {
      _loadSteps();
      WidgetsBinding.instance.addPostFrameCallback((_) 
      {
        if (mounted && _scrollController.hasClients)
        {
          _scrollController.jumpTo(0);
        }
      });
    }
  }

  // ==========================================
  // STATISTICS CARDS
  // ==========================================

  Widget _buildMetricCard({
    required IconData icon,
    required String value,
    required String unit,
  })
  {
    return Expanded(
      child: Container(
        height: 61,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
        decoration: BoxDecoration(
          color: _HomeColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _HomeColors.border.withValues(alpha: 0.65),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: _HomeColors.mint, size: 21),
            const SizedBox(width: 7),
            Flexible(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _HomeColors.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    unit,
                    style: const TextStyle(
                      color: _HomeColors.muted,
                      fontSize: 9,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatistics()
  {
    return Row(
      children: [
        _buildMetricCard(
          icon: Icons.local_fire_department_rounded,
          value: _isLoadingSteps ? '—' : '$_calories',
          unit: 'ккал',
        ),
        const SizedBox(width: 8),
        _buildMetricCard(
          icon: Icons.location_on_rounded,
          value: _isLoadingSteps ? '—' : _distance,
          unit: _distanceUnitLabel,
        ),
        const SizedBox(width: 8),
        _buildMetricCard(
          icon: Icons.access_time_rounded,
          value: _isLoadingSteps ? '—' : '$_activeMinutes',
          unit: 'мин',
        ),
      ],
    );
  }

  // ==========================================
  // WEEKLY ACTIVITY
  // ==========================================

  Widget _buildWeeklyActivity() {
    final days = _weeklyChartDays;
    final values = days.map((day) => day.steps).toList(growable: false);
    final selectedIndex = _selectedWeeklyDayIndex.clamp(0, days.length - 1).toInt();
    final selectedDay = days[selectedIndex];
    final selectedLabel = selectedDay.isToday
        ? 'Сегодня'
        : _shortDate(selectedDay.date);
    final selectedValue = '${_formatNumber(selectedDay.steps)} шагов';
    final visibleDates = days.map((day) => DailySteps.dateKey(day.date)).toSet();
    final hasAnyData = _weeklyStepHistory.any(
      (day) => visibleDates.contains(day.date),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 12),
      decoration: BoxDecoration(
        color: _HomeColors.surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: _HomeColors.border.withValues(alpha: 0.65),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 27,
                height: 27,
                decoration: BoxDecoration(
                  color: const Color(0xFF1B4938),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.bar_chart_rounded,
                  color: _HomeColors.mint,
                  size: 18,
                ),
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Text(
                  'Активность за неделю',
                  style: TextStyle(
                    color: _HomeColors.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF173B2E),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Text(
                  '7 ДНЕЙ',
                  style: TextStyle(
                    color: _HomeColors.secondary,
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.35,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          SizedBox(
            height: 96,
            width: double.infinity,
            child: Builder(
              builder: (chartContext) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) {
                  final renderObject = chartContext.findRenderObject();
                  if (renderObject is! RenderBox || renderObject.size.width <= 0) {
                    return;
                  }
                  final fraction = (details.localPosition.dx /
                          renderObject.size.width)
                      .clamp(0.0, 0.999999);
                  final index = (fraction * days.length).floor();
                  if (index != _selectedWeeklyDayIndex) {
                    setState(() => _selectedWeeklyDayIndex = index);
                  }
                },
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _WeeklyChartPainter(
                    values: values,
                    selectedIndex: selectedIndex,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 7),
          Row(
            children: List<Widget>.generate(days.length, (index) {
              final isSelected = index == selectedIndex;
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _selectedWeeklyDayIndex = index),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text(
                      _weekdayShort(days[index].date),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: isSelected
                            ? _HomeColors.mintBright
                            : _HomeColors.muted,
                        fontSize: 10,
                        fontWeight: isSelected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 9),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF0B251C),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _HomeColors.border.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$selectedLabel · ${_shortDate(selectedDay.date)}',
                    style: const TextStyle(
                      color: _HomeColors.secondary,
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Text(
                  selectedValue,
                  style: const TextStyle(
                    color: _HomeColors.text,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (_isLoadingWeeklyHistory || _isLoadingSteps || !hasAnyData) ...[
            const SizedBox(height: 5),
            Text(
              _isLoadingWeeklyHistory || _isLoadingSteps
                  ? 'Загружаем историю шагов…'
                  : 'Пока нет сохранённых шагов — дни отображаются как 0',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _HomeColors.muted,
                fontSize: 9,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ==========================================
  // MAIN QUEST
  // ==========================================

  Widget _buildMainQuest()
  {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _HomeColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _HomeColors.border.withValues(alpha: 0.75),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: const Color(0xFF526B55),
                  ),
                ),
                child: const CustomPaint(
                  painter: _QuestArtworkPainter(),
                ),
              ),
              const SizedBox(width: 11),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Основная цель',
                      style: TextStyle(
                        color: _HomeColors.text,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Путь к Роковой горе',
                      style: TextStyle(
                        color: _HomeColors.secondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF73512F),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Text(
                  'Глава III',
                  style: TextStyle(
                    color: Color(0xFFFFE1B7),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '72 / 112 км',
                style: TextStyle(
                  color: _HomeColors.secondary,
                  fontSize: 11,
                ),
              ),
              Text(
                '64%',
                style: TextStyle(
                  color: _HomeColors.mintBright,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: const LinearProgressIndicator(
              value: 0.64,
              minHeight: 7,
              backgroundColor: _HomeColors.track,
              valueColor: AlwaysStoppedAnimation<Color>(
                _HomeColors.mint,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: List.generate(
              10,
              (index)
              {
                final isCompleted = index < 6;
                return Expanded(
                  child: Container(
                    height: 8,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? _HomeColors.mint
                          : _HomeColors.track,
                      shape: BoxShape.circle,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 9,
            ),
            decoration: BoxDecoration(
              color: _HomeColors.surfaceDark,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.inventory_2_outlined,
                  color: _HomeColors.mint,
                  size: 17,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Следующая контрольная точка впереди',
                    style: TextStyle(
                      color: _HomeColors.secondary,
                      fontSize: 10,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: _HomeColors.muted,
                  size: 18,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // NEXT MILESTONE
  // ==========================================

  Widget _buildNextMilestone()
  {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: _HomeColors.surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: _HomeColors.border.withValues(alpha: 0.65),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 43,
            height: 43,
            decoration: BoxDecoration(
              color: const Color(0xFF1B4938),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(
              Icons.explore_outlined,
              color: _HomeColors.mintBright,
              size: 23,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Следующее открытие',
                  style: TextStyle(
                    color: _HomeColors.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 5),
                Text(
                  'Продолжай двигаться, чтобы открывать '
                  'новые точки своего маршрута.',
                  style: TextStyle(
                    color: _HomeColors.secondary,
                    fontSize: 11,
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

  // ==========================================
  // QUEST REVEAL
  // ==========================================

  Widget _buildMainQuestReveal()
  {
    return AnimatedBuilder(
      animation: _scrollController,
      child: _buildMainQuest(),
      builder: (context, child)
      {
        final offset = _scrollController.hasClients
            ? _scrollController.offset
            : 0.0;

        final rawProgress = ((offset - 15) / 85)
            .clamp(0.0, 1.0)
            .toDouble();

        final progress = Curves.easeOutCubic.transform(rawProgress);

        return IgnorePointer(
          ignoring: progress < 0.95,
          child: Opacity(
            opacity: progress,
            child: Transform.translate(
              offset: Offset(0, 12 * (1 - progress)),
              child: child,
            ),
          ),
        );
      },
    );
  }

  // ==========================================
  // HOME PAGE / SCROLL
  // ==========================================

  bool _handleHomeScrollNotification(
    ScrollNotification notification,
    double pauseOffset,
  ) {
    if (notification is ScrollEndNotification &&
        !_allowHomeScrollPastPause &&
        (notification.metrics.pixels - pauseOffset).abs() <= 2) {
      _homeScrollPauseReached = true;
    }

    if (notification is ScrollStartNotification &&
        _homeScrollPauseReached &&
        !_allowHomeScrollPastPause &&
        (notification.metrics.pixels - pauseOffset).abs() <= 2) {
      setState(() {
        _allowHomeScrollPastPause = true;
        _homeScrollPauseReached = false;
      });
    }

    if (notification is UserScrollNotification &&
        notification.direction == ScrollDirection.reverse &&
        notification.metrics.pixels < pauseOffset - 2 &&
        (_allowHomeScrollPastPause || _homeScrollPauseReached)) {
      setState(() {
        _allowHomeScrollPastPause = false;
        _homeScrollPauseReached = false;
      });
    }

    return false;
  }

  Widget _buildHomePage()
  {
    final screenSize = MediaQuery.sizeOf(context);

    final expandedCircle = math.min(
      screenSize.width * 0.73,
      310.0,
    );

    final collapsedCircle = math.min(
      screenSize.width * 0.29,
      112.0,
    );
    final circlePauseOffset = expandedCircle - collapsedCircle;

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) =>
          _handleHomeScrollNotification(notification, circlePauseOffset),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(
          overscroll: false,
        ),
        child: CustomScrollView(
          controller: _scrollController,
          physics: _HomeCirclePauseScrollPhysics(
            pauseOffset: circlePauseOffset,
            allowPastPause: _allowHomeScrollPastPause,
            parent: const ClampingScrollPhysics(),
          ),
          slivers: [
          SliverPersistentHeader(
            pinned: true,
            delegate: _HomeHeaderDelegate(
              expandedCircleSize: expandedCircle,
              collapsedCircleSize: collapsedCircle,
              steps: _stepsToday,
              dailyGoal: _dailyGoal,
              isLoading: _isLoadingSteps,
              date: _getTodayDate(),
              shortDate: _getShortDate(),
              resourceBalance: _resourceBalance == null ? null : _formatNumber(_resourceBalance!),
              progressLabel: _isLoadingSteps ? '...' : _getProgressLabel(),
              onInventoryPressed: _openInventory,
              onProfilePressed: ()
              {
                _showProfilePanel();
              },
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 11, 16, 0),
              child: _buildStatistics(),
            ),
          ),
          if (!_backgroundScheduled)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextButton(
                  onPressed: () async {
                    final userId = ApiClient.instance.currentUser?.id;
                    if (userId == null || _isLoggingOut || _configuringBackground) return;
                    await _configureBackground(userId, request: true);
                  },
                  child: const Text('Разрешить фоновое чтение шагов'),
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 13, 16, 0),
              child: _buildWeeklyActivity(),
            ),
          ),
          const SliverToBoxAdapter(
            child: SizedBox(height: 18),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildMainQuestReveal(),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 13, 16, 0),
              child: _buildNextMilestone(),
            ),
          ),
          const SliverToBoxAdapter(
            child: SizedBox(height: 30),
          ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // BOTTOM NAVIGATION
  // ==========================================

  Widget _buildNavItem({
    required int index,
    required Widget icon,
    required String label,
  })
  {
    final isSelected = _selectedIndex == index;

    return Expanded(
      child: Tooltip(
        message: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _selectTab(index),
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: isSelected ? 58 : 46,
              height: 46,
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFF438D76)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Center(child: icon),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomNavigation()
  {
    const inactiveColor = Color(0xFFA6B3AC);
    const activeColor = Colors.white;

    return SafeArea(
      top: false,
      child: Container(
        height: 57,
        margin: const EdgeInsets.fromLTRB(8, 3, 8, 6),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: _HomeColors.navigation,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.10),
          ),
        ),
        child: Row(
          children: [
            _buildNavItem(
              index: 0,
              label: 'Задания',
              icon: Icon(
                Icons.error_outline_rounded,
                color: _selectedIndex == 0 ? activeColor : inactiveColor,
                size: 27,
              ),
            ),
            _buildNavItem(
              index: 1,
              label: 'Колесо',
              icon: _WheelNavIcon(
                color: _selectedIndex == 1 ? activeColor : inactiveColor,
              ),
            ),
            _buildNavItem(
              index: 2,
              label: 'Главная',
              icon: Icon(
                Icons.home_rounded,
                color: _selectedIndex == 2 ? activeColor : inactiveColor,
                size: 30,
              ),
            ),
            _buildNavItem(
              index: 3,
              label: 'Награды',
              icon: Icon(
                Icons.star_rounded,
                color: _selectedIndex == 3 ? activeColor : inactiveColor,
                size: 27,
              ),
            ),
            _buildNavItem(
              index: 4,
              label: 'Карта',
              icon: Icon(
                Icons.location_on_rounded,
                color: _selectedIndex == 4 ? activeColor : inactiveColor,
                size: 27,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // PLACEHOLDER PAGES
  // ==========================================

  Widget _buildPlaceholderPage({
    required IconData icon,
    required String title,
    required String description,
    bool showResourceBalance = false,
  })
  {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showResourceBalance) ...[
              _ResourceBalanceBadge(value: _resourceBalance == null ? null : _formatNumber(_resourceBalance!)),
              const SizedBox(height: 18),
            ],
            Icon(
              icon,
              color: _HomeColors.mint,
              size: 58,
            ),
            const SizedBox(height: 22),
            Text(
              title,
              style: const TextStyle(
                color: _HomeColors.text,
                fontSize: 23,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              description,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _HomeColors.secondary,
                fontSize: 14,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // BUILD
  // ==========================================

  @override
  Widget build(BuildContext context)
  {
    Widget page;

    switch (_selectedIndex)
    {
      case 0:
        final userId = ApiClient.instance.currentUser?.id;
        page = userId == null
            ? _buildPlaceholderPage(
                icon: Icons.error_outline_rounded,
                title: 'Задания',
                description: 'Войдите в аккаунт, чтобы видеть свои задания.',
              )
            : TasksScreen(
                key: ValueKey('tasks-$_tasksRevision'),
                userId: userId,
                stepsToday: _stepsToday,
                dailyGoal: _dailyGoal,
                resourceBalance: _resourceBalance,
                onInventoryPressed: _openInventory,
                onProfilePressed: () {
                  _showProfilePanel();
                },
                onRewardsUpdated: () => _refreshDisplayedResource(userId),
              );
        break;
      case 1:
        page = _buildPlaceholderPage(
          icon: Icons.casino_outlined,
          title: 'Колесо приключений',
          showResourceBalance: true,
          description: 'Здесь можно будет тратить игровые '
              'ресурсы и получать награды.',
        );
        break;
      case 3:
        page = _buildPlaceholderPage(
          icon: Icons.star_outline_rounded,
          title: 'Награды',
          description: 'Здесь будут собираться достижения, '
              'предметы и коллекционные награды.',
        );
        break;
      case 4:
        page = _buildPlaceholderPage(
          icon: Icons.map_outlined,
          title: 'Карта',
          description: 'Здесь откроется карта твоего '
              'путешествия и новые локации.',
        );
        break;
      default:
        page = _buildHomePage();
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Color(0xFF071C16),
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarDividerColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: _HomeColors.background,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _ExpeditionBackgroundPainter(),
                ),
              ),
            ),
            SafeArea(child: Column(
              children: [
                if (ApiClient.instance.connection != SessionConnection.online)
                  Material(
                    color: _HomeColors.surface,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                      child: Row(children: [
                        const Icon(Icons.cloud_off_rounded, size: 15, color: _HomeColors.secondary),
                        const SizedBox(width: 8),
                        Expanded(child: Text(
                          switch (ApiClient.instance.connection) {
                            SessionConnection.expired => 'Требуется повторный вход',
                            SessionConnection.offline => 'Нет соединения',
                            _ => 'Сервер недоступен',
                          },
                          style: const TextStyle(fontSize: 12, color: _HomeColors.secondary),
                        )),
                        if (ApiClient.instance.connection == SessionConnection.expired)
                          TextButton(onPressed: _isLoggingOut ? null : _requestReauthentication, child: const Text('Войти')),
                      ]),
                    ),
                  ),
                Expanded(child: page),
              ],
            )),
          ],
        ),
        bottomNavigationBar: _buildBottomNavigation(),
      ),
    );
  }
}

// ==============================================
// EXPEDITION MAP BACKGROUND
// ==============================================

class _ExpeditionBackgroundPainter extends CustomPainter
{
  const _ExpeditionBackgroundPainter();

  // Draws a soft radial light without a hard boundary.
  void _drawGlow(
    Canvas canvas,
    Offset center,
    double radius,
    Color color,
    double opacity,
  )
  {
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: opacity),
          color.withValues(alpha: opacity * 0.48),
          Colors.transparent,
        ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(rect);

    canvas.drawCircle(center, radius, paint);
  }

  // Creates an irregular closed contour, similar to a topographic line.
  Path _contourPath(
    Offset center,
    double rx,
    double ry,
    double phase,
  )
  {
    final a = math.sin(phase) * 0.08;
    final b = math.cos(phase * 1.3) * 0.07;

    return Path()
      ..moveTo(center.dx + rx * (0.10 + a), center.dy - ry)
      ..cubicTo(
        center.dx + rx * (0.66 + b), center.dy - ry * 1.12,
        center.dx + rx * 1.12, center.dy - ry * 0.45,
        center.dx + rx * 0.86, center.dy + ry * 0.12,
      )
      ..cubicTo(
        center.dx + rx * 0.72, center.dy + ry * 0.78,
        center.dx + rx * 0.18, center.dy + ry * 1.10,
        center.dx - rx * 0.34, center.dy + ry * 0.78,
      )
      ..cubicTo(
        center.dx - rx * 1.02, center.dy + ry * 0.48,
        center.dx - rx * 1.10, center.dy - ry * 0.25,
        center.dx - rx * 0.60, center.dy - ry * 0.72,
      )
      ..cubicTo(
        center.dx - rx * 0.36, center.dy - ry * 0.95,
        center.dx - rx * 0.05, center.dy - ry * 0.91,
        center.dx + rx * (0.10 + a), center.dy - ry,
      )
      ..close();
  }

  void _drawContourGroup(
    Canvas canvas,
    Offset center,
    double baseRadiusX,
    double baseRadiusY,
    int count, {
    double opacity = 0.052,
  })
  {
    final paint = Paint()
      ..color = const Color(0xFF9AC9A9).withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85;

    for (int i = 0; i < count; i++)
    {
      final scale = 1.0 - i * 0.15;
      final path = _contourPath(
        center,
        baseRadiusX * scale,
        baseRadiusY * scale,
        i * 0.8,
      );
      canvas.drawPath(path, paint);
    }
  }

  // Dotted hiking path, drawn as small spaced markers.
  void _drawDottedRoute(
    Canvas canvas,
    Path route,
    Color color,
  )
  {
    final guidePaint = Paint()
      ..color = color.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    canvas.drawPath(route, guidePaint);

    final dotPaint = Paint()..color = color.withValues(alpha: 0.48);

    for (final metric in route.computeMetrics())
    {
      for (double distance = 0; distance < metric.length; distance += 12)
      {
        final tangent = metric.getTangentForOffset(distance);
        if (tangent == null) continue;
        canvas.drawCircle(tangent.position, 1.35, dotPaint);
      }
    }
  }

  // Open, flowing terrain lines add depth and direction to the map.
  // They are intentionally translucent so the step ring and cards stay readable.
  void _drawTerrainLines(Canvas canvas, Size size)
  {
    final mainPaint = Paint()
      ..color = const Color(0xFF9AC9A9).withValues(alpha: 0.070)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.95
      ..strokeCap = StrokeCap.round;

    final finePaint = Paint()
      ..color = const Color(0xFF83B99A).withValues(alpha: 0.048)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..strokeCap = StrokeCap.round;

    final w = size.width;
    final h = size.height;

    // Broad lines flowing horizontally, with different bends and slopes.
    final flowingLines = <Path>[
      Path()
        ..moveTo(w * -0.08, h * 0.145)
        ..cubicTo(w * 0.12, h * 0.055, w * 0.25, h * 0.205, w * 0.43, h * 0.17)
        ..cubicTo(w * 0.62, h * 0.135, w * 0.79, h * 0.055, w * 1.08, h * 0.125),
      Path()
        ..moveTo(w * -0.10, h * 0.235)
        ..cubicTo(w * 0.12, h * 0.145, w * 0.26, h * 0.29, w * 0.45, h * 0.255)
        ..cubicTo(w * 0.64, h * 0.22, w * 0.82, h * 0.13, w * 1.10, h * 0.205),
      Path()
        ..moveTo(w * -0.08, h * 0.385)
        ..cubicTo(w * 0.13, h * 0.305, w * 0.25, h * 0.425, w * 0.42, h * 0.385)
        ..cubicTo(w * 0.60, h * 0.345, w * 0.76, h * 0.265, w * 1.08, h * 0.335),
      Path()
        ..moveTo(w * 1.09, h * 0.455)
        ..cubicTo(w * 0.88, h * 0.385, w * 0.77, h * 0.50, w * 0.60, h * 0.485)
        ..cubicTo(w * 0.40, h * 0.465, w * 0.27, h * 0.585, w * -0.08, h * 0.535),
      Path()
        ..moveTo(w * -0.08, h * 0.655)
        ..cubicTo(w * 0.15, h * 0.565, w * 0.31, h * 0.70, w * 0.50, h * 0.665)
        ..cubicTo(w * 0.69, h * 0.63, w * 0.84, h * 0.545, w * 1.08, h * 0.615),
      Path()
        ..moveTo(w * 0.02, h * 0.785)
        ..cubicTo(w * 0.23, h * 0.705, w * 0.39, h * 0.825, w * 0.56, h * 0.785)
        ..cubicTo(w * 0.74, h * 0.745, w * 0.88, h * 0.685, w * 1.08, h * 0.735),
    ];

    for (final line in flowingLines)
    {
      canvas.drawPath(line, mainPaint);
    }

    // Diagonal crossings make the terrain feel less like parallel stripes.
    final crossingLines = <Path>[
      Path()
        ..moveTo(w * 0.10, h * -0.035)
        ..cubicTo(w * 0.23, h * 0.115, w * 0.14, h * 0.225, w * 0.34, h * 0.345)
        ..cubicTo(w * 0.47, h * 0.425, w * 0.39, h * 0.515, w * 0.55, h * 0.605),
      Path()
        ..moveTo(w * 0.92, h * -0.025)
        ..cubicTo(w * 0.78, h * 0.12, w * 0.88, h * 0.245, w * 0.69, h * 0.36)
        ..cubicTo(w * 0.57, h * 0.44, w * 0.66, h * 0.535, w * 0.48, h * 0.625),
      Path()
        ..moveTo(w * -0.06, h * 0.49)
        ..cubicTo(w * 0.16, h * 0.555, w * 0.20, h * 0.675, w * 0.39, h * 0.735)
        ..cubicTo(w * 0.53, h * 0.78, w * 0.54, h * 0.875, w * 0.72, h * 1.035),
      Path()
        ..moveTo(w * 1.06, h * 0.50)
        ..cubicTo(w * 0.84, h * 0.575, w * 0.80, h * 0.69, w * 0.62, h * 0.75)
        ..cubicTo(w * 0.48, h * 0.80, w * 0.47, h * 0.885, w * 0.29, h * 1.035),
    ];

    for (final line in crossingLines)
    {
      canvas.drawPath(line, finePaint);
    }
  }

  void _drawWaypoint(
    Canvas canvas,
    Offset center,
    double scale,
  )
  {
    final outerPaint = Paint()
      ..color = _HomeColors.amber.withValues(alpha: 0.12)
      ..style = PaintingStyle.fill;

    final ringPaint = Paint()
      ..color = _HomeColors.amber.withValues(alpha: 0.40)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final centerPaint = Paint()
      ..color = _HomeColors.amber.withValues(alpha: 0.72);

    canvas.drawCircle(center, 8 * scale, outerPaint);
    canvas.drawCircle(center, 4.2 * scale, ringPaint);
    canvas.drawCircle(center, 1.5 * scale, centerPaint);
  }

  void _drawCompass(
    Canvas canvas,
    Offset center,
    double radius,
  )
  {
    final linePaint = Paint()
      ..color = _HomeColors.amber.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;

    final softPaint = Paint()
      ..color = _HomeColors.amber.withValues(alpha: 0.055)
      ..style = PaintingStyle.fill;

    canvas.drawCircle(center, radius, linePaint);
    canvas.drawCircle(center, radius * 0.72, linePaint);

    for (int i = 0; i < 8; i++)
    {
      final angle = -math.pi / 2 + i * math.pi / 4;
      final inner = radius * 0.28;
      final outer = radius * (i.isEven ? 0.83 : 0.65);

      final start = Offset(
        center.dx + math.cos(angle) * inner,
        center.dy + math.sin(angle) * inner,
      );

      final end = Offset(
        center.dx + math.cos(angle) * outer,
        center.dy + math.sin(angle) * outer,
      );

      canvas.drawLine(start, end, linePaint);
    }

    final north = Path()
      ..moveTo(center.dx, center.dy - radius * 0.72)
      ..lineTo(center.dx - radius * 0.12, center.dy + radius * 0.08)
      ..lineTo(center.dx, center.dy - radius * 0.08)
      ..lineTo(center.dx + radius * 0.12, center.dy + radius * 0.08)
      ..close();

    canvas.drawPath(north, softPaint);
    canvas.drawCircle(center, radius * 0.09, linePaint);
  }

  void _drawMountains(Canvas canvas, Size size)
  {
    // The lower ridges are deliberately very subtle so they
    // enrich the atmosphere without competing with the cards.
    final farRidge = Path()
      ..moveTo(0, size.height * 0.91)
      ..cubicTo(
        size.width * 0.12,
        size.height * 0.88,
        size.width * 0.18,
        size.height * 0.84,
        size.width * 0.31,
        size.height * 0.89,
      )
      ..cubicTo(
        size.width * 0.46,
        size.height * 0.94,
        size.width * 0.56,
        size.height * 0.84,
        size.width * 0.69,
        size.height * 0.88,
      )
      ..cubicTo(
        size.width * 0.83,
        size.height * 0.92,
        size.width * 0.91,
        size.height * 0.86,
        size.width,
        size.height * 0.89,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final farPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0x181B4936),
          Color(0x33101F19),
        ],
      ).createShader(
        Rect.fromLTWH(
          0,
          size.height * 0.84,
          size.width,
          size.height * 0.16,
        ),
      );

    canvas.drawPath(farRidge, farPaint);

    final nearRidge = Path()
      ..moveTo(0, size.height * 0.95)
      ..cubicTo(
        size.width * 0.18,
        size.height * 0.91,
        size.width * 0.29,
        size.height * 0.98,
        size.width * 0.45,
        size.height * 0.94,
      )
      ..cubicTo(
        size.width * 0.62,
        size.height * 0.90,
        size.width * 0.78,
        size.height * 0.98,
        size.width,
        size.height * 0.93,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final nearPaint = Paint()
      ..color = const Color(0xFF06150F).withValues(alpha: 0.22);

    canvas.drawPath(nearRidge, nearPaint);
  }

  @override
  void paint(Canvas canvas, Size size)
  {
    final bounds = Offset.zero & size;

    // 1. Deep forest base.
    final basePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF092219),
          Color(0xFF103022),
          Color(0xFF102D21),
          Color(0xFF092018),
        ],
        stops: [0.0, 0.33, 0.70, 1.0],
      ).createShader(bounds);

    canvas.drawRect(bounds, basePaint);

    // 2. Soft light is now centered behind the large ring,
    // not above it. This gives the entire upper area depth.
    _drawGlow(
      canvas,
      Offset(size.width * 0.50, size.height * 0.31),
      size.width * 0.76,
      const Color(0xFF329968),
      0.22,
    );

    // A very restrained warm glow near the top edge.
    _drawGlow(
      canvas,
      Offset(size.width * 0.50, size.height * 0.075),
      size.width * 0.48,
      const Color(0xFFC49A68),
      0.035,
    );

    // 3. Upper topographic contours frame the ring from both sides.
    // They stay in the side margins, leaving the central reading area clean.
    _drawContourGroup(
      canvas,
      Offset(size.width * -0.115, size.height * 0.185),
      size.width * 0.245,
      size.height * 0.105,
      6,
      opacity: 0.058,
    );

    _drawContourGroup(
      canvas,
      Offset(size.width * 1.115, size.height * 0.205),
      size.width * 0.245,
      size.height * 0.105,
      6,
      opacity: 0.058,
    );

    // Additional contour groups continue lower down the map.
    _drawContourGroup(
      canvas,
      Offset(size.width * -0.06, size.height * 0.43),
      size.width * 0.28,
      size.height * 0.105,
      5,
      opacity: 0.052,
    );

    _drawContourGroup(
      canvas,
      Offset(size.width * 1.04, size.height * 0.58),
      size.width * 0.24,
      size.height * 0.105,
      5,
      opacity: 0.052,
    );

    _drawContourGroup(
      canvas,
      Offset(size.width * 0.18, size.height * 0.77),
      size.width * 0.19,
      size.height * 0.065,
      4,
      opacity: 0.043,
    );

    // 4. Additional terrain strokes cross the map in several directions.
    _drawTerrainLines(canvas, size);

    // 5. Expedition trail on the left. It begins in the upper
    // map area and winds down the edge, beside the ring.
    final leftRoute = Path()
      ..moveTo(size.width * 0.075, size.height * 0.085)
      ..cubicTo(
        size.width * 0.025,
        size.height * 0.16,
        size.width * 0.12,
        size.height * 0.205,
        size.width * 0.065,
        size.height * 0.275,
      )
      ..cubicTo(
        size.width * 0.015,
        size.height * 0.345,
        size.width * 0.105,
        size.height * 0.385,
        size.width * 0.055,
        size.height * 0.445,
      )
      ..cubicTo(
        size.width * 0.015,
        size.height * 0.51,
        size.width * 0.16,
        size.height * 0.55,
        size.width * 0.15,
        size.height * 0.64,
      )
      ..cubicTo(
        size.width * 0.14,
        size.height * 0.70,
        size.width * 0.035,
        size.height * 0.72,
        size.width * 0.025,
        size.height * 0.78,
      );

    _drawDottedRoute(
      canvas,
      leftRoute,
      _HomeColors.amber,
    );

    // A second trail balances the composition on the right.
    final rightRoute = Path()
      ..moveTo(size.width * 0.925, size.height * 0.105)
      ..cubicTo(
        size.width * 0.98,
        size.height * 0.17,
        size.width * 0.885,
        size.height * 0.215,
        size.width * 0.94,
        size.height * 0.285,
      )
      ..cubicTo(
        size.width * 0.99,
        size.height * 0.35,
        size.width * 0.895,
        size.height * 0.405,
        size.width * 0.955,
        size.height * 0.475,
      )
      ..cubicTo(
        size.width * 1.01,
        size.height * 0.54,
        size.width * 0.87,
        size.height * 0.595,
        size.width * 0.89,
        size.height * 0.68,
      );

    _drawDottedRoute(
      canvas,
      rightRoute,
      _HomeColors.mintBright,
    );

    // 6. Waypoints make the trails read as an expedition route.
    _drawWaypoint(
      canvas,
      Offset(size.width * 0.065, size.height * 0.275),
      0.85,
    );

    _drawWaypoint(
      canvas,
      Offset(size.width * 0.94, size.height * 0.285),
      0.85,
    );

    _drawWaypoint(
      canvas,
      Offset(size.width * 0.15, size.height * 0.64),
      0.9,
    );

    _drawWaypoint(
      canvas,
      Offset(size.width * 0.89, size.height * 0.68),
      0.8,
    );

    // 7. A small compass sits in the empty space between the header buttons.
    _drawCompass(
      canvas,
      Offset(size.width * 0.50, size.height * 0.067),
      size.width * 0.034,
    );

    // 8. Distant mountain silhouettes anchor the lower part of the map.
    _drawMountains(canvas, size);

    // 9. Very light edge falloff for depth.
    final vignettePaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment.center,
        radius: 1.12,
        colors: [
          Colors.transparent,
          Color(0x26000000),
        ],
        stops: [0.55, 1.0],
      ).createShader(bounds);

    canvas.drawRect(bounds, vignettePaint);
  }

  @override
  bool shouldRepaint(
    covariant _ExpeditionBackgroundPainter oldDelegate,
  )
  {
    return false;
  }
}

// ==============================================
// HOME HEADER PAUSE SCROLL PHYSICS
// ==============================================

/// Stops the first upward swipe exactly when the steps ring reaches its
/// collapsed size. A new swipe resumes the page; scrolling back above the
/// stop point arms the pause again.
class _HomeCirclePauseScrollPhysics extends ClampingScrollPhysics {
  const _HomeCirclePauseScrollPhysics({
    required this.pauseOffset,
    required this.allowPastPause,
    super.parent,
  });

  final double pauseOffset;
  final bool allowPastPause;

  @override
  _HomeCirclePauseScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _HomeCirclePauseScrollPhysics(
      pauseOffset: pauseOffset,
      allowPastPause: allowPastPause,
      parent: buildParent(ancestor),
    );
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    if (!allowPastPause && value > pauseOffset) {
      if (position.pixels < pauseOffset) {
        return value - pauseOffset;
      }
      if (position.pixels >= pauseOffset) {
        return value - position.pixels;
      }
    }
    return super.applyBoundaryConditions(position, value);
  }
}

class _ResourceBalanceBadge extends StatelessWidget {
  const _ResourceBalanceBadge({required this.value});
  final String? value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: _HomeColors.surfaceLight,
      border: Border.all(color: _HomeColors.border),
      borderRadius: BorderRadius.circular(14),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset('assets/shared/resource_coins.png', width: 22, height: 22, fit: BoxFit.contain),
          const SizedBox(width: 6),
          Text(value ?? '…', style: const TextStyle(
            color: _HomeColors.text, fontSize: 14, fontWeight: FontWeight.w700)),
        ],
      ),
    ),
  );
}

// ==============================================
// COLLAPSING HEADER
// ==============================================

class _HomeHeaderDelegate extends SliverPersistentHeaderDelegate
{
  final double expandedCircleSize;
  final double collapsedCircleSize;
  final int steps;
  final String? resourceBalance;
  final int dailyGoal;
  final bool isLoading;
  final String date;
  final String shortDate;
  final String progressLabel;
  final VoidCallback onInventoryPressed;
  final VoidCallback onProfilePressed;

  static const double _headerChromeHeight = 70;

  _HomeHeaderDelegate({
    required this.expandedCircleSize,
    required this.collapsedCircleSize,
    required this.steps,
    required this.resourceBalance,
    required this.dailyGoal,
    required this.isLoading,
    required this.date,
    required this.shortDate,
    required this.progressLabel,
    required this.onInventoryPressed,
    required this.onProfilePressed,
  });

  @override
  double get maxExtent => expandedCircleSize + _headerChromeHeight;

  @override
  double get minExtent => collapsedCircleSize + _headerChromeHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final collapseProgress = (
      shrinkOffset / (maxExtent - minExtent)
    ).clamp(0.0, 1.0).toDouble();

    final circleSize = lerpDouble(
      expandedCircleSize,
      collapsedCircleSize,
      collapseProgress,
    )!;

    return SizedBox.expand(
      child: Padding(
        padding: const EdgeInsets.only(
          top: 4,
          bottom: 8,
          left: 24,
          right: 24,
        ),
        child: Column(
          children: [
            SizedBox(
              height: 52,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _HeaderButton(
                    icon: const _InventoryIcon(),
                    onPressed: onInventoryPressed,
                  ),
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: _ResourceBalanceBadge(value: resourceBalance),
                    ),
                  ),
                  _HeaderButton(
                    icon: const _ProfileIcon(),
                    onPressed: onProfilePressed,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: Center(
                child: _StepsRing(
                  size: circleSize,
                  steps: steps,
                  dailyGoal: dailyGoal,
                  isLoading: isLoading,
                  date: date,
                  shortDate: shortDate,
                  progressLabel: progressLabel,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _HomeHeaderDelegate oldDelegate)
  {
    return oldDelegate.expandedCircleSize != expandedCircleSize ||
        oldDelegate.collapsedCircleSize != collapsedCircleSize ||
        oldDelegate.steps != steps ||
        oldDelegate.resourceBalance != resourceBalance ||
        oldDelegate.dailyGoal != dailyGoal ||
        oldDelegate.isLoading != isLoading ||
        oldDelegate.date != date ||
        oldDelegate.shortDate != shortDate ||
        oldDelegate.progressLabel != progressLabel;
  }
}

// ==============================================
// HEADER BUTTON
// ==============================================

class _HeaderButton extends StatelessWidget
{
  final Widget icon;
  final VoidCallback onPressed;

  const _HeaderButton({
    required this.icon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context)
  {
    return Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: Ink(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: const Color(0xFF17362B),
            shape: BoxShape.circle,
            border: Border.all(
              color: const Color(0xFF496858),
              width: 1.35,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.13),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Center(child: icon),
        ),
      ),
    );
  }
}

// ==============================================
// INVENTORY ICON
// ==============================================

class _InventoryIcon extends StatelessWidget
{
  const _InventoryIcon();

  @override
  Widget build(BuildContext context)
  {
    return SizedBox(
      width: 31,
      height: 31,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Center(
            child: Icon(
              Icons.backpack_outlined,
              color: Color(0xFFE0EAE4),
              size: 29,
            ),
          ),
          Positioned(
            right: -2,
            bottom: -1,
            child: Container(
              width: 15,
              height: 15,
              decoration: BoxDecoration(
                color: const Color(0xFF204A38),
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0xFF7EDAB3),
                  width: 1,
                ),
              ),
              child: const Center(
                child: Icon(
                  Icons.lock_rounded,
                  color: Color(0xFFE0EAE4),
                  size: 9,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ==============================================
// PROFILE ICON
// ==============================================

class _ProfileIcon extends StatelessWidget
{
  const _ProfileIcon();

  @override
  Widget build(BuildContext context)
  {
    return CustomPaint(
      size: const Size(30, 30),
      painter: _ProfileIconPainter(),
    );
  }
}

class _ProfileIconPainter extends CustomPainter
{
  @override
  void paint(Canvas canvas, Size size)
  {
    const color = Color(0xFFE0EAE4);

    final outline = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 0.29),
      size.width * 0.135,
      outline,
    );

    final shoulders = Path()
      ..moveTo(size.width * 0.17, size.height * 0.86)
      ..lineTo(size.width * 0.17, size.height * 0.78)
      ..cubicTo(
        size.width * 0.17,
        size.height * 0.61,
        size.width * 0.33,
        size.height * 0.53,
        size.width * 0.50,
        size.height * 0.53,
      )
      ..cubicTo(
        size.width * 0.67,
        size.height * 0.53,
        size.width * 0.83,
        size.height * 0.61,
        size.width * 0.83,
        size.height * 0.78,
      )
      ..lineTo(size.width * 0.83, size.height * 0.86)
      ..close();

    canvas.drawPath(shoulders, outline);
  }

  @override
  bool shouldRepaint(covariant _ProfileIconPainter oldDelegate) => false;
}

// ==============================================
// STEPS RING
// ==============================================

class _StepsRing extends StatelessWidget
{
  final double size;
  final int steps;
  final int dailyGoal;
  final bool isLoading;
  final String date;
  final String shortDate;
  final String progressLabel;

  const _StepsRing({
    required this.size,
    required this.steps,
    required this.dailyGoal,
    required this.isLoading,
    required this.date,
    required this.shortDate,
    required this.progressLabel,
  });

  String _formatNumber(int number)
  {
    final value = number.toString();
    final result = StringBuffer();

    for (int i = 0; i < value.length; i++)
    {
      if (i > 0 && (value.length - i) % 3 == 0)
      {
        result.write(' ');
      }
      result.write(value[i]);
    }

    return result.toString();
  }

  @override
  Widget build(BuildContext context)
  {
    const minSize = 112.0;
    const maxSize = 310.0;

    final scale = ((size - minSize) / (maxSize - minSize))
        .clamp(0.0, 1.0)
        .toDouble();

    final strokeWidth = lerpDouble(9, 24, scale)!;
    final dateSize = lerpDouble(10, 18, scale)!;
    final numberSize = lerpDouble(26, 62, scale)!;
    final percentSize = lerpDouble(11, 19, scale)!;

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _StepsRingPainter(
          progress: (steps / dailyGoal).clamp(0.0, 1.0).toDouble(),
          strokeWidth: strokeWidth,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                size < 155 ? shortDate : date,
                style: TextStyle(
                  color: _HomeColors.secondary,
                  fontSize: dateSize,
                  fontWeight: FontWeight.w500,
                ),
              ),
              SizedBox(height: lerpDouble(3, 9, scale)!),
              Text(
                isLoading ? '...' : _formatNumber(steps),
                style: TextStyle(
                  color: _HomeColors.text,
                  fontSize: numberSize,
                  fontWeight: FontWeight.w400,
                  letterSpacing: lerpDouble(0.5, 2.5, scale)!,
                  height: 1.05,
                ),
              ),
              SizedBox(height: lerpDouble(2, 7, scale)!),
              Text(
                progressLabel,
                style: TextStyle(
                  color: _HomeColors.mintBright,
                  fontSize: percentSize,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ==============================================
// STEPS RING PAINTER
// ==============================================

class _StepsRingPainter extends CustomPainter
{
  final double progress;
  final double strokeWidth;

  _StepsRingPainter({
    required this.progress,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size)
  {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth - 24) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius + strokeWidth * 0.65,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.035)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xFF254638)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    canvas.drawCircle(
      center,
      radius - strokeWidth * 0.65,
      Paint()
        ..color = _HomeColors.mint.withValues(alpha: 0.055)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    const startAngle = -math.pi / 2;

    if (progress <= 0)
    {
      final startPoint = Offset(center.dx, center.dy - radius);

      canvas.drawCircle(
        startPoint,
        5.0,
        Paint()
          ..color = _HomeColors.mint.withValues(alpha: 0.16)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );

      canvas.drawCircle(
        startPoint,
        2.6,
        Paint()..color = _HomeColors.mintBright,
      );

      return;
    }

    final sweepAngle = math.pi * 2 * progress;

    canvas.drawArc(
      rect,
      startAngle,
      sweepAngle,
      false,
      Paint()
        ..color = _HomeColors.mint.withValues(alpha: 0.23)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + 10
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 11),
    );

    final progressPaint = Paint()
      ..shader = const SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: math.pi * 3 / 2,
        colors: [
          Color(0xFF42CA95),
          Color(0xFF92F0C5),
          Color(0xFF55D8A5),
        ],
        stops: [0.0, 0.43, 1.0],
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, startAngle, sweepAngle, false, progressPaint);

    final endAngle = startAngle + sweepAngle;
    final endPoint = Offset(
      center.dx + radius * math.cos(endAngle),
      center.dy + radius * math.sin(endAngle),
    );

    canvas.drawCircle(
      endPoint,
      6,
      Paint()
        ..color = _HomeColors.mint.withValues(alpha: 0.20)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );

    canvas.drawCircle(
      endPoint,
      2.8,
      Paint()..color = const Color(0xFFB7FFDF),
    );
  }

  @override
  bool shouldRepaint(covariant _StepsRingPainter oldDelegate)
  {
    return oldDelegate.progress != progress ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

// ==============================================
// QUEST ARTWORK
// ==============================================

class _QuestArtworkPainter extends CustomPainter
{
  const _QuestArtworkPainter();

  @override
  void paint(Canvas canvas, Size size)
  {
    final rect = Offset.zero & size;

    final background = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFAC7250),
          Color(0xFF6D5240),
          Color(0xFF183A2D),
        ],
        stops: [0.0, 0.48, 1.0],
      ).createShader(rect);

    canvas.drawRect(rect, background);

    final sunCenter = Offset(size.width * 0.72, size.height * 0.27);
    canvas.drawCircle(
      sunCenter,
      size.width * 0.13,
      Paint()..color = const Color(0xFFFFD3A0),
    );

    final farMountain = Path()
      ..moveTo(0, size.height * 0.80)
      ..lineTo(size.width * 0.30, size.height * 0.34)
      ..lineTo(size.width * 0.56, size.height * 0.69)
      ..lineTo(size.width * 0.82, size.height * 0.42)
      ..lineTo(size.width, size.height * 0.72)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      farMountain,
      Paint()..color = const Color(0xFF3A5143),
    );

    final nearMountain = Path()
      ..moveTo(0, size.height * 0.81)
      ..lineTo(size.width * 0.44, size.height * 0.61)
      ..lineTo(size.width * 0.70, size.height * 0.79)
      ..lineTo(size.width, size.height * 0.58)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      nearMountain,
      Paint()..color = const Color(0xFF112B21),
    );

    final trail = Path()
      ..moveTo(size.width * 0.13, size.height)
      ..cubicTo(
        size.width * 0.30,
        size.height * 0.81,
        size.width * 0.49,
        size.height * 0.92,
        size.width * 0.77,
        size.height * 0.67,
      );

    canvas.drawPath(
      trail,
      Paint()
        ..color = _HomeColors.mintBright
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawCircle(
      Offset(size.width * 0.77, size.height * 0.67),
      2.3,
      Paint()..color = const Color(0xFFB7FFE0),
    );
  }

  @override
  bool shouldRepaint(covariant _QuestArtworkPainter oldDelegate) => false;
}

// ==============================================
// WHEEL NAVIGATION ICON
// ==============================================

class _WheelNavIcon extends StatelessWidget
{
  final Color color;

  const _WheelNavIcon({required this.color});

  @override
  Widget build(BuildContext context)
  {
    return CustomPaint(
      size: const Size(27, 27),
      painter: _WheelNavPainter(color),
    );
  }
}

class _WheelNavPainter extends CustomPainter
{
  final Color color;

  _WheelNavPainter(this.color);

  @override
  void paint(Canvas canvas, Size size)
  {
    final center = Offset(size.width / 2, size.height / 2);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: center,
          width: 23,
          height: 23,
        ),
        const Radius.circular(4),
      ),
      paint,
    );

    canvas.drawCircle(center, 6.5, paint);

    for (int i = 0; i < 8; i++)
    {
      final angle = math.pi * 2 * i / 8;
      final start = Offset(
        center.dx + math.cos(angle) * 8.5,
        center.dy + math.sin(angle) * 8.5,
      );
      final end = Offset(
        center.dx + math.cos(angle) * 11,
        center.dy + math.sin(angle) * 11,
      );
      canvas.drawLine(start, end, paint);
    }

    canvas.drawCircle(center, 2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _WheelNavPainter oldDelegate) =>
      oldDelegate.color != color;
}

// ==============================================
// WEEKLY CHART DATA
// ==============================================

class _WeeklyChartDay {
  const _WeeklyChartDay({
    required this.date,
    required this.steps,
    required this.isToday,
  });

  final DateTime date;
  final int steps;
  final bool isToday;
}

// ==============================================
// WEEKLY CHART PAINTER
// ==============================================

class _WeeklyChartPainter extends CustomPainter {
  const _WeeklyChartPainter({
    required this.values,
    required this.selectedIndex,
  });

  final List<int> values;
  final int selectedIndex;

  Path _createSmoothPath(List<Offset> points) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 0; i < points.length - 1; i++) {
      final previous = points[math.max(0, i - 1)];
      final current = points[i];
      final next = points[i + 1];
      final nextNext = points[math.min(points.length - 1, i + 2)];
      final control1 = Offset(
        current.dx + (next.dx - previous.dx) / 6,
        current.dy + (next.dy - previous.dy) / 6,
      );
      final control2 = Offset(
        next.dx - (nextNext.dx - current.dx) / 6,
        next.dy - (nextNext.dy - current.dy) / 6,
      );
      path.cubicTo(
        control1.dx,
        control1.dy,
        control2.dx,
        control2.dy,
        next.dx,
        next.dy,
      );
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || values.isEmpty) return;

    const leftPadding = 5.0;
    const rightPadding = 5.0;
    const topPadding = 10.0;
    const bottomPadding = 8.0;

    final chartTop = topPadding;
    final chartBottom = size.height - bottomPadding;
    final chartHeight = chartBottom - chartTop;
    final chartWidth = size.width - leftPadding - rightPadding;

    final maximumValue = values.fold<int>(
      0,
      (current, value) => math.max(current, value).toInt(),
    );
    final maxY = math.max(
      1000.0,
      ((maximumValue * 1.18) / 1000).ceil() * 1000.0,
    ).toDouble();

    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.055)
      ..strokeWidth = 1;
    for (int i = 1; i <= 3; i++) {
      final y = chartTop + chartHeight * i / 4;
      canvas.drawLine(
        Offset(leftPadding, y),
        Offset(size.width - rightPadding, y),
        gridPaint,
      );
    }

    // Every calendar day has a value. Missing records are zero, so the line
    // remains continuous and accurately touches the baseline on inactive days.
    final points = List<Offset>.generate(values.length, (index) {
      final x = leftPadding + chartWidth * index / math.max(1, values.length - 1);
      final normalized = (values[index] / maxY).clamp(0.0, 1.0).toDouble();
      final y = chartBottom - normalized * chartHeight;
      return Offset(x, y);
    });

    final linePath = _createSmoothPath(points);
    final areaPath = Path.from(linePath)
      ..lineTo(points.last.dx, chartBottom)
      ..lineTo(points.first.dx, chartBottom)
      ..close();

    final fillPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0x443CD9A2),
          Color(0x173CD9A2),
          Color(0x003CD9A2),
        ],
        stops: [0.0, 0.52, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final shadowPaint = Paint()
      ..color = _HomeColors.mint.withValues(alpha: 0.13)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);

    final linePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color(0xFF42C99A),
          Color(0xFF83EBC0),
          Color(0xFF51DCA7),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(areaPath, fillPaint);
    canvas.drawPath(linePath, shadowPaint);
    canvas.drawPath(linePath, linePaint);

    if (selectedIndex >= 0 && selectedIndex < points.length) {
      final selectedPoint = points[selectedIndex];
      final guidePaint = Paint()
        ..color = _HomeColors.mint.withValues(alpha: 0.22)
        ..strokeWidth = 1;
      canvas.drawLine(
        Offset(selectedPoint.dx, chartTop),
        Offset(selectedPoint.dx, chartBottom),
        guidePaint,
      );
    }

    for (int i = 0; i < points.length; i++) {
      final point = points[i];
      final isSelected = i == selectedIndex;
      if (isSelected) {
        canvas.drawCircle(
          point,
          8,
          Paint()..color = _HomeColors.mint.withValues(alpha: 0.17),
        );
        canvas.drawCircle(
          point,
          4,
          Paint()..color = _HomeColors.mintBright,
        );
        canvas.drawCircle(
          point,
          2,
          Paint()..color = _HomeColors.surface,
        );
      } else {
        canvas.drawCircle(
          point,
          3,
          Paint()..color = _HomeColors.surface,
        );
        canvas.drawCircle(
          point,
          2.2,
          Paint()..color = _HomeColors.mintBright,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WeeklyChartPainter oldDelegate) {
    if (oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.values.length != values.length) {
      return true;
    }
    for (int i = 0; i < values.length; i++) {
      if (oldDelegate.values[i] != values[i]) return true;
    }
    return false;
  }
}

class _ReauthenticationDialog extends StatefulWidget {
  const _ReauthenticationDialog({required this.user});
  final LudoUser user;

  @override
  State<_ReauthenticationDialog> createState() => _ReauthenticationDialogState();
}

class _ReauthenticationDialogState extends State<_ReauthenticationDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_password.text.isEmpty) {
      setState(() => _error = 'Введите пароль.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await ApiClient.instance.reauthenticate(userId: widget.user.id, password: _password.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error is ApiException ? error.message : 'Не удалось войти. Попробуйте ещё раз.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: const Text('Повторный вход'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.user.email),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(labelText: 'Пароль', errorText: _error),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Позже')),
        FilledButton(onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Вход…' : 'Войти')),
      ],
    ),
  );
}


class _ForegroundStepRepository extends StepRepository {
  _ForegroundStepRepository(this.isCurrent);
  final bool Function(int) isCurrent;

  @override
  Future<DailySteps> save(DailySteps day, {StepReadScope? scope}) async {
    if (!isCurrent(day.userId)) throw StateError('Step collection session changed');
    return super.save(day, scope: scope);
  }
}

enum _StreakDialogDecision { restore, reset }

String _streakDayLabel(int count) {
  final value = count.abs() % 100;
  final last = value % 10;
  if (value >= 11 && value <= 14) return 'дней';
  if (last == 1) return 'день';
  if (last >= 2 && last <= 4) return 'дня';
  return 'дней';
}

String _streakFreezeLabel(int count) {
  final value = count.abs() % 100;
  final last = value % 10;
  if (value >= 11 && value <= 14) return 'заморозок';
  if (last == 1) return 'заморозку';
  if (last >= 2 && last <= 4) return 'заморозки';
  return 'заморозок';
}

class _StreakRestoreDialog extends StatelessWidget {
  const _StreakRestoreDialog({required this.status});

  final StreakStatus status;

  @override
  Widget build(BuildContext context) {
    final current = status.currentStreak;
    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 23, vertical: 22),
        child: _StreakDialogPanel(
          children: [
            _StreakCurrentValue(value: current),
            const SizedBox(height: 15),
            const Text(
              'Серия под угрозой',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _HomeColors.text,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              'Вы пропустили ${status.missedDays} ${_streakDayLabel(status.missedDays)}. Но можно сохранить своё достижение.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _HomeColors.secondary,
                fontSize: 9,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 15),
            _StreakStatsBox(
              rows: [
                _StreakStatRow(label: 'Пропущено дней', value: '${status.missedDays}'),
                _StreakStatRow(label: 'Нужно заморозок', value: '${status.requiredFreezes}'),
                _StreakStatRow(label: 'Заморозок в инвентаре', value: '${status.availableFreezes}'),
              ],
            ),
            const SizedBox(height: 11),
            _StreakHint(
              text: 'Серия сохранится $current → ${status.preservedStreakAfterToday} после выполнения сегодняшней цели. Награды за пропущенные дни не начисляются.',
            ),
            const SizedBox(height: 11),
            SizedBox(
              width: double.infinity,
              height: 43,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(_StreakDialogDecision.restore),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF209B72),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                  textStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
                ),
                child: Text('Сохранить серию — потратить ${status.requiredFreezes} ${_streakFreezeLabel(status.requiredFreezes)}'),
              ),
            ),
            const SizedBox(height: 7),
            SizedBox(
              width: double.infinity,
              height: 37,
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(_StreakDialogDecision.reset),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _HomeColors.secondary,
                  side: BorderSide(color: _HomeColors.border.withValues(alpha: 0.9)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  textStyle: const TextStyle(fontSize: 9, fontWeight: FontWeight.w600),
                ),
                child: const Text('Начать новую серию'),
              ),
            ),
            const SizedBox(height: 5),
            const Text(
              'После выбора продолжится путешествие.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _HomeColors.muted, fontSize: 7),
            ),
          ],
        ),
      ),
    );
  }
}

class _StreakResetDialog extends StatelessWidget {
  const _StreakResetDialog({required this.status});

  final StreakStatus status;

  @override
  Widget build(BuildContext context) {
    final visibleStreak = status.previousStreak > 0
        ? status.previousStreak
        : status.currentStreak;
    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 23, vertical: 22),
        child: _StreakDialogPanel(
          children: [
            _StreakCurrentValue(value: visibleStreak),
            const SizedBox(height: 15),
            const Text(
              'Серия начнётся заново',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _HomeColors.text,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 5),
            const Text(
              'Для сохранения серии не хватает заморозок.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _HomeColors.secondary, fontSize: 9, height: 1.4),
            ),
            const SizedBox(height: 15),
            _StreakStatsBox(
              rows: [
                _StreakStatRow(label: 'Пропущено дней', value: '${status.missedDays}'),
                _StreakStatRow(label: 'Заморозок в инвентаре', value: '${status.availableFreezes}'),
              ],
            ),
            const SizedBox(height: 11),
            const _StreakHint(
              text: 'Текущая серия будет сброшена. Награды за пропущенные дни не начисляются.',
            ),
            const SizedBox(height: 11),
            SizedBox(
              width: double.infinity,
              height: 43,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF209B72),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                  textStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
                ),
                child: const Text('Понятно, продолжить'),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              status.currentStreak > 0
                  ? 'После последнего пропущенного дня уже засчитано ${status.currentStreak} ${_streakDayLabel(status.currentStreak)} новой серии.'
                  : 'Новая серия начнёт считаться с сегодняшнего дня.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _HomeColors.muted, fontSize: 7),
            ),
          ],
        ),
      ),
    );
  }
}

class _StreakDialogPanel extends StatelessWidget {
  const _StreakDialogPanel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 390),
      padding: const EdgeInsets.fromLTRB(13, 15, 13, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF082D25),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF17604B), width: 1),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 28, offset: const Offset(0, 12)),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class _StreakCurrentValue extends StatelessWidget {
  const _StreakCurrentValue({required this.value});

  final int value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 144,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF14483B),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Column(
        children: [
          Text(
            '$value',
            style: const TextStyle(
              color: Color(0xFF55DDB1),
              fontSize: 23,
              height: 1.05,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            'Текущая серия',
            style: TextStyle(color: _HomeColors.secondary, fontSize: 8),
          ),
        ],
      ),
    );
  }
}

class _StreakStatsBox extends StatelessWidget {
  const _StreakStatsBox({required this.rows});

  final List<_StreakStatRow> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF104438),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(children: [
        for (var index = 0; index < rows.length; index++) ...[
          if (index > 0)
            Divider(height: 1, thickness: 0.6, color: Colors.white.withValues(alpha: 0.08)),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    rows[index].label,
                    style: const TextStyle(color: _HomeColors.secondary, fontSize: 8),
                  ),
                ),
                Text(
                  rows[index].value,
                  style: const TextStyle(
                    color: Color(0xFF62DDB7),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ]),
    );
  }
}

class _StreakStatRow {
  const _StreakStatRow({required this.label, required this.value});
  final String label;
  final String value;
}

class _StreakHint extends StatelessWidget {
  const _StreakHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFF104438),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.help_outline_rounded, color: Color(0xFF59DAB0), size: 15),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: _HomeColors.secondary, fontSize: 8, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
