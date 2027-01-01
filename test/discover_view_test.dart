import 'dart:async';

import 'package:duck_music/core/api/music_api.dart';
import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/models/playlist.dart';
import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/core/player/player_controller.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/discover/discover_view.dart';
import 'package:duck_music/features/discover/desktop_browse_widgets.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:duck_music/features/playlists/playlist_detail_view.dart';
import 'package:duck_music/widgets/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('desktop shelf exposes only available page arrows on hover',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
      width: 388,
      height: 170,
      child: DesktopBrowseShelf(
          count: 5,
          columns: 3,
          coverSize: 100,
          itemBuilder: (_, index) => Center(child: Text('封面$index'))),
    ))));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(500, 300));
    addTearDown(mouse.removePointer);
    expect(find.byTooltip('向右翻页'), findsNothing);
    await mouse.moveTo(const Offset(130, 50));
    await tester.pumpAndSettle();
    expect(find.byTooltip('向左翻页'), findsNothing);
    await tester.tap(find.byTooltip('向右翻页'));
    await tester.pumpAndSettle();
    expect(find.text('封面4').hitTestable(), findsOneWidget);
    expect(find.byTooltip('向右翻页'), findsNothing);
    await tester.tap(find.byTooltip('向左翻页'));
    await tester.pumpAndSettle();
    expect(find.text('封面0').hitTestable(), findsOneWidget);
    await mouse.moveTo(const Offset(500, 300));
    await tester.pumpAndSettle();
    expect(find.byTooltip('向右翻页'), findsNothing);
  });

  testWidgets('desktop home shows its sections in reference order',
      (tester) async {
    await _pumpDiscover(tester, _FakeDiscoverMusicApi(),
        desktopBrowse: true, size: const Size(1280, 1400));
    final home = find.byKey(const PageStorageKey('desktop-home-scroll'));
    expect(home, findsOneWidget);
    final labels = ['每日精选', '最近播放', '常听艺人的新作', '为你挑选'];
    final positions = [
      for (final label in labels)
        tester
            .getTopLeft(find.descendant(of: home, matching: find.text(label)))
            .dy,
    ];
    expect(positions, orderedEquals(positions.toList()..sort()));
    expect(tester.getTopLeft(find.text('此刻想听')).dx,
        greaterThan(tester.getTopLeft(find.text('每日精选')).dx));
    expect(find.text('新歌速递'), findsNothing);
  });

  testWidgets('desktop discovery browses sections and returns from detail',
      (tester) async {
    await _pumpDiscover(tester, _FakeDiscoverMusicApi(),
        desktopBrowse: true,
        desktopDiscovery: true,
        size: const Size(1280, 1600));
    final labels = ['精选歌单', '新歌速递', '排行榜', '新碟上架'];
    final positions = [
      for (final label in labels) tester.getTopLeft(find.text(label)).dy,
    ];
    expect(positions, orderedEquals(positions.toList()..sort()));
    expect(find.text('每日精选'), findsNothing);
    await tester.tap(find.text('测试精选歌单').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistDetailView), findsOneWidget);
    await tester.tap(find.byTooltip('返回').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.byKey(const PageStorageKey('desktop-discover-scroll')),
        findsOneWidget);
    expect(find.text('测试精选歌单'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop categories ignore stale playlist responses',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    final rock = Completer<List<Playlist>>();
    final folk = Completer<List<Playlist>>();
    api.loadCategory =
        (category) => category == '摇滚' ? rock.future : folk.future;
    await _pumpDiscover(tester, api,
        desktopBrowse: true, desktopDiscovery: true);
    await tester.tap(find.byKey(const ValueKey('desktop-category-摇滚')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('desktop-category-民谣')));
    await tester.pump();
    expect(api.categories, ['摇滚', '民谣']);
    folk.complete([Playlist(id: 92, name: '民谣精选')]);
    await tester.pumpAndSettle();
    expect(find.text('民谣精选'), findsOneWidget);
    rock.complete([Playlist(id: 91, name: '摇滚精选')]);
    await tester.pumpAndSettle();
    expect(find.text('民谣精选'), findsOneWidget);
    expect(find.text('摇滚精选'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('desktop-category-推荐')));
    await tester.pumpAndSettle();
    expect(find.text('测试精选歌单'), findsOneWidget);
    expect(find.text('民谣精选'), findsNothing);
  });

  testWidgets('desktop charts retry a preview and open the full chart',
      (tester) async {
    final api = _FakeDiscoverMusicApi()..failChartPreview = true;
    await _pumpDiscover(tester, api,
        desktopBrowse: true,
        desktopDiscovery: true,
        size: const Size(1280, 1600));

    expect(api.chartPreviewRequests, [(72, 'qq')]);
    expect(find.text('重试预览'), findsOneWidget);
    api.failChartPreview = false;
    await tester.tap(find.text('重试预览'));
    await tester.pumpAndSettle();
    expect(api.chartPreviewRequests, [(72, 'qq'), (72, 'qq')]);
    for (var i = 1; i <= 3; i++) {
      expect(find.text('榜单歌曲 $i'), findsOneWidget);
    }
    expect(find.text('榜单歌曲 4'), findsNothing);
    expect(api.chartDetailRequests, isEmpty);

    await tester.tap(find.text('测试排行榜'));
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistDetailView), findsOneWidget);
    expect(api.chartDetailRequests, [(72, 'qq')]);
    expect(find.text('榜单歌曲 4').hitTestable(), findsOneWidget);
  });

  testWidgets('new songs paginate at a narrow desktop width with large text',
      (tester) async {
    final api = _FakeDiscoverMusicApi()
      ..daily.addAll(List.generate(18, _testSong));
    await _pumpDiscover(tester, api,
        desktopBrowse: true,
        desktopDiscovery: true,
        textScale: 1.8,
        size: const Size(920, 1350));
    final previous = find.byTooltip('上一页新歌');
    final next = find.byTooltip('下一页新歌');
    IconButton button(Finder tooltip) => tester.widget<IconButton>(
        find.ancestor(of: tooltip, matching: find.byType(IconButton)).first);
    expect(button(previous).onPressed, isNull);
    expect(find.text('每日歌曲'), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('每日歌曲'), findsNothing);
    expect(find.text('推荐歌曲 10'), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('推荐歌曲 19'), findsOneWidget);
    expect(button(next).onPressed, isNull);
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(find.text('推荐歌曲 10'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android collapsed header keeps search below the display cutout',
      (tester) async {
    var searches = 0;
    final api = _FakeDiscoverMusicApi();
    api.daily.addAll(List.generate(
      20,
      (index) => Song(
        id: 'scroll-$index',
        name: '滚动歌曲 $index',
        source: 'qq',
        artists: const [Artist(id: 7, name: '每日歌手')],
        album: const Album(id: 8, name: '每日专辑'),
        durationMs: 180000,
      ),
    ));
    await _pumpDiscover(
      tester,
      api,
      size: const Size(390, 844),
      platform: TargetPlatform.android,
      topInset: 44,
      onSearch: () => searches++,
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -360));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!
          .offset,
      greaterThan(300),
    );

    final search = find.byTooltip('搜索').hitTestable();
    expect(search, findsOneWidget);
    expect(tester.getTopLeft(search).dy, greaterThanOrEqualTo(44));
    expect(tester.getBottomRight(search).dy, lessThanOrEqualTo(100));
    expect(find.text('探索').hitTestable(), findsOneWidget);
    await tester.tap(search);
    await tester.pump();
    expect(searches, 1);
  });

  testWidgets('albums are usable while daily recommendations are loading',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    final daily = Completer<List<Song>>();
    final albums = Completer<List<Album>>();
    api.loadDaily = () => daily.future;
    api.loadAlbums = () => albums.future;
    await _pumpDiscover(tester, api, settle: false);

    albums.complete(api.albums);
    await tester.pump();
    await tester.pump();

    expect(find.text('测试新专辑').hitTestable(), findsOneWidget);
    expect(find.byType(GSkeletonList), findsOneWidget);
    expect(find.byTooltip('播放每日推荐'), findsNothing);

    await tester.tap(find.text('测试新专辑'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(PlaylistDetailView), findsOneWidget);
    expect(api.albumDetailRequests.single, ('0035Y3b01o1BsG', 'qq'));
    daily.complete(api.daily);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('daily recommendations appear while albums are loading',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    final daily = Completer<List<Song>>();
    final albums = Completer<List<Album>>();
    api.loadDaily = () => daily.future;
    api.loadAlbums = () => albums.future;
    await _pumpDiscover(tester, api, settle: false);

    daily.complete(api.daily);
    await tester.pump();
    await tester.pump();

    expect(find.byTooltip('播放每日推荐').hitTestable(), findsOneWidget);
    expect(find.text('每日歌曲'), findsNWidgets(2));
    expect(find.byType(GSkeletonList), findsNothing);
    expect(find.byType(GSkeleton), findsWidgets);
    expect(find.text('测试新专辑'), findsNothing);

    albums.complete(api.albums);
    await tester.pumpAndSettle();
    expect(find.text('测试新专辑'), findsOneWidget);
    expect(find.byType(GSkeleton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('daily failure exposes its retry before albums finish loading',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    final daily = Completer<List<Song>>();
    final albums = Completer<List<Album>>();
    api.loadDaily = () => daily.future;
    api.loadAlbums = () => albums.future;
    await _pumpDiscover(tester, api, settle: false);

    daily.completeError(StateError('daily offline'));
    await tester.pump();
    await tester.pump();

    expect(find.text('重试每日推荐'), findsOneWidget);
    expect(find.byType(GSkeleton), findsWidgets);
    albums.complete(api.albums);
    await tester.pumpAndSettle();
    expect(find.text('测试新专辑').hitTestable(), findsOneWidget);

    final retry = Completer<List<Song>>();
    api.loadDaily = () => retry.future;
    await tester.tap(find.text('重试每日推荐'));
    await tester.tap(find.text('重试每日推荐'));
    await tester.pump();

    expect(api.dailyRequests, 2);
    expect(api.albumRequests, 1);
    expect(find.text('测试新专辑').hitTestable(), findsOneWidget);
    expect(find.byType(GSkeletonList), findsOneWidget);
    retry.complete(api.daily);
    await tester.pumpAndSettle();

    expect(find.byTooltip('播放每日推荐'), findsOneWidget);
    expect(find.text('重试每日推荐'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('album failure preserves daily music and retries only albums',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    final albums = Completer<List<Album>>();
    api.loadAlbums = () => albums.future;
    await _pumpDiscover(tester, api, settle: false);
    albums.completeError(StateError('albums offline'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('播放每日推荐').hitTestable(), findsOneWidget);
    expect(find.text('每日歌曲'), findsNWidgets(2));
    expect(find.text('重试最新专辑'), findsOneWidget);

    final retry = Completer<List<Album>>();
    api.loadAlbums = () => retry.future;
    await tester.tap(find.text('重试最新专辑'));
    await tester.pump();

    expect(api.dailyRequests, 1);
    expect(api.albumRequests, 2);
    expect(find.byTooltip('播放每日推荐').hitTestable(), findsOneWidget);
    retry.complete(api.albums);
    await tester.pumpAndSettle();

    expect(find.text('测试新专辑'), findsOneWidget);
    expect(find.text('重试最新专辑'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('refresh reuses each in-flight initial request', (tester) async {
    final api = _FakeDiscoverMusicApi();
    final daily = Completer<List<Song>>();
    final albums = Completer<List<Album>>();
    api.loadDaily = () => daily.future;
    api.loadAlbums = () => albums.future;
    await _pumpDiscover(tester, api, settle: false);
    final onRefresh = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh;

    final firstRefresh = onRefresh();
    final secondRefresh = onRefresh();
    await tester.pump();
    expect(api.dailyRequests, 1);
    expect(api.albumRequests, 1);

    daily.complete(api.daily);
    albums.complete(api.albums);
    await Future.wait([firstRefresh, secondRefresh]);
    await tester.pumpAndSettle();

    expect(find.text('测试新专辑'), findsOneWidget);
    expect(find.byTooltip('播放每日推荐'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('refresh updates a completed section while retaining the other',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    await _pumpDiscover(tester, api);
    final daily = Completer<List<Song>>();
    final albums = Completer<List<Album>>();
    api.loadDaily = () => daily.future;
    api.loadAlbums = () => albums.future;
    final refresh = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    await tester.pump();

    albums.complete([const Album(id: 77, name: '刚刚更新的专辑')]);
    await tester.pump();
    await tester.pump();

    expect(find.text('刚刚更新的专辑').hitTestable(), findsOneWidget);
    expect(find.text('每日歌曲'), findsNWidgets(2));
    expect(find.byType(GSkeleton), findsNothing);

    daily.complete([_testSong(0)]);
    await refresh;
    await tester.pumpAndSettle();

    expect(find.text('推荐歌曲 2'), findsNWidgets(2));
    expect(find.text('刚刚更新的专辑'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('latest albums appear before daily recommendations',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    await _pumpDiscover(tester, api);

    final latestTitle = find.descendant(
      of: find.byType(SectionHeader),
      matching: find.text('最新专辑'),
    );
    final dailyTitle = find.descendant(
      of: find.byType(SectionHeader),
      matching: find.text('每日推荐'),
    );

    expect(
      tester.getTopLeft(latestTitle).dy,
      lessThan(tester.getTopLeft(dailyTitle).dy),
    );
  });

  testWidgets('latest album opens its song detail page with current source',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    await _pumpDiscover(tester, api);

    await tester.tap(find.text('测试新专辑'));
    await tester.pumpAndSettle();

    expect(find.byType(PlaylistDetailView), findsOneWidget);
    final detail = tester.widget<PlaylistDetailView>(
      find.byType(PlaylistDetailView),
    );
    expect(detail.playlist.id, 42);
    expect(detail.playlist.name, '测试新专辑');
    expect(detail.playlist.source, 'qq');
    expect(api.albumDetailRequests.single, ('0035Y3b01o1BsG', 'qq'));
    expect(find.byTooltip('收藏歌单'), findsNothing);
    expect(find.byTooltip('加入我的歌单'), findsNothing);
  });

  testWidgets('desktop latest albums provide previous and next controls',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    await _pumpDiscover(tester, api);

    final albumList = find.byWidgetPredicate(
      (widget) =>
          widget is ListView && widget.scrollDirection == Axis.horizontal,
    );
    final scrollable = find.descendant(
      of: albumList,
      matching: find.byType(Scrollable),
    );
    expect(find.byTooltip('上一组专辑'), findsOneWidget);
    expect(find.byTooltip('下一组专辑'), findsOneWidget);
    expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);

    await tester.tap(find.byTooltip('下一组专辑'));
    await tester.pumpAndSettle();

    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      greaterThan(0),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow desktop windows keep latest album controls',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    await _pumpDiscover(
      tester,
      api,
      size: const Size(620, 700),
      platform: TargetPlatform.macOS,
    );

    expect(find.byTooltip('上一组专辑'), findsOneWidget);
    expect(find.byTooltip('下一组专辑'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android first screen starts with featured and recent music',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    await _pumpDiscover(
      tester,
      api,
      size: const Size(390, 720),
      platform: TargetPlatform.android,
    );

    expect(find.text('专属精选').hitTestable(), findsOneWidget);
    expect(find.text('最近播放').hitTestable(), findsOneWidget);
    expect(find.byTooltip('播放每日推荐').hitTestable(), findsOneWidget);
    expect(find.text('最新专辑'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('refresh keeps content interactive and preserves scroll position',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    api.daily.addAll(List.generate(20, _testSong));
    await _pumpDiscover(
      tester,
      api,
      size: const Size(390, 720),
      platform: TargetPlatform.android,
    );
    final scrollable = find
        .byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        )
        .first;
    final position = tester.state<ScrollableState>(scrollable).position;
    final playlist = find.text('测试精选歌单');
    await tester.scrollUntilVisible(playlist, 180, scrollable: scrollable);
    await Scrollable.ensureVisible(tester.element(playlist), alignment: .5);
    await tester.pumpAndSettle();
    final scrollOffset = position.pixels;
    final playlistTop = tester.getTopLeft(playlist).dy;
    final daily = Completer<List<Song>>();
    final albums = Completer<List<Album>>();
    api.loadDaily = () => daily.future;
    api.loadAlbums = () => albums.future;

    final refresh = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    await tester.pump();

    expect(find.byType(GSkeleton), findsNothing);
    expect(playlist.hitTestable(), findsOneWidget);
    expect(position.pixels, scrollOffset);
    expect(tester.getTopLeft(playlist).dy, playlistTop);

    await tester.tap(playlist.hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistDetailView), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    daily.complete(api.daily);
    albums.complete(api.albums);
    await refresh;
    await tester.pumpAndSettle();

    expect(position.pixels, scrollOffset);
    expect(api.dailyRequests, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed refresh retains music and retries only its section',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    await _pumpDiscover(tester, api);
    final daily = Completer<List<Song>>();
    api.loadDaily = () => daily.future;
    final errors = <Object>[];
    final refresh = tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    final handledRefresh = refresh.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) => errors.add(error),
    );
    await tester.pump();

    daily.completeError(StateError('offline'));
    await handledRefresh;
    await tester.pumpAndSettle();

    expect(errors, isEmpty);
    expect(find.text('测试新专辑'), findsOneWidget);
    expect(find.text('每日歌曲'), findsNWidgets(2));
    expect(find.text('重试每日推荐'), findsOneWidget);

    api.loadDaily = null;
    await tester.tap(find.text('重试每日推荐'));
    await tester.pumpAndSettle();

    expect(api.dailyRequests, 3);
    expect(api.albumRequests, 2);
    expect(find.text('测试新专辑'), findsOneWidget);
    expect(find.text('重试每日推荐'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android first load reserves the featured and recent layout',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    final daily = Completer<List<Song>>();
    api.loadDaily = () => daily.future;
    await _pumpDiscover(
      tester,
      api,
      size: const Size(390, 720),
      platform: TargetPlatform.android,
      settle: false,
    );

    expect(find.byType(GSkeleton), findsWidgets);
    expect(find.text('最近播放'), findsOneWidget);
    final loadingRecentTop = tester.getTopLeft(find.text('最近播放')).dy;

    daily.complete(api.daily);
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(find.text('最近播放')).dy, loadingRecentTop);
    expect(find.byType(GSkeleton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('short content still responds to pull to refresh',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    api.daily.clear();
    api.albums.clear();
    await _pumpDiscover(
      tester,
      api,
      size: const Size(390, 1200),
      platform: TargetPlatform.android,
    );

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 350));
    await tester.pumpAndSettle();

    expect(api.dailyRequests, 2);
    expect(api.albumRequests, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('small Android screen supports large text without overflowing',
      (tester) async {
    final api = _FakeDiscoverMusicApi();
    await _pumpDiscover(
      tester,
      api,
      size: const Size(320, 740),
      platform: TargetPlatform.android,
      textScale: 2,
    );

    final scrollable = find
        .byWidgetPredicate((widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down)
        .first;
    final playlist = find.text('测试精选歌单');
    await tester.scrollUntilVisible(playlist, 180, scrollable: scrollable);
    await Scrollable.ensureVisible(tester.element(playlist), alignment: .5);
    await tester.pumpAndSettle();

    expect(playlist.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpDiscover(
  WidgetTester tester,
  _FakeDiscoverMusicApi api, {
  Size size = const Size(1000, 1000),
  TargetPlatform platform = TargetPlatform.macOS,
  double textScale = 1,
  double topInset = 0,
  bool desktopBrowse = false,
  bool desktopDiscovery = false,
  VoidCallback? onSearch,
  bool settle = true,
}) async {
  SharedPreferences.setMockInitialValues(const {});
  final settings = SettingsController();
  await settings.setSource('qq');
  final player = PlayerController(settings: settings);
  final auth = AuthController();
  addTearDown(player.dispose);
  addTearDown(settings.dispose);
  addTearDown(auth.dispose);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<PlayerController>.value(value: player),
        ChangeNotifierProvider<SettingsController>.value(value: settings),
        ChangeNotifierProvider<AuthController>.value(value: auth),
      ],
      child: MaterialApp(
        theme: AppTheme.byId('light').data.copyWith(platform: platform),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            padding: EdgeInsets.only(top: topInset),
            viewPadding: EdgeInsets.only(top: topInset),
          ),
          child: child!,
        ),
        home: DiscoverView(
          api: api,
          onSearch: onSearch,
          desktopBrowse: desktopBrowse,
          desktopDiscovery: desktopDiscovery,
        ),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

class _FakeDiscoverMusicApi extends MusicApi {
  final albumDetailRequests = <(String, String)>[];
  final chartPreviewRequests = <(int, String)>[];
  final chartDetailRequests = <(int, String)>[];
  bool failChartPreview = false;
  Future<List<Song>> Function()? loadDaily;
  Future<List<Album>> Function()? loadAlbums;
  Future<List<Playlist>> Function(String? category)? loadCategory;
  final categories = <String?>[];
  int dailyRequests = 0;
  int albumRequests = 0;

  final List<Song> daily = [
    Song(
      id: 'daily-1',
      name: '每日歌曲',
      source: 'qq',
      artists: const [Artist(id: 7, name: '每日歌手')],
      album: const Album(id: 8, name: '每日专辑'),
      durationMs: 180000,
    ),
  ];

  final albums = [
    const Album(
      id: 42,
      sourceId: '0035Y3b01o1BsG',
      name: '测试新专辑',
    ),
    const Album(id: 43, name: '测试新专辑 2'),
    const Album(id: 44, name: '测试新专辑 3'),
    const Album(id: 45, name: '测试新专辑 4'),
    const Album(id: 46, name: '测试新专辑 5'),
    const Album(id: 47, name: '测试新专辑 6'),
    const Album(id: 48, name: '测试新专辑 7'),
    const Album(id: 49, name: '测试新专辑 8'),
  ];

  @override
  Future<List<Playlist>> getRecommendedPlaylists(
          {String source = 'netease', int limit = 20}) async =>
      [Playlist(id: 71, source: source, name: '测试精选歌单')];

  @override
  Future<List<Playlist>> getTopPlaylists({
    String source = 'netease',
    String? category,
    int offset = 0,
    int limit = 20,
  }) async {
    categories.add(category);
    return await loadCategory?.call(category) ?? [];
  }

  @override
  Future<List<Playlist>> getTopLists({String source = 'netease'}) async =>
      [Playlist(id: 72, source: source, name: '测试排行榜')];

  @override
  Future<List<Song>> getTopListPreview(int id,
      {String source = 'netease'}) async {
    chartPreviewRequests.add((id, source));
    if (failChartPreview) throw StateError('Chart preview unavailable');
    return _chartSongs(source);
  }

  @override
  Future<List<Song>> getTopListDetail(int id,
      {String source = 'netease'}) async {
    chartDetailRequests.add((id, source));
    return _chartSongs(source);
  }

  List<Song> _chartSongs(String source) => List.generate(
        4,
        (index) => Song(
          id: 'chart-$index',
          name: '榜单歌曲 ${index + 1}',
          source: source,
          artists: const [Artist(id: 7, name: '测试艺人')],
          album: const Album(id: 8, name: '测试专辑'),
          durationMs: 180000,
        ),
      );

  @override
  Future<PlaylistSongPage> getPlaylistPage(String id,
          {required String source, int offset = 0, int limit = 100}) async =>
      PlaylistSongPage(songs: daily, hasMore: false, nextOffset: daily.length);

  @override
  Future<List<Song>> getDailyRecommend({String source = 'netease'}) async {
    dailyRequests++;
    if (loadDaily != null) return loadDaily!();
    return daily;
  }

  @override
  Future<List<Album>> getNewestAlbums({String source = 'netease'}) async {
    albumRequests++;
    if (loadAlbums != null) return loadAlbums!();
    return albums;
  }

  @override
  Future<List<Song>> getAlbumDetail(
    String id, {
    String source = 'netease',
    int offset = 0,
    int limit = 100,
  }) async {
    albumDetailRequests.add((id, source));
    return daily;
  }
}

Song _testSong(int index) => Song(
      id: 'daily-${index + 2}',
      name: '推荐歌曲 ${index + 2}',
      source: 'qq',
      artists: const [Artist(id: 7, name: '每日歌手')],
      album: const Album(id: 8, name: '每日专辑'),
      durationMs: 180000,
    );
