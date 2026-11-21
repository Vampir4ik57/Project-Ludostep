import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'features/onboarding/screens/welcome_screen.dart';

class LudoStepApp extends StatelessWidget
{
  const LudoStepApp({super.key});

  @override
  Widget build(BuildContext context)
  {
    return MaterialApp(
      title: 'Ludo-Step',

      debugShowCheckedModeBanner: false,

      theme: AppTheme.darkTheme,

      home: const WelcomeScreen(),
    );
  }
}