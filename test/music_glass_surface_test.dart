import 'dart:ui' as ui;

import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/widgets/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('small control labels remain readable for every saved accent',
      (tester) async {
    for (final dark in [false, true]) {
      for (final accent in AppAccent.all) {
        final theme = AppTheme.forAccent(accent.id, dark: dark).data;
        late Color foreground;
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: Builder(builder: (context) {
            foreground = legibleAccent(context);
            return const SizedBox();
          }),
        ));
        await tester.pumpAndSettle();
        for (final background in [
          theme.colorScheme.surfaceContainerLowest,
          theme.colorScheme.primaryContainer
        ]) {
          final a = foreground.computeLuminance();
          final b = background.computeLuminance();
          final ratio = a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
          expect(ratio, greaterThanOrEqualTo(4.5),
              reason: '${accent.id}, dark=$dark');
        }
      }
    }
  });

  testWidgets('white immersive toolbar icons retain contrast in light theme',
      (tester) async {
    const capture = ValueKey('immersive-button');
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.forAccent('inkBlue', dark: false).data,
      home: Scaffold(
          body: RepaintBoundary(
        key: capture,
        child: GToolbarButton(
            icon: Icons.arrow_back, tint: Colors.white, onTap: () {}),
      )),
    ));
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(capture));
    final background = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes =
          (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final index = (24 * image.width + 8) * 4;
      final pixel = Color.fromARGB(
          bytes.getUint8(index + 3),
          bytes.getUint8(index),
          bytes.getUint8(index + 1),
          bytes.getUint8(index + 2));
      image.dispose();
      return pixel;
    });
    expect(1.05 / (background!.computeLuminance() + .05),
        greaterThanOrEqualTo(4.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('glass stays legible without transparency and honors preferences',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsController();
    addTearDown(settings.dispose);
    Future<void> pump({bool highContrast = false}) async {
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          theme: AppTheme.forAccent('inkBlue', dark: false).data,
          home: MediaQuery(
            data: MediaQueryData(highContrast: highContrast),
            child: const MusicGlassSurface(
              blur: true,
              child: SizedBox(width: 200, height: 60, child: Text('播放队列')),
            ),
          ),
        ),
      ));
    }

    await pump();
    expect(tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
        isTrue);
    await pump(highContrast: true);
    expect(tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
        isFalse);
    expect(find.text('播放队列'), findsOneWidget);
    await settings.setLiquidNavigation(false);
    await pump();
    expect(tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
        isFalse);
    expect(tester.takeException(), isNull);
  });
}
