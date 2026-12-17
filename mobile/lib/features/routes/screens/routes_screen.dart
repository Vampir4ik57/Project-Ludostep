import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/network/api_client.dart';
import '../models/route_snapshot.dart';
import '../services/route_service.dart';
import '../widgets/journey_map.dart';

class RoutesScreen extends StatefulWidget {
  const RoutesScreen({super.key, required this.userId, required this.syncRevision,
    required this.localRevision, required this.online, required this.prepareSwitch,
    required this.onInventory, required this.onProfile});
  final int userId, syncRevision, localRevision;
  final bool online;
  final Future<bool> Function() prepareSwitch;
  final VoidCallback onInventory, onProfile;
  @override
  State<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends State<RoutesScreen> {
  final _service = RouteService.instance;
  final _liveState = ValueNotifier<RouteState?>(null);
  RouteState? get _state => _liveState.value;
  set _state(RouteState? value) => _liveState.value = value;
  @override
  void dispose() {
    _liveState.dispose();
    super.dispose();
  }
  bool _busy = false, _refreshing = false, _queued = false, _queuedNetwork = false;
  bool _stale = true;
  String? _error;
  bool get _active => mounted && ApiClient.instance.currentUser?.id == widget.userId;
  @override
  void initState() {
    super.initState();
    unawaited(_refresh(network: true));
  }
  @override
  void didUpdateWidget(covariant RoutesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final network = oldWidget.syncRevision != widget.syncRevision || oldWidget.online != widget.online;
    if (network || oldWidget.localRevision != widget.localRevision) {
      unawaited(_refresh(network: network));
    }
  }
  void _drain() {
    if (!_active || !_queued) return;
    final network = _queuedNetwork;
    _queued = _queuedNetwork = false;
    unawaited(_refresh(network: network));
  }
  Future<void> _refresh({required bool network}) async {
    if (!_active) return;
    if (_busy || _refreshing) {
      _queued = true;
      _queuedNetwork |= network;
      return;
    }
    setState(() { _refreshing = true; if (network) _error = null; });
    try {
      final cached = await _service.cached(widget.userId);
      if (!_active) return;
      if (cached != null) setState(() => _state = cached);
      if (network && widget.online) {
        final fresh = await _service.refresh(widget.userId);
        if (_active) setState(() { _state = fresh; _stale = false; });
      } else if (!widget.online && _active) {
        setState(() => _stale = true);
      }
    } catch (_) {
      if (_active) setState(() { _stale = true; _error = 'Не удалось обновить путешествие.'; });
    } finally {
      if (_active) { setState(() => _refreshing = false); _drain(); }
    }
  }
  Future<void> _select(int? id) async {
    if (!_active || id == null || _busy || _refreshing || !widget.online ||
        id == _state?.snapshot.selectedRouteId) return;
    setState(() { _busy = true; _error = null; });
    try {
      final state = await _service.select(widget.userId, id, widget.prepareSwitch);
      if (_active) setState(() { _state = state; _stale = false; _selectedPointId = null; _mapTouched = false; });
    } catch (_) {
      if (!_active) return;
      try {
        final cached = await _service.cached(widget.userId);
        if (_active) setState(() => _state = cached);
      } catch (_) {
        if (_active) setState(() => _state = null);
      }
      if (_active) {
        setState(() { _stale = true; _error = 'Смена не подтверждена. Обновите данные сервера.'; });
        _queued = _queuedNetwork = true;
      }
    } finally {
      if (_active) { setState(() => _busy = false); _drain(); }
    }
  }
  static const _surface = Color(0xFF0D2922), _tile = Color(0xFF12372F),
      _border = Color(0xFF245448), _mint = Color(0xFF32CFA0),
      _muted = Color(0xFF8DA99E), _ink = Color(0xFFEFF8F3), _gold = Color(0xFFE5B15F);
  BoxDecoration _decoration({Color color = _tile, Color border = _border}) => BoxDecoration(
    color: color, border: Border.all(color: border), borderRadius: BorderRadius.circular(14));
  Widget _text(String text, {double size = 14, Color color = _ink, bool bold = false}) => Text(text,
    style: TextStyle(color: color, fontSize: size, fontWeight: bold ? FontWeight.w700 : FontWeight.normal));
  String _km(double n) => n.toStringAsFixed(n == n.roundToDouble() ? 0 : 3).replaceAll('.', ',');
  String _percent(double n) => '${(n * 100).toStringAsFixed(1).replaceAll('.', ',')}%';
  double _ratio(double n, double total) => total <= 0 ? 1 : (n / total).clamp(0.0, 1.0).toDouble();
  Widget _bar(double value, {Color color = _mint}) => ClipRRect(borderRadius: BorderRadius.circular(8),
    child: LinearProgressIndicator(value: value, minHeight: 6, color: color, backgroundColor: _border));
  Widget _image(String? path, {double? width, double? height}) => ClipRRect(
    borderRadius: BorderRadius.circular(10), child: SizedBox(width: width, height: height,
      child: path != null && path.startsWith('assets/') ? Image.asset(path, fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _placeholder()) : _placeholder()));
  Widget _placeholder() => Image.asset('assets/routes/location_placeholder.png', fit: BoxFit.cover);
  String? _cover(Journey r) => r.coverImageUrl ?? (r.code == 'hobbiton_to_mount_doom' ? 'assets/routes/mount_doom.png' : null);
  Widget _button(String text, VoidCallback? action) => SizedBox(width: double.infinity, child: FilledButton(
    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF208E70), foregroundColor: _ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))), onPressed: action, child: Text(text)));
  Widget _panel(Widget child) => Container(padding: const EdgeInsets.all(12), decoration: _decoration(), child: child);
  Widget _dialog(String title, Widget child, BuildContext dialogContext) => Dialog(
    backgroundColor: _surface, insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: _border)),
    child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [IconButton(onPressed: () => Navigator.pop(dialogContext), icon: const Icon(Icons.arrow_back, color: _ink)),
          Expanded(child: _text(title, size: 19, bold: true))]),
        const Divider(color: _border), child,
      ])));

  Future<void> _open(JourneyPoint point) async {
    if (!_active || !(point.isFinish || (_state?.projection.reached(point) ?? false))) return;
    await showDialog<void>(context: context, builder: (ctx) => _dialog(point.name, Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _text('Запись №${point.pointOrder} · ${_km(point.distanceFromStart)} км', color: _mint),
        const SizedBox(height: 12),
        if (point.imageUrl != null) ...[AspectRatio(aspectRatio: 1.45, child: _image(point.imageUrl)), const SizedBox(height: 12)],
        _text(point.description ?? ((point.confirmed || point.isFinish) ? 'Запись пока не добавлена.' :
          'Точка достигнута предварительно. Запись станет доступна после синхронизации.'), size: 16),
        const SizedBox(height: 12), _button('Закрыть', () => Navigator.pop(ctx)),
      ]), ctx));
  }
  bool get _canSwitch => widget.online && !_busy && !_refreshing &&
      !(_state?.projection.selectionUncertain ?? true);
  Future<void> _choose(RouteState state) async {
    final id = await showDialog<int>(context: context, builder: (ctx) => _dialog('Ваши путешествия', Column(children: [
      _text('Можно выбрать активное путешествие', color: _muted, size: 12), const SizedBox(height: 12),
      LayoutBuilder(builder: (context, constraints) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final r in state.snapshot.routes) SizedBox(width: (constraints.maxWidth - 8) / 2,
          child: InkWell(borderRadius: BorderRadius.circular(14),
            onTap: r.selected || !_canSwitch ? null : () => Navigator.pop(ctx, r.id),
            child: Container(padding: const EdgeInsets.all(8), decoration: _decoration(border: r.completed ? _gold : r.selected ? _mint : _border),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AspectRatio(aspectRatio: 1.3, child: _image(_cover(r))), const SizedBox(height: 8),
                _text(r.name, bold: true), const SizedBox(height: 8),
                _text(r.completed ? '● Завершено' : r.selected ? '● Активно' : r.status == 'unlocked' ? 'Доступно' : '● Остановлено',
                  size: 12, color: r.completed ? _gold : r.selected ? _mint : _muted), const SizedBox(height: 6),
                _bar(_ratio(r.progressDistance, r.totalDistance), color: r.completed ? _gold : r.selected ? _mint : _muted),
                const SizedBox(height: 6), _text('${_percent(_ratio(r.progressDistance, r.totalDistance))} пройдено', size: 11, color: _muted),
              ])))),
        SizedBox(width: (constraints.maxWidth - 8) / 2, child: _panel(Column(children: [
          const SizedBox(height: 20), const Icon(Icons.add, color: _muted, size: 38), const SizedBox(height: 8),
          _text('Новое путешествие', color: _muted, bold: true), const SizedBox(height: 8),
          _text('Будет добавлено в будущих обновлениях', color: _muted, size: 11), const SizedBox(height: 20),
        ]))),
      ])), const SizedBox(height: 12),
      _text(widget.online ? 'Прогресс каждого путешествия сохраняется.' : 'Смена путешествия доступна только онлайн.', color: _muted, size: 12),
      const SizedBox(height: 8), _button('Закрыть', () => Navigator.pop(ctx)),
    ]), ctx));
    if (!_active || id == null || !_canSwitch) return;
    final accepted = await showDialog<bool>(context: context, builder: (ctx) => _dialog('Сменить путешествие?', Column(children: [
      _text('Текущий маршрут будет приостановлен. Пройденное расстояние и посещённые места сохранятся.'),
      const SizedBox(height: 12), _text('Новые шаги будут засчитываться в прогресс выбранного путешествия.'),
      const SizedBox(height: 16), _button('Подтвердить', () => Navigator.pop(ctx, true)),
      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена', style: TextStyle(color: _muted))),
    ]), ctx));
    if (_active && accepted == true) await _select(id);
  }
  int? _selectedPointId;
  bool _mapTouched = false;

  Widget _mapPanel(List<JourneyPoint> points, RouteProjection projection) {
    JourneyPoint? selected;
    for (final point in points) {
      if (point.id == _selectedPointId) { selected = point; break; }
    }
    final point = selected;
    final reached = point != null && projection.reached(point);
    final color = reached ? _mint : _muted;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: _decoration(color: _surface),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(padding: const EdgeInsets.all(10), decoration: _decoration(),
          constraints: const BoxConstraints(minHeight: 60),
          child: point == null
            ? Center(child: _text('Выберите точку', size: 18, color: _muted, bold: true))
            : Row(children: [
                Icon(reached ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: reached ? _mint : const Color(0xFFE6D9A6), size: 20),
                const SizedBox(width: 8),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _text(point.name, bold: true),
                  _text(reached ? (point.confirmed ? 'Посещено' : 'Посещено предварительно') : 'Не посещено',
                    color: color, size: 11),
                  if (point.isFinish) _text(reached ? 'Цель достигнута' : 'Цель путешествия', color: _gold, size: 11),
                  _text('${_km(point.distanceFromStart)} км от начала', color: _muted, size: 11),
                ])),
                const SizedBox(width: 8),
                FilledButton(onPressed: (reached || point.isFinish) ? () => unawaited(_open(point)) : null,
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF208E70),
                    foregroundColor: _ink, disabledBackgroundColor: _border,
                    disabledForegroundColor: _muted, padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                  child: Text((reached || point.isFinish) ? 'Запись →' : 'Закрыто', style: const TextStyle(fontSize: 12))),
              ])),
        const SizedBox(height: 8),
        _text('Разведите пальцы для увеличения.\nНажмите на точку, чтобы узнать о локации.', color: _muted, size: 12),
      ]),
    );
  }
  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
    child: Row(
      children: [
        _RoutesHeaderAction(
          icon: const _RoutesInventoryIcon(),
          tooltip: 'Инвентарь',
          onPressed: widget.onInventory,
        ),
        Expanded(
          child: Column(
            children: [
              _text('Маршруты', size: 23, bold: true),
              _text('Ваш путь к новым мирам', size: 11, color: _muted),
            ],
          ),
        ),
        _RoutesHeaderAction(
          icon: const _RoutesProfileIcon(),
          tooltip: 'Профиль',
          onPressed: widget.onProfile,
        ),
      ],
    ),
  );
  Widget _content(RouteState state) {
    final p = state.projection, r = p.route;
    final points = state.snapshot.pointsFor(r.id);
    final visited = points.where(p.reached).toList();
    final remaining = points.where((point) => !p.reached(point)).toList();
    final next = remaining.isEmpty ? null : remaining.first;
    final previous = visited.isEmpty ? 0.0 : visited.last.distanceFromStart;
    final ratio = _ratio(p.distance, r.totalDistance);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (p.selectionUncertain) _text('Выбор маршрута не подтверждён. Подключитесь к серверу.', color: _gold),
      if (_stale || !widget.online) _text('Последние сохранённые данные', color: _muted, size: 12),
      InkWell(borderRadius: BorderRadius.circular(14), onTap: () => unawaited(_choose(state)), child: _panel(Row(children: [
        _image(_cover(r), width: 68, height: 68), const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _text('Активное путешествие', size: 11, color: _muted), _text(r.name, size: 16, bold: true),
          _text('Выбрать путешествие', size: 12, color: _mint),
        ])), const Icon(Icons.keyboard_arrow_down, color: _mint),
      ]))), const SizedBox(height: 10),
      _panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _text('Пройденный путь', size: 12, color: _muted),
        Row(children: [Expanded(child: _text('${_km(p.distance)} / ${_km(r.totalDistance)} км', size: 22, bold: true)),
          _text(_percent(ratio), color: _mint, bold: true)]), const SizedBox(height: 8), _bar(ratio), const SizedBox(height: 8),
        _text('Посещено мест: ${visited.length} из ${points.length}', size: 12, color: _muted),
        if (p.provisional) _text('Предварительно · подтверждено ${_km(r.progressDistance)} км', color: _gold, size: 11),
      ])), const SizedBox(height: 16),
      Center(child: _text('Карта путешествия', size: 19, bold: true)), const SizedBox(height: 8),
      ClipRRect(borderRadius: BorderRadius.circular(14), child: JourneyMap(
        key: ValueKey(r.id), route: r, points: points, projection: p, selectedPointId: _selectedPointId,
        onPoint: (point) => setState(() => _selectedPointId = point.id),
        onInteractionChanged: (active) { if (mounted) setState(() => _mapTouched = active); })),
      const SizedBox(height: 8), _mapPanel(points, p),
      const SizedBox(height: 16), Center(child: _text('Следующая остановка', size: 19, bold: true)), const SizedBox(height: 8),
      if (next != null) _panel(Row(children: [
        _image(next.imageUrl, width: 78, height: 78), const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _text(next.name, bold: true), _text('Осталось ${_km(next.distanceFromStart - p.distance)} км', color: _muted, size: 12),
          const SizedBox(height: 10), _bar(_ratio(p.distance - previous, next.distanceFromStart - previous)),
        ])),
      ])) else _panel(_text(r.completed ? 'Путешествие завершено!' : 'Путь пройден предварительно. Ожидается синхронизация.', color: r.completed ? _gold : _mint, bold: true)),
      const SizedBox(height: 20), Row(children: [Expanded(child: _text('Дневник путешествия', size: 18, bold: true)), _text('${visited.length} / ${points.length}', color: _mint, bold: true)]),
      const SizedBox(height: 8),
      for (final point in points.where((point) => p.reached(point) || point.isFinish)) Padding(padding: const EdgeInsets.only(bottom: 6), child: InkWell(
        borderRadius: BorderRadius.circular(14), onTap: () => unawaited(_open(point)), child: _panel(Row(children: [
          _image(point.imageUrl, width: 64, height: 44), const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _text(point.name, bold: true), _text(point.isFinish && !p.reached(point) ? 'Цель путешествия' : 'Запись №${point.pointOrder}${point.confirmed ? '' : ' · предварительно'}', color: _muted, size: 11),
          ])), Icon((point.confirmed || point.isFinish) ? Icons.chevron_right : Icons.schedule, color: _muted),
        ])))),
      if (remaining.any((point) => !point.isFinish)) _panel(Row(children: [const Icon(Icons.lock_outline, color: _muted), const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _text('Неизведанные локации', color: _muted, bold: true), _text('Ещё ${remaining.where((point) => !point.isFinish).length} записей', color: _muted, size: 12),
        ]))])),
    ]);
  }
  @override
  Widget build(BuildContext context) => Column(children: [
    _header(), if (_busy || _refreshing) const LinearProgressIndicator(color: _mint),
    Expanded(child: RefreshIndicator(onRefresh: () => _refresh(network: true), child: ListView(
      physics: _mapTouched ? const NeverScrollableScrollPhysics() : const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(12, 0, 12, 20), children: [
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: _text(_error!, color: _gold)),
        if (_state != null) _content(_state!) else _panel(_text(_refreshing ? 'Загрузка путешествий…' : 'Для первого получения путешествий необходимо подключение к серверу.', color: _muted)),
        if (_error != null || _state == null) TextButton(onPressed: _busy || _refreshing ? null : () => _refresh(network: true), child: const Text('Обновить')),
      ],
    ))),
  ]);
}


/// Header action styled exactly like the inventory/profile actions on Home.
class _RoutesHeaderAction extends StatelessWidget {
  const _RoutesHeaderAction({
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

/// Backpack with a lock badge, matching the Home and Tasks screens.
class _RoutesInventoryIcon extends StatelessWidget {
  const _RoutesInventoryIcon();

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

/// Custom profile outline matching the Home and Tasks screens.
class _RoutesProfileIcon extends StatelessWidget {
  const _RoutesProfileIcon();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(30, 30),
      painter: _RoutesProfileIconPainter(),
    );
  }
}

class _RoutesProfileIconPainter extends CustomPainter {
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
  bool shouldRepaint(covariant _RoutesProfileIconPainter oldDelegate) => false;
}
