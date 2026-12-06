import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/network/api_client.dart';

import '../../step_tracking/models/daily_steps.dart';
import '../../step_tracking/repositories/step_repository.dart';
import '../../tasks/services/task_rewards_store.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({
    super.key,
    required this.userId,
    required this.onNavigateToTab,
    required this.onSettingsPressed,
  });

  final int userId;
  final ValueChanged<int> onNavigateToTab;
  final VoidCallback onSettingsPressed;

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  TaskRewardWallet _wallet = const TaskRewardWallet();
  bool _isLoading = true;
  bool _hasLoadError = false;
  double _journeyDistanceKm = 0;
  int _loadRevision = 0;

  @override
  void initState() {
    super.initState();
    _loadInventory();
  }

  @override
  void didUpdateWidget(covariant InventoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) _loadInventory();
  }

  Future<void> _loadInventory() async {
    final revision = ++_loadRevision;
    if (mounted) {
      setState(() {
        _isLoading = true;
        _hasLoadError = false;
      });
    }

    try {
      final walletFuture = TaskRewardsStore.instance.load(widget.userId);
      final historyFuture = StepRepository.instance.getAllDays(widget.userId);
      final results = await Future.wait<Object>([walletFuture, historyFuture]);
      if (!mounted || revision != _loadRevision) return;

      final wallet = results[0] as TaskRewardWallet;
      final days = results[1] as List<DailySteps>;
      final totalSteps = days.fold<int>(0, (sum, day) => sum + day.count);
      setState(() {
        _wallet = wallet;
        _journeyDistanceKm = totalSteps / 1200;
        _isLoading = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Inventory loading error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _isLoading = false;
        _hasLoadError = true;
      });
    }
  }

  Future<void> _openModifier(InventoryModifierItem item) async {
    if (_wallet.itemCount(item.id) <= 0) {
      _showMessage('Предмет пока не получен. Его можно заработать в заданиях.');
      return;
    }

    final online = await ApiClient.instance.verifyOnline(widget.userId);
    if (!mounted) return;
    if (!online) {
      _showMessage('Для назначения множителя необходимо подключение к серверу.');
      return;
    }
    final assigned = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (dialogContext) => _ModifierAssignmentDialog(
        userId: widget.userId,
        item: item,
        wallet: _wallet,
      ),
    );

    if (assigned == true) {
      await _loadInventory();
      if (mounted) _showMessage('Модификатор назначен. Отменить назначение нельзя.');
    }
  }

  Future<void> _showFreezeInfo() async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (dialogContext) => const _FreezeInfoDialog(),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: InventoryPalette.surfaceLight,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _navigate(int index) {
    Navigator.of(context).pop();
    widget.onNavigateToTab(index);
  }

  void _openSettings() {
    Navigator.of(context).pop();
    widget.onSettingsPressed();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: InventoryPalette.background,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarDividerColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: InventoryPalette.background,
        body: SafeArea(
          child: Container(
            margin: const EdgeInsets.fromLTRB(9, 7, 9, 7),
            decoration: BoxDecoration(
              color: InventoryPalette.panel,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: InventoryPalette.border, width: 1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.22),
                  blurRadius: 22,
                  offset: const Offset(0, 7),
                ),
              ],
            ),
            child: Column(
              children: [
                _buildHeader(),
                Expanded(
                  child: RefreshIndicator(
                    color: InventoryPalette.mint,
                    backgroundColor: InventoryPalette.surface,
                    onRefresh: _loadInventory,
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(13, 1, 13, 13),
                      child: Column(
                        children: [
                          const SizedBox(height: 1),
                          const Text(
                            'РАСХОДУЕМЫЕ ПРЕДМЕТЫ',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: InventoryPalette.text,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.15,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Модификаторы — множители обмена / заморозка — защита стрика',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: InventoryPalette.secondary,
                              fontSize: 9,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (_isLoading && _wallet.walkMultipliers == 0 && _wallet.freezes == 0)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 22),
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: InventoryPalette.mint,
                              ),
                            )
                          else ...[
                            _buildModifierGrid(),
                            const SizedBox(height: 9),
                            _buildFreezeCard(),
                          ],
                          if (_hasLoadError) ...[
                            const SizedBox(height: 8),
                            _InfoPanel(
                              icon: Icons.help_outline_rounded,
                              message: 'Не удалось обновить инвентарь. Потяни экран вниз, чтобы повторить загрузку.',
                            ),
                          ],
                          const SizedBox(height: 18),
                          _buildActivatedSection(),
                          const SizedBox(height: 13),
                          const _InfoPanel(
                            icon: Icons.help_outline_rounded,
                            message: 'Модификаторы назначаются на сегодня или завтра. После подтверждения отменить назначение нельзя.',
                          ),
                          const SizedBox(height: 13),
                          _buildNextRewardFooter(),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: _buildBottomNavigation(),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 12, 12),
      child: SizedBox(
        height: 39,
        child: Stack(
          alignment: Alignment.center,
          children: [
            const Text(
              'ИНВЕНТАРЬ',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: InventoryPalette.text,
                fontSize: 18,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.35,
              ),
            ),
            Positioned(
              right: 0,
              child: Material(
                color: InventoryPalette.surfaceLight,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => Navigator.of(context).pop(),
                  child: const SizedBox(
                    width: 34,
                    height: 34,
                    child: Icon(
                      Icons.close_rounded,
                      color: InventoryPalette.text,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModifierGrid() {
    const items = InventoryModifierItem.catalog;
    return LayoutBuilder(
      builder: (context, constraints) {
        final spacing = 8.0;
        final cardWidth = (constraints.maxWidth - spacing * 2) / 3;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final item in items)
              SizedBox(
                width: cardWidth,
                height: 151,
                child: _ModifierInventoryCard(
                  item: item,
                  count: _isLoading ? 0 : _wallet.itemCount(item.id),
                  onTap: () => _openModifier(item),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildFreezeCard() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 16) / 3;
        return Align(
          alignment: Alignment.center,
          child: SizedBox(
            width: width,
            height: 151,
            child: _FreezeInventoryCard(
              count: _isLoading ? 0 : _wallet.freezes,
              onTap: _showFreezeInfo,
            ),
          ),
        );
      },
    );
  }

  Widget _buildActivatedSection() {
    final today = _dateOnly(DateTime.now());
    final schedules = _wallet.scheduledModifiers
        .where((modifier) => !modifier.endDate.isBefore(today))
        .toList()
      ..sort((a, b) => a.startDate.compareTo(b.startDate));

    return Column(
      children: [
        const Text(
          'АКТИВИРОВАНО',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: InventoryPalette.text,
            fontSize: 11,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        const Text(
          'Модификаторы назначаются на будущие дни',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: InventoryPalette.secondary,
            fontSize: 9,
          ),
        ),
        const SizedBox(height: 10),
        if (schedules.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            decoration: BoxDecoration(
              color: InventoryPalette.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: InventoryPalette.border.withValues(alpha: 0.65)),
            ),
            child: const Text(
              'Пока нет назначенных модификаторов',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: InventoryPalette.muted,
                fontSize: 10,
              ),
            ),
          )
        else
          for (final modifier in schedules) ...[
            _ActivatedModifierCard(modifier: modifier),
            if (modifier != schedules.last) const SizedBox(height: 7),
          ],
      ],
    );
  }

  Widget _buildNextRewardFooter() {
    const milestoneKm = 78.0;
    final progress = (_journeyDistanceKm / milestoneKm).clamp(0.0, 1.0).toDouble();
    final distanceLabel = _journeyDistanceKm.toStringAsFixed(1).replaceAll('.', ',');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: InventoryPalette.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: InventoryPalette.border.withValues(alpha: 0.75)),
      ),
      child: Row(
        children: [
          const _ChestQuestionIcon(),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Следующая награда',
                  style: TextStyle(
                    color: InventoryPalette.secondary,
                    fontSize: 9,
                  ),
                ),
                const SizedBox(height: 3),
                const Text(
                  'Сундук путешественника — отметка в 78 км',
                  style: TextStyle(
                    color: InventoryPalette.text,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    backgroundColor: InventoryPalette.track,
                    valueColor: const AlwaysStoppedAnimation<Color>(InventoryPalette.mint),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '$distanceLabel / 78 км',
                  style: const TextStyle(
                    color: InventoryPalette.muted,
                    fontSize: 8,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNavigation() {
    return SafeArea(
      top: false,
      child: Container(
        height: 57,
        margin: const EdgeInsets.fromLTRB(8, 2, 8, 6),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: InventoryPalette.navigation,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
        ),
        child: Row(
          children: [
            _InventoryNavButton(
              tooltip: 'Задания',
              icon: Icons.error_outline_rounded,
              onTap: () => _navigate(0),
            ),
            _InventoryNavButton(
              tooltip: 'Настройки',
              icon: Icons.settings_outlined,
              onTap: _openSettings,
            ),
            _InventoryNavButton(
              tooltip: 'Главная',
              icon: Icons.home_rounded,
              selected: true,
              onTap: () => _navigate(2),
            ),
            _InventoryNavButton(
              tooltip: 'Награды',
              icon: Icons.star_outline_rounded,
              onTap: () => _navigate(3),
            ),
            _InventoryNavButton(
              tooltip: 'Карта',
              icon: Icons.location_on_outlined,
              onTap: () => _navigate(4),
            ),
          ],
        ),
      ),
    );
  }

  DateTime _dateOnly(DateTime value) => DateTime(value.year, value.month, value.day);
}

class InventoryModifierItem {
  const InventoryModifierItem({
    required this.id,
    required this.multiplier,
    required this.durationDays,
    required this.icon,
    required this.iconColor,
    required this.rarity,
    required this.rarityColor,
  });

  final String id;
  final double multiplier;
  final int durationDays;
  final IconData icon;
  final Color iconColor;
  final String rarity;
  final Color rarityColor;

  String get multiplierLabel => multiplier == 1.5 ? '×1,5' : '×2';
  String get durationLabel => durationDays == 1 ? '1 день' : '$durationDays дня';

  static const catalog = <InventoryModifierItem>[
    InventoryModifierItem(
      id: 'clover_1d', multiplier: 1.5, durationDays: 1,
      icon: Icons.eco_rounded, iconColor: Color(0xFF72D79B),
      rarity: 'обычный', rarityColor: Color(0xFF9BAAA3),
    ),
    InventoryModifierItem(
      id: 'clover_2d', multiplier: 1.5, durationDays: 2,
      icon: Icons.eco_rounded, iconColor: Color(0xFF72D79B),
      rarity: 'редкий', rarityColor: Color(0xFF64BCEB),
    ),
    InventoryModifierItem(
      id: 'clover_3d', multiplier: 1.5, durationDays: 3,
      icon: Icons.eco_rounded, iconColor: Color(0xFF72D79B),
      rarity: 'эпический', rarityColor: Color(0xFFB18AE8),
    ),
    InventoryModifierItem(
      id: 'lightning_1d', multiplier: 2, durationDays: 1,
      icon: Icons.bolt_rounded, iconColor: Color(0xFFFFD35E),
      rarity: 'редкий', rarityColor: Color(0xFF64BCEB),
    ),
    InventoryModifierItem(
      id: 'lightning_2d', multiplier: 2, durationDays: 2,
      icon: Icons.bolt_rounded, iconColor: Color(0xFFFFD35E),
      rarity: 'эпический', rarityColor: Color(0xFFB18AE8),
    ),
    InventoryModifierItem(
      id: 'lightning_3d', multiplier: 2, durationDays: 3,
      icon: Icons.bolt_rounded, iconColor: Color(0xFFFFD35E),
      rarity: 'легендарный', rarityColor: Color(0xFFE6A04B),
    ),
  ];
}

class _ModifierGlyph extends StatelessWidget {
  const _ModifierGlyph({required this.item, required this.size});

  final InventoryModifierItem item;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (item.id.startsWith('clover_')) {
      return _CloverGlyph(color: item.iconColor, size: size);
    }
    return Icon(item.icon, color: item.iconColor, size: size);
  }
}

class _CloverGlyph extends StatelessWidget {
  const _CloverGlyph({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _CloverGlyphPainter(color),
    );
  }
}

class _CloverGlyphPainter extends CustomPainter {
  const _CloverGlyphPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = color;
    final center = Offset(size.width * 0.5, size.height * 0.48);
    final radius = size.width * 0.22;
    canvas.drawCircle(Offset(center.dx - radius * 0.62, center.dy - radius * 0.55), radius, fill);
    canvas.drawCircle(Offset(center.dx + radius * 0.62, center.dy - radius * 0.55), radius, fill);
    canvas.drawCircle(Offset(center.dx, center.dy + radius * 0.58), radius, fill);

    final stem = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.095
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(center.dx, center.dy + radius * 1.1)
      ..quadraticBezierTo(center.dx + radius * 0.35, center.dy + radius * 1.75, center.dx + radius * 0.95, size.height * 0.94);
    canvas.drawPath(path, stem);
  }

  @override
  bool shouldRepaint(covariant _CloverGlyphPainter oldDelegate) => oldDelegate.color != color;
}

class _ModifierInventoryCard extends StatelessWidget {
  const _ModifierInventoryCard({
    required this.item,
    required this.count,
    required this.onTap,
  });

  final InventoryModifierItem item;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: InventoryPalette.surface,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(5, 9, 5, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: InventoryPalette.border, width: 1),
          ),
          child: Stack(
            children: [
              Align(
                alignment: Alignment.topCenter,
                child: Container(
                  width: 53,
                  height: 53,
                  decoration: BoxDecoration(
                    color: item.iconColor.withValues(alpha: 0.13),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: item.iconColor.withValues(alpha: 0.28),
                    ),
                  ),
                  child: _ModifierGlyph(item: item, size: 31),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 25),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                  decoration: BoxDecoration(
                    color: InventoryPalette.badge,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '×$count',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: InventoryPalette.text,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Column(
                  children: [
                    Text(
                      item.multiplierLabel,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: InventoryPalette.text,
                        fontSize: 20,
                        height: 1.05,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.durationLabel,
                      style: const TextStyle(
                        color: InventoryPalette.secondary,
                        fontSize: 9,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: item.rarityColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            item.rarity,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: item.rarityColor,
                              fontSize: 8,
                              fontWeight: FontWeight.w600,
                            ),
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
      ),
    );
  }
}

class _FreezeInventoryCard extends StatelessWidget {
  const _FreezeInventoryCard({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: InventoryPalette.surface,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(5, 9, 5, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: InventoryPalette.border),
          ),
          child: Stack(
            children: [
              Align(
                alignment: Alignment.topCenter,
                child: Container(
                  width: 53,
                  height: 53,
                  decoration: BoxDecoration(
                    color: const Color(0xFF77CFF0).withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFF77CFF0).withValues(alpha: 0.3)),
                  ),
                  child: const Icon(Icons.ac_unit_rounded, color: Color(0xFF80D6F4), size: 31),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 25),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                  decoration: BoxDecoration(
                    color: InventoryPalette.badge,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '×$count',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: InventoryPalette.text,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Column(
                  children: [
                    Text(
                      'Заморозка',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: InventoryPalette.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'защищает стрик',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: InventoryPalette.secondary, fontSize: 8),
                    ),
                    SizedBox(height: 5),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(color: Color(0xFF64BCEB), shape: BoxShape.circle),
                          child: SizedBox(width: 6, height: 6),
                        ),
                        SizedBox(width: 4),
                        Text('редкий', style: TextStyle(color: Color(0xFF64BCEB), fontSize: 8, fontWeight: FontWeight.w600)),
                      ],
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
}

class _ActivatedModifierCard extends StatelessWidget {
  const _ActivatedModifierCard({required this.modifier});

  final ScheduledWalkModifier modifier;

  @override
  Widget build(BuildContext context) {
    final isStrong = modifier.multiplier >= 2;
    final iconColor = isStrong ? const Color(0xFFFFD35E) : InventoryPalette.mint;
    final titleMultiplier = modifier.multiplier == 1.5 ? '×1,5' : '×${modifier.multiplier.toStringAsFixed(0)}';
    final durationText = _dayCountLabel(modifier.durationDays);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      decoration: BoxDecoration(
        color: InventoryPalette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: InventoryPalette.border.withValues(alpha: 0.75)),
      ),
      child: Row(
        children: [
          Container(
            width: 43,
            height: 43,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(color: iconColor.withValues(alpha: 0.12), blurRadius: 12),
              ],
            ),
            child: isStrong
                ? Icon(Icons.bolt_rounded, color: iconColor, size: 27)
                : _CloverGlyph(color: iconColor, size: 29),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Множитель $titleMultiplier ($durationText)',
                  style: const TextStyle(
                    color: InventoryPalette.text,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_formatDate(modifier.startDate)} - ${_formatDate(modifier.endDate)}',
                  style: const TextStyle(
                    color: InventoryPalette.secondary,
                    fontSize: 9,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.check_circle_rounded, color: InventoryPalette.mint, size: 18),
        ],
      ),
    );
  }
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      decoration: BoxDecoration(
        color: InventoryPalette.info,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: InventoryPalette.border.withValues(alpha: 0.55)),
      ),
      child: Row(
        children: [
          Container(
            width: 25,
            height: 25,
            decoration: const BoxDecoration(
              color: Color(0xFF26714F),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: 16),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: InventoryPalette.infoText,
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

class _ChestQuestionIcon extends StatelessWidget {
  const _ChestQuestionIcon();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 42,
      height: 42,
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Icon(Icons.inventory_2_rounded, color: Color(0xFF56BB85), size: 35),
          Positioned(
            right: 0,
            top: 0,
            child: Container(
              width: 17,
              height: 17,
              decoration: const BoxDecoration(
                color: Color(0xFF1E513A),
                shape: BoxShape.circle,
                border: Border.fromBorderSide(BorderSide(color: Color(0xFF8FDEB5), width: 1)),
              ),
              child: const Center(
                child: Text('?', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InventoryNavButton extends StatelessWidget {
  const _InventoryNavButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.selected = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Tooltip(
        message: tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: selected ? 43 : 39,
              height: selected ? 43 : 39,
              decoration: BoxDecoration(
                color: selected ? InventoryPalette.mint : Colors.transparent,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                color: selected ? const Color(0xFF09271C) : InventoryPalette.navMuted,
                size: selected ? 25 : 22,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModifierAssignmentDialog extends StatefulWidget {
  const _ModifierAssignmentDialog({
    required this.userId,
    required this.item,
    required this.wallet,
  });

  final int userId;
  final InventoryModifierItem item;
  final TaskRewardWallet wallet;

  @override
  State<_ModifierAssignmentDialog> createState() => _ModifierAssignmentDialogState();
}

class _ModifierAssignmentDialogState extends State<_ModifierAssignmentDialog> {
  late DateTime _startDate;
  bool _isSaving = false;
  String? _error;

  DateTime get _today => _dateOnly(DateTime.now());
  DateTime get _tomorrow => _today.add(const Duration(days: 1));
  DateTime get _endDate => _startDate.add(Duration(days: widget.item.durationDays - 1));

  bool get _hasConflict => widget.wallet.scheduledModifiers.any((existing) {
        return !_endDate.isBefore(existing.startDate) &&
            !_startDate.isAfter(existing.endDate);
      });

  @override
  void initState() {
    super.initState();
    _startDate = _today;
  }

  Future<void> _confirm() async {
    if (_hasConflict || _isSaving) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      if (!await ApiClient.instance.verifyOnline(widget.userId)) {
        throw StateError('Для назначения множителя необходимо подключение к серверу.');
      }
      if (!mounted) return;
      await TaskRewardsStore.instance.assignModifier(
        userId: widget.userId,
        itemId: widget.item.id,
        multiplier: widget.item.multiplier,
        durationDays: widget.item.durationDays,
        startDate: _startDate,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error, stackTrace) {
      debugPrint('Modifier assignment error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = error is StateError ? error.message : 'Не удалось назначить модификатор. Повтори попытку.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final period = '${_startDate.day}-${_endDate.day} ${_monthName(_endDate.month)} • ${_dayCountLabel(item.durationDays)}';

    return Dialog(
      backgroundColor: InventoryPalette.panel,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(23)),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(17, 15, 17, 17),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.arrow_back_rounded, color: InventoryPalette.text),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  ),
                  const SizedBox(width: 5),
                  const Expanded(
                    child: Text(
                      'Назначение множителя',
                      style: TextStyle(
                        color: InventoryPalette.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Модификатор-множитель будет применён в момент обмена шагов на указанные дни. Выберите даты применения.',
                textAlign: TextAlign.center,
                style: TextStyle(color: InventoryPalette.secondary, fontSize: 10, height: 1.45),
              ),
              const SizedBox(height: 14),
              _AssignmentItemCard(item: item),
              const SizedBox(height: 16),
              const Text(
                'НАЧАЛО ДЕЙСТВИЯ',
                style: TextStyle(color: InventoryPalette.text, fontSize: 10, letterSpacing: 1, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              const Text(
                'Можно выбрать только один из двух ближайших дней.',
                textAlign: TextAlign.center,
                style: TextStyle(color: InventoryPalette.secondary, fontSize: 9),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _DateChoiceCard(
                      selected: _sameDate(_startDate, _today),
                      label: 'Сегодня',
                      date: _dateWithMonth(_today),
                      weekday: _weekdayName(_today.weekday),
                      onTap: _isSaving ? null : () => setState(() => _startDate = _today),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _DateChoiceCard(
                      selected: _sameDate(_startDate, _tomorrow),
                      label: 'ЗАВТРА',
                      date: _dateWithMonth(_tomorrow),
                      weekday: _weekdayName(_tomorrow.weekday),
                      onTap: _isSaving ? null : () => setState(() => _startDate = _tomorrow),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              const Text(
                'ПЕРИОД ДЕЙСТВИЯ',
                style: TextStyle(color: InventoryPalette.text, fontSize: 10, letterSpacing: 1, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                period,
                textAlign: TextAlign.center,
                style: const TextStyle(color: InventoryPalette.text, fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              const _AssignmentInfoPanel(
                icon: Icons.check_circle_outline_rounded,
                color: Color(0xFF277B53),
                textColor: Color(0xFFB8E5C9),
                message: 'Множитель действует на шаги указанных дней. Они за каждый день будут начислены при первом входе на следующий день.',
              ),
              const SizedBox(height: 8),
              const _AssignmentInfoPanel(
                icon: Icons.priority_high_rounded,
                color: Color(0xFF7B5732),
                textColor: Color(0xFFE8C99D),
                message: 'После подтверждения предмет будет списан. Отменить назначение нельзя.',
              ),
              const SizedBox(height: 11),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: _hasConflict ? InventoryPalette.warning : InventoryPalette.mint,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _hasConflict ? 'Период занят • выбери другую дату' : 'Период свободен • перенесений нет',
                    style: TextStyle(
                      color: _hasConflict ? InventoryPalette.warning : InventoryPalette.mint,
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: InventoryPalette.warning, fontSize: 10)),
              ],
              const SizedBox(height: 13),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: (_hasConflict || _isSaving) ? null : _confirm,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: InventoryPalette.mint,
                    disabledBackgroundColor: InventoryPalette.track,
                    foregroundColor: const Color(0xFF09271C),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 0,
                  ),
                  child: _isSaving
                      ? const SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF09271C)))
                      : const Text('Подтвердить назначение', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AssignmentItemCard extends StatelessWidget {
  const _AssignmentItemCard({required this.item});
  final InventoryModifierItem item;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: InventoryPalette.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: InventoryPalette.mint, width: 1.1),
      ),
      child: Row(
        children: [
          Container(
            width: 47,
            height: 47,
            decoration: BoxDecoration(
              color: item.iconColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(13),
              boxShadow: [BoxShadow(color: item.iconColor.withValues(alpha: 0.13), blurRadius: 13)],
            ),
            child: _ModifierGlyph(item: item, size: 30),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Множитель ${item.multiplierLabel}', style: const TextStyle(color: InventoryPalette.text, fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(
                  '${_dayCountLabel(item.durationDays)} • ${item.rarity}',
                  style: TextStyle(color: item.rarityColor, fontSize: 10, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DateChoiceCard extends StatelessWidget {
  const _DateChoiceCard({
    required this.selected,
    required this.label,
    required this.date,
    required this.weekday,
    required this.onTap,
  });

  final bool selected;
  final String label;
  final String date;
  final String weekday;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: InventoryPalette.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? InventoryPalette.mint : InventoryPalette.border,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: selected ? InventoryPalette.mintBright : InventoryPalette.muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(date, style: const TextStyle(color: InventoryPalette.text, fontSize: 14, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 3),
                    Text(weekday, style: const TextStyle(color: InventoryPalette.secondary, fontSize: 9)),
                  ],
                ),
              ),
              Container(
                width: 17,
                height: 17,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: selected ? InventoryPalette.mint : InventoryPalette.muted, width: 1.3),
                ),
                child: selected
                    ? Center(
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(color: InventoryPalette.mint, shape: BoxShape.circle),
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AssignmentInfoPanel extends StatelessWidget {
  const _AssignmentInfoPanel({
    required this.icon,
    required this.color,
    required this.textColor,
    required this.message,
  });

  final IconData icon;
  final Color color;
  final Color textColor;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        children: [
          Container(
            width: 25,
            height: 25,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              shape: BoxShape.circle,
              border: Border.all(color: color.withValues(alpha: 0.48)),
            ),
            child: Icon(icon, color: color, size: 16),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: TextStyle(color: textColor, fontSize: 9, height: 1.4)),
          ),
        ],
      ),
    );
  }
}

class _FreezeInfoDialog extends StatelessWidget {
  const _FreezeInfoDialog();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: InventoryPalette.panel,
      insetPadding: const EdgeInsets.symmetric(horizontal: 27, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(19, 21, 19, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 66,
              height: 66,
              decoration: BoxDecoration(
                color: const Color(0xFF78D4F1).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [BoxShadow(color: const Color(0xFF78D4F1).withValues(alpha: 0.15), blurRadius: 19)],
                border: Border.all(color: const Color(0xFF78D4F1).withValues(alpha: 0.25)),
              ),
              child: const Icon(Icons.ac_unit_rounded, color: Color(0xFF80D6F4), size: 39),
            ),
            const SizedBox(height: 14),
            const Text(
              'Заморозка серии',
              textAlign: TextAlign.center,
              style: TextStyle(color: InventoryPalette.text, fontSize: 19, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            const Text(
              'Защищает один пропущенный календарный день.',
              textAlign: TextAlign.center,
              style: TextStyle(color: InventoryPalette.secondary, fontSize: 10, height: 1.4),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: InventoryPalette.info,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: InventoryPalette.border.withValues(alpha: 0.6)),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('3 пропущенных дня = 3 заморозки', style: TextStyle(color: InventoryPalette.text, fontSize: 12, fontWeight: FontWeight.w800)),
                  SizedBox(height: 6),
                  Text(
                    'Серия сохраняется, но множитель шагов сгорает до возобновления.',
                    style: TextStyle(color: InventoryPalette.secondary, fontSize: 9, height: 1.45),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 9),
            const _InfoPanel(
              icon: Icons.help_outline_rounded,
              message: 'Очки и награды за пропущенные дни не восстанавливаются.',
            ),
            const SizedBox(height: 15),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: InventoryPalette.mint,
                  foregroundColor: const Color(0xFF09271C),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  elevation: 0,
                ),
                child: const Text('Понятно', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class InventoryPalette {
  static const background = Color(0xFF071C16);
  static const panel = Color(0xFF0D2A20);
  static const surface = Color(0xFF123629);
  static const surfaceLight = Color(0xFF1A4935);
  static const info = Color(0xFF15382C);
  static const navigation = Color(0xFF172720);
  static const border = Color(0xFF2B6048);
  static const track = Color(0xFF28513E);
  static const badge = Color(0xFF234A38);
  static const mint = Color(0xFF51DCA7);
  static const mintBright = Color(0xFF83EBC0);
  static const text = Color(0xFFF1F7F3);
  static const secondary = Color(0xFFA5BDB1);
  static const muted = Color(0xFF789588);
  static const navMuted = Color(0xFFA6B3AC);
  static const infoText = Color(0xFFC1D7CA);
  static const warning = Color(0xFFE6A04B);
}

String _monthName(int month) {
  const months = [
    'января', 'февраля', 'марта', 'апреля', 'мая', 'июня',
    'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря',
  ];
  return months[month - 1];
}

String _weekdayName(int weekday) {
  const weekdays = [
    'Понедельник', 'Вторник', 'Среда', 'Четверг',
    'Пятница', 'Суббота', 'Воскресенье',
  ];
  return weekdays[weekday - 1];
}

String _dateWithMonth(DateTime date) => '${date.day} ${_monthName(date.month)}';

String _formatDate(DateTime date) =>
    '${date.day}.${date.month}.${(date.year % 100).toString().padLeft(2, '0')}';

bool _sameDate(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

DateTime _dateOnly(DateTime value) => DateTime(value.year, value.month, value.day);

String _dayCountLabel(int count) {
  if (count == 1) return '1 день';
  if (count >= 2 && count <= 4) return '$count дня';
  return '$count дней';
}
