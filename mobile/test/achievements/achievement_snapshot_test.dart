import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/achievements/models/achievement_snapshot.dart';

Map<String, dynamic> fixture() {
  final entries = <Map<String, dynamic>>[];
  for (final category in AchievementSnapshot.categories) {
    for (var i = 0; i < 3; i++) {
      entries.add({'id': entries.length + 1, 'code': '${category}_$i',
        'name': 'Медаль', 'category': category,
        'tier': category == 'MAIN_QUESTS' ? 'GOLD' : ['BRONZE','SILVER','GOLD'][i],
        'targetValue': i + 1, 'currentValue': 2,
        'rewardAmount': category == 'MAIN_QUESTS' ? 1000 : [100,500,1000][i],
        'status': ['CLAIMED','AVAILABLE','LOCKED'][i]});
    }
  }
  return {'longestStreak': 2, 'dailyTasks': {'dailyGoal': 2, 'walkingTime': 0, 'shortRoute': 0},
    'progress': {for (final k in AchievementSnapshot.progressKeys) k: 2},
    'claimedCount': 5, 'totalCount': 15, 'achievements': entries};
}
void main() {
  test('reads all categories and server claim states', () {
    final snapshot = AchievementSnapshot.fromJson(fixture());
    expect(snapshot.claimedCount, 5);
    expect(snapshot.entries.length, 15);
    final steps = snapshot.category('STEPS');
    expect(steps[0].claimed, isTrue);
    expect(steps[1].available, isTrue);
    expect(steps[2].available, isFalse);
    expect(steps[0].asset, 'assets/achievements/steps_bronze.png');
  });
  test('all three main route medals use gold and 1000 resources', () {
    final routes = AchievementSnapshot.fromJson(fixture()).category('MAIN_QUESTS');
    expect(routes.map((a) => a.asset), everyElement('assets/achievements/main_route_gold.png'));
    expect(routes.map((a) => a.reward), everyElement(1000));
  });
  test('rejects duplicate IDs', () {
    final raw = fixture();
    final entries = raw['achievements'] as List<Map<String, dynamic>>;
    entries[1]['id'] = entries[0]['id'];
    expect(() => AchievementSnapshot.fromJson(raw), throwsFormatException);
  });
  test('rejects incorrect claimed count', () {
    final raw = fixture()..['claimedCount'] = 6;
    expect(() => AchievementSnapshot.fromJson(raw), throwsFormatException);
  });
}
