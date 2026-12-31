import 'dart:ui' show Tristate;

import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/core/player/player_controller.dart';
import 'package:duck_music/core/services/desktop_integration_service.dart';
import 'package:duck_music/core/services/sleep_timer.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/home/home_shell.dart';
import 'package:duck_music/features/discover/discover_view.dart';
import 'package:duck_music/features/profile/profile_view.dart';
import 'package:duck_music/features/settings/appearance_settings_view.dart';
import 'package:duck_music/widgets/glass.dart' show GAppBar;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('Android groups playback and navigation above system gestures',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final settings = SettingsController();
    final player = _CurrentSongPlayer(settings);
    final auth = AuthController();
    final timer = SleepTimer();
    final desktop = DesktopIntegrationService(
      settings: settings,
      player: player,
    );
    addTearDown(settings.dispose);
    addTearDown(player.dispose);
    addTearDown(auth.dispose);
    addTearDown(timer.dispose);

    final theme = AppTheme.forAccent('skyBlue', dark: true)
        .data
        .copyWith(platform: TargetPlatform.android);
    final background = theme.colorScheme.surfaceContainerLowest;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsController>.value(value: settings),
          ChangeNotifierProvider<PlayerController>.value(value: player),
          ChangeNotifierProvider<AuthController>.value(value: auth),
          ChangeNotifierProvider<SleepTimer>.value(value: timer),
          ChangeNotifierProvider<DesktopIntegrationService>.value(
              value: desktop),
        ],
        child: MaterialApp(
          theme: theme,
          home: const HomeShell(),
        ),
      ),
    );
    await tester.pump();

    final shell = tester.widget<Scaffold>(
      find.byKey(const ValueKey('home-shell-scaffold')),
    );
    expect(shell.backgroundColor, background);
    final nav = find.byKey(const ValueKey('mobile-bottom-nav-surface'));
    final disc = find.byKey(const ValueKey('mobile-mini-player-surface'));
    final dock = find.byKey(const ValueKey('android-music-dock'));
    expect(dock, findsOneWidget);
    expect(find.descendant(of: dock, matching: nav), findsOneWidget);
    expect(find.descendant(of: dock, matching: disc), findsOneWidget);
    final rail = find.byKey(const ValueKey('android-navigation-rail'));
    expect(find.descendant(of: rail, matching: nav), findsOneWidget);
    final navBounds = tester.getRect(nav);
    final playerBounds = tester.getRect(disc);
    expect(navBounds.left, 0);
    expect(playerBounds.right, 390);
    expect(playerBounds.bottom, lessThanOrEqualTo(navBounds.top));
    expect(tester.getSize(dock).height, lessThan(165));
    final viewport = find.descendant(
        of: find.byType(DiscoverView), matching: find.byType(CustomScrollView));
    expect(tester.getRect(viewport).bottom, tester.view.physicalSize.height,
        reason: 'Artwork can scroll behind the dock and system gesture area.');
    expect(tester.getRect(rail).bottom, tester.getRect(viewport).bottom);
    // 整条系统栏玻璃 + 选中胶囊真折射，共两层 backdrop；未选中
    // 胶囊不挂 backdrop，避免多份折射开销。
    expect(find.descendant(of: rail, matching: find.byType(BackdropFilter)),
        findsNWidgets(2));
    expect(find.byKey(const ValueKey('mobile-player-disc-shortcut')),
        findsNothing);
    for (final label in ['探索', '资料库', '我的']) {
      expect(find.text(label), findsWidgets);
    }
    final semantics = tester.ensureSemantics();
    await tester.pump();
    for (final label in ['资料库', '我的', '探索']) {
      final node = tester.getSemantics(find.descendant(
        of: nav,
        matching: find.bySemanticsLabel(label),
      ));
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(
          node.getSemanticsData().flagsCollection.isSelected, Tristate.isTrue);
    }
    semantics.dispose();
    await tester.tap(find.byKey(const ValueKey('mobile-mini-player-artwork')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('收起播放器'), findsOneWidget);
    await tester.tap(find.byTooltip('收起播放器'));
    await tester.pumpAndSettle();
    expect(disc, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final bottomInset in [0.0, 24.0]) {
    for (final hasSong in [true, false]) {
      testWidgets(
          'nested pages protect the $bottomInset system inset with song=$hasSong',
          (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        tester.view.viewPadding = FakeViewPadding(top: 24, bottom: bottomInset);
        tester.view.padding = FakeViewPadding(top: 24, bottom: bottomInset);
        addTearDown(tester.view.resetViewPadding);
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final settings = SettingsController();
        final player = _CurrentSongPlayer(settings, hasSong: hasSong);
        final auth = AuthController();
        final timer = SleepTimer();
        final desktop = DesktopIntegrationService(
          settings: settings,
          player: player,
        );
        addTearDown(settings.dispose);
        addTearDown(player.dispose);
        addTearDown(auth.dispose);
        addTearDown(timer.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SettingsController>.value(value: settings),
              ChangeNotifierProvider<PlayerController>.value(value: player),
              ChangeNotifierProvider<AuthController>.value(value: auth),
              ChangeNotifierProvider<SleepTimer>.value(value: timer),
              ChangeNotifierProvider<DesktopIntegrationService>.value(
                  value: desktop),
            ],
            child: MaterialApp(
              theme: AppTheme.byId('dark').data,
              home: const HomeShell(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('mobile-bottom-nav-surface')),
          findsOneWidget,
        );
        await tester.tap(find.text('我的').last);
        await tester.pumpAndSettle();
        final appearanceSettings = find.text('外观与显示');
        final profileScroll = find.descendant(
            of: find.byType(ProfileView),
            matching: find.byWidgetPredicate((widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down));
        expect(profileScroll, findsOneWidget);
        await tester.scrollUntilVisible(appearanceSettings, 180,
            scrollable: profileScroll.first);
        await Scrollable.ensureVisible(tester.element(appearanceSettings),
            alignment: .5);
        await tester.pumpAndSettle();
        expect(appearanceSettings.hitTestable(), findsOneWidget);
        await tester.tap(appearanceSettings.hitTestable());
        await tester.pumpAndSettle();

        expect(find.byType(AppearanceSettingsView), findsOneWidget);
        expect(find.text('外观与显示'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('mobile-bottom-nav-surface')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('mobile-mini-player-surface')),
            hasSong ? findsOneWidget : findsNothing);
        if (hasSong) {
          expect(
              tester
                  .getBottomRight(
                      find.byKey(const ValueKey('mobile-mini-player-surface')))
                  .dy,
              tester.view.physicalSize.height - bottomInset);
        } else {
          expect(tester.getBottomRight(find.byType(AppearanceSettingsView)).dy,
              tester.view.physicalSize.height - bottomInset);
        }

        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        tester.view.padding = const FakeViewPadding(top: 24);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('mobile-mini-player-surface')),
            findsNothing);
        expect(find.text('外观与显示'), findsOneWidget);
        expect(tester.getSize(find.byType(AppearanceSettingsView)).height,
            tester.view.physicalSize.height - 300);
        tester.view.viewInsets = FakeViewPadding.zero;
        tester.view.padding = FakeViewPadding(top: 24, bottom: bottomInset);
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('返回'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('mobile-bottom-nav-surface')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Android app bar uses the reference top surface', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final theme = AppTheme.forAccent('skyBlue', dark: true)
        .data
        .copyWith(platform: TargetPlatform.android);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          appBar: GAppBar(title: '设置', onBack: () {}),
          body: const SizedBox.expand(),
        ),
      ),
    );

    final appBar = tester.widget<Container>(
      find.byKey(const ValueKey('g-app-bar-surface')),
    );
    expect(
      (appBar.decoration! as BoxDecoration).color,
      Colors.transparent,
    );
    expect(tester.takeException(), isNull);
  });
}

class _CurrentSongPlayer extends PlayerController {
  _CurrentSongPlayer(SettingsController settings, {this.hasSong = true})
      : super(settings: settings);
  final bool hasSong;

  final Song _song = Song(
    id: 'surface-preview',
    name: '不过如此',
    source: 'netease',
    artists: const [Artist(id: 1, name: '怪豆儿')],
    album: const Album(id: 1, name: '不过如此'),
    durationMs: 180000,
  );

  @override
  Song? get current => hasSong ? _song : null;

  @override
  bool get playing => false;
}
