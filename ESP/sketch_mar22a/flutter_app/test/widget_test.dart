import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

import 'package:flutter_app/screens/discovery_screen.dart';

void main() {
  testWidgets('App starts on devices screen', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: DiscoveryScreen(autoDiscover: false)),
    );
    await tester.pump();

    expect(find.text('MC Box Devices'), findsOneWidget);
  });
}
