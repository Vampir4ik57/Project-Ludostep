import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/tasks/services/task_rewards_store.dart';

void main() {
  test('scheduled modifier survives wallet JSON round-trip', () {
    final modifier = ScheduledWalkModifier(
      itemId: 'lightning_3d',
      multiplier: 2,
      durationDays: 3,
      startDate: DateTime(2026, 12, 6),
      assignedAt: DateTime.utc(2026, 12, 5, 21),
    );
    final wallet = TaskRewardWallet(
      exchangePoints: 43,
      freezes: 2,
      walkMultipliers: 1,
      claimedIds: const {'walking_time:2026-12-05'},
      modifierItems: const {'lightning_3d': 2},
      scheduledModifiers: [modifier],
    );

    final restored = TaskRewardWallet.fromJson(
      jsonDecode(jsonEncode(wallet.toJson())) as Map<String, dynamic>,
    );

    expect(restored.exchangePoints, 43);
    expect(restored.freezes, 2);
    expect(restored.itemCount('clover_1d'), 1);
    expect(restored.itemCount('lightning_3d'), 2);
    expect(restored.scheduledModifiers, hasLength(1));
    expect(restored.scheduledModifiers.single.multiplier, 2);
    expect(restored.scheduledModifiers.single.durationDays, 3);
    expect(restored.scheduledModifiers.single.startDate, DateTime(2026, 12, 6));
    expect(restored.scheduledModifiers.single.endDate, DateTime(2026, 12, 8));
  });

  test('old wallet data remains readable without inventory fields', () {
    final restored = TaskRewardWallet.fromJson({
      'exchangePoints': 13,
      'freezes': 1,
      'walkMultipliers': 2,
      'claimedIds': ['old-claim'],
    });

    expect(restored.itemCount('clover_1d'), 2);
    expect(restored.itemCount('lightning_3d'), 0);
    expect(restored.scheduledModifiers, isEmpty);
  });
}
