import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/network/api_client.dart';
import '../widgets/profile_avatar.dart';

/// Результат операции на экране личных данных.
/// Передаётся родительской панели, чтобы закрыть оба слоя профиля
/// и показать уведомление уже на главном экране.
class PersonalDataPanelResult {
  const PersonalDataPanelResult({
    required this.message,
    this.isError = false,
  });

  final String message;
  final bool isError;
}

/// Экран личных данных аккаунта и физических параметров пользователя.
class PersonalDataPanel extends StatefulWidget {
  const PersonalDataPanel({
    super.key,
    required this.displayName,
    required this.username,
    required this.email,
  });

  final String displayName;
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

  final _accountFormKey = GlobalKey<FormState>();
  final _physicalFormKey = GlobalKey<FormState>();
  final _displayNameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _heightController = TextEditingController();
  final _weightController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();

  DateTime? _birthDate;
  String? _gender;
  Uint8List? _avatarBytes;

  // Исходные значения нужны, чтобы не отправлять запрос, если пользователь
  // нажал «Сохранить», ничего не изменив.
  late String _initialDisplayName;
  late String _initialUsername;
  late String _initialEmail;
  double? _initialHeightCm;
  double? _initialWeightKg;
  DateTime? _initialBirthDate;
  String? _initialGender;
  bool _hasInitialPhysicalSnapshot = false;

  bool _isLoading = true;
  bool _isSavingAccount = false;
  bool _isSavingPhysical = false;
  bool _isUploadingAvatar = false;
  bool _isResettingAvatar = false;
  bool _isChangingPassword = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    final user = ApiClient.instance.currentUser;
    _displayNameController.text = user?.displayName ?? widget.displayName;
    _usernameController.text = user?.username ?? widget.username;
    _emailController.text = user?.email ?? widget.email;

    _initialDisplayName = _displayNameController.text.trim();
    _initialUsername = _usernameController.text.trim();
    _initialEmail = _emailController.text.trim();

    _loadParameters();
  }

  @override
  void dispose() {
    _displayNameController.dispose();
    _usernameController.dispose();
    _emailController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    super.dispose();
  }

  Future<void> _loadParameters() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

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

      final normalizedGender = _normalizeGender(parameters.gender);
      setState(() {
        _birthDate = parameters.birthDate;
        _gender = normalizedGender;
        _initialHeightCm = parameters.heightCm;
        _initialWeightKg = parameters.weightKg;
        _initialBirthDate = parameters.birthDate;
        _initialGender = normalizedGender;
        _hasInitialPhysicalSnapshot = true;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = error is ApiException
            ? error.message
            : 'Не удалось загрузить данные профиля.';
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
    return value
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  String _formatBirthDate(DateTime? date) {
    if (date == null) return 'Выбрать дату рождения';
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day.$month.${date.year}';
  }

  void _showMessage(String message, {bool isError = false}) {
    final backgroundColor = isError
        ? const Color(0xFFD95F58)
        : _mint;
    final foregroundColor = isError
        ? Colors.white
        : const Color(0xFF073023);
    final icon = isError
        ? Icons.error_outline_rounded
        : Icons.check_circle_outline_rounded;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(icon, color: foregroundColor, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: foregroundColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: backgroundColor,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
          elevation: 4,
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
      );
  }

  void _returnToHomeWithMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    Navigator.of(context).pop(
      PersonalDataPanelResult(message: message, isError: isError),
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

  String? _validateDisplayName(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'Укажи отображаемое имя';
    if (text.length > 50) return 'Максимум 50 символов';
    return null;
  }

  String? _validateUsername(String? value) {
    final text = (value ?? '').trim();
    if (text.length < 3 || text.length > 50) {
      return 'Логин должен содержать от 3 до 50 символов';
    }
    if (text.contains(RegExp(r'\s'))) return 'В логине не должно быть пробелов';
    return null;
  }

  String? _validateEmail(String? value) {
    final text = (value ?? '').trim();
    final atIndex = text.indexOf('@');
    if (atIndex <= 0 || atIndex == text.length - 1 || !text.substring(atIndex).contains('.')) {
      return 'Укажи корректный email';
    }
    if (text.contains(RegExp(r'\s'))) return 'Email не должен содержать пробелы';
    return null;
  }

  bool _hasAccountChanges() {
    return _displayNameController.text.trim() != _initialDisplayName ||
        _usernameController.text.trim() != _initialUsername ||
        _emailController.text.trim() != _initialEmail;
  }

  bool _sameDate(DateTime? first, DateTime? second) {
    if (first == null || second == null) return first == second;
    return first.year == second.year &&
        first.month == second.month &&
        first.day == second.day;
  }

  bool _sameNumber(double? first, double? second) {
    if (first == null || second == null) return first == second;
    return (first - second).abs() < 0.000001;
  }

  bool _hasPhysicalDataChanges({
    required double height,
    required double weight,
  }) {
    if (!_hasInitialPhysicalSnapshot) return true;

    return !_sameNumber(height, _initialHeightCm) ||
        !_sameNumber(weight, _initialWeightKg) ||
        !_sameDate(_birthDate, _initialBirthDate) ||
        _gender != _initialGender;
  }

  Future<void> _saveAccount() async {
    if (!_accountFormKey.currentState!.validate()) return;

    if (!_hasAccountChanges()) {
      _returnToHomeWithMessage(
        'Вы не изменили данные аккаунта.',
        isError: true,
      );
      return;
    }

    final user = ApiClient.instance.currentUser;
    if (user == null) {
      _showMessage('Сессия пользователя не найдена. Войди заново.', isError: true);
      return;
    }

    setState(() => _isSavingAccount = true);
    try {
      final updated = await ApiClient.instance.updateAccount(
        userId: user.id,
        displayName: _displayNameController.text.trim(),
        username: _usernameController.text.trim(),
        email: _emailController.text.trim(),
      );

      if (!mounted) return;
      _displayNameController.text = updated.displayName;
      _usernameController.text = updated.username;
      _emailController.text = updated.email;
      _returnToHomeWithMessage('Данные аккаунта сохранены.');
    } catch (error) {
      if (!mounted) return;
      _returnToHomeWithMessage(
        error is ApiException ? error.message : 'Не удалось сохранить аккаунт.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isSavingAccount = false);
    }
  }

  Future<void> _savePhysicalData() async {
    if (!_physicalFormKey.currentState!.validate()) return;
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

    if (!_hasPhysicalDataChanges(height: height, weight: weight)) {
      _returnToHomeWithMessage(
        'Вы не изменили параметры активности.',
        isError: true,
      );
      return;
    }

    setState(() => _isSavingPhysical = true);
    try {
      await ApiClient.instance.updateParameters(
        userId: user.id,
        heightCm: height,
        weightKg: weight,
        birthDate: _birthDate!,
        gender: _gender!,
      );
      if (!mounted) return;
      _returnToHomeWithMessage('Физические параметры сохранены.');
    } catch (error) {
      if (!mounted) return;
      _returnToHomeWithMessage(
        error is ApiException ? error.message : 'Не удалось сохранить параметры.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isSavingPhysical = false);
    }
  }

  String? _detectImageMimeType(Uint8List bytes) {
    const pngSignature = <int>[137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length >= pngSignature.length) {
      var isPng = true;
      for (var index = 0; index < pngSignature.length; index++) {
        if (bytes[index] != pngSignature[index]) {
          isPng = false;
          break;
        }
      }
      if (isPng) return 'image/png';
    }

    if (bytes.length >= 3 &&
        bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    return null;
  }

  Future<void> _pickAndUploadAvatar() async {
    final user = ApiClient.instance.currentUser;
    if (user == null) {
      _showMessage('Сначала войди в аккаунт.', isError: true);
      return;
    }

    try {
      final file = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 86,
        maxWidth: 1200,
        maxHeight: 1200,
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
        _showMessage('Размер фотографии не должен превышать 5 МБ.', isError: true);
        return;
      }

      final mimeType = _detectImageMimeType(bytes);
      if (mimeType == null) {
        _showMessage('Выбери корректную фотографию в формате JPG или PNG.', isError: true);
        return;
      }

      setState(() => _isUploadingAvatar = true);
      await ApiClient.instance.uploadAvatar(
        userId: user.id,
        imageBytes: bytes,
        fileName: file.name,
        mimeType: mimeType,
      );

      if (!mounted) return;
      setState(() => _avatarBytes = bytes);
      _returnToHomeWithMessage('Фотография профиля обновлена.');
    } catch (error) {
      if (!mounted) return;
      _returnToHomeWithMessage(
        error is ApiException ? error.message : 'Не удалось загрузить фотографию.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isUploadingAvatar = false);
    }
  }

  Future<void> _resetAvatar() async {
    if (_isUploadingAvatar || _isResettingAvatar) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _background,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: _border),
        ),
        title: const Text(
          'Сбросить аватар?',
          style: TextStyle(color: _text, fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'Текущая фотография будет удалена. Вместо неё снова появится стандартный значок профиля.',
          style: TextStyle(color: _secondary, fontSize: 12, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Оставить', style: TextStyle(color: _secondary)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD95F58),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Сбросить', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final user = ApiClient.instance.currentUser;
    if (user == null) {
      _returnToHomeWithMessage(
        'Сессия пользователя не найдена. Войди заново.',
        isError: true,
      );
      return;
    }

    setState(() => _isResettingAvatar = true);
    try {
      await ApiClient.instance.resetAvatar(userId: user.id);
      if (!mounted) return;
      setState(() => _avatarBytes = null);
      _returnToHomeWithMessage('Аватар сброшен.');
    } catch (error) {
      if (!mounted) return;
      _returnToHomeWithMessage(
        error is ApiException ? error.message : 'Не удалось сбросить аватар.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isResettingAvatar = false);
    }
  }

  Future<void> _openPasswordDialog() async {
    final payload = await showDialog<_PasswordChangePayload>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _PasswordChangeDialog(),
    );
    if (payload == null || !mounted) return;

    final user = ApiClient.instance.currentUser;
    if (user == null) {
      _showMessage('Сессия пользователя не найдена. Войди заново.', isError: true);
      return;
    }

    setState(() => _isChangingPassword = true);
    try {
      await ApiClient.instance.changePassword(
        userId: user.id,
        currentPassword: payload.currentPassword,
        newPassword: payload.newPassword,
      );
      if (!mounted) return;
      _returnToHomeWithMessage('Пароль успешно изменён.');
    } catch (error) {
      if (!mounted) return;
      _returnToHomeWithMessage(
        error is ApiException ? error.message : 'Не удалось изменить пароль.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isChangingPassword = false);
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
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: Color(0xFFE17064)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: Color(0xFFE17064), width: 1.2),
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

  Widget _editableField({
    required String label,
    required TextEditingController controller,
    required String? Function(String?) validator,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    String? hint,
    TextCapitalization textCapitalization = TextCapitalization.none,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 5),
          child: Text(label, style: const TextStyle(color: _secondary, fontSize: 10)),
        ),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          textCapitalization: textCapitalization,
          autocorrect: false,
          style: const TextStyle(color: _text, fontSize: 12),
          decoration: _inputDecoration(hint: hint),
          validator: validator,
        ),
      ],
    );
  }

  Widget _buildAvatarCard() {
    final userId = ApiClient.instance.currentUser?.id;
    final isAvatarBusy = _isUploadingAvatar || _isResettingAvatar;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: _surfaceLight,
          borderRadius: BorderRadius.circular(15),
          child: InkWell(
            borderRadius: BorderRadius.circular(15),
            onTap: isAvatarBusy ? null : _pickAndUploadAvatar,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: _border.withValues(alpha: 0.7)),
              ),
              child: Row(
                children: [
                  ProfileAvatar(
                    userId: userId,
                    memoryBytes: _avatarBytes,
                    size: 62,
                    borderColor: _mint,
                    backgroundColor: const Color(0xFF103E2F),
                    iconColor: _mintSoft,
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Изменить фотографию',
                          style: TextStyle(color: _mintSoft, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'JPG или PNG · до 5 МБ',
                          style: TextStyle(color: _secondary, fontSize: 9),
                        ),
                      ],
                    ),
                  ),
                  if (_isUploadingAvatar)
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: _mint),
                    )
                  else
                    const Icon(Icons.image_outlined, color: _mint, size: 19),
                ],
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: isAvatarBusy ? null : _resetAvatar,
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFE18A7E),
              disabledForegroundColor: _muted,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              visualDensity: VisualDensity.compact,
            ),
            icon: _isResettingAvatar
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: Color(0xFFE18A7E),
                    ),
                  )
                : const Icon(Icons.restart_alt_rounded, size: 17),
            label: Text(
              _isResettingAvatar ? 'Сбрасываем...' : 'Сбросить аватар',
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAccountSection() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _surface.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _border.withValues(alpha: 0.55)),
      ),
      child: Form(
        key: _accountFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionLabel('Информация вашего аккаунта'),
            _buildAvatarCard(),
            const SizedBox(height: 13),
            _editableField(
              label: 'Отображаемое имя',
              controller: _displayNameController,
              validator: _validateDisplayName,
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 9),
            _editableField(
              label: 'Имя пользователя',
              controller: _usernameController,
              validator: _validateUsername,
            ),
            const SizedBox(height: 9),
            _editableField(
              label: 'Электронная почта',
              controller: _emailController,
              validator: _validateEmail,
              keyboardType: TextInputType.emailAddress,
            ),
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(13),
              onTap: _isChangingPassword ? null : _openPasswordDialog,
              child: Ink(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 14),
                decoration: BoxDecoration(
                  color: _surface,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: _border.withValues(alpha: 0.55)),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Изменить пароль',
                        style: TextStyle(color: _mintSoft, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (_isChangingPassword)
                      const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(strokeWidth: 2, color: _mint),
                      )
                    else
                      const Icon(Icons.chevron_right_rounded, color: _muted, size: 20),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 13),
            SizedBox(
              height: 44,
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _isSavingAccount ? null : _saveAccount,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _mint,
                  disabledBackgroundColor: _mint.withValues(alpha: 0.45),
                  foregroundColor: const Color(0xFF073023),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                ),
                child: _isSavingAccount
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF073023)))
                    : const Text('Сохранить данные аккаунта', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ),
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
      child: Form(
        key: _physicalFormKey,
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
              validator: (value) => value == null ? 'Выбери пол' : null,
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
            const SizedBox(height: 13),
            SizedBox(
              height: 44,
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _isSavingPhysical ? null : _savePhysicalData,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _mint,
                  disabledBackgroundColor: _mint.withValues(alpha: 0.45),
                  foregroundColor: const Color(0xFF073023),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                ),
                child: _isSavingPhysical
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF073023),
                        ),
                      )
                    : const Text(
                        'Сохранить параметры активности',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(13, 4, 13, 18),
      physics: const BouncingScrollPhysics(),
      children: [
        _buildAccountSection(),
        const SizedBox(height: 14),
        _buildPhysicalDataSection(),
      ],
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

class _PasswordChangePayload {
  const _PasswordChangePayload({
    required this.currentPassword,
    required this.newPassword,
  });

  final String currentPassword;
  final String newPassword;
}

class _PasswordChangeDialog extends StatefulWidget {
  const _PasswordChangeDialog();

  @override
  State<_PasswordChangeDialog> createState() => _PasswordChangeDialogState();
}

class _PasswordChangeDialogState extends State<_PasswordChangeDialog> {
  static const Color _surface = Color(0xFF10382B);
  static const Color _mint = Color(0xFF45D5A0);
  static const Color _text = Color(0xFFF0F7F2);
  static const Color _secondary = Color(0xFFA8C1B5);
  static const Color _muted = Color(0xFF78998B);
  static const Color _border = Color(0xFF285A45);

  final _formKey = GlobalKey<FormState>();
  final _currentController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  InputDecoration _decoration(String label, bool obscure, VoidCallback onToggle) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: _secondary, fontSize: 12),
      filled: true,
      fillColor: const Color(0xFF0B2B21),
      suffixIcon: IconButton(
        onPressed: onToggle,
        icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: _muted, size: 18),
      ),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _border.withValues(alpha: 0.65))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _mint)),
    );
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(
      _PasswordChangePayload(
        currentPassword: _currentController.text,
        newPassword: _newController.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF08271E),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: _border)),
      title: const Text('Изменение пароля', style: TextStyle(color: _text, fontSize: 16, fontWeight: FontWeight.w700)),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _currentController,
              obscureText: _obscureCurrent,
              style: const TextStyle(color: _text, fontSize: 13),
              decoration: _decoration('Текущий пароль', _obscureCurrent, () => setState(() => _obscureCurrent = !_obscureCurrent)),
              validator: (value) => (value ?? '').isEmpty ? 'Введи текущий пароль' : null,
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _newController,
              obscureText: _obscureNew,
              style: const TextStyle(color: _text, fontSize: 13),
              decoration: _decoration('Новый пароль', _obscureNew, () => setState(() => _obscureNew = !_obscureNew)),
              validator: (value) {
                final text = value ?? '';
                if (text.length < 8 || text.length > 72) return 'От 8 до 72 символов';
                if (utf8.encode(text).length > 72) return 'Пароль слишком длинный';
                if (text == _currentController.text) return 'Новый пароль должен отличаться';
                return null;
              },
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _confirmController,
              obscureText: _obscureConfirm,
              style: const TextStyle(color: _text, fontSize: 13),
              decoration: _decoration('Повтори новый пароль', _obscureConfirm, () => setState(() => _obscureConfirm = !_obscureConfirm)),
              validator: (value) => value != _newController.text ? 'Пароли не совпадают' : null,
            ),
            const SizedBox(height: 8),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('Используй не менее 8 символов.', style: TextStyle(color: _muted, fontSize: 10)),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена', style: TextStyle(color: _secondary)),
        ),
        ElevatedButton(
          onPressed: _submit,
          style: ElevatedButton.styleFrom(backgroundColor: _mint, foregroundColor: const Color(0xFF073023)),
          child: const Text('Обновить пароль', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}
