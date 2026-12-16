import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../core/time/game_clock.dart';

import '../../routes/models/route_snapshot.dart';
import '../../routes/services/route_service.dart';
import '../../step_tracking/models/daily_steps.dart';
import '../../step_tracking/repositories/step_repository.dart';
import '../../step_tracking/services/step_sync_runtime.dart';
import '../../inventory/models/bonus_inventory.dart';
import '../../inventory/repositories/bonus_cache.dart';
import '../../inventory/services/bonus_inventory_service.dart';

class TasksScreen extends StatefulWidget {
  const TasksScreen({
    super.key,
    required this.userId,
    required this.stepsToday,
    required this.dailyGoal,
    required this.resourceBalance,
    required this.routeSyncRevision,
    required this.routeLocalRevision,
    required this.online,
    required this.onInventoryPressed,
    required this.onProfilePressed,
    required this.onOpenRoutesPressed,
    required this.onRewardsUpdated,
  });

  final int userId;
  final int stepsToday;
  final int dailyGoal;
  final int? resourceBalance;
  final int routeSyncRevision;
  final int routeLocalRevision;
  final bool online;
  final VoidCallback onInventoryPressed;
  final VoidCallback onProfilePressed;
  final VoidCallback onOpenRoutesPressed;
  final Future<void> Function() onRewardsUpdated;

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  static const int _stepLengthCm = 65;
  static const int _activeStepsPerMinute = 91;
  static const double _weeklyDistanceGoal = 25;
  static const double _dailyRouteGoal = 1;
  static const int _activeMinutesGoal = 20;
  static const int _consistencyGoal = 4;

  List<DailySteps> _history = const [];
  RouteState? _mainQuestState;
  BonusInventory? _inventory;
  bool _isLoadingHistory = true;
  bool _isLoadingWallet = true;
  bool _isLoadingMainQuest = true;
  bool _mainQuestStale = true;
  String? _historyError;
  String? _mainQuestError;
  int _historyRequest = 0;
  int _mainQuestRequest = 0;
  int _walletRequest = 0;
  int _claimsRequest = 0;
  final Set<String> _claimedTaskIds = <String>{};
  final Set<String> _claimingTaskIds = <String>{};
  bool _isLoadingClaims = true;
  bool _autoCollectionNoticeOpen = false;

  @override
  void initState() {
    super.initState();
    _reloadHistory();
    _loadWallet();
    unawaited(_refreshMainQuest(network: true));
  }

  @override
  void didUpdateWidget(covariant TasksScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userId != oldWidget.userId) {
      setState(() {
        _history = const [];
        _mainQuestState = null;
        _inventory = null;
        _claimedTaskIds.clear();
        _claimingTaskIds.clear();
        _isLoadingHistory = true;
        _isLoadingWallet = true;
        _isLoadingMainQuest = true;
        _mainQuestStale = true;
        _mainQuestError = null;
        _isLoadingClaims = true;
      });
      _reloadHistory();
      _loadWallet();
      unawaited(_refreshMainQuest(network: true));
    } else if (widget.stepsToday != oldWidget.stepsToday ||
        widget.dailyGoal != oldWidget.dailyGoal) {
      _reloadHistory();
    }

    final routeNetworkChanged =
        widget.routeSyncRevision != oldWidget.routeSyncRevision ||
        widget.online != oldWidget.online;
    final routeLocalChanged =
        widget.routeLocalRevision != oldWidget.routeLocalRevision;
    if (widget.userId == oldWidget.userId &&
        (routeNetworkChanged || routeLocalChanged)) {
      unawaited(_refreshMainQuest(
        network: routeNetworkChanged && widget.online,
      ));
    }
  }

  Future<void> _refreshMainQuest({required bool network}) async {
    final userId = widget.userId;
    final request = ++_mainQuestRequest;
    bool isCurrent() => mounted &&
        request == _mainQuestRequest &&
        widget.userId == userId &&
        ApiClient.instance.currentUser?.id == userId;

    if (network || _mainQuestState == null) {
      setState(() {
        _isLoadingMainQuest = true;
        if (network) _mainQuestError = null;
      });
    }

    try {
      final cached = await RouteService.instance.cached(userId);
      if (!isCurrent()) return;
      if (cached != null) {
        setState(() {
          _mainQuestState = cached;
          _mainQuestError = null;
        });
      }

      if (network && widget.online) {
        final fresh = await RouteService.instance.refresh(userId);
        if (!isCurrent()) return;
        setState(() {
          _mainQuestState = fresh;
          _mainQuestStale = false;
          _mainQuestError = null;
        });
      } else if (isCurrent()) {
        setState(() {
          if (!widget.online && cached != null) _mainQuestStale = true;
          if (cached == null && _mainQuestState == null) {
            _mainQuestError = widget.online
                ? 'Основной квест ещё не загружен. Подключитесь к серверу и обновите данные.'
                : 'Для первой загрузки основного квеста необходимо подключение к серверу.';
          }
        });
      }
    } catch (error, stackTrace) {
      debugPrint('Tasks main quest loading error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (isCurrent()) {
        setState(() {
          _mainQuestStale = true;
          _mainQuestError = _mainQuestState == null
              ? 'Не удалось загрузить основной квест.'
              : 'Не удалось обновить основной квест. Показан сохранённый прогресс.';
        });
      }
    } finally {
      if (isCurrent() && _isLoadingMainQuest) {
        setState(() => _isLoadingMainQuest = false);
      }
    }
  }

  Future<void> _reloadHistory() async {
    final request = ++_historyRequest;
    if (mounted) {
      setState(() {
        _isLoadingHistory = true;
        _historyError = null;
      });
    }

    try {
      final history = await StepRepository.instance.getAllDays(widget.userId);
      if (!mounted || request != _historyRequest) return;
      setState(() {
        _history = history;
        _isLoadingHistory = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Tasks history loading error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted || request != _historyRequest) return;
      setState(() {
        _historyError = 'Не удалось загрузить историю шагов';
        _isLoadingHistory = false;
      });
    }
  }

  Future<void> _loadWallet() async {
    final request = ++_walletRequest;
    final userId = widget.userId;
    bool current() => mounted && request == _walletRequest && widget.userId == userId;
    try {
      final cached = await BonusCache.instance.read(userId);
      if (!current()) return;
      setState(() {
        _inventory = cached;
        _isLoadingWallet = false;
      });

      final fresh = await BonusInventoryService.instance.refresh(userId);
      if (current()) {
        setState(() {
          _inventory = fresh;
          _isLoadingWallet = false;
        });
      }
    } catch (error, stackTrace) {
      debugPrint('Tasks inventory loading error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (current()) setState(() => _isLoadingWallet = false);
    } finally {
      if (current()) await _loadClaimedTasks(userId);
    }
  }

  Future<void> _loadClaimedTasks(int userId) async {
    final request = ++_claimsRequest;
    bool current() => mounted && request == _claimsRequest && widget.userId == userId;

    var newlyCollectedCount = 0;

    // First flush any steps that are still waiting in the local outbox. The
    // server then evaluates expired periods against its own daily_steps table.
    try {
      if (ApiClient.instance.currentUser?.id == userId &&
          await ApiClient.instance.verifyOnline(userId)) {
        final synchronized = await StepSyncRuntime.run(
          userId,
          refreshBalance: true,
        );
        if (current() && synchronized) {
          final result = await ApiClient.instance.collectExpiredTaskRewards(
            userId: userId,
            dailyGoal: _effectiveDailyGoal,
          );
          final count = result['collectedCount'];
          if (count is num) newlyCollectedCount = count.toInt();
        }
      }
    } catch (error, stackTrace) {
      // Automatic collection also runs on the backend scheduler. A temporary
      // foreground sync failure must not hide already collected rewards.
      debugPrint('Tasks automatic collection request failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    if (!current()) return;

    final claimed = <String>{};
    try {
      final response = await ApiClient.instance.getTaskRewardClaims(
        userId,
        fromDate: DailySteps.dateKey(_weekStart),
      );
      final rawClaims = response['claims'];
      if (rawClaims is! List) {
        throw const FormatException('Сервер вернул некорректный список наград.');
      }
      for (final raw in rawClaims) {
        if (raw is! Map<String, dynamic>) continue;
        final code = raw['taskCode'];
        final period = raw['periodStart'];
        if (code is String && period is String) {
          claimed.add('$code:$period');
        }
      }
    } catch (error, stackTrace) {
      debugPrint('Tasks claims loading error: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    List<Map<String, dynamic>> autoRewards = const [];
    try {
      final pending = await ApiClient.instance.getPendingAutoTaskRewards(userId);
      final rawRewards = pending['rewards'];
      if (rawRewards is List) {
        autoRewards = rawRewards
            .whereType<Map<String, dynamic>>()
            .toList(growable: false);
        for (final reward in autoRewards) {
          final code = reward['taskCode'];
          final period = reward['periodStart'];
          if (code is String && period is String) {
            claimed.add('$code:$period');
          }
        }
      }
    } catch (error, stackTrace) {
      debugPrint('Tasks automatic reward notice loading error: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    if (!current()) return;
    setState(() {
      _claimedTaskIds
        ..clear()
        ..addAll(claimed);
      _isLoadingClaims = false;
    });

    // Scheduler-collected rewards can already be in the database before the
    // player opens this screen, so refresh based on the pending notice too.
    if (newlyCollectedCount > 0 || autoRewards.isNotEmpty) {
      await _refreshAfterAutomaticCollection(userId);
    }

    if (autoRewards.isNotEmpty && current() && !_autoCollectionNoticeOpen) {
      _autoCollectionNoticeOpen = true;
      try {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => _AutoCollectedRewardsDialog(
            rewards: autoRewards,
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        );

        if (current()) {
          try {
            await ApiClient.instance.acknowledgeAutoTaskRewards(userId);
          } catch (error, stackTrace) {
            // Keep the notice pending on the server if acknowledgement fails.
            debugPrint('Tasks automatic reward acknowledgement failed: $error');
            debugPrintStack(stackTrace: stackTrace);
          }
        }
      } finally {
        _autoCollectionNoticeOpen = false;
      }
    }
  }

  Future<void> _refreshAfterAutomaticCollection(int userId) async {
    if (!mounted || widget.userId != userId) return;
    try {
      final freshInventory = await BonusInventoryService.instance.refresh(userId);
      if (mounted && widget.userId == userId) {
        setState(() {
          _inventory = freshInventory;
          _isLoadingWallet = false;
        });
      }
    } catch (error, stackTrace) {
      debugPrint('Tasks auto-collected inventory refresh error: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    try {
      await widget.onRewardsUpdated();
    } catch (error, stackTrace) {
      debugPrint('Tasks auto-collected balance refresh error: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> _claimTask({
    required String taskCode,
    required DateTime periodStart,
    required String successMessage,
  }) async {
    final periodKey = DailySteps.dateKey(periodStart);
    final claimKey = '$taskCode:$periodKey';
    if (_isLoadingClaims ||
        _claimedTaskIds.contains(claimKey) ||
        _claimingTaskIds.contains(claimKey)) {
      return;
    }

    final userId = widget.userId;
    setState(() => _claimingTaskIds.add(claimKey));

    try {
      if (ApiClient.instance.currentUser?.id != userId ||
          !await ApiClient.instance.verifyOnline(userId)) {
        throw const ApiException('Для получения награды необходимо подключение к серверу.');
      }

      // The server checks its own daily_steps table. Flush any pending local
      // step totals first, then let the backend validate the task.
      final synchronized = await StepSyncRuntime.run(
        userId,
        refreshBalance: true,
      );
      if (!synchronized) {
        throw const ApiException(
          'Не удалось синхронизировать шаги. Проверь подключение и попробуй ещё раз.',
        );
      }

      final result = await ApiClient.instance.claimTaskReward(
        userId: userId,
        taskCode: taskCode,
        periodStart: periodKey,
        dailyGoal: _effectiveDailyGoal,
      );
      if (!mounted || widget.userId != userId) return;

      setState(() => _claimedTaskIds.add(claimKey));

      // The claim is already committed on the backend. A cache refresh failure
      // must not turn a successful claim into a misleading failure message.
      try {
        final freshInventory = await BonusInventoryService.instance.refresh(userId);
        if (mounted && widget.userId == userId) {
          setState(() {
            _inventory = freshInventory;
            _isLoadingWallet = false;
          });
        }
      } catch (error, stackTrace) {
        debugPrint('Tasks reward inventory refresh error: $error');
        debugPrintStack(stackTrace: stackTrace);
      }

      try {
        await widget.onRewardsUpdated();
      } catch (error, stackTrace) {
        debugPrint('Tasks reward balance refresh error: $error');
        debugPrintStack(stackTrace: stackTrace);
      }

      if (!mounted || widget.userId != userId) return;
      final alreadyClaimed = result['alreadyClaimed'] == true;
      _showMessage(
        alreadyClaimed ? 'Эта награда уже была получена.' : successMessage,
      );
    } on ApiException catch (error) {
      if (!mounted || widget.userId != userId) return;
      final message = switch (error.statusCode) {
        409 when error.message.contains('TASK_NOT_COMPLETED') =>
          'Сервер пока не подтвердил выполнение. Проверь синхронизацию шагов и попробуй снова.',
        409 when error.message.contains('TASK_PERIOD_EXPIRED') =>
          'Срок получения этой награды уже закончился.',
        _ => error.message,
      };
      _showMessage(message);
    } catch (error, stackTrace) {
      debugPrint('Task reward claim error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted && widget.userId == userId) {
        _showMessage('Не удалось получить награду. Попробуй ещё раз.');
      }
    } finally {
      if (mounted) setState(() => _claimingTaskIds.remove(claimKey));
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: const TextStyle(
              color: Color(0xFF073326),
              fontWeight: FontWeight.w700,
            ),
          ),
          backgroundColor: const Color(0xFF48DCA6),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
      );
  }

  DateTime get _today =>
      _dateOnly(_inventory?.today() ?? GameClock.todayDate());

  DateTime _dateOnly(DateTime value) =>
      DateTime.utc(value.year, value.month, value.day);

  DateTime get _weekStart => _today.subtract(Duration(days: _today.weekday - 1));

  String get _todayKey => DailySteps.dateKey(_today);

  String get _weekKey => DailySteps.dateKey(_weekStart);


  int get _effectiveDailyGoal =>
      widget.dailyGoal >= 5000 && widget.dailyGoal <= 15000 &&
              widget.dailyGoal % 500 == 0
          ? widget.dailyGoal
          : 10000;

  Map<String, int> get _countsByDay {
    final counts = <String, int>{
      for (final day in _history) day.date: day.count,
    };
    final savedToday = counts[_todayKey] ?? 0;
    counts[_todayKey] = savedToday > widget.stepsToday
        ? savedToday
        : widget.stepsToday;
    return counts;
  }

  int get _effectiveTodaySteps => _countsByDay[_todayKey] ?? widget.stepsToday;

  int get _weeklySteps {
    final counts = _countsByDay;
    var total = 0;
    var day = _weekStart;
    while (!day.isAfter(_today)) {
      total += counts[DailySteps.dateKey(day)] ?? 0;
      day = day.add(const Duration(days: 1));
    }
    return total;
  }

  int get _weeklyGoalDays {
    final counts = _countsByDay;
    var completed = 0;
    var day = _weekStart;
    while (!day.isAfter(_today)) {
      if ((counts[DailySteps.dateKey(day)] ?? 0) >= _effectiveDailyGoal) {
        completed++;
      }
      day = day.add(const Duration(days: 1));
    }
    return completed;
  }

  double get _todayDistance => _effectiveTodaySteps * _stepLengthCm / 100000;

  int get _estimatedActiveMinutes =>
      (_effectiveTodaySteps / _activeStepsPerMinute).round();

  double get _weeklyDistance => _weeklySteps * _stepLengthCm / 100000;

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 1, 2, 12),
      child: Row(
        children: [
          _TaskHeaderAction(
            icon: const _TaskInventoryIcon(),
            tooltip: 'Инвентарь',
            onPressed: widget.onInventoryPressed,
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Задания',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _TaskColors.text,
                    fontSize: 21,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 18,
                      height: 1,
                      color: _TaskColors.gold.withValues(alpha: 0.8),
                    ),
                    const SizedBox(width: 7),
                    const Text(
                      'ТВОЙ ПУТЬ К ПРИКЛЮЧЕНИЮ',
                      style: TextStyle(
                        color: _TaskColors.secondary,
                        fontSize: 7,
                        letterSpacing: 1.05,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Container(
                      width: 18,
                      height: 1,
                      color: _TaskColors.gold.withValues(alpha: 0.8),
                    ),
                  ],
                ),
              ],
            ),
          ),
          _TaskHeaderAction(
            icon: const _TaskProfileIcon(),
            tooltip: 'Профиль',
            onPressed: widget.onProfilePressed,
          ),
        ],
      ),
    );
  }

  Widget _buildDailySection() {
    final goal = _effectiveDailyGoal;
    final steps = _effectiveTodaySteps;
    final activeMinutes = _estimatedActiveMinutes;
    final distance = _todayDistance;

    return _TaskSection(
      icon: Icons.assignment_outlined,
      title: 'Ежедневные',
      subtitle: 'Задания обновляются каждый день',
      children: [
        _TaskProgressCard(
          icon: Icons.directions_walk_rounded,
          title: 'Выполнить ежедневную цель',
          description: 'Немного активности каждый день',
          reward: '+5',
          rewardCaption: 'очков обмена',
          progress: steps / goal,
          progressLabel: '${_formatInteger(steps)} / ${_formatInteger(goal)} шагов',
          claimed: _claimedTaskIds.contains('daily_goal:$_todayKey'),
          claiming: _isLoadingClaims || _claimingTaskIds.contains('daily_goal:$_todayKey'),
          onClaim: () => _claimTask(
            taskCode: 'daily_goal',
            periodStart: _today,
            successMessage: 'Получено: +5 очков обмена',
          ),
        ),
        _TaskProgressCard(
          icon: Icons.schedule_rounded,
          title: 'Время для прогулки',
          description: 'Провести активное время не менее 20 минут',
          reward: '×1,5',
          rewardCaption: 'модификатор',
          progress: activeMinutes / _activeMinutesGoal,
          progressLabel: '$activeMinutes / $_activeMinutesGoal минут · оценка по шагам',
          claimed: _claimedTaskIds.contains('walking_time:$_todayKey'),
          claiming: _isLoadingClaims || _claimingTaskIds.contains('walking_time:$_todayKey'),
          onClaim: () => _claimTask(
            taskCode: 'walking_time',
            periodStart: _today,
            successMessage: 'Получен модификатор ×1,5. Он уже в инвентаре.',
          ),
        ),
        _TaskProgressCard(
          icon: Icons.place_outlined,
          title: 'Короткий маршрут',
          description: 'Пройти 1 км за день',
          reward: '+8',
          rewardCaption: 'очков обмена',
          progress: distance / _dailyRouteGoal,
          progressLabel: '${_formatDecimal(distance)} / 1 км',
          claimed: _claimedTaskIds.contains('short_route:$_todayKey'),
          claiming: _isLoadingClaims || _claimingTaskIds.contains('short_route:$_todayKey'),
          onClaim: () => _claimTask(
            taskCode: 'short_route',
            periodStart: _today,
            successMessage: 'Получено: +8 очков обмена',
          ),
        ),
      ],
    );
  }

  Widget _buildWeeklySection() {
    final weeklyDistance = _weeklyDistance;
    final goalDays = _weeklyGoalDays;

    return _TaskSection(
      icon: Icons.flag_outlined,
      title: 'Недельные испытания',
      subtitle: 'Новые цели на этой неделе',
      children: [
        _TaskProgressCard(
          icon: Icons.directions_walk_rounded,
          title: 'Исследователь',
          description: 'Пройди 25 км за неделю',
          reward: 'Заморозка ×1',
          rewardCaption: 'бонус',
          progress: weeklyDistance / _weeklyDistanceGoal,
          progressLabel: '${_formatDecimal(weeklyDistance)} / 25 км',
          claimed: _claimedTaskIds.contains('researcher:$_weekKey'),
          claiming: _isLoadingClaims || _claimingTaskIds.contains('researcher:$_weekKey'),
          onClaim: () => _claimTask(
            taskCode: 'researcher',
            periodStart: _weekStart,
            successMessage: 'Получена заморозка серии. Она уже в инвентаре.',
          ),
        ),
        _TaskProgressCard(
          icon: Icons.track_changes_rounded,
          title: 'Постоянство',
          description: 'Выполни дневную цель 4 раза',
          reward: '+30',
          rewardCaption: 'очков обмена',
          progress: goalDays / _consistencyGoal,
          progressLabel: '$goalDays / $_consistencyGoal дней',
          claimed: _claimedTaskIds.contains('consistency:$_weekKey'),
          claiming: _isLoadingClaims || _claimingTaskIds.contains('consistency:$_weekKey'),
          onClaim: () => _claimTask(
            taskCode: 'consistency',
            periodStart: _weekStart,
            successMessage: 'Получено: +30 очков обмена',
          ),
        ),
      ],
    );
  }

  Widget _buildWalletSummary() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _TaskColors.surfaceDeep,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _TaskColors.border.withValues(alpha: 0.75)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _WalletValue(
              icon: Icons.stars_rounded,
              label: 'Ресурс',
              value: widget.resourceBalance?.toString() ?? '—',
              color: _TaskColors.gold,
            ),
          ),
          _walletDivider(),
          Expanded(
            child: _WalletValue(
              icon: Icons.ac_unit_rounded,
              label: 'Заморозки',
              value: _isLoadingWallet ? '—' : _inventory?.freezes.toString() ?? '—',
              color: _TaskColors.mint,
            ),
          ),
          _walletDivider(),
          Expanded(
            child: _WalletValue(
              icon: Icons.bolt_rounded,
              label: 'Модификаторы',
              value: _isLoadingWallet ? '—' : _inventory?.multipliers.toString() ?? '—',
              color: _TaskColors.gold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _walletDivider() => Container(
        width: 1,
        height: 32,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        color: _TaskColors.border,
      );

  /// Показывает три контрольные точки относительно текущего прогресса:
  /// последнюю пройденную, ближайшую следующую и точку после неё.
  /// Если квест уже завершён, оставляет на экране последние три пройденные
  /// точки. Список [points] уже отсортирован по pointOrder в RouteSnapshot.
  List<JourneyPoint> _mainQuestMilestones(
    List<JourneyPoint> points,
    RouteProjection projection,
  ) {
    if (points.isEmpty) return const [];

    var previousReachedIndex = -1;
    var nextUpcomingIndex = -1;

    for (var index = 0; index < points.length; index++) {
      if (projection.reached(points[index])) {
        previousReachedIndex = index;
      } else if (nextUpcomingIndex == -1) {
        nextUpcomingIndex = index;
      }
    }

    // Маршрут завершён: показываем последние три контрольные точки.
    if (nextUpcomingIndex == -1) {
      final start = points.length > 3 ? points.length - 3 : 0;
      return points.sublist(start);
    }

    final result = <JourneyPoint>[];

    // Последняя пройденная точка.
    if (previousReachedIndex >= 0) {
      result.add(points[previousReachedIndex]);
    }

    // Ближайшая следующая точка и ещё одна после неё.
    result.add(points[nextUpcomingIndex]);
    if (nextUpcomingIndex + 1 < points.length) {
      result.add(points[nextUpcomingIndex + 1]);
    }

    // В начале маршрута, если ещё нет пройденных точек, показываем
    // ближайшие доступные этапы, не помечая их как пройденные.
    if (result.length < 3 && previousReachedIndex == -1) {
      final followingIndex = nextUpcomingIndex + 2;
      if (followingIndex < points.length) {
        result.add(points[followingIndex]);
      }
    }

    return result;
  }

  Widget _buildJourneyLoadingCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _TaskColors.section,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _TaskColors.border.withValues(alpha: 0.9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'ОСНОВНОЙ КВЕСТ',
            style: TextStyle(
              color: _TaskColors.mintBright,
              fontSize: 9,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            _isLoadingMainQuest
                ? 'Загружаем твой маршрут…'
                : _mainQuestError ?? 'Основной квест пока недоступен.',
            style: const TextStyle(
              color: _TaskColors.secondary,
              fontSize: 11,
              height: 1.4,
            ),
          ),
          if (_isLoadingMainQuest) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(
              minHeight: 4,
              color: _TaskColors.mint,
              backgroundColor: _TaskColors.track,
            ),
          ] else ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => unawaited(_refreshMainQuest(network: true)),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Обновить'),
                style: TextButton.styleFrom(foregroundColor: _TaskColors.mintBright),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildJourneyCard() {
    final state = _mainQuestState;
    if (state == null) return _buildJourneyLoadingCard();

    final projection = state.projection;
    final route = projection.route;
    final points = state.snapshot.pointsFor(route.id);
    if (points.isEmpty) return _buildJourneyLoadingCard();

    final milestones = _mainQuestMilestones(points, projection);
    final progressDistance = projection.distance
        .clamp(0.0, route.totalDistance)
        .toDouble();
    final progress = (progressDistance / route.totalDistance)
        .clamp(0.0, 1.0)
        .toDouble();
    final visitedCount = points.where(projection.reached).length;
    final nextMilestoneIndex = milestones.indexWhere(
      (point) => !projection.reached(point),
    );

    JourneyPoint? nextPoint;
    for (final point in points) {
      if (!projection.reached(point)) {
        nextPoint = point;
        break;
      }
    }

    final coverPath = route.coverImageUrl != null &&
            route.coverImageUrl!.startsWith('assets/')
        ? route.coverImageUrl!
        : 'assets/routes/mount_doom.png';

    String milestoneDescription(int index, JourneyPoint point) {
      if (projection.reached(point)) {
        return point.confirmed
            ? 'Посещено · ${_formatDecimal(point.distanceFromStart)} км'
            : 'Достигнуто предварительно · ожидается синхронизация';
      }
      if (index == nextMilestoneIndex) {
        final remaining = (point.distanceFromStart - progressDistance)
            .clamp(0.0, route.totalDistance)
            .toDouble();
        return 'Следующая цель · осталось ${_formatDecimal(remaining)} км';
      }
      return 'Впереди · ${_formatDecimal(point.distanceFromStart)} км от начала';
    }

    _JourneyStageState milestoneState(int index, JourneyPoint point) {
      if (projection.reached(point)) return _JourneyStageState.completed;
      if (index == nextMilestoneIndex) return _JourneyStageState.active;
      return _JourneyStageState.locked;
    }

    final progressNote = projection.selectionUncertain
        ? 'Выбор маршрута ещё не подтверждён сервером. Пока показываем последний надёжный прогресс.'
        : _mainQuestStale
            ? 'Показан сохранённый прогресс. При подключении он будет сверён с сервером.'
            : projection.provisional
                ? 'Предварительный прогресс включает ещё не синхронизированные шаги.'
                : 'Прогресс основного квеста обновляется по твоим шагам.';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _TaskColors.section,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _TaskColors.border.withValues(alpha: 0.9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: SizedBox(
              height: 132,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(
                    coverPath,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Image.asset(
                      'assets/routes/location_placeholder.png',
                      fit: BoxFit.cover,
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          Color(0xE6071713),
                          Color(0xA6071713),
                          Color(0x16071713),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          route.completed
                              ? 'ОСНОВНОЙ КВЕСТ · ЗАВЕРШЁН'
                              : 'ОСНОВНОЙ КВЕСТ',
                          style: const TextStyle(
                            color: _TaskColors.mintBright,
                            fontSize: 9,
                            letterSpacing: 0.8,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          route.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            height: 1.1,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (route.description?.trim().isNotEmpty == true) ...[
                          const SizedBox(height: 4),
                          Text(
                            route.description!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFD4E0D9),
                              fontSize: 10,
                              height: 1.25,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Прогресс основного квеста',
            style: TextStyle(color: _TaskColors.secondary, fontSize: 10),
          ),
          const SizedBox(height: 5),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  '${_formatDecimal(progressDistance)} / ${_formatInteger(route.totalDistance.round())} км',
                  style: const TextStyle(
                    color: _TaskColors.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${(progress * 100).round()}%',
                style: const TextStyle(
                  color: _TaskColors.mintBright,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          _TaskProgressBar(value: progress, height: 7),
          const SizedBox(height: 6),
          Text(
            'Посещено точек: $visitedCount из ${points.length}',
            style: const TextStyle(color: _TaskColors.muted, fontSize: 10),
          ),
          const SizedBox(height: 15),
          const Text(
            'КЛЮЧЕВЫЕ ТОЧКИ ПУТИ',
            style: TextStyle(
              color: _TaskColors.secondary,
              fontSize: 9,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          for (var index = 0; index < milestones.length; index++)
            _JourneyStage(
              title: milestones[index].name,
              description: milestoneDescription(index, milestones[index]),
              state: milestoneState(index, milestones[index]),
              isLast: index == milestones.length - 1,
            ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            decoration: BoxDecoration(
              color: _TaskColors.surfaceDeep,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _TaskColors.border.withValues(alpha: 0.9),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.near_me_rounded,
                  color: _TaskColors.mintBright,
                  size: 27,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    nextPoint == null
                        ? 'Все контрольные точки пройдены. Основной квест завершён.'
                        : 'Следующая остановка: ${nextPoint.name}. Осталось ${_formatDecimal((nextPoint.distanceFromStart - progressDistance).clamp(0.0, route.totalDistance).toDouble())} км.',
                    style: const TextStyle(
                      color: _TaskColors.secondary,
                      fontSize: 10,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 9),
          _TaskInfoCallout(message: progressNote),
          if (_mainQuestError != null) ...[
            const SizedBox(height: 6),
            _TaskInfoCallout(message: _mainQuestError!),
          ],
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: widget.onOpenRoutesPressed,
              icon: const Icon(Icons.map_outlined, size: 17),
              label: const Text('Открыть карту путешествия'),
              style: TextButton.styleFrom(
                foregroundColor: _TaskColors.mintBright,
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final historyBusy = _isLoadingHistory && _history.isEmpty;

    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
      child: ListView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(13, 12, 13, 24),
        children: [
          _buildTopBar(),
          _buildWalletSummary(),
          const SizedBox(height: 12),
          _buildDailySection(),
          const SizedBox(height: 8),
          const _TaskInfoCallout(
            message: 'Получение наград за задания временно недоступно до подключения серверной системы заданий.',
          ),
          const SizedBox(height: 11),
          _buildWeeklySection(),
          const SizedBox(height: 13),
          _buildJourneyCard(),
          if (historyBusy) ...[
            const SizedBox(height: 12),
            const Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: _TaskColors.mint,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TaskHeaderAction extends StatelessWidget {
  const _TaskHeaderAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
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
      ),
    );
  }
}

/// The same backpack-and-lock artwork used by the home screen header.
class _TaskInventoryIcon extends StatelessWidget {
  const _TaskInventoryIcon();

  @override
  Widget build(BuildContext context) {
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

/// The same custom-drawn profile outline used by the home screen header.
class _TaskProfileIcon extends StatelessWidget {
  const _TaskProfileIcon();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(30, 30),
      painter: _TaskProfileIconPainter(),
    );
  }
}

class _TaskProfileIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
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
  bool shouldRepaint(covariant _TaskProfileIconPainter oldDelegate) => false;
}

class _TaskInfoCallout extends StatelessWidget {
  const _TaskInfoCallout({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      decoration: BoxDecoration(
        color: _TaskColors.surfaceDeep,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: _TaskColors.border.withValues(alpha: 0.9),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 27,
            height: 27,
            decoration: BoxDecoration(
              color: _TaskColors.iconBackground,
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(
              Icons.help_outline_rounded,
              color: _TaskColors.mintBright,
              size: 17,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: _TaskColors.secondary,
                fontSize: 9,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskSection extends StatelessWidget {
  const _TaskSection({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: _TaskColors.section,
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: _TaskColors.border.withValues(alpha: 0.9)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(3, 2, 3, 9),
            child: Row(
              children: [
                Container(
                  width: 35,
                  height: 35,
                  decoration: BoxDecoration(
                    color: _TaskColors.iconBackground,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, color: _TaskColors.mint, size: 19),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: _TaskColors.text,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: _TaskColors.secondary,
                          fontSize: 9,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (var index = 0; index < children.length; index++) ...[
            if (index > 0) const SizedBox(height: 8),
            children[index],
          ],
        ],
      ),
    );
  }
}

class _TaskProgressCard extends StatelessWidget {
  const _TaskProgressCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.reward,
    required this.rewardCaption,
    required this.progress,
    required this.progressLabel,
    required this.claimed,
    required this.claiming,
    required this.onClaim,
  });

  final IconData icon;
  final String title;
  final String description;
  final String reward;
  final String rewardCaption;
  final double progress;
  final String progressLabel;
  final bool claimed;
  final bool claiming;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) {
    final isComplete = progress >= 1;
    final canClaim = isComplete && !claimed;

    // Gold is reserved only for completed tasks with an unclaimed reward.
    // Claimed tasks remain visible, but use the subdued treatment from the design.
    final cardColor = claimed
        ? _TaskColors.claimedCard
        : canClaim
            ? _TaskColors.goldCard
            : _TaskColors.card;
    final borderColor = claimed
        ? _TaskColors.claimedBorder
        : canClaim
            ? _TaskColors.goldBorder
            : _TaskColors.border;
    final progressColor = claimed
        ? _TaskColors.claimedProgress
        : canClaim
            ? _TaskColors.gold
            : _TaskColors.mint;
    final iconBackgroundColor = claimed
        ? _TaskColors.claimedIconBackground
        : canClaim
            ? _TaskColors.goldIcon
            : _TaskColors.iconBackground;
    final iconColor = claimed
        ? _TaskColors.claimedAccent
        : canClaim
            ? _TaskColors.gold
            : _TaskColors.mint;
    final titleColor = claimed ? _TaskColors.claimedText : _TaskColors.text;
    final secondaryColor = claimed
        ? _TaskColors.claimedSecondary
        : _TaskColors.secondary;
    final rewardColor = claimed
        ? _TaskColors.claimedAccent
        : canClaim
            ? _TaskColors.gold
            : _TaskColors.mint;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: borderColor, width: canClaim ? 1.2 : 0.8),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 37,
                height: 37,
                decoration: BoxDecoration(
                  color: iconBackgroundColor,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: titleColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: secondaryColor,
                          fontSize: 8.5,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    reward,
                    style: TextStyle(
                      color: rewardColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    rewardCaption,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: secondaryColor,
                      fontSize: 7.5,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      progressLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: secondaryColor,
                        fontSize: 8,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _TaskProgressBar(value: progress, color: progressColor),
                  ],
                ),
              ),
              const SizedBox(width: 9),
              _buildStatus(canClaim),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatus(bool canClaim) {
    if (claimed) {
      return const _TaskStatusChip(
        label: 'Получено',
        icon: Icons.check_rounded,
        completed: true,
      );
    }
    if (!canClaim) {
      return const _TaskStatusChip(label: 'В процессе');
    }
    return SizedBox(
      height: 31,
      child: ElevatedButton(
        onPressed: claiming ? null : onClaim,
        style: ElevatedButton.styleFrom(
          backgroundColor: _TaskColors.gold,
          foregroundColor: const Color(0xFF173023),
          disabledBackgroundColor: _TaskColors.gold.withValues(alpha: 0.55),
          disabledForegroundColor: const Color(0xFF173023).withValues(alpha: 0.7),
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          textStyle: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800),
        ),
        child: claiming
            ? const SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator(
                  strokeWidth: 1.7,
                  color: Color(0xFF173023),
                ),
              )
            : const Text('Забрать'),
      ),
    );
  }
}

class _TaskStatusChip extends StatelessWidget {
  const _TaskStatusChip({
    required this.label,
    this.icon,
    this.completed = false,
  });

  final String label;
  final IconData? icon;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 29,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: completed ? _TaskColors.iconBackground : _TaskColors.surfaceDeep,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (completed) ...[
            Icon(icon ?? Icons.check_rounded, color: _TaskColors.mint, size: 13),
            const SizedBox(width: 4),
          ] else ...[
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                color: _TaskColors.mint,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: completed ? _TaskColors.mintBright : _TaskColors.secondary,
              fontSize: 8,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskProgressBar extends StatelessWidget {
  const _TaskProgressBar({
    required this.value,
    this.color = _TaskColors.mint,
    this.height = 5,
  });

  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: LinearProgressIndicator(
        value: value.clamp(0.0, 1.0).toDouble(),
        minHeight: height,
        backgroundColor: _TaskColors.track,
        valueColor: AlwaysStoppedAnimation<Color>(color),
      ),
    );
  }
}

class _WalletValue extends StatelessWidget {
  const _WalletValue({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, color: color, size: 15),
        const SizedBox(width: 5),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value,
                style: const TextStyle(
                  color: _TaskColors.text,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _TaskColors.secondary,
                  fontSize: 7,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

enum _JourneyStageState { completed, active, locked }

class _JourneyStage extends StatelessWidget {
  const _JourneyStage({
    required this.title,
    required this.description,
    required this.state,
    this.isLast = false,
  });

  final String title;
  final String description;
  final _JourneyStageState state;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final color = switch (state) {
      _JourneyStageState.completed => _TaskColors.mint,
      _JourneyStageState.active => _TaskColors.mint,
      _JourneyStageState.locked => _TaskColors.muted,
    };

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 17,
                  height: 17,
                  decoration: BoxDecoration(
                    color: state == _JourneyStageState.completed
                        ? _TaskColors.mint
                        : state == _JourneyStageState.active
                            ? _TaskColors.iconBackground
                            : _TaskColors.muted.withValues(alpha: 0.25),
                    shape: BoxShape.circle,
                    border: state == _JourneyStageState.active
                        ? Border.all(color: _TaskColors.mint, width: 2)
                        : null,
                  ),
                  child: state == _JourneyStageState.completed
                      ? const Icon(Icons.check_rounded, color: Color(0xFF073326), size: 13)
                      : state == _JourneyStageState.active
                          ? Center(
                              child: Container(
                                width: 6,
                                height: 6,
                                decoration: const BoxDecoration(
                                  color: _TaskColors.mint,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            )
                          : null,
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      color: state == _JourneyStageState.completed
                          ? _TaskColors.mint.withValues(alpha: 0.55)
                          : _TaskColors.border,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: state == _JourneyStageState.locked
                          ? _TaskColors.muted
                          : _TaskColors.text,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    description,
                    style: TextStyle(
                      color: state == _JourneyStageState.locked
                          ? _TaskColors.muted
                          : _TaskColors.mint,
                      fontSize: 8,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AutoCollectedRewardsDialog extends StatelessWidget {
  const _AutoCollectedRewardsDialog({
    required this.rewards,
    required this.onClose,
  });

  final List<Map<String, dynamic>> rewards;
  final VoidCallback onClose;

  static const _background = Color(0xFF08271E);
  static const _border = Color(0xFF285C48);
  static const _mint = Color(0xFF48DCA6);
  static const _gold = Color(0xFFE0AE58);
  static const _text = Color(0xFFF0F7F2);
  static const _muted = Color(0xFFA8BEB3);

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 390, maxHeight: 620),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: _background,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: _border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 28,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.auto_awesome_rounded, color: _gold, size: 31),
              const SizedBox(height: 10),
              const Text(
                'НАГРАДЫ СОБРАНЫ',
                style: TextStyle(
                  color: _gold,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(height: 7),
              const Text(
                'Мы забрали их за тебя!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _text,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 5),
              const Text(
                'Ты выполнил задания, но не успел забрать награды. Они уже начислены.',
                textAlign: TextAlign.center,
                style: TextStyle(color: _muted, fontSize: 11, height: 1.4),
              ),
              const SizedBox(height: 15),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final reward in rewards)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _AutoCollectedRewardRow(reward: reward),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 9),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: onClose,
                  style: FilledButton.styleFrom(
                    backgroundColor: _mint,
                    foregroundColor: const Color(0xFF073326),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Отлично',
                    style: TextStyle(fontWeight: FontWeight.w800),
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

class _AutoCollectedRewardRow extends StatelessWidget {
  const _AutoCollectedRewardRow({required this.reward});

  final Map<String, dynamic> reward;

  String get _taskTitle => switch (reward['taskCode']) {
        'daily_goal' => 'Выполнить ежедневную цель',
        'walking_time' => 'Время для прогулки',
        'short_route' => 'Короткий маршрут',
        'researcher' => 'Исследователь',
        'consistency' => 'Постоянство',
        _ => 'Задание',
      };

  String get _rewardTitle {
    if (reward['rewardType'] == 'resource') {
      final amount = reward['resourceAmount'];
      return '+${amount is num ? amount.toInt() : 0} ОО';
    }
    return switch (reward['bonusCode']) {
      'MULTIPLIER_15_1D' => 'Модификатор ×1,5',
      'STREAK_FREEZE' => 'Заморозка серии ×1',
      _ => 'Бонус добавлен в инвентарь',
    };
  }

  String? get _periodLabel {
    final value = reward['periodStart'];
    if (value is! String) return null;
    final date = DateTime.tryParse(value);
    if (date == null) return null;
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day.$month.${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final period = _periodLabel;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF103B2F),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF285C48)),
      ),
      child: Row(
        children: [
          const CircleAvatar(
            radius: 16,
            backgroundColor: Color(0xFF244C3D),
            child: Icon(Icons.card_giftcard_rounded, color: Color(0xFF48DCA6), size: 17),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _taskTitle,
                  style: const TextStyle(
                    color: Color(0xFFF0F7F2),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (period != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    period,
                    style: const TextStyle(color: Color(0xFFA8BEB3), fontSize: 9),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _rewardTitle,
            textAlign: TextAlign.end,
            style: const TextStyle(
              color: Color(0xFFE0AE58),
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskColors {
  static const section = Color(0xFF103A2F);
  static const surfaceDeep = Color(0xFF092A21);
  static const surfaceLight = Color(0xFF174638);
  static const card = Color(0xFF174437);
  static const iconBackground = Color(0xFF205441);
  static const track = Color(0xFF285846);
  static const border = Color(0xFF285C48);
  static const mint = Color(0xFF48DCA6);
  static const mintBright = Color(0xFF8EEBC2);
  static const gold = Color(0xFFE0AE58);
  static const goldCard = Color(0xFF302B1D);
  static const goldIcon = Color(0xFF49391F);
  static const goldBorder = Color(0xFFB0843D);
  static const claimedCard = Color(0xFF133E32);
  static const claimedBorder = Color(0xFF244E40);
  static const claimedIconBackground = Color(0xFF194638);
  static const claimedStatusBackground = Color(0xFF153B30);
  static const claimedText = Color(0xFF82988D);
  static const claimedSecondary = Color(0xFF6F897D);
  static const claimedAccent = Color(0xFF6D8B7D);
  static const claimedProgress = Color(0xFF567266);
  static const text = Color(0xFFF0F7F2);
  static const secondary = Color(0xFFA8BEB3);
  static const muted = Color(0xFF728D80);
}

String _formatInteger(int value) {
  final string = value.toString();
  final result = StringBuffer();
  for (var index = 0; index < string.length; index++) {
    if (index > 0 && (string.length - index) % 3 == 0) result.write(' ');
    result.write(string[index]);
  }
  return result.toString();
}

String _formatDecimal(double value) =>
    value.toStringAsFixed(1).replaceAll('.', ',');
