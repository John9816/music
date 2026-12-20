import 'dart:ui' as ui;

import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/widgets/glass.dart';
import 'package:duck_music/widgets/system_chrome.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fresh preferences use pink while saved accents retain their identity',
      () async {
    SharedPreferences.setMockInitialValues(const {});
    final defaults = SettingsController();
    addTearDown(defaults.dispose);
    expect(defaults.accentId, 'rhythmRed');
    await defaults.load();
    expect(defaults.accentId, 'rhythmRed');
    expect(defaults.darkTheme.scheme.primary, const Color(0xFFEC356F));
    expect(defaults.lightTheme.scheme.primary, const Color(0xFFFF2D55));
    for (final id in ['inkBlue', 'skyBlue', 'forestGreen']) {
      SharedPreferences.setMockInitialValues({'accent_color': id});
      final settings = SettingsController();
      addTearDown(settings.dispose);
      await settings.load();
      expect(settings.accentId, id);
      expect(settings.darkTheme.scheme.primary,
          id == 'inkBlue' ? const Color(0xFF9DBBE0) : AppAccent.byId(id).color);
    }
    expect(AppBrand.green, const Color(0xFF2FD365));
  });

  test('dark neutral surfaces match the reference for every selected accent',
      () {
    for (final accent in AppAccent.all) {
      final scheme = AppTheme.forAccent(accent.id, dark: true).scheme;
      expect(scheme.surfaceContainerLowest, const Color(0xFF1A1A1D));
      expect(scheme.surface, const Color(0xFF18181B));
      expect(scheme.surfaceContainer, const Color(0xFF272729));
    }
    expect(AppTheme.forAccent('skyBlue', dark: false).scheme.surface,
        Colors.white);
    expect(
        AppTheme.forAccent('skyBlue', dark: false)
            .scheme
            .surfaceContainerLowest,
        const Color(0xFFF4F4F7));
  });

  testWidgets('Android content cards use the neutral card surface',
      (tester) async {
    final theme = AppTheme.forAccent('skyBlue', dark: true)
        .data
        .copyWith(platform: TargetPlatform.android);
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: const Scaffold(body: MusicGlassSurface(child: Text('内容卡片'))),
    ));
    final fills = tester
        .widgetList<DecoratedBox>(find.descendant(
          of: find.byType(MusicGlassSurface),
          matching: find.byType(DecoratedBox),
        ))
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .map((decoration) => decoration.gradient)
        .whereType<LinearGradient>()
        .expand((gradient) => gradient.colors);
    expect(fills, contains(const Color(0xFF272729)));
    expect(fills, isNot(contains(const Color(0xFF1C2026))));
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrolling artwork tints the dock until high contrast is enabled',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    const capture = ValueKey('navigation-colors');
    Future<void> pump({required bool highContrast}) => tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.forAccent('skyBlue', dark: true)
                .data
                .copyWith(platform: TargetPlatform.android),
            home: MediaQuery(
              data: MediaQueryData(highContrast: highContrast),
              child: RepaintBoundary(
                key: capture,
                child: Stack(children: [
                  ListView.builder(
                    controller: controller,
                    padding: EdgeInsets.zero,
                    itemExtent: 200,
                    itemCount: 12,
                    itemBuilder: (_, index) => ColoredBox(
                      color: index.isEven ? Colors.red : Colors.blue,
                    ),
                  ),
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: GSystemBarGlass(
                      background: DarkPalette.navigation,
                      bottom: true,
                      child: SizedBox(height: 80),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        );
    Future<Color> sample() async {
      final boundary =
          tester.renderObject<RenderRepaintBoundary>(find.byKey(capture));
      return (await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final bytes =
              (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          final index = (560 * image.width + 30) * 4;
          return Color.fromARGB(
              bytes.getUint8(index + 3),
              bytes.getUint8(index),
              bytes.getUint8(index + 1),
              bytes.getUint8(index + 2));
        } finally {
          image.dispose();
        }
      }))!;
    }

    await pump(highContrast: false);
    final red = await sample();
    controller.jumpTo(200);
    await tester.pump();
    final blue = await sample();
    expect(red.r, greaterThan(blue.r));
    expect(blue.b, greaterThan(red.b));
    await pump(highContrast: true);
    expect(await sample(), DarkPalette.navigation);
    controller.jumpTo(0);
    await tester.pump();
    expect(await sample(), DarkPalette.navigation);
  });

  testWidgets('Android standard headers are opaque and artwork keeps its tint',
      (tester) async {
    final theme = AppTheme.forAccent('rhythmRed', dark: true)
        .data
        .copyWith(platform: TargetPlatform.android);
    for (final background in [
      theme.colorScheme.surfaceContainerLowest,
      const Color(0xFF391F26),
    ]) {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          body: GSystemBarGlass(
              background: background,
              artwork: background == theme.colorScheme.surfaceContainerLowest
                  ? 0
                  : 1,
              child: const SizedBox(height: 100)),
        ),
      ));
      final gradient = tester
          .widgetList<DecoratedBox>(find.descendant(
              of: find.byType(GSystemBarGlass),
              matching: find.byType(DecoratedBox)))
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .map((decoration) => decoration.gradient)
          .whereType<LinearGradient>()
          .singleWhere((fill) => fill.stops?.length == 4);
      if (background == theme.colorScheme.surfaceContainerLowest) {
        expect(gradient.colors.first, const Color(0xFF18181B));
      } else {
        expect(gradient.colors.first.withValues(alpha: 1), background);
        expect(gradient.colors.first.a, inExclusiveRange(0, 1));
        expect(gradient.colors.last.a, lessThan(gradient.colors.first.a));
      }
    }
    expect(tester.takeException(), isNull);
  });
}
