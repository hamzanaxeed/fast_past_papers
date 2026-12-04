import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fast_past_papers/app_theme.dart';

void main() {
  testWidgets('App theme exposes a modern light scaffold', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: const Scaffold(body: Text('Fast Past Papers')),
      ),
    );

    expect(find.text('Fast Past Papers'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.text('Fast Past Papers'))).useMaterial3,
      isTrue,
    );
    expect(
      Theme.of(
        tester.element(find.text('Fast Past Papers')),
      ).scaffoldBackgroundColor,
      appCanvas,
    );
  });
}
