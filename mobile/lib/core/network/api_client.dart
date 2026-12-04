import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Клиент для работы с REST API Ludo-Step.
///
/// Хранит cookie серверной сессии в оперативной памяти и безопасном
/// хранилище устройства, чтобы авторизация переживала перезапуск приложения.
class ApiClient {
  ApiClient._();

  static final ApiClient instance = ApiClient._();

  static const String _baseUrl = String.fromEnvironment(
    'LUDOSTEP_API_URL',
    defaultValue: 'http://10.0.2.2:8080',
  );

  static const Duration _requestTimeout = Duration(seconds: 15);

  final HttpClient _httpClient = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);

  final Map<String, String> _cookies = <String, String>{};

  static final FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _sessionCookieKey = 'ludostep.session.jsessionid';
  static const String _userIdKey = 'ludostep.session.user_id';

  String? _csrfToken;
  String _csrfHeaderName = 'X-CSRF-TOKEN';

  LudoUser? currentUser;

  /// Создаёт пользователя и сразу выполняет вход.
  ///
  /// Backend разделяет регистрацию и авторизацию на два endpoint,
  /// поэтому после успешной регистрации отправляется отдельный запрос входа.
  Future<LudoUser> registerAndLogin({
    required String username,
    required String email,
    required String password,
  }) async {
    await _refreshCsrfToken();

    final registrationJson = await _request(
      method: 'POST',
      path: '/api/users',
      withCsrf: true,
      body: <String, dynamic>{
        'username': username.trim(),
        'email': email.trim(),
        'password': password,
        'birthDate': null,
        'gender': null,
      },
    );

    final user = LudoUser.fromJson(registrationJson);

    // После регистрации получаем серверную сессию для сохранения профиля.
    await login(
      identifier: email,
      password: password,
    );

    currentUser = user;
    return user;
  }

  /// Выполняет вход. Пока backend принимает для входа email.
  Future<LudoUser> login({
    required String identifier,
    required String password,
  }) async {
    await _ensureCsrfToken();

    final userJson = await _request(
      method: 'POST',
      path: '/api/users/login',
      withCsrf: true,
      body: <String, dynamic>{
        'email': identifier.trim(),
        'password': password,
      },
    );

    // При входе backend меняет идентификатор сессии и сбрасывает CSRF-токен.
    _csrfToken = null;

    final user = LudoUser.fromJson(userJson);
    currentUser = user;
    await _saveAuthenticatedSession(user);
    return user;
  }

  /// Восстанавливает сессию после запуска приложения.
  ///
  /// Сначала загружает JSESSIONID и ID пользователя из защищённого
  /// хранилища, затем проверяет сессию на backend через защищённые GET.
  /// При истёкшей/недействительной сессии локальные данные очищаются.
  /// Сетевые ошибки не удаляют сохранённую сессию: приложение сможет
  /// предложить повторить проверку, когда сервер станет доступен.
  Future<RestoredSession?> restoreSession() async {
    final savedCookie = await _secureStorage.read(key: _sessionCookieKey);
    final savedUserId = await _secureStorage.read(key: _userIdKey);
    final userId = int.tryParse(savedUserId ?? '');

    if (savedCookie == null || savedCookie.isEmpty || userId == null) {
      await clearSession();
      return null;
    }

    _cookies
      ..clear()
      ..['JSESSIONID'] = savedCookie;
    _csrfToken = null;
    currentUser = null;

    try {
      final userJson = await _request(
        method: 'GET',
        path: '/api/users/$userId',
      );
      final user = LudoUser.fromJson(userJson);

      if (user.id != userId) {
        await clearSession();
        return null;
      }

      final parametersJson = await _request(
        method: 'GET',
        path: '/api/users/$userId/parameters',
      );

      final profileCompleted =
          parametersJson['heightCm'] != null &&
          parametersJson['weightKg'] != null &&
          parametersJson['birthDate'] != null &&
          parametersJson['gender'] is String &&
          (parametersJson['gender'] as String).isNotEmpty;

      currentUser = user;
      return RestoredSession(
        user: user,
        profileCompleted: profileCompleted,
      );
    } on ApiException catch (error) {
      if (error.statusCode == 401 ||
          error.statusCode == 403 ||
          error.statusCode == 404) {
        await clearSession();
        return null;
      }
      rethrow;
    }
  }

  /// Удаляет локальные данные авторизации.
  Future<void> clearSession() async {
    currentUser = null;
    _cookies.clear();
    _csrfToken = null;
    await _secureStorage.delete(key: _sessionCookieKey);
    await _secureStorage.delete(key: _userIdKey);
  }

  /// Завершает серверную сессию и очищает защищённое хранилище.
  Future<void> logout() async {
    try {
      await _ensureCsrfToken();
      await _request(
        method: 'POST',
        path: '/api/users/logout',
        withCsrf: true,
      );
    } finally {
      await clearSession();
    }
  }

  /// Загружает физические параметры профиля пользователя.
  Future<UserParameters> getParameters({required int userId}) async {
    final response = await _request(
      method: 'GET',
      path: '/api/users/$userId/parameters',
    );

    return UserParameters.fromJson(response);
  }

  /// Сохраняет физические параметры профиля текущего пользователя.
  Future<void> updateParameters({
    required int userId,
    required double heightCm,
    required double weightKg,
    required DateTime birthDate,
    required String gender,
  }) async {
    await _ensureCsrfToken();

    final normalizedGender = switch (gender) {
      'male' => 'Мужской',
      'female' => 'Женский',
      'Мужской' => 'Мужской',
      'Женский' => 'Женский',
      _ => throw const ApiException('Не удалось определить выбранный пол.'),
    };

    await _request(
      method: 'PUT',
      path: '/api/users/$userId/parameters',
      withCsrf: true,
      body: <String, dynamic>{
        'heightCm': heightCm,
        'weightKg': weightKg,
        'birthDate': _formatDate(birthDate),
        'gender': normalizedGender,
      },
    );
  }

  /// Синхронизирует итоговое количество шагов за календарный день.
  ///
  /// Backend выполняет UPSERT по паре user_id + step_date, поэтому повторная
  /// отправка того же дневного итога обновляет запись, а не начисляет шаги
  /// повторно.
  Future<DailyStepsSyncResult> syncDailySteps({
    required DateTime stepDate,
    required int stepCount,
  }) async {
    if (stepCount < 0 || stepCount > 250000) {
      throw const ApiException(
        'Количество шагов должно быть в диапазоне от 0 до 250 000.',
      );
    }

    await _ensureCsrfToken();

    final response = await _request(
      method: 'PUT',
      path: '/api/steps/daily',
      withCsrf: true,
      body: <String, dynamic>{
        'stepDate': _formatDate(stepDate),
        'stepCount': stepCount,
      },
    );

    return DailyStepsSyncResult.fromJson(response);
  }

  /// Получает сохранённый сервером итог шагов за указанный день.
  Future<DailyStepsSyncResult?> getDailySteps({
    required DateTime stepDate,
  }) async {
    final date = _formatDate(stepDate);

    try {
      final response = await _request(
        method: 'GET',
        path: '/api/steps/daily?stepDate=$date',
      );
      return DailyStepsSyncResult.fromJson(response);
    } on ApiException catch (error) {
      if (error.statusCode == 404) {
        return null;
      }
      rethrow;
    }
  }

  Future<void> _ensureCsrfToken() async {
    if (_csrfToken == null || _csrfToken!.isEmpty) {
      await _refreshCsrfToken();
    }
  }

  Future<void> _refreshCsrfToken() async {
    final csrfJson = await _request(
      method: 'GET',
      path: '/api/users/csrf',
    );

    final token = csrfJson['token'];
    if (token is! String || token.isEmpty) {
      throw const ApiException(
        'Сервер не вернул CSRF-токен. Проверьте настройки backend.',
      );
    }

    _csrfToken = token;

    final headerName = csrfJson['headerName'];
    if (headerName is String && headerName.isNotEmpty) {
      _csrfHeaderName = headerName;
    }
  }

  Future<Map<String, dynamic>> _request({
    required String method,
    required String path,
    Map<String, dynamic>? body,
    bool withCsrf = false,
  }) async {
    try {
      final normalizedBaseUrl = _baseUrl.endsWith('/')
          ? _baseUrl.substring(0, _baseUrl.length - 1)
          : _baseUrl;

      final uri = Uri.parse('$normalizedBaseUrl$path');
      final request = await _httpClient
          .openUrl(method, uri)
          .timeout(_requestTimeout);

      request.headers.set(HttpHeaders.acceptHeader, 'application/json');

      if (body != null) {
        request.headers.set(
          HttpHeaders.contentTypeHeader,
          'application/json; charset=utf-8',
        );
      }

      if (_cookies.isNotEmpty) {
        final cookieHeader = _cookies.entries
            .map((entry) => '${entry.key}=${entry.value}')
            .join('; ');
        request.headers.set(HttpHeaders.cookieHeader, cookieHeader);
      }

      if (withCsrf) {
        final token = _csrfToken;
        if (token == null || token.isEmpty) {
          throw const ApiException(
            'Отсутствует CSRF-токен. Повторите запрос.',
          );
        }
        request.headers.set(_csrfHeaderName, token);
      }

      if (body != null) {
        request.add(utf8.encode(jsonEncode(body)));
      }

      final response = await request.close().timeout(_requestTimeout);
      await _storeCookies(response.headers);

      final responseBody = await utf8.decoder
          .bind(response)
          .join()
          .timeout(_requestTimeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          _extractErrorMessage(responseBody, response.statusCode),
          statusCode: response.statusCode,
        );
      }

      if (responseBody.trim().isEmpty) {
        return <String, dynamic>{};
      }

      final decoded = jsonDecode(responseBody);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }

      throw const ApiException('Сервер вернул ответ в неизвестном формате.');
    } on ApiException {
      rethrow;
    } on SocketException {
      throw const ApiException(
        'Не удалось подключиться к серверу. Проверьте, что backend запущен '
        'и адрес сервера указан правильно.',
      );
    } on TimeoutException {
      throw const ApiException(
        'Сервер слишком долго не отвечает. Попробуйте ещё раз.',
      );
    } on HttpException {
      throw const ApiException(
        'Ошибка сетевого соединения с сервером.',
      );
    } on FormatException {
      throw const ApiException(
        'Сервер вернул некорректный ответ.',
      );
    }
  }

  Future<void> _storeCookies(HttpHeaders headers) async {
    final setCookieHeaders = headers[HttpHeaders.setCookieHeader];
    if (setCookieHeaders == null) {
      return;
    }

    for (final header in setCookieHeaders) {
      final cookiePair = header.split(';').first.trim();
      final separatorIndex = cookiePair.indexOf('=');

      if (separatorIndex <= 0) {
        continue;
      }

      final name = cookiePair.substring(0, separatorIndex).trim();
      final value = cookiePair.substring(separatorIndex + 1).trim();

      if (name.isEmpty) {
        continue;
      }

      final deletesCookie = value.isEmpty ||
          header.toLowerCase().contains('max-age=0');

      if (deletesCookie) {
        _cookies.remove(name);
        if (name == 'JSESSIONID') {
          await _secureStorage.delete(key: _sessionCookieKey);
        }
      } else {
        _cookies[name] = value;
        if (name == 'JSESSIONID') {
          await _secureStorage.write(
            key: _sessionCookieKey,
            value: value,
          );
        }
      }
    }
  }

  Future<void> _saveAuthenticatedSession(LudoUser user) async {
    final sessionId = _cookies['JSESSIONID'];
    if (sessionId == null || sessionId.isEmpty) {
      throw const ApiException(
        'Сервер не сохранил сессию. Попробуйте войти ещё раз.',
      );
    }

    await _secureStorage.write(
      key: _sessionCookieKey,
      value: sessionId,
    );
    await _secureStorage.write(
      key: _userIdKey,
      value: user.id.toString(),
    );
  }

  String _extractErrorMessage(String responseBody, int statusCode) {
    if (responseBody.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(responseBody);
        if (decoded is Map<String, dynamic>) {
          final message = decoded['message'] ?? decoded['detail'];
          if (message is String && message.isNotEmpty) {
            return _translateServerMessage(message);
          }
        }
      } on FormatException {
        // Используем стандартное сообщение ниже.
      }
    }

    return switch (statusCode) {
      401 => 'Неверный email или пароль.',
      403 => 'Сервер отклонил запрос. Обновите приложение и повторите попытку.',
      404 => 'Запрашиваемые данные не найдены.',
      409 => 'Пользователь с такими данными уже существует.',
      400 => 'Проверьте правильность введённых данных.',
      _ => 'Ошибка сервера ($statusCode). Попробуйте позже.',
    };
  }

  String _translateServerMessage(String message) {
    final normalized = message.toLowerCase();

    if (normalized.contains('username is already taken')) {
      return 'Этот логин уже занят. Придумайте другой.';
    }
    if (normalized.contains('email is already registered')) {
      return 'Пользователь с таким email уже зарегистрирован.';
    }
    if (normalized.contains('invalid email or password')) {
      return 'Неверный email или пароль.';
    }
    if (normalized.contains('email must be valid')) {
      return 'Введите корректный email.';
    }
    if (normalized.contains('password must contain')) {
      return 'Пароль должен содержать от 8 до 72 символов.';
    }

    return message;
  }

  String _formatDate(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
}

class LudoUser {
  final int id;
  final String username;
  final String email;

  const LudoUser({
    required this.id,
    required this.username,
    required this.email,
  });

  factory LudoUser.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final id = rawId is int ? rawId : int.tryParse('$rawId');

    if (id == null) {
      throw const ApiException('Сервер не вернул идентификатор пользователя.');
    }

    return LudoUser(
      id: id,
      username: json['username'] as String? ?? '',
      email: json['email'] as String? ?? '',
    );
  }
}

class DailyStepsSyncResult {
  final DateTime stepDate;
  final int stepCount;
  final DateTime? syncedAt;

  const DailyStepsSyncResult({
    required this.stepDate,
    required this.stepCount,
    required this.syncedAt,
  });

  factory DailyStepsSyncResult.fromJson(Map<String, dynamic> json) {
    final rawDate = json['stepDate'];
    final rawCount = json['stepCount'];
    final rawSyncedAt = json['syncedAt'];

    if (rawDate is! String || rawCount is! num) {
      throw const ApiException(
        'Сервер вернул некорректную статистику шагов.',
      );
    }

    return DailyStepsSyncResult(
      stepDate: DateTime.parse(rawDate),
      stepCount: rawCount.toInt(),
      syncedAt: rawSyncedAt is String
          ? DateTime.tryParse(rawSyncedAt)
          : null,
    );
  }
}

class UserParameters {
  final double? heightCm;
  final double? weightKg;
  final DateTime? birthDate;
  final String? gender;

  const UserParameters({
    required this.heightCm,
    required this.weightKg,
    required this.birthDate,
    required this.gender,
  });

  factory UserParameters.fromJson(Map<String, dynamic> json) {
    final rawHeight = json['heightCm'];
    final rawWeight = json['weightKg'];
    final rawBirthDate = json['birthDate'];
    final rawGender = json['gender'];

    return UserParameters(
      heightCm: rawHeight is num ? rawHeight.toDouble() : double.tryParse('$rawHeight'),
      weightKg: rawWeight is num ? rawWeight.toDouble() : double.tryParse('$rawWeight'),
      birthDate: rawBirthDate is String ? DateTime.tryParse(rawBirthDate) : null,
      gender: rawGender is String && rawGender.trim().isNotEmpty
          ? rawGender.trim()
          : null,
    );
  }
}

class RestoredSession {
  final LudoUser user;
  final bool profileCompleted;

  const RestoredSession({
    required this.user,
    required this.profileCompleted,
  });
}

class ApiException implements Exception {
  final String message;
  final int? statusCode;

  const ApiException(
    this.message, {
    this.statusCode,
  });

  @override
  String toString() => message;
}
