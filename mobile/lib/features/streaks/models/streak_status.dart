class StreakStatus {
  const StreakStatus({
    required this.status,
    required this.currentStreak,
    required this.longestStreak,
    required this.missedDays,
    required this.requiredFreezes,
    required this.availableFreezes,
    required this.previousStreak,
    required this.preservedStreakAfterToday,
    required this.serverDate,
    required this.gameZone,
  });

  final String status;
  final int currentStreak;
  final int longestStreak;
  final int missedDays;
  final int requiredFreezes;
  final int availableFreezes;
  final int previousStreak;
  final int preservedStreakAfterToday;
  final String serverDate;
  final String gameZone;

  bool get requiresRestoreChoice => status == 'RESTORE_REQUIRED';
  bool get requiresResetNotice => status == 'RESET_NOTICE';

  factory StreakStatus.fromJson(Map<String, dynamic> json) {
    int readInt(String key) {
      final value = json[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      throw FormatException('Invalid streak field: $key');
    }

    final status = json['status'];
    final serverDate = json['serverDate'];
    final gameZone = json['gameZone'];
    if (status is! String ||
        !const {'ACTIVE', 'RESTORE_REQUIRED', 'RESET_NOTICE'}.contains(status) ||
        serverDate is! String ||
        gameZone is! String) {
      throw const FormatException('Invalid streak response');
    }

    return StreakStatus(
      status: status,
      currentStreak: readInt('currentStreak'),
      longestStreak: readInt('longestStreak'),
      missedDays: readInt('missedDays'),
      requiredFreezes: readInt('requiredFreezes'),
      availableFreezes: readInt('availableFreezes'),
      previousStreak: readInt('previousStreak'),
      preservedStreakAfterToday: readInt('preservedStreakAfterToday'),
      serverDate: serverDate,
      gameZone: gameZone,
    );
  }
}
