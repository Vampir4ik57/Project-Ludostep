import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/network/server_config.dart';
import '../models/daily_steps.dart';
import '../../resources/models/resource_snapshot.dart';
import 'step_sync_service.dart';

/// Read-only snapshot of the existing authenticated session. Background work
/// must not restore/clear/rotate the interactive client's cookie storage.
class StepSyncSession {
  const StepSyncSession(this.userId, this.cookie, {this.baseUrl});
  final String? baseUrl;
  final int userId;
  final String cookie;
  static const _storage = FlutterSecureStorage();
  static const _userKey = 'ludostep.session.user_id';
  static const _cookieKey = 'ludostep.session.jsessionid';

  static Future<StepSyncSession?> read(int userId) async {
    final url = await ServerConfig.read();
    final owner = await _storage.read(key: _userKey);
    final cookie = await _storage.read(key: _cookieKey);
    if (userId <= 0 || owner != '$userId' || cookie == null || cookie.isEmpty ||
        !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(cookie)) return null;
    final session = StepSyncSession(userId, cookie, baseUrl: url);
    return await session.isCurrent(userId) ? session : null;
  }

  Future<bool> isCurrent(int id) async => id == userId &&
      await _storage.read(key: _userKey) == '$userId' &&
      await _storage.read(key: _cookieKey) == cookie &&
      (baseUrl == null || await ServerConfig.read() == baseUrl);
}

/// Dedicated transport used by both isolates. Same backend URL and existing
/// JSESSIONID/CSRF contract; no cookie writes and no redirects.
class StepSyncTransport {
  StepSyncTransport({required this.session, required this.ownsSession,
    String? baseUrl}) : _baseUrl = baseUrl ?? session.baseUrl ?? ServerConfig.defaultUrl;

  final StepSyncSession session;
  final Future<bool> Function(int) ownsSession;
  final String _baseUrl;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  static const _timeout = Duration(seconds: 15);
  bool _verified = false;
  String? _csrf;
  String _csrfHeader = 'X-CSRF-TOKEN';

  Future<Map<String, dynamic>> _request(String method, String path,
      {Map<String, dynamic>? body}) async {
    if (!await ownsSession(session.userId)) throw const StepSyncException();
    final request = await _client.openUrl(method,
        Uri.parse('${_baseUrl.replaceFirst(RegExp(r'/+$'), '')}$path')).timeout(_timeout);
    // Recheck after opening the connection, before writing credentials/body.
    if (!await ownsSession(session.userId)) {
      // Observe the aborted request to avoid an unhandled Future error.
      request.done.then<void>((_) {}, onError: (Object _, StackTrace __) {});
      request.abort();
      throw const StepSyncException();
    }
    request.followRedirects = false;
    request.headers.set(HttpHeaders.cookieHeader, 'JSESSIONID=${session.cookie}');
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.headers.set(_csrfHeader, _csrf!);
      request.write(jsonEncode(body));
    }
    final response = await request.close().timeout(_timeout);
    final text = await utf8.decoder.bind(response).join().timeout(_timeout);
    // An expired session may receive a new anonymous JSESSIONID on CSRF GET.
    // Never use it or overwrite the interactive session.
    for (final cookie in response.cookies) {
      if (cookie.name == 'JSESSIONID' && cookie.value != session.cookie) {
        throw const StepSyncException(statusCode: 401);
      }
    }
    final code = response.statusCode;
    if (code != 200) {
      throw StepSyncException(statusCode: code, stopBatch: code != 400 && code != 409 && code != 422);
    }
    final json = jsonDecode(text);
    if (json is! Map<String, dynamic>) throw const StepSyncException();
    return json;
  }

  Future<void> _verifyOwner() async {
    // The existing login flow writes the cookie and user id as separate keys.
    // Validate the pair on the server before transmitting any step totals.
    final json = await _request('GET', '/api/users/${session.userId}');
    if (json['id'] != session.userId) {
      throw const StepSyncException(statusCode: 403);
    }
    _verified = true;
  }

  Future<void> _refreshCsrf() async {
    final json = await _request('GET', '/api/users/csrf');
    final token = json['token'];
    final header = json['headerName'];
    if (token is! String || token.isEmpty || header is! String ||
        !RegExp(r'^X-[A-Za-z0-9-]+$', caseSensitive: false).hasMatch(header)) {
      throw const StepSyncException();
    }
    _csrf = token;
    _csrfHeader = header;
  }

  Future<StepSyncAck> send(DailySteps day) async {
    if (day.userId != session.userId || day.count < 0 || day.count > 2147483647 ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day.date)) {
      throw const StepSyncException(stopBatch: false);
    }
    if (!_verified) await _verifyOwner();
    if (_csrf == null) await _refreshCsrf();
    Future<Map<String, dynamic>> put() => _request('PUT',
        '/api/users/${day.userId}/daily-steps/${day.date}',
        body: {'stepCount': day.count});
    Map<String, dynamic> json;
    try {
      json = await put();
    } on StepSyncException catch (error) {
      if (error.statusCode != 403) rethrow;
      // Retry CSRF once; a genuinely forbidden/expired session still fails.
      await _refreshCsrf();
      json = await put();
    }
    final date = json['stepDate'];
    final count = json['stepCount'];
    if (date is! String || count is! int) {
      throw const StepSyncException(stopBatch: false);
    }
    return StepSyncAck(date, count);
  }

  Future<ResourceSnapshot> resourceSnapshot() async {
    if (!_verified) await _verifyOwner();
    final json = await _request('GET', '/api/users/${session.userId}/resources/snapshot');
    if (!await ownsSession(session.userId)) throw const StepSyncException();
    return ResourceSnapshot.fromJson(json);
  }

  void close() => _client.close(force: true);
}
