import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The first version of the task wallet is stored locally per account.
/// Claimed task rewards and scheduled modifiers share one record so assigning
/// a modifier and consuming its item happen in a single secure-storage write.
class TaskRewardWallet {
  const TaskRewardWallet({
    this.exchangePoints = 0,
    this.freezes = 0,
    this.walkMultipliers = 0,
    this.claimedIds = const <String>{},
    this.modifierItems = const <String, int>{},
    this.scheduledModifiers = const <ScheduledWalkModifier>[],
  });

  final int exchangePoints;
  final int freezes;

  /// Legacy reward counter. New inventory treats it as a 1-day ×1.5 clover.
  final int walkMultipliers;
  final Set<String> claimedIds;

  /// Additional item counters keyed by inventory SKU.
  /// Example: `lightning_2d` or `clover_3d`.
  final Map<String, int> modifierItems;
  final List<ScheduledWalkModifier> scheduledModifiers;

  bool hasClaimed(String claimId) => claimedIds.contains(claimId);

  int itemCount(String itemId) {
    if (itemId == 'clover_1d') return walkMultipliers;
    return modifierItems[itemId] ?? 0;
  }

  factory TaskRewardWallet.fromJson(Map<String, dynamic> json) {
    final rawClaimed = json['claimedIds'];
    final claimed = rawClaimed is List
        ? rawClaimed.whereType<String>().toSet()
        : <String>{};

    final items = <String, int>{};
    final rawItems = json['modifierItems'];
    if (rawItems is Map) {
      for (final entry in rawItems.entries) {
        final value = _readNonNegativeInt(entry.value);
        if (entry.key is String && value > 0) {
          items[entry.key as String] = value;
        }
      }
    }

    final schedules = <ScheduledWalkModifier>[];
    final rawSchedules = json['scheduledModifiers'];
    if (rawSchedules is List) {
      for (final raw in rawSchedules) {
        if (raw is Map) {
          try {
            schedules.add(
              ScheduledWalkModifier.fromJson(
                Map<String, dynamic>.from(raw),
              ),
            );
          } catch (_) {
            // Ignore malformed schedule entries while keeping the wallet usable.
          }
        }
      }
    }

    return TaskRewardWallet(
      exchangePoints: _readNonNegativeInt(json['exchangePoints']),
      freezes: _readNonNegativeInt(json['freezes']),
      walkMultipliers: _readNonNegativeInt(json['walkMultipliers']),
      claimedIds: claimed,
      modifierItems: items,
      scheduledModifiers: schedules,
    );
  }

  Map<String, Object?> toJson() => {
        'exchangePoints': exchangePoints,
        'freezes': freezes,
        'walkMultipliers': walkMultipliers,
        'claimedIds': claimedIds.toList()..sort(),
        'modifierItems': modifierItems,
        'scheduledModifiers': scheduledModifiers
            .map((modifier) => modifier.toJson())
            .toList(),
      };

  static int _readNonNegativeInt(dynamic value) {
    if (value is int && value >= 0) return value;
    if (value is num && value >= 0) return value.toInt();
    return 0;
  }
}

class ScheduledWalkModifier {
  const ScheduledWalkModifier({
    required this.itemId,
    required this.multiplier,
    required this.durationDays,
    required this.startDate,
    required this.assignedAt,
  });

  final String itemId;
  final double multiplier;
  final int durationDays;
  final DateTime startDate;
  final DateTime assignedAt;

  DateTime get endDate => startDate.add(Duration(days: durationDays - 1));

  factory ScheduledWalkModifier.fromJson(Map<String, dynamic> json) {
    final itemId = json['itemId'];
    final multiplier = json['multiplier'];
    final durationDays = json['durationDays'];
    final startDate = json['startDate'];
    final assignedAt = json['assignedAt'];
    if (itemId is! String ||
        multiplier is! num ||
        multiplier <= 1 ||
        durationDays is! int ||
        durationDays < 1 ||
        startDate is! String ||
        assignedAt is! String) {
      throw const FormatException('Invalid scheduled modifier');
    }
    return ScheduledWalkModifier(
      itemId: itemId,
      multiplier: multiplier.toDouble(),
      durationDays: durationDays,
      startDate: _dateOnly(DateTime.parse(startDate)),
      assignedAt: DateTime.parse(assignedAt),
    );
  }

  Map<String, Object?> toJson() => {
        'itemId': itemId,
        'multiplier': multiplier,
        'durationDays': durationDays,
        'startDate': _dateKey(startDate),
        'assignedAt': assignedAt.toUtc().toIso8601String(),
      };
}

DateTime _dateOnly(DateTime value) => DateTime(value.year, value.month, value.day);

String _dateKey(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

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

    return _enqueue(() async {
      final current = await load(userId);
      if (current.hasClaimed(claimId)) return current;

      final updated = TaskRewardWallet(
        exchangePoints: current.exchangePoints + exchangePoints,
        freezes: current.freezes + freezes,
        walkMultipliers: current.walkMultipliers + walkMultipliers,
        claimedIds: {...current.claimedIds, claimId},
        modifierItems: current.modifierItems,
        scheduledModifiers: current.scheduledModifiers,
      );
      await _save(userId, updated);
      return updated;
    });
  }

  /// Grants a specific inventory item. This is used by future rewards too.
  Future<TaskRewardWallet> grantModifierItem({
    required int userId,
    required String itemId,
    int amount = 1,
  }) {
    if (itemId.trim().isEmpty || amount <= 0) {
      return Future<TaskRewardWallet>.error(
        ArgumentError('Некорректный предмет или количество'),
      );
    }
    return _enqueue(() async {
      final current = await load(userId);
      final items = {...current.modifierItems};
      items[itemId] = (items[itemId] ?? 0) + amount;
      final updated = TaskRewardWallet(
        exchangePoints: current.exchangePoints,
        freezes: current.freezes,
        walkMultipliers: current.walkMultipliers,
        claimedIds: current.claimedIds,
        modifierItems: items,
        scheduledModifiers: current.scheduledModifiers,
      );
      await _save(userId, updated);
      return updated;
    });
  }

  /// Atomically checks availability, prevents date overlap, consumes one item,
  /// and stores its schedule in the same wallet record.
  Future<TaskRewardWallet> assignModifier({
    required int userId,
    required String itemId,
    required double multiplier,
    required int durationDays,
    required DateTime startDate,
  }) {
    return _enqueue(() async {
      final current = await load(userId);
      if (current.itemCount(itemId) <= 0) {
        throw StateError('Предмет закончился');
      }
      if (multiplier <= 1 || durationDays < 1) {
        throw ArgumentError('Некорректные параметры модификатора');
      }

      final start = _dateOnly(startDate);
      final today = _dateOnly(DateTime.now());
      final lastSelectable = today.add(const Duration(days: 1));
      if (start.isBefore(today) || start.isAfter(lastSelectable)) {
        throw StateError('Можно выбрать только сегодня или завтра');
      }

      final schedule = ScheduledWalkModifier(
        itemId: itemId,
        multiplier: multiplier,
        durationDays: durationDays,
        startDate: start,
        assignedAt: DateTime.now(),
      );
      final overlaps = current.scheduledModifiers.any((existing) {
        return !schedule.endDate.isBefore(existing.startDate) &&
            !schedule.startDate.isAfter(existing.endDate);
      });
      if (overlaps) throw StateError('Этот период уже занят');

      final nextItems = {...current.modifierItems};
      var nextWalkMultipliers = current.walkMultipliers;
      if (itemId == 'clover_1d') {
        nextWalkMultipliers--;
      } else {
        nextItems[itemId] = (nextItems[itemId] ?? 0) - 1;
        if (nextItems[itemId] == 0) nextItems.remove(itemId);
      }

      final updated = TaskRewardWallet(
        exchangePoints: current.exchangePoints,
        freezes: current.freezes,
        walkMultipliers: nextWalkMultipliers,
        claimedIds: current.claimedIds,
        modifierItems: nextItems,
        scheduledModifiers: [...current.scheduledModifiers, schedule]
          ..sort((a, b) => a.startDate.compareTo(b.startDate)),
      );
      await _save(userId, updated);
      return updated;
    });
  }

  Future<void> _save(int userId, TaskRewardWallet wallet) async {
    await _storage.write(
      key: _keyForUser(userId),
      value: jsonEncode(wallet.toJson()),
    );
  }

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    final completer = Completer<T>();
    _writeQueue = _writeQueue.then((_) async {
      try {
        completer.complete(await operation());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }
}
