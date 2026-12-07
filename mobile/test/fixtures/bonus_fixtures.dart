Map<String, dynamic> bonusFixture({int id = 1, String code = 'MULTIPLIER_15_1D',
    int factor = 150, int duration = 1, int quantity = 2}) => {
  'bonus': {'id': id, 'code': code, 'name': 'Множитель', 'description': 'Описание',
    'bonusType': code == 'STREAK_FREEZE' ? 'freezing' : 'resource',
    'effectHundredths': factor, 'durationDays': duration,
    'imageUrl': 'assets/inventory/multiplier_15.png', 'rarity': 'Обычный',
    'rarityColor': '#9CA3AF', 'rarityOrder': 1}, 'quantity': quantity,
};

Map<String, dynamic> activationFixture({int id = 11, int bonusId = 1,
    String code = 'MULTIPLIER_15_1D', String start = '2026-12-31',
    String end = '2026-12-31', int factor = 150,
    String operationId = '740fc60b-16ad-429f-9621-2be5606d042b'}) => {
  'id': id, 'bonusId': bonusId, 'bonusCode': code, 'operationId': operationId,
  'startDate': start, 'endDate': end, 'multiplierHundredths': factor,
  'createdAt': '2026-12-30T12:00:00Z',
};

Map<String, dynamic> inventoryFixture({int quantity = 2, String date = '2026-12-30',
    String zone = 'UTC', List<Map<String, dynamic>> activations = const []}) => {
  'serverDate': date, 'gameZone': zone,
  'bonuses': [bonusFixture(quantity: quantity),
    bonusFixture(id: 2, code: 'STREAK_FREEZE', factor: 100, quantity: 0)],
  'activations': activations,
};

Map<String, dynamic> snapshotFixture({int version = 1, int balance = 10,
    List<Map<String, dynamic>> multipliers = const []}) => {
  'balance': balance, 'earnTotal': balance, 'spentTotal': 0, 'stepsPerResource': 100,
  'version': version, 'days': [], 'multipliers': multipliers,
};
