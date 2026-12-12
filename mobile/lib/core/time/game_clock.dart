import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:timezone/data/latest_all.dart' as timezone_data;
import 'package:timezone/timezone.dart' as tz;

/// The calendar used for all game-day boundaries.
///
/// Device-local time is deliberately not used to decide which game day owns
/// a step. The server sends its configured IANA zone in the bonus inventory;
/// the last known value is cached for offline and background collection.
class GameClock {
  GameClock._();

  static const String defaultTimeZone = 'Europe/Moscow';
  static const String _storageKey = 'ludostep.game.time_zone';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static bool _timeZonesReady = false;
  static String _timeZoneName = defaultTimeZone;
  static tz.Location? _location;
  static Future<void>? _initialization;

  static String get timeZoneName {
    _ensureTimeZones();
    return _timeZoneName;
  }

  /// Loads the last server-provided zone. Safe to call more than once and in
  /// a WorkManager isolate. Until a cached value is available, Moscow is used.
  static Future<void> initialize() {
    _ensureTimeZones();
    return _initialization ??= _loadCachedTimeZone();
  }

  static Future<void> _loadCachedTimeZone() async {
    try {
      final saved = await _storage.read(key: _storageKey);
      if (saved != null && saved.trim().isNotEmpty) {
        _setInMemory(saved.trim());
      }
    } catch (_) {
      // Secure storage may be temporarily unavailable in a background isolate.
      // The deterministic default remains available.
    }
  }

  /// Applies the authoritative zone received from the backend and persists it
  /// for offline operation and background step collection.
  static Future<void> configureFromServer(String value) async {
    await initialize();
    final zone = value.trim();
    if (zone.isEmpty) throw ArgumentError.value(value, 'value', 'Empty game zone');
    _setInMemory(zone); // Validates the IANA identifier before writing it.
    await _storage.write(key: _storageKey, value: zone);
  }

  /// Synchronous conversion of an absolute instant to the game timezone.
  static DateTime at(DateTime instant) {
    _ensureTimeZones();
    return tz.TZDateTime.from(instant.toUtc(), _location!);
  }

  static DateTime now() => at(DateTime.now().toUtc());

  /// Today's date as a date-only UTC value. It is a calendar label, not an
  /// instant; UTC prevents the device's timezone from shifting the label.
  static DateTime todayDate([DateTime? instant]) {
    final gameTime = at(instant ?? DateTime.now().toUtc());
    return DateTime.utc(gameTime.year, gameTime.month, gameTime.day);
  }

  static String dateKeyAt(DateTime instant) => dateKeyOf(todayDate(instant));

  static String dateKeyOf(DateTime calendarDate) =>
      '${calendarDate.year.toString().padLeft(4, '0')}-'
      '${calendarDate.month.toString().padLeft(2, '0')}-'
      '${calendarDate.day.toString().padLeft(2, '0')}';

  /// Actual instant representing midnight at the start of the game's day.
  static DateTime startOfDayAt(DateTime instant) {
    final gameTime = at(instant);
    return tz.TZDateTime(
      _location!,
      gameTime.year,
      gameTime.month,
      gameTime.day,
    );
  }

  /// Next game-day boundary. Constructing the next calendar date in the IANA
  /// zone avoids assuming that every civil day is exactly 24 hours.
  static DateTime nextDayBoundary(DateTime gameDayStart) => tz.TZDateTime(
        _location!,
        gameDayStart.year,
        gameDayStart.month,
        gameDayStart.day + 1,
      );

  static DateTime dayBoundaryOffset(DateTime instant, int days) {
    final gameTime = at(instant);
    return tz.TZDateTime(
      _location!,
      gameTime.year,
      gameTime.month,
      gameTime.day + days,
    );
  }

  /// Moves a date-only calendar label without converting it through device
  /// local time. Returned values are also date-only UTC labels.
  static DateTime shiftCalendarDate(DateTime calendarDate, int days) =>
      DateTime.utc(calendarDate.year, calendarDate.month, calendarDate.day + days);

  static void _ensureTimeZones() {
    if (_timeZonesReady) return;
    timezone_data.initializeTimeZones();
    _location = tz.getLocation(defaultTimeZone);
    _timeZoneName = defaultTimeZone;
    _timeZonesReady = true;
  }

  static void _setInMemory(String zone) {
    _ensureTimeZones();
    final location = tz.getLocation(zone);
    _location = location;
    _timeZoneName = zone;
  }

  /// Used by deterministic unit tests only; does not touch platform storage.
  static void setTimeZoneForTesting(String zone) {
    _setInMemory(zone);
    _initialization = Future<void>.value();
  }
}
