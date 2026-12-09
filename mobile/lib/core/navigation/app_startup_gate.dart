import 'package:flutter/material.dart';

import '../../features/onboarding/screens/welcome_screen.dart';
import '../../features/home/screens/home_screen.dart';
import '../../features/profile/screens/profile_setup_screen.dart';
import '../network/api_client.dart';
import '../network/server_config.dart';
import '../../features/developer/server_config_dialog.dart';

/// Решает, какой экран показать после холодного запуска приложения.
/// Если серверная сессия действительна или есть полный локальный профиль —
/// открывает домашний экран (без серверных прав в офлайн-режиме).
/// Если профиль ещё не заполнен — возвращает пользователя к его настройке.
class AppStartupGate extends StatefulWidget {
  const AppStartupGate({super.key});

  @override
  State<AppStartupGate> createState() => _AppStartupGateState();
}

class _AppStartupGateState extends State<AppStartupGate> {
  RestoredSession? _session;
  bool _isChecking = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    if (_isChecking) {
      _errorMessage = null;
    } else if (mounted) {
      setState(() {
        _isChecking = true;
        _errorMessage = null;
      });
    }

    try {
      final session = await ApiClient.instance.restoreSession();
      if (!mounted) return;

      setState(() {
        _session = session;
        _isChecking = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Session restore error: $error');
      debugPrintStack(stackTrace: stackTrace);

      if (!mounted) return;
      setState(() {
        _errorMessage = error is ApiException
            ? error.message
            : 'Не удалось проверить сохранённую сессию.';
        _isChecking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isChecking) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_errorMessage != null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.cloud_off_rounded,
                    size: 48,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Не удалось восстановить подключение',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _restoreSession,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Повторить'),
                  ),
                  if (developerModeEnabled)
                    TextButton(onPressed: () async {
                      final changed = await showServerConfigDialog(context);
                      if (mounted && changed) await _restoreSession();
                    }, child: const Text('Настройки подключения')),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final session = _session;
    if (session == null) {
      return const WelcomeScreen();
    }

    if (!session.profileCompleted) {
      return ProfileSetupScreen(userId: session.user.id);
    }

    return const HomeScreen();
  }
}
