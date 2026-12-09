import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// Debug builds work out of the box. A shared developer APK can opt in explicitly.
const developerModeEnabled = kDebugMode ||
    bool.fromEnvironment('LUDOSTEP_DEV_MODE', defaultValue: false);

/// One persisted origin, read independently by UI and WorkManager isolates.
/// The build-time URL remains the fallback; no cached address crosses isolates.
class ServerConfig {
  static const defaultUrl = String.fromEnvironment('LUDOSTEP_API_URL',
      defaultValue: 'http://10.0.2.2:8080');
  static const _storage = FlutterSecureStorage();
  static const _key = 'ludostep.server.url';

  static String normalize(String value) {
    final input = value.trim();
    final uri = Uri.tryParse(input.contains('://') ? input : 'http://$input');
    if (uri == null || !['http', 'https'].contains(uri.scheme) ||
        !uri.hasAuthority || uri.host.isEmpty || uri.userInfo.isNotEmpty ||
        uri.hasQuery || uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.port < 1 || uri.port > 65535 || RegExp(r'\s').hasMatch(input)) {
      throw const FormatException('Введите адрес HTTP(S) и порт без пути.');
    }
    return Uri(scheme: uri.scheme, host: uri.host,
      port: uri.hasPort ? uri.port : null).toString();
  }

  static Future<String> read() async =>
      normalize(await _storage.read(key: _key) ?? defaultUrl);

  // Call through ApiClient.changeServer so an old cookie is never sent to a
  // different origin. Background clients verify the captured origin as well.
  static Future<void> save(String value) => _storage.write(key: _key, value: normalize(value));

  /// Unauthenticated probe. Never forwards existing cookies or follows redirects.
  static Future<Duration> probe(String value) async {
    final url = normalize(value);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    const timeout = Duration(seconds: 8);
    final watch = Stopwatch()..start();
    try {
      final request = await client.getUrl(Uri.parse('$url/api/users/csrf')).timeout(timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(timeout);
      if (response.statusCode != 200) {
        await response.drain<void>().timeout(timeout);
        throw StateError('Backend вернул HTTP ${response.statusCode}.');
      }
      final decoded = jsonDecode(await utf8.decoder.bind(response).join().timeout(timeout));
      if (decoded is! Map || decoded['token'] is! String || decoded['headerName'] is! String) {
        throw StateError('Ответ не соответствует API LudoStep.');
      }
      return watch.elapsed;
    } finally {
      client.close(force: true);
    }
  }
}
