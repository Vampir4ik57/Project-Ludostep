import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../database/local_profile_cache.dart';
import 'server_config.dart';

/// Клиент для работы с REST API Ludo-Step.
///
/// Хранит cookie серверной сессии в оперативной памяти и безопасном
/// хранилище устройства, чтобы авторизация переживала перезапуск приложения.
class ApiClient {
  ApiClient._({
    String? baseUrl,
    String storagePrefix = 'ludostep.session',
    Future<List<ConnectivityResult>> Function()? checkConnectivity,
    LocalProfileCache? profileCache,
  }) : _fixedBaseUrl = baseUrl,
       _sessionCookieKey = '$storagePrefix.jsessionid',
       _userIdKey = '$storagePrefix.user_id',
       _checkConnectivity = checkConnectivity ?? Connectivity().checkConnectivity,
       _profileCache = profileCache ?? LocalProfileCache.instance;

  /// An isolated client for device integration tests. Never use production keys.
  ApiClient.forTesting({required String baseUrl, required String storagePrefix,
    required Future<List<ConnectivityResult>> Function() checkConnectivity,
    required LocalProfileCache profileCache})
    : this._(baseUrl: baseUrl, storagePrefix: storagePrefix,
        checkConnectivity: checkConnectivity, profileCache: profileCache);

  void closeForTesting() => _httpClient.close(force: true);


  static final ApiClient instance = ApiClient._();

  final String? _fixedBaseUrl;
  Future<String> serverUrl() async => _fixedBaseUrl ?? await ServerConfig.read();
  bool _switchingServer = false;

  /// Only for a changed address of the SAME database. Keep the offline
  /// profile and pending steps; revoke the old cookie before publishing URL.
  Future<void> changeServer(String value) async {
    if (!developerModeEnabled || _fixedBaseUrl != null || _switchingServer || _reauthenticating) {
      throw const ApiException('Смена адреса сейчас недоступна.');
    }
    final url = ServerConfig.normalize(value);
    if (url == await serverUrl()) return;
    if (_switchingServer || _reauthenticating) {
      throw const ApiException('Смена адреса сейчас недоступна.');
    }
    _switchingServer = true;
    final epoch = ++_sessionEpoch;
    _restoring = null;
    _httpClient.close(force: true);
    _httpClient = _newHttpClient();
    try {
      await _expireSession(epoch);
      _checkEpoch(epoch);
      await ServerConfig.save(url);
    } finally {
      _switchingServer = false;
    }
  }

  final Future<List<ConnectivityResult>> Function() _checkConnectivity;

  static const Duration _requestTimeout = Duration(seconds: 15);

  static HttpClient _newHttpClient() => HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);
  HttpClient _httpClient = _newHttpClient();

  final Map<String, String> _cookies = <String, String>{};

  static final FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  final String _sessionCookieKey;
  final String _userIdKey;

  String? _csrfToken;
  String _csrfHeaderName = 'X-CSRF-TOKEN';

  LudoUser? currentUser;
  SessionConnection connection = SessionConnection.online;
  void networkLost() {
    if (connection != SessionConnection.expired) connection = SessionConnection.offline;
  }

  void _requireOnline(int userId) {
    if (currentUser?.id != userId || connection != SessionConnection.online) {
      throw const ApiException('Для этого действия необходимо подключение к серверу.');
    }
  }

  Future<bool> verifyOnline(int userId) async {
    if (currentUser?.id != userId || connection == SessionConnection.expired) return false;
    try {
      final results = await _checkConnectivity().timeout(const Duration(seconds: 2));
      if (results.every((result) => result == ConnectivityResult.none)) {
        networkLost();
        return false;
      }
      return await recoverConnection(userId);
    } catch (_) {
      return false;
    }
  }

  final LocalProfileCache _profileCache;
  int _sessionEpoch = 0;
  bool _persistSessionCookie = false;
  bool _reauthenticating = false;
  Future<void> _sessionWrites = Future<void>.value();

  // Serialize secure-storage writes: a slow response cannot restore credentials
  // after a subsequent logout or replace a new account's cookie.
  Future<void> _writeSessionStorage(Future<void> Function() action) {
    final next = _sessionWrites.then((_) => action());
    _sessionWrites = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  void _checkEpoch(int epoch) {
    if (epoch != _sessionEpoch) throw const ApiException('Сессия изменена.');
  }

  Future<RestoredSession?>? _restoring;

  Future<RestoredSession?> _cachedSession(int id, SessionConnection state, int epoch) async {
    if (epoch != _sessionEpoch) return null;
    final row = await _profileCache.read(id);
    if (row?['profile_json'] is! String || row?['profile_completed'] != 1) return null;
    final user = LudoUser.fromJson(jsonDecode(row!['profile_json'] as String) as Map<String, dynamic>);
    if (user.id <= 0) return null;
    if (user.id != id || await _secureStorage.read(key: _userIdKey) != '$id' || epoch != _sessionEpoch) return null;
    await _writeSessionStorage(() async {
      _checkEpoch(epoch);
      await _profileCache.setStepOwner(id, DateTime.now());
    });
    if (epoch != _sessionEpoch) return null;
    currentUser = user;
    connection = state;
    _currentAvatarBytes = row['avatar'] as Uint8List?;
    _currentAvatarUserId = id;
    _currentAvatarLoaded = false;
    return RestoredSession(user: user, profileCompleted: true);
  }

  Map<String, dynamic> _userJson(LudoUser user) => {
    'id': user.id, 'username': user.username, 'displayName': user.displayName,
    'email': user.email, 'avatarUrl': user.avatarUrl,
  };

  Future<void> _cacheUser(LudoUser user) => _profileCache.saveProfile(user.id, _userJson(user));

  Future<bool> recoverConnection(int userId) async {
    if (currentUser?.id != userId) return false;
    final session = await restoreSession();
    return session?.user.id == userId && connection == SessionConnection.online;
  }


  Uint8List? _currentAvatarBytes;
  int? _currentAvatarUserId;
  bool _currentAvatarLoaded = false;

  Uint8List? get currentAvatarBytes => _currentAvatarBytes;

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

  /// Выполняет вход по email или уникальному username.
  Future<LudoUser> login({
    required String identifier,
    required String password,
  }) async {
    await clearSession();
    final epoch = _sessionEpoch;
    _currentAvatarBytes = null;
    _currentAvatarUserId = null;
    _currentAvatarLoaded = false;
    await _ensureCsrfToken();

    final userJson = await _request(
      method: 'POST',
      path: '/api/users/login',
      withCsrf: true,
      body: <String, dynamic>{
        'identifier': identifier.trim(),
        'password': password,
      },
    );

    // При входе backend меняет идентификатор сессии и сбрасывает CSRF-токен.
    _csrfToken = null;

    if (epoch != _sessionEpoch) throw const ApiException('Сессия изменена.');
    final user = LudoUser.fromJson(userJson);
    await _saveAuthenticatedSession(user, epoch);
    await _cacheUser(user);
    _checkEpoch(epoch);
    currentUser = user;
    connection = SessionConnection.online;
    return user;
  }

  /// Восстанавливает сессию после запуска приложения.
  ///
  /// Сначала загружает JSESSIONID и ID пользователя из защищённого
  /// хранилища, затем проверяет сессию на backend через защищённые GET.
  /// При недоступности сервера разрешён только доступ к сохранённому профилю.
  /// Истёкшая сессия сохраняет локальный аккаунт, но не права на серверные операции.
  Future<RestoredSession?> restoreSession({bool allowOffline = true}) {
    if (_reauthenticating || _switchingServer) return Future<RestoredSession?>.value(null);
    if (!allowOffline) return _restoreSession(allowOffline: false);
    final running = _restoring;
    if (running != null) return running;
    final epoch = _sessionEpoch;
    return _restoring = _restoreSession(allowOffline: true).whenComplete(() {
      if (epoch == _sessionEpoch) _restoring = null;
    });
  }

  Future<RestoredSession?> _restoreSession({required bool allowOffline}) async {
    final epoch = _sessionEpoch;
    final savedCookie = await _secureStorage.read(key: _sessionCookieKey);
    final userId = int.tryParse(await _secureStorage.read(key: _userIdKey) ?? '');
    if (epoch != _sessionEpoch) return null;
    if (userId == null || userId <= 0) {
      await _writeSessionStorage(() async {
        if (epoch == _sessionEpoch) await _profileCache.setStepOwner(null, DateTime.now());
      });
      return null;
    }
    if (savedCookie == null || savedCookie.isEmpty) {
      return allowOffline ? _cachedSession(userId, SessionConnection.expired, epoch) : null;
    }
    if (allowOffline) {
      List<ConnectivityResult>? results;
      try { results = await _checkConnectivity().timeout(const Duration(seconds: 2)); }
      catch (_) { /* A plugin failure is not proof of no network. */ }
      if (epoch != _sessionEpoch) return null;
      if (results != null && results.every((r) => r == ConnectivityResult.none)) {
        final cached = await _cachedSession(userId, SessionConnection.offline, epoch);
        if (cached != null) return cached;
        throw const ApiException('Для первого запуска после обновления требуется подключение.', isNetworkFailure: true);
      }
    }
    _cookies..clear()..['JSESSIONID'] = savedCookie;
    _persistSessionCookie = true;
    _csrfToken = null;
    try {
      final user = LudoUser.fromJson(await _request(method: 'GET', path: '/api/users/$userId'));
      if (epoch != _sessionEpoch) return null;
      if (user.id != userId) { await clearSession(); return null; }
      final parameters = await _request(method: 'GET', path: '/api/users/$userId/parameters');
      if (epoch != _sessionEpoch) return null;
      final previous = await _profileCache.read(userId);
      final oldProfile = previous?['profile_json'];
      final oldAvatarUrl = oldProfile is String
          ? LudoUser.fromJson(jsonDecode(oldProfile) as Map<String, dynamic>).avatarUrl : null;
      _checkEpoch(epoch);
      await _profileCache.saveCompleteProfile(userId, _userJson(user), parameters,
          clearAvatar: user.avatarUrl == null || user.avatarUrl != oldAvatarUrl);
      _checkEpoch(epoch);
      if (user.avatarUrl == null || user.avatarUrl != oldAvatarUrl) {
        _currentAvatarBytes = null;
        _currentAvatarUserId = null;
        _currentAvatarLoaded = false;
      }
      if (epoch != _sessionEpoch) return null;
      await _writeSessionStorage(() async {
        _checkEpoch(epoch);
        await _profileCache.setStepOwner(userId, DateTime.now());
      });
      if (epoch != _sessionEpoch) return null;
      currentUser = user;
      connection = SessionConnection.online;
      final complete = LocalProfileCache.isComplete(parameters);
      // Cache the actual photograph as well as its server URL. Do not block
      // opening the step counter on image download.
      if (user.avatarUrl != null) {
        unawaited(_warmAvatar(userId));
      }
      return RestoredSession(user: user, profileCompleted: complete);
    } on ApiException catch (error) {
      if (epoch != _sessionEpoch) return null;
      if (error.statusCode == 404) { await clearSession(); return null; }
      if (error.statusCode == 401 || error.statusCode == 403) {
        await _expireSession(epoch);
        final cached = allowOffline ? await _cachedSession(userId, SessionConnection.expired, epoch) : null;
        if (cached != null) return cached;
        if (epoch != _sessionEpoch) return null;
        await clearSession();
        return null;
      }
      if (allowOffline && (error.isNetworkFailure || (error.statusCode ?? 0) >= 500)) {
        final cached = await _cachedSession(userId, SessionConnection.unavailable, epoch);
        if (cached != null) return cached;
      }
      rethrow;
    }
  }

  Future<void> _warmAvatar(int userId) async {
    try { await getAvatarBytes(userId: userId); } catch (_) { /* Keep the last cached photo. */ }
  }

  Future<void> _expireSession(int epoch) async {
    if (epoch != _sessionEpoch) return;
    _persistSessionCookie = false;
    _cookies.clear();
    _csrfToken = null;
    connection = SessionConnection.expired;
    await _writeSessionStorage(() async {
      if (epoch == _sessionEpoch) await _secureStorage.delete(key: _sessionCookieKey);
    });
  }

  /// Re-authorize only the current local account. A failed password or a
  /// network outage must not remove the offline profile or stop step tracking.
  Future<void> reauthenticate({required int userId, required String password}) async {
    final local = currentUser;
    if (local == null || local.id != userId || connection != SessionConnection.expired || _reauthenticating || _switchingServer) {
      throw const ApiException('Повторный вход сейчас недоступен.');
    }
    _reauthenticating = true;
    final epoch = ++_sessionEpoch;
    _restoring = null;
    try {
      await _expireSession(epoch);
      await _refreshCsrfToken();
      _checkEpoch(epoch);
      final user = LudoUser.fromJson(await _request(method: 'POST', path: '/api/users/login',
        withCsrf: true, body: {'email': local.email, 'password': password}));
      _checkEpoch(epoch);
      if (user.id != userId) throw const ApiException('Войдите в тот же аккаунт.');
      _csrfToken = null;
      final parameters = await _request(method: 'GET', path: '/api/users/$userId/parameters');
      _checkEpoch(epoch);
      if (!LocalProfileCache.isComplete(parameters)) {
        throw const ApiException('Профиль на сервере не заполнен. Выполните обычный вход.');
      }
      await _profileCache.saveCompleteProfile(userId, _userJson(user), parameters,
        clearAvatar: user.avatarUrl == null || user.avatarUrl != local.avatarUrl);
      _checkEpoch(epoch);
      await _saveAuthenticatedSession(user, epoch);
      _checkEpoch(epoch);
      currentUser = user;
      connection = SessionConnection.online;
      _currentAvatarLoaded = false;
      _currentAvatarBytes = null;
      _currentAvatarUserId = null;
      if (user.avatarUrl != null) unawaited(_warmAvatar(userId));
    } catch (_) {
      // Do not touch the ownership marker or the encrypted per-account data.
      if (epoch == _sessionEpoch) await _expireSession(epoch);
      rethrow;
    } finally {
      if (epoch == _sessionEpoch) _reauthenticating = false;
    }
  }

  /// Удаляет локальные данные авторизации.
  Future<void> clearSession() async {
    final boundary = DateTime.now();
    final epoch = ++_sessionEpoch;
    _restoring = null;
    _reauthenticating = false;
    _persistSessionCookie = false;
    connection = SessionConnection.expired;
    currentUser = null;
    _currentAvatarBytes = null;
    _currentAvatarUserId = null;
    _currentAvatarLoaded = false;
    _cookies.clear();
    _csrfToken = null;
    await _writeSessionStorage(() async {
      if (epoch != _sessionEpoch) return;
      try {
        await _profileCache.setStepOwner(null, boundary);
      } finally {
        // A database error must not leave the local login accessible.
        await _secureStorage.delete(key: _userIdKey);
        await _secureStorage.delete(key: _sessionCookieKey);
      }
    });
  }

  /// Завершает серверную сессию и очищает защищённое хранилище.
  Future<void> logout() async {
    // Revoke local access and stop background ownership even if logout HTTP fails.
    final canContact = connection == SessionConnection.online;
    final boundary = DateTime.now();
    final epoch = ++_sessionEpoch;
    _restoring = null;
    _reauthenticating = false;
    _persistSessionCookie = false;
    currentUser = null;
    connection = SessionConnection.expired;
    try {
      await _writeSessionStorage(() async {
        if (epoch == _sessionEpoch) {
          try {
            await _profileCache.setStepOwner(null, boundary);
          } finally {
            await _secureStorage.delete(key: _userIdKey);
          }
        }
      });
      _checkEpoch(epoch);
      if (!canContact) throw const ApiException('Серверная сессия не подтверждена.');
      await _ensureCsrfToken();
      await _request(
        method: 'POST',
        path: '/api/users/logout',
        withCsrf: true,
      );
    } finally {
      if (epoch == _sessionEpoch) await clearSession();
    }
  }

  /// Загружает физические параметры профиля пользователя.
  Future<UserParameters> getParameters({required int userId}) async {
    if (currentUser?.id != userId) throw const ApiException('Нет пользователя.');
    final epoch = _sessionEpoch;
    if (connection == SessionConnection.online) {
      try {
        final response = await _request(method: 'GET', path: '/api/users/$userId/parameters');
        _checkEpoch(epoch);
        await _profileCache.saveParameters(userId, response);
        _checkEpoch(epoch);
        return UserParameters.fromJson(response);
      } on ApiException catch (error) {
        _checkEpoch(epoch);
        if (error.statusCode == 401) {
          await _expireSession(epoch);
        } else if (!error.isNetworkFailure && (error.statusCode ?? 0) < 500) {
          rethrow;
        }
      }
    }
    final row = await _profileCache.read(userId);
    _checkEpoch(epoch);
    if (currentUser?.id != userId) throw const ApiException('Сессия изменена.');
    final cached = row?['parameters_json'];
    if (cached is String) return UserParameters.fromJson(jsonDecode(cached) as Map<String, dynamic>);
    throw const ApiException('Данные профиля ещё не сохранены.');
  }

  /// Сохраняет физические параметры профиля текущего пользователя.
  Future<void> updateParameters({
    required int userId,
    required double heightCm,
    required double weightKg,
    required DateTime birthDate,
    required String gender,
  }) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);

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
    _checkEpoch(epoch);
    await _profileCache.saveParameters(userId, {
      'heightCm': heightCm, 'weightKg': weightKg,
      'birthDate': _formatDate(birthDate), 'gender': normalizedGender,
    });
  }

  /// Обновляет отображаемое имя, логин и email пользователя.
  ///
  /// Контракт backend: PUT /api/users/{id}/account.
  /// Ответ должен содержать обновлённый UserResponse.
  Future<LudoUser> updateAccount({
    required int userId,
    required String displayName,
    required String email,
  }) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);

    final response = await _request(
      method: 'PUT',
      path: '/api/users/$userId/account',
      withCsrf: true,
      body: <String, dynamic>{
        'displayName': displayName.trim(),
        'email': email.trim(),
      },
    );

    _checkEpoch(epoch);
    final updatedUser = LudoUser.fromJson(response);
    if (updatedUser.id != userId) throw const ApiException('Сервер вернул другой аккаунт.');
    currentUser = updatedUser;
    await _cacheUser(updatedUser);
    return updatedUser;
  }

  /// Меняет пароль текущего пользователя после проверки старого пароля.
  ///
  /// Контракт backend: PUT /api/users/{id}/password.
  Future<void> changePassword({
    required int userId,
    required String currentPassword,
    required String newPassword,
  }) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);

    await _request(
      method: 'PUT',
      path: '/api/users/$userId/password',
      withCsrf: true,
      body: <String, dynamic>{
        'currentPassword': currentPassword,
        'newPassword': newPassword,
      },
    );
  }

  /// Загружает аватар пользователя через multipart/form-data.
  /// Поле файла в запросе называется `file`.
  ///
  /// Контракт backend: POST /api/users/{id}/avatar.
  Future<void> uploadAvatar({
    required int userId,
    required Uint8List imageBytes,
    required String fileName,
    required String mimeType,
  }) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    const allowedMimeTypes = <String>{
      'image/jpeg',
      'image/png',
    };

    if (!allowedMimeTypes.contains(mimeType)) {
      throw const ApiException('Поддерживаются изображения JPG и PNG.');
    }
    if (imageBytes.isEmpty || imageBytes.length > 5 * 1024 * 1024) {
      throw const ApiException('Размер фотографии должен быть от 1 байта до 5 МБ.');
    }

    await _ensureCsrfToken();
    _checkEpoch(epoch);

    final normalizedBaseUrl = (await serverUrl()).replaceFirst(RegExp(r'/+$'), '');
    _checkEpoch(epoch);
    final uri = Uri.parse('$normalizedBaseUrl/api/users/$userId/avatar');
    final boundary = 'ludostep-${DateTime.now().microsecondsSinceEpoch}';
    final safeFileName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final prefix = utf8.encode(
      '--$boundary\r\n'
      'Content-Disposition: form-data; name="file"; filename="$safeFileName"\r\n'
      'Content-Type: $mimeType\r\n\r\n',
    );
    final suffix = utf8.encode('\r\n--$boundary--\r\n');

    try {
      final request = await _httpClient
          .postUrl(uri)
          .timeout(_requestTimeout);

      if (epoch != _sessionEpoch) { request.done.then<void>((_) {}, onError: (Object _, StackTrace __) {}); request.abort(); throw const ApiException('Сессия изменена.'); }
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );

      if (_cookies.isNotEmpty) {
        final cookieHeader = _cookies.entries
            .map((entry) => '${entry.key}=${entry.value}')
            .join('; ');
        request.headers.set(HttpHeaders.cookieHeader, cookieHeader);
      }

      final token = _csrfToken;
      if (token == null || token.isEmpty) {
        throw const ApiException('Отсутствует CSRF-токен. Повторите запрос.');
      }
      request.headers.set(_csrfHeaderName, token);
      request.contentLength = prefix.length + imageBytes.length + suffix.length;
      request.add(prefix);
      request.add(imageBytes);
      request.add(suffix);

      final response = await request.close().timeout(_requestTimeout);
      if (epoch != _sessionEpoch) { await response.drain<void>(); throw const ApiException('Сессия изменена.'); }
      await _storeCookies(response.headers, epoch);
      final responseBody = await utf8.decoder
          .bind(response)
          .join()
          .timeout(_requestTimeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (response.statusCode >= 500) _markUnavailable(epoch);
        throw ApiException(
          _extractErrorMessage(responseBody, response.statusCode),
          statusCode: response.statusCode,
        );
      }

      String? avatarUrl;
      if (responseBody.trim().isNotEmpty) {
        final decoded = jsonDecode(responseBody);
        if (decoded is Map<String, dynamic>) {
          final rawAvatarUrl = decoded['avatarUrl'];
          avatarUrl = rawAvatarUrl is String ? rawAvatarUrl : null;
        }
      }

      if (epoch != _sessionEpoch || currentUser?.id != userId) return;
      _currentAvatarBytes = Uint8List.fromList(imageBytes);
      _currentAvatarUserId = userId;
      _currentAvatarLoaded = true;
      final user = currentUser;
      if (user != null && user.id == userId) {
        currentUser = user.copyWith(avatarUrl: avatarUrl ?? user.avatarUrl);
        await _cacheUser(currentUser!);
        await _profileCache.saveAvatar(userId, _currentAvatarBytes);
      }
    } on ApiException {
      rethrow;
    } on SocketException {
      throw const ApiException('Не удалось подключиться к серверу для загрузки фотографии.');
    } on TimeoutException {
      throw const ApiException('Загрузка фотографии заняла слишком много времени.');
    } on HttpException {
      throw const ApiException('Ошибка сетевого соединения при загрузке фотографии.');
    } on FormatException {
      throw const ApiException('Сервер вернул некорректный ответ при загрузке фотографии.');
    }
  }

  /// Удаляет аватар на backend и очищает локальный кэш изображения.
  /// Контракт backend: DELETE /api/users/{id}/avatar.
  Future<void> resetAvatar({required int userId}) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);

    await _request(
      method: 'DELETE',
      path: '/api/users/$userId/avatar',
      withCsrf: true,
    );

    _checkEpoch(epoch);
    _currentAvatarBytes = null;
    _currentAvatarUserId = userId;
    _currentAvatarLoaded = true;

    final user = currentUser;
    if (user != null && user.id == userId) {
      currentUser = user.copyWith(clearAvatarUrl: true);
      await _cacheUser(currentUser!);
      await _profileCache.saveAvatar(userId, null);
    }
  }

  /// Получает ранее загруженный аватар из защищённого endpoint.
  /// Ответ 404 означает, что пользователь ещё не устанавливал фотографию.
  Future<Uint8List?> getAvatarBytes({required int userId}) async {
    if (currentUser?.id != userId) return null;
    final epoch = _sessionEpoch;
    Future<Uint8List?> cachedAvatar() async {
      final row = await _profileCache.read(userId);
      return epoch == _sessionEpoch && currentUser?.id == userId ? (row?['avatar'] as Uint8List?) : null;
    }
    if (connection != SessionConnection.online) return cachedAvatar();
    if (_currentAvatarUserId == userId && _currentAvatarLoaded) {
      return _currentAvatarBytes;
    }

    try {
      final normalizedBaseUrl = (await serverUrl()).replaceFirst(RegExp(r'/+$'), '');
      _checkEpoch(epoch);
      final uri = Uri.parse('$normalizedBaseUrl/api/users/$userId/avatar');
      final request = await _httpClient
          .getUrl(uri)
          .timeout(_requestTimeout);
      if (epoch != _sessionEpoch) { request.done.then<void>((_) {}, onError: (Object _, StackTrace __) {}); request.abort(); return null; }
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'image/*');

      if (_cookies.isNotEmpty) {
        final cookieHeader = _cookies.entries
            .map((entry) => '${entry.key}=${entry.value}')
            .join('; ');
        request.headers.set(HttpHeaders.cookieHeader, cookieHeader);
      }

      final response = await request.close().timeout(_requestTimeout);
      if (epoch != _sessionEpoch || currentUser?.id != userId) { await response.drain<void>(); return null; }
      await _storeCookies(response.headers, epoch);
      if (epoch != _sessionEpoch || currentUser?.id != userId) {
        await response.drain<void>();
        return null;
      }

      if (response.statusCode == HttpStatus.notFound ||
          response.statusCode == HttpStatus.noContent) {
        _currentAvatarBytes = null;
        _currentAvatarUserId = userId;
        _currentAvatarLoaded = true;
        await response.drain<void>();
        if (epoch == _sessionEpoch && currentUser?.id == userId) await _profileCache.saveAvatar(userId, null);
        return null;
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final responseBody = await utf8.decoder.bind(response).join();
        throw ApiException(
          _extractErrorMessage(responseBody, response.statusCode),
          statusCode: response.statusCode,
        );
      }

      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(_requestTimeout)) {
        builder.add(chunk);
        if (builder.length > 5 * 1024 * 1024) throw const ApiException('Фотография слишком большая.');
      }
      if (epoch != _sessionEpoch || currentUser?.id != userId) return null;
      final bytes = builder.takeBytes();
      _currentAvatarBytes = bytes.isEmpty ? null : bytes;
      _currentAvatarUserId = userId;
      _currentAvatarLoaded = true;
      if (currentUser?.id == userId) await _profileCache.saveAvatar(userId, _currentAvatarBytes);
      return _currentAvatarBytes;
    } on ApiException catch (error) {
      if (error.statusCode == 401) await _expireSession(epoch);
      if (!error.isNetworkFailure && (error.statusCode ?? 0) < 500 && error.statusCode != 401 && error.statusCode != 403) rethrow;
      return cachedAvatar();
    } on SocketException {
      _markUnavailable(epoch);
      return cachedAvatar();
    } on TimeoutException {
      _markUnavailable(epoch);
      return cachedAvatar();
    } on HttpException {
      _markUnavailable(epoch);
      return cachedAvatar();
    }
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
    final userId = currentUser?.id;
    if (userId == null) throw const ApiException('Нет пользователя.');
    _requireOnline(userId);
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

  Future<Map<String, dynamic>> getResourceSnapshot(int userId) async {
    _requireOnline(userId);
    return _request(method: 'GET', path: '/api/users/$userId/resources/snapshot');
  }

  Future<Map<String, dynamic>> getBonusInventory(int userId) async {
    _requireOnline(userId);
    return _request(method: 'GET', path: '/api/users/$userId/bonuses');
  }

  Future<Map<String, dynamic>> getRoutes(int userId) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    final result = await _request(method: 'GET', path: '/api/users/$userId/routes');
    _checkEpoch(epoch);
    return result;
  }

  Future<Map<String, dynamic>> selectRoute(int userId, int routeId) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);
    final result = await _request(method: 'PUT', withCsrf: true,
      path: '/api/users/$userId/routes/selected/$routeId');
    _checkEpoch(epoch);
    return result;
  }

  Future<Map<String, dynamic>> getAchievements(int userId) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    final result = await _request(method: 'GET', path: '/api/users/$userId/achievements');
    _checkEpoch(epoch);
    return result;
  }

  Future<Map<String, dynamic>> claimAchievement(int userId, int achievementId) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);
    final result = await _request(method: 'POST', withCsrf: true,
      path: '/api/users/$userId/achievements/$achievementId/claim');
    _checkEpoch(epoch);
    return result;
  }

  Future<Map<String, dynamic>> getWheelInfo(int userId) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    final result = await _request(
      method: 'GET',
      path: '/api/users/$userId/wheel',
    );
    _checkEpoch(epoch);
    return result;
  }

  /// Requests one server-authoritative wheel spin. The caller must persist and
  /// reuse operationId if the result is uncertain (network timeout / lost reply).
  Future<Map<String, dynamic>> spinWheel({
    required int userId,
    required String operationId,
  }) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);
    final result = await _request(
      method: 'POST',
      path: '/api/users/$userId/wheel/spin',
      withCsrf: true,
      body: <String, dynamic>{'operationId': operationId},
    );
    _checkEpoch(epoch);
    return result;
  }

  Future<Map<String, dynamic>?> getCompletedWheelSpin(int userId, String operationId) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    try {
      final result = await _request(method: 'GET',
        path: '/api/users/$userId/wheel/spin/$operationId');
      _checkEpoch(epoch);
      return result;
    } on ApiException catch (error) {
      _checkEpoch(epoch);
      if (error.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> getWheelHistory(
    int userId, {
    int limit = 20,
  }) async {
    final rows = await getWheelHistoryRows(userId, limit: limit);
    return rows.whereType<Map<String, dynamic>>().toList(growable: false);
  }

  Future<List<dynamic>> getWheelHistoryRows(int userId, {int limit = 20}) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    final rows = await _requestList(
      method: 'GET',
      path: '/api/users/$userId/wheel/history?limit=$limit',
    );
    _checkEpoch(epoch);
    return rows;
  }

  Future<Map<String, dynamic>> getProfileCosmetics(int userId) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    final result = await _request(
      method: 'GET',
      path: '/api/users/$userId/profile/cosmetics',
    );
    _checkEpoch(epoch);
    return result;
  }

  Future<Map<String, dynamic>> updateProfileCosmetics({
    required int userId,
    int? frameItemId,
    int? backgroundItemId,
    int? titleItemId,
  }) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);
    final result = await _request(
      method: 'PUT',
      path: '/api/users/$userId/profile/cosmetics',
      withCsrf: true,
      body: <String, dynamic>{
        'frameItemId': frameItemId,
        'backgroundItemId': backgroundItemId,
        'titleItemId': titleItemId,
      },
    );
    _checkEpoch(epoch);
    return result;
  }

  Future<Map<String, dynamic>> updateProfileCosmeticSlot({
    required int userId, required String slot, required int? itemId,
  }) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);
    final result = await _request(method: 'PUT',
      path: '/api/users/$userId/profile/cosmetics/selection/$slot',
      withCsrf: true, body: {'itemId': itemId});
    _checkEpoch(epoch);
    return result;
  }

  /// Loads task claims for the current week so rewards remain claimed after
  /// restarting the app or signing in on another device.
  Future<Map<String, dynamic>> getTaskRewardClaims(
    int userId, {
    required String fromDate,
  }) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    final response = await _request(
      method: 'GET',
      path: '/api/users/$userId/tasks/claims?fromDate=$fromDate',
    );
    _checkEpoch(epoch);
    return response;
  }

  /// Claims a completed task. The backend verifies synchronized steps and
  /// persists the reward and claim atomically.
  Future<Map<String, dynamic>> claimTaskReward({
    required int userId,
    required String taskCode,
    required String periodStart,
    required int dailyGoal,
  }) async {
    _requireOnline(userId);
    if (!const {
      'daily_goal',
      'walking_time',
      'short_route',
      'researcher',
      'consistency',
    }.contains(taskCode)) {
      throw const ApiException('Неизвестное задание.');
    }

    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);

    final response = await _request(
      method: 'POST',
      path: '/api/users/$userId/tasks/$taskCode/claim',
      withCsrf: true,
      body: <String, dynamic>{
        'periodStart': periodStart,
        'dailyGoal': dailyGoal,
      },
    );
    _checkEpoch(epoch);
    return response;
  }

  /// Reads the profile streak counters without triggering streak processing.
  Future<Map<String, dynamic>> getStreakSummary(int userId) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    final result = await _request(
      method: 'GET',
      path: '/api/users/$userId/streak/summary',
    );
    _checkEpoch(epoch);
    return result;
  }

  /// Stores the active daily target for the current server-side game day.
  /// The backend uses this snapshot when automatically evaluating expired tasks.
  Future<void> saveTaskDailyGoal({
    required int userId,
    required int dailyGoal,
  }) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);
    await _request(
      method: 'PUT',
      path: '/api/users/$userId/tasks/daily-goal',
      withCsrf: true,
      body: <String, dynamic>{'dailyGoal': dailyGoal},
    );
    _checkEpoch(epoch);
  }

  /// Triggers a safe, idempotent collection of all completed expired tasks.
  Future<Map<String, dynamic>> collectExpiredTaskRewards({
    required int userId,
    required int dailyGoal,
  }) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);
    final response = await _request(
      method: 'POST',
      path: '/api/users/$userId/tasks/collect-expired',
      withCsrf: true,
      body: <String, dynamic>{'dailyGoal': dailyGoal},
    );
    _checkEpoch(epoch);
    return response;
  }

  /// Returns automatically collected rewards that have not yet been shown.
  Future<Map<String, dynamic>> getPendingAutoTaskRewards(int userId) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    final response = await _request(
      method: 'GET',
      path: '/api/users/$userId/tasks/auto-collections/pending',
    );
    _checkEpoch(epoch);
    return response;
  }

  /// Marks the automatic reward summary as seen after the player dismisses it.
  Future<void> acknowledgeAutoTaskRewards(int userId) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);
    await _request(
      method: 'POST',
      path: '/api/users/$userId/tasks/auto-collections/acknowledge',
      withCsrf: true,
      body: <String, dynamic>{},
    );
    _checkEpoch(epoch);
  }

  /// Returns the unacknowledged welcome gift. Existing accounts have no row.
  Future<Map<String, dynamic>> getWelcomeGift(int userId) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    final response = await _request(
      method: 'GET',
      path: '/api/users/$userId/welcome-gift',
    );
    _checkEpoch(epoch);
    return response;
  }

  /// Acknowledges the welcome dialog only after the player dismisses it.
  Future<void> acknowledgeWelcomeGift(int userId) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);
    await _request(
      method: 'POST',
      path: '/api/users/$userId/welcome-gift/acknowledge',
      withCsrf: true,
      body: <String, dynamic>{},
    );
    _checkEpoch(epoch);
  }

  /// Processes missed calendar days and returns the server-authoritative streak state.
  Future<Map<String, dynamic>> checkStreak({
    required int userId,
    required int dailyGoal,
  }) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);

    final response = await _request(
      method: 'POST',
      path: '/api/users/$userId/streak/check',
      withCsrf: true,
      body: <String, dynamic>{'dailyGoal': dailyGoal},
    );
    _checkEpoch(epoch);
    return response;
  }

  /// Resolves a pending gap by spending the required freezes or starting over.
  Future<Map<String, dynamic>> resolveStreak({
    required int userId,
    required int dailyGoal,
    required String decision,
  }) async {
    if (!const {'restore', 'reset'}.contains(decision)) {
      throw const ApiException('Неизвестное решение для серии.');
    }
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);

    final response = await _request(
      method: 'POST',
      path: '/api/users/$userId/streak/resolve',
      withCsrf: true,
      body: <String, dynamic>{
        'dailyGoal': dailyGoal,
        'decision': decision,
      },
    );
    _checkEpoch(epoch);
    return response;
  }

  /// Acknowledges the one-time message shown after an automatic streak reset.
  Future<Map<String, dynamic>> acknowledgeStreakReset({
    required int userId,
    required int dailyGoal,
  }) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);

    final response = await _request(
      method: 'POST',
      path: '/api/users/$userId/streak/acknowledge',
      withCsrf: true,
      body: <String, dynamic>{'dailyGoal': dailyGoal},
    );
    _checkEpoch(epoch);
    return response;
  }

  Future<Map<String, dynamic>> previewBonus(int userId, int bonusId, String startDate) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    await _ensureCsrfToken();
    _checkEpoch(epoch);
    _requireOnline(userId);
    return _request(method: 'POST', path: '/api/users/$userId/bonuses/$bonusId/preview',
      withCsrf: true, body: {'startDate': startDate});
  }

  Future<Map<String, dynamic>> activateBonus(int userId, int bonusId,
      String startDate, String operationId) async {
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    try {
      await _ensureCsrfToken();
    } on ApiException catch (error) {
      // A failure of the CSRF request says nothing about a previous activation
      // with this UUID. Do not expose it as a definitive activation rejection.
      throw ApiException(error.message, isNetworkFailure: error.isNetworkFailure);
    }
    _checkEpoch(epoch);
    _requireOnline(userId);
    return _request(method: 'POST', path: '/api/users/$userId/bonuses/$bonusId/activate',
      withCsrf: true, body: {'startDate': startDate, 'operationId': operationId});
  }

  Future<void> developerAdjust(int userId, int? bonusId, int delta, String operationId) async {
    if (!developerModeEnabled) throw const ApiException('Режим разработчика отключён.');
    _requireOnline(userId);
    final epoch = _sessionEpoch;
    try {
      await _ensureCsrfToken();
    } on ApiException catch (error) {
      // A CSRF failure cannot determine the result of an earlier request.
      throw ApiException(error.message, isNetworkFailure: error.isNetworkFailure);
    }
    _checkEpoch(epoch);
    _requireOnline(userId);
    final result = await _request(method: 'POST', path: '/api/users/$userId/developer/adjust',
      withCsrf: true, body: {'bonusId': bonusId, 'delta': delta, 'operationId': operationId});
    _checkEpoch(epoch);
    if (result['ok'] != true) throw const ApiException('Не подтверждён результат операции.');
  }

  Future<void> _ensureCsrfToken() async {
    if (_csrfToken == null || _csrfToken!.isEmpty) {
      await _refreshCsrfToken();
    }
  }

  Future<void> _refreshCsrfToken() async {
    final epoch = _sessionEpoch;
    final csrfJson = await _request(
      method: 'GET',
      path: '/api/users/csrf',
    );

    _checkEpoch(epoch);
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

  Future<List<dynamic>> _requestList({
    required String method,
    required String path,
    Map<String, dynamic>? body,
    bool withCsrf = false,
  }) async {
    final epoch = _sessionEpoch;
    try {
      if (_switchingServer) throw const ApiException('Адрес сервера изменяется.');
      final normalizedBaseUrl = (await serverUrl()).replaceFirst(RegExp(r'/+$'), '');
      _checkEpoch(epoch);

      final request = await _httpClient
          .openUrl(method, Uri.parse('$normalizedBaseUrl$path'))
          .timeout(_requestTimeout);
      if (epoch != _sessionEpoch) {
        request.done.then<void>((_) {}, onError: (Object _, StackTrace __) {});
        request.abort();
        throw const ApiException('Сессия изменена.');
      }
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (body != null) {
        request.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      }
      if (_cookies.isNotEmpty) {
        request.headers.set(HttpHeaders.cookieHeader, _cookies.entries
            .map((entry) => '${entry.key}=${entry.value}').join('; '));
      }
      if (withCsrf) {
        final token = _csrfToken;
        if (token == null || token.isEmpty) {
          throw const ApiException('Отсутствует CSRF-токен. Повторите запрос.');
        }
        request.headers.set(_csrfHeaderName, token);
      }
      if (body != null) request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close().timeout(_requestTimeout);
      if (epoch != _sessionEpoch) {
        await response.drain<void>();
        throw const ApiException('Сессия изменена.');
      }
      await _storeCookies(response.headers, epoch);
      final responseBody = await utf8.decoder.bind(response).join().timeout(_requestTimeout);
      _checkEpoch(epoch);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (response.statusCode == 401 && currentUser != null && _persistSessionCookie) {
          await _expireSession(epoch);
        }
        if (response.statusCode >= 500) _markUnavailable(epoch);
        throw ApiException(
          _extractErrorMessage(responseBody, response.statusCode),
          statusCode: response.statusCode,
        );
      }
      if (responseBody.trim().isEmpty) return const [];
      final decoded = jsonDecode(responseBody);
      if (decoded is List<dynamic>) return decoded;
      throw const ApiException('Сервер вернул ответ в неизвестном формате.');
    } on ApiException {
      rethrow;
    } on SocketException {
      _markUnavailable(epoch);
      throw const ApiException(
        'Не удалось подключиться к серверу. Проверьте, что backend запущен '
        'и адрес сервера указан правильно.',
        isNetworkFailure: true,
      );
    } on TimeoutException {
      _markUnavailable(epoch);
      throw const ApiException('Сервер не ответил вовремя. Повторите запрос.', isNetworkFailure: true);
    } catch (error) {
      _markUnavailable(epoch);
      throw ApiException('Ошибка запроса: ${error.runtimeType}', isNetworkFailure: true);
    }
  }

  Future<Map<String, dynamic>> _request({
    required String method,
    required String path,
    Map<String, dynamic>? body,
    bool withCsrf = false,
  }) async {
    final epoch = _sessionEpoch;
    try {
      if (_switchingServer) throw const ApiException('Адрес сервера изменяется.');
      final normalizedBaseUrl = (await serverUrl()).replaceFirst(RegExp(r'/+$'), '');
      _checkEpoch(epoch);

      final uri = Uri.parse('$normalizedBaseUrl$path');
      final request = await _httpClient
          .openUrl(method, uri)
          .timeout(_requestTimeout);

      if (epoch != _sessionEpoch) {
        request.done.then<void>((_) {}, onError: (Object _, StackTrace __) {});
        request.abort();
        throw const ApiException('Сессия изменена.');
      }
      request.followRedirects = false;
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
      if (epoch != _sessionEpoch) { await response.drain<void>(); throw const ApiException('Сессия изменена.'); }
      await _storeCookies(response.headers, epoch);

      final responseBody = await utf8.decoder
          .bind(response)
          .join()
          .timeout(_requestTimeout);

      _checkEpoch(epoch);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (response.statusCode == 401 && currentUser != null && _persistSessionCookie) {
          await _expireSession(epoch);
        }
        if (response.statusCode >= 500) _markUnavailable(epoch);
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
      _markUnavailable(epoch);
      throw const ApiException(
        'Не удалось подключиться к серверу. Проверьте, что backend запущен '
        'и адрес сервера указан правильно.',
        isNetworkFailure: true,
      );
    } on TimeoutException {
      _markUnavailable(epoch);
      throw const ApiException(
        'Сервер слишком долго не отвечает. Попробуйте ещё раз.',
        isNetworkFailure: true,
      );
    } on HttpException {
      _markUnavailable(epoch);
      throw const ApiException(
        'Ошибка сетевого соединения с сервером.',
        isNetworkFailure: true,
      );
    } on FormatException {
      throw const ApiException(
        'Сервер вернул некорректный ответ.',
      );
    }
  }

  void _markUnavailable(int epoch) {
    if (epoch == _sessionEpoch && currentUser != null && connection == SessionConnection.online) {
      connection = SessionConnection.unavailable;
    }
  }

  Future<void> _storeCookies(HttpHeaders headers, int epoch) async {
    if (epoch != _sessionEpoch) return;
    final setCookieHeaders = headers[HttpHeaders.setCookieHeader];
    if (setCookieHeaders == null) {
      return;
    }

    for (final header in setCookieHeaders) {
      if (epoch != _sessionEpoch) return;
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
        if (name == 'JSESSIONID' && _persistSessionCookie) {
          await _writeSessionStorage(() async {
            if (epoch == _sessionEpoch && _persistSessionCookie) await _secureStorage.delete(key: _sessionCookieKey);
          });
        }
      } else {
        _cookies[name] = value;
        if (name == 'JSESSIONID' && _persistSessionCookie) {
          await _writeSessionStorage(() async {
            if (epoch == _sessionEpoch && _persistSessionCookie) {
              await _secureStorage.write(key: _sessionCookieKey, value: value);
            }
          });
        }
      }
    }
  }

  Future<void> _saveAuthenticatedSession(LudoUser user, int epoch) async {
    final sessionId = _cookies['JSESSIONID'];
    if (sessionId == null || sessionId.isEmpty) {
      throw const ApiException(
        'Сервер не сохранил сессию. Попробуйте войти ещё раз.',
      );
    }

    await _writeSessionStorage(() async {
      _checkEpoch(epoch);
      await _secureStorage.write(key: _sessionCookieKey, value: sessionId);
      _checkEpoch(epoch);
      await _profileCache.setStepOwner(user.id, DateTime.now());
      _checkEpoch(epoch);
      await _secureStorage.write(key: _userIdKey, value: user.id.toString());
    });
    _checkEpoch(epoch);
    _persistSessionCookie = true;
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
      401 => 'Неверный email/логин или пароль.',
      403 => 'Сервер отклонил запрос. Обновите приложение и повторите попытку.',
      404 => 'Запрашиваемые данные не найдены.',
      409 => 'Пользователь с такими данными уже существует.',
      400 => 'Проверьте правильность введённых данных.',
      413 => 'Фотография слишком большая. Максимальный размер — 5 МБ.',
      _ => 'Ошибка сервера ($statusCode). Попробуйте позже.',
    };
  }

  String _translateServerMessage(String message) {
    final normalized = message.toLowerCase();

    if (normalized.contains('username is already taken')) {
      return 'Этот логин уже занят. Придумайте другой.';
    }
    if (normalized.contains('username or email is already in use')) {
      return 'Такой логин или email уже заняты.';
    }
    if (normalized.contains('email is already registered') ||
        normalized.contains('email is already in use')) {
      return 'Пользователь с таким email уже зарегистрирован.';
    }
    if (normalized.contains('current password is incorrect') ||
        normalized.contains('invalid current password')) {
      return 'Текущий пароль указан неверно.';
    }
    if (normalized.contains('avatar') && normalized.contains('too large')) {
      return 'Фотография слишком большая. Максимальный размер — 5 МБ.';
    }
    if (normalized.contains('only jpeg and png') ||
        normalized.contains('valid jpeg or png')) {
      return 'Выбери корректную фотографию в формате JPG или PNG.';
    }
    if (normalized.contains('invalid email/username or password') ||
        normalized.contains('invalid email or password')) {
      return 'Неверный email/логин или пароль.';
    }
    if (normalized.contains('email must be valid')) {
      return 'Введите корректный email.';
    }
    if (normalized.contains('password must contain')) {
      return 'Пароль должен содержать от 8 до 72 символов.';
    }
    if (normalized.contains('password must not exceed 72 utf-8 bytes')) {
      return 'Пароль слишком длинный. Уменьши его длину.';
    }
    if (normalized.contains('new password must be different')) {
      return 'Новый пароль должен отличаться от текущего.';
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
  /// Effective display name. Falls back to username when display_name is empty.
  final String displayName;
  final String email;
  final String? avatarUrl;

  const LudoUser({
    required this.id,
    this.username = '',
    required this.email,
    required this.displayName,
    this.avatarUrl,
  });

  LudoUser copyWith({
    String? username,
    String? displayName,
    String? email,
    String? avatarUrl,
    bool clearAvatarUrl = false,
  }) {
    return LudoUser(
      id: id,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      avatarUrl: clearAvatarUrl ? null : avatarUrl ?? this.avatarUrl,
    );
  }

  factory LudoUser.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final id = rawId is int ? rawId : int.tryParse('$rawId');

    if (id == null) {
      throw const ApiException('Сервер не вернул идентификатор пользователя.');
    }

    final rawUsername = json['username'];
    final rawDisplayName = json['displayName'];
    final rawAvatarUrl = json['avatarUrl'];
    final username = rawUsername is String && rawUsername.trim().isNotEmpty
        ? rawUsername.trim()
        : '';
    final displayName = rawDisplayName is String && rawDisplayName.trim().isNotEmpty
        ? rawDisplayName.trim()
        : (username.isNotEmpty ? username : 'Пользователь');

    return LudoUser(
      id: id,
      username: username,
      email: json['email'] as String? ?? '',
      displayName: displayName,
      avatarUrl: rawAvatarUrl is String && rawAvatarUrl.trim().isNotEmpty
          ? rawAvatarUrl.trim()
          : null,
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

enum SessionConnection { online, offline, unavailable, expired }

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final bool isNetworkFailure;

  const ApiException(
    this.message, {
    this.statusCode,
    this.isNetworkFailure = false,
  });

  @override
  String toString() => message;
}
