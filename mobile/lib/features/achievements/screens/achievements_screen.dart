import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/network/api_client.dart';
import '../models/achievement_snapshot.dart';
import '../services/achievement_service.dart';

class AchievementsScreen extends StatefulWidget {
  const AchievementsScreen({super.key, required this.userId, required this.revision,
    required this.online, required this.onInventory, required this.onProfile,
    required this.prepareClaim, required this.onRewardsUpdated});
  final int userId, revision;
  final bool online;
  final VoidCallback onInventory, onProfile;
  final Future<bool> Function() prepareClaim;
  final Future<void> Function() onRewardsUpdated;
  @override
  State<AchievementsScreen> createState() => _AchievementsScreenState();
}

class _AchievementsScreenState extends State<AchievementsScreen> {
  static const surface = Color(0xFF0D2922), tile = Color(0xFF12372F),
      border = Color(0xFF245448), mint = Color(0xFF32CFA0),
      amber = Color(0xFFE5B15F), muted = Color(0xFF8DA99E), ink = Color(0xFFEFF8F3);
  final _service = AchievementService.instance;
  AchievementSnapshot? _snapshot;
  int? _pending;
  int _localSteps = 0;
  bool _busy = false, _refreshing = false, _refreshAgain = false, _stale = true;
  bool get _active => mounted && ApiClient.instance.currentUser?.id == widget.userId;
  String? _error;
  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }
  @override
  void didUpdateWidget(covariant AchievementsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision || oldWidget.online != widget.online) {
      unawaited(_refresh());
    }
  }
  Future<void> _refresh() async {
    if (!_active) return;
    if (_busy || _refreshing) { _refreshAgain = true; return; }
    setState(() { _refreshing = true; _error = null; });
    try {
      final cached = await _service.cached(widget.userId);
      final pending = await _service.pending(widget.userId);
      final localSteps = await _service.localSteps(widget.userId);
      if (!_active) return;
      setState(() { _snapshot ??= cached; _pending = pending; _localSteps = localSteps; });
      if (widget.online) {
        final fresh = await _service.refresh(widget.userId);
        if (_active) setState(() { _snapshot = fresh; _stale = false; });
      } else if (_active) {
        setState(() => _stale = true);
      }
    } catch (_) {
      if (_active) setState(() { _stale = true; _error = 'Не удалось обновить достижения.'; });
    } finally {
      if (_active) {
        setState(() => _refreshing = false);
        if (_refreshAgain) { _refreshAgain = false; unawaited(_refresh()); }
      }
    }
  }
  Future<void> _claim(int id) async {
    if (!_active || _busy || _refreshing || !widget.online) return;
    setState(() { _busy = true; _error = null; });
    try {
      // A retry is safe even if the previous reply was lost. The server
      // deduplicates by user and achievement, not by a client-generated amount.
      if (_pending == null && !await widget.prepareClaim()) {
        throw StateError('Sync failed');
      }
      if (!_active) return;
      final result = await _service.claim(widget.userId, id);
      if (!_active) return;
      setState(() { _snapshot = result.snapshot; _pending = id; _stale = false; });
      await widget.onRewardsUpdated();
      if (!_active) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      await showDialog<void>(context: context, barrierDismissible: false,
        builder: (context) => AlertDialog(
          backgroundColor: surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: const BorderSide(color: border)),
          title: const Text('Достижение получено!', textAlign: TextAlign.center, style: TextStyle(color: ink, fontWeight: FontWeight.bold)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Image.asset(result.achievement.asset, width: 100, height: 100, filterQuality: FilterQuality.high),
            const SizedBox(height: 12),
            Text(result.achievement.name, textAlign: TextAlign.center, style: const TextStyle(color: ink, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12), const Text('Ваша награда', style: TextStyle(color: muted)),
            const SizedBox(height: 8), Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Image.asset('assets/shared/resource_coins.png', width: 44, height: 44),
              Text('+${result.achievement.reward} ОО', style: const TextStyle(color: amber, fontSize: 24, fontWeight: FontWeight.bold)),
            ]),
          ]),
          actions: [SizedBox(width: double.infinity, child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: mint, foregroundColor: surface),
            onPressed: () => Navigator.of(context).pop(), child: const Text('Отлично')))],
        ));
      if (_active) await _service.acknowledge(widget.userId, id);
    } catch (_) {
      if (_active) setState(() => _error = 'Не удалось получить награду. Повторите попытку.');
    } finally {
      if (_active) {
        try {
          final pending = await _service.pending(widget.userId);
          if (_active) setState(() => _pending = pending);
        } catch (_) { /* Keep the retry available after a storage error. */ }
      }
      if (_active) {
        setState(() => _busy = false);
        if (_refreshAgain) { _refreshAgain = false; unawaited(_refresh()); }
      }
    }
  }
  BoxDecoration _decoration({Color color = surface, Color line = border, double radius = 16}) =>
      BoxDecoration(color: color, border: Border.all(color: line), borderRadius: BorderRadius.circular(radius));
  Widget _stat(IconData icon, int value, String label) => Expanded(child: Container(
    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 3), decoration: _decoration(color: tile),
    child: Column(children: [Icon(icon, color: mint, size: 23),
      Text('$value', style: const TextStyle(color: ink, fontSize: 24, fontWeight: FontWeight.bold)),
      Text(label, textAlign: TextAlign.center, style: const TextStyle(color: muted, fontSize: 11))]),
  ));
  String _number(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');
  String _target(Achievement a) => a.category == 'STEPS' ? switch (a.target) {
    100000 => '100 тыс.', 1000000 => '1 млн', 10000000 => '10 млн', _ => _number(a.target),
  } : a.category == 'STREAK' ? '${a.target} дней' : '${a.target}';
  Widget _card(Achievement a) {
    final canClaim = a.available && widget.online && !_stale && !_busy && !_refreshing && _pending == null;
    return Expanded(child: Container(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 5),
      decoration: _decoration(color: a.available ? const Color(0xFF332C1E) : tile,
        line: a.available ? amber : border, radius: 12),
      child: Column(children: [
        Opacity(opacity: a.claimed || a.available ? 1 : .28,
          child: Image.asset(a.asset, width: 48, height: 48)),
        Text(_target(a), style: TextStyle(color: a.claimed || a.available ? ink : muted, fontSize: 12, fontWeight: FontWeight.w600)),
        if (a.available) SizedBox(height: 32, child: TextButton(
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4), minimumSize: const Size(0, 30),
            backgroundColor: const Color(0xFF9C743D), foregroundColor: Colors.white,
            disabledBackgroundColor: const Color(0xFF514936), disabledForegroundColor: muted),
          onPressed: canClaim ? () => unawaited(_claim(a.id)) : null,
          child: const Text('Забрать', style: TextStyle(fontSize: 11))))
        else Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(a.claimed ? '✓ Получено' : 'Закрыто',
          style: TextStyle(color: a.claimed ? mint : muted, fontSize: 11))),
      ]),
    ));
  }
  Widget _category(AchievementSnapshot s, int index) {
    const titles = ['Шаги', 'Серия дней', 'Задания', 'Вращения колеса', 'Основные квесты'];
    const units = ['шагов', 'дней', 'заданий', 'вращений', 'маршрутов'];
    final entries = s.category(AchievementSnapshot.categories[index]);
    return Container(padding: const EdgeInsets.all(9), margin: const EdgeInsets.only(bottom: 12), decoration: _decoration(),
      child: Column(children: [Text(titles[index], style: const TextStyle(color: ink, fontSize: 15, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8), Row(children: [for (var i = 0; i < entries.length; i++) ...[
          if (i > 0) const SizedBox(width: 4), _card(entries[i]),
        ]]), const SizedBox(height: 7), Text('${_number(s.progress[AchievementSnapshot.progressKeys[index]]!)} ${units[index]}',
          style: const TextStyle(color: muted, fontSize: 12)),
        if (index == 0 && (_stale || !widget.online) && _localSteps > s.progress['steps']!)
          Text('Локально: не менее ${_number(_localSteps)} шагов. Ожидается подтверждение.',
            textAlign: TextAlign.center, style: const TextStyle(color: amber, fontSize: 11)),
      ]),
    );
  }
  @override
  Widget build(BuildContext context) {
    final s = _snapshot;
    return RefreshIndicator(onRefresh: _refresh, child: ListView(
      physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(12, 12, 12, 16), children: [
        Row(children: [
          _AchievementsHeaderAction(
            icon: const _AchievementsInventoryIcon(),
            tooltip: 'Инвентарь',
            onPressed: widget.onInventory,
          ),
          const SizedBox(width: 8),
          const Expanded(child: Column(children: [Text('Достижения', textAlign: TextAlign.center,
            style: TextStyle(color: ink, fontSize: 23, fontWeight: FontWeight.bold)),
            Text('Ваши успехи на пути приключений', textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 11))])),
          const SizedBox(width: 8),
          _AchievementsHeaderAction(
            icon: const _AchievementsProfileIcon(),
            tooltip: 'Профиль',
            onPressed: widget.onProfile,
          ),
        ]),
        const SizedBox(height: 12),
        if (_refreshing || _busy) const LinearProgressIndicator(color: mint),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: const TextStyle(color: amber))),
        if (_stale || !widget.online) const Padding(padding: EdgeInsets.all(8), child: Text('Последние подтверждённые данные. Для получения награды нужно подключение.', style: TextStyle(color: muted))),
        if (_pending != null) FilledButton(onPressed: widget.online && !_busy && !_refreshing ? () => unawaited(_claim(_pending!)) : null,
          child: const Text('Получить результат награды')),
        if (s == null) ...[
          if (!_refreshing) const Padding(padding: EdgeInsets.all(16), child: Text('Достижения ещё не загружены.', style: TextStyle(color: ink))),
          TextButton(onPressed: _refreshing ? null : () => unawaited(_refresh()), child: const Text('Обновить')),
        ] else ...[
          Container(padding: const EdgeInsets.all(14), decoration: _decoration(color: tile), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.local_fire_department_rounded, color: Colors.orange, size: 60), const SizedBox(width: 20),
            Column(children: [const Text('Максимальная серия', style: TextStyle(color: muted)),
              Text('${s.longestStreak} дней', style: const TextStyle(color: amber, fontSize: 28, fontWeight: FontWeight.bold))])])),
          const SizedBox(height: 14), const Center(child: Text('Выполнено ежедневных заданий', style: TextStyle(color: ink))), const SizedBox(height: 8),
          Row(children: [_stat(Icons.directions_walk, s.dailyTasks['dailyGoal']!, 'Цель по шагам'), const SizedBox(width: 5),
            _stat(Icons.schedule, s.dailyTasks['walkingTime']!, 'Прогулка'), const SizedBox(width: 5),
            _stat(Icons.location_on, s.dailyTasks['shortRoute']!, 'Маршрут')]),
          const SizedBox(height: 20), Row(children: [const Expanded(child: Text('Коллекция достижений', style: TextStyle(color: ink, fontSize: 18, fontWeight: FontWeight.bold))),
            Text('${s.claimedCount} / ${s.entries.length}', style: const TextStyle(color: mint, fontWeight: FontWeight.bold))]),
          const SizedBox(height: 8), ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: s.claimedCount / s.entries.length, color: mint, backgroundColor: border, minHeight: 6)),
          const SizedBox(height: 16), for (var i = 0; i < 5; i++) _category(s, i),
        ],
      ],
    ));
  }
}

/// The exact circular header action used by the home screen.
class _AchievementsHeaderAction extends StatelessWidget {
  const _AchievementsHeaderAction({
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

/// The same backpack-and-lock icon used on the home screen.
class _AchievementsInventoryIcon extends StatelessWidget {
  const _AchievementsInventoryIcon();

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

/// The same outline profile icon used on the home screen.
class _AchievementsProfileIcon extends StatelessWidget {
  const _AchievementsProfileIcon();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(30, 30),
      painter: _AchievementsProfileIconPainter(),
    );
  }
}

class _AchievementsProfileIconPainter extends CustomPainter {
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
  bool shouldRepaint(covariant _AchievementsProfileIconPainter oldDelegate) => false;
}
