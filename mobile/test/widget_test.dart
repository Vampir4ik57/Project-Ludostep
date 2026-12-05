import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';

void main() {
  testWidgets('Ludo-Step app builds successfully', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const LudoStepApp());

    expect(find.byType(MaterialApp), findsOneWidget);
  });
}