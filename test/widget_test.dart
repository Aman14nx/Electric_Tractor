import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
// Use ONE of these imports:
// If your pubspec name is `demo`, keep the package import:
import 'package:demo/main.dart';
// If that fails, comment the line above and use a relative import instead:
// import '../lib/main.dart';

void main() {
  testWidgets('Smart Tractor dashboard loads', (WidgetTester tester) async {
    await tester.pumpWidget(const TractorApp());
    expect(find.text('Smart Tractor'), findsOneWidget); // AppBar title
    // sanity check: some tiles exist
    expect(find.text('Speed'), findsOneWidget);
    expect(find.text('Battery'), findsOneWidget);
    expect(find.text('Link Status'), findsOneWidget);
  });
}
