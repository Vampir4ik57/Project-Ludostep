import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/time/game_clock.dart';

void main() {
  tearDown(() {
    GameClock.setTimeZoneForTesting(GameClock.defaultTimeZone);
  });

  test('game day is independent of the device timezone', () {
    GameClock.setTimeZoneForTesting('Europe/Moscow');

    // This instant is still December 12 in UTC/central Europe, but already
    // December 13 in the game's Moscow calendar.
    final instant = DateTime.utc(2026, 12, 12, 21, 30);

    expect(GameClock.dateKeyAt(instant), '2026-12-13');
    expect(GameClock.at(instant).hour, 0);
    expect(GameClock.at(instant).day, 13);
  });

  test('step interval starts at midnight in the configured game zone', () {
    GameClock.setTimeZoneForTesting('Europe/Moscow');
    final instant = DateTime.utc(2026, 12, 12, 21, 30);

    final start = GameClock.startOfDayAt(instant);

    expect(start.toUtc(), DateTime.utc(2026, 12, 12, 21));
    expect(GameClock.dateKeyAt(start), '2026-12-13');
    expect(GameClock.nextDayBoundary(start).toUtc(), DateTime.utc(2026, 12, 13, 21));
  });

  test('server timezone can differ from phone timezone without changing game date', () {
    GameClock.setTimeZoneForTesting('Europe/Moscow');
    final instant = DateTime.utc(2026, 12, 12, 21, 5);
    final moscowDate = GameClock.dateKeyAt(instant);

    GameClock.setTimeZoneForTesting('Europe/Berlin');
    final berlinDate = GameClock.dateKeyAt(instant);

    expect(moscowDate, '2026-12-13');
    expect(berlinDate, '2026-12-12');
  });
}
