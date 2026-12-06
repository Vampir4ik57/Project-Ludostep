import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite_sqlcipher/sqflite.dart';

import 'local_database.dart';
import '../../features/step_tracking/repositories/step_attribution_repository.dart';

class LocalProfileCache {
  LocalProfileCache({Future<Database> Function()? openDatabase})
      : _openDatabase = openDatabase ?? (() => LocalDatabase.instance.database);

  final Future<Database> Function() _openDatabase;
  static final instance = LocalProfileCache();
  static const table = 'local_user_profile';

  Future<void> setStepOwner(int? userId, DateTime at) =>
      StepAttributionRepository(openDatabase: _openDatabase).setOwner(userId, at);

  Future<Map<String, Object?>?> read(int userId) async {
    final db = await _openDatabase();
    final rows = await db.query(table, where: 'user_id = ?', whereArgs: [userId]);
    return rows.isEmpty ? null : rows.single;
  }

  Future<void> update(int userId, Map<String, Object?> values) async {
    final db = await _openDatabase();
    await db.transaction((txn) async {
      await LocalDatabase.ensureUser(txn, userId);
      await txn.update(table, {...values, 'updated_at': DateTime.now().toUtc().toIso8601String()},
          where: 'user_id = ?', whereArgs: [userId]);
    });
  }

  Future<void> saveProfile(int id, Map<String, dynamic> profile) =>
      update(id, {'profile_json': jsonEncode(profile)});

  static bool isComplete(Map<String, dynamic> parameters) =>
      parameters['heightCm'] != null && parameters['weightKg'] != null &&
      parameters['birthDate'] != null && parameters['gender'] is String &&
      (parameters['gender'] as String).trim().isNotEmpty;

  Future<void> saveParameters(int id, Map<String, dynamic> parameters) => update(id, {
    'parameters_json': jsonEncode(parameters),
    'profile_completed': isComplete(parameters) ? 1 : 0,
  });

  Future<void> saveCompleteProfile(int id, Map<String, dynamic> profile,
      Map<String, dynamic> parameters, {bool clearAvatar = false}) => update(id, {
    'profile_json': jsonEncode(profile),
    'parameters_json': jsonEncode(parameters),
    'profile_completed': isComplete(parameters) ? 1 : 0,
    if (clearAvatar) 'avatar': null,
  });

  Future<void> saveAvatar(int id, Uint8List? bytes) => update(id, {'avatar': bytes});
}
