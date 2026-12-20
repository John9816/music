import 'dart:async';
import 'package:duck_music/core/api/qishui_feed_api.dart';
import 'package:duck_music/core/player/roaming_controller.dart';
import 'package:duck_music/features/roaming/roaming_view.dart';
import 'package:duck_music/features/player/player_view.dart';

import 'package:duck_music/core/api/music_api.dart';
import 'package:duck_music/core/api/user_api.dart';
import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/models/playlist.dart';
import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/core/player/player_controller.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/discover/discover_view.dart';
import 'package:duck_music/features/playlists/playlist_detail_view.dart';
import 'package:duck_music/features/playlists/playlists_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Android home exposes its music sections in display order',
      (tester) async {
    await _pump(tester, _MobileMusicApi());
    final headers = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .slivers
        .whereType<SliverToBoxAdapter>()
        .map((sliver) => sliver.child)
        .whereType<Padding>()
        .map((padding) => padding.child)
        .whereType<Semantics>()
        .where((semantics) => semantics.properties.header == true)
        .map((semantics) => semantics.properties.label);
    expect(
        headers,
        orderedEquals([
          '专属精选',
          '最近播放',
          '此刻想听',
          '精选歌单',
          '常听艺人的新作',
          '新歌速递',
          '新碟上架',
          '榜单',
        ]));
    expect(find.text('最新专辑'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('featured playlist header selects a real category and opens all',
      (tester) async {
    final api = _MobileMusicApi();
    await _pump(tester, api);
    await _showPlaylist(tester);
    final selector = find.byKey(const ValueKey('home-playlist-filter'));
    expect(find.descendant(of: selector, matching: find.text('推荐')),
        findsOneWidget);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('华语').last);
    await tester.pumpAndSettle();
    expect(api.categoryRequests, [('netease', '华语')]);
    expect(find.descendant(of: selector, matching: find.text('华语')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-playlist-all')));
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistsView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('charts follow new songs and open the real chart detail',
      (tester) async {
    final api = _MobileMusicApi();
    await _pump(tester, api);
    await tester.scrollUntilVisible(find.text('真实榜单'), 240,
        scrollable: _pageScroll);
    await Scrollable.ensureVisible(tester.element(find.text('真实榜单')),
        alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(find.text('真实榜单').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistDetailView), findsOneWidget);
    expect(api.chartRequests, [(88, 'qq')]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('featured playlists open real detail using the playlist source',
      (tester) async {
    final api = _MobileMusicApi();
    await _pump(tester, api);
    await _showPlaylist(tester);
    await tester.tap(find.text('远方的歌单').hitTestable());
    await tester.pumpAndSettle();
    final detail =
        tester.widget<PlaylistDetailView>(find.byType(PlaylistDetailView));
    expect(detail.playlist.detailId, 'remote-list');
    expect(api.playlistRequests.single, ('remote-list', 'qq'));
    expect(tester.takeException(), isNull);
  });

  for (final failSecondPage in [false, true]) {
    testWidgets(
        'featured playlist loads all pages; second page fails=$failSecondPage',
        (tester) async {
      final api = _PagedMusicApi(failSecondPage);
      await _pump(tester, api);
      await _showPlaylist(tester);
      await tester.tap(find.text('远方的歌单').hitTestable());
      await tester.pumpAndSettle();
      expect(api.offsets, [0, 100]);
      expect(
          api.playlistRequests, [('remote-list', 'qq'), ('remote-list', 'qq')]);
      if (failSecondPage) {
        expect(find.text('加载失败，请检查网络后重试'), findsOneWidget);
        expect(find.text('今日新歌'), findsNothing);
        api.failSecondPage = false;
        await tester.tap(find.text('重试').hitTestable());
        await tester.pumpAndSettle();
        expect(api.offsets, [0, 100, 0, 100]);
        expect(find.text('加载失败，请检查网络后重试'), findsNothing);
        expect(find.text('今日新歌'), findsOneWidget);
        expect(find.text('第二页歌曲'), findsOneWidget);
      } else {
        expect(find.text('今日新歌'), findsOneWidget);
        expect(find.text('第二页歌曲'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('same-token new session ignores old recent-history completion',
      (tester) async {
    final auth = _HistoryAuth();
    final history = _HistoryApi();
    await _pump(tester, _MobileMusicApi(), auth: auth, userApi: history);
    expect(history.requests, hasLength(1));
    auth.newSession('same-token');
    await tester.pumpAndSettle();
    expect(history.requests, hasLength(2));
    history.requests.first.complete([_historyItem('旧会话歌曲')]);
    await tester.pumpAndSettle();
    expect(find.text('旧会话歌曲'), findsNothing);
    history.requests.last.complete([_historyItem('当前会话歌曲')]);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('当前会话歌曲').hitTestable(), 180,
        scrollable: _pageScroll);
    expect(find.text('旧会话歌曲'), findsNothing);
    expect(find.text('当前会话歌曲'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('playlist refresh keeps content and retries only its section',
      (tester) async {
    final api = _MobileMusicApi();
    await _pump(tester, api);
    await _showPlaylist(tester);
    api.loadPlaylists = () async => throw StateError('playlist offline');
    await tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    await tester.pumpAndSettle();

    expect(find.text('远方的歌单'), findsOneWidget);
    final retry = find.text('重试精选歌单');
    await Scrollable.ensureVisible(tester.element(retry), alignment: .5);
    await tester.pumpAndSettle();
    final request = Completer<List<Playlist>>();
    api.loadPlaylists = () => request.future;
    await tester.tap(retry.hitTestable());
    await tester.tap(retry.hitTestable());
    await tester.pump();
    expect(api.playlistLoads, 3);
    expect(api.dailyLoads, 2);
    expect(api.albumLoads, 2);
    expect(find.text('远方的歌单'), findsOneWidget);
    request.complete(api.playlists);
    await tester.pumpAndSettle();
    expect(find.text('重试精选歌单'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('logout clears recent history and ignores an old response',
      (tester) async {
    final auth = _HistoryAuth();
    final history = _HistoryApi();
    await _pump(tester, _MobileMusicApi(), auth: auth, userApi: history);
    auth.newSession(null);
    await tester.pumpAndSettle();
    history.requests.single.complete([_historyItem('退出前的歌曲')]);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.text('登录后查看最近播放的音乐').hitTestable(), 180,
        scrollable: _pageScroll);
    expect(find.text('退出前的歌曲'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final fixture in [
    (size: const Size(320, 700), scale: 2.0),
    (size: const Size(812, 375), scale: 1.5)
  ]) {
    testWidgets(
        'Android home remains usable at ${fixture.size} ${fixture.scale}x',
        (tester) async {
      await _pump(tester, _MobileMusicApi(),
          size: fixture.size, scale: fixture.scale);
      await _showPlaylist(tester);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('远方的歌单').hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(PlaylistDetailView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
      'personal feature starts the roaming recommendation without picker',
      (tester) async {
    late _HomeRoaming roaming;
    await _pump(tester, _MobileMusicApi(),
        auth: _HistoryAuth(),
        roamingBuilder: (player, auth) => roaming = _HomeRoaming(player, auth));
    addTearDown(() {
      if (!roaming.result.isCompleted) roaming.result.complete(false);
    });
    final card = find.byKey(const ValueKey('home-personal-recommendation'));
    await Scrollable.ensureVisible(tester.element(card), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(card.hitTestable());
    await tester.pump();
    expect(roaming.requestedMode, isNull);
    expect(roaming.starts, 1);
    expect(find.byType(RoamingView), findsNothing);
    await tester.tap(card.hitTestable());
    await tester.pump();
    expect(roaming.starts, 1);
    roaming.result.complete(true);
    await tester.pumpAndSettle();
    expect(find.byType(PlayerView), findsOneWidget);
    expect(find.byType(RoamingView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('listen-now uses real roaming scene ids and starts in place',
      (tester) async {
    late _HomeRoaming roaming;
    await _pump(tester, _MobileMusicApi(),
        auth: _HistoryAuth(),
        roamingBuilder: (player, auth) => roaming = _HomeRoaming(player, auth));
    addTearDown(() {
      if (!roaming.result.isCompleted) roaming.result.complete(false);
    });
    final scene = find.byKey(const ValueKey('roaming-scene-drive-real'));
    await tester.scrollUntilVisible(scene, 200, scrollable: _pageScroll);
    await Scrollable.ensureVisible(tester.element(scene), alignment: .5);
    await tester.pumpAndSettle();
    expect(find.text('图书馆'), findsOneWidget);
    expect(find.text('连接黑源账号'), findsNothing);
    final section = tester.widget<RoamingSection>(find.byType(RoamingSection));
    expect(section.compact, isTrue);
    expect(section.showHeading, isFalse);
    await tester.tap(scene.hitTestable());
    await tester.pump();
    expect(roaming.requestedMode, 'drive-real');
    expect(roaming.starts, 1);
    expect(find.byType(RoamingView), findsNothing);
    roaming.result.complete(true);
    await tester.pumpAndSettle();
    expect(find.byType(PlayerView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('listen-now keeps all scenes beyond seven and their real ids',
      (tester) async {
    late _ManyHomeRoaming roaming;
    await _pump(tester, _MobileMusicApi(),
        auth: _HistoryAuth(),
        roamingBuilder: (player, auth) =>
            roaming = _ManyHomeRoaming(player, auth));
    addTearDown(() {
      if (!roaming.result.isCompleted) roaming.result.complete(false);
    });
    final section = find.byType(RoamingSection);
    await tester.scrollUntilVisible(section, 200, scrollable: _pageScroll);
    await tester.pumpAndSettle();
    for (var index = 0; index < 12; index++) {
      expect(
          find.byKey(ValueKey('roaming-scene-scene-$index')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('roaming-personal-recommendation')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('roaming-scene-recommended')),
        findsOneWidget);
    final last = find.byKey(const ValueKey('roaming-scene-scene-11'));
    await Scrollable.ensureVisible(tester.element(last), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(last.hitTestable());
    await tester.pump();
    expect(roaming.requestedMode, 'scene-11');
    expect(roaming.starts, 1);
    roaming.result.complete(false);
    await tester.pumpAndSettle();
    expect(find.byType(RoamingView), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Finder get _pageScroll => find
    .byWidgetPredicate((widget) =>
        widget is Scrollable && widget.axisDirection == AxisDirection.down)
    .first;

Future<void> _showPlaylist(WidgetTester tester) async {
  final playlist = find.text('远方的歌单');
  await tester.scrollUntilVisible(playlist, 180, scrollable: _pageScroll);
  await Scrollable.ensureVisible(tester.element(playlist), alignment: .5);
  await tester.pumpAndSettle();
  expect(playlist.hitTestable(), findsOneWidget);
}

Future<void> _pump(WidgetTester tester, MusicApi api,
    {Size size = const Size(390, 844),
    double scale = 1,
    AuthController? auth,
    UserApi? userApi,
    RoamingController Function(PlayerController, AuthController)?
        roamingBuilder}) async {
  SharedPreferences.setMockInitialValues(const {});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  final settings = SettingsController();
  final player = PlayerController(settings: settings);
  auth ??= AuthController();
  final roaming = roamingBuilder?.call(player, auth);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    settings.dispose();
    roaming?.dispose();
    player.dispose();
    auth!.dispose();
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });
  await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsController>.value(value: settings),
        ChangeNotifierProvider<PlayerController>.value(value: player),
        ChangeNotifierProvider<AuthController>.value(value: auth),
        if (roaming != null)
          ChangeNotifierProvider<RoamingController>.value(value: roaming),
      ],
      child: MaterialApp(
        theme: AppTheme.forAccent('rhythmRed', dark: true)
            .data
            .copyWith(platform: TargetPlatform.android),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale), disableAnimations: true),
          child: child!,
        ),
        home: DiscoverView(api: api, userApi: userApi),
      )));
  await tester.pumpAndSettle();
}

Map<String, dynamic> _historyItem(String name) => {
      'songId': name,
      'name': name,
      'source': 'netease',
      'artistName': '历史歌手',
      'durationMs': 180000,
      'playedAt': '2026-12-13T08:00:00Z'
    };

class _HistoryApi extends UserApi {
  final requests = <Completer<List<Map<String, dynamic>>>>[];
  @override
  Future<List<Map<String, dynamic>>> getHistory(String token) {
    final request = Completer<List<Map<String, dynamic>>>();
    requests.add(request);
    return request.future;
  }
}

class _HistoryAuth extends AuthController {
  String? _token = 'same-token';
  int _generation = 1;
  @override
  String? get token => _token;
  @override
  bool get isLoggedIn => _token != null;
  @override
  int get sessionGeneration => _generation;
  void newSession(String? token) {
    _token = token;
    _generation++;
    notifyListeners();
  }
}

final _songs = [
  Song(
      id: 'new-song',
      name: '今日新歌',
      source: 'netease',
      artists: const [Artist(id: 1, name: '新歌歌手')],
      album: const Album(id: 1, name: '最新专辑数据'),
      durationMs: 180000)
];

class _MobileMusicApi extends MusicApi {
  final playlistRequests = <(String, String)>[];
  final categoryRequests = <(String, String?)>[];
  final chartRequests = <(int, String)>[];
  int dailyLoads = 0, albumLoads = 0, playlistLoads = 0;
  Future<List<Playlist>> Function()? loadPlaylists;
  final playlists = [
    Playlist(id: 0, sourceId: 'remote-list', source: 'qq', name: '远方的歌单')
  ];
  @override
  Future<List<Song>> getDailyRecommend({String source = 'netease'}) async {
    dailyLoads++;
    return _songs;
  }

  @override
  Future<List<Album>> getNewestAlbums({String source = 'netease'}) async {
    albumLoads++;
    return [const Album(id: 1, name: '最新专辑数据')];
  }

  @override
  Future<List<Playlist>> getRecommendedPlaylists(
      {String source = 'netease', int limit = 20}) async {
    playlistLoads++;
    if (loadPlaylists != null) return loadPlaylists!();
    return playlists;
  }

  @override
  Future<List<Playlist>> getTopPlaylists(
      {String source = 'netease',
      String? category,
      int offset = 0,
      int limit = 20}) async {
    categoryRequests.add((source, category));
    return playlists;
  }

  @override
  Future<List<Playlist>> getTopLists({String source = 'netease'}) async =>
      [Playlist(id: 88, name: '真实榜单', source: 'qq')];

  @override
  Future<List<Song>> getTopListDetail(int id,
      {String source = 'netease'}) async {
    chartRequests.add((id, source));
    return _songs;
  }

  @override
  Future<PlaylistSongPage> getPlaylistPage(String id,
      {required String source, int offset = 0, int limit = 100}) async {
    playlistRequests.add((id, source));
    return PlaylistSongPage(
        songs: _songs, hasMore: false, nextOffset: _songs.length);
  }
}

class _PagedMusicApi extends _MobileMusicApi {
  _PagedMusicApi(this.failSecondPage);
  bool failSecondPage;
  final offsets = <int>[];
  @override
  Future<PlaylistSongPage> getPlaylistPage(String id,
      {required String source, int offset = 0, int limit = 100}) async {
    offsets.add(offset);
    playlistRequests.add((id, source));
    if (offset == 0) {
      return PlaylistSongPage(songs: _songs, hasMore: true, nextOffset: 100);
    }
    if (failSecondPage) throw StateError('second page offline');
    return PlaylistSongPage(songs: [
      Song(
          id: 'second-page',
          name: '第二页歌曲',
          source: source,
          artists: const [],
          album: const Album(id: 0, name: ''),
          durationMs: 180000)
    ], hasMore: false, nextOffset: 200);
  }
}

class _HomeRoaming extends RoamingController {
  _HomeRoaming(PlayerController player, AuthController auth)
      : super(player: player, auth: auth);
  final result = Completer<bool>();
  int starts = 0;
  String? requestedMode;
  bool pending = false;
  @override
  bool get loading => pending;
  @override
  List<RoamingMode> get modes => const [
        RoamingMode(id: 'drive-real', name: '驾车'),
        RoamingMode(id: 'library-real', name: '图书馆'),
        RoamingMode(id: 'douyin-real', name: '抖音漫游'),
      ];
  @override
  Future<void> loadModes() async {}
  @override
  Future<bool> start({String? modeId}) async {
    pending = true;
    requestedMode = modeId;
    starts++;
    notifyListeners();
    final started = await result.future;
    pending = false;
    notifyListeners();
    return started;
  }
}

class _ManyHomeRoaming extends _HomeRoaming {
  _ManyHomeRoaming(super.player, super.auth);

  @override
  List<RoamingMode> get modes => [
        for (var index = 0; index < 12; index++)
          RoamingMode(
              id: 'scene-$index', name: index == 0 ? '驾车' : '测试场景 $index'),
        const RoamingMode(id: 'scene-0', name: '驾车'),
        const RoamingMode(id: 'recommended', name: '为你推荐'),
      ];
}
