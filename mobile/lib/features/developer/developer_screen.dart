import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/database/local_database.dart';
import '../../core/network/api_client.dart';
import '../../core/time/game_clock.dart';
import '../../core/network/server_config.dart';
import '../inventory/models/bonus_inventory.dart';
import '../inventory/repositories/bonus_cache.dart';
import '../inventory/services/bonus_inventory_service.dart';
import '../resources/models/resource_snapshot.dart';
import '../resources/repositories/resource_cache.dart';
import '../step_tracking/models/daily_steps.dart';
import '../step_tracking/repositories/step_repository.dart';
import '../step_tracking/repositories/step_attribution_repository.dart';
import '../step_tracking/sources/health_connect_step_source.dart';
import '../step_tracking/repositories/step_sync_repository.dart';
import 'developer_adjustments.dart';
import 'server_config_dialog.dart';

class DeveloperScreen extends StatefulWidget {
  const DeveloperScreen({super.key, required this.userId, required this.readHealth,
    required this.syncSteps, required this.reauthenticate});
  final int userId;
  final Future<bool> Function() readHealth;
  final Future<bool> Function() syncSteps;
  final Future<void> Function() reauthenticate;

  @override
  State<DeveloperScreen> createState() => _DeveloperScreenState();
}

class _DeveloperScreenState extends State<DeveloperScreen> {
  static const _bonusNames = <String, String>{
    'MULTIPLIER_15_1D': '×1.5 · 1 день', 'MULTIPLIER_15_2D': '×1.5 · 2 дня',
    'MULTIPLIER_15_3D': '×1.5 · 3 дня', 'MULTIPLIER_20_1D': '×2 · 1 день',
    'MULTIPLIER_20_2D': '×2 · 2 дня', 'MULTIPLIER_20_3D': '×2 · 3 дня',
    'STREAK_FREEZE': 'Заморозка',
  };
  final _api = ApiClient.instance;
  final _adjustments = DeveloperAdjustments.instance;
  final _steps = TextEditingController(text: '1000');
  final _resources = TextEditingController(text: '100');
  final _bonuses = TextEditingController(text: '1');
  bool _busy = false;
  DailySteps? _today;
  List<DailySteps> _queue = [];
  ResourceSnapshot? _snapshot;
  BonusInventory? _inventory;
  DeveloperRequest? _pending;
  int? _displayBalance;
  int? _schema;
  int? _ping;
  DateTime? _lastAck;
  String _server = '—';
  String _message = '';
  String _healthDiagnostic = 'Не проверено';

  int get _id => widget.userId;
  bool get _owner => _api.currentUser?.id == _id;
  bool get _online => _owner && _api.connection == SessionConnection.online;
  bool get _canAdjust => !_busy && _online && _pending == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _run(() async {
          // Populate the catalog on first opening; no separate refresh button.
          if (_online) await BonusInventoryService.instance.refresh(_id);
          return 'Режим разработчика открыт';
        });
      }
    });
  }

  @override
  void dispose() { _steps.dispose(); _resources.dispose(); _bonuses.dispose(); super.dispose(); }

  void _requireOwner() {
    if (!developerModeEnabled || !_owner) throw StateError('Аккаунт изменился.');
  }

  Future<void> _reload() async {
    await GameClock.initialize();
    _requireOwner();
    final server = await _api.serverUrl();
    final days = await StepRepository.instance.getAllDays(_id);
    final today = await StepRepository.instance.getDay(_id, GameClock.dateKeyAt(DateTime.now()));
    final queue = await StepSyncRepository().pending(_id);
    final snapshot = await ResourceCache.instance.readSnapshot(_id);
    final displayed = await ResourceCache.instance.displayBalance(_id);
    final inventory = await BonusCache.instance.read(_id);
    final pending = await _adjustments.pending(_id);
    final db = await LocalDatabase.instance.database;
    final versionRows = await db.rawQuery('PRAGMA user_version');
    final version = versionRows.isEmpty
        ? null
        : (versionRows.first['user_version'] as num?)?.toInt();
    DateTime? lastAck;
    for (final day in days) {
      final ack = day.syncedAt;
      if (ack != null && (lastAck == null || ack.isAfter(lastAck))) lastAck = ack;
    }
    _requireOwner();
    if (!mounted) return;
    setState(() {
      if (_server != server) _ping = null;
      _server = server; _today = today; _queue = queue; _snapshot = snapshot;
      _displayBalance = displayed; _inventory = inventory; _pending = pending;
      _schema = version; _lastAck = lastAck;
    });
  }

  Future<void> _run(Future<String> Function() action) async {
    if (_busy || !mounted) return;
    setState(() { _busy = true; _message = ''; });
    String result;
    try {
      _requireOwner();
      result = await action();
    } catch (error) {
      result = error is ApiException && error.statusCode == 404
          ? 'Метод недоступен. Проверьте LUDOSTEP_DEV_MODE на Backend.'
          : 'Ошибка: $error';
    }
    if (!mounted) return;
    try { await _reload(); } catch (_) { result += '\nНе удалось прочитать локальное состояние.'; }
    if (mounted) setState(() { _message = result; _busy = false; });
  }

  int _amount(TextEditingController controller) {
    final value = int.tryParse(controller.text.trim());
    if (value == null || value <= 0 || value > 1000000000) {
      throw const FormatException('Введите целое число от 1 до 1000000000.');
    }
    return value;
  }

  Future<String> _readHealthDiagnostic() async {
    await GameClock.initialize();
    final lines = <String>[];
    try {
      final source = HealthConnectStepSource();
      final now = DateTime.now().toUtc();
      final start = GameClock.startOfDayAt(now);
      final gameNow = GameClock.at(now);
      final available = await source.isAvailable();
      lines.add('Health Connect доступен: $available');
      if (!available) return 'Health Connect недоступен.';
      final permitted = await source.hasPermission();
      lines.add('Разрешение READ_STEPS: $permitted');
      if (!permitted) return 'Нет разрешения на чтение шагов.';
      final attribution = StepAttributionRepository.instance;
      final windows = await attribution.intervals(_id, start, gameNow);
      lines.add('Интервалов текущего аккаунта: ${windows.length}');
      lines.add('Legacy шаги: ${await attribution.legacyCount(_id, GameClock.dateKeyAt(now))}');
      final all = await source.readSteps(start.toUtc(), gameNow.toUtc());
      lines.add('Health Connect за весь день (только диагностика): $all');
      for (final (from, to) in windows) {
        final count = await source.readSteps(from.toUtc(), to.toUtc());
        lines.add('Интервал ${from.toIso8601String()} — ${to.toIso8601String()}: $count');
      }
      _requireOwner();
      final ok = await widget.readHealth();
      lines.add('Обычное чтение и сохранение: $ok');
      return ok ? 'Диагностика Health Connect завершена.' : 'Обычное чтение шагов не завершилось.';
    } catch (error) {
      lines.add('Ошибка Health Connect: $error');
      rethrow;
    } finally {
      _healthDiagnostic = lines.join('\n');
    }
  }

  Future<bool> _syncAll() async {
    _requireOwner();
    if (_api.connection == SessionConnection.expired) return false;
    final ok = await widget.syncSteps();
    _requireOwner();
    if (_api.connection != SessionConnection.online) return false;
    await BonusInventoryService.instance.refresh(_id);
    return ok;
  }

  Future<String> _readAndSync() async {
    final readOk = await widget.readHealth();
    _requireOwner();
    final syncOk = await _syncAll();
    if (!syncOk) return 'Синхронизация не завершена.';
    if (!readOk) return 'Сохранённые данные отправлены, но Health Connect не обновлён.';
    return 'Шаги, баланс и инвентарь синхронизированы.';
  }

  Future<String> _addSteps() async {
    final amount = _amount(_steps);
    await StepRepository.instance.addDeveloperSteps(_id, amount, DateTime.now());
    // The local total was committed even if the following network step fails.
    try {
      return await _syncAll() ? 'Добавлено $amount шагов. Синхронизация завершена.'
          : 'Добавлено $amount шагов локально. Отправьте позже.';
    } catch (_) { return 'Добавлено $amount шагов локально. Синхронизация не завершена.'; }
  }

  Future<String> _adjust(int? bonusId, int delta) async {
    await _adjustments.adjust(_id, bonusId, delta);
    return _afterAdjustment();
  }

  Future<String> _afterAdjustment() async {
    try {
      return await _syncAll() ? 'Изменение подтверждено сервером.'
          : 'Изменение подтверждено сервером. Синхронизация не завершена.';
    } catch (_) { return 'Изменение подтверждено сервером. Обновите синхронизацией.'; }
  }

  String get _session => switch (_api.connection) {
    SessionConnection.online => 'Активна', SessionConnection.offline => 'Нет сети',
    SessionConnection.unavailable => 'Backend недоступен', SessionConnection.expired => 'Нужен повторный вход',
  };
  String _date(DateTime? value) => value?.toLocal().toIso8601String() ?? '—';
  String _value(Object? value) => value?.toString() ?? '—';
  String get _report => [
    'LudoStep DEV REPORT', 'Время: ${DateTime.now().toIso8601String()}',
    'Backend: $_server', 'Ping: ${_value(_ping)} ms', 'User ID: $_id', 'Сессия: $_session',
    'Дата шагов: ${_today?.date ?? GameClock.dateKeyAt(DateTime.now())}',
    'Реальные учтённые шаги: ${_value(_today?.realCount)}', 'DEV шаги: ${_value(_today?.devSteps)}',
    'Локальные шаги: ${_value(_today?.count)}', 'Последний ACK: ${_value(_today?.syncedStepCount)}',
    'Локальный прогноз баланса: ${_value(_displayBalance)}',
    'Последний подтверждённый баланс: ${_value(_snapshot?.balance)}',
    'Версия ресурса: ${_value(_snapshot?.version)}', 'Последний ACK шагов: ${_date(_lastAck)}',
    'Схема SQLCipher: ${_value(_schema)}', 'Часовой пояс игры: ${_value(_inventory?.gameZone)}',
    'Диагностика Health Connect:', _healthDiagnostic,
    'Ожидающие дни: ${_queue.length}',
    for (final day in _queue) '${day.date}: local=${day.count}, ack=${_value(day.syncedStepCount)}, ${day.syncStatus.name}',
    if (_pending != null) 'Неопределённая DEV-операция: bonusId=${_value(_pending!.bonusId)}, delta=${_pending!.delta}',
  ].join('\n');

  Widget _heading(String title) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(title, style: Theme.of(context).textTheme.titleLarge));
  Widget _number(TextEditingController controller, String label) => TextField(controller: controller,
    enabled: !_busy, keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
    decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()));
  Widget _data(String label, Object? value) => Padding(padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Text(label)), const SizedBox(width: 8),
      Flexible(child: Text(_value(value), textAlign: TextAlign.end)),
    ]));

  @override
  Widget build(BuildContext context) {
    if (!developerModeEnabled || !_owner) {
      return Scaffold(appBar: AppBar(),
          body: const Center(child: Text('Режим разработчика недоступен')));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Панель разработчика')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
        if (_busy) const LinearProgressIndicator(),
        if (_message.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_message)),
        _heading('Подключение'),
        SelectableText(_server),
        OutlinedButton.icon(onPressed: _busy ? null : () => _run(() async {
          final changed = await showServerConfigDialog(context);
          return changed ? 'Адрес изменён. Выполните повторный вход.' : 'Адрес не изменён.';
        }), icon: const Icon(Icons.settings), label: const Text('Изменить IP и порт')),
        OutlinedButton(onPressed: _busy ? null : () => _run(() async {
          if (mounted) setState(() => _ping = null);
          final elapsed = await ServerConfig.probe(await _api.serverUrl());
          if (mounted) setState(() => _ping = elapsed.inMilliseconds);
          return 'Backend доступен: ${elapsed.inMilliseconds} мс';
        }), child: const Text('Проверить Backend')),
        if (_api.connection == SessionConnection.expired)
          FilledButton(onPressed: _busy ? null : () => _run(() async {
            await widget.reauthenticate();
            return _online ? 'Сессия восстановлена.' : 'Необходим повторный вход.';
          }), child: const Text('Повторный вход')),
        _heading('Шаги за сегодня'),
        _data('Реальные учтённые', _today?.realCount ?? 0),
        _data('Тестовые', _today?.devSteps ?? 0),
        _data('Итого', _today?.count ?? 0),
        _number(_steps, 'Добавляемые шаги'),
        FilledButton.icon(onPressed: _busy ? null : () => _run(_addSteps),
          icon: const Icon(Icons.add), label: const Text('Добавить шаги')),
        _heading('Ресурс'),
        _data('Подтверждённый баланс', _snapshot?.balance),
        _data('Локальный прогноз', _displayBalance),
        _number(_resources, 'Количество'),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: _canAdjust ? () => _run(() => _adjust(null, -_amount(_resources))) : null,
            child: const Text('− Списать'))),
          const SizedBox(width: 8),
          Expanded(child: FilledButton(onPressed: _canAdjust ? () => _run(() => _adjust(null, _amount(_resources))) : null,
            child: const Text('+ Добавить'))),
        ]),
        _heading('Бонусы'),
        _number(_bonuses, 'Количество для каждого изменения'),
        for (final entry in _bonusNames.entries) _bonusRow(entry.key, entry.value),
        if (_pending != null) ...[
          const Text('Результат предыдущей операции неизвестен. Повторите тот же запрос; новый UUID не создаётся.'),
          FilledButton(onPressed: !_busy && _online ? () => _run(() async {
            await _adjustments.retry(_id);
            return _afterAdjustment();
          }) : null, child: const Text('Повторить запрос')),
        ],
        _heading('Диагностика'),
        OutlinedButton.icon(onPressed: _busy ? null : () => _run(_readHealthDiagnostic),
          icon: const Icon(Icons.directions_walk), label: const Text('Прочитать Health Connect')),
        FilledButton.icon(onPressed: _busy ? null : () => _run(() async =>
          await _readAndSync()),
          icon: const Icon(Icons.sync), label: const Text('Синхронизировать всё')),
        _data('ID пользователя', _id), _data('Последнее состояние сессии', _session), _data('Ping (мс)', _ping),
        _data('Подтверждённые шаги', _today?.syncedStepCount),
        _data('Последнее подтверждение', _date(_lastAck)),
        _data('Версия ресурса', _snapshot?.version), _data('Схема SQLCipher', _schema),
        _data('Часовой пояс сервера', _inventory?.gameZone),
        _heading('Очередь синхронизации (${_queue.length})'),
        if (_queue.isEmpty) const Text('Нет ожидающих записей.'),
        for (final day in _queue) ListTile(dense: true, contentPadding: EdgeInsets.zero,
          title: Text('${day.date} · ${day.syncStatus.name.toUpperCase()}'),
          subtitle: Text('Локально: ${day.count} · подтверждено: ${_value(day.syncedStepCount)}')),
        OutlinedButton.icon(onPressed: _busy ? null : () => _run(() async {
          await _reload();
          await Clipboard.setData(ClipboardData(text: _report));
          return 'Диагностический отчёт скопирован.';
        }), icon: const Icon(Icons.copy), label: const Text('Копировать диагностический отчёт')),
      ])),
    );
  }

  Widget _bonusRow(String code, String label) {
    final owned = _inventory?.byCode(code);
    return Row(children: [
      Expanded(child: Text(label)),
      IconButton(tooltip: 'Уменьшить $label', onPressed: _canAdjust && owned != null ? () => _run(() => _adjust(owned.id, -_amount(_bonuses))) : null,
        icon: const Icon(Icons.remove_circle_outline)),
      Text(_value(owned?.quantity)),
      IconButton(tooltip: 'Добавить $label', onPressed: _canAdjust && owned != null ? () => _run(() => _adjust(owned.id, _amount(_bonuses))) : null,
        icon: const Icon(Icons.add_circle_outline)),
    ]);
  }
}
