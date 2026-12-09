import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/network/server_config.dart';

void main() {
  test('server origin accepts IP, DNS, HTTP(S), and a trailing slash', () {
    expect(ServerConfig.normalize(' 192.168.1.101:8080 '), 'http://192.168.1.101:8080');
    expect(ServerConfig.normalize('http://127.0.0.1:8080/'), 'http://127.0.0.1:8080');
    expect(ServerConfig.normalize('https://dev.example.test/'), 'https://dev.example.test');
  });
  test('server origin rejects credentials, arbitrary paths and invalid ports', () {
    for (final input in ['ftp://localhost:8080', 'http://user:pass@localhost:8080',
        'http://localhost:8080/api', 'http://localhost:0', 'http://localhost:65536',
        'http://localhost?x=1', 'http://localhost#x', 'http://host name', '']) {
      expect(() => ServerConfig.normalize(input), throwsFormatException, reason: input);
    }
  });
  test('probe uses the public CSRF endpoint without credentials', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final paths = <String>[];
    final cookies = <String?>[];
    server.listen((request) async {
      paths.add(request.uri.path);
      cookies.add(request.headers.value(HttpHeaders.cookieHeader));
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'token': 'test', 'headerName': 'X-CSRF-TOKEN'}));
      await request.response.close();
    });
    try {
      expect(await ServerConfig.probe('http://127.0.0.1:${server.port}'), isA<Duration>());
      expect(paths, ['/api/users/csrf']);
      expect(cookies, [null]);
    } finally { await server.close(force: true); }
  });
  test('probe does not follow a redirect or accept a foreign response', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var calls = 0;
    var redirect = true;
    server.listen((request) async {
      calls++;
      if (redirect) {
        request.response.statusCode = 302;
        request.response.headers.set(HttpHeaders.locationHeader, '/other');
      } else {
        request.response.headers.contentType = ContentType.json;
        request.response.write('{}');
      }
      await request.response.close();
    });
    try {
      final url = 'http://127.0.0.1:${server.port}';
      await expectLater(ServerConfig.probe(url), throwsStateError);
      expect(calls, 1);
      redirect = false;
      await expectLater(ServerConfig.probe(url), throwsStateError);
      expect(calls, 2);
    } finally { await server.close(force: true); }
  });
}
