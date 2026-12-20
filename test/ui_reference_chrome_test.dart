import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/core/theme/design_tokens.dart';
import 'package:duck_music/features/home/mobile_navigation.dart';
import 'package:duck_music/features/player/player_sheet.dart';
import 'package:duck_music/widgets/mobile_page_toolbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reference light surfaces and pink are stable across theme entry points',
      () {
    expect(LightPalette.background, const Color(0xFFF4F4F7));
    for (final theme in [
      AppTheme.byId('light'),
      AppTheme.forAccent('rhythmRed', dark: false)
    ]) {
      expect(theme.scheme.surfaceContainerLowest, const Color(0xFFF4F4F7));
      expect(theme.scheme.surfaceContainerLow, const Color(0xFFF2F2F7));
      expect(theme.scheme.primary, const Color(0xFFFF2D55));
      expect(theme.scheme.onSurface, const Color(0xFF141418));
      expect(theme.scheme.onSurfaceVariant, const Color(0xFF6E6E76));
    }
    expect(AppTheme.forAccent('rhythmRed', dark: true).scheme.primary,
        const Color(0xFFEC356F));
  });
  for (final configuration in [
    (1.0, false, false, 45.1),
    (1.0, true, false, 48.0),
    (1.0, false, true, 48.0),
    (2.0, false, false, 57.2)
  ]) {
    testWidgets(
        'navigation preserves reference geometry and accessible growth $configuration',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.byId('light')
            .data
            .copyWith(platform: TargetPlatform.android),
        builder: (_, child) => MediaQuery(
            data: MediaQueryData(
                size: const Size(390, 844),
                textScaler: TextScaler.linear(configuration.$1),
                highContrast: configuration.$2,
                accessibleNavigation: configuration.$3),
            child: child!),
        home: Scaffold(
            body: Align(
                alignment: Alignment.bottomCenter,
                child: MobileNavigation(selected: 0, onSelect: (_) {}))),
      ));
      expect(tester.getSize(find.byType(MobileNavigation)).height,
          closeTo(configuration.$4, .01));
      expect(
          find.byKey(const ValueKey('mobile-nav-indicator-0')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('phone toolbar keeps title line height with reference width',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.byId('light').data,
        home: const Scaffold(body: MobilePageToolbar(title: '资料库'))));
    final text = tester.widget<Text>(find.text('资料库'));
    expect(text.style!.fontSize, 14.3);
    expect(text.style!.height, 1.52);
    expect(tester.takeException(), isNull);
  });
  testWidgets('reduced-motion player sheet opens and closes without transition',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      builder: (_, child) => MediaQuery(
          data: const MediaQueryData(
              size: Size(390, 844), disableAnimations: true),
          child: child!),
      home: Scaffold(
          body: Builder(
              builder: (context) => TextButton(
                  onPressed: () => showPlayerSheet<void>(context,
                      fraction: .5,
                      title: '更多',
                      builder: (_) => const Center(child: Text('弹层内容'))),
                  child: const Text('打开')))),
    ));
    await tester.tap(find.text('打开'));
    await tester.pump();
    expect(find.text('弹层内容').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pump();
    expect(find.text('弹层内容'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
