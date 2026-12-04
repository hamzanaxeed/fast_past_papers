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
    final colorScheme = Theme.of(
      tester.element(find.text('Fast Past Papers')),
    ).colorScheme;
    expect(colorScheme.primary, appPrimary);
    expect(colorScheme.secondary, appSecondary);
    expect(colorScheme.surface, appSurface);
    expect(colorScheme.onSurface, appTextPrimary);
    expect(colorScheme.error, appError);
    expect(colorScheme.tertiary, appInfo);
    expect(appTheme.appBarTheme.systemOverlayStyle?.statusBarColor, appCanvas);
    expect(
      appTheme.appBarTheme.systemOverlayStyle?.statusBarIconBrightness,
      Brightness.dark,
    );
    for (final foreground in [
      appPrimary,
      appSecondary,
      appTextPrimary,
      appTextSecondary,
      appTextMuted,
      appSuccess,
      appWarning,
      appError,
      appInfo,
    ]) {
      expect(_contrastRatio(foreground, appSurface), greaterThanOrEqualTo(4.5));
    }
  });
}

double _contrastRatio(Color foreground, Color background) {
  final foregroundLuminance = foreground.computeLuminance();
  final backgroundLuminance = background.computeLuminance();
  final lighter = foregroundLuminance > backgroundLuminance
      ? foregroundLuminance
      : backgroundLuminance;
  final darker = foregroundLuminance > backgroundLuminance
      ? backgroundLuminance
      : foregroundLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}
