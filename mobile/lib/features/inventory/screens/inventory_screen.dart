import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/network/api_client.dart';

import '../models/bonus_inventory.dart';
import '../repositories/bonus_cache.dart';
import '../services/bonus_inventory_service.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({
    super.key,
    required this.userId,
  });

  final int userId;

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  BonusInventory? _inventory;
  BonusRequest? _pending;
  bool _busy = false;
  final _service = BonusInventoryService.instance;
  bool _isLoading = true;
  bool _hasLoadError = false;
  int _loadRevision = 0;

  // Pull-to-refresh is handled separately because the inventory content
  // itself must not be scrollable.
  double _pullDistance = 0;
  bool _isPullRefreshing = false;
  static const double _pullRefreshTrigger = 68;
  static const double _maxPullDistance = 92;

  @override
  void initState() {
    super.initState();
    _loadInventory();
  }

  @override
  void didUpdateWidget(covariant InventoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      _inventory = null;
      _pending = null;
      _loadInventory();
    }
  }

  Future<void> _loadInventory() async {
    final revision = ++_loadRevision;
    if (mounted) {
      setState(() {
        _isLoading = true;
        _hasLoadError = false;
      });
    }

    final userId = widget.userId;
    bool current() => mounted && revision == _loadRevision && widget.userId == userId;
    try {
      final cached = await BonusCache.instance.read(userId);
      final pending = await BonusCache.instance.pending(userId);
      if (!current()) return;
      if (ApiClient.instance.currentUser?.id != userId) {
        setState(() {
          _inventory = null;
          _pending = null;
          _isLoading = false;
          _hasLoadError = true;
        });
        return;
      }
      setState(() {
        _inventory = cached;
        _pending = pending;
      });
      final fresh = await _service.refresh(userId);
      final remaining = await BonusCache.instance.pending(userId);
      if (!current()) return;
      setState(() {
        _inventory = fresh;
        _pending = remaining;
        _isLoading = false;
      });
    } catch (error) {
      if (!current()) return;
      if (ApiClient.instance.currentUser?.id != userId) {
        setState(() {
          _inventory = null;
          _pending = null;
          _isLoading = false;
          _hasLoadError = true;
        });
        return;
      }
      try {
        final cached = await BonusCache.instance.read(userId);
        final pending = await BonusCache.instance.pending(userId);
        if (current()) {
          setState(() {
            _inventory = cached;
            _pending = pending;
          });
        }
      } catch (_) {
        // Keep the last readable snapshot.
      }
      if (current()) {
        setState(() {
          _isLoading = false;
          _hasLoadError = true;
        });
      }
    }
  }

  void _handlePullRefreshStart(DragStartDetails details) {
    if (_isLoading || _busy || _isPullRefreshing) return;
    setState(() => _pullDistance = 0);
  }

  void _handlePullRefreshUpdate(DragUpdateDetails details) {
    if (_isLoading || _busy || _isPullRefreshing) return;

    final nextDistance = (_pullDistance + details.delta.dy)
        .clamp(0.0, _maxPullDistance)
        .toDouble();
    if (nextDistance != _pullDistance) {
      setState(() => _pullDistance = nextDistance);
    }
  }

  Future<void> _handlePullRefreshEnd(DragEndDetails details) async {
    if (_isLoading || _busy || _isPullRefreshing) {
      if (mounted && _pullDistance != 0) {
        setState(() => _pullDistance = 0);
      }
      return;
    }

    final shouldRefresh = _pullDistance >= _pullRefreshTrigger;
    setState(() {
      _pullDistance = 0;
      _isPullRefreshing = shouldRefresh;
    });

    if (!shouldRefresh) return;

    try {
      await _loadInventory();
    } finally {
      if (mounted) setState(() => _isPullRefreshing = false);
    }
  }

  void _handlePullRefreshCancel() {
    if (!mounted || _pullDistance == 0) return;
    setState(() => _pullDistance = 0);
  }

  Future<void> _openModifier(InventoryModifierItem item) async {
    if (_busy || _isLoading) return;
    final userId = widget.userId;
    setState(() => _busy = true);
    try {
      final pending = await BonusCache.instance.pending(userId);
      if (!mounted || widget.userId != userId) return;
      if (pending != null) {
        setState(() => _pending = pending);
        _showMessage('Сначала проверьте результат предыдущего назначения.');
        return;
      }
      final inventory = await _service.refresh(userId);
      if (!mounted || widget.userId != userId) return;
      setState(() {
        _inventory = inventory;
        _hasLoadError = false;
      });
      final owned = inventory.byCode(item.id);
      if (owned == null || owned.quantity <= 0) {
        _showMessage('Предмет пока не получен.');
        return;
      }
      final assigned = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black.withValues(alpha: 0.72),
        builder: (_) => _ModifierAssignmentDialog(
          userId: userId,
          item: item.withServer(owned),
          inventory: inventory,
          bonusId: owned.id,
        ),
      );
      if (!mounted || widget.userId != userId) return;
      await _loadInventory();
      if (assigned == true && mounted) {
        _showMessage('Модификатор назначен. Отменить назначение нельзя.');
      }
    } catch (error) {
      if (mounted && widget.userId == userId) {
        _showMessage(
          error is ApiException ? error.message : 'Не удалось обновить инвентарь.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retryPending() async {
    if (_busy) return;
    setState(() => _busy = true);
    final userId = widget.userId;
    try {
      await _service.retry(userId);
      if (mounted && widget.userId == userId) {
        _showMessage('Назначение подтверждено.');
      }
    } catch (error) {
      if (mounted && widget.userId == userId) {
        _showMessage(
          error is ApiException ? error.message : 'Не удалось проверить назначение.',
        );
      }
    } finally {
      if (mounted && widget.userId == userId) await _loadInventory();
      if (mounted) setState(() => _busy = false);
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
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: FractionallySizedBox(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Container(
                  margin: EdgeInsets.zero,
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
                      const Divider(
                        height: 1,
                        indent: 18,
                        endIndent: 18,
                        color: InventoryPalette.border,
                      ),
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onVerticalDragStart: _handlePullRefreshStart,
                          onVerticalDragUpdate: _handlePullRefreshUpdate,
                          onVerticalDragEnd: _handlePullRefreshEnd,
                          onVerticalDragCancel: _handlePullRefreshCancel,
                          child: SingleChildScrollView(
                            physics: const NeverScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(13, 1, 13, 13),
                            child: Column(
                              children: [
                                if (_pullDistance > 0 || _isPullRefreshing)
                                  SizedBox(
                                    height: _isPullRefreshing
                                        ? 42
                                        : _pullDistance.clamp(0.0, 64.0).toDouble(),
                                    child: Center(
                                      child: _isPullRefreshing
                                          ? const SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: InventoryPalette.mint,
                                              ),
                                            )
                                          : Icon(
                                              _pullDistance >= _pullRefreshTrigger
                                                  ? Icons.refresh_rounded
                                                  : Icons.south_rounded,
                                              color: InventoryPalette.mint,
                                              size: 20,
                                            ),
                                    ),
                                  ),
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
                                if (_isLoading && _inventory == null)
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
                                    message: _inventory == null
                                        ? 'Инвентарь ещё не загружен. Подключитесь к серверу.'
                                        : 'Показаны сохранённые данные. Для назначения требуется сервер.',
                                  ),
                                ],
                                const SizedBox(height: 12),
                                const Divider(color: InventoryPalette.border),
                                if (_pending != null) ...[
                                  const _InfoPanel(
                                    icon: Icons.info_outline,
                                    message: 'Результат предыдущего назначения неизвестен. Повторное подтверждение может завершить ранее начатое назначение.',
                                  ),
                                  TextButton(
                                    onPressed: _busy ? null : _retryPending,
                                    child: const Text('Повторить подтверждение'),
                                  ),
                                ],
                                _buildActivatedSection(),
                                const SizedBox(height: 13),
                                const _InfoPanel(
                                  icon: Icons.help_outline_rounded,
                                  message: 'Модификаторы назначаются на сегодня или завтра. После подтверждения отменить назначение нельзя.',
                                ),
                              ],
                            ),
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
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(17, 12, 12, 10),
      child: SizedBox(
        height: 39,
        child: Row(
          children: [
            const Expanded(
              child: Text(
                'ИНВЕНТАРЬ',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.left,
                style: TextStyle(
                  color: InventoryPalette.text,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.35,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Material(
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
          ],
        ),
      ),
    );
  }

  Widget _buildModifierGrid() {
    const items = InventoryModifierItem.catalog;
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 8.0;
        final cardWidth = (constraints.maxWidth - spacing * 2) / 3;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final item in items)
              SizedBox(
                width: cardWidth,
                height: cardWidth.clamp(120.0, 153.0).toDouble() +
                    (MediaQuery.textScalerOf(context).scale(30) - 30)
                        .clamp(0, 90)
                        .toDouble(),
                child: _ModifierInventoryCard(
                  item: item.withServer(_inventory?.byCode(item.id)),
                  count: _inventory?.count(item.id),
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
        final height = width.clamp(120.0, 153.0).toDouble() +
            (MediaQuery.textScalerOf(context).scale(30) - 30)
                .clamp(0, 90)
                .toDouble();

        Widget empty() => Container(
              width: width,
              height: height,
              decoration: BoxDecoration(
                color: InventoryPalette.background,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(
                  color: InventoryPalette.border.withValues(alpha: .35),
                ),
              ),
            );

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            empty(),
            SizedBox(
              width: width,
              height: height,
              child: _FreezeInventoryCard(
                count: _inventory?.freezes,
                onTap: _showFreezeInfo,
              ),
            ),
            empty(),
          ],
        );
      },
    );
  }

  Widget _buildActivatedSection() {
    final inventory = _inventory;
    final schedules = inventory == null
        ? <BonusActivation>[]
        : inventory.current(inventory.today());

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
          'Действующие и запланированные множители',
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
              border: Border.all(
                color: InventoryPalette.border.withValues(alpha: 0.65),
              ),
            ),
            child: Text(
              inventory == null
                  ? 'История назначений ещё не загружена'
                  : 'Пока нет назначенных модификаторов',
              textAlign: TextAlign.center,
              style: const TextStyle(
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

  InventoryModifierItem withServer(OwnedBonus? owned) {
    if (owned == null) return this;
    final hex = owned.bonus['rarityColor'];
    final color = hex is String && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)
        ? Color(0xFF000000 | int.parse(hex.substring(1), radix: 16))
        : rarityColor;
    return InventoryModifierItem(
      id: id,
      multiplier: owned.effectHundredths / 100,
      durationDays: owned.durationDays,
      icon: icon,
      iconColor: iconColor,
      rarity: (owned.bonus['rarity'] as String?)?.toLowerCase() ?? rarity,
      rarityColor: color,
    );
  }

  static const catalog = <InventoryModifierItem>[
    InventoryModifierItem(
      id: 'MULTIPLIER_15_1D',
      multiplier: 1.5,
      durationDays: 1,
      icon: Icons.eco_rounded,
      iconColor: Color(0xFF72D79B),
      rarity: 'обычный',
      rarityColor: Color(0xFF9BAAA3),
    ),
    InventoryModifierItem(
      id: 'MULTIPLIER_15_2D',
      multiplier: 1.5,
      durationDays: 2,
      icon: Icons.eco_rounded,
      iconColor: Color(0xFF72D79B),
      rarity: 'редкий',
      rarityColor: Color(0xFF64BCEB),
    ),
    InventoryModifierItem(
      id: 'MULTIPLIER_15_3D',
      multiplier: 1.5,
      durationDays: 3,
      icon: Icons.eco_rounded,
      iconColor: Color(0xFF72D79B),
      rarity: 'эпический',
      rarityColor: Color(0xFFB18AE8),
    ),
    InventoryModifierItem(
      id: 'MULTIPLIER_20_1D',
      multiplier: 2,
      durationDays: 1,
      icon: Icons.bolt_rounded,
      iconColor: Color(0xFFFFD35E),
      rarity: 'редкий',
      rarityColor: Color(0xFF64BCEB),
    ),
    InventoryModifierItem(
      id: 'MULTIPLIER_20_2D',
      multiplier: 2,
      durationDays: 2,
      icon: Icons.bolt_rounded,
      iconColor: Color(0xFFFFD35E),
      rarity: 'эпический',
      rarityColor: Color(0xFFB18AE8),
    ),
    InventoryModifierItem(
      id: 'MULTIPLIER_20_3D',
      multiplier: 2,
      durationDays: 3,
      icon: Icons.bolt_rounded,
      iconColor: Color(0xFFFFD35E),
      rarity: 'легендарный',
      rarityColor: Color(0xFFE6A04B),
    ),
  ];
}

class _ModifierGlyph extends StatelessWidget {
  const _ModifierGlyph({required this.item, required this.size});

  final InventoryModifierItem item;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      item.multiplier == 1.5
          ? 'assets/inventory/multiplier_15.png'
          : 'assets/inventory/multiplier_20.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
  }
}

class _ModifierInventoryCard extends StatelessWidget {
  const _ModifierInventoryCard({
    required this.item,
    required this.count,
    required this.onTap,
  });

  final InventoryModifierItem item;
  final int? count;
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
            border: Border.all(
              color: item.rarityColor.withValues(alpha: .45),
              width: 1,
            ),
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
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: _ModifierGlyph(item: item, size: 45),
                  ),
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
                    count == null ? '—' : '×$count',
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

  final int? count;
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
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Image.asset(
                    'assets/inventory/streak_freeze.png',
                    width: 43,
                    height: 43,
                    fit: BoxFit.contain,
                  ),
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
                    count == null ? '—' : '×$count',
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
                      style: TextStyle(
                        color: InventoryPalette.secondary,
                        fontSize: 8,
                      ),
                    ),
                    SizedBox(height: 5),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: Color(0xFF64BCEB),
                            shape: BoxShape.circle,
                          ),
                          child: SizedBox(width: 6, height: 6),
                        ),
                        SizedBox(width: 4),
                        Text(
                          'редкий',
                          style: TextStyle(
                            color: Color(0xFF64BCEB),
                            fontSize: 8,
                            fontWeight: FontWeight.w600,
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

class _ActivatedModifierCard extends StatelessWidget {
  const _ActivatedModifierCard({required this.modifier});

  final BonusActivation modifier;

  @override
  Widget build(BuildContext context) {
    final isStrong = modifier.multiplier >= 2;
    final iconColor = isStrong ? const Color(0xFFFFD35E) : InventoryPalette.mint;
    final titleMultiplier = modifier.multiplier == 1.5
        ? '×1,5'
        : '×${modifier.multiplier.toStringAsFixed(0)}';
    final durationText = _dayCountLabel(modifier.durationDays);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      decoration: BoxDecoration(
        color: InventoryPalette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: InventoryPalette.border.withValues(alpha: 0.75),
        ),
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
            child: Image.asset(
              isStrong
                  ? 'assets/inventory/multiplier_20.png'
                  : 'assets/inventory/multiplier_15.png',
              fit: BoxFit.contain,
            ),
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
          const Icon(
            Icons.check_circle_rounded,
            color: InventoryPalette.mint,
            size: 18,
          ),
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
        border: Border.all(
          color: InventoryPalette.border.withValues(alpha: 0.55),
        ),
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

class _ModifierAssignmentDialog extends StatefulWidget {
  const _ModifierAssignmentDialog({
    required this.userId,
    required this.item,
    required this.inventory,
    required this.bonusId,
  });

  final int userId;
  final InventoryModifierItem item;
  final BonusInventory inventory;
  final int bonusId;

  @override
  State<_ModifierAssignmentDialog> createState() => _ModifierAssignmentDialogState();
}

class _ModifierAssignmentDialogState extends State<_ModifierAssignmentDialog> {
  late DateTime _startDate;
  bool _isSaving = false;
  bool _checking = true;
  bool _allowed = false;
  bool _uncertain = false;
  String? _error;
  int _previewRevision = 0;

  DateTime get _today => widget.inventory.serverDate;
  DateTime get _tomorrow => _today.add(const Duration(days: 1));
  DateTime get _endDate =>
      _startDate.add(Duration(days: widget.item.durationDays - 1));
  bool get _hasConflict =>
      widget.inventory.activations.any((a) => a.overlaps(_startDate, _endDate));

  @override
  void initState() {
    super.initState();
    _startDate = _today;
    _checkPeriod(_today);
  }

  Future<void> _checkPeriod(DateTime date) async {
    final revision = ++_previewRevision;
    setState(() {
      _startDate = date;
      _checking = true;
      _allowed = false;
      _error = null;
    });
    try {
      final result = await BonusInventoryService.instance.preview(
        widget.userId,
        widget.bonusId,
        bonusDateKey(date),
      );
      if (!mounted || revision != _previewRevision) return;
      setState(() {
        _allowed = result['canActivate'] == true &&
            result['startDate'] == bonusDateKey(date) &&
            result['endDate'] == bonusDateKey(_endDate);
        if (!_allowed) {
          _error = result['reason'] == 'INSUFFICIENT_BONUSES'
              ? 'Предмет закончился.'
              : result['reason'] == 'OVERLAPPING_PERIOD'
                  ? 'Период уже занят.'
                  : 'Назначение недоступно.';
        }
      });
    } catch (error) {
      if (mounted && revision == _previewRevision) {
        setState(() {
          _error = error is ApiException
              ? error.message
              : 'Не удалось проверить период.';
        });
      }
    } finally {
      if (mounted && revision == _previewRevision) {
        setState(() => _checking = false);
      }
    }
  }

  Future<void> _confirm() async {
    if (_isSaving || (!_uncertain && (!_allowed || _checking))) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      if (_uncertain) {
        await BonusInventoryService.instance.retry(widget.userId);
      } else {
        await BonusInventoryService.instance.activate(
          widget.userId,
          widget.bonusId,
          bonusDateKey(_startDate),
        );
      }
      if (mounted) {
        setState(() => _isSaving = false);
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      BonusRequest? pending;
      try {
        pending = await BonusCache.instance.pending(widget.userId);
      } catch (_) {
        // Keep the original error visible.
      }
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _uncertain = pending != null;
        _allowed = false;
        _error = _uncertain
            ? 'Ответ не подтверждён. Повторите подтверждение той же операции или закройте окно.'
            : (error is ApiException
                ? error.message
                : 'Не удалось назначить множитель.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final dateRange = _sameDate(_startDate, _endDate)
        ? _dateWithMonth(_startDate)
        : _startDate.month == _endDate.month &&
                _startDate.year == _endDate.year
            ? '${_startDate.day}–${_dateWithMonth(_endDate)}'
            : '${_dateWithMonth(_startDate)} – ${_dateWithMonth(_endDate)}';
    final period = '$dateRange • ${_dayCountLabel(item.durationDays)}';

    return PopScope(
      canPop: !_isSaving,
      child: Dialog(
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
                      onPressed: _isSaving
                          ? null
                          : () => Navigator.of(context).pop(false),
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: InventoryPalette.text,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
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
                  'Множитель увеличивает ресурс за шаги в указанные дни. Выберите дату начала.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: InventoryPalette.secondary,
                    fontSize: 10,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 14),
                _AssignmentItemCard(item: item),
                const SizedBox(height: 16),
                const Text(
                  'НАЧАЛО ДЕЙСТВИЯ',
                  style: TextStyle(
                    color: InventoryPalette.text,
                    fontSize: 10,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Можно выбрать сегодня или завтра по игровому времени (${widget.inventory.gameZone}).',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: InventoryPalette.secondary,
                    fontSize: 9,
                  ),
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
                        onTap: (_isSaving || _uncertain)
                            ? null
                            : () => _checkPeriod(_today),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _DateChoiceCard(
                        selected: _sameDate(_startDate, _tomorrow),
                        label: 'ЗАВТРА',
                        date: _dateWithMonth(_tomorrow),
                        weekday: _weekdayName(_tomorrow.weekday),
                        onTap: (_isSaving || _uncertain)
                            ? null
                            : () => _checkPeriod(_tomorrow),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 15),
                const Text(
                  'ПЕРИОД ДЕЙСТВИЯ',
                  style: TextStyle(
                    color: InventoryPalette.text,
                    fontSize: 10,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  period,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: InventoryPalette.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                const _AssignmentInfoPanel(
                  icon: Icons.check_circle_outline_rounded,
                  color: Color(0xFF277B53),
                  textColor: Color(0xFFB8E5C9),
                  message: 'Множитель действует на все шаги указанных дней, включая пройденные до активации. Ресурс начисляется в течение дня.',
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
                        color: (_checking || !_allowed)
                            ? InventoryPalette.warning
                            : InventoryPalette.mint,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _checking
                          ? 'Проверяем период…'
                          : _allowed
                              ? 'Период свободен'
                              : _hasConflict
                                  ? 'Период занят'
                                  : 'Период не подтверждён',
                      style: TextStyle(
                        color: (_checking || !_allowed)
                            ? InventoryPalette.warning
                            : InventoryPalette.mint,
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: InventoryPalette.warning,
                      fontSize: 10,
                    ),
                  ),
                ],
                const SizedBox(height: 13),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: (_isSaving ||
                            (!_uncertain && (_checking || !_allowed)))
                        ? null
                        : _confirm,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: InventoryPalette.mint,
                      disabledBackgroundColor: InventoryPalette.track,
                      foregroundColor: const Color(0xFF09271C),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 0,
                    ),
                    child: _isSaving
                        ? const SizedBox(
                            width: 19,
                            height: 19,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF09271C),
                            ),
                          )
                        : Text(
                            _uncertain
                                ? 'Повторить подтверждение'
                                : 'Подтвердить назначение',
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                            ),
                          ),
                  ),
                ),
              ],
            ),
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
              boxShadow: [
                BoxShadow(
                  color: item.iconColor.withValues(alpha: 0.13),
                  blurRadius: 13,
                ),
              ],
            ),
            child: _ModifierGlyph(item: item, size: 30),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Множитель ${item.multiplierLabel}',
                  style: const TextStyle(
                    color: InventoryPalette.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${_dayCountLabel(item.durationDays)} • ${item.rarity}',
                  style: TextStyle(
                    color: item.rarityColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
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
                        color: selected
                            ? InventoryPalette.mintBright
                            : InventoryPalette.muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      date,
                      style: const TextStyle(
                        color: InventoryPalette.text,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      weekday,
                      style: const TextStyle(
                        color: InventoryPalette.secondary,
                        fontSize: 9,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 17,
                height: 17,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? InventoryPalette.mint
                        : InventoryPalette.muted,
                    width: 1.3,
                  ),
                ),
                child: selected
                    ? Center(
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: InventoryPalette.mint,
                            shape: BoxShape.circle,
                          ),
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
            child: Text(
              message,
              style: TextStyle(
                color: textColor,
                fontSize: 9,
                height: 1.4,
              ),
            ),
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
      child: SingleChildScrollView(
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
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF78D4F1).withValues(alpha: 0.15),
                    blurRadius: 19,
                  ),
                ],
                border: Border.all(
                  color: const Color(0xFF78D4F1).withValues(alpha: 0.25),
                ),
              ),
              child: Image.asset(
                'assets/inventory/streak_freeze.png',
                width: 58,
                height: 58,
                fit: BoxFit.contain,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Заморозка серии',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: InventoryPalette.text,
                fontSize: 19,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Защищает один пропущенный календарный день.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: InventoryPalette.secondary,
                fontSize: 10,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: InventoryPalette.info,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: InventoryPalette.border.withValues(alpha: 0.6),
                ),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '3 пропущенных дня = 3 заморозки',
                    style: TextStyle(
                      color: InventoryPalette.text,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Серия сохраняется и увеличивается в день возвращения к активности. Механика пока недоступна.',
                    style: TextStyle(
                      color: InventoryPalette.secondary,
                      fontSize: 9,
                      height: 1.45,
                    ),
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
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: const Text(
                  'Понятно',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                ),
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
    'января',
    'февраля',
    'марта',
    'апреля',
    'мая',
    'июня',
    'июля',
    'августа',
    'сентября',
    'октября',
    'ноября',
    'декабря',
  ];
  return months[month - 1];
}

String _weekdayName(int weekday) {
  const weekdays = [
    'Понедельник',
    'Вторник',
    'Среда',
    'Четверг',
    'Пятница',
    'Суббота',
    'Воскресенье',
  ];
  return weekdays[weekday - 1];
}

String _dateWithMonth(DateTime date) => '${date.day} ${_monthName(date.month)}';

String _formatDate(DateTime date) =>
    '${date.day}.${date.month}.${(date.year % 100).toString().padLeft(2, '0')}';

bool _sameDate(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _dayCountLabel(int count) {
  if (count == 1) return '1 день';
  if (count >= 2 && count <= 4) return '$count дня';
  return '$count дней';
}
