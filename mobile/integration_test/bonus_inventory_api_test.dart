import 'dart:convert';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile/core/database/local_database.dart';
import 'package:mobile/core/database/local_profile_cache.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/features/developer/developer_adjustments.dart';
import 'package:mobile/features/inventory/repositories/bonus_cache.dart';
import 'package:mobile/features/inventory/services/bonus_inventory_service.dart';
import 'package:mobile/features/resources/repositories/resource_cache.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import '../test/fixtures/bonus_fixtures.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const user = 101;
  const storage = FlutterSecureStorage();
  const profile = <String, dynamic>{'id': user, 'displayName': 'Bonus test', 'email': 'bonus@example.test'};
  const parameters = <String, dynamic>{'heightCm': 170, 'weightKg': 65, 'birthDate': '2000-01-01', 'gender': 'Мужской'};
  late Database db;
  late String path, prefix;
  late HttpServer server;
  late ApiClient api;
  late BonusInventoryService service;
  late DeveloperAdjustments developer;
  late List<Map<String, dynamic>> devRequests;
  late Set<String> devOperations;
  late int devBalance;
  late BonusCache cache;
  late ResourceCache resources;
  late bool network, loseResponse, reject;
  late int quantity, posts, previews;
  late List<String> postedIds;
  Map<String, dynamic>? activation;

  Future<void> prepare() async {
    final unique = DateTime.now().microsecondsSinceEpoch;
    path = '${await getDatabasesPath()}/ludostep-bonus-api-$unique.db';
    prefix = 'ludostep.test.bonus.$unique';
    print('[integration] opening isolated SQLCipher database');
    db = await openDatabase(path, password: 'isolated-bonus-api-key', version: 6,
      singleInstance: false, onConfigure: (db) async {
        print('[integration] SQLCipher onConfigure');
        await db.execute('PRAGMA foreign_keys = ON');
        print('[integration] SQLCipher onConfigure complete');
      }, onCreate: (db, _) async {
        print('[integration] SQLCipher create schema');
        await LocalDatabase.createSchema(db, version: 6);
        print('[integration] SQLCipher create schema complete');
      });
    print('[integration] SQLCipher open complete');
    final profileCache = LocalProfileCache(openDatabase: () async => db);
    print('[integration] saving profile');
    await profileCache.saveCompleteProfile(user, profile, parameters);
    print('[integration] profile saved; writing secure storage');
    await storage.write(key: '$prefix.user_id', value: '$user');
    await storage.write(key: '$prefix.jsessionid', value: 'authenticated');
    print('[integration] secure storage written');
    network = true; loseResponse = false; reject = false;
    quantity = 2; posts = 0; previews = 0; activation = null; postedIds = [];
    devRequests = []; devOperations = {}; devBalance = 0;
    cache = BonusCache(openDatabase: () async => db);
    resources = ResourceCache(openDatabase: () async => db);
    print('[integration] binding loopback HTTP server');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    Map<String, dynamic> snapshot() => snapshotFixture(version: activation == null ? 1 : 2,
      balance: activation == null ? 10 : 15, multipliers: activation == null ? [] : [
        {'stepDate': activation!['startDate'], 'multiplierHundredths': 150},
      ]);
    server.listen((request) async {
      final response = request.response;
      print('[integration] HTTP ${request.method} ${request.uri.path}');
      try {
        response.headers.contentType = ContentType.json;
        final authenticated = request.cookies.any((c) => c.name == 'JSESSIONID' && c.value == 'authenticated');
        if (!authenticated) { response.statusCode = 401; await response.close(); return; }
        final uri = request.uri.path;
        Object? data;
        if (uri == '/api/users/$user') {
          data = profile;
        } else if (uri == '/api/users/$user/parameters') {
          data = parameters;
        } else if (uri == '/api/users/csrf') {
          data = {'token': 'csrf', 'headerName': 'X-CSRF-TOKEN'};
        } else if (uri == '/api/users/$user/resources/snapshot') {
          data = snapshot();
        } else if (uri == '/api/users/$user/bonuses') {
          data = inventoryFixture(quantity: quantity, activations: [if (activation != null) activation!]);
        } else if (uri == '/api/users/$user/developer/adjust') {
          final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>;
          if (request.method != 'POST' || request.headers.value('X-CSRF-TOKEN') != 'csrf') {
            response.statusCode = 403;
          } else {
            devRequests.add(body);
            if (reject) {
              response.statusCode = 409;
            } else {
              if (devOperations.add(body['operationId'] as String)) {
                final delta = body['delta'] as int;
                if (body['bonusId'] == null) { devBalance += delta; }
                else { quantity += delta; }
              }
              if (loseResponse) { loseResponse = false; response.statusCode = 503; }
              else { data = {'ok': true}; }
            }
          }
        } else if (uri == '/api/users/$user/bonuses/1/preview' || uri == '/api/users/$user/bonuses/1/activate') {
          final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          if (request.method != 'POST' || request.headers.value('X-CSRF-TOKEN') != 'csrf') {
            response.statusCode = 403;
          } else if (uri.endsWith('/preview')) {
            previews++;
            data = {'startDate': body['startDate'], 'endDate': body['startDate'], 'quantity': quantity,
              'overlaps': false, 'canActivate': quantity > 0, 'reason': null, 'serverDate': '2026-12-30', 'gameZone': 'UTC'};
          } else {
            posts++;
            final id = body['operationId'] as String;
            postedIds.add(id);
            if (reject) {
              response.statusCode = 409;
            } else {
              if (activation == null) {
                activation = activationFixture(start: body['startDate'] as String, end: body['startDate'] as String, operationId: id);
                quantity--;
              } else if (activation!['operationId'] != id) {
                response.statusCode = 409;
              }
              if (loseResponse) { loseResponse = false; response.statusCode = 503; }
              if (response.statusCode == 200) data = {'activation': activation, 'remainingQuantity': quantity, 'resourceSnapshot': snapshot()};
            }
          }
        } else {
          response.statusCode = 404;
        }
        if (data != null) response.write(jsonEncode(data));
        await response.close();
        print('[integration] HTTP response ${response.statusCode} ${request.uri.path}');
      } catch (error, stack) {
        print('[integration] HTTP handler failed: $error\n$stack');
        try {
          response.statusCode = 500;
          await response.close();
        } catch (_) { /* The client may already have disconnected. */ }
      }
    });
    api = ApiClient.forTesting(baseUrl: 'http://127.0.0.1:${server.port}', storagePrefix: prefix,
      checkConnectivity: () async => [network ? ConnectivityResult.wifi : ConnectivityResult.none], profileCache: profileCache);
    service = BonusInventoryService(api: api, cache: cache, resources: resources);
    developer = DeveloperAdjustments(api: api, openDatabase: () async => db, resources: resources);
  }
  Future<void> cleanup() async {
    api.closeForTesting();
    await server.close(force: true);
    await storage.delete(key: '$prefix.user_id'); await storage.delete(key: '$prefix.jsessionid');
    print('[integration] closing SQLCipher');
    await db.close();
    print('[integration] deleting isolated database');
    await deleteDatabase(path);
    print('[integration] isolated database deleted');
  }

  // Run plugin and socket I/O while the live integration-test body is active.
  // Keep the original assertions; report which phase stalled instead of hanging.
  void deviceTest(String description, Future<void> Function() body) {
    testWidgets(description, (tester) async {
      await tester.runAsync(() async {
        Future<void> phase(String label, Future<void> Function() action,
            Duration limit) async {
          print('[integration] $description: $label');
          await action().timeout(limit, onTimeout: () {
            throw StateError('$description: $label timed out after ${limit.inSeconds}s');
          });
          print('[integration] $description: $label complete');
        }
        await phase('setup', prepare, const Duration(seconds: 45));
        try {
          await phase('restore session', () async {
            final restored = await api.restoreSession();
            expect(restored?.user.id, user);
            expect(api.connection, SessionConnection.online);
          }, const Duration(seconds: 45));
          await phase('test body', body, const Duration(seconds: 90));
        } finally {
          await phase('cleanup', cleanup, const Duration(seconds: 30));
        }
      });
    });
  }

  deviceTest('real REST contract: preview and activation use CSRF and authoritative response', () async {
    expect((await service.refresh(user)).multipliers, 2);
    final preview = await service.preview(user, 1, '2026-12-30');
    expect(preview['canActivate'], isTrue);
    expect(previews, 1);
    await service.activate(user, 1, '2026-12-30');
    expect(posts, 1);
    expect((await cache.read(user))?.multipliers, 1);
    expect(await resources.displayBalance(user), 15);
    expect(await cache.pending(user), isNull);
  });

  deviceTest('offline activation is rejected without creating any pending request', () async {
    await service.refresh(user);
    network = false;
    await expectLater(service.activate(user, 1, '2026-12-30'), throwsA(isA<ApiException>()));
    expect(posts, 0);
    expect(await cache.pending(user), isNull);
    expect((await cache.read(user))?.multipliers, 2);
  });

  deviceTest('uncertain response is retried using the original UUID, not a second bonus', () async {
    loseResponse = true;
    await expectLater(service.activate(user, 1, '2026-12-30'), throwsA(isA<ApiException>()));
    expect(quantity, 1);
    final pending = await cache.pending(user);
    expect(pending, isNotNull);
    await expectLater(service.activate(user, 1, '2026-12-31'), throwsA(isA<ApiException>()));
    expect(posts, 1);
    await service.retry(user);
    final operationId = pending!.operationId;
    expect(postedIds, [operationId, operationId]);
    expect(quantity, 1);
    expect(await cache.pending(user), isNull);
    expect(await resources.displayBalance(user), 15);
  });

  deviceTest('refresh reconciles a committed operation from history without another POST', () async {
    loseResponse = true;
    await expectLater(service.activate(user, 1, '2026-12-30'), throwsA(isA<ApiException>()));
    final fresh = await service.refresh(user);
    expect(fresh.activations, hasLength(1));
    expect(await cache.pending(user), isNull);
    expect(await resources.displayBalance(user), 15);
    expect(posts, 1);
  });

  deviceTest('definite conflict does not decrement local stock or keep a retry UUID', () async {
    await service.refresh(user);
    reject = true;
    await expectLater(service.activate(user, 1, '2026-12-30'), throwsA(isA<ApiException>()));
    expect(await cache.pending(user), isNull);
    expect((await cache.read(user))?.multipliers, 2);
    expect(quantity, 2);
    expect(await resources.displayBalance(user), 10);
  });

  deviceTest('service refuses other account before any bonus POST', () async {
    await expectLater(service.activate(102, 1, '2026-12-30'), throwsA(isA<ApiException>()));
    expect(posts, 0);
    expect(await cache.pending(102), isNull);
  });

  deviceTest('DEV adjustment uses CSRF and preserves the same UUID after a lost response', () async {
    loseResponse = true;
    await expectLater(developer.adjust(user, null, 50), throwsA(isA<ApiException>()));
    final pending = await developer.pending(user);
    expect(pending, isNotNull);
    expect(devBalance, 50);
    await expectLater(developer.adjust(user, 1, 1), throwsStateError);
    expect(devRequests, hasLength(1));
    await developer.retry(user);
    final operationId = pending!.operationId;
    expect(devRequests.map((r) => r['operationId']), [operationId, operationId]);
    expect(devBalance, 50);
    expect(await developer.pending(user), isNull);
    await developer.adjust(user, null, -20);
    expect(devBalance, 30);
    await developer.adjust(user, 1, 3);
    await developer.adjust(user, 1, -1);
    expect(quantity, 4);
    expect(await developer.pending(user), isNull);
    expect(await resources.needsRefresh(user), isTrue);
  });

  deviceTest('DEV adjustment rejects offline, wrong owner and definite conflict', () async {
    await expectLater(developer.adjust(102, null, 1), throwsA(isA<ApiException>()));
    network = false;
    await expectLater(developer.adjust(user, null, 1), throwsA(isA<ApiException>()));
    expect(devRequests, isEmpty);
    expect(await developer.pending(user), isNull);
    network = true;
    reject = true;
    await expectLater(developer.adjust(user, null, -1), throwsA(isA<ApiException>()));
    expect(devRequests, hasLength(1));
    expect(await developer.pending(user), isNull);
    expect(devBalance, 0);
  });

}
