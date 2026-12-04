import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/network/api_client.dart';

/// Внутренняя панель личных данных, которая открывается поверх профиля.
/// Данные аккаунта пока доступны только для просмотра: текущий backend
/// предоставляет редактирование физических параметров, но не username/email.
class PersonalDataPanel extends StatefulWidget {
  const PersonalDataPanel({
    super.key,
    required this.username,
    required this.email,
  });

  final String username;
  final String email;

  @override
  State<PersonalDataPanel> createState() => _PersonalDataPanelState();
}

class _PersonalDataPanelState extends State<PersonalDataPanel> {
  static const Color _background = Color(0xFF08271E);
  static const Color _surface = Color(0xFF10382B);
  static const Color _surfaceLight = Color(0xFF164333);
  static const Color _mint = Color(0xFF45D5A0);
  static const Color _mintSoft = Color(0xFF8AE8C2);
  static const Color _text = Color(0xFFF0F7F2);
  static const Color _secondary = Color(0xFFA8C1B5);
  static const Color _muted = Color(0xFF78998B);
  static const Color _border = Color(0xFF285A45);

  final _formKey = GlobalKey<FormState>();
  final _heightController = TextEditingController();
  final _weightController = TextEditingController();

  DateTime? _birthDate;
  String? _gender;
  bool _isLoading = true;
  bool _isSaving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadParameters();
  }

  @override
  void dispose() {
    _heightController.dispose();
    _weightController.dispose();
    super.dispose();
  }

  Future<void> _loadParameters() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    final user = ApiClient.instance.currentUser;
    if (user == null) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = 'Не удалось определить текущего пользователя. Войдите заново.';
      });
      return;
    }

    try {
      final parameters = await ApiClient.instance.getParameters(userId: user.id);
      if (!mounted) return;

      _heightController.text = parameters.heightCm == null
          ? ''
          : _formatDecimal(parameters.heightCm!);
      _weightController.text = parameters.weightKg == null
          ? ''
          : _formatDecimal(parameters.weightKg!);

      setState(() {
        _birthDate = parameters.birthDate;
        _gender = _normalizeGender(parameters.gender);
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = error is ApiException ? error.message : 'Не удалось загрузить данные профиля.';
      });
    }
  }

  String? _normalizeGender(String? value) {
    if (value == 'Мужской' || value == 'Женский') return value;
    if (value == 'male') return 'Мужской';
    if (value == 'female') return 'Женский';
    return null;
  }

  String _formatDecimal(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  String _formatBirthDate(DateTime? date) {
    if (date == null) return 'Выбрать дату рождения';
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day.$month.${date.year}';
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? const Color(0xFF75453D) : _surfaceLight,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _selectBirthDate() async {
    final now = DateTime.now();
    final initial = _birthDate ?? DateTime(now.year - 20, now.month, now.day);
    final selected = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(now) ? now : initial,
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Выберите дату рождения',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.dark(
              primary: _mint,
              onPrimary: Color(0xFF073023),
              surface: _surface,
              onSurface: _text,
            ),
          ),
          child: child!,
        );
      },
    );

    if (selected != null && mounted) {
      setState(() => _birthDate = selected);
    }
  }

  Future<void> _saveChanges() async {
    if (!_formKey.currentState!.validate()) return;
    if (_birthDate == null) {
      _showMessage('Укажи дату рождения.', isError: true);
      return;
    }
    if (_gender == null) {
      _showMessage('Выбери пол.', isError: true);
      return;
    }

    final user = ApiClient.instance.currentUser;
    if (user == null) {
      _showMessage('Сессия пользователя не найдена. Войди заново.', isError: true);
      return;
    }

    final height = double.tryParse(_heightController.text.trim().replaceAll(',', '.'));
    final weight = double.tryParse(_weightController.text.trim().replaceAll(',', '.'));
    if (height == null || weight == null) {
      _showMessage('Проверь рост и вес.', isError: true);
      return;
    }

    setState(() => _isSaving = true);
    try {
      await ApiClient.instance.updateParameters(
        userId: user.id,
        heightCm: height,
        weightKg: weight,
        birthDate: _birthDate!,
        gender: _gender!,
      );
      if (!mounted) return;
      _showMessage('Личные данные сохранены.');
    } catch (error) {
      if (!mounted) return;
      _showMessage(
        error is ApiException ? error.message : 'Не удалось сохранить данные.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  InputDecoration _inputDecoration({String? hint, Widget? prefixIcon}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: _muted, fontSize: 13),
      filled: true,
      fillColor: _surface,
      prefixIcon: prefixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: _border.withValues(alpha: 0.6)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: _border.withValues(alpha: 0.55)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: _mint, width: 1.2),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: _border.withValues(alpha: 0.45)),
      ),
    );
  }

  Widget _sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: _muted,
          fontSize: 9,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.9,
        ),
      ),
    );
  }

  Widget _readOnlyField({required String label, required String value}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 5),
          child: Text(label, style: const TextStyle(color: _secondary, fontSize: 10)),
        ),
        TextFormField(
          initialValue: value,
          readOnly: true,
          style: const TextStyle(color: _text, fontSize: 12),
          decoration: _inputDecoration(),
        ),
      ],
    );
  }

  Widget _buildAvatarCard() {
    return Material(
      color: _surfaceLight,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: () => _showMessage('Загрузка фотографии появится на следующем этапе.'),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: _border.withValues(alpha: 0.7)),
          ),
          child: Row(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF103E2F),
              border: Border.all(color: _mint, width: 2),
            ),
            child: const Icon(Icons.person_outline_rounded, color: _mintSoft, size: 37),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Изменить фотографию', style: TextStyle(color: _mintSoft, fontSize: 12, fontWeight: FontWeight.w600)),
                SizedBox(height: 4),
                Text('Можно использовать любое своё фото', style: TextStyle(color: _secondary, fontSize: 9)),
              ],
            ),
          ),
            const Icon(Icons.image_outlined, color: _mint, size: 19),
          ],
          ),
        ),
      ),
    );
  }

  Widget _buildPasswordRow() {
    return InkWell(
      borderRadius: BorderRadius.circular(13),
      onTap: () => _showMessage('Смена пароля появится после добавления соответствующего API.'),
      child: Ink(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 14),
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: _border.withValues(alpha: 0.55)),
        ),
        child: const Row(
          children: [
            Expanded(child: Text('Изменить пароль', style: TextStyle(color: _mintSoft, fontSize: 12, fontWeight: FontWeight.w600))),
            Icon(Icons.chevron_right_rounded, color: _muted, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildPhysicalDataSection() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _surface.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _border.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel('Данные активности'),
          const Text(
            'Эти параметры используются для расчёта физической активности.',
            style: TextStyle(color: _muted, fontSize: 9, height: 1.4),
          ),
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(13),
            onTap: _selectBirthDate,
            child: Ink(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 14),
              decoration: BoxDecoration(
                color: _surfaceLight,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: _border.withValues(alpha: 0.55)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.calendar_today_outlined, color: _mint, size: 17),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _formatBirthDate(_birthDate),
                      style: TextStyle(color: _birthDate == null ? _muted : _text, fontSize: 12),
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: _muted, size: 19),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: _gender,
            isExpanded: true,
            dropdownColor: _surface,
            style: const TextStyle(color: _text, fontSize: 12),
            decoration: _inputDecoration(hint: 'Пол'),
            items: const [
              DropdownMenuItem(value: 'Мужской', child: Text('Мужской')),
              DropdownMenuItem(value: 'Женский', child: Text('Женский')),
            ],
            onChanged: (value) => setState(() => _gender = value),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _heightController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  style: const TextStyle(color: _text, fontSize: 12),
                  decoration: _inputDecoration(hint: 'Рост, см'),
                  validator: (value) {
                    final parsed = double.tryParse((value ?? '').trim().replaceAll(',', '.'));
                    if (parsed == null || parsed <= 0 || parsed > 999) return 'Проверь рост';
                    return null;
                  },
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: TextFormField(
                  controller: _weightController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  style: const TextStyle(color: _text, fontSize: 12),
                  decoration: _inputDecoration(hint: 'Вес, кг'),
                  validator: (value) {
                    final parsed = double.tryParse((value ?? '').trim().replaceAll(',', '.'));
                    if (parsed == null || parsed <= 0 || parsed > 999) return 'Проверь вес';
                    return null;
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    final safeUsername = widget.username.trim().isEmpty ? 'Игрок Ludo-Step' : widget.username.trim();
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(13, 4, 13, 16),
        physics: const BouncingScrollPhysics(),
        children: [
          _buildAvatarCard(),
          const SizedBox(height: 14),
          _sectionLabel('Информация вашего аккаунта'),
          _readOnlyField(label: 'Отображаемое имя', value: safeUsername),
          const SizedBox(height: 9),
          _readOnlyField(label: 'Имя пользователя', value: '@$safeUsername'),
          const SizedBox(height: 9),
          _readOnlyField(label: 'Электронная почта', value: widget.email),
          const SizedBox(height: 9),
          _buildPasswordRow(),
          const SizedBox(height: 8),
          const Text(
            'Имя, логин и почту пока нельзя изменить через текущий API.',
            style: TextStyle(color: _muted, fontSize: 9, height: 1.35),
          ),
          const SizedBox(height: 17),
          _buildPhysicalDataSection(),
          const SizedBox(height: 14),
          SizedBox(
            height: 46,
            child: ElevatedButton(
              onPressed: _isSaving ? null : _saveChanges,
              style: ElevatedButton.styleFrom(
                backgroundColor: _mint,
                disabledBackgroundColor: _mint.withValues(alpha: 0.45),
                foregroundColor: const Color(0xFF073023),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: 0,
              ),
              child: _isSaving
                  ? const SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF073023)))
                  : const Text('Сохранить изменения', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: _background,
          borderRadius: BorderRadius.circular(23),
          border: Border.all(color: _border),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.42), blurRadius: 28, offset: const Offset(0, 10)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 14, 10),
                child: Row(
                  children: [
                    Material(
                      color: _surfaceLight,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.of(context).pop(),
                        child: const SizedBox(width: 31, height: 31, child: Icon(Icons.arrow_back_rounded, color: _secondary, size: 18)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(child: Text('Личные данные', style: TextStyle(color: _text, fontSize: 13, fontWeight: FontWeight.w600))),
                  ],
                ),
              ),
              Divider(height: 1, color: _border.withValues(alpha: 0.55)),
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator(color: _mint, strokeWidth: 2))
                    : _loadError != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(22),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.cloud_off_outlined, color: _muted, size: 34),
                                  const SizedBox(height: 12),
                                  Text(_loadError!, textAlign: TextAlign.center, style: const TextStyle(color: _secondary, fontSize: 12, height: 1.4)),
                                  const SizedBox(height: 14),
                                  TextButton(onPressed: _loadParameters, child: const Text('Повторить', style: TextStyle(color: _mint))),
                                ],
                              ),
                            ),
                          )
                        : _buildContent(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
