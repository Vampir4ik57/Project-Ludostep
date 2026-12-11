class Achievement {
  Achievement.fromJson(Map<String, dynamic> json)
      : id = json['id'] as int,
        code = json['code'] as String,
        name = json['name'] as String,
        category = json['category'] as String,
        tier = json['tier'] as String,
        target = json['targetValue'] as int,
        current = json['currentValue'] as int,
        reward = json['rewardAmount'] as int,
        status = json['status'] as String {
    if (id <= 0 || target <= 0 || current < 0 || reward <= 0 ||
        !['LOCKED', 'AVAILABLE', 'CLAIMED'].contains(status) ||
        !['BRONZE', 'SILVER', 'GOLD'].contains(tier) ||
        !AchievementSnapshot.categories.contains(category)) {
      throw const FormatException('Invalid achievement');
    }
  }
  final int id, target, current, reward;
  final String code, name, category, tier, status;
  bool get claimed => status == 'CLAIMED';
  bool get available => status == 'AVAILABLE';
  String get asset {
    final prefix = switch (category) {
      'STEPS' => 'steps', 'STREAK' => 'streak', 'TASKS' => 'tasks',
      'WHEEL_SPINS' => 'wheel', _ => 'main_route',
    };
    return 'assets/achievements/${prefix}_${tier.toLowerCase()}.png';
  }
}

class AchievementSnapshot {
  static const categories = ['STEPS', 'STREAK', 'TASKS', 'WHEEL_SPINS', 'MAIN_QUESTS'];
  static const progressKeys = ['steps', 'streak', 'tasks', 'wheelSpins', 'mainQuests'];
  AchievementSnapshot.fromJson(Map<String, dynamic> json)
      : longestStreak = json['longestStreak'] as int,
        dailyTasks = Map<String, int>.unmodifiable(Map<String, int>.from(json['dailyTasks'] as Map)),
        progress = Map<String, int>.unmodifiable(Map<String, int>.from(json['progress'] as Map)),
        entries = List<Achievement>.unmodifiable((json['achievements'] as List)
            .map((e) => Achievement.fromJson(Map<String, dynamic>.from(e as Map)))) {
    if (longestStreak < 0 || entries.length != 15 ||
        entries.map((e) => e.id).toSet().length != entries.length ||
        entries.map((e) => e.code).toSet().length != entries.length ||
        categories.any((c) => entries.where((e) => e.category == c).length != 3) ||
        progressKeys.any((k) => (progress[k] ?? -1) < 0) ||
        ['dailyGoal', 'walkingTime', 'shortRoute'].any((k) => (dailyTasks[k] ?? -1) < 0) ||
        json['totalCount'] != entries.length || json['claimedCount'] != claimedCount) {
      throw const FormatException('Invalid achievement snapshot');
    }
  }
  final int longestStreak;
  final Map<String, int> dailyTasks, progress;
  final List<Achievement> entries;
  int get claimedCount => entries.where((e) => e.claimed).length;
  List<Achievement> category(String key) => entries.where((e) => e.category == key).toList()
    ..sort((a,b) => a.target.compareTo(b.target));
}
