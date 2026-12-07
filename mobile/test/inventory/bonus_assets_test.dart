import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('original inventory PNGs are registered and decodable', () async {
    for (final name in [
      'assets/inventory/multiplier_15.png', 'assets/inventory/multiplier_20.png',
      'assets/inventory/streak_freeze.png', 'assets/shared/resource_coins.png',
      'assets/shared/reward_chest.png',
    ]) {
      final data = await rootBundle.load(name);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      final frame = await codec.getNextFrame();
      expect(frame.image.width, greaterThan(0));
      expect(frame.image.height, greaterThan(0));
      frame.image.dispose(); codec.dispose();
    }
  });
}
