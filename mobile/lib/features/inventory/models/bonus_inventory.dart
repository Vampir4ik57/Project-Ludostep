import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

String bonusDateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

DateTime parseBonusDate(Object? value) {
  if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    throw const FormatException('Invalid bonus date');
  }
  final date = DateTime.parse('${value}T00:00:00Z');
  if (bonusDateKey(date) != value) throw const FormatException('Invalid bonus date');
  return date;
}

class OwnedBonus {
  OwnedBonus.fromJson(Map<String, dynamic> json)
      : bonus = Map<String, dynamic>.unmodifiable(json['bonus'] as Map<String, dynamic>),
        quantity = json['quantity'] as int {
    if (id <= 0 || quantity < 0 || code.isEmpty || durationDays < 1 || durationDays > 3 ||
        ![100, 150, 200].contains(effectHundredths) || bonus['rarity'] is! String ||
        bonus['bonusType'] is! String) {
      throw const FormatException('Invalid bonus');
    }
  }
  final Map<String, dynamic> bonus;
  final int quantity;
  int get id => bonus['id'] as int;
  String get code => bonus['code'] as String;
  int get durationDays => bonus['durationDays'] as int;
  int get effectHundredths => bonus['effectHundredths'] as int;
  Map<String, dynamic> toJson() => {'bonus': bonus, 'quantity': quantity};
}

class BonusActivation {
  BonusActivation.fromJson(Map<String, dynamic> json)
      : data = Map<String, dynamic>.unmodifiable(json),
        startDate = parseBonusDate(json['startDate']),
        endDate = parseBonusDate(json['endDate']) {
    if (id <= 0 || bonusId <= 0 || operationId.isEmpty || endDate.isBefore(startDate) || durationDays > 3 ||
        ![150, 200].contains(json['multiplierHundredths'])) {
      throw const FormatException('Invalid activation');
    }
  }
  final Map<String, dynamic> data;
  final DateTime startDate, endDate;
  int get id => data['id'] as int;
  int get bonusId => data['bonusId'] as int;
  String get operationId => data['operationId'] as String;
  double get multiplier => (data['multiplierHundredths'] as int) / 100;
  int get durationDays => endDate.difference(startDate).inDays + 1;
  bool overlaps(DateTime start, DateTime end) => !end.isBefore(startDate) && !start.isAfter(endDate);
}

class BonusInventory {
  BonusInventory.fromJson(Map<String, dynamic> json)
      : serverDate = parseBonusDate(json['serverDate']),
        gameZone = json['gameZone'] as String,
        bonuses = List<OwnedBonus>.unmodifiable((json['bonuses'] as List).map((e) => OwnedBonus.fromJson(e as Map<String, dynamic>))),
        activations = List<BonusActivation>.unmodifiable((json['activations'] as List).map((e) => BonusActivation.fromJson(e as Map<String, dynamic>))) {
    if (bonuses.map((b) => b.id).toSet().length != bonuses.length ||
        bonuses.map((b) => b.code).toSet().length != bonuses.length ||
        activations.map((a) => a.id).toSet().length != activations.length) {
      throw const FormatException('Duplicate inventory entry');
    }
  }
  final DateTime serverDate;
  final String gameZone;
  final List<OwnedBonus> bonuses;
  final List<BonusActivation> activations;
  OwnedBonus? byCode(String code) {
    for (final bonus in bonuses) {
      if (bonus.code == code) return bonus;
    }
    return null;
  }
  int count(String code) => byCode(code)?.quantity ?? 0;
  int get freezes => count('STREAK_FREEZE');
  int get multipliers => bonuses.where((b) => b.code.startsWith('MULTIPLIER_')).fold(0, (n, b) => n + b.quantity);
  DateTime today({DateTime? now}) {
    final instant = now ?? DateTime.now();
    if (gameZone == 'UTC' || gameZone == 'Z') {
      final utc = instant.toUtc();
      return DateTime.utc(utc.year, utc.month, utc.day);
    }
    try {
      // Do not reinitialize the timezone database if the notification service
      // has already initialized it and configured its local location.
      tz.Location location;
      try { location = tz.getLocation(gameZone); }
      catch (_) { tz_data.initializeTimeZones(); location = tz.getLocation(gameZone); }
      final date = tz.TZDateTime.from(instant, location);
      return DateTime.utc(date.year, date.month, date.day);
    } catch (_) {
      // Unknown zone: use the last authoritative server date, not device local time.
      return serverDate;
    }
  }
  List<BonusActivation> current(DateTime today) => activations.where((a) => !a.endDate.isBefore(today)).toList()
      ..sort((a,b) => a.startDate.compareTo(b.startDate));
  Map<String, dynamic> toJson() => {'serverDate': bonusDateKey(serverDate), 'gameZone': gameZone,
    'bonuses': bonuses.map((b) => b.toJson()).toList(), 'activations': activations.map((a) => a.data).toList()};
}
