import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/tasks/services/task_rewards_store.dart';

void main() {
  test('task reward wallet survives JSON round-trip', () {
    const wallet = TaskRewardWallet(
      exchangePoints: 43,
      freezes: 2,
      walkMultipliers: 1,
      claimedIds: {'daily_goal:2026-12-06', 'researcher:2026-12-01'},
    );

    final restored = TaskRewardWallet.fromJson(wallet.toJson());

    expect(restored.exchangePoints, 43);
    expect(restored.freezes, 2);
    expect(restored.walkMultipliers, 1);
    expect(restored.claimedIds, wallet.claimedIds);
  });

  test('invalid wallet values fall back to zero', () {
    final restored = TaskRewardWallet.fromJson({
      'exchangePoints': -5,
      'freezes': 'not-a-number',
      'walkMultipliers': null,
      'claimedIds': ['valid-id', 42],
    });

    expect(restored.exchangePoints, 0);
    expect(restored.freezes, 0);
    expect(restored.walkMultipliers, 0);
    expect(restored.claimedIds, {'valid-id'});
  });
}
