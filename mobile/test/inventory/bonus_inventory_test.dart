import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/inventory/models/bonus_inventory.dart';
import 'package:mobile/features/inventory/services/bonus_inventory_service.dart';
import '../fixtures/bonus_fixtures.dart';

void main() {
  test('server inventory quantities, zero stock and round-trip', () {
    final json = inventoryFixture(activations: [activationFixture()]);
    final inventory = BonusInventory.fromJson(json);
    expect(inventory.count('MULTIPLIER_15_1D'), 2);
    expect(inventory.freezes, 0);
    expect(inventory.multipliers, 2);
    expect(inventory.toJson(), json);
  });
  test('inclusive period overlaps and year boundaries', () {
    final a = BonusActivation.fromJson(activationFixture(end: '2027-01-02'));
    expect(a.durationDays, 3);
    expect(a.overlaps(DateTime.utc(2027,1,2), DateTime.utc(2027,1,3)), isTrue);
    expect(a.overlaps(DateTime.utc(2027,1,3), DateTime.utc(2027,1,4)), isFalse);
    expect(bonusDateKey(a.endDate), '2027-01-02');
  });
  test('cached inventory filters expired periods using game zone', () {
    final inventory = BonusInventory.fromJson(inventoryFixture(zone: 'Europe/Moscow',
      activations: [activationFixture()]));
    final today = inventory.today(now: DateTime.utc(2026,12,31,21));
    expect(bonusDateKey(today), '2027-01-01');
    expect(inventory.current(today), isEmpty);
    expect(inventory.activations, hasLength(1));
  });
  test('invalid calendar date and duplicate entries are rejected', () {
    expect(() => parseBonusDate('2026-02-30'), throwsFormatException);
    expect(() => BonusInventory.fromJson({...inventoryFixture(),
      'bonuses': [bonusFixture(), bonusFixture()]}), throwsFormatException);
  });
  test('operation IDs are unique UUIDv4 identifiers', () {
    final ids = List.generate(64, (_) => newBonusOperationId());
    final pattern = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
    expect(ids.every(pattern.hasMatch), isTrue);
    expect(ids.toSet(), hasLength(ids.length));
  });
}
