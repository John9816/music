import 'dart:async';

import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/core/player/player_controller.dart';
import 'package:duck_music/core/services/sleep_timer.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/home/mobile_navigation.dart';
import 'package:duck_music/features/player/player_view.dart';
import 'package:duck_music/features/profile/profile_view.dart';
import 'package:duck_music/features/search/search_view.dart';
import 'package:duck_music/widgets/tunefree_glyphs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Bounds from the existing 1272 x 2772 / 3.5 reference, not from the app.
void main() {
  testWidgets('profile uses the reference centered toolbar and account card',
      (tester) async {
    await _pump(tester, const ProfileView(embedded: true));
    final title = find.text('我的');
    expect(tester.getCenter(title).dx, closeTo(1272 / 7, .5));
    expect(tester.widget<Text>(title).style!.fontSize, 14.3);
    expect(find.byTooltip('设置'), findsNothing);
    final account =
        tester.getRect(find.byKey(const ValueKey('profile-account-card')));
    expect(account.left, 18);
    expect(account.top, closeTo(352 / 3.5, .6));
    expect(account.width, closeTo(1146 / 3.5, .6));
    expect(account.height, closeTo(367 / 3.5, .6));
    expect(find.text('编辑资料'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile navigation matches the reference geometry and selection',
      (tester) async {
    var selected = 0;
    await _pump(
      tester,
      Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: StatefulBuilder(
            builder: (_, update) => MobileNavigation(
              selected: selected,
              onSelect: (index) => update(() => selected = index),
            ),
          ),
        ),
      ),
    );
    Finder destination(String label) => find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == label);
    expect(tester.widget<Text>(find.text('探索')).style!.fontSize, 11);
    expect(tester.getSize(find.byType(MobileNavigation)).height,
        closeTo(45.1, .01));
    expect(tester.getSize(destination('资料库')).width,
        greaterThanOrEqualTo(kMinInteractiveDimension));
    expect(tester.widget<Semantics>(destination('探索')).properties.selected,
        isTrue);
    expect(find.byKey(const ValueKey('mobile-nav-indicator-0')), findsNothing);
    await tester.tap(find.text('资料库'));
    await tester.pumpAndSettle();
    expect(tester.widget<Semantics>(destination('探索')).properties.selected,
        isFalse);
    expect(tester.widget<Semantics>(destination('资料库')).properties.selected,
        isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'android search shows compact inline source capsule and browse categories',
      (tester) async {
    await _pump(tester, const SearchView());
    expect(find.byKey(const ValueKey('search-source-picker')), findsOneWidget);
    expect(find.text('分类浏览'), findsOneWidget);
    expect(find.text('综艺'), findsOneWidget);
    expect(find.text('流行'), findsOneWidget);
    expect(find.text('搜索推荐'), findsNothing);
    expect(find.byType(RoamingWaveGlyph), findsOneWidget);
    await tester.tap(find.byTooltip('听歌识曲'));
    await tester.pumpAndSettle();
    expect(find.text('开始听歌识曲'), findsOneWidget);
    expect(find.text('选择音频片段识别'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('分类浏览'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'android player renders quality pill, custom utility glyphs, and lyric actions',
      (tester) async {
    SharedPreferences.setMockInitialValues(const {});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1272 / 3.5, 2772 / 3.5);
    final auth = AuthController();
    final settings = SettingsController();
    final player = _ReferenceTestPlayer(settings);
    final timer = SleepTimer();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      player.dispose();
      auth.dispose();
      settings.dispose();
      timer.dispose();
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<SettingsController>.value(value: settings),
        ChangeNotifierProvider<PlayerController>.value(value: player),
        ChangeNotifierProvider<SleepTimer>.value(value: timer),
      ],
      child: MaterialApp(
        theme: AppTheme.forAccent('rhythmRed', dark: true)
            .data
            .copyWith(platform: TargetPlatform.android),
        builder: (_, child) => MediaQuery(
          data: const MediaQueryData(
            size: Size(1272 / 3.5, 2772 / 3.5),
            padding: EdgeInsets.only(top: 143 / 3.5, bottom: 16),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: const PlayerView(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile-quality-pill')), findsOneWidget);
    expect(find.byType(LyricQuoteBubbleGlyph), findsOneWidget);
    expect(find.byType(AudioOutputGlyph), findsOneWidget);

    await tester.tap(find.byTooltip('更换播放页皮肤'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player-skin-picker')), findsOneWidget);
    await tester.tap(find.byTooltip('关闭皮肤选择'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('显示歌词'));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('lyric-floating-actions')), findsOneWidget);
    expect(find.byTooltip('歌词设置'), findsOneWidget);
    expect(find.byTooltip('播放页皮肤'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Song.fromUserLibraryItem falls back across common cover field names',
      () {
    final fromPic = Song.fromUserLibraryItem({
      'songId': '101',
      'name': '船帆',
      'artist': '赵政豪',
      'picUrl': 'https://example.com/a.jpg',
    });
    expect(fromPic.album.picUrl, 'https://example.com/a.jpg');

    final fromNested = Song.fromUserLibraryItem({
      'songId': '102',
      'name': '小宇',
      'artistName': '蓝心羽',
      'album': {'name': '专辑', 'picUrl': 'https://example.com/b.jpg'},
    });
    expect(fromNested.album.name, '专辑');
    expect(fromNested.album.picUrl, 'https://example.com/b.jpg');
  });
}

class _ReferenceTestPlayer extends PlayerController {
  _ReferenceTestPlayer(SettingsController settings) : super(settings: settings);

  final _positions = StreamController<Duration>.broadcast();
  final Song _song = Song(
    id: 'ref-1',
    name: '参考测试曲',
    source: 'netease',
    artists: const [Artist(id: 1, name: '测试歌手')],
    album: const Album(id: 1, name: '测试专辑'),
    durationMs: 190000,
  );

  @override
  Song? get current => _song;

  @override
  List<Song> get queue => [_song];

  @override
  int get queueIndex => 0;

  @override
  bool get playing => false;

  @override
  String get lyric => '[00:00.00]第一句参考歌词\n[00:05.00]第二句参考歌词';

  @override
  Duration get position => const Duration(seconds: 12);

  @override
  Stream<Duration> get positionStream => _positions.stream;

  @override
  Duration? get duration => const Duration(minutes: 3, seconds: 10);

  @override
  void dispose() {
    _positions.close();
    super.dispose();
  }
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  SharedPreferences.setMockInitialValues(const {});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1272 / 3.5, 2772 / 3.5);
  final auth = AuthController();
  final settings = SettingsController();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    auth.dispose();
    settings.dispose();
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthController>.value(value: auth),
      ChangeNotifierProvider<SettingsController>.value(value: settings),
    ],
    child: MaterialApp(
      theme: AppTheme.forAccent('rhythmRed', dark: true)
          .data
          .copyWith(platform: TargetPlatform.android),
      builder: (_, child) => MediaQuery(
        data: const MediaQueryData(
          size: Size(1272 / 3.5, 2772 / 3.5),
          padding: EdgeInsets.only(top: 143 / 3.5, bottom: 16),
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: child,
    ),
  ));
  await tester.pumpAndSettle();
}
