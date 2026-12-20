// Offline layout fixtures. To export review PNGs, run this test with
// --dart-define=DUCKMUSIC_EXPORT_QA=true and
// --dart-define=DUCKMUSIC_QA_FONT=/absolute/path/to/a/Chinese/font.ttf.
// Fixtures never sign in to a real account or call the production service.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:duck_music/core/api/api_client.dart';
import 'package:duck_music/core/api/music_api.dart';
import 'package:duck_music/core/api/qishui_api.dart';
import 'package:duck_music/features/settings/qishui_account_view.dart';
import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/core/models/playlist.dart';
import 'package:duck_music/core/player/player_controller.dart';
import 'package:duck_music/core/services/desktop_integration_service.dart';
import 'package:duck_music/core/services/sleep_timer.dart';
import 'package:duck_music/core/services/song_download_service.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/settings/lyric_appearance.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/home/home_shell.dart';
import 'package:duck_music/features/library/library_view.dart';
import 'package:duck_music/features/library/downloads_view.dart';
import 'package:duck_music/features/library/local_music_view.dart';
import 'package:duck_music/features/discover/discover_view.dart';
import 'package:duck_music/features/player/player_view.dart';
import 'package:duck_music/features/playlists/playlist_detail_view.dart';
import 'package:duck_music/features/profile/user_library_view.dart';
import 'package:duck_music/features/profile/profile_view.dart';
import 'package:duck_music/features/profile/user_playlists_view.dart';
import 'package:duck_music/features/search/artist_names_link.dart';
import 'package:duck_music/features/settings/settings_view.dart';
import 'package:duck_music/features/settings/lyric_settings_view.dart';
import 'package:duck_music/widgets/async_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:duck_music/core/services/local_music_service.dart';

const _exportImages = bool.fromEnvironment('DUCKMUSIC_EXPORT_QA');
const _fontPath = String.fromEnvironment('DUCKMUSIC_QA_FONT');
const _exportDirectory = String.fromEnvironment('DUCKMUSIC_QA_DIRECTORY',
    defaultValue: 'build/qa/production-readiness');
const _captureKey = ValueKey('production-qa-capture');

void main() {
  setUpAll(() async {
    http.runWithClient(() => ApiClient.instance, () => MockClient(_respond));
    if (_exportImages && _fontPath.isNotEmpty) {
      final font = File(_fontPath).readAsBytes().then(ByteData.sublistView);
      await (FontLoader('DuckMusicQA')..addFont(font)).load();
      await (FontLoader('MaterialIcons')
            ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
          .load();
      await (FontLoader('packages/cupertino_icons/CupertinoIcons')
            ..addFont(rootBundle
                .load('packages/cupertino_icons/assets/CupertinoIcons.ttf')))
          .load();
    }
  });
  setUp(() => SharedPreferences.setMockInitialValues(const {}));

  for (final fixture in [
    (
      name: 'black-account-dark',
      size: const Size(390, 844),
      dark: true,
      scale: 1.0,
      bound: false
    ),
    (
      name: 'black-account-light',
      size: const Size(390, 844),
      dark: false,
      scale: 1.0,
      bound: true
    ),
    (
      name: 'black-account-large-text',
      size: const Size(320, 700),
      dark: true,
      scale: 2.0,
      bound: true
    ),
  ]) {
    testWidgets('visual QA ${fixture.name}', (tester) async {
      final api = QishuiApi(
          client: ApiClient.forTesting(MockClient((_) async => http.Response(
              jsonEncode({
                'code': 0,
                'data': {
                  'bound': fixture.bound,
                  'status': fixture.bound ? 'bound' : 'unbound',
                  if (fixture.bound) 'nickname': '音乐爱好者',
                  'vip': false
                }
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'}))));
      await _pump(tester,
          size: fixture.size,
          scale: fixture.scale,
          dark: fixture.dark,
          child: QishuiAccountView(api: api));
      await _verifyAndCapture(tester, fixture.name);
      expect(find.text('使用抖音扫码绑定汽水账号。绑定后可使用个人音乐漫游；授权过期时可刷新或重新扫码。'),
          findsOneWidget);
      expect(find.text(fixture.bound ? '重新扫码绑定' : '获取授权二维码'), findsOneWidget);
    });
  }

  testWidgets('visual QA independent home sections', (tester) async {
    final daily = Completer<List<Song>>();
    await _pump(tester,
        size: const Size(390, 844),
        child: DiscoverView(api: _PartialDiscoverApi(daily.future)));
    final scrollable = find
        .byWidgetPredicate((widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down)
        .first;
    final playlist = find.text('日落以后');
    await tester.scrollUntilVisible(playlist, 180, scrollable: scrollable);
    await Scrollable.ensureVisible(tester.element(playlist), alignment: .5);
    await tester.pumpAndSettle();
    expect(playlist.hitTestable(), findsOneWidget);
    await _verifyAndCapture(tester, 'home-playlists-ready');
    daily.completeError(StateError('offline fixture'));
    await tester.pumpAndSettle();
    final retry = find.text('重试专属精选');
    await tester.scrollUntilVisible(retry, -180, scrollable: scrollable);
    await Scrollable.ensureVisible(tester.element(retry), alignment: .5);
    await tester.pumpAndSettle();
    expect(retry.hitTestable(), findsOneWidget);
    await _verifyAndCapture(tester, 'home-featured-error');
  });

  for (final fixture in [
    (name: 'my-playlists-phone', size: const Size(390, 844), macOS: false),
    (name: 'my-playlists-mac-compact', size: const Size(700, 700), macOS: true),
    (name: 'my-playlists-desktop', size: const Size(1440, 900), macOS: true),
  ]) {
    testWidgets('visual QA ${fixture.name}', (tester) async {
      await _pump(tester,
          size: fixture.size,
          platform:
              fixture.macOS ? TargetPlatform.macOS : TargetPlatform.android,
          child: const HomeShell());
      if (fixture.macOS) {
        await tester.tap(fixture.size.width > 1000
            ? find.text('音乐爱好者').last
            : find.text('我的').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('我的歌单').last);
      } else {
        await tester.tap(find.byTooltip('资料库'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('创建的歌单'));
      }
      await tester.pumpAndSettle();
      expect(find.text('下班后的慢时光'), findsWidgets);
      if (fixture.size.width > 1000) {
        await tester.tap(find.byTooltip('歌词'));
        await tester.pumpAndSettle();
      }
      await _verifyAndCapture(tester, fixture.name);
      if (fixture.size.width > 1000) {
        await tester.tap(find.text('下班后的慢时光').first);
        await tester.pumpAndSettle();
        expect(find.byType(UserLibraryView), findsOneWidget);
        await tester.tap(find.byTooltip('返回'));
        await tester.pumpAndSettle();
        expect(find.byType(ProfileView), findsOneWidget);
      }
    });
  }

  testWidgets('visual QA six library destinations from the phone shell',
      (tester) async {
    _emptyPersonalLibrary = true;
    addTearDown(() => _emptyPersonalLibrary = false);
    final temp = Directory.systemTemp.createTempSync('duck-library-qa');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => temp.path);
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      temp.deleteSync(recursive: true);
    });
    await tester.runAsync(LocalMusicService.instance.initialize);
    await _pump(tester,
        size: const Size(390, 844),
        dark: true,
        child: ChangeNotifierProvider.value(
            value: SongDownloadService.instance, child: const HomeShell()));
    final libraryTab = find.descendant(
        of: find.byKey(const ValueKey('mobile-bottom-nav-surface')),
        matching: find.text('资料库'));
    await tester.tap(libraryTab);
    await tester.pumpAndSettle();
    final destinations = [
      ('本地音乐', LocalMusicView, 'local'),
      ('收藏的歌单', UserPlaylistsView, 'favorite-playlists'),
      ('创建的歌单', UserPlaylistsView, 'created-playlists'),
      ('喜欢的音乐', UserLibraryView, 'favorites'),
      ('播放历史', UserLibraryView, 'history'),
      ('下载的音乐', DownloadsView, 'downloads'),
    ];
    for (final (label, pageType, name) in destinations) {
      final entry = find.descendant(
          of: find.byType(LibraryView), matching: find.text(label));
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      if (name != 'local') {
        await tester.pumpAndSettle();
      }
      final destination = find.byType(pageType);
      expect(destination, findsOneWidget, reason: label);
      if (pageType == UserPlaylistsView) {
        expect(
            tester.widget<UserPlaylistsView>(destination).filter,
            name == 'created-playlists'
                ? UserPlaylistFilter.owned
                : UserPlaylistFilter.favorites);
      } else if (pageType == UserLibraryView) {
        expect(
            tester.widget<UserLibraryView>(destination).kind,
            name == 'favorites'
                ? UserLibraryKind.favorites
                : UserLibraryKind.history);
      }
      if (name == 'favorite-playlists') {
        final inPage = find.descendant(
            of: find.byType(UserPlaylistsView),
            matching: find.byType(Scaffold));
        expect(inPage, findsOneWidget);
        final scope = find.descendant(
            of: find.byType(UserPlaylistsView),
            matching: find.byType(CustomScrollView));
        expect(scope, findsOneWidget);
        expect(find.descendant(of: scope, matching: find.text('收藏的歌单')),
            findsNothing);
        expect(find.descendant(of: scope, matching: find.text('日落收藏夹')),
            findsOneWidget);
        expect(find.descendant(of: scope, matching: find.text('收藏自日推的慢歌')),
            findsOneWidget);
        expect(find.descendant(of: scope, matching: find.text('36 首歌曲')),
            findsNothing);
        expect(find.descendant(of: scope, matching: find.byTooltip('歌单操作')),
            findsOneWidget);
        expect(find.descendant(of: scope, matching: find.byTooltip('删除歌单')),
            findsNothing);
        expect(
            find.descendant(
                of: scope,
                matching: find.byWidgetPredicate(
                    (widget) => widget is AsyncCover && widget.size == 54)),
            findsOneWidget);
      }
      expect(libraryTab, findsOneWidget);
      if (name == 'created-playlists') {
        expect(find.text('还没有创建歌单'), findsOneWidget);
      }
      if (name == 'favorites') expect(find.text('还没有喜欢的音乐'), findsOneWidget);
      if (pageType == UserPlaylistsView) {
        expect(find.descendant(of: destination, matching: find.text(label)),
            findsOneWidget);
        expect(find.byTooltip(name == 'created-playlists' ? '新建歌单' : '导入歌单链接'),
            findsOneWidget);
      }
      if (name == 'history') {
        expect(find.text('3 首歌曲 · 累计播放 6 次'), findsOneWidget);
      }
      if (name == 'local') {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
        expect(find.text('导入设备上的音乐文件'), findsOneWidget);
      }
      await _verifyAndCapture(tester, 'library-$name');
      if (pageType != UserPlaylistsView) {
        expect(find.byKey(const ValueKey('collection-tools')), findsOneWidget);
        await tester.tap(find.byTooltip('排序'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('按歌手'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('搜索歌曲'));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);
        await tester.tap(find.byTooltip('关闭搜索'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      expect(find.byType(LibraryView), findsOneWidget);
    }
  });

  for (final dark in [false, true]) {
    testWidgets('visual QA secondary pages dark=$dark', (tester) async {
      final mode = dark ? 'dark' : 'light';
      await _pump(tester,
          size: const Size(390, 844),
          dark: dark,
          child: const UserPlaylistsView());
      await _verifyAndCapture(tester, 'playlist-directory-$mode');
      await tester.tap(find.byTooltip('管理歌单'));
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'playlist-directory-selection-$mode');
    });

    testWidgets('visual QA phone primary pages ${dark ? 'dark' : 'light'}',
        (tester) async {
      await _pump(tester,
          size: const Size(390, 844), dark: dark, child: const HomeShell());
      final mode = dark ? 'dark' : 'light';
      await _verifyAndCapture(tester, 'home-phone-$mode');
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'search-phone-$mode');
      await tester.enterText(find.byType(TextField).last, '晚风');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'search-results-phone-$mode');
      await tester.tap(find.byTooltip('更多：晚风轻轻').first);
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'song-menu-phone-$mode');
      await tester.tapAt(const Offset(2, 80));
      await tester.pumpAndSettle();
      await tester.tap(find.text('资料库').last);
      await tester.pumpAndSettle();
      expect(find.byType(LibraryView), findsOneWidget);
      await _verifyAndCapture(tester, 'library-phone-$mode');
      await tester.tap(find.text('我的').last);
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'profile-phone-$mode');
      final appearanceSettings = find.text('外观与显示');
      await tester.scrollUntilVisible(appearanceSettings, 180,
          scrollable: find
              .descendant(
                  of: find.byType(ProfileView),
                  matching: find.byWidgetPredicate((widget) =>
                      widget is Scrollable &&
                      widget.axisDirection == AxisDirection.down))
              .first);
      await Scrollable.ensureVisible(tester.element(appearanceSettings),
          alignment: .5);
      await tester.pumpAndSettle();
      expect(appearanceSettings.hitTestable(), findsOneWidget);
      await tester.tap(appearanceSettings.hitTestable());
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'settings-phone-$mode');
    });
  }

  testWidgets('visual QA home and library with large text', (tester) async {
    await _pump(tester,
        size: const Size(320, 700), scale: 2, child: const HomeShell());
    await _verifyAndCapture(tester, 'home-small-large-text');
    await tester.tap(find.byTooltip('资料库'));
    await tester.pumpAndSettle();
    await _verifyAndCapture(tester, 'library-small-large-text');
  });

  for (final fixture in [
    (name: 'small', size: const Size(320, 700)),
    (name: 'landscape', size: const Size(780, 390)),
  ]) {
    testWidgets('visual QA redesigned Android ${fixture.name}', (tester) async {
      await _pump(tester, size: fixture.size, child: const HomeShell());
      await _verifyAndCapture(tester, 'home-${fixture.name}');
      await tester.tap(find.byTooltip('资料库'));
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'library-${fixture.name}');
      await tester.tap(find.byTooltip('我的'));
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'profile-${fixture.name}');
    });
  }

  testWidgets('visual QA desktop search results', (tester) async {
    await _pump(tester,
        size: const Size(1440, 900),
        platform: TargetPlatform.macOS,
        child: const HomeShell());
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '晚风');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(find.text('晚风轻轻'), findsWidgets);
    await _verifyAndCapture(tester, 'search-desktop');
  });

  testWidgets('visual QA search in a short landscape shell', (tester) async {
    await _pump(tester,
        size: const Size(812, 375), scale: 1.5, child: const HomeShell());
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '晚风');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await _verifyAndCapture(tester, 'search-landscape');
    final result = find.text('留一点时间给自己');
    final viewport =
        tester.getRect(find.byKey(const ValueKey('search-results-scroll')));
    final dock =
        tester.getRect(find.byKey(const ValueKey('android-navigation-rail')));
    // The viewport extends behind the dock. Start the swipe in the exposed
    // part of the list, below the search controls and above the dock.
    final start = Offset(viewport.center.dx, dock.top - 12);
    for (var swipe = 0;
        swipe < 12 && result.hitTestable().evaluate().isEmpty;
        swipe++) {
      await tester.dragFrom(start, const Offset(0, -100));
      await tester.pumpAndSettle();
    }
    expect(result.hitTestable(), findsOneWidget);
    await _verifyAndCapture(tester, 'search-landscape-results');
  });

  for (final fixture in [
    (
      name: 'player-phone-light',
      size: const Size(390, 844),
      scale: 1.0,
      dark: false
    ),
    (name: 'player-phone', size: const Size(390, 844), scale: 1.0, dark: true),
    (
      name: 'player-small-light',
      size: const Size(320, 700),
      scale: 2.0,
      dark: false
    ),
    (
      name: 'player-small-large-text',
      size: const Size(320, 700),
      scale: 1.5,
      dark: true
    ),
    (
      name: 'player-landscape-light',
      size: const Size(812, 375),
      scale: 1.5,
      dark: false
    ),
    (
      name: 'player-landscape',
      size: const Size(812, 375),
      scale: 1.5,
      dark: true
    ),
  ]) {
    testWidgets('visual QA ${fixture.name}', (tester) async {
      await _pump(tester,
          size: fixture.size,
          dark: fixture.dark,
          scale: fixture.scale,
          child: const PlayerView());
      expect(find.byTooltip('播放'), findsOneWidget);
      await _verifyAndCapture(tester, fixture.name);
      if (fixture.name == 'player-phone') {
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await _verifyAndCapture(tester, 'player-more');
        await tester.ensureVisible(find.text('播放速度'));
        await tester.tap(find.text('播放速度'));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(FilledButton, '1.5×').hitTestable(),
            findsOneWidget);
        await _verifyAndCapture(tester, 'player-speed');
        await tester.tap(find.byTooltip('关闭速度选择'));
        await tester.pumpAndSettle();
      }
      final lyrics = find.bySemanticsLabel(RegExp(r'^(查看歌词|显示歌词)$'));
      await tester.ensureVisible(lyrics);
      await tester.pumpAndSettle();
      await tester.tap(lyrics.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('让晚风把心事带走'), findsOneWidget);
      await _verifyAndCapture(tester, '${fixture.name}-lyrics');
      if (fixture.name == 'player-phone') {
        await tester.drag(find.byType(ListView), const Offset(0, -100));
        await tester.pumpAndSettle();
        expect(find.text('回到当前'), findsOneWidget);
        await _verifyAndCapture(tester, '${fixture.name}-lyrics-browsing');
      }
    });
  }

  testWidgets('visual QA long artist chooser with large text', (tester) async {
    await _pump(tester, size: const Size(320, 700), scale: 2,
        child: Scaffold(body: Builder(builder: (context) {
      return TextButton(
        onPressed: () => openArtistInfo(context, artists: [
          for (var index = 1; index <= 12; index++)
            Artist(id: index, name: '合作歌手 $index'),
        ]),
        child: const Text('选择歌手'),
      );
    })));
    await tester.tap(find.text('选择歌手'));
    await tester.pumpAndSettle();
    await _verifyAndCapture(tester, 'artist-chooser-large-text');
  });

  for (final dark in [false, true]) {
    testWidgets('visual QA artist chooser from player dark=$dark',
        (tester) async {
      await _pump(tester, size: const Size(390, 844), dark: dark,
          child: Builder(builder: (context) {
        final appTheme = Theme.of(context);
        return Theme(
          data: appTheme.copyWith(
              colorScheme: appTheme.colorScheme.copyWith(
                  brightness: Brightness.dark,
                  onSurface: const Color(0xfff3f5fa))),
          child: Scaffold(
              body: Builder(
                  builder: (context) => TextButton(
                      onPressed: () => openArtistInfo(context, artists: const [
                            Artist(id: 1, name: '蔡依林', picUrl: ' '),
                            Artist(id: 2, name: '周杰伦', picUrl: ' '),
                          ]),
                      child: const Text('选择合作歌手')))),
        );
      }));
      await tester.tap(find.text('选择合作歌手'));
      await tester.pumpAndSettle();
      await _verifyAndCapture(
          tester, 'artist-chooser-${dark ? 'dark' : 'light'}');
    });
  }

  for (final fixture in [
    (name: 'playlist-phone', size: const Size(390, 844), scale: 1.0),
    (name: 'playlist-small-large-text', size: const Size(320, 700), scale: 1.5),
    (name: 'playlist-landscape', size: const Size(812, 375), scale: 1.5),
  ]) {
    testWidgets('visual QA ${fixture.name}', (tester) async {
      await _pump(tester,
          size: fixture.size,
          scale: fixture.scale,
          dark: true,
          child: PlaylistDetailView(
            playlist: Playlist(
                id: 42,
                name: '让音乐陪你度过每一个日落',
                creatorName: '城市漫游者',
                trackCount: 3),
            loader: () async => _songData.map(Song.fromV1).toList(),
          ));
      await _verifyAndCapture(tester, fixture.name);
    });
  }

  testWidgets('visual QA settings large text', (tester) async {
    await _pump(tester,
        size: const Size(390, 844), scale: 1.5, child: const SettingsView());
    for (final label in ['主题色', '液态玻璃质量', '减弱动态效果', '通知']) {
      expect(find.text(label), findsNothing);
    }
    expect(find.text('外观与显示'), findsOneWidget);
    expect(find.text('播放设置'), findsOneWidget);
    await _verifyAndCapture(tester, 'settings-large-text');
  });

  for (final dark in [false, true]) {
    testWidgets('visual QA lyric appearance dark=$dark', (tester) async {
      await _pump(tester,
          size: const Size(390, 844), dark: dark, child: const SettingsView());
      await tester.tap(find.text('播放设置'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('歌词显示'), 150);
      await tester.pumpAndSettle();
      await tester.tap(find.text('歌词显示'));
      await tester.pumpAndSettle();
      expect(find.byType(LyricSettingsView), findsOneWidget);
      await _verifyAndCapture(
          tester, 'lyric-appearance-${dark ? 'dark' : 'light'}');
    });
  }

  testWidgets('visual QA lyric appearance max size and large system text',
      (tester) async {
    await _pump(tester,
        size: const Size(320, 700), scale: 2, child: const LyricSettingsView());
    final settings = tester
        .element(find.byType(LyricSettingsView))
        .read<SettingsController>();
    await settings.setLyricFontSize(40);
    await settings.setLyricFontStyle(LyricFontStyle.soft);
    await tester.pumpAndSettle();
    await _verifyAndCapture(tester, 'lyric-appearance-large-preview');
    await tester.scrollUntilVisible(find.text('恢复默认'), 180);
    await tester.pumpAndSettle();
    await _verifyAndCapture(tester, 'lyric-appearance-large-controls');
  });

  for (final fixture in [
    (name: 'owned-playlist-phone', size: const Size(390, 844), scale: 1.0),
    (name: 'owned-playlist-large-text', size: const Size(320, 700), scale: 2.0),
  ]) {
    testWidgets('visual QA ${fixture.name}', (tester) async {
      await _pump(tester,
          size: fixture.size,
          scale: fixture.scale,
          dark: true,
          child: UserLibraryView(
            title: '下班后的慢时光',
            loader: () async => _songData.map(Song.fromV1).toList(),
            onRemove: (_) async {},
            onSync: () async {},
          ));
      await _verifyAndCapture(tester, fixture.name);
      await tester.ensureVisible(find.byTooltip('更多：晚风轻轻'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('更多：晚风轻轻'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('从歌单移除'));
      await tester.pumpAndSettle();
      expect(find.text('从歌单移除').hitTestable(), findsOneWidget);
      await _verifyAndCapture(
          tester,
          fixture.scale == 1
              ? 'owned-playlist-song-menu'
              : 'owned-menu-large-text');
    });
  }

  for (final dark in [false, true]) {
    testWidgets('visual QA owned playlist loading states dark=$dark',
        (tester) async {
      final initial = Completer<List<Song>>();
      final refresh = Completer<List<Song>>();
      var loads = 0;
      final mode = dark ? 'dark' : 'light';
      await _pump(tester,
          size: const Size(390, 844),
          dark: dark,
          child: UserLibraryView(
            title: '下班后的慢时光',
            loader: () => ++loads == 1 ? initial.future : refresh.future,
          ));
      await _verifyAndCapture(tester, 'owned-loading-$mode');
      initial.complete(_songData.map(Song.fromV1).toList());
      await tester.pumpAndSettle();
      final refreshDone = tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await tester.pump(const Duration(milliseconds: 200));
      await _verifyAndCapture(tester, 'owned-refreshing-$mode');
      refresh.completeError(StateError('offline fixture'));
      await refreshDone;
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'owned-refresh-error-$mode');
    });
  }
}

Future<void> _pump(WidgetTester tester,
    {required Size size,
    required Widget child,
    bool dark = false,
    double scale = 1,
    TargetPlatform platform = TargetPlatform.android}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  final settings = SettingsController();
  final player = _PreviewPlayer(settings);
  final auth = _PreviewAuth();
  final timer = SleepTimer();
  final desktop = DesktopIntegrationService(settings: settings, player: player);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    player.dispose();
    settings.dispose();
    auth.dispose();
    timer.dispose();
    desktop.dispose();
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });
  var theme = AppTheme.forAccent('inkBlue', dark: dark)
      .data
      .copyWith(platform: platform);
  if (_exportImages && _fontPath.isNotEmpty) {
    theme = theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: 'DuckMusicQA'),
        primaryTextTheme:
            theme.primaryTextTheme.apply(fontFamily: 'DuckMusicQA'));
  }
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<PlayerController>.value(value: player),
      ChangeNotifierProvider<SettingsController>.value(value: settings),
      ChangeNotifierProvider<AuthController>.value(value: auth),
      ChangeNotifierProvider<SleepTimer>.value(value: timer),
      ChangeNotifierProvider<DesktopIntegrationService>.value(value: desktop),
    ],
    child: MaterialApp(
      theme: theme,
      builder: (context, child) => RepaintBoundary(
        key: _captureKey,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            padding: platform == TargetPlatform.macOS
                ? EdgeInsets.zero
                : const EdgeInsets.only(top: 24, bottom: 24),
            viewPadding: platform == TargetPlatform.macOS
                ? EdgeInsets.zero
                : const EdgeInsets.only(top: 24, bottom: 24),
            disableAnimations: true,
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
      ),
      home: child,
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _verifyAndCapture(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull);
  if (!_exportImages) return;
  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(_captureKey));
  await tester.runAsync(() async {
    final frame = await boundary.toImage(pixelRatio: 1);
    try {
      final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
      final directory = Directory(_exportDirectory);
      await directory.create(recursive: true);
      await File('${directory.path}/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      frame.dispose();
    }
  });
}

class _PreviewAuth extends AuthController {
  @override
  String get token => 'offline-visual-fixture';
  @override
  String get username => '音乐爱好者';
  @override
  bool get isLoggedIn => true;
}

class _PartialDiscoverApi extends MusicApi {
  _PartialDiscoverApi(this.daily);
  final Future<List<Song>> daily;

  @override
  Future<List<Song>> getDailyRecommend({String source = 'netease'}) => daily;

  @override
  Future<List<Playlist>> getRecommendedPlaylists(
          {String source = 'netease', int limit = 20}) async =>
      [Playlist(id: 12, source: source, name: '日落以后')];

  @override
  Future<List<Album>> getNewestAlbums({String source = 'netease'}) async => [
        const Album(id: 12, name: '日落以后'),
        const Album(id: 13, name: '明天也要好好生活'),
      ];
}

class _PreviewPlayer extends PlayerController {
  _PreviewPlayer(SettingsController settings) : super(settings: settings);
  final _songs = _songData.map(Song.fromV1).toList();
  @override
  Song get current => _songs.first;
  @override
  List<Song> get queue => _songs;
  @override
  int get queueIndex => 0;
  @override
  bool get playing => false;
  @override
  Duration get position => const Duration(seconds: 68);
  @override
  Duration get duration => const Duration(seconds: 238);
  @override
  String get lyric => '[00:00.00]沿着街角慢慢走\n[00:30.00]把忙碌留在身后\n'
      '[01:00.00]让晚风把心事带走\n[01:30.00]听见生活温柔的节奏';
  @override
  Future<void> restoreLastPlayback({
    Future<Song?> Function()? preferredLoader,
  }) async {}
}

const _songData = [
  {
    'id': 'preview-song-1',
    'name': '晚风轻轻',
    'source': 'netease',
    'artist': '城市漫游者',
    'album': '日落以后',
    'albumId': '12',
    'durationMs': 238000,
    'availableQualities': ['standard', 'exhigh'],
  },
  {
    'id': 'preview-song-2',
    'name': '留一点时间给自己',
    'source': 'netease',
    'artist': '缓慢乐队',
    'album': '明天也要好好生活',
    'albumId': '13',
    'durationMs': 196000,
  },
  {
    'id': 'preview-song-3',
    'name': '微光',
    'source': 'netease',
    'artist': '城市漫游者',
    'album': '日落以后',
    'albumId': '12',
    'durationMs': 217000,
  },
];
const _playlistData = [
  {
    'id': 'evening',
    'name': '下班后的慢时光',
    'source': 'local',
    'songCount': 24,
  },
  {
    'id': 'weekend',
    'name': '周末出发 · 沿途有音乐',
    'source': 'local',
    'songCount': 36,
  },
  {
    'id': 42,
    'name': '日落收藏夹',
    'source': 'netease',
    'sourceId': '42',
    'description': '收藏自日推的慢歌',
    'trackCount': 36,
  },
];

bool _emptyPersonalLibrary = false;
Future<http.Response> _respond(http.Request request) async {
  final path = request.url.path;
  final data = switch (path) {
    '/api/user/music/playlists' => {
        'items': _emptyPersonalLibrary ? [_playlistData.last] : _playlistData
      },
    '/api/user/music/favorites' => {
        'items': _emptyPersonalLibrary ? [] : _songData
      },
    '/api/user/music/history' => {
        'items': [
          for (final song in _songData) {...song, 'playCount': 2}
        ]
      },
    '/api/v1/music/new' => {'list': _songData},
    '/api/v1/music/search' => switch (request.url.queryParameters['type']) {
        'ARTIST' => {
            'artists': [
              {'id': '31', 'name': '城市漫游者', 'trackCount': 28},
              {'id': '32', 'name': '缓慢乐队', 'trackCount': 16},
            ],
          },
        'ALBUM' => {
            'albums': [
              {
                'id': '12',
                'name': '日落以后',
                'artist': '城市漫游者',
                'trackCount': 12,
              },
            ],
          },
        'PLAYLIST' => {
            'list': [
              {
                'id': 42,
                'name': '让音乐陪你度过每一个日落',
                'source': 'netease',
                'trackCount': 36,
              },
            ],
          },
        _ => {'list': _songData},
      },
    _ => <String, dynamic>{},
  };
  return http.Response(jsonEncode({'code': 0, 'data': data}), 200,
      headers: {'content-type': 'application/json; charset=utf-8'});
}
