import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/database/local_settings_cache.dart';
import '../../../core/network/api_client.dart';
import '../../inventory/services/bonus_inventory_service.dart';
import '../../resources/models/resource_snapshot.dart';
import '../../resources/repositories/resource_cache.dart';
import 'expedition_background_painter.dart';

/// Экран колеса приключений.
///
/// Иллюстрация колеса собрана из исходного PNG-референса Figma: сам диск
/// вращается, а золотой указатель остаётся неподвижным.
class WheelScreen extends StatefulWidget {
  const WheelScreen({
    super.key,
    required this.resourceBalance,
    required this.onInventoryPressed,
    required this.onProfilePressed,
    this.onResourceBalanceChanged,
    this.onSpinActivityChanged,
  });

  final int? resourceBalance;
  final VoidCallback onInventoryPressed;
  final VoidCallback onProfilePressed;
  final ValueChanged<int?>? onResourceBalanceChanged;
  final ValueChanged<bool>? onSpinActivityChanged;

  @override
  State<WheelScreen> createState() => _WheelScreenState();
}

class _WheelScreenState extends State<WheelScreen>
    with SingleTickerProviderStateMixin {
  static const _background = Color(0xFF071C16);
  static const _surface = Color(0xFF092C22);
  static const _surfaceLight = Color(0xFF10372B);
  static const _border = Color(0xFF285442);
  static const _text = Color(0xFFF1F7F3);
  static const _secondary = Color(0xFFA5BDB1);
  static const _muted = Color(0xFF789588);
  static const _mint = Color(0xFF36D09D);

  // Порядок соответствует расположению секторов по часовой стрелке,
  // начиная с верхнего сектора под неподвижной стрелкой.
  static const List<_WheelPrizeCategory> _sectors = [
    _WheelPrizeCategory(
      code: 'multiplier_15',
      title: 'Модификатор ×1.5',
      chance: 16,
    ),
    _WheelPrizeCategory(code: 'route', title: 'Маршрут', chance: 5),
    _WheelPrizeCategory(
      code: 'multiplier_20',
      title: 'Модификатор ×2',
      chance: 10,
    ),
    _WheelPrizeCategory(code: 'title', title: 'Титул', chance: 5),
    _WheelPrizeCategory(
      code: 'profile_background',
      title: 'Фон профиля',
      chance: 10,
    ),
    _WheelPrizeCategory(
      code: 'streak_freeze',
      title: 'Заморозка серии',
      chance: 14,
    ),
    _WheelPrizeCategory(
      code: 'resource',
      title: 'Очки обмена',
      chance: 25,
    ),
    _WheelPrizeCategory(
      code: 'profile_frame',
      title: 'Рамка профиля',
      chance: 15,
    ),
  ];

  static const List<_WheelRarity> _rarities = [
    _WheelRarity(code: 'COMMON', name: 'Обычная', chance: 40, color: Color(0xFFAEBBB5)),
    _WheelRarity(code: 'RARE', name: 'Редкая', chance: 30, color: Color(0xFF53C9DC)),
    _WheelRarity(code: 'EPIC', name: 'Эпическая', chance: 20, color: Color(0xFFB67BEA)),
    _WheelRarity(code: 'LEGENDARY', name: 'Легендарная', chance: 10, color: Color(0xFFF0C35B)),
  ];

  static const List<_WheelChanceRow> _chanceRows = [
    _WheelChanceRow('resource', 'Очки обмена', 25, Color(0xFFF0C35B)),
    _WheelChanceRow('multiplier_15', 'Модификатор ×1.5', 16, Color(0xFF59D9AD)),
    _WheelChanceRow('multiplier_20', 'Модификатор ×2', 10, Color(0xFF79E0C1)),
    _WheelChanceRow('streak_freeze', 'Заморозка серии', 14, Color(0xFF62C6DC)),
    _WheelChanceRow('profile_frame', 'Рамка профиля', 15, Color(0xFF35CDA0)),
    _WheelChanceRow('profile_background', 'Фон профиля', 10, Color(0xFF83DCC0)),
    _WheelChanceRow('title', 'Титул', 5, Color(0xFFE9BC58)),
    _WheelChanceRow('route', 'Маршрут', 5, Color(0xFF8DD6C3)),
  ];

  late final AnimationController _spinController;
  late Animation<double> _spinAnimation;

  double _rotation = 0;
  bool _isSpinning = false;
  bool _isLoading = true;
  int _spinCost = 100;
  int? _serverBalance;
  int? _userId;
  String? _loadError;
  Map<String, int> _categoryChances = const {};
  Map<String, int> _rarityChances = const {};

  static const String _pendingSpinKey = 'wheel.pending_operation_id';

  @override
  void initState() {
    super.initState();
    _serverBalance = widget.resourceBalance;
    _userId = ApiClient.instance.currentUser?.id;
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5200),
    );
    _spinAnimation = AlwaysStoppedAnimation<double>(_rotation);
    _loadWheelInfo();
  }

  @override
  void didUpdateWidget(covariant WheelScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.resourceBalance != oldWidget.resourceBalance &&
        !_isSpinning && widget.resourceBalance != null) {
      _serverBalance = widget.resourceBalance;
    }
  }

  @override
  void dispose() {
    if (_isSpinning) {
      widget.onSpinActivityChanged?.call(false);
    }
    _spinController.dispose();
    super.dispose();
  }

  void _setSpinActivity(bool active) {
    if (!mounted) return;

    if (_isSpinning != active) {
      setState(() => _isSpinning = active);
    }
    widget.onSpinActivityChanged?.call(active);
  }

  /// Starts visible rotation while the authoritative result is being loaded.
  /// The wheel will later decelerate into the exact server-selected sector.
  void _startWaitingAnimation() {
    _spinController.stop(canceled: false);
    _spinController.duration = const Duration(milliseconds: 1100);
    _spinAnimation = Tween<double>(
      begin: _rotation,
      end: _rotation + 2 * math.pi,
    ).animate(CurvedAnimation(
      parent: _spinController,
      curve: Curves.linear,
    ));
    _spinController.value = 0;
    _spinController.repeat();
  }

  /// Freezes a pending rotation if the server request fails or is cancelled.
  void _stopWaitingAnimation() {
    if (!_spinController.isAnimating) return;

    final currentAngle = _spinAnimation.value;
    _spinController.stop(canceled: false);
    _rotation = currentAngle;
    _spinAnimation = AlwaysStoppedAnimation<double>(_rotation);
    _spinController.duration = const Duration(milliseconds: 5200);
  }

  String _formatNumber(int? value) {
    if (value == null) return '...';
    final digits = value.toString();
    final result = StringBuffer();
    for (var index = 0; index < digits.length; index++) {
      if (index > 0 && (digits.length - index) % 3 == 0) {
        result.write(' ');
      }
      result.write(digits[index]);
    }
    return result.toString();
  }

  Future<void> _loadWheelInfo() async {
    final userId = ApiClient.instance.currentUser?.id;
    if (userId == null) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError = 'Войдите в аккаунт, чтобы пользоваться колесом.';
        });
      }
      return;
    }

    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final info = await ApiClient.instance.getWheelInfo(userId);
      if (!mounted || ApiClient.instance.currentUser?.id != userId) return;

      final categories = info['categories'];
      final rarities = info['rarities'];
      if (categories is! List || rarities is! List) {
        throw const FormatException('Некорректная конфигурация колеса.');
      }

      final categoryChances = <String, int>{};
      for (final raw in categories) {
        if (raw is Map<String, dynamic> &&
            raw['code'] is String && raw['chance'] is int) {
          categoryChances[raw['code'] as String] = raw['chance'] as int;
        }
      }
      final rarityChances = <String, int>{};
      for (final raw in rarities) {
        if (raw is Map<String, dynamic> &&
            raw['code'] is String && raw['chance'] is int) {
          rarityChances[raw['code'] as String] = raw['chance'] as int;
        }
      }

      final cost = info['spinCost'];
      final balance = info['resourceBalance'];
      if (cost is! int || cost <= 0 || balance is! int || balance < 0 ||
          categoryChances.values.fold<int>(0, (a, b) => a + b) != 100 ||
          rarityChances.values.fold<int>(0, (a, b) => a + b) != 100) {
        throw const FormatException('Сервер вернул неполные настройки колеса.');
      }

      setState(() {
        _userId = userId;
        _spinCost = cost;
        _serverBalance = widget.resourceBalance ?? balance;
        _categoryChances = categoryChances;
        _rarityChances = rarityChances;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = error is ApiException
            ? error.message
            : 'Не удалось загрузить параметры колеса.';
      });
    }
  }

  Future<String> _pendingOperationId(int userId) async {
    final cached = await LocalSettingsCache.instance.read(userId, _pendingSpinKey);
    if (cached != null &&
        RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89a-fA-F][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$')
            .hasMatch(cached.trim())) {
      return cached.trim();
    }

    final operationId = newBonusOperationId();
    await LocalSettingsCache.instance.write(userId, _pendingSpinKey, operationId);
    return operationId;
  }

  Future<void> _clearPendingOperation(int userId) async {
    await LocalSettingsCache.instance.write(userId, _pendingSpinKey, '');
  }

  Future<void> _spin() async {
    if (_isSpinning || _isLoading) return;
    final userId = ApiClient.instance.currentUser?.id;
    if (userId == null) {
      _showMessage('Войдите в аккаунт, чтобы крутить колесо.');
      return;
    }

    _setSpinActivity(true);

    try {
      // If the displayed balance is below the cost, refresh it first. This
      // avoids showing a stale warning after a background step sync or reward.
      final knownBalance = _serverBalance ?? widget.resourceBalance;
      if (knownBalance != null && knownBalance < _spinCost) {
        final freshBalance = await _fetchAndApplyWheelBalance(userId);
        if (!mounted || ApiClient.instance.currentUser?.id != userId) return;
        if (freshBalance != null && freshBalance < _spinCost) {
          _showInsufficientResourcesNotice(
            requiredAmount: _spinCost,
            availableAmount: freshBalance,
          );
          return;
        }
      }

      final operationId = await _pendingOperationId(userId);
      if (!mounted || ApiClient.instance.currentUser?.id != userId) return;

      // Start moving immediately. The backend remains authoritative: the
      // animation only settles after its persisted result is received.
      _startWaitingAnimation();
      final result = await ApiClient.instance.spinWheel(
        userId: userId,
        operationId: operationId,
      );
      if (!mounted || ApiClient.instance.currentUser?.id != userId) return;

      final categoryCode = result['categoryCode'];
      final rarityCode = result['rarityCode'];
      if (categoryCode is! String || rarityCode is! String) {
        throw const FormatException('Сервер вернул некорректный результат вращения.');
      }

      final selectedIndex = _sectors.indexWhere((sector) => sector.code == categoryCode);
      if (selectedIndex < 0) {
        throw const FormatException('В результате сервера отсутствует сектор колеса.');
      }

      await _animateToSector(selectedIndex);
      if (!mounted || ApiClient.instance.currentUser?.id != userId) return;

      final balance = result['resourceBalance'];
      if (balance is int) {
        setState(() => _serverBalance = balance);
      }

      await _refreshAfterSpin(userId, result);
      if (!mounted || ApiClient.instance.currentUser?.id != userId) return;

      await _clearPendingOperation(userId);
      if (!mounted) return;
      _setSpinActivity(false);
      await _showSpinResult(result);
    } on TickerCanceled {
      // Keep the operation ID. A later retry will retrieve the same server spin.
    } on ApiException catch (error) {
      if ([400, 403, 404, 409, 422].contains(error.statusCode)) {
        await _clearPendingOperation(userId);
      }

      if (_isInsufficientResourcesError(error)) {
        // The server is authoritative: a concurrent transaction may have
        // changed the balance after the screen was opened.
        int? available;
        try {
          available = await _fetchAndApplyWheelBalance(userId);
        } catch (refreshError) {
          debugPrint('Wheel balance refresh after insufficient resources failed: ${refreshError.runtimeType}');
        }
        if (!mounted || ApiClient.instance.currentUser?.id != userId) return;
        _showInsufficientResourcesNotice(
          requiredAmount: _spinCost,
          availableAmount: available,
        );
        return;
      }

      if (!mounted) return;
      _showMessage(error.message);
    } catch (error) {
      if (!mounted) return;
      _showMessage(error is FormatException
          ? error.message
          : 'Не удалось выполнить вращение. Повтори попытку.');
    } finally {
      if (mounted) {
        _stopWaitingAnimation();
        _setSpinActivity(false);
      }
    }
  }

  bool _isInsufficientResourcesError(ApiException error) {
    // ResourceService may return this business error with different 4xx
    // statuses depending on the endpoint/advice handler. Detect the semantic
    // error instead of relying on HTTP 409 only.
    final message = error.message
        .toLowerCase()
        .replaceAll('_', ' ')
        .replaceAll('-', ' ');
    final saysInsufficient = message.contains('insufficient') ||
        message.contains('not enough') ||
        message.contains('недостаточно') ||
        message.contains('не хватает');
    final mentionsResources = message.contains('resource') ||
        message.contains('ресурс') ||
        message.contains('оо') ||
        message.contains('exchange point');
    return saysInsufficient && mentionsResources;
  }

  Future<int?> _fetchAndApplyWheelBalance(int userId) async {
    final info = await ApiClient.instance.getWheelInfo(userId);
    if (!mounted || ApiClient.instance.currentUser?.id != userId) return null;

    final balance = info['resourceBalance'];
    final cost = info['spinCost'];
    if (balance is! int || cost is! int || cost <= 0) {
      throw const FormatException('Не удалось обновить баланс колеса.');
    }

    setState(() {
      _serverBalance = balance;
      _spinCost = cost;
    });
    widget.onResourceBalanceChanged?.call(balance);
    return balance;
  }

  void _showInsufficientResourcesNotice({
    required int requiredAmount,
    required int? availableAmount,
  }) {
    if (!mounted) return;

    final shortage = availableAmount == null
        ? null
        : (requiredAmount > availableAmount
            ? requiredAmount - availableAmount
            : 0);

    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        final gold = const Color(0xFFFFD36A);
        final emerald = const Color(0xFF176B49);
        final hasConfirmedShortage = shortage != null && shortage > 0;

        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 28),
          child: Container(
            width: 360,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF176B49),
                  Color(0xFF104B37),
                  Color(0xFF0B392B),
                ],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: gold.withValues(alpha: 0.9),
                width: 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF000000).withValues(alpha: 0.38),
                  blurRadius: 28,
                  offset: const Offset(0, 14),
                ),
                BoxShadow(
                  color: emerald.withValues(alpha: 0.32),
                  blurRadius: 24,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFFE6A1), Color(0xFFE9AC3D)],
                        ),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: gold.withValues(alpha: 0.28),
                            blurRadius: 14,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.account_balance_wallet_rounded,
                        color: Color(0xFF17432F),
                        size: 25,
                      ),
                    ),
                    const SizedBox(width: 13),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Не хватает ОО',
                            style: TextStyle(
                              color: Color(0xFFFFF8E8),
                              fontSize: 19,
                              height: 1.1,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Колесо пока не готово к вращению',
                            style: TextStyle(
                              color: Color(0xFFD8F0E2),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Закрыть',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Color(0xFFE7F4EA),
                        size: 21,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: const Color(0xFF062C20).withValues(alpha: 0.42),
                    borderRadius: BorderRadius.circular(17),
                    border: Border.all(
                      color: const Color(0xFFB4E7C5).withValues(alpha: 0.24),
                    ),
                  ),
                  child: Column(
                    children: [
                      _buildResourceNoticeValue(
                        label: 'Стоимость вращения',
                        value: '${_formatNumber(requiredAmount)} ОО',
                      ),
                      const SizedBox(height: 12),
                      _buildResourceNoticeValue(
                        label: 'Твой баланс',
                        value: availableAmount == null
                            ? 'Не удалось обновить'
                            : '${_formatNumber(availableAmount)} ОО',
                      ),
                      if (hasConfirmedShortage) ...[
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Divider(
                            height: 1,
                            color: Color(0x4DFFFFFF),
                          ),
                        ),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Не хватает',
                                style: TextStyle(
                                  color: Color(0xFFE6F4E9),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              '${_formatNumber(shortage)} ОО',
                              style: TextStyle(
                                color: gold,
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ] else if (availableAmount == null) ...[
                        const SizedBox(height: 10),
                        const Text(
                          'Не удалось подтвердить баланс. Проверь подключение и попробуй ещё раз.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFFFFE8B4),
                            fontSize: 12,
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 17),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: gold,
                      foregroundColor: const Color(0xFF173B2B),
                      elevation: 3,
                      shadowColor: gold.withValues(alpha: 0.3),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text(
                      'Понятно',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildResourceNoticeValue({
    required String label,
    required String value,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: Color(0xFFD8EDE0),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(
            color: Color(0xFFFFFCF2),
            fontSize: 14,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }

  Future<void> _animateToSector(int selectedIndex) async {
    const fullTurn = 2 * math.pi;
    const sectorAngle = fullTurn / 8;

    // Preserve the angle reached by the waiting animation, then decelerate
    // from that exact position to the category chosen by the backend.
    final currentAngle = _spinAnimation.value;
    _spinController.stop(canceled: false);
    _rotation = currentAngle;
    _spinController.duration = const Duration(milliseconds: 5200);

    final targetModulo = ((8 - selectedIndex) % 8) * sectorAngle;
    final currentModulo = _rotation % fullTurn;
    final correction = (targetModulo - currentModulo + fullTurn) % fullTurn;
    final targetRotation = _rotation + 6 * fullTurn + correction;

    _spinAnimation = Tween<double>(
      begin: _rotation,
      end: targetRotation,
    ).animate(CurvedAnimation(
      parent: _spinController,
      curve: Curves.easeOutCubic,
    ));

    await _spinController.forward(from: 0).orCancel;
    if (!mounted) return;
    setState(() {
      _rotation = targetRotation;
      _spinAnimation = AlwaysStoppedAnimation<double>(_rotation);
    });
  }

  Future<void> _refreshAfterSpin(
    int userId,
    Map<String, dynamic> result,
  ) async {
    try {
      final rewardType = result['rewardType'];
      if (rewardType == 'bonus') {
        await BonusInventoryService.instance.refresh(userId);
      } else {
        final generation = await ResourceCache.instance.markDirty(userId);
        final snapshot = ResourceSnapshot.fromJson(
          await ApiClient.instance.getResourceSnapshot(userId),
        );
        await ResourceCache.instance.save(userId, snapshot, generation);
      }
      final displayed = await ResourceCache.instance.displayBalance(userId);
      if (!mounted || ApiClient.instance.currentUser?.id != userId) return;
      setState(() => _serverBalance = displayed ?? _serverBalance);
      widget.onResourceBalanceChanged?.call(displayed);
    } catch (error) {
      // The spin is already committed server-side. Do not report it as failed;
      // the next resource/inventory refresh will reconcile the local cache.
      debugPrint('Wheel post-spin refresh error: ${error.runtimeType}');
      final balance = result['resourceBalance'];
      if (balance is int && mounted) {
        setState(() => _serverBalance = balance);
        widget.onResourceBalanceChanged?.call(balance);
      }
    }
  }

  Future<void> _showSpinResult(Map<String, dynamic> result) {
    final categoryCode = result['categoryCode'] as String? ?? '';
    _WheelPrizeCategory? category;
    for (final item in _sectors) {
      if (item.code == categoryCode) {
        category = item;
        break;
      }
    }
    final categoryName = result['categoryName'] as String? ?? category?.title ?? 'Награда';
    final rarityName = result['rarityName'] as String? ?? 'Обычная';
    final rewardName = result['rewardName'] as String? ?? categoryName;
    final rewardType = result['rewardType'] as String? ?? '';
    final amount = result['rewardAmount'];
    final duplicate = result['duplicateConverted'] == true;
    final routePlaceholder = result['routePlaceholder'] == true;
    _WheelRarity? rarity;
    for (final item in _rarities) {
      if (item.name == rarityName) {
        rarity = item;
        break;
      }
    }
    final rarityColor = rarity?.color ?? const Color(0xFFAEBBB5);

    String detail;
    if (routePlaceholder) {
      detail = 'Этот сектор уже отмечен на карте, но система маршрутов пока готовится. Очки за вращение списаны, маршрут будет добавлен позже.';
    } else if (duplicate) {
      detail = 'Предмет уже есть в коллекции. Вместо повтора начислено ${amount ?? result['duplicateCompensation'] ?? 0} ОО.';
    } else if (rewardType == 'resource') {
      detail = 'Начислено ${amount ?? 0} ОО на ваш баланс.';
    } else if (rewardType == 'bonus') {
      final duration = result['durationDays'];
      detail = duration is int && duration > 0
          ? 'В инвентарь добавлен 1 предмет. Длительность действия: $duration дн.'
          : 'В инвентарь добавлен 1 предмет.';
    } else if (rewardType == 'cosmetic') {
      detail = 'Новый предмет добавлен в коллекцию. Его можно выбрать в профиле.';
    } else {
      detail = rewardName;
    }

    final replayed = result['replayed'] == true;
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (dialogContext) => Dialog(
        backgroundColor: _surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: rarityColor.withValues(alpha: 0.75)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                routePlaceholder ? Icons.location_on_rounded : Icons.auto_awesome_rounded,
                color: routePlaceholder ? const Color(0xFFFF766A) : const Color(0xFFF0C35B),
                size: 36,
              ),
              const SizedBox(height: 12),
              Text(
                replayed ? 'РЕЗУЛЬТАТ ВРАЩЕНИЯ' : 'ПОЗДРАВЛЯЕМ!',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                rewardName,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _text,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                categoryName,
                textAlign: TextAlign.center,
                style: const TextStyle(color: _secondary, fontSize: 12),
              ),
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: rarityColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: rarityColor.withValues(alpha: 0.6)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  child: Text(
                    rarityName,
                    style: TextStyle(
                      color: rarityColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _secondary,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: _mint,
                    foregroundColor: const Color(0xFF06251B),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text(
                    'Понятно',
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

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: _surfaceLight,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ));
  }

  Widget _buildHeaderButton({
    required Widget icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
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

  Widget _buildWheel() {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final double wheelSize = math.min(screenWidth - 48, 430.0).toDouble();

    return SizedBox(
      height: wheelSize + 38,
      width: double.infinity,
      child: Stack(
        alignment: Alignment.topCenter,
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: 36,
            child: SizedBox(
              width: wheelSize,
              height: wheelSize,
              child: AnimatedBuilder(
                // Listen to the stable controller, not the replaceable Tween.
                // This prevents missed subscriptions between consecutive spins.
                animation: _spinController,
                builder: (context, child) => Transform.rotate(
                  angle: _spinAnimation.value,
                  child: child,
                ),
                child: Image.asset(
                  'assets/wheel/wheel_inner.png',
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                ),
              ),
            ),
          ),
          // Внешний контур и все лампочки — отдельный неподвижный слой.
          // Он находится поверх вращающегося диска, поэтому огни не вращаются.
          Positioned(
            top: 36,
            child: SizedBox(
              width: wheelSize,
              height: wheelSize,
              child: Image.asset(
                'assets/wheel/wheel_frame.png',
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
              ),
            ),
          ),
          // Указатель остаётся отдельным неподвижным верхним слоем.
          Positioned(
            top: 36,
            child: SizedBox(
              width: wheelSize,
              height: wheelSize,
              child: Image.asset(
                'assets/wheel/wheel_pointer.png',
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
              ),
            ),
          ),
          Positioned(
            top: 10,
            left: 16,
            child: _buildHeaderButton(
              icon: const _WheelInventoryIcon(),
              tooltip: 'Инвентарь',
              onPressed: widget.onInventoryPressed,
            ),
          ),
          Positioned(
            top: 10,
            right: 16,
            child: _buildHeaderButton(
              icon: const _WheelProfileIcon(),
              tooltip: 'Профиль',
              onPressed: widget.onProfilePressed,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResourceBalance() {
    return Container(
      width: double.infinity,
      height: 70,
      padding: const EdgeInsets.symmetric(horizontal: 13),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: _border, width: 1),
      ),
      child: Row(
        children: [
          Image.asset(
            'assets/shared/resource_coins.png',
            width: 48,
            height: 48,
            fit: BoxFit.contain,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ВАШИ ОЧКИ ОБМЕНА',
                  style: TextStyle(
                    color: _muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.35,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatNumber(_serverBalance ?? widget.resourceBalance),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _text,
                    fontSize: 28,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpinButton() {
    return SizedBox(
      width: double.infinity,
      height: 58,
      child: FilledButton(
        onPressed: _isSpinning
            ? null
            : _isLoading
                ? null
                : _loadError != null
                    ? _loadWheelInfo
                    : _spin,
        style: FilledButton.styleFrom(
          backgroundColor: _mint,
          disabledBackgroundColor: _mint.withValues(alpha: 0.62),
          foregroundColor: const Color(0xFF06251B),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          elevation: 0,
        ),
        child: Text(
          _isSpinning
              ? 'Крутится...'
              : _isLoading
                  ? 'Загрузка...'
                  : _loadError != null
                      ? 'Повторить загрузку'
                      : 'Крутить',
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, String subtitle) {
    return Column(
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: _text,
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: _muted,
            fontSize: 11,
            height: 1.35,
          ),
        ),
      ],
    );
  }

  Widget _buildChanceTable() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(15, 11, 15, 10),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: _border),
      ),
      child: Column(
        children: [
          const Text(
            'Категории наград',
            style: TextStyle(
              color: Color(0xFF9BE5CC),
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          for (var index = 0; index < _chanceRows.length; index++) ...[
            _buildChanceRow(_chanceRows[index]),
            if (index != _chanceRows.length - 1)
              Divider(
                color: _border.withValues(alpha: 0.55),
                height: 1,
                thickness: 0.7,
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildChanceRow(_WheelChanceRow row) {
    return SizedBox(
      height: 35,
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: row.color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              row.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _secondary,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Text(
            '${_categoryChances[row.code] ?? row.chance}%',
            style: const TextStyle(
              color: Color(0xFFF0D18B),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRarityCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: _border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _buildRarityTile(_rarities[0])),
              const SizedBox(width: 10),
              Expanded(child: _buildRarityTile(_rarities[1])),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _buildRarityTile(_rarities[2])),
              const SizedBox(width: 10),
              Expanded(child: _buildRarityTile(_rarities[3])),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRarityTile(_WheelRarity rarity) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: _surfaceLight.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: rarity.color.withValues(alpha: 0.48)),
      ),
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: rarity.color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              rarity.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _secondary,
                fontSize: 9,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Text(
            '${_rarityChances[rarity.code] ?? rarity.chance}%',
            style: const TextStyle(
              color: Color(0xFFF0D18B),
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDuplicateHint() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF10382B),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.help_outline_rounded,
              color: _mint,
              size: 16,
            ),
          ),
          const SizedBox(width: 9),
          const Expanded(
            child: Text(
              'Повторная косметика превращается в очки обмена. Размер компенсации зависит от редкости предмета и шанса его выпадения.',
              style: TextStyle(
                color: _muted,
                fontSize: 9,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: ExpeditionBackgroundPainter(),
            ),
          ),
        ),
        ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            overscroll: false,
          ),
          child: SingleChildScrollView(
            physics: _isSpinning
                ? const NeverScrollableScrollPhysics()
                : const ClampingScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 20),
            child: Column(
              children: [
                _buildWheel(),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    children: [
                      _buildResourceBalance(),
                      const SizedBox(height: 14),
                      _buildSpinButton(),
                      if (_loadError != null) ...[
                        const SizedBox(height: 7),
                        Text(
                          _loadError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFFFA59C), fontSize: 10),
                        ),
                      ],
                      const SizedBox(height: 7),
                      Text(
                        'Одно вращение — $_spinCost ОО',
                        style: const TextStyle(
                          color: _secondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 18),
                      _buildSectionTitle(
                        'Шансы выпадения',
                        'Вероятности категорий и редкостей наград',
                      ),
                      const SizedBox(height: 16),
                      _buildChanceTable(),
                      const SizedBox(height: 17),
                      _buildSectionTitle(
                        'Редкость наград',
                        'Общее соотношение редкостей',
                      ),
                      const SizedBox(height: 14),
                      _buildRarityCard(),
                      const SizedBox(height: 14),
                      _buildDuplicateHint(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_isSpinning)
          const Positioned.fill(
            child: ModalBarrier(
              dismissible: false,
              color: Colors.transparent,
            ),
          ),
      ],
    );
  }
}

/// Тот же рисунок рюкзака с замком, что используется на главной странице.
class _WheelInventoryIcon extends StatelessWidget {
  const _WheelInventoryIcon();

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

/// Тот же контур профиля, который используется на главной странице.
class _WheelProfileIcon extends StatelessWidget {
  const _WheelProfileIcon();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(30, 30),
      painter: _WheelProfileIconPainter(),
    );
  }
}

class _WheelProfileIconPainter extends CustomPainter {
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
  bool shouldRepaint(covariant _WheelProfileIconPainter oldDelegate) => false;
}

class _WheelPrizeCategory {
  const _WheelPrizeCategory({
    required this.code,
    required this.title,
    required this.chance,
  });

  final String code;
  final String title;
  final int chance;
}

class _WheelChanceRow {
  const _WheelChanceRow(this.code, this.title, this.chance, this.color);

  final String code;
  final String title;
  final int chance;
  final Color color;
}

class _WheelRarity {
  const _WheelRarity({
    required this.code,
    required this.name,
    required this.chance,
    required this.color,
  });

  final String code;
  final String name;
  final int chance;
  final Color color;
}
