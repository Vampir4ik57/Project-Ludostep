import 'package:flutter/material.dart';

import 'core/navigation/app_startup_gate.dart';
import 'core/theme/app_theme.dart';

class LudoStepApp extends StatelessWidget {
  const LudoStepApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ludo-Step',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: const AppStartupGate(),
    );
  }
}
