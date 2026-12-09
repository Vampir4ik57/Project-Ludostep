import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../core/network/server_config.dart';

Future<bool> showServerConfigDialog(BuildContext context) async {
  if (!developerModeEnabled) return false;
  final current = await ApiClient.instance.serverUrl();
  if (!context.mounted) return false;
  return await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _ServerConfigDialog(current: current)) ?? false;
}

class _ServerConfigDialog extends StatefulWidget {
  const _ServerConfigDialog({required this.current});
  final String current;
  @override
  State<_ServerConfigDialog> createState() => _ServerConfigDialogState();
}

class _ServerConfigDialogState extends State<_ServerConfigDialog> {
  late final _url = TextEditingController(text: widget.current);
  bool _busy = false;
  String? _message;

  @override
  void dispose() { _url.dispose(); super.dispose(); }

  Future<void> _check({required bool save}) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final value = ServerConfig.normalize(_url.text);
      final elapsed = await ServerConfig.probe(value);
      if (!mounted) return;
      if (save) {
        await ApiClient.instance.changeServer(value);
        if (mounted) Navigator.of(context).pop(value != widget.current);
      } else {
        setState(() => _message = 'Backend доступен: ${elapsed.inMilliseconds} мс');
      }
    } catch (error) {
      if (mounted) setState(() => _message = 'Не удалось подключиться: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: const Text('Настройки подключения'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: _url, enabled: !_busy, keyboardType: TextInputType.url,
            autocorrect: false, decoration: const InputDecoration(labelText: 'IP / имя сервера и порт',
              hintText: 'http://192.168.1.101:8080')),
          const SizedBox(height: 12),
          const Text('Используйте только новый адрес того же Backend и той же базы данных. '
            'При смене адреса потребуется повторный вход. Локальные шаги сохраняются.'),
          if (_busy) const LinearProgressIndicator(),
          if (_message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_message!)),
        ])),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Отмена')),
        TextButton(onPressed: _busy ? null : () => _check(save: false), child: const Text('Проверить')),
        FilledButton(onPressed: _busy ? null : () => _check(save: true), child: const Text('Сохранить')),
      ],
    ),
  );
}
