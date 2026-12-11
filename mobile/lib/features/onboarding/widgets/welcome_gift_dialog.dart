import 'package:flutter/material.dart';

class WelcomeGiftDialog extends StatelessWidget {
  const WelcomeGiftDialog({
    super.key,
    required this.onDestinationSelected,
  });

  final ValueChanged<int> onDestinationSelected;

  static const _background = Color(0xFF08271E);
  static const _surface = Color(0xFF103B2F);
  static const _border = Color(0xFF245A45);
  static const _mint = Color(0xFF35B88B);
  static const _text = Color(0xFFF0F7F2);
  static const _muted = Color(0xFFA8BFB3);
  static const _gold = Color(0xFFF0C56B);

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 390, maxHeight: 690),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 15),
          decoration: BoxDecoration(
            color: _background,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: _border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.42),
                blurRadius: 28,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'ПРИВЕТСТВЕННЫЙ ПОДАРОК',
                        style: TextStyle(
                          color: _muted,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.05,
                        ),
                      ),
                    ),
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: _mint,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(height: 1, color: _border),
                const SizedBox(height: 16),
                const Text(
                  'Добро пожаловать!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _text,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    height: 1.12,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Твоё путешествие начинается с каждого шага.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _muted, fontSize: 11, height: 1.35),
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
                  decoration: BoxDecoration(
                    color: _surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: _border),
                  ),
                  child: Column(
                    children: [
                      Image.asset(
                        'assets/shared/resource_coins.png',
                        height: 84,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(height: 7),
                      const Text(
                        'СТАРТОВЫЙ ПОДАРОК',
                        style: TextStyle(
                          color: _gold,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        '200 ОО',
                        style: TextStyle(
                          color: _text,
                          fontSize: 25,
                          fontWeight: FontWeight.w900,
                          height: 1.05,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Очки обмена уже зачислены на твой счёт',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _muted, fontSize: 10),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 15),
                const Text(
                  'КУДА ОТПРАВИТЬСЯ?',
                  style: TextStyle(
                    color: _muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 9),
                _DestinationTile(
                  icon: Icons.home_rounded,
                  title: 'Дом',
                  subtitle: 'Шаги за день и твоё путешествие',
                  onTap: () => onDestinationSelected(2),
                ),
                const SizedBox(height: 7),
                _DestinationTile(
                  icon: Icons.assignment_rounded,
                  title: 'Задания',
                  subtitle: 'Ежедневные и недельные цели',
                  onTap: () => onDestinationSelected(0),
                ),
                const SizedBox(height: 7),
                _DestinationTile(
                  icon: Icons.casino_rounded,
                  title: 'Колесо',
                  subtitle: 'Потрать очки и получи награды',
                  onTap: () => onDestinationSelected(1),
                ),
                const SizedBox(height: 13),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: FilledButton(
                    onPressed: () => onDestinationSelected(2),
                    style: FilledButton.styleFrom(
                      backgroundColor: _mint,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    child: const Text(
                      'Начать путешествие',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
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

class _DestinationTile extends StatelessWidget {
  const _DestinationTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF123C30),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: const Color(0xFF1E5745),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: const Color(0xFFB7E5D1), size: 19),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Color(0xFFF0F7F2),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Color(0xFFA8BFB3),
                        fontSize: 9,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: Color(0xFF83B9A1), size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
