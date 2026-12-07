import '../../step_tracking/models/daily_steps.dart';

class ResourceDay {
  const ResourceDay({required this.stepDate, required this.stepCount,
    this.exchangeRate, this.multiplierHundredths, this.creditedResource});

  final String stepDate;
  final int stepCount;
  final int? exchangeRate;
  final int? multiplierHundredths;
  final int? creditedResource;

  factory ResourceDay.fromJson(Map<String, dynamic> json) {
    final date = json['stepDate'];
    final count = json['stepCount'];
    final rate = json['exchangeRate'];
    final factor = json['multiplierHundredths'];
    final credited = json['creditedResource'];
    if (date is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
        count is! int || count < 0 || count > 2147483647 ||
        (rate == null ? factor != null || credited != null :
          rate is! int || rate <= 0 || ![100, 150, 200].contains(factor) ||
          factor is! int || credited is! int || credited < 0)) {
      throw const FormatException('Invalid resource day');
    }
    return ResourceDay(stepDate: date, stepCount: count,
      exchangeRate: rate as int?, multiplierHundredths: factor as int?,
      creditedResource: credited as int?);
  }

  Map<String, dynamic> toJson() => {
    'stepDate': stepDate, 'stepCount': stepCount, 'exchangeRate': exchangeRate,
    'multiplierHundredths': multiplierHundredths, 'creditedResource': creditedResource,
  };
}

/// The balance and per-day credits MUST come from the same server snapshot.
/// Local step acknowledgement alone does not say which credits this balance includes.
class ResourceSnapshot {
  const ResourceSnapshot({required this.balance, required this.earnTotal,
    required this.spentTotal, required this.stepsPerResource,
    required this.version, required this.days, this.multipliers = const {}});

  final int balance;
  final int earnTotal;
  final int spentTotal;
  final int stepsPerResource;
  final int version;
  final Map<String, ResourceDay> days;
  final Map<String, int> multipliers;

  factory ResourceSnapshot.fromJson(Map<String, dynamic> json) {
    int readInt(String key, {int minimum = 0}) {
      final value = json[key];
      if (value is! int || value < minimum) {
        throw FormatException('Invalid resource snapshot: $key');
      }
      return value;
    }
    final data = json['days'];
    if (data is! List) throw const FormatException('Invalid resource days');
    final days = <String, ResourceDay>{};
    for (final raw in data) {
      if (raw is! Map<String, dynamic>) throw const FormatException('Invalid resource day');
      final day = ResourceDay.fromJson(raw);
      if (days.containsKey(day.stepDate)) throw const FormatException('Duplicate resource day');
      days[day.stepDate] = day;
    }
    final multipliers = <String, int>{};
    final schedules = json['multipliers'] ?? const [];
    if (schedules is! List) throw const FormatException('Invalid multipliers');
    for (final raw in schedules) {
      if (raw is! Map<String, dynamic>) throw const FormatException('Invalid multiplier');
      final date = raw['stepDate'];
      final factor = raw['multiplierHundredths'];
      if (date is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
          factor is! int || ![150, 200].contains(factor) || multipliers.containsKey(date)) {
        throw const FormatException('Invalid multiplier');
      }
      multipliers[date] = factor;
    }
    return ResourceSnapshot(balance: readInt('balance'), earnTotal: readInt('earnTotal'),
      spentTotal: readInt('spentTotal'), stepsPerResource: readInt('stepsPerResource', minimum: 1),
      version: readInt('version'), days: Map<String, ResourceDay>.unmodifiable(days),
      multipliers: Map<String, int>.unmodifiable(multipliers));
  }

  Map<String, dynamic> toJson() => {
    'balance': balance, 'earnTotal': earnTotal, 'spentTotal': spentTotal,
    'stepsPerResource': stepsPerResource, 'version': version,
    'days': days.values.map((day) => day.toJson()).toList(),
    'multipliers': multipliers.entries.map((entry) => {
      'stepDate': entry.key, 'multiplierHundredths': entry.value,
    }).toList(),
  };

  // Exact integer arithmetic, with one rounding per calendar day.
  static int calculate(int steps, int rate, {int multiplierHundredths = 100}) {
    if (steps < 0 || rate <= 0 || multiplierHundredths <= 0) {
      throw ArgumentError('Invalid resource calculation');
    }
    return ((BigInt.from(steps) * BigInt.from(multiplierHundredths)) ~/
        (BigInt.from(rate) * BigInt.from(100))).toInt();
  }

  int pendingFor(DailySteps local) {
    final server = days[local.date];
    // Existing server steps from before stage 1 have no accrual. If already
    // acknowledged, do not promise a historical backfill which was not requested.
    if (server != null && server.exchangeRate == null &&
        local.syncStatus == StepSyncStatus.synced && local.count <= server.stepCount) {
      return 0;
    }
    final expected = calculate(local.count, server?.exchangeRate ?? stepsPerResource,
      multiplierHundredths: server?.multiplierHundredths ?? multipliers[local.date] ?? 100);
    final difference = expected - (server?.creditedResource ?? 0);
    return difference > 0 ? difference : 0;
  }

  int displayBalance(Iterable<DailySteps> localDays) =>
      localDays.fold<int>(balance, (sum, day) => sum + pendingFor(day));
}
