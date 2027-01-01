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

// For exported previews render real shadows instead of the test binding's
// solid silhouettes. Ordinary test runs keep Flutter's deterministic defaults.
class _PreviewBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get disableShadows => false;
}

void main() {
  if (_exportImages) _PreviewBinding();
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
      if (fixture.size.width > 1000) {
        await tester.tap(find.text('创建的歌单').first);
      } else if (fixture.macOS) {
        await tester.tap(find.text('我的').last);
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
        await tester.tap(find
            .descendant(
                of: find.byType(UserPlaylistsView),
                matching: find.text('下班后的慢时光'))
            .first);
        await tester.pumpAndSettle();
        expect(find.byType(UserLibraryView), findsOneWidget);
        await tester.tap(find.byTooltip('返回'));
        await tester.pumpAndSettle();
        expect(find.byType(UserPlaylistsView), findsOneWidget);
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

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    testWidgets('visual QA TuneFreeNext desktop library controls $mode',
        (tester) async {
      await _pump(tester,
          size: const Size(1280, 800),
          platform: TargetPlatform.macOS,
          dark: dark,
          child: const HomeShell());
      final toolbar = find.byKey(const ValueKey('desktop-navigation-bar'));
      Finder action(String label) =>
          find.descendant(of: toolbar, matching: find.byTooltip(label));
      Future<void> open(String label) async {
        await tester.tap(find.text(label).first);
        await tester.pumpAndSettle();
      }

      final sidebar = find.byKey(const ValueKey('desktop-sidebar-panel'));
      final add =
          find.descendant(of: sidebar, matching: find.byTooltip('新建歌单'));
      expect(tester.getCenter(add), const Offset(209, 475.25));
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.text('给歌单起个名字'), findsOneWidget);
      await open('取消');
      await open('自建歌单');
      expect(find.text('下班后的慢时光'), findsNothing);
      await open('自建歌单');
      expect(find.text('下班后的慢时光'), findsOneWidget);
      await open('创建的歌单');
      expect(tester.getCenter(action('新建歌单')), const Offset(1172, 26));
      expect(find.byTooltip('返回'), findsNothing);
      expect(find.byTooltip('歌单操作'), findsNothing);
      expect(find.text('搜索歌单'), findsNothing);
      await _verifyAndCapture(tester, 'desktop-owned-$mode');
      await tester.tap(action('排序或调整歌单顺序'));
      await tester.pumpAndSettle();
      expect(find.text('调整顺序'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-sort-$mode');
      await open('调整顺序');
      expect(find.byType(ReorderableListView), findsOneWidget);
      await open('取消');
      expect(find.byType(ReorderableListView), findsNothing);
      await tester.tap(action('排序或调整歌单顺序'));
      await tester.pumpAndSettle();
      await open('歌曲数');
      final first = find.descendant(
          of: find.byType(UserPlaylistsView),
          matching: find.text('周末出发 · 沿途有音乐'));
      expect(tester.getTopLeft(first).dx, 356);
      await tester.tap(action('新建歌单'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, '创建歌单'))
              .onPressed,
          isNull);
      expect(tester.getSize(find.widgetWithText(TextButton, '取消')),
          const Size(140, 50));
      await _verifyAndCapture(tester, 'desktop-create-$mode');
      await tester.enterText(find.byType(TextField), '傍晚散步');
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, '创建歌单'))
              .onPressed,
          isNotNull);
      await open('取消');
      await open('收藏的歌单');
      expect(action('新建歌单'), findsNothing);
      expect(tester.getSize(action('导入歌单链接')), const Size.square(48));
      expect(
          tester.getCenter(find.byTooltip('更多：日落收藏夹')), const Offset(716, 92));
      await _verifyAndCapture(tester, 'desktop-saved-$mode');
      await tester.tap(find.byTooltip('更多：日落收藏夹'));
      await tester.pumpAndSettle();
      expect(find.text('播放全部'), findsOneWidget);
      expect(find.text('取消收藏'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-saved-menu-$mode');
      await open('取消收藏');
      expect(find.text('取消收藏歌单？'), findsOneWidget);
      await open('取消');
      await tester.tap(find.descendant(
          of: find.byType(UserPlaylistsView), matching: find.text('日落收藏夹')));
      await tester.pumpAndSettle();
      expect(action('下一步'), findsNothing);
      expect(find.text('Hi-Res'), findsOneWidget);
      expect(find.text('SQ'), findsOneWidget);
      expect(tester.getCenter(action('返回')), const Offset(269, 26));
      expect(tester.getCenter(find.byTooltip('取消收藏')), const Offset(734, 252));
      expect(tester.getCenter(find.byTooltip('更多操作')), const Offset(782, 252));
      await _verifyAndCapture(tester, 'desktop-saved-detail-$mode');
      await tester.tap(action('排序'));
      await tester.pumpAndSettle();
      expect(find.text('歌单倒序'), findsOneWidget);
      expect(find.text('最近喜欢'), findsNothing);
      await _verifyAndCapture(tester, 'desktop-saved-sort-$mode');
      await open('歌单顺序');
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      expect(find.text('全部下载'), findsOneWidget);
      expect(find.text('刷新列表'), findsNothing);
      await _verifyAndCapture(tester, 'desktop-saved-actions-$mode');
      await open('收藏全部到歌单');
      expect(find.byTooltip('关闭歌单选择'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭歌单选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('取消收藏'));
      await tester.pumpAndSettle();
      expect(find.text('取消收藏歌单？'), findsOneWidget);
      await open('取消');
      expect(find.text('清晨的站台'), findsOneWidget);
      await open('只看喜欢');
      expect(find.text('清晨的站台'), findsNothing);
      expect(find.text('微光'), findsOneWidget);
      await open('只看喜欢');
      expect(find.text('清晨的站台'), findsOneWidget);
      await tester.tap(action('返回'));
      await tester.pumpAndSettle();
      await tester.tap(action('导入歌单链接'));
      await tester.pumpAndSettle();
      expect(find.text('粘贴'), findsOneWidget);
      expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '打开链接'))
              .onPressed,
          isNull);
      await _verifyAndCapture(tester, 'desktop-import-$mode');
      await tester.enterText(find.byType(TextField), '无效链接');
      await tester.pumpAndSettle();
      await open('打开链接');
      expect(find.text('请输入有效的歌单链接'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      await open('播放历史');
      expect(find.text('3 首歌曲 · 累计播放 6 次'), findsOneWidget);
      expect(find.text('播放历史'), findsNWidgets(2));
      expect(tester.getRect(find.widgetWithText(FilledButton, '播放全部')),
          const Rect.fromLTWH(522, 232, 136, 40));
      expect(tester.getCenter(action('搜索播放历史')), const Offset(1172, 26));
      expect(tester.getCenter(action('设置历史排序')), const Offset(1128, 26));
      await _verifyAndCapture(tester, 'desktop-history-$mode');
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await open('清空播放历史');
      expect(find.text('清空播放历史？'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-history-confirm-$mode');
      await open('取消');
      await tester.tap(action('设置历史排序'));
      await tester.pumpAndSettle();
      expect(find.text('播放次数从少到多'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-history-sort-$mode');
      await open('播放次数从多到少');
      await tester.tap(action('搜索播放历史'));
      await tester.pumpAndSettle();
      expect(action('设置历史排序'), findsNothing);
      expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .focusNode
              .hasFocus,
          isTrue);
      expect(tester.getRect(find.byKey(const ValueKey('desktop-track-search'))),
          const Rect.fromLTWH(321, 4, 816, 44));
      expect(tester.getCenter(find.byType(EditableText)).dy, closeTo(26, 1));
      await _verifyAndCapture(tester, 'desktop-history-search-$mode');
      await tester.enterText(find.byType(TextField), '微光');
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.byType(EditableText)).dy, closeTo(26, 1));
      expect(find.text('留一点时间给自己'), findsNothing);
      await tester.tap(action('关闭搜索'));
      await tester.pumpAndSettle();
      expect(find.text('留一点时间给自己'), findsOneWidget);
      await open('喜欢的音乐');
      expect(action('设置喜欢排序'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-favorites-$mode');
      await tester.tap(action('设置喜欢排序'));
      await tester.pumpAndSettle();
      expect(find.text('播放次数从少到多'), findsNothing);
      await open('最近喜欢');
      await open('创建的歌单');
      expect(action('设置喜欢排序'), findsNothing);
      expect(action('新建歌单'), findsOneWidget);
      await tester
          .tap(find.descendant(of: sidebar, matching: find.text('日落收藏夹')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('更多操作'), findsOneWidget);
      expect(find.byTooltip('取消收藏'), findsOneWidget);
      expect(action('返回'), findsOneWidget);
    });

    testWidgets('visual QA TuneFreeNext desktop shell $mode', (tester) async {
      _populatedDesktopDiscovery = true;
      SharedPreferences.setMockInitialValues({
        'taste_releases_v1_音乐爱好者': jsonEncode({
          'savedAt': DateTime.now().millisecondsSinceEpoch,
          'hasProfile': true,
          'releases': [
            for (final (index, name)
                in ['春日来信', '细雨', '落日航线', '公园小径', '慢慢走'].indexed)
              {
                'albumId': 'release-$index',
                'artistName': index.isEven ? '城市漫游者' : '缓慢乐队',
                'albumName': name,
                'releaseType': '单曲',
                'trackCount': index + 1,
                'publishTimeMs':
                    DateTime(2026, 12, 25 - index).millisecondsSinceEpoch,
              },
          ],
        }),
      });
      addTearDown(() => _populatedDesktopDiscovery = false);
      await _pump(tester,
          size: const Size(1280, 800),
          platform: TargetPlatform.macOS,
          dark: dark,
          child: const HomeShell());

      expect(find.text('春日来信'), findsOneWidget);
      expect(find.text('慢慢走'), findsNothing);
      await _verifyAndCapture(tester, 'desktop-home-$mode');
      await tester.tap(find.text('展开'));
      await tester.pumpAndSettle();
      expect(find.text('慢慢走'), findsOneWidget);
      await tester.tap(find.text('收起'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('发现').first);
      await tester.pumpAndSettle();
      expect(find.text('周日的第一束光').hitTestable(), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-discover-$mode');

      final discoverScroll = find.byKey(
        const PageStorageKey('desktop-discover-scroll'),
      );
      final chart = find.text('城市新歌榜');
      await tester.scrollUntilVisible(chart, 320,
          scrollable: find
              .descendant(of: discoverScroll, matching: find.byType(Scrollable))
              .first);
      await Scrollable.ensureVisible(tester.element(chart), alignment: .25);
      await tester.pumpAndSettle();
      expect(chart.hitTestable(), findsOneWidget);
      expect(find.text('微光').hitTestable(), findsWidgets);
      await _verifyAndCapture(tester, 'desktop-discover-charts-$mode');

      tester.widget<CustomScrollView>(discoverScroll).controller!.jumpTo(0);
      await tester.pumpAndSettle();
      final bar = find.byKey(const ValueKey('desktop-mini-player-surface'));
      final barBounds = tester.getRect(bar);
      final pageBounds = tester.getRect(discoverScroll);
      await tester.tap(find.byTooltip('播放队列'));
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('desktop-floating-panel'));
      expect(tester.getRect(panel), const Rect.fromLTWH(900, 52, 368, 650));
      expect(tester.getRect(bar), barBounds);
      expect(tester.getRect(discoverScroll), pageBounds);
      expect(find.text('播放队列'), findsOneWidget);
      expect(find.byTooltip('拖动调整顺序'), findsNWidgets(3));
      await _verifyAndCapture(tester, 'desktop-sidebar-queue-$mode');
      await tester.tap(find.text('歌词'));
      await tester.pumpAndSettle();
      expect(find.text('让晚风把心事带走'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-sidebar-lyrics-$mode');
      await tester.tap(find.text('队列'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('关闭播放队列'));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      await tester.tap(find.text('媒体库'));
      await tester.pumpAndSettle();
      expect(find.text('最近添加'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-library-$mode');
    });

    testWidgets('visual QA TuneFreeNext desktop player $mode', (tester) async {
      await _pump(tester,
          size: const Size(1280, 800),
          platform: TargetPlatform.macOS,
          dark: dark,
          child: const PlayerView());

      expect(find.text('让晚风把心事带走'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-player-lyrics-$mode');
      await tester.tap(find.byTooltip('歌词'));
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'desktop-player-cover-$mode');
      await tester.tap(find.byTooltip('歌词'));
      await tester.pumpAndSettle();
      for (final (tooltip, title, name) in const [
        ('音频详情', '音频详情', 'audio'),
        ('歌词设置', '歌词设置', 'lyric-settings'),
        ('更多', '晚风轻轻', 'more'),
      ]) {
        await tester.tap(find.byTooltip(tooltip));
        await tester.pumpAndSettle();
        final sheet = find.byKey(ValueKey('desktop-sheet-$title'));
        expect(sheet, findsOneWidget);
        if (title == '歌词设置') {
          final rect = tester.getRect(sheet);
          expect(rect.width, 440);
          expect(rect.top, closeTo(73, 3));
          expect(rect.bottom, 792);
          expect(
              tester.getSize(find.widgetWithText(TextButton, '标准')).height, 32);
          expect(
              tester
                  .getSize(find.widgetWithText(TextButton, '+ 提前 0.5s'))
                  .height,
              44);
        }
        await _verifyAndCapture(tester, 'desktop-player-$name-$mode');
        await tester.tap(find.byTooltip('关闭$title'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('播放队列'));
      await tester.pumpAndSettle();
      expect(find.text('播放队列'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-player-queue-$mode');
    });

    testWidgets('visual QA TuneFreeNext desktop settings $mode',
        (tester) async {
      await _pump(tester,
          size: const Size(1280, 800),
          platform: TargetPlatform.macOS,
          dark: dark,
          child: const HomeShell());
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'desktop-settings-account-$mode');
      Finder byId(String id) => find.byKey(ValueKey(id));
      Future<void> tap(Finder item) async {
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      Future<void> back() => tap(find.byTooltip('返回').hitTestable().last);
      expect(tester.getTopLeft(byId('account-avatar')).dy, closeTo(68, 1));
      expect(tester.getTopLeft(byId('account-summary')).dy, closeTo(230, 2));
      expect(tester.getTopLeft(byId('account-membership')).dy, closeTo(287, 2));
      expect(tester.getTopLeft(byId('account-activities')).dy, closeTo(374, 2));
      expect(find.text('有效至  2031.08.20'), findsOneWidget);
      await tap(byId('account-summary'));
      expect(find.text('听歌数据报告'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-account-report-$mode');
      await tap(byId('report-hours'));
      expect(find.textContaining('12:00  ·  3 次'), findsOneWidget);
      await tap(find.text('常听单曲'));
      expect(find.text('25 次'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-account-tracks-$mode');
      await back();
      await tap(byId('account-edit'));
      expect(find.text('登录邮箱'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-account-edit-$mode');
      await back();
      await tap(byId('account-membership'));
      expect(find.text('刷新会员状态'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-account-membership-$mode');
      await back();
      await tap(byId('account-activities'));
      await _verifyAndCapture(tester, 'desktop-account-tools-$mode');
      await tap(find.byTooltip('关闭活动'));
      await tap(find.text('退出登录'));
      expect(find.text('退出登录？'), findsOneWidget);
      await tap(find.text('取消'));
      await tester.tap(find.widgetWithText(ListTile, '播放与音质'));
      await tester.pumpAndSettle();
      expect(find.text('无损'), findsOneWidget);
      await _verifyAndCapture(tester, 'desktop-settings-playback-$mode');
      await tester.tap(find.widgetWithText(ListTile, '桌面体验'));
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'desktop-settings-window-$mode');
      await tester.tap(find.widgetWithText(ListTile, '外观与显示'));
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'desktop-settings-appearance-$mode');
      await tester.tap(find.text('界面缩放'));
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'desktop-settings-scale-$mode');
      await tester.tap(find.byTooltip('关闭界面缩放'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('资料库分类顺序'));
      await tester.pumpAndSettle();
      await _verifyAndCapture(tester, 'desktop-settings-order-$mode');
    });
  }

  testWidgets(
      'desktop account footer, confirmed identity changes and session guard',
      (tester) async {
    await _pump(tester,
        size: const Size(1280, 800),
        platform: TargetPlatform.macOS,
        child: const HomeShell());
    final mock = tester.element(find.byType(HomeShell)).read<AuthController>()
        as _PreviewAuth;
    Future<void> tap(Finder item) async {
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    _lifetimeMember = true;
    addTearDown(() => _lifetimeMember = false);
    await tap(find.text('音乐爱好者').hitTestable().first);
    expect(find.byType(ProfileView), findsNothing);
    final edit = find.byKey(const ValueKey('account-edit'));
    expect(edit.hitTestable(), findsOneWidget);
    expect(find.text('畅听会员'), findsOneWidget);
    expect(find.text('永久有效'), findsOneWidget);
    expect(find.text('永久'), findsNothing);
    await tap(find.text('最近播放'));
    expect(tester.widget<UserLibraryView>(find.byType(UserLibraryView)).kind,
        UserLibraryKind.history);
    await tap(find.text('音乐爱好者').hitTestable().first);
    await tap(find.text('喜欢的音乐').hitTestable().last);
    expect(tester.widget<UserLibraryView>(find.byType(UserLibraryView)).kind,
        UserLibraryKind.favorites);
    await tap(find.text('音乐爱好者').hitTestable().first);
    await tap(find.widgetWithText(ListTile, '播放与音质'));
    await tap(find.text('音乐爱好者').hitTestable().first);
    await tap(edit);
    await tester.enterText(find.byType(TextField).last, '新用户名');
    await tap(find.text('换绑'));
    await tester.enterText(find.byType(TextField).last, 'invalid');
    await tester.pumpAndSettle();
    await tap(find.text('保存资料'));
    expect(find.textContaining('请输入有效'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'preview@751152.xyz');
    await tester.pumpAndSettle();
    await tap(find.text('保存资料'));
    await tap(find.widgetWithText(TextButton, '取消').hitTestable().last);
    expect(mock.updates, 0);
    await tap(find.text('保存资料'));
    await tap(find.text('确认更改'));
    expect(mock.updates, 1);
    expect(mock.username, '新用户名');
    expect(mock.email, 'preview@751152.xyz');
    expect(edit, findsOneWidget);
    await tap(edit);
    await tester.enterText(find.byType(TextField).last, '不应保存的资料');
    await tester.pumpAndSettle();
    await tap(find.text('保存资料'));
    mock.newSession();
    await tester.pumpAndSettle();
    await tap(find.text('确认更改'));
    expect(mock.updates, 1);
    expect(edit, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop account narrow workspace with large text',
      (tester) async {
    await _pump(tester,
        size: const Size(960, 650),
        scale: 1.65,
        platform: TargetPlatform.macOS,
        child: const HomeShell());
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final summary = find.byKey(const ValueKey('account-summary'));
    await tester.tap(summary);
    await tester.pumpAndSettle();
    expect(find.text('常听单曲'), findsOneWidget);
    await tester.tap(find.byTooltip('返回').hitTestable().last);
    await tester.pumpAndSettle();
    expect(summary.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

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
  var theme = AppTheme.forAccent('inkBlue', dark: dark).data.copyWith(
      platform: platform,
      visualDensity: VisualDensity.defaultDensityForPlatform(platform));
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
  String get username => _name;
  String _name = '音乐爱好者';
  @override
  String get email => _email;
  String _email = 'listener@example.com';
  int updates = 0;
  int _generation = 1;
  @override
  int get sessionGeneration => _generation;
  void newSession() {
    _generation++;
    notifyListeners();
  }

  @override
  Future<bool> updateProfile(
      {required String username, required String email}) async {
    updates++;
    _name = username;
    _email = email;
    notifyListeners();
    return true;
  }

  @override
  Future<void> logout() async => fail('must not log out during preview');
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

bool _lifetimeMember = false;
bool _emptyPersonalLibrary = false;
bool _populatedDesktopDiscovery = false;

const _discoveryPlaylists = [
  '周日的第一束光',
  '云层之外',
  '天黑之前',
  '午后的小公园',
  '去看海吧',
];
const _discoveryCharts = ['城市新歌榜', '周末热播榜', '流行趋势榜', '夜间收藏榜'];

Future<http.Response> _respond(http.Request request) async {
  final path = request.url.path;
  final data = switch (path) {
    '/api/user/membership' when _lifetimeMember => {
        'active': true,
        'lifetime': true,
        'typeName': '永久'
      },
    '/api/user/membership' => {
        'active': true,
        'typeName': '畅听会员',
        'expiresAt': '2031-08-20T12:00:00'
      },
    '/api/user/notifications' => {
        'page': 0,
        'size': 50,
        'total': 1,
        'items': [
          {
            'id': 52,
            'type': 'activity',
            'read': false,
            'title': '年度听歌回顾',
            'content': '打开听歌报告，看看你常听的歌手。'
          }
        ]
      },
    '/api/user/music/listening/me' => {'totalSec': 15240},
    '/api/user/music/listening/report' => {
        'hourly': [
          1,
          0,
          0,
          0,
          0,
          1,
          2,
          3,
          4,
          2,
          1,
          0,
          3,
          4,
          1,
          2,
          2,
          4,
          6,
          5,
          8,
          4,
          2,
          1
        ],
        'playCount': 56,
        'activeDays': 17,
        'trackCount': 3,
        'artistCount': 2,
        'topArtists': [
          {'name': '城市漫游者', 'count': 35},
          {'name': '缓慢乐队', 'count': 21}
        ],
        'topTracks': [
          for (final (i, t) in _songData.indexed)
            {
              ...t,
              'songId': t['id'],
              'count': [25, 21, 10][i],
              'seconds': [3990, 2780, 1520][i]
            }
        ]
      },
    '/api/user/music/playlists' => {
        'items': _emptyPersonalLibrary ? [_playlistData.last] : _playlistData
      },
    '/api/user/music/playlists/42' => {
        'items': [
          {
            ..._songData.first,
            'availableQualities': ['standard', 'hires']
          },
          {
            ..._songData[1],
            'availableQualities': ['lossless']
          },
          _songData.last,
          {..._songData.first, 'name': '清晨的站台', 'id': 'other-id'}
        ],
      },
    '/api/user/music/favorites' => {
        'items': _emptyPersonalLibrary ? [] : _songData
      },
    '/api/user/music/history' => {
        'items': [
          for (final song in _songData) {...song, 'playCount': 2},
          if (_populatedDesktopDiscovery)
            for (final (index, name) in ['晴天寄语', '月台', '夜色渐深'].indexed)
              {
                ..._songData[index],
                'id': 'recent-$index',
                'name': name,
                'playCount': 1
              }
        ]
      },
    '/api/v1/music/new' => {'list': _songData},
    '/api/v1/music/playlist/recommend' when _populatedDesktopDiscovery => {
        'list': [
          for (final (index, name) in _discoveryPlaylists.indexed)
            {
              'id': 101 + index,
              'name': name,
              'source': 'netease',
              'trackCount': 20 + index,
              'creatorName': '周末电台',
            },
        ],
      },
    '/api/v1/music/toplist' when _populatedDesktopDiscovery => {
        'list': [
          for (final (index, name) in _discoveryCharts.indexed)
            {'id': 201 + index, 'name': name, 'source': 'netease'},
        ],
      },
    '/api/v1/music/toplist/detail' when _populatedDesktopDiscovery => {
        'list': request.url.queryParameters['id'] == '201'
            ? _songData
            : _songData.reversed.toList(),
      },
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
