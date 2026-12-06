import 'package:flutter/material.dart';

import '../../profile/widgets/profile_background_painter.dart';
import '../../step_tracking/models/daily_steps.dart';
import '../../step_tracking/repositories/step_repository.dart';
import '../services/task_rewards_store.dart';

class TasksScreen extends StatefulWidget {
  const TasksScreen({
    super.key,
    required this.userId,
    required this.stepsToday,
    required this.dailyGoal,
    required this.onInventoryPressed,
    required this.onProfilePressed,
  });

  final int userId;
  final int stepsToday;
  final int dailyGoal;
  final VoidCallback onInventoryPressed;
  final VoidCallback onProfilePressed;

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  static const int _stepsPerKilometer = 1200;
  static const int _activeStepsPerMinute = 91;
  static const double _weeklyDistanceGoal = 25;
  static const double _dailyRouteGoal = 1;
  static const int _activeMinutesGoal = 20;
  static const int _consistencyGoal = 4;
  static const double _journeyDistanceGoal = 112;

  List<DailySteps> _history = const [];
  TaskRewardWallet _wallet = const TaskRewardWallet();
  final Set<String> _claimingIds = <String>{};
  bool _isLoadingHistory = true;
  bool _isLoadingWallet = true;
  String? _historyError;
  int _historyRequest = 0;
  int _walletRequest = 0;

  @override
  void initState() {
    super.initState();
    _reloadHistory();
    _loadWallet();
  }

  @override
  void didUpdateWidget(covariant TasksScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userId != oldWidget.userId) {
      setState(() {
        _history = const [];
        _wallet = const TaskRewardWallet();
        _claimingIds.clear();
        _isLoadingHistory = true;
        _isLoadingWallet = true;
      });
      _reloadHistory();
      _loadWallet();
    } else if (widget.stepsToday != oldWidget.stepsToday ||
        widget.dailyGoal != oldWidget.dailyGoal) {
      _reloadHistory();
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
    try {
      final wallet = await TaskRewardsStore.instance.load(userId);
      if (!mounted || request != _walletRequest) return;
      setState(() {
        _wallet = wallet;
        _isLoadingWallet = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Tasks wallet loading error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted || request != _walletRequest) return;
      setState(() => _isLoadingWallet = false);
    }
  }

  DateTime get _today => _dateOnly(DateTime.now());

  DateTime _dateOnly(DateTime value) => DateTime(value.year, value.month, value.day);

  DateTime get _weekStart => _today.subtract(Duration(days: _today.weekday - 1));

  String get _todayKey => DailySteps.dateKey(_today);

  String get _weekKey => DailySteps.dateKey(_weekStart);

  int get _effectiveDailyGoal => widget.dailyGoal > 0 ? widget.dailyGoal : 1;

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

  int get _lifetimeSteps {
    final todaySteps = _effectiveTodaySteps;
    return _history
            .where((day) => day.date != _todayKey)
            .fold<int>(0, (total, day) => total + day.count) +
        todaySteps;
  }

  double get _todayDistance => _effectiveTodaySteps / _stepsPerKilometer;

  int get _estimatedActiveMinutes =>
      (_effectiveTodaySteps / _activeStepsPerMinute).round();

  double get _weeklyDistance => _weeklySteps / _stepsPerKilometer;

  double get _journeyDistance => _lifetimeSteps / _stepsPerKilometer;

  Future<void> _claim({
    required String claimId,
    required String successMessage,
    int exchangePoints = 0,
    int freezes = 0,
    int walkMultipliers = 0,
  }) async {
    if (_wallet.hasClaimed(claimId) || _claimingIds.contains(claimId)) return;

    setState(() => _claimingIds.add(claimId));
    try {
      final wallet = await TaskRewardsStore.instance.claim(
        userId: widget.userId,
        claimId: claimId,
        exchangePoints: exchangePoints,
        freezes: freezes,
        walkMultipliers: walkMultipliers,
      );
      if (!mounted) return;
      setState(() => _wallet = wallet);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(successMessage),
            backgroundColor: _TaskColors.surfaceLight,
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (error, stackTrace) {
      debugPrint('Task reward claim error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Не удалось сохранить награду. Попробуй ещё раз.'),
            backgroundColor: Color(0xFF75453D),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } finally {
      if (mounted) setState(() => _claimingIds.remove(claimId));
    }
  }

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
          claimed: _wallet.hasClaimed('daily_goal:$_todayKey'),
          claiming: _claimingIds.contains('daily_goal:$_todayKey'),
          onClaim: () => _claim(
            claimId: 'daily_goal:$_todayKey',
            successMessage: 'Получено: +5 очков обмена',
            exchangePoints: 5,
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
          claimed: _wallet.hasClaimed('walking_time:$_todayKey'),
          claiming: _claimingIds.contains('walking_time:$_todayKey'),
          onClaim: () => _claim(
            claimId: 'walking_time:$_todayKey',
            successMessage: 'Получен модификатор ×1,5',
            walkMultipliers: 1,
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
          claimed: _wallet.hasClaimed('short_route:$_todayKey'),
          claiming: _claimingIds.contains('short_route:$_todayKey'),
          onClaim: () => _claim(
            claimId: 'short_route:$_todayKey',
            successMessage: 'Получено: +8 очков обмена',
            exchangePoints: 8,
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
          claimed: _wallet.hasClaimed('researcher:$_weekKey'),
          claiming: _claimingIds.contains('researcher:$_weekKey'),
          onClaim: () => _claim(
            claimId: 'researcher:$_weekKey',
            successMessage: 'Получена одна заморозка серии',
            freezes: 1,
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
          claimed: _wallet.hasClaimed('consistency:$_weekKey'),
          claiming: _claimingIds.contains('consistency:$_weekKey'),
          onClaim: () => _claim(
            claimId: 'consistency:$_weekKey',
            successMessage: 'Получено: +30 очков обмена',
            exchangePoints: 30,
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
              label: 'Очки обмена',
              value: _isLoadingWallet ? '—' : _wallet.exchangePoints.toString(),
              color: _TaskColors.gold,
            ),
          ),
          _walletDivider(),
          Expanded(
            child: _WalletValue(
              icon: Icons.ac_unit_rounded,
              label: 'Заморозки',
              value: _isLoadingWallet ? '—' : _wallet.freezes.toString(),
              color: _TaskColors.mint,
            ),
          ),
          _walletDivider(),
          Expanded(
            child: _WalletValue(
              icon: Icons.bolt_rounded,
              label: 'Модификаторы',
              value: _isLoadingWallet ? '—' : _wallet.walkMultipliers.toString(),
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

  Widget _buildJourneyCard() {
    final distance = _journeyDistance;
    final cappedDistance = distance.clamp(0.0, _journeyDistanceGoal).toDouble();
    final progress = cappedDistance / _journeyDistanceGoal;
    final firstStageComplete = distance >= 48;
    final secondStageComplete = distance >= _journeyDistanceGoal;
    final secondStageProgress = (distance - 48).clamp(0.0, 64.0).toDouble();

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
              height: 126,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const CustomPaint(
                    painter: ProfileBackgroundPainter(styleId: 'mountain_dawn'),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          Color(0xD9071713),
                          Color(0x8A071713),
                          Color(0x17071713),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: const [
                        Text(
                          'ГЛАВА III · ТУМАННЫЕ ЗЕМЛИ',
                          style: TextStyle(
                            color: _TaskColors.mintBright,
                            fontSize: 9,
                            letterSpacing: 0.7,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Путь к Роковой горе',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Через туманные земли к подножию древней горы',
                          style: TextStyle(
                            color: Color(0xFFD4E0D9),
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Общий прогресс путешествия',
            style: TextStyle(color: _TaskColors.secondary, fontSize: 10),
          ),
          const SizedBox(height: 5),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  '${_formatDecimal(cappedDistance)} / 112 км',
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
          const SizedBox(height: 18),
          const Text(
            'ЭТАПЫ ПУТИ',
            style: TextStyle(
              color: _TaskColors.secondary,
              fontSize: 9,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 11),
          _JourneyStage(
            title: 'Покинуть Зеленолесье',
            description: firstStageComplete
                ? 'Пройдено · 48 км'
                : 'В процессе · ${_formatDecimal(cappedDistance.clamp(0.0, 48.0).toDouble())} / 48 км',
            state: firstStageComplete
                ? _JourneyStageState.completed
                : _JourneyStageState.active,
          ),
          _JourneyStage(
            title: 'Пересечь Туманные земли',
            description: secondStageComplete
                ? 'Пройдено · 64 км'
                : firstStageComplete
                    ? 'В процессе · ${_formatDecimal(secondStageProgress)} / 64 км'
                    : 'Впереди · 64 км',
            state: secondStageComplete
                ? _JourneyStageState.completed
                : firstStageComplete
                    ? _JourneyStageState.active
                    : _JourneyStageState.locked,
          ),
          _JourneyStage(
            title: 'Достичь подножия горы',
            description: secondStageComplete
                ? 'Пройдено · 112 км'
                : 'Впереди · 112 км',
            state: secondStageComplete
                ? _JourneyStageState.completed
                : _JourneyStageState.locked,
            isLast: true,
          ),
          const SizedBox(height: 12),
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
                const _TreasureChestIcon(size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    secondStageComplete
                        ? 'Глава пройдена. Следующая экспедиция скоро откроется.'
                        : 'Следующая контрольная точка: новая локация и сундук путешественника',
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
          _TaskInfoCallout(
            message: _historyError != null
                ? 'Маршрут рассчитан по сохранённой истории шагов. $_historyError'
                : 'Дистанция строится по дневным итогам, сохранённым на этом устройстве.',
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
            message: 'Награды за выполненные задания можно забрать позже — они сохраняются до конца дня или недели.',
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

class _TreasureChestIcon extends StatelessWidget {
  const _TreasureChestIcon({this.size = 30});

  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _TreasureChestPainter(_TaskColors.mint),
    );
  }
}

class _TreasureChestPainter extends CustomPainter {
  const _TreasureChestPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 32;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color.withValues(alpha: 0.16);

    final lid = Path()
      ..moveTo(4.5 * scale, 12 * scale)
      ..quadraticBezierTo(5 * scale, 5 * scale, 16 * scale, 4.5 * scale)
      ..quadraticBezierTo(27 * scale, 5 * scale, 27.5 * scale, 12 * scale)
      ..lineTo(27.5 * scale, 14 * scale)
      ..lineTo(4.5 * scale, 14 * scale)
      ..close();
    canvas.drawPath(lid, fill);
    canvas.drawPath(lid, stroke);

    final body = RRect.fromRectAndRadius(
      Rect.fromLTRB(4.5 * scale, 13 * scale, 27.5 * scale, 27 * scale),
      Radius.circular(3 * scale),
    );
    canvas.drawRRect(body, fill);
    canvas.drawRRect(body, stroke);

    canvas.drawLine(
      Offset(4.8 * scale, 17 * scale),
      Offset(27.2 * scale, 17 * scale),
      stroke,
    );
    canvas.drawLine(
      Offset(10 * scale, 17.5 * scale),
      Offset(10 * scale, 26 * scale),
      stroke,
    );
    canvas.drawLine(
      Offset(22 * scale, 17.5 * scale),
      Offset(22 * scale, 26 * scale),
      stroke,
    );

    final latch = RRect.fromRectAndRadius(
      Rect.fromLTRB(13 * scale, 12 * scale, 19 * scale, 21 * scale),
      Radius.circular(1.8 * scale),
    );
    canvas.drawRRect(latch, Paint()..color = color);
    canvas.drawCircle(
      Offset(16 * scale, 16.5 * scale),
      0.9 * scale,
      Paint()..color = _TaskColors.surfaceDeep,
    );
    canvas.drawLine(
      Offset(16 * scale, 17.5 * scale),
      Offset(16 * scale, 19 * scale),
      Paint()
        ..color = _TaskColors.surfaceDeep
        ..strokeWidth = 1.1 * scale
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _TreasureChestPainter oldDelegate) =>
      oldDelegate.color != color;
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
          backgroundColor: _TaskColors.goldButton,
          foregroundColor: const Color(0xFFFFF1D9),
          disabledBackgroundColor: _TaskColors.goldButton.withValues(alpha: 0.55),
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          textStyle: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700),
        ),
        child: claiming
            ? const SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator(strokeWidth: 1.7, color: Colors.white),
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
  static const goldButton = Color(0xFF96682C);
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
