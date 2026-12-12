import 'dart:ui' show Tristate;

import 'package:duck_music/core/settings/player_appearance.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/player/player_skin_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SettingsController> _openPicker(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final settings = SettingsController();
  await settings.load();
  addTearDown(settings.dispose);
  await tester.pumpWidget(ChangeNotifierProvider<SettingsController>.value(
    value: settings,
    child: MaterialApp(
      theme: AppTheme.forAccent('inkBlue', dark: false).data,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPlayerSkins(context),
            child: const Text('选择皮肤'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('选择皮肤'));
  await tester.pumpAndSettle();
  return settings;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('selection stays open and remains selected after reopening',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final settings = await _openPicker(tester);
      final classic = find.byKey(const ValueKey('player-skin-card-classic'));
      final poster = find.byKey(const ValueKey('player-skin-card-poster'));
      expect(
        tester
            .getSemantics(classic)
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );

      await tester.tap(poster);
      await tester.pumpAndSettle();
      expect(settings.playerSkin, PlayerSkin.poster);
      expect(find.byKey(const ValueKey('player-skin-picker')), findsOneWidget);
      expect(
        tester
            .getSemantics(poster)
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('player_skin'), 'poster');

      await tester.tap(find.byKey(const ValueKey('player-skin-done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('player-skin-picker')), findsNothing);
      await tester.tap(find.text('选择皮肤'));
      await tester.pumpAndSettle();
      expect(
        tester
            .getSemantics(poster)
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('immersive skin exposes flow control without reopening',
      (tester) async {
    final settings = await _openPicker(tester);
    final card = find.byKey(const ValueKey('player-skin-card-lumiere'));
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(settings.playerSkin, PlayerSkin.lumiere);
    expect(find.byKey(const ValueKey('player-skin-picker')), findsOneWidget);
    final smooth = find.byKey(const ValueKey('player-skin-rate-smooth'));
    expect(smooth.hitTestable(), findsOneWidget);
    await tester.tap(smooth);
    await tester.pumpAndSettle();
    expect(settings.skinFrameRate, SkinFrameRate.smooth);
    expect(find.byKey(const ValueKey('player-skin-picker')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'narrow screen and large text keep cards and completion reachable',
      (tester) async {
    final settings = await _openPicker(
      tester,
      size: const Size(320, 640),
      textScale: 2,
    );
    final classic = find.byKey(const ValueKey('player-skin-card-classic'));
    final poster = find.byKey(const ValueKey('player-skin-card-poster'));
    expect(tester.getTopLeft(poster).dy,
        greaterThan(tester.getBottomLeft(classic).dy));
    expect(tester.getSize(classic).width, greaterThan(260));
    expect(find.byKey(const ValueKey('player-skin-done')).hitTestable(),
        findsOneWidget);

    final nebbia = find.byKey(const ValueKey('player-skin-card-nebbia'));
    await tester.ensureVisible(nebbia);
    await tester.tap(nebbia);
    await tester.pumpAndSettle();
    expect(settings.playerSkin, PlayerSkin.nebbia);
    expect(find.byKey(const ValueKey('player-skin-done')).hitTestable(),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey('player-skin-rate-powerSave')).hitTestable(),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('player-skin-done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player-skin-picker')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
