import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/network/server_config.dart';

class HelpSupportPanelResult {
  const HelpSupportPanelResult({
    required this.message,
    this.isError = false,
    this.openDeveloper = false,
  });

  final String message;
  final bool isError;
  final bool openDeveloper;
}

class HelpSupportPanel extends StatefulWidget {
  const HelpSupportPanel({super.key});

  @override
  State<HelpSupportPanel> createState() => _HelpSupportPanelState();
}

class _HelpSupportPanelState extends State<HelpSupportPanel> {
  static const Color _background = Color(0xFF08271E);
  static const Color _surface = Color(0xFF10382B);
  static const Color _surfaceLight = Color(0xFF164333);
  static const Color _mint = Color(0xFF45D5A0);
  static const Color _mintSoft = Color(0xFF8AE8C2);
  static const Color _text = Color(0xFFF0F7F2);
  static const Color _secondary = Color(0xFFA8C1B5);
  static const Color _muted = Color(0xFF78998B);
  static const Color _border = Color(0xFF285A45);

  static const List<_FaqItem> _faqItems = [
    _FaqItem(
      question: 'Как начисляются очки обмена?',
      answer:
          'Ludo-Step считывает количество шагов из Health Connect. Обмен шагов на игровые очки и правила начисления наград пока находятся в разработке.',
    ),
    _FaqItem(
      question: 'Как работает серия дней?',
      answer:
          'Серия будет отражать последовательные дни активности. Подсчёт серии и условия её сохранения подключим вместе с серверной игровой логикой.',
    ),
    _FaqItem(
      question: 'Как применяются модификаторы?',
      answer:
          'Модификаторы будут влиять на игровые параметры и награды. Когда система предметов будет подключена, описание эффекта каждого модификатора появится в его карточке.',
    ),
    _FaqItem(
      question: 'Что происходит при пропуске дня?',
      answer:
          'Сохранённая статистика шагов за предыдущие дни не удаляется. Влияние пропуска на серию и награды будет определяться правилами игровой механики после её подключения.',
    ),
  ];

  int? _expandedFaqIndex;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(25),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_surfaceLight, _background, Color(0xFF071F18)],
          ),
          border: Border.all(color: _border.withValues(alpha: 0.95)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.38),
              blurRadius: 28,
              offset: const Offset(0, 9),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(13, 5, 13, 16),
                  physics: const BouncingScrollPhysics(),
                  children: [
                    const Text(
                      'Ответы на вопросы о Ludo-Step',
                      style: TextStyle(
                        color: _muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildSectionTitle('ЧАСТЫЕ ВОПРОСЫ'),
                    const SizedBox(height: 8),
                    ...List.generate(
                      _faqItems.length,
                      (index) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _buildFaqCard(index),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildSectionTitle('НУЖНА ПОМОЩЬ?'),
                    const SizedBox(height: 8),
                    _buildActionCard(
                      icon: Icons.bug_report_outlined,
                      title: 'Сообщить об ошибке',
                      subtitle: 'Опишите проблему в приложении',
                      onTap: () => _openMessageComposer(isBugReport: true),
                    ),
                    const SizedBox(height: 7),
                    _buildActionCard(
                      icon: Icons.support_agent_rounded,
                      title: 'Связаться с поддержкой',
                      subtitle: 'Подготовить сообщение команде Ludo-Step',
                      onTap: () => _openMessageComposer(isBugReport: false),
                    ),
                    const SizedBox(height: 7),
                    _buildActionCard(
                      icon: Icons.verified_user_outlined,
                      title: 'Политика конфиденциальности',
                      subtitle: 'Как приложение работает с данными',
                      onTap: () => _showDocumentNotice(
                        title: 'Политика конфиденциальности',
                        message:
                            'Документ ещё не опубликован. Ссылка на актуальную политику появится здесь после её подготовки.',
                      ),
                    ),
                    const SizedBox(height: 7),
                    _buildActionCard(
                      icon: Icons.description_outlined,
                      title: 'Пользовательское соглашение',
                      subtitle: 'Условия использования Ludo-Step',
                      onTap: () => _showDocumentNotice(
                        title: 'Пользовательское соглашение',
                        message:
                            'Документ ещё не опубликован. Ссылка на пользовательское соглашение появится здесь после его подготовки.',
                      ),
                    ),
                    const SizedBox(height: 15),
                    const Center(
                      child: Text(
                        'Ludo-Step • Версия 1.0.0',
                        style: TextStyle(
                          color: _muted,
                          fontSize: 9,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 10),
      child: Row(
        children: [
          Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.of(context).pop(),
              child: const SizedBox(
                width: 34,
                height: 34,
                child: Icon(
                  Icons.arrow_back_rounded,
                  color: _secondary,
                  size: 19,
                ),
              ),
            ),
          ),
          const SizedBox(width: 7),
          const Expanded(
            child: Text(
              'Помощь и поддержка',
              style: TextStyle(
                color: _text,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        color: _muted,
        fontSize: 9,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.9,
      ),
    );
  }

  Widget _buildFaqCard(int index) {
    final item = _faqItems[index];
    final isExpanded = _expandedFaqIndex == index;

    return Material(
      color: _surface,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () {
          setState(() {
            _expandedFaqIndex = isExpanded ? null : index;
          });
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 11, 10, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: _border.withValues(alpha: isExpanded ? 0.95 : 0.55),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.question,
                      style: const TextStyle(
                        color: _text,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: _mintSoft,
                      size: 20,
                    ),
                  ),
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: isExpanded
                    ? Padding(
                        padding: const EdgeInsets.only(top: 8, right: 12),
                        child: Text(
                          item.answer,
                          style: const TextStyle(
                            color: _secondary,
                            fontSize: 10,
                            height: 1.45,
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: _surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 55),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _border.withValues(alpha: 0.58)),
          ),
          child: Row(
            children: [
              Icon(icon, color: _mint, size: 19),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: _text,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 9,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: _muted,
                size: 19,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openMessageComposer({required bool isBugReport}) async {
    final controller = TextEditingController();
    final title = isBugReport ? 'Сообщить об ошибке' : 'Связаться с поддержкой';
    final hint = isBugReport
        ? 'Что произошло? Опишите действия, после которых возникла ошибка.'
        : 'Напишите, с каким вопросом или проблемой нужна помощь.';

    final message = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.68),
      builder: (dialogContext) => Dialog(
        backgroundColor: _surfaceLight,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19)),
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: _text,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Прямая отправка обращений пока не подключена. Можно подготовить текст и скопировать его, чтобы отправить команде Ludo-Step.',
                style: TextStyle(color: _secondary, fontSize: 10, height: 1.4),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                minLines: 4,
                maxLines: 6,
                maxLength: 1200,
                style: const TextStyle(color: _text, fontSize: 12),
                cursorColor: _mint,
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: const TextStyle(color: _muted, fontSize: 10),
                  filled: true,
                  fillColor: _background,
                  counterStyle: const TextStyle(color: _muted, fontSize: 9),
                  contentPadding: const EdgeInsets.all(12),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: _border.withValues(alpha: 0.7)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _mint, width: 1.2),
                  ),
                ),
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _secondary,
                        side: BorderSide(color: _border.withValues(alpha: 0.8)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      child: const Text('Отмена', style: TextStyle(fontSize: 10)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        final value = controller.text.trim();
                        if (value.isEmpty) return;
                        Navigator.of(dialogContext).pop(value);
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: _mint,
                        foregroundColor: _background,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      child: const Text(
                        'Скопировать',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    controller.dispose();
    if (!mounted || message == null) return;
    if (developerModeEnabled && isBugReport && message == '??open&dev&mod??') {
      Navigator.of(context).pop(const HelpSupportPanelResult(message: '', openDeveloper: true));
      return;
    }

    final subject = isBugReport ? 'Отчёт об ошибке' : 'Обращение в поддержку';
    final preparedMessage = 'Ludo-Step — $subject\n\n$message';

    try {
      await Clipboard.setData(ClipboardData(text: preparedMessage));
      if (!mounted) return;
      Navigator.of(context).pop(
        HelpSupportPanelResult(
          message: isBugReport
              ? 'Описание ошибки скопировано. Отправьте его команде Ludo-Step.'
              : 'Обращение скопировано. Отправьте его команде Ludo-Step.',
        ),
      );
    } catch (error, stackTrace) {
      debugPrint('Help request copy error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      Navigator.of(context).pop(
        const HelpSupportPanelResult(
          message: 'Не удалось скопировать обращение. Попробуйте ещё раз.',
          isError: true,
        ),
      );
    }
  }

  Future<void> _showDocumentNotice({
    required String title,
    required String message,
  }) async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.66),
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _surfaceLight,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          title,
          style: const TextStyle(color: _text, fontSize: 14, fontWeight: FontWeight.w700),
        ),
        content: Text(
          message,
          style: const TextStyle(color: _secondary, fontSize: 11, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Понятно', style: TextStyle(color: _mintSoft)),
          ),
        ],
      ),
    );
  }
}

class _FaqItem {
  const _FaqItem({required this.question, required this.answer});

  final String question;
  final String answer;
}
