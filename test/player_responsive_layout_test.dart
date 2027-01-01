import 'dart:async';

import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/core/player/player_controller.dart';
import 'package:duck_music/core/services/sleep_timer.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/player/mini_player.dart';
import 'package:duck_music/features/player/karaoke_lyric_text.dart';
import 'package:duck_music/features/player/player_view.dart';
import 'package:duck_music/features/settings/lyric_settings_view.dart';
import 'package:duck_music/widgets/glass.dart' show GProgressBar;
import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoSlider;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(const {}));

  testWidgets('Android volume control changes audio and exposes slider actions',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await _pumpPlayer(tester, const Size(363.4, 792));
      final volume = find.byKey(const ValueKey('mobile-player-volume'));
      expect(volume, findsOneWidget);
      final player = tester.element(volume).read<PlayerController>();
      final bounds = tester.getRect(volume);
      expect(bounds.width, closeTo(312.6, 1));
      expect(
          bounds.top, greaterThan(tester.getRect(find.byTooltip('播放')).bottom));
      expect(bounds.bottom,
          lessThanOrEqualTo(tester.getRect(find.byTooltip('显示歌词')).top));
      final track = tester
          .getRect(find.descendant(of: volume, matching: find.byType(Slider)));
      await tester
          .tapAt(Offset(track.left + track.width * .25, track.center.dy));
      await tester.pumpAndSettle();
      expect(player.volume, closeTo(.25, .03));
      final node = tester.getSemantics(find.bySemanticsLabel('25%, 播放器音量'));
      expect(
          node.getSemanticsData().hasAction(SemanticsAction.increase), isTrue);
      node.owner!.performAction(node.id, SemanticsAction.increase);
      await tester.pumpAndSettle();
      expect(player.volume, closeTo(.3, .03));
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('Android utility icons open lyrics without visible pill labels',
      (tester) async {
    await _pumpPlayer(tester, const Size(363.4, 792));
    expect(find.text('歌词'), findsNothing);
    expect(find.text('设备'), findsNothing);
    expect(find.text('队列'), findsNothing);
    expect(tester.getSize(find.byTooltip('播放')).width, closeTo(72.6, .1));
    expect(tester.getSize(find.byTooltip('上一首')).width, closeTo(57.7, .1));
    expect(tester.getSize(find.byTooltip('收起播放器')).height, closeTo(31, .1));
    for (final label in ['显示歌词', '音频输出', '播放队列']) {
      expect(tester.getSize(find.byTooltip(label)).width, closeTo(40, .1));
    }
    final progress = find.bySemanticsLabel('01:00，总时长04:00, 播放进度');
    expect(progress, findsOneWidget);
    await tester.tap(find.byTooltip('显示歌词'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lyric-title')), findsOneWidget);
    await tester.tap(find.byTooltip('返回封面'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('播放').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android volume failure coalesces drag update notifications',
      (tester) async {
    await _pumpPlayer(tester, const Size(363.4, 792));
    final volume = find.byKey(const ValueKey('mobile-player-volume'));
    final player =
        tester.element(volume).read<PlayerController>() as _ResponsivePlayer;
    final gate = Completer<void>();
    player.volumeGate = gate;
    final bounds = tester.getRect(volume);
    final gesture = await tester.startGesture(bounds.center);
    for (final fraction in [.3, .5, .7]) {
      await gesture.moveTo(
          Offset(bounds.left + bounds.width * fraction, bounds.center.dy));
      await tester.pump();
    }
    await gesture.up();
    gate.completeError(StateError('Native volume failed'));
    await tester.pumpAndSettle();
    expect(find.text('暂时无法调整音量，请重试'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('暂时无法调整音量，请重试'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android lyrics show song identity and return through its cover',
      (tester) async {
    await _pumpPlayer(tester, const Size(363.4, 792));
    await tester.tap(find.byTooltip('显示歌词'));
    await tester.pumpAndSettle();
    final header = find.byKey(const ValueKey('lyric-title'));
    final title = find.descendant(of: header, matching: find.text('第一首测试歌曲'));
    expect(title.hitTestable(), findsOneWidget);
    expect(tester.widget<Text>(title).style!.fontSize, 20);
    expect(find.descendant(of: header, matching: find.text('测试歌手')),
        findsOneWidget);
    final cover = find.byKey(const ValueKey('lyric-cover-return'));
    expect(tester.getSize(cover), const Size(65.1, 65.1));
    await tester.tap(cover);
    await tester.pumpAndSettle();
    expect(find.byTooltip('播放').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(320, 700), const Size(812, 375)]) {
    testWidgets('Android lyrics remain usable at $size and 2x text',
        (tester) async {
      await _pumpPlayer(tester, size, textScale: 2);
      await tester.ensureVisible(find.byTooltip('显示歌词'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('显示歌词'));
      await tester.pumpAndSettle();
      final cover = find.byKey(const ValueKey('lyric-cover-return'));
      expect(cover.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(cover);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('播放'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('播放').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final textScale in [1.0, 1.5]) {
    testWidgets('320 wide player keeps controls usable at $textScale text',
        (tester) async {
      await _pumpPlayer(tester, const Size(320, 700), textScale: textScale);

      expect(tester.takeException(), isNull);
      _expectVisibleTargets(tester, const Size(320, 700), [
        '收起播放器',
        '播放',
        '上一首',
        '下一首',
        '收藏歌曲',
        '音频输出',
        '播放队列',
        '更多',
        '切换音质',
      ]);

      await tester.tap(find.byTooltip('播放'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('暂停'), findsOneWidget);
      await tester.tap(find.byTooltip('下一首'));
      await tester.pumpAndSettle();
      expect(find.text('第二首测试歌曲'), findsOneWidget);
      await tester.tap(find.byTooltip('上一首'));
      await tester.pumpAndSettle();
      expect(find.text('第一首测试歌曲'), findsOneWidget);
      await tester.tap(find.byTooltip('收藏歌曲'));
      await tester.pumpAndSettle();
      expect(find.text('请先登录后再收藏'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        '812 landscape player separates cover and controls at '
        '$textScale text', (tester) async {
      await _pumpPlayer(tester, const Size(812, 375), textScale: textScale);

      expect(tester.takeException(), isNull);
      final cover =
          tester.getRect(find.byKey(const ValueKey('mobile-player-artwork')));
      final play = tester.getRect(find.byTooltip('播放'));
      expect(cover.right, lessThan(play.left));
      _expectVisibleTargets(tester, const Size(812, 375), [
        '播放',
        '上一首',
        '下一首',
        '收藏歌曲',
        '播放队列',
        '切换音质',
      ]);
      await tester.tap(find.byTooltip('播放'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('暂停'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^(查看歌词|显示歌词)$')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('lyric-title')), findsOneWidget);
      expect(find.byTooltip('暂停').hitTestable(), findsNothing);
      await tester.tap(find.byTooltip('返回封面'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('暂停').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('low portrait height can scroll to the playback queue',
      (tester) async {
    await _pumpPlayer(tester, const Size(320, 430), textScale: 1.5);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.byTooltip('播放队列'));
    await tester.pumpAndSettle();
    _expectVisibleTargets(tester, const Size(320, 430), ['播放队列']);
    await tester.tap(find.byTooltip('播放队列'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭播放队列'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rotating the player keeps the selected lyrics page',
      (tester) async {
    await _pumpPlayer(tester, const Size(390, 844));
    await tester.tap(find.bySemanticsLabel(RegExp(r'^(查看歌词|显示歌词)$')));
    await tester.pumpAndSettle();

    for (final size in [const Size(812, 375), const Size(390, 844)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      final pages = tester.widget<PageView>(find.byType(PageView));
      expect(pages.controller!.page, 1);
      expect(find.byKey(const ValueKey('lyric-title')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('one playback mode button cycles through accessible modes',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await _pumpPlayer(tester, const Size(390, 844));
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('播放模式'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('列表循环'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('单曲循环'), findsOneWidget);
      await tester.tap(find.byTooltip('单曲循环'));
      await tester.pumpAndSettle();
      final node = tester.getSemantics(find.bySemanticsLabel('随机播放'));
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(find.byTooltip('列表循环'), findsOneWidget);
      expect(find.byTooltip('随机播放'), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  for (final width in [1080.0, 720.0, 320.0]) {
    testWidgets('mini player respects $width local width in a desktop window',
        (tester) async {
      await _pumpPlayer(
        tester,
        const Size(1280, 800),
        miniWidth: width,
        textScale: 1.5,
        platform: TargetPlatform.macOS,
      );

      expect(tester.takeException(), isNull);
      final bar = tester.getRect(find.byType(MiniPlayer));
      for (final label in ['播放', '播放队列']) {
        final target = tester.getRect(find.byTooltip(label));
        expect(target.shortestSide, greaterThanOrEqualTo(44 - 1e-6));
        expect(target.left, greaterThanOrEqualTo(bar.left));
        expect(target.right, lessThanOrEqualTo(bar.right));
      }
      await tester.tap(find.byTooltip('播放'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('暂停'), findsOneWidget);
      await tester.tap(find.byTooltip('播放队列'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('关闭播放队列'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final platform in [
    TargetPlatform.macOS,
    TargetPlatform.windows,
  ]) {
    testWidgets('${platform.name} full player opens beside the lyrics',
        (tester) async {
      await _pumpPlayer(tester, const Size(1280, 800), platform: platform);

      final cover = find.byKey(const ValueKey('desktop-player-artwork'));
      final lyrics = find.byKey(const ValueKey('desktop-immersive-lyrics'));
      final queue = find.byKey(const ValueKey('desktop-full-queue'));
      expect(tester.getSize(cover), const Size.square(314));
      expect(tester.getTopLeft(cover), const Offset(163, 93));
      expect(tester.getTopLeft(lyrics).dx, 640);
      expect(find.text('正在播放的歌词'), findsOneWidget);
      expect(find.byTooltip('歌词设置').hitTestable(), findsOneWidget);
      expect(find.byTooltip('分享歌词卡片').hitTestable(), findsOneWidget);

      await tester.tap(find.byTooltip('播放队列'));
      await tester.pumpAndSettle();
      expect(lyrics, findsNothing);
      expect(queue, findsOneWidget);
      expect(tester.getTopLeft(queue).dx, 640);
      expect(find.text('第二首测试歌曲').hitTestable(), findsOneWidget);
      await tester.tap(find.text('第二首测试歌曲').hitTestable());
      await tester.pumpAndSettle();
      expect(find.byTooltip('暂停'), findsOneWidget);
      await tester.tap(find.byTooltip('歌词'));
      await tester.pumpAndSettle();
      expect(queue, findsNothing);
      expect(lyrics, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'desktop timeline, centered artwork and returning queue follow the reference',
      (tester) async {
    final player = await _pumpPlayer(tester, const Size(1280, 800),
        platform: TargetPlatform.macOS);
    final cover = find.byKey(const ValueKey('desktop-player-artwork'));
    final lyrics = find.byKey(const ValueKey('desktop-immersive-lyrics'));
    final progress = find.byKey(const ValueKey('desktop-track-progress'));
    final badge = find.byKey(const ValueKey('desktop-quality-badge'));
    final end = find.byKey(const ValueKey('desktop-time-remaining'));
    expect(tester.getSize(progress).width, 424);
    expect(tester.getCenter(progress), const Offset(320, 559));
    expect(tester.getCenter(badge).dx, 320);
    expect(tester.getTopRight(end).dx, 532);
    expect(find.text('-3:00'), findsOneWidget);
    expect(tester.getCenter(find.byTooltip('播放')).dy, closeTo(645, 2));
    expect(
        tester
            .getCenter(find.byKey(const ValueKey('desktop-player-volume')))
            .dy,
        closeTo(708, 2));
    expect(tester.getCenter(find.byTooltip('播放队列')), const Offset(400, 754));
    expect(tester.getTopLeft(find.text('正在播放的歌词')).dx, 690);
    expect(tester.getCenter(find.text('正在播放的歌词')).dy, closeTo(294, 2));
    await tester.tap(find.byTooltip('歌词'));
    await tester.pumpAndSettle();
    expect(lyrics, findsNothing);
    expect(tester.getCenter(cover), const Offset(640, 250));
    await tester.tap(find.byTooltip('播放队列'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(cover), const Offset(320, 250));
    expect(find.text('播放队列'), findsOneWidget);
    expect(find.byTooltip('拖动调整顺序'), findsNWidgets(2));
    await tester.tap(find.byTooltip('播放队列'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(cover), const Offset(640, 250));
    await tester.tap(find.byTooltip('歌词'));
    await tester.pumpAndSettle();
    expect(lyrics, findsOneWidget);
    await player.playAt(1);
    await player.setDesktopLoop(LoopMode.off);
    await tester.pumpAndSettle();
    final next = find.ancestor(
        of: find.byTooltip('下一首'), matching: find.byType(IconButton));
    expect(tester.widget<IconButton>(next.first).onPressed, isNull);
  });

  testWidgets('desktop mini and full player share ticks and keyboard seeks',
      (tester) async {
    final player = await _pumpPlayer(tester, const Size(1280, 800),
        platform: TargetPlatform.macOS, miniWidth: 920, floating: true);
    await player.seek(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('0:10'), findsOneWidget);
    expect(tester.widget<GProgressBar>(find.byType(GProgressBar)).position,
        const Duration(seconds: 10));
    await tester.tap(find.text('第一首测试歌曲'));
    await tester.pumpAndSettle();
    final cover = find.byKey(const ValueKey('desktop-player-artwork'));
    final bar = find.byKey(const ValueKey('desktop-track-progress'));
    expect(tester.getSize(cover), const Size.square(314));
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(player.playing, isTrue);
    expect(tester.getSize(cover), const Size.square(424));
    expect(tester.getCenter(bar), const Offset(320, 559));
    await player.seek(const Duration(seconds: 62));
    await tester.pumpAndSettle();
    expect(
        tester.widget<GProgressBar>(bar).position, const Duration(seconds: 62));
    expect(find.text('-2:58'), findsOneWidget);
    expect(tester.getCenter(find.text('正在播放的歌词')).dy, closeTo(294, 2));
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(player.playing, isFalse);
    expect(tester.getCenter(find.text('一行用于检查布局的歌词')).dy, closeTo(294, 2));
    expect(tester.getCenter(bar), const Offset(320, 559));
    expect(tester.getSize(cover), const Size.square(314));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(cover, findsNothing);
    expect(find.text('0:57'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'desktop word highlight survives pause and obeys live preferences',
      (tester) async {
    final player = await _pumpPlayer(tester, const Size(1280, 800),
        platform: TargetPlatform.macOS);
    player.updateLyrics(
        '[59700,1800](59700,700,0)南(60400,1100,0)风\n[64000,500](64000,500,0)云',
        waiting: false);
    await tester.pumpAndSettle();
    final karaoke = find.byType(KaraokeLyricText);
    expect(karaoke, findsOneWidget);
    final settings = tester.element(karaoke).read<SettingsController>();
    await settings.setPreferWordLyrics(false);
    await tester.pumpAndSettle();
    expect(karaoke, findsNothing);
    expect(find.text('南风'), findsOneWidget);
    await settings.setPreferWordLyrics(true);
    await tester.pumpAndSettle();
    expect(karaoke, findsOneWidget);
    player.updateLyrics('静态第一行\n静态第二行', waiting: false);
    await tester.pumpAndSettle();
    expect(find.text('静态第二行'), findsOneWidget);
    expect(karaoke, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop lyric loading and timing changes work while paused',
      (tester) async {
    final player = await _pumpPlayer(tester, const Size(1280, 800),
        platform: TargetPlatform.macOS);
    player.updateLyrics('', waiting: true);
    await tester.pump();
    expect(tester.getCenter(find.byType(CupertinoActivityIndicator)),
        const Offset(928, 400));
    final tools = find.byKey(const ValueKey('desktop-lyric-tools'));
    expect(tools, findsNothing);
    expect(find.text('暂无歌词'), findsNothing);
    player.updateLyrics('', waiting: false);
    await tester.pumpAndSettle();
    expect(find.text('暂无歌词'), findsOneWidget);
    expect(tester.getRect(tools), const Rect.fromLTWH(1109, 670, 75, 34));
    player.updateLyrics('[00:00.00]第一行\n[01:00.50]第二行\n[01:15.00]第三行',
        waiting: false);
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('第一行')).dy, closeTo(294, 2));
    final edits = PlayerLyrics.forSong(player.current!);
    edits.change(() => edits.steps = 1);
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('第二行')).dy, closeTo(294, 2));
    await tester.tap(find.text('第三行'));
    await tester.pumpAndSettle();
    expect(player.position, const Duration(milliseconds: 74500));
    expect(tester.getCenter(find.text('第三行')).dy, closeTo(294, 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'desktop player panels expose audio details and reversible lyric edits',
      (tester) async {
    await _pumpPlayer(tester, const Size(1280, 800),
        platform: TargetPlatform.macOS, dark: false);
    final settings =
        tester.element(find.byType(PlayerView)).read<SettingsController>();
    await tester.tap(find.byTooltip('音频详情'));
    await tester.pumpAndSettle();
    expect(find.text('音频流详情'), findsOneWidget);
    expect(find.text('红源'), findsOneWidget);
    await tester.tap(find.text('智能衔接（AutoMix）'));
    await tester.pumpAndSettle();
    expect(settings.autoMix, isTrue);
    await tester.tap(find.byTooltip('关闭音频详情'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('播放与声音'), findsOneWidget);
    await tester.tap(find.text('歌词设置'));
    await tester.pumpAndSettle();
    expect(find.text('歌词预览'), findsOneWidget);
    final scale = find.byType(CupertinoSlider);
    expect(tester.widget<CupertinoSlider>(scale).value, .5);
    for (final (value, size) in [
      (0.0, 20),
      (.25, 24),
      (.5, 28),
      (.75, 34),
      (1.0, 40)
    ]) {
      tester.widget<CupertinoSlider>(scale).onChanged!(value);
      await tester.pumpAndSettle();
      expect(settings.lyricFontSize, size);
      expect(tester.widget<CupertinoSlider>(scale).value, value);
    }
    await tester.tap(find.text('大'));
    await tester.pumpAndSettle();
    expect(settings.lyricFontSize, 34);
    await tester.tap(find.text('+ 提前 0.5s'));
    await tester.pumpAndSettle();
    expect(find.text('0.5 秒'), findsOneWidget);
    await tester.tap(find.text('0.5 秒'));
    await tester.pumpAndSettle();
    expect(find.text('0.0 秒'), findsOneWidget);
    await tester.tap(find.text('恢复默认显示'));
    await tester.pumpAndSettle();
    expect(settings.lyricFontSize, 28);
    await tester.tap(find.byTooltip('关闭歌词设置'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop panels fit large text and retire on track change',
      (tester) async {
    final player = await _pumpPlayer(tester, const Size(840, 600),
        platform: TargetPlatform.macOS, textScale: 2);
    for (final title in ['音频详情', '歌词设置', '更多']) {
      await tester.ensureVisible(find.byTooltip(title));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(title));
      await tester.pumpAndSettle();
      final key = ValueKey(
          'desktop-sheet-${title == '更多' ? player.current!.name : title}');
      expect(find.byKey(key), findsOneWidget);
      expect(tester.takeException(), isNull);
      await player.playAt(1 - player.queueIndex);
      await tester.pumpAndSettle();
      expect(find.byKey(key), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('desktop queue locates the track and keeps independent modes',
      (tester) async {
    final player = await _pumpPlayer(
      tester,
      const Size(840, 600),
      platform: TargetPlatform.macOS,
      textScale: 2,
      queueLength: 40,
      initialIndex: 30,
      dark: false,
    );
    await tester.ensureVisible(find.byTooltip('播放队列'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('播放队列'));
    await tester.pumpAndSettle();

    final queue = find.byKey(const ValueKey('desktop-full-queue'));
    final currentTrack =
        find.descendant(of: queue, matching: find.text('测试歌曲 30'));
    expect(currentTrack.hitTestable(), findsNothing);
    await tester.tap(find.byTooltip('定位当前播放歌曲'));
    await tester.pumpAndSettle();
    expect(currentTrack.hitTestable(), findsOneWidget);

    await tester.tap(find.byTooltip('顺序播放'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<bool>, '随机播放'));
    await tester.pumpAndSettle();
    expect(player.shuffle, isTrue);
    expect(player.loopMode, LoopMode.all);
    await tester.tap(find.byTooltip('列表循环'));
    await tester.pumpAndSettle();
    await tester
        .tap(find.widgetWithText(CheckedPopupMenuItem<LoopMode>, '不循环'));
    await tester.pumpAndSettle();
    expect(player.shuffle, isTrue);
    expect(player.loopMode, LoopMode.off);

    await tester.tap(find.byTooltip('清空播放队列'));
    await tester.pumpAndSettle();
    expect(find.text('当前播放也会停止。'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(player.queue.length, 40);
    expect(currentTrack.hitTestable(), findsOneWidget);

    await tester.tap(find.byTooltip('清空播放队列'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(player.queue, isEmpty);
    expect(player.clearedSavedPlayback, isTrue);
    expect(find.text('暂无播放'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing the desktop player restores its fullscreen window',
      (tester) async {
    const window = MethodChannel('duckmusic/window');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var fullscreen = false;
    final transitions = <bool>[];
    messenger.setMockMethodCallHandler(window, (call) async {
      switch (call.method) {
        case 'isFullScreen':
          return fullscreen;
        case 'setFullScreen':
          fullscreen = call.arguments as bool;
          transitions.add(fullscreen);
          return true;
        default:
          throw MissingPluginException();
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(window, null));

    await _pumpPlayer(
      tester,
      const Size(1280, 800),
      platform: TargetPlatform.windows,
      openPlayerFromRoute: true,
    );
    await tester.tap(find.byTooltip('全屏'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('退出全屏'), findsOneWidget);
    await tester.tap(find.byTooltip('退出全屏'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('全屏'), findsOneWidget);
    await tester.tap(find.byTooltip('全屏'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭播放器'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('desktop-full-player')), findsNothing);
    expect(find.text('打开播放器'), findsOneWidget);
    expect(transitions, [true, false, true, false]);
    expect(tester.takeException(), isNull);
  });

  for (final platform in [
    TargetPlatform.macOS,
    TargetPlatform.android,
    TargetPlatform.iOS,
  ]) {
    testWidgets(
        'wide mini player timeline supports keyboard seeking on '
        '${platform.name}', (tester) async {
      await _pumpPlayer(
        tester,
        const Size(1280, 800),
        miniWidth: 1080,
        platform: platform,
        textScale: 1.5,
      );

      final progress = find.bySemanticsLabel(RegExp(r'播放进度$'));
      expect(progress, findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(progress).height,
        greaterThanOrEqualTo(platform == TargetPlatform.macOS ? 28 : 44),
      );
      await tester.tap(progress);
      await tester.pumpAndSettle();
      expect(find.text('2:00'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('2:05'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

void _expectVisibleTargets(
  WidgetTester tester,
  Size size,
  List<String> labels,
) {
  final viewport = Offset.zero & size;
  for (final label in labels) {
    final target = tester.getRect(find.byTooltip(label));
    final minimum = switch (label) {
      '收起播放器' => 31.0,
      '音频输出' || '播放队列' => 40.0,
      '切换音质' => 24.0,
      _ => 44.0,
    };
    expect(target.shortestSide, greaterThanOrEqualTo(minimum - 1e-6),
        reason: label);
    expect(viewport.contains(target.topLeft), isTrue, reason: label);
    expect(viewport.inflate(1e-6).contains(target.bottomRight), isTrue,
        reason: '$label: $target within $viewport');
  }
}

Future<_ResponsivePlayer> _pumpPlayer(
  WidgetTester tester,
  Size size, {
  double textScale = 1,
  double? miniWidth,
  bool floating = false,
  TargetPlatform platform = TargetPlatform.android,
  int queueLength = 2,
  int initialIndex = 0,
  bool dark = true,
  bool openPlayerFromRoute = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final settings = SettingsController();
  final player = _ResponsivePlayer(settings,
      queueLength: queueLength, initialIndex: initialIndex);
  final auth = AuthController();
  final timer = SleepTimer();
  addTearDown(settings.dispose);
  addTearDown(player.dispose);
  addTearDown(auth.dispose);
  addTearDown(timer.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<PlayerController>.value(value: player),
        ChangeNotifierProvider<SettingsController>.value(value: settings),
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<SleepTimer>.value(value: timer),
      ],
      child: MaterialApp(
        theme: AppTheme.byId(dark ? 'dark' : 'light')
            .data
            .copyWith(platform: platform),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            padding: const EdgeInsets.only(top: 24, bottom: 24),
            disableAnimations: true,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: openPlayerFromRoute
            ? Scaffold(
                body: Builder(builder: (context) {
                  return TextButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(builder: (_) => const PlayerView()),
                    ),
                    child: const Text('打开播放器'),
                  );
                }),
              )
            : miniWidth == null
                ? const PlayerView()
                : Scaffold(
                    body: Center(
                      child: SizedBox(
                        width: miniWidth,
                        child: MiniPlayer(
                            sidebarWidth: 264, floatingDesktop: floating),
                      ),
                    ),
                  ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (openPlayerFromRoute) {
    await tester.tap(find.text('打开播放器'));
    await tester.pumpAndSettle();
  }
  return player;
}

// Native audio is outside a widget test; the UI still uses its real controls,
// subscriptions, routes, and queue while these deterministic tracks are played.
class _ResponsivePlayer extends PlayerController {
  _ResponsivePlayer(
    SettingsController settings, {
    required int queueLength,
    required int initialIndex,
  })  : _songs = [
          _song('first', '第一首测试歌曲'),
          _song('second', '第二首测试歌曲'),
          for (var i = 2; i < queueLength; i++) _song('$i', '测试歌曲 $i'),
        ],
        _index = initialIndex,
        super(settings: settings);

  List<Song> _songs;
  int _index;
  bool _playing = false;
  Duration _position = const Duration(minutes: 1);
  final _positions = StreamController<Duration>.broadcast();
  double _volume = 1;
  Completer<void>? volumeGate;
  bool _shuffle = false;
  LoopMode _loop = LoopMode.all;
  bool clearedSavedPlayback = false;

  @override
  bool get shuffle => _shuffle;

  @override
  LoopMode get loopMode => _loop;

  @override
  Future<void> setDesktopShuffle(bool enabled) async {
    _shuffle = enabled;
    notifyListeners();
  }

  @override
  Future<void> setDesktopLoop(LoopMode mode) async {
    _loop = mode;
    notifyListeners();
  }

  @override
  Future<void> stopAndClear({bool clearSavedPlayback = false}) async {
    clearedSavedPlayback = clearSavedPlayback;
    _songs = const [];
    _index = -1;
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> playAt(int index) async {
    _index = index;
    _playing = true;
    notifyListeners();
  }

  @override
  double get volume => _volume;

  @override
  Future<void> setVolume(double value) async {
    if (volumeGate != null) return volumeGate!.future;
    _volume = value.clamp(0, 1);
    notifyListeners();
  }

  @override
  Song? get current => _index < 0 ? null : _songs[_index];

  @override
  List<Song> get queue => _songs;

  @override
  int get queueIndex => _index;

  @override
  bool get playing => _playing;

  @override
  Duration get position => _position;

  @override
  Stream<Duration> get positionStream => _positions.stream;

  @override
  Duration get duration => const Duration(minutes: 4);

  String _text = '[00:00.00]一行用于检查布局的歌词\n[01:00.00]正在播放的歌词';
  bool _waiting = false;
  @override
  bool get lyricLoading => _waiting;
  @override
  String get lyric => _text;
  void updateLyrics(String text, {required bool waiting}) {
    _waiting = waiting;
    _text = text;
    notifyListeners();
  }

  @override
  Future<void> togglePlay() async {
    _playing = !_playing;
    notifyListeners();
  }

  @override
  Future<void> next({bool smooth = false}) async {
    _index = (_index + 1) % _songs.length;
    notifyListeners();
  }

  @override
  Future<void> previous() async {
    _index = (_index - 1 + _songs.length) % _songs.length;
    notifyListeners();
  }

  @override
  Future<void> seek(Duration value) async {
    _position = value;
    _positions.add(value);
  }

  @override
  void dispose() {
    _positions.close();
    super.dispose();
  }
}

Song _song(String id, String name) => Song(
      id: id,
      name: name,
      source: 'netease',
      artists: const [Artist(id: 1, name: '测试歌手')],
      album: const Album(id: 1, name: '测试专辑'),
      durationMs: 240000,
    );
