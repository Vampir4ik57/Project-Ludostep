import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/step_tracking/models/daily_steps.dart';
import 'package:mobile/features/step_tracking/services/step_sync_service.dart';
import 'package:mobile/features/step_tracking/services/step_sync_transport.dart';

void main() {
  late HttpServer server;
  late StepSyncTransport transport;
  late List<Map<String, dynamic>> requests;
  late bool owner;
  late bool rotateCookie;
  late bool rejectFirstPut;
  late bool malformed;
  late bool wrongOwner;
  late bool unauthorized;
  late int puts;
  final day = DailySteps(userId: 7, date: '2026-12-04', count: 8500,
    updatedAt: DateTime.utc(2026, 12, 4), source: 'health_connect');

  setUp(() async {
    requests = []; owner = true; rotateCookie = false;
    rejectFirstPut = false; malformed = false; puts = 0;
    wrongOwner = false; unauthorized = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      requests.add({'method': request.method, 'path': request.uri.path,
        'cookie': request.headers.value(HttpHeaders.cookieHeader),
        'csrf': request.headers.value('X-CSRF-TOKEN'), 'body': body});
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path == '/api/users/7') {
        if (unauthorized) {
          request.response.statusCode = 401;
          request.response.write('{}');
        } else {
          request.response.write(jsonEncode({'id': wrongOwner ? 8 : 7}));
        }
      } else if (request.uri.path == '/api/users/7/resources/snapshot') {
        request.response.write(jsonEncode({'balance': 100, 'earnTotal': 120,
          'spentTotal': 20, 'stepsPerResource': 100, 'version': 3, 'days': []}));
      } else if (request.method == 'GET') {
        if (rotateCookie) request.response.cookies.add(Cookie('JSESSIONID', 'new-anonymous'));
        request.response.write(jsonEncode({'token': 'csrf-value', 'headerName': 'X-CSRF-TOKEN'}));
      } else {
        puts++;
        if (rejectFirstPut && puts == 1) {
          request.response.statusCode = 403;
          request.response.write('{}');
        } else {
          request.response.write(jsonEncode({'stepDate': day.date,
            'stepCount': malformed ? '8500' : 9000}));
        }
      }
      await request.response.close();
    });
    transport = StepSyncTransport(session: const StepSyncSession(7, 'session-7'),
      ownsSession: (_) async => owner, baseUrl: 'http://127.0.0.1:${server.port}');
  });
  tearDown(() async { transport.close(); await server.close(force: true); });

  test('real HTTP request follows Spring endpoint, cookie and CSRF contract', () async {
    final result = await transport.send(day);
    expect(result.date, day.date); expect(result.count, 9000);
    expect(requests.length, 3);
    expect(requests.first['path'], '/api/users/7');
    expect(requests[1]['path'], '/api/users/csrf');
    expect(requests.last['path'], '/api/users/7/daily-steps/2026-12-04');
    expect(requests.last['method'], 'PUT');
    expect(requests.map((r) => r['cookie']), everyElement('JSESSIONID=session-7'));
    expect(requests.last['csrf'], 'csrf-value');
    expect(jsonDecode(requests.last['body'] as String), {'stepCount': 8500});
  });
  test('background transport uses the origin captured with the session', () async {
    transport.close();
    transport = StepSyncTransport(session: StepSyncSession(7, 'session-7',
        baseUrl: 'http://127.0.0.1:${server.port}'), ownsSession: (_) async => owner);
    expect((await transport.send(day)).count, 9000);
    expect(requests.last['path'], '/api/users/7/daily-steps/2026-12-04');
    owner = false;
    await expectLater(transport.send(day), throwsA(isA<StepSyncException>()));
    expect(puts, 1);
  });
  test('owner and CSRF are checked once for a batch of daily totals', () async {
    await transport.send(day);
    await transport.send(day);
    expect(requests.map((r) => r['method']), ['GET', 'GET', 'PUT', 'PUT']);
    expect(puts, 2);
  });
  test('403 refreshes CSRF once and repeats the same absolute total', () async {
    rejectFirstPut = true;
    expect((await transport.send(day)).count, 9000);
    expect(requests.map((r) => r['method']), ['GET', 'GET', 'PUT', 'GET', 'PUT']);
    expect(requests[2]['body'], requests[4]['body']);
  });
  test('expired session cookie is never used for a PUT', () async {
    rotateCookie = true;
    await expectLater(transport.send(day), throwsA(isA<StepSyncException>()));
    expect(requests.length, 2); expect(puts, 0);
  });
  test('wrong session owner is rejected before sending any totals', () async {
    wrongOwner = true;
    await expectLater(transport.send(day), throwsA(isA<StepSyncException>()));
    expect(requests.length, 1); expect(puts, 0);
  });
  test('expired session is rejected before CSRF or PUT', () async {
    unauthorized = true;
    await expectLater(transport.send(day), throwsA(isA<StepSyncException>()));
    expect(requests.length, 1); expect(puts, 0);
  });
  test('malformed response is rejected', () async {
    malformed = true;
    await expectLater(transport.send(day), throwsA(isA<StepSyncException>()));
  });
  test('session change prevents any request', () async {
    owner = false;
    await expectLater(transport.send(day), throwsA(isA<StepSyncException>()));
    expect(requests, isEmpty);
  });
  test('balance snapshot reuses the authenticated transport without a CSRF GET', () async {
    final result = await transport.resourceSnapshot();
    expect(result.balance, 100);
    expect(result.version, 3);
    expect(requests.map((r) => r['path']), ['/api/users/7', '/api/users/7/resources/snapshot']);
    expect(requests.map((r) => r['cookie']), everyElement('JSESSIONID=session-7'));
  });
  test('a different account cannot be sent with this cookie', () async {
    final other = DailySteps(userId: 8, date: day.date, count: day.count,
      updatedAt: day.updatedAt, source: day.source);
    await expectLater(transport.send(other), throwsA(isA<StepSyncException>()));
    expect(requests, isEmpty);
  });
}
