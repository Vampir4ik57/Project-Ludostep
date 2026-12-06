import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The first version of the task wallet is stored locally per account.
/// It can later be replaced by a backend-backed wallet without changing the UI.
class TaskRewardWallet {
  const TaskRewardWallet({
    this.exchangePoints = 0,
    this.freezes = 0,
    this.walkMultipliers = 0,
    this.claimedIds = const <String>{},
  });

  final int exchangePoints;
  final int freezes;
  final int walkMultipliers;
  final Set<String> claimedIds;

  bool hasClaimed(String claimId) => claimedIds.contains(claimId);

  factory TaskRewardWallet.fromJson(Map<String, dynamic> json) {
    final rawClaimed = json['claimedIds'];
    final claimed = rawClaimed is List
        ? rawClaimed.whereType<String>().toSet()
        : <String>{};

    return TaskRewardWallet(
      exchangePoints: _readNonNegativeInt(json['exchangePoints']),
      freezes: _readNonNegativeInt(json['freezes']),
      walkMultipliers: _readNonNegativeInt(json['walkMultipliers']),
      claimedIds: claimed,
    );
  }

  Map<String, Object?> toJson() => {
        'exchangePoints': exchangePoints,
        'freezes': freezes,
        'walkMultipliers': walkMultipliers,
        'claimedIds': claimedIds.toList()..sort(),
      };

  static int _readNonNegativeInt(dynamic value) {
    if (value is int && value >= 0) return value;
    if (value is num && value >= 0) return value.toInt();
    return 0;
  }
}

class TaskRewardsStore {
  TaskRewardsStore._();

  static final TaskRewardsStore instance = TaskRewardsStore._();
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  Future<void> _writeQueue = Future<void>.value();

  String _keyForUser(int userId) => 'ludostep.task_rewards.v1.$userId';

  Future<TaskRewardWallet> load(int userId) async {
    final raw = await _storage.read(key: _keyForUser(userId));
    if (raw == null || raw.isEmpty) return const TaskRewardWallet();

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return TaskRewardWallet.fromJson(decoded);
      }
    } catch (_) {
      // A damaged local wallet must not prevent the tasks screen from opening.
    }

    return const TaskRewardWallet();
  }

  Future<TaskRewardWallet> claim({
    required int userId,
    required String claimId,
    int exchangePoints = 0,
    int freezes = 0,
    int walkMultipliers = 0,
  }) {
    if (exchangePoints < 0 || freezes < 0 || walkMultipliers < 0) {
      return Future<TaskRewardWallet>.error(
        ArgumentError('Награда не может быть отрицательной'),
      );
    }

    final completer = Completer<TaskRewardWallet>();
    _writeQueue = _writeQueue.then((_) async {
      try {
        final current = await load(userId);
        if (current.hasClaimed(claimId)) {
          completer.complete(current);
          return;
        }

        final updated = TaskRewardWallet(
          exchangePoints: current.exchangePoints + exchangePoints,
          freezes: current.freezes + freezes,
          walkMultipliers: current.walkMultipliers + walkMultipliers,
          claimedIds: {...current.claimedIds, claimId},
        );

        await _storage.write(
          key: _keyForUser(userId),
          value: jsonEncode(updated.toJson()),
        );
        completer.complete(updated);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });

    return completer.future;
  }
}
