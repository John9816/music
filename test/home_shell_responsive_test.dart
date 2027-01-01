import 'dart:async';
import 'dart:ui' as ui;

import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/core/player/player_controller.dart';
import 'package:duck_music/core/player/car_media_library.dart';
import 'package:duck_music/core/services/song_download_service.dart';
import 'package:duck_music/features/car/car_home_view.dart';
import 'package:duck_music/core/services/desktop_integration_service.dart';
import 'package:duck_music/core/services/sleep_timer.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/discover/discover_view.dart';
import 'package:duck_music/features/home/home_shell.dart';
import 'package:duck_music/features/playlists/playlists_view.dart';
import 'package:duck_music/features/search/search_view.dart';
import 'package:duck_music/features/player/player_view.dart';
import 'package:duck_music/features/library/library_view.dart';
import 'package:duck_music/features/profile/user_library_view.dart';
import 'package:duck_music/features/profile/profile_view.dart';
import 'package:duck_music/widgets/glass.dart' show GProgressBar;
import 'package:duck_music/widgets/mobile_page_toolbar.dart';
import 'package:duck_music/widgets/system_chrome.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(const {}));

  testWidgets(
      'Android three-tab dock opens search from the header and keeps its page',
      (tester) async {
    await _pumpShell(tester, const Size(390, 844),
        platform: TargetPlatform.android);
    final nav = find.byKey(const ValueKey('mobile-bottom-nav-surface'));
    expect(find.descendant(of: nav, matching: find.text('搜索')), findsNothing);
    await tester.tap(find.byTooltip('听歌识曲'));
    await tester.pumpAndSettle();
    final recognize = find.text('开始听歌识曲');
    expect(recognize, findsOneWidget);
    Navigator.of(tester.element(recognize)).pop('晚风 测试歌手');
    await tester.pumpAndSettle();
    final input = find.descendant(
        of: find.byType(SearchView), matching: find.byType(TextField));
    expect(tester.widget<TextField>(input.first).controller!.text, '晚风 测试歌手');
    await tester.tap(_navigationItem(tester, '探索'));
    await tester.pumpAndSettle();
    final scroll = tester
        .widget<CustomScrollView>(
            find.byKey(const PageStorageKey('discover-scroll')))
        .controller!;
    final header = find.descendant(
        of: find.byType(MobilePageToolbar),
        matching: find.byType(GSystemBarGlass));
    double artwork() => tester.widget<GSystemBarGlass>(header).artwork;
    final fixedBounds = tester.getRect(header);
    expect(artwork(), 0);
    scroll.jumpTo(18);
    await tester.pump();
    final partial = artwork();
    expect(partial, greaterThan(0));
    scroll.jumpTo(180);
    await tester.pump();
    expect(artwork(), greaterThan(partial));
    expect(tester.getRect(header), fixedBounds);
    final toolbar = find.byType(MobilePageToolbar);
    expect(find.descendant(of: toolbar, matching: find.byType(BackdropFilter)),
        findsOneWidget);
    expect(find.ancestor(of: header, matching: find.byType(ShaderMask)),
        findsOneWidget);
    final search = find.byTooltip('搜索');
    expect(search, findsOneWidget);
    await tester.tap(search);
    await tester.pumpAndSettle();
    final state = tester.state(find.byType(SearchView));
    await tester.tap(_navigationItem(tester, '资料库'));
    await tester.pumpAndSettle();
    await tester.tap(_navigationItem(tester, '探索'));
    await tester.pumpAndSettle();
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(SearchView)), same(state));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android tab transition keeps the status background covered',
      (tester) async {
    await _pumpShell(tester, const Size(390, 844),
        platform: TargetPlatform.android);
    final before = await _topPixel(tester);
    await tester.tap(_navigationItem(tester, '资料库'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(await _topPixel(tester), before);
    await tester.pumpAndSettle();
  });

  testWidgets('rapid Android tab changes isolate the outgoing destination',
      (tester) async {
    await _pumpShell(tester, const Size(390, 844),
        platform: TargetPlatform.android);
    await tester.tap(_navigationItem(tester, '资料库'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final libraryState = tester.state(find.byType(LibraryView));
    expect(
        find.ancestor(
            of: find.byType(DiscoverView),
            matching: find
                .byWidgetPredicate((w) => w is IgnorePointer && w.ignoring)),
        findsWidgets);
    await tester.tap(_navigationItem(tester, '我的'));
    await tester.pump();
    expect(
        find.ancestor(
            of: find.byType(LibraryView),
            matching: find
                .byWidgetPredicate((w) => w is IgnorePointer && w.ignoring)),
        findsWidgets);
    expect(tester.getTopLeft(find.byType(ProfileView)).dx, 0);
    await tester.pumpAndSettle();
    expect(find.byType(ProfileView), findsOneWidget);
    await tester.tap(_navigationItem(tester, '资料库'));
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(LibraryView)), same(libraryState));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android primary pages crossfade without exposing outgoing input',
      (tester) async {
    await _pumpShell(tester, const Size(390, 844),
        platform: TargetPlatform.android);
    await tester.tap(_navigationItem(tester, '资料库'));
    await tester.pumpAndSettle();
    await tester.tap(_navigationItem(tester, '我的'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getTopLeft(find.byType(ProfileView)).dx, 0);
    expect(
        find.ancestor(
            of: find.byType(LibraryView),
            matching: find
                .byWidgetPredicate((w) => w is IgnorePointer && w.ignoring)),
        findsWidgets);
    final pageFade = find.ancestor(
      of: find.byType(ProfileView),
      matching: find.byWidgetPredicate((widget) =>
          widget is Opacity && widget.opacity > 0 && widget.opacity < 1),
    );
    expect(pageFade, findsOneWidget);
    await tester.pumpAndSettle();
    expect(pageFade, findsNothing);
  });

  testWidgets('entering Android phone layout settles an in-flight tab switch',
      (tester) async {
    await _pumpShell(tester, const Size(1280, 844),
        platform: TargetPlatform.android);
    await tester.tap(_navigationItem(tester, '发现'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final destination = tester.state(find.byType(PlaylistsView));
    tester.view.physicalSize = const Size(390, 844);
    await tester.pump();
    expect(find.byType(DiscoverView), findsNothing);
    expect(tester.getTopLeft(find.byType(PlaylistsView)).dx, 0);
    expect(tester.state(find.byType(PlaylistsView)), same(destination));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'Android profile library gateway selects the retained library tab',
      (tester) async {
    await _pumpShell(tester, const Size(390, 844),
        platform: TargetPlatform.android);
    await tester.tap(_navigationItem(tester, '资料库'));
    await tester.pumpAndSettle();
    final library = tester.state(find.byType(LibraryView));
    await tester.tap(_navigationItem(tester, '我的'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('打开资料库'), 200,
        scrollable: find
            .descendant(
                of: find.byType(ProfileView), matching: find.byType(Scrollable))
            .first);
    await Scrollable.ensureVisible(tester.element(find.text('打开资料库')),
        alignment: .5);
    await tester.pumpAndSettle();
    expect(find.text('打开资料库').hitTestable(), findsOneWidget);
    await tester.tap(find.text('打开资料库').hitTestable());
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(LibraryView)), same(library));
    expect(find.byTooltip('返回'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android mini player fits above navigation and opens its player',
      (tester) async {
    await _pumpShell(tester, const Size(363.4, 792),
        platform: TargetPlatform.android);
    final player =
        tester.element(find.byType(HomeShell)).read<PlayerController>();
    final dock = find.byKey(const ValueKey('mobile-mini-player-surface'));
    final nav = find.byKey(const ValueKey('mobile-bottom-nav-surface'));
    expect(find.descendant(of: dock, matching: find.byType(GProgressBar)),
        findsNothing);
    expect(tester.getSize(dock).height, closeTo(50.6, .1));
    expect(tester.getRect(dock).bottom,
        lessThanOrEqualTo(tester.getRect(nav).top));
    expect(
        tester
            .getSize(find.byKey(const ValueKey('mobile-mini-player-artwork')))
            .width,
        closeTo(36, .1));
    final play = find.descendant(of: dock, matching: find.byTooltip('播放'));
    await tester.tap(play);
    await tester.pumpAndSettle();
    expect(player.playing, isTrue);
    expect(find.byType(PlayerView), findsNothing);
    await tester.tap(find.descendant(of: dock, matching: find.byTooltip('暂停')));
    await tester.pumpAndSettle();
    expect(player.playing, isFalse);
    await tester.tap(find.byKey(const ValueKey('mobile-mini-player-artwork')));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerView), findsOneWidget);
    await tester.tap(find.byTooltip('播放队列'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭播放队列'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android short landscape dock leaves room for music content',
      (tester) async {
    await _pumpShell(tester, const Size(780, 390),
        platform: TargetPlatform.android);
    final dock = find.byKey(const ValueKey('android-music-dock'));
    final mini = find.byKey(const ValueKey('mobile-mini-player-surface'));
    final nav = find.byKey(const ValueKey('mobile-bottom-nav-surface'));
    expect(tester.getSize(dock).height, lessThanOrEqualTo(100));
    expect(tester.getCenter(mini).dy, closeTo(tester.getCenter(nav).dy, 1));
    expect(tester.getRect(mini).right,
        lessThanOrEqualTo(tester.getRect(nav).left));
    await tester.tap(_navigationItem(tester, '资料库'));
    await tester.pumpAndSettle();
    expect(find.byType(LibraryView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'car mode switches presentation without replacing player or shell',
      (tester) async {
    await _pumpShell(tester, const Size(800, 480),
        platform: TargetPlatform.android);
    final element = tester.element(find.byType(HomeShell));
    final player = element.read<PlayerController>();
    final settings = element.read<SettingsController>();
    final shell = tester.state(find.byType(HomeShell));
    await settings.setCarModeEnabled(true);
    await tester.pumpAndSettle();
    expect(find.byType(CarHomeView), findsOneWidget);
    expect(tester.element(find.byType(CarHomeView)).read<PlayerController>(),
        same(player));
    await tester.tap(find.byKey(const ValueKey('car-exit')));
    await tester.pumpAndSettle();
    expect(find.byType(CarHomeView), findsNothing);
    expect(tester.state(find.byType(HomeShell)), same(shell));
    expect(element.read<PlayerController>(), same(player));
    expect(player.current, isNotNull);
  });

  testWidgets(
      'Android dock preserves navigation with reduced motion and legacy quality',
      (tester) async {
    await _pumpShell(tester, const Size(390, 844),
        platform: TargetPlatform.android);
    final settings =
        tester.element(find.byType(HomeShell)).read<SettingsController>();
    await settings.setGlassQuality('smooth');
    await settings.setReduceMotion(true);
    await tester.pumpAndSettle();
    final dock = find.byKey(const ValueKey('android-music-dock'));
    expect(dock, findsOneWidget);
    final originalDock = tester.element(dock);
    expect(tester.getRect(find.byType(DiscoverView)).bottom,
        greaterThanOrEqualTo(tester.getRect(dock).bottom));
    await tester.tap(_navigationItem(tester, '我的'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(find.byType(ProfileView), findsOneWidget);
    expect(tester.element(dock), same(originalDock));
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing the dock on resize returns its space to content',
      (tester) async {
    await _pumpShell(tester, const Size(1280, 800));
    await tester.tap(find.byTooltip('歌词'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(DiscoverView)).width,
        greaterThanOrEqualTo(560));

    tester.view.physicalSize = const Size(900, 700);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(DiscoverView)).width,
        greaterThanOrEqualTo(560));
    tester.view.physicalSize = const Size(700, 700);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(DiscoverView)).width, 700);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile library restores a dedicated tab with six real entries',
      (tester) async {
    await _pumpShell(tester, const Size(390, 844));
    final navigation = find.byKey(const ValueKey('mobile-bottom-nav-surface'));
    expect(find.descendant(of: navigation, matching: find.text('资料库')),
        findsWidgets);
    Finder visibleTab(String label) => find
        .descendant(of: navigation, matching: find.text(label))
        .hitTestable()
        .first;
    await tester.tap(visibleTab('资料库'));
    await tester.pumpAndSettle();
    expect(find.byType(LibraryView), findsOneWidget);
    for (final label in ['本地音乐', '收藏的歌单', '创建的歌单', '喜欢的音乐', '播放历史', '下载的音乐']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(visibleTab('我的'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileView), findsOneWidget);
    for (final label in ['喜欢的音乐', '我的歌单', '收藏的歌单', '播放历史', '下载管理']) {
      expect(
          find.descendant(
              of: find.byType(ProfileView), matching: find.text(label)),
          findsOneWidget);
    }
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(navigation, findsNothing);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('desktop-sidebar-panel')),
            matching: find.text('资料库')),
        findsOneWidget);
    expect(find.byType(ProfileView), findsOneWidget);
    await tester.tap(_navigationItem(tester, '发现'));
    await tester.pumpAndSettle();
    expect(find.byKey(const PageStorageKey('desktop-discover-scroll')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets(
        'search source changes preserve home and discover at ${size.width}',
        (tester) async {
      await _pumpShell(tester, size);
      final home = find.byWidgetPredicate(
        (widget) => widget is DiscoverView && !widget.desktopDiscovery,
        skipOffstage: false,
      );
      final homeState = tester.state(home);
      await tester.tap(_navigationItem(tester, '发现'));
      await tester.pumpAndSettle();
      final discover = size.width < 900
          ? find.byType(PlaylistsView, skipOffstage: false)
          : find.byWidgetPredicate(
              (widget) => widget is DiscoverView && widget.desktopDiscovery,
              skipOffstage: false,
            );
      final discoverState = tester.state(discover);
      if (size.width < 900) {
        await tester.tap(_navigationItem(tester, '首页'));
        await tester.pumpAndSettle();
        await tester.tap(_navigationItem(tester, '搜索'));
      } else {
        await tester.tap(find.byKey(const ValueKey('sidebar_search_control')));
      }
      await tester.pumpAndSettle();
      final settings =
          tester.element(find.byType(HomeShell)).read<SettingsController>();
      await tester.pumpAndSettle();
      final picker = find.byKey(const ValueKey('search-source-picker'));
      if (picker.evaluate().isNotEmpty) {
        await tester.tap(picker);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('search_source_qq')));
      await tester.pumpAndSettle();

      expect(settings.source, 'netease',
          reason: 'Searching another provider must not change browsing.');
      await tester.tap(_navigationItem(tester, '首页'));
      await tester.pumpAndSettle();
      expect(tester.state(home), same(homeState));
      await tester.tap(_navigationItem(tester, '发现'));
      await tester.pumpAndSettle();
      expect(tester.state(discover), same(discoverState));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('switching tabs removes focus from the hidden search input',
      (tester) async {
    await _pumpShell(tester, const Size(390, 844));
    await tester.tap(_navigationItem(tester, '搜索'));
    await tester.pumpAndSettle();
    final searchField = find.descendant(
      of: find.byType(SearchView),
      matching: find.byType(TextField),
    );
    await tester.tap(searchField);
    await tester.pump();
    final input = tester.widget<EditableText>(find.byType(EditableText));
    expect(input.focusNode.hasFocus, isTrue);
    await tester.tap(_navigationItem(tester, '首页'));
    await tester.pumpAndSettle();
    expect(input.focusNode.hasFocus, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('macOS sidebar and floating transport match the 1280 window',
      (tester) async {
    await _pumpShell(tester, const Size(1280, 800),
        platform: TargetPlatform.macOS);
    final bar = find.byKey(const ValueKey('desktop-mini-player-surface'));
    expect(tester.getRect(bar), const Rect.fromLTWH(298, 714, 920, 68));
    expect(find.ancestor(of: bar, matching: find.byType(BackdropFilter)),
        findsOneWidget);
    final timeline =
        find.descendant(of: bar, matching: find.byType(GProgressBar));
    expect(tester.getCenter(timeline).dy, closeTo(764, 1));
    expect(
        tester.getCenter(find.byKey(const ValueKey('sidebar_search_control'))),
        const Offset(118, 61));
    expect(tester.getCenter(find.byTooltip('收起侧栏')).dx, 86);
    await tester.tap(find.byTooltip('收起侧栏'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(bar).dx, 640);
    await tester.tap(find.byTooltip('展开侧栏'));
    await tester.pumpAndSettle();
    for (final width in [1110.0, 1084.0, 840.0]) {
      tester.view.physicalSize = Size(width, 700);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'library order changes through the drag handle, persists and resets',
      (tester) async {
    await _pumpShell(tester, const Size(1280, 800));
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '外观与显示'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('资料库分类顺序'));
    await tester.pumpAndSettle();
    expect(find.text('首排'), findsNWidgets(2));
    final first = find.byKey(const ValueKey(LibraryCategory.local));
    expect(tester.getTopLeft(first), const Offset(580, 158));
    expect(tester.getSize(first).height, 54);
    final handle = find.byKey(const ValueKey('category-handle-local'));
    final gesture = await tester.startGesture(tester.getCenter(handle),
        kind: ui.PointerDeviceKind.mouse);
    await tester.pump();
    await gesture.moveBy(const Offset(0, 8));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(0, 25));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
        tester
            .element(find.byType(HomeShell))
            .read<SettingsController>()
            .libraryOrder
            .first,
        LibraryCategory.saved);
    final saved = SettingsController();
    addTearDown(saved.dispose);
    await saved.load();
    expect(saved.libraryOrder.first, LibraryCategory.saved);
    final sidebar = find.byKey(const ValueKey('desktop-sidebar-panel'));
    double position(String title) => tester
        .getCenter(find.descendant(of: sidebar, matching: find.text(title)))
        .dy;
    expect(position('收藏的歌单'), lessThan(position('本地音乐')));
    await tester.tap(find.text('还原'));
    await tester.pumpAndSettle();
    expect(position('本地音乐'), lessThan(position('收藏的歌单')));
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('本地音乐优先'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('macOS shortcuts open settings and toggle the desktop panels',
      (tester) async {
    await _pumpShell(tester, const Size(1280, 800),
        platform: TargetPlatform.macOS);
    Future<void> command(LogicalKeyboardKey key,
        {LogicalKeyboardKey? modifier}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
      if (modifier != null) await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(key);
      if (modifier != null) await tester.sendKeyUpEvent(modifier);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
      await tester.pumpAndSettle();
    }

    await command(LogicalKeyboardKey.digit3);
    expect(find.text('播放与音质'), findsOneWidget);
    await command(LogicalKeyboardKey.keyU, modifier: LogicalKeyboardKey.alt);
    expect(
        find.byKey(const ValueKey('desktop-floating-panel')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('desktop-floating-panel')), findsNothing);
    await command(LogicalKeyboardKey.comma);
    expect(find.text('关闭窗口时'), findsOneWidget);
    expect(find.text('播放与音质'), findsOneWidget);
    await command(LogicalKeyboardKey.digit1);
    expect(find.text('关闭窗口时'), findsNothing);
    await command(LogicalKeyboardKey.comma);
    expect(find.text('关闭窗口时'), findsOneWidget);
    expect(find.text('桌面体验'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop search shortcut opens and focuses the search field',
      (tester) async {
    await _pumpShell(tester, const Size(1280, 800));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    expect(find.byType(SearchView), findsOneWidget);
    final input = tester.widget<EditableText>(find.descendant(
      of: find.byType(SearchView),
      matching: find.byType(EditableText),
    ));
    expect(input.focusNode.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('playback shortcuts leave text caret and selection keys intact',
      (tester) async {
    await _pumpShell(tester, const Size(1280, 800));
    await tester.tap(find.byKey(const ValueKey('sidebar_search_control')));
    await tester.pumpAndSettle();
    final field = find.descendant(
        of: find.byType(SearchView), matching: find.byType(TextField));
    await tester.enterText(field, 'abcd');
    final controller = tester.widget<TextField>(field).controller!;
    controller.selection = const TextSelection.collapsed(offset: 3);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(controller.selection, const TextSelection.collapsed(offset: 2));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pump();
    expect(controller.selection,
        const TextSelection(baseOffset: 2, extentOffset: 1));
    final player = Provider.of<PlayerController>(
        tester.element(find.byType(SearchView)),
        listen: false) as _CurrentSongPlayer;
    expect(player.seekCount, 0);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'search shortcut reveals the field above a preserved detail route',
      (tester) async {
    await _pumpShell(tester, const Size(1280, 800));
    await tester.tap(find.byKey(const ValueKey('sidebar_search_control')));
    await tester.pumpAndSettle();
    final searchContext = tester.element(find.byType(SearchView));
    Navigator.of(searchContext).push<void>(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('搜索详情页')),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页').first);
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();

    expect(find.text('搜索详情页'), findsNothing);
    expect(find.byType(SearchView), findsOneWidget);
    final input = tester.widget<EditableText>(find.descendant(
        of: find.byType(SearchView), matching: find.byType(EditableText)));
    expect(input.focusNode.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'focused progress keeps modified app playback shortcuts available',
      (tester) async {
    await _pumpShell(tester, const Size(1280, 800));
    final player = Provider.of<PlayerController>(
        tester.element(find.byType(HomeShell)),
        listen: false) as _CurrentSongPlayer;
    await tester.tap(find.bySemanticsLabel('播放进度'));
    await tester.pumpAndSettle();
    final initialSeekCount = player.seekCount;
    expect(initialSeekCount, 1);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'playback-progress');

    for (final modifier in [
      LogicalKeyboardKey.control,
      LogicalKeyboardKey.meta,
    ]) {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(modifier);
      await tester.pump();
    }
    expect(player.nextCount, 2);
    expect(player.seekCount, initialSeekCount);

    final initialPosition = player.position;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pump();
    expect(player.position, initialPosition + const Duration(seconds: 30));
    expect(tester.takeException(), isNull);
  });

  testWidgets('history receives activation changes without losing its state',
      (tester) async {
    await _pumpShell(tester, const Size(1280, 800),
        authOverride: _SignedInAuth());
    await tester.tap(find.text('播放历史').first);
    await tester.pumpAndSettle();
    final history = find.byType(UserLibraryView, skipOffstage: false);
    final historyState = tester.state(history);
    expect(tester.widget<UserLibraryView>(history).active, isTrue);
    await tester.tap(find.text('首页').first);
    await tester.pumpAndSettle();
    expect(tester.widget<UserLibraryView>(history).active, isFalse);
    await tester.tap(find.text('播放历史').first);
    await tester.pumpAndSettle();
    expect(tester.widget<UserLibraryView>(history).active, isTrue);
    expect(tester.state(history), same(historyState));
    expect(tester.takeException(), isNull);
  });

  testWidgets('rotating credentials preserves the current account page state',
      (tester) async {
    final auth = _SignedInAuth();
    await _pumpShell(tester, const Size(1280, 800), authOverride: auth);
    await tester.tap(find.text('播放历史').first);
    await tester.pumpAndSettle();
    final history = find.byType(UserLibraryView);
    final state = tester.state(history);
    auth.rotateToken();
    await tester.pumpAndSettle();

    expect(tester.state(history), same(state));
    expect(tester.widget<UserLibraryView>(history).active, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search input survives moving between desktop and mobile layouts',
      (tester) async {
    await _pumpShell(tester, const Size(1280, 800));
    await tester.tap(find.byKey(const ValueKey('sidebar_search_control')));
    await tester.pumpAndSettle();
    final field = find.descendant(
        of: find.byType(SearchView), matching: find.byType(TextField));
    await tester.enterText(field, '保存搜索状态');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    for (final width in [700.0, 1280.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, '保存搜索状态');
      expect(tester.takeException(), isNull);
    }
  });
}

Future<void> _pumpShell(WidgetTester tester, Size size,
    {AuthController? authOverride,
    TargetPlatform platform = TargetPlatform.windows}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final settings = SettingsController();
  final player = _CurrentSongPlayer(settings);
  final auth = authOverride ?? AuthController();
  final timer = SleepTimer();
  final library = CarMediaLibrary(
      auth: auth,
      player: player,
      settings: settings,
      downloads: SongDownloadService.instance);
  addTearDown(library.dispose);
  final desktop = DesktopIntegrationService(settings: settings, player: player);
  addTearDown(settings.dispose);
  addTearDown(player.dispose);
  addTearDown(auth.dispose);
  addTearDown(timer.dispose);
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<SettingsController>.value(value: settings),
      ChangeNotifierProvider<PlayerController>.value(value: player),
      ChangeNotifierProvider<AuthController>.value(value: auth),
      ChangeNotifierProvider<CarMediaLibrary>.value(value: library),
      ChangeNotifierProvider<SleepTimer>.value(value: timer),
      ChangeNotifierProvider<DesktopIntegrationService>.value(value: desktop),
    ],
    child: MaterialApp(
      theme: AppTheme.forAccent('forestGreen', dark: false)
          .data
          .copyWith(platform: platform),
      home: const RepaintBoundary(
          key: ValueKey('shell-capture'), child: HomeShell()),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<ui.Color> _topPixel(WidgetTester tester) async {
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('shell-capture')));
  return (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final offset = (8 * image.width + 195) * 4;
    final color = ui.Color.fromARGB(
        bytes.getUint8(offset + 3),
        bytes.getUint8(offset),
        bytes.getUint8(offset + 1),
        bytes.getUint8(offset + 2));
    image.dispose();
    return color;
  }))!;
}

class _SignedInAuth extends AuthController {
  String _testToken = 'history-test-session';
  @override
  String get token => _testToken;
  @override
  bool get isLoggedIn => true;

  void rotateToken() {
    _testToken = 'refreshed-history-test-session';
    notifyListeners();
  }
}

class _CurrentSongPlayer extends PlayerController {
  _CurrentSongPlayer(SettingsController settings) : super(settings: settings);
  int seekCount = 0;
  int nextCount = 0;
  Duration _position = Duration.zero;
  Duration? _duration = const Duration(minutes: 3);
  String _trackId = 'responsive-preview';
  final _positions = StreamController<Duration>.broadcast();
  bool _playing = false;

  @override
  Stream<Duration> get positionStream => _positions.stream;

  void changeTrack() {
    _position = Duration.zero;
    _duration = null;
    _trackId = 'unknown-duration';
    notifyListeners();
    _positions.add(_position);
  }

  @override
  void dispose() {
    unawaited(_positions.close());
    super.dispose();
  }

  @override
  Duration get position => _position;

  @override
  Duration? get duration => _duration;

  @override
  Future<void> seek(Duration position) async {
    seekCount++;
    _position = position;
    notifyListeners();
    _positions.add(_position);
  }

  @override
  Future<void> next({bool smooth = false}) async => nextCount++;

  @override
  Song get current => Song(
        id: _trackId,
        name: '继续聆听',
        source: 'netease',
        artists: const [Artist(id: 1, name: '柒伍壹壹')],
        album: const Album(id: 1, name: '音乐时光'),
        durationMs: 180000,
      );

  @override
  bool get playing => _playing;

  @override
  Future<void> togglePlay() async {
    _playing = !_playing;
    notifyListeners();
  }
}

Finder _navigationItem(WidgetTester tester, String label) {
  final tooltip = find.byTooltip(
      label == '首页' && tester.view.physicalSize.width < 900 ? '探索' : label);
  return tooltip.evaluate().isNotEmpty
      ? tooltip.first
      : find
          .text(label == '首页' && tester.view.physicalSize.width < 900
              ? '探索'
              : label)
          .last;
}
