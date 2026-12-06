import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/core/database/local_database.dart';
import 'package:mobile/core/database/local_profile_cache.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

const _user = 101;
const _other = 102;
const _profile = <String, dynamic>{'id': _user, 'displayName': 'Offline A', 'email': 'a@example.test'};
const _parameters = <String, dynamic>{'heightCm': 170, 'weightKg': 65,
  'birthDate': '2000-01-01', 'gender': 'Мужской'};
const _storage = FlutterSecureStorage();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late LocalProfileCache cache;
  late String path, prefix;
  late HttpServer server;
  late ApiClient client;
  late List<ApiClient> clients;
  late bool network;
  late int protectedStatus, requests;

  ApiClient newClient() {
    final c = ApiClient.forTesting(baseUrl: 'http://127.0.0.1:${server.port}',
      storagePrefix: prefix, checkConnectivity: () async => [
        network ? ConnectivityResult.wifi : ConnectivityResult.none,
      ], profileCache: cache);
    clients.add(c);
    return c;
  }

  Future<void> seedOwner({int userId = _user, bool withCookie = true}) async {
    await _storage.write(key: '$prefix.user_id', value: '$userId');
    if (withCookie) await _storage.write(key: '$prefix.jsessionid', value: 'authenticated');
  }

  Future<void> seedProfile({int userId = _user}) => cache.saveCompleteProfile(userId,
    {..._profile, 'id': userId}, _parameters);

  setUp(() async {
    final unique = DateTime.now().microsecondsSinceEpoch;
    path = '${await getDatabasesPath()}/ludostep-offline-session-test-$unique.db';
    prefix = 'ludostep.test.offline.$unique';
    db = await openDatabase(path, password: 'isolated-offline-session-test-key',
      singleInstance: false, version: 4,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) => LocalDatabase.createSchema(db));
    cache = LocalProfileCache(openDatabase: () async => db);
    network = false;
    protectedStatus = 200;
    requests = 0;
    clients = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests++;
      final response = request.response;
      response.headers.contentType = ContentType.json;
      final path = request.uri.path;
      if (path == '/api/users/csrf') {
        response.cookies.add(Cookie('JSESSIONID', 'anonymous'));
        response.write(jsonEncode({'token': 'csrf', 'headerName': 'X-CSRF-TOKEN'}));
      } else if (path == '/api/users/login' && request.method == 'POST') {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        if (![_profile['email'], 'b@example.test'].contains(body['email']) || body['password'] != 'correct' ||
            request.headers.value('X-CSRF-TOKEN') != 'csrf') {
          response.statusCode = 401;
        } else {
          protectedStatus = 200;
          response.cookies.add(Cookie('JSESSIONID', 'renewed'));
          response.write(jsonEncode(body['email'] == 'b@example.test'
              ? {..._profile, 'id': _other, 'email': 'b@example.test'} : _profile));
        }
      } else if (path == '/api/users/$_user' || path == '/api/users/$_user/parameters') {
        final authenticated = request.cookies.any((c) => c.name == 'JSESSIONID' &&
          (c.value == 'authenticated' || c.value == 'renewed'));
        response.statusCode = authenticated ? protectedStatus : 401;
        if (response.statusCode == 200) {
          response.write(jsonEncode(path.endsWith('/parameters') ? _parameters : _profile));
        }
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });
    client = newClient();
  });

  tearDown(() async {
    for (final c in clients) { c.closeForTesting(); }
    await server.close(force: true);
    await _storage.delete(key: '$prefix.user_id');
    await _storage.delete(key: '$prefix.jsessionid');
    await db.close();
    await deleteDatabase(path);
  });

  testWidgets('cold offline start uses complete profile and avatar without HTTP', (_) async {
    await seedOwner(); await seedProfile();
    await cache.saveAvatar(_user, Uint8List.fromList([1, 2, 3]));
    final restored = await client.restoreSession();
    expect(restored?.user.id, _user);
    expect(restored?.profileCompleted, isTrue);
    expect(client.connection, SessionConnection.offline);
    expect((await client.getParameters(userId: _user)).heightCm, 170);
    expect(await client.getAvatarBytes(userId: _user), [1, 2, 3]);
    expect(await client.getAvatarBytes(userId: _other), isNull);
    await expectLater(client.getParameters(userId: _other), throwsA(isA<ApiException>()));
    expect(await client.verifyOnline(_user), isFalse);
    await expectLater(client.updateAccount(userId: _user, displayName: 'new', email: 'new@example.test'), throwsA(isA<ApiException>()));
    expect(requests, 0);
  });

  testWidgets('placeholder alone cannot authorize an offline start', (_) async {
    await seedOwner(); await LocalDatabase.ensureUser(db, _user);
    await expectLater(client.restoreSession(), throwsA(isA<ApiException>()));
    expect(client.currentUser, isNull);
    expect(requests, 0);
  });

  testWidgets('complete profile with no active owner cannot start a session', (_) async {
    await seedProfile();
    expect(await client.restoreSession(), isNull);
    expect(requests, 0);
  });

  testWidgets('online session populates the cache; a new client can restore offline', (_) async {
    await seedOwner(); network = true;
    expect((await client.restoreSession())?.user.id, _user);
    expect(client.connection, SessionConnection.online);
    expect((await cache.read(_user))?['profile_completed'], 1);
    expect(requests, 2);
    network = false;
    final restarted = newClient();
    expect((await restarted.restoreSession())?.user.id, _user);
    expect(restarted.connection, SessionConnection.offline);
    expect(requests, 2);
  });

  testWidgets('backend failure preserves session and reconnect verifies owner', (_) async {
    await seedOwner(); await seedProfile(); network = true; protectedStatus = 503;
    expect((await client.restoreSession())?.user.id, _user);
    expect(client.connection, SessionConnection.unavailable);
    expect(await _storage.read(key: '$prefix.jsessionid'), 'authenticated');
    protectedStatus = 200;
    expect(await client.recoverConnection(_user), isTrue);
    expect(client.connection, SessionConnection.online);
  });

  testWidgets('expired session keeps owner; wrong password does not delete profile or cookie owner', (_) async {
    await seedOwner(); await seedProfile(); network = true; protectedStatus = 401;
    expect((await client.restoreSession())?.user.id, _user);
    expect(client.connection, SessionConnection.expired);
    expect(await _storage.read(key: '$prefix.user_id'), '$_user');
    expect(await _storage.read(key: '$prefix.jsessionid'), isNull);
    final originalPeriod = (await db.query('local_step_tracking_sessions')).single;
    expect(originalPeriod['ended_at'], isNull);
    await expectLater(client.reauthenticate(userId: _user, password: 'wrong'), throwsA(isA<ApiException>()));
    expect(client.currentUser?.id, _user);
    expect(client.connection, SessionConnection.expired);
    expect(await _storage.read(key: '$prefix.user_id'), '$_user');
    expect(await _storage.read(key: '$prefix.jsessionid'), isNull);
    expect((await cache.read(_user))?['profile_completed'], 1);
    final restarted = newClient(); network = false;
    expect((await restarted.restoreSession())?.user.id, _user);
    expect(restarted.connection, SessionConnection.expired);
    network = true;
    await client.reauthenticate(userId: _user, password: 'correct');
    expect(client.connection, SessionConnection.online);
    expect(await _storage.read(key: '$prefix.jsessionid'), 'renewed');
    expect(await db.query('local_step_tracking_sessions'), [originalPeriod]);
  });

  testWidgets('explicit offline logout revokes access without deleting local profile', (_) async {
    await seedOwner(); await seedProfile();
    await client.restoreSession();
    await expectLater(client.logout(), throwsA(isA<ApiException>()));
    expect(client.currentUser, isNull);
    expect(await _storage.read(key: '$prefix.user_id'), isNull);
    expect(await _storage.read(key: '$prefix.jsessionid'), isNull);
    expect((await cache.read(_user))?['profile_completed'], 1);
    expect(await newClient().restoreSession(), isNull);
    expect((await db.query('local_step_tracking_sessions')).single['ended_at'], isNotNull);
  });

  testWidgets('404 invalidates local access but leaves existing encrypted rows intact', (_) async {
    await seedOwner(); await seedProfile(); network = true; protectedStatus = 404;
    expect(await client.restoreSession(), isNull);
    expect(await _storage.read(key: '$prefix.user_id'), isNull);
    expect(await _storage.read(key: '$prefix.jsessionid'), isNull);
    expect((await cache.read(_user))?['profile_completed'], 1);
  });
  testWidgets('a second successful login closes the first ownership period', (_) async {
    network = true;
    await client.login(identifier: 'a@example.test', password: 'correct');
    final first = (await db.query('local_step_tracking_sessions')).single;
    expect(first['user_id'], _user);
    expect(first['ended_at'], isNull);
    await client.login(identifier: 'b@example.test', password: 'correct');
    final periods = await db.query('local_step_tracking_sessions', orderBy: 'id');
    expect(periods.length, 2);
    expect(periods.first['id'], first['id']);
    expect(periods.first['ended_at'], isNotNull);
    expect(periods.last['user_id'], _other);
    expect(periods.last['ended_at'], isNull);
    expect(periods.first['ended_at'] as int, lessThanOrEqualTo(periods.last['started_at'] as int));
    expect(await _storage.read(key: '$prefix.user_id'), '$_other');
  });

}
