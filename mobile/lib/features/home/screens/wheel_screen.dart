import 'dart:math' as math;

import 'package:flutter/material.dart';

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
  });

  final int? resourceBalance;
  final VoidCallback onInventoryPressed;
  final VoidCallback onProfilePressed;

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
    _WheelPrizeCategory(code: 'find', title: 'Находка', chance: 5),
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
    _WheelRarity(name: 'Обычная', chance: 40, color: Color(0xFFAEBBB5)),
    _WheelRarity(name: 'Редкая', chance: 30, color: Color(0xFF53C9DC)),
    _WheelRarity(name: 'Эпическая', chance: 20, color: Color(0xFFB67BEA)),
    _WheelRarity(name: 'Легендарная', chance: 10, color: Color(0xFFF0C35B)),
  ];

  static const List<_WheelChanceRow> _chanceRows = [
    _WheelChanceRow('Очки обмена', 25, Color(0xFFF0C35B)),
    _WheelChanceRow('Модификатор ×1.5', 16, Color(0xFF59D9AD)),
    _WheelChanceRow('Модификатор ×2', 10, Color(0xFF79E0C1)),
    _WheelChanceRow('Заморозка серии', 14, Color(0xFF62C6DC)),
    _WheelChanceRow('Рамка профиля', 15, Color(0xFF35CDA0)),
    _WheelChanceRow('Фон профиля', 10, Color(0xFF83DCC0)),
    _WheelChanceRow('Титул', 5, Color(0xFFE9BC58)),
    _WheelChanceRow('Находка', 5, Color(0xFF8DD6C3)),
  ];

  late final AnimationController _spinController;
  late Animation<double> _spinAnimation;
  final math.Random _random = math.Random.secure();

  double _rotation = 0;
  bool _isSpinning = false;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5200),
    );
    _spinAnimation = AlwaysStoppedAnimation<double>(_rotation);
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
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

  T _chooseWeighted<T>(List<T> values, int Function(T) weightOf) {
    final totalWeight = values.fold<int>(0, (sum, value) => sum + weightOf(value));
    var roll = _random.nextInt(totalWeight);
    for (final value in values) {
      roll -= weightOf(value);
      if (roll < 0) return value;
    }
    return values.last;
  }

  Future<void> _spin() async {
    if (_isSpinning) return;

    final selectedCategory = _chooseWeighted(
      _sectors,
      (category) => category.chance,
    );
    final selectedRarity = _chooseWeighted(
      _rarities,
      (rarity) => rarity.chance,
    );

    const sectorAngle = 2 * math.pi / 8;
    final selectedIndex = _sectors.indexOf(selectedCategory);
    final targetModulo = ((8 - selectedIndex) % 8) * sectorAngle;
    final currentModulo = _rotation % (2 * math.pi);
    final correction = (targetModulo - currentModulo + 2 * math.pi) %
        (2 * math.pi);
    final targetRotation = _rotation + 6 * 2 * math.pi + correction;

    _spinAnimation = Tween<double>(
      begin: _rotation,
      end: targetRotation,
    ).animate(
      CurvedAnimation(
        parent: _spinController,
        curve: Curves.easeOutCubic,
      ),
    );

    setState(() => _isSpinning = true);

    try {
      await _spinController.forward(from: 0).orCancel;
    } on TickerCanceled {
      return;
    }

    if (!mounted) return;

    setState(() {
      _rotation = targetRotation;
      _isSpinning = false;
    });

    await _showDemoResult(selectedCategory, selectedRarity);
  }

  Future<void> _showDemoResult(
    _WheelPrizeCategory category,
    _WheelRarity rarity,
  ) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (dialogContext) => Dialog(
        backgroundColor: _surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: _border.withValues(alpha: 0.9)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                color: Color(0xFFF0C35B),
                size: 34,
              ),
              const SizedBox(height: 12),
              const Text(
                'ТЕСТОВОЕ ВРАЩЕНИЕ',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                category.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _text,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: rarity.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: rarity.color.withValues(alpha: 0.6)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  child: Text(
                    rarity.name,
                    style: TextStyle(
                      color: rarity.color,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Это проверка анимации. Очки обмена не списаны, награда не начислена.',
                textAlign: TextAlign.center,
                style: TextStyle(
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

  Widget _buildHeaderButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Material(
      color: const Color(0xFF104638).withValues(alpha: 0.96),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            width: 58,
            height: 58,
            child: Icon(icon, color: const Color(0xFFB7D3C9), size: 29),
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
                animation: _spinAnimation,
                builder: (context, child) => Transform.rotate(
                  angle: _spinAnimation.value,
                  child: child,
                ),
                child: Image.asset(
                  'assets/wheel/wheel_disc.png',
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                ),
              ),
            ),
          ),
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
              icon: Icons.inventory_2_outlined,
              tooltip: 'Инвентарь',
              onPressed: widget.onInventoryPressed,
            ),
          ),
          Positioned(
            top: 10,
            right: 16,
            child: _buildHeaderButton(
              icon: Icons.person_outline_rounded,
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
                  _formatNumber(widget.resourceBalance),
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
        onPressed: _isSpinning ? null : _spin,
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
          _isSpinning ? 'Крутится...' : 'Крутить',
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
            '${row.chance}%',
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
            '${rarity.chance}%',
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
            physics: const ClampingScrollPhysics(),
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
                      const SizedBox(height: 7),
                      const Text(
                        'Одно вращение — 100 ОО',
                        style: TextStyle(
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
      ],
    );
  }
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
  const _WheelChanceRow(this.title, this.chance, this.color);

  final String title;
  final int chance;
  final Color color;
}

class _WheelRarity {
  const _WheelRarity({
    required this.name,
    required this.chance,
    required this.color,
  });

  final String name;
  final int chance;
  final Color color;
}
