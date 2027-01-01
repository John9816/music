import 'package:duck_music/core/api/user_api.dart';
import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/models/playlist.dart';
import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/core/player/player_controller.dart';
import 'package:duck_music/core/services/user_playlist_library.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/playlists/playlist_detail_view.dart';
import 'package:duck_music/features/settings/settings_view.dart';
import 'package:duck_music/features/profile/user_library_view.dart';
import 'package:duck_music/features/profile/desktop_library_sort.dart';
import 'package:duck_music/widgets/desktop_scale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('history and favorites order by their own dates, counts and filters',
      () {
    final songs = [
      for (final (name, day, count) in [('A', 2, 10), ('B', 3, 2), ('C', 1, 2)])
        Song.fromUserLibraryItem({
          'songId': name,
          'name': name,
          'playCount': count,
          'playedAt': DateTime(2026, 1, day).toIso8601String(),
          'createdAt': DateTime(2026, 1, 4 - day).toIso8601String(),
        })
    ];
    String ids(DesktopLibraryOrder order,
            {bool history = true, String query = ''}) =>
        order.apply(songs, query, history: history).map((s) => s.id).join();
    expect(ids(DesktopLibraryOrder.recent), 'BAC');
    expect(ids(DesktopLibraryOrder.earliest), 'CAB');
    expect(ids(DesktopLibraryOrder.recent, history: false), 'CAB');
    expect(ids(DesktopLibraryOrder.custom, history: false), 'ABC');
    expect(ids(DesktopLibraryOrder.most), 'ABC');
    expect(ids(DesktopLibraryOrder.least), 'BCA');
    expect(ids(DesktopLibraryOrder.least, query: 'a'), 'A');
  });

  for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
    testWidgets(
        '${platform.name} settings keep source quality and selected pane',
        (tester) async {
      final settings = SettingsController();
      addTearDown(settings.dispose);
      await settings.load();
      await _pumpWorkspace(tester, const SettingsView(),
          settings: settings, platform: platform);

      final account = find.widgetWithText(ListTile, '账户概览');
      final playback = find.widgetWithText(ListTile, '播放与音质');
      expect(tester.widget<ListTile>(account).selected, isTrue);
      expect(find.text('登录 DuckMusic'), findsOneWidget);

      await tester.tap(playback);
      await tester.pumpAndSettle();
      expect(tester.widget<ListTile>(playback).selected, isTrue);
      expect(find.text('登录 DuckMusic'), findsNothing);
      final lossless = find.widgetWithText(OutlinedButton, '无损');
      expect(lossless.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(lossless).dx,
          greaterThan(tester.getTopLeft(playback).dx));
      await tester.tap(lossless);
      await tester.pumpAndSettle();
      expect(settings.qualityForSource('netease'), 'lossless');
      expect(settings.qualityForSource('qq'), 'exhigh');

      await tester.tap(account);
      await tester.pumpAndSettle();
      await tester.tap(playback);
      await tester.pumpAndSettle();
      expect(tester.widget<ListTile>(playback).selected, isTrue);
      final restored = SettingsController();
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.qualityForSource('netease'), 'lossless');
      expect(restored.qualityForSource('qq'), 'exhigh');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'desktop playback toggles, consent, insertion menu and signed-out library tools',
      (tester) async {
    final settings = SettingsController();
    addTearDown(settings.dispose);
    await _pumpWorkspace(tester, const SettingsView(), settings: settings);
    await tester.tap(find.widgetWithText(ListTile, '播放与音质'));
    await tester.pumpAndSettle();
    expect(find.text('播放设置'), findsOneWidget);
    expect(find.text('暂不可用'), findsNothing);
    Future<void> tap(String text) async {
      final target = find.text(text).last;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('播放页常亮');
    await tap('优先逐字歌词');
    expect(settings.keepPlayerAwake, isTrue);
    expect(settings.preferWordLyrics, isFalse);
    await tap('同步歌单更新');
    await tap('取消');
    expect(settings.syncPlaylistsOnOpen, isFalse);
    await tap('同步歌单更新');
    await tap('开启同步');
    expect(settings.syncPlaylistsOnOpen, isTrue);
    await tap('歌单底部');
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<bool>, '歌单顶部'));
    await tester.pumpAndSettle();
    expect(settings.addNewSongsAtTop, isTrue);
    await tap('我的分享');
    expect(find.text('打开链接'), findsOneWidget);
    await tap('云端同步');
    expect(find.text('云同步状态'), findsOneWidget);
    expect(find.text('登录 DuckMusic'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'desktop playback settings load restored timing once and reflect the lyric switch',
      (tester) async {
    final settings = SettingsController();
    final player = _RestoredPreview(settings: settings);
    addTearDown(settings.dispose);
    addTearDown(player.dispose);
    await _pumpWorkspace(tester, const SettingsView(),
        settings: settings, player: player);
    expect(player.requests, 0);
    await tester.tap(find.widgetWithText(ListTile, '播放与音质'));
    await tester.pumpAndSettle();
    expect(find.text('当前歌曲 · 逐字歌词'), findsOneWidget);
    await tester.tap(find.text('优先逐字歌词'));
    await tester.pumpAndSettle();
    expect(find.text('当前歌曲 · 逐行歌词'), findsOneWidget);
    expect(player.requests, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('macOS menu bar preferences and player controls stay in sync',
      (tester) async {
    final settings = SettingsController();
    addTearDown(settings.dispose);
    await _pumpWorkspace(tester, const SettingsView(), settings: settings);
    await tester.tap(find.widgetWithText(ListTile, '桌面体验'));
    await tester.pumpAndSettle();
    final option = find.widgetWithText(OutlinedButton, '紧凑双行');
    expect(tester.getSize(option).height, closeTo(44, 1));
    expect(tester.getRect(find.text('隐藏窗口，保留菜单栏图标')).right, closeTo(1235, 2));
    await tester.tap(find.text('隐藏窗口，保留菜单栏图标'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<bool>, '退出应用'));
    await tester.pumpAndSettle();
    expect(settings.hideOnClose, isFalse);
    await tester.ensureVisible(find.text('柔和淡出'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('柔和淡出'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, '显示歌名'));
    await tester.pumpAndSettle();
    expect(settings.statusPaused, 'title');
    await tester.ensureVisible(find.text('显示翻译'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('显示翻译'));
    await tester.pumpAndSettle();
    expect(settings.statusTranslation, isFalse);
    final slider = find.byType(Slider);
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    final pointer = await tester.startGesture(tester.getCenter(slider));
    await pointer.moveBy(const Offset(115, 0));
    await tester.pump();
    expect(settings.desktopScale, 100);
    await pointer.up();
    await tester.pumpAndSettle();
    expect(settings.desktopScale, greaterThan(100));
    for (final choice in ['紧凑双行', '封面拾色', '宽阔 320']) {
      await tester.ensureVisible(find.text(choice));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }
    expect((settings.statusDouble, settings.statusColor, settings.statusWidth),
        (true, 'cover', 320));
    expect(tester.takeException(), isNull);
  });

  testWidgets('playlist opening syncs once and reads saved list on failure',
      (tester) async {
    final settings = SettingsController();
    addTearDown(settings.dispose);
    await settings.setSyncPlaylistsOnOpen(true);
    var loads = 0, syncs = 0;
    Widget page(String id) => UserLibraryView(
        title: id,
        playlist: {'id': id},
        onSync: () async {
          syncs++;
          if (id == 'second') throw Exception('offline');
          UserPlaylistLibrary.instance.markChanged();
        },
        loader: () async {
          loads++;
          return const [];
        });
    await _pumpWorkspace(tester, page('first'), settings: settings);
    expect((syncs, loads), (1, 1));
    UserPlaylistLibrary.instance.markChanged();
    await tester.pumpAndSettle();
    expect((syncs, loads), (1, 2));
    await _pumpWorkspace(tester, page('second'), settings: settings);
    expect((syncs, loads), (2, 3));
    expect(tester.takeException(), isNull);
  });

  test('category order restores missing entries and drops duplicates',
      () async {
    SharedPreferences.setMockInitialValues({
      'library_category_order': ['history', 'old-option', 'history', 'local'],
      'desktop_scale_percent': 400,
    });
    final settings = SettingsController();
    addTearDown(settings.dispose);
    await settings.load();
    expect(settings.desktopScale, 125);
    expect(settings.libraryOrder.first, LibraryCategory.history);
    expect(settings.libraryOrder.toSet(), LibraryCategory.values.toSet());
    expect(settings.libraryOrder.length, LibraryCategory.values.length);
  });

  testWidgets(
      'desktop scales the navigator and overlay without losing pane or hit targets',
      (tester) async {
    final settings = SettingsController();
    addTearDown(settings.dispose);
    await _pumpWorkspace(tester, const SettingsView(), settings: settings);
    await tester.tap(find.widgetWithText(ListTile, '外观与显示'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('界面缩放'));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('desktop-scale-sheet'));
    expect(tester.getSize(sheet).width, 420);
    final slider = find.byType(Slider);
    await tester.drag(slider, const Offset(230, 0));
    await tester.pumpAndSettle();
    expect(find.text('125%'), findsOneWidget);
    expect(settings.desktopScale, 100);
    await tester.tap(find.byTooltip('关闭界面缩放'));
    await tester.pumpAndSettle();
    expect(settings.desktopScale, 100);
    await tester.tap(find.text('界面缩放'));
    await tester.pumpAndSettle();
    await tester.drag(slider, const Offset(230, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(settings.desktopScale, 125);
    expect(MediaQuery.sizeOf(tester.element(find.byType(SettingsView))),
        const Size(1024, 640));
    final restored = SettingsController();
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.desktopScale, 125);
    await tester.tap(find.text('界面缩放'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复 100%'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(settings.desktopScale, 100);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop playlist sorts and filters current account favorites',
      (tester) async {
    final settings = SettingsController();
    final auth = _SignedInAuth();
    final api = _FavoritesApi();
    final player = PlayerController(settings: settings);
    addTearDown(settings.dispose);
    addTearDown(auth.dispose);
    addTearDown(player.dispose);
    await _pumpWorkspace(
      tester,
      PlaylistDetailView(
        playlist: Playlist(id: 42, name: '测试歌单', source: 'netease'),
        loader: () async => [
          _song('a', 'Alpha', 'netease'),
          _song('a', 'Beta', 'qq'),
          _song('c', 'Gamma', 'netease'),
        ],
        userApi: api,
      ),
      settings: settings,
      auth: auth,
      player: player,
    );

    expect(tester.getTopLeft(find.text('Alpha')).dy,
        lessThan(tester.getTopLeft(find.text('Gamma')).dy));
    await tester.tap(find.byTooltip('排序'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('歌名降序'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Gamma')).dy,
        lessThan(tester.getTopLeft(find.text('Alpha')).dy));

    await tester.tap(find.text('只看喜欢'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsNothing);
    expect(find.text('Gamma'), findsNothing);
    expect(api.reads, 1);

    await tester.tap(find.byTooltip('取消收藏：Alpha'));
    await tester.pumpAndSettle();
    expect(api.removed, ('a', 'netease', 'test-session'));
    expect(find.text('Alpha'), findsNothing);
    expect(find.text('没有匹配的歌曲'), findsOneWidget);
    expect(api.reads, 2);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpWorkspace(
  WidgetTester tester,
  Widget page, {
  required SettingsController settings,
  TargetPlatform platform = TargetPlatform.macOS,
  AuthController? auth,
  PlayerController? player,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: settings),
      if (auth != null)
        ChangeNotifierProvider<AuthController>.value(value: auth),
      if (player != null)
        ChangeNotifierProvider<PlayerController>.value(value: player),
    ],
    child: MaterialApp(
      theme: AppTheme.byId('light').data.copyWith(platform: platform),
      builder: (context, child) => DesktopScale(
        percent: context.watch<SettingsController>().desktopScale,
        child: child!,
      ),
      home: Scaffold(body: page),
    ),
  ));
  await tester.pumpAndSettle();
}

Song _song(String id, String name, String source) => Song(
      id: id,
      name: name,
      source: source,
      artists: const [Artist(id: 1, name: '测试艺人')],
      album: const Album(id: 1, name: '测试专辑'),
      durationMs: 183000,
    );

class _SignedInAuth extends AuthController {
  @override
  String get token => 'test-session';

  @override
  bool get isLoggedIn => true;
}

class _FavoritesApi extends UserApi {
  int reads = 0;
  (String, String, String)? removed;

  @override
  Future<List<Map<String, dynamic>>> getFavorites(String token) async {
    reads++;
    return [
      if (removed == null) {'songId': 'a', 'source': 'netease'},
    ];
  }

  @override
  Future<Map<String, dynamic>> getPlaylistFavoriteStatus(
          String source, String playlistId, String token) async =>
      {'favorite': false};

  @override
  Future<void> removeFavorite(
      String songId, String source, String token) async {
    removed = (songId, source, token);
    UserPlaylistLibrary.instance.markChanged();
  }
}

class _RestoredPreview extends PlayerController {
  _RestoredPreview({required super.settings});
  int requests = 0;
  final Song _track = _song('preview', '测试', 'netease');
  @override
  Song get current => _track;
  @override
  List<Song> get queue => [_track];
  @override
  String get lyric => requests == 0 ? '' : '[0,800](0,400,0)甲(400,400,0)乙';
  @override
  Future<void> loadRestoredLyrics() async {
    requests++;
    notifyListeners();
  }
}
