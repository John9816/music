import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/core/player/lrc_parser.dart';
import 'package:duck_music/features/player/lyrics_share_card.dart';
import 'package:duck_music/widgets/replica_chrome.dart';

void main() {
  test('pickLyricWindow centers current line', () {
    final lines = [
      for (var i = 0; i < 9; i++)
        LrcLine(time: Duration(seconds: i * 10), text: 'line$i'),
    ];
    final (window, current) =
        pickLyricWindow(lines, const Duration(seconds: 42));
    expect(window, ['line2', 'line3', 'line4', 'line5', 'line6']);
    expect(current, 2);
    final (head, headCurrent) = pickLyricWindow(lines, Duration.zero);
    expect(head.first, 'line0');
    expect(headCurrent, 0);
    expect(pickLyricWindow(const [], Duration.zero).$1, isEmpty);
  });

  test('dock minimize logic', () {
    expect(
        DockMinimize.shouldMinimize(pixels: 10, delta: 20, current: true),
        isFalse);
    expect(
        DockMinimize.shouldMinimize(pixels: 300, delta: 20, current: false),
        isTrue);
    expect(
        DockMinimize.shouldMinimize(pixels: 300, delta: -20, current: true),
        isFalse);
    expect(
        DockMinimize.shouldMinimize(pixels: 300, delta: 0, current: true),
        isTrue);
  });

  test('quality tier bars and eq normalize', () {
    expect(qualityTierOf('hires').bars, 5);
    expect(qualityTierOf('lossless').mark, 'SQ');
    expect(qualityTierOf('standard').bars, 2);
    expect(EqResponseCurve.normalize(12, -12, 12), 0);
    expect(EqResponseCurve.normalize(-12, -12, 12), 1);
    expect(EqResponseCurve.normalize(0, -12, 12), .5);
  });

  testWidgets('lyrics card + badge + curve + large title render',
      (tester) async {
    final song = Song(
      id: '1',
      name: '青花',
      source: 'netease',
      artists: const [Artist(id: 1, name: '歌手')],
      album: const Album(id: 1, name: '专辑'),
      durationMs: 200000,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            LyricsShareCard(
                song: song, lines: const ['天青色等烟雨'], currentIndex: 0),
            const QualityWaveBadge(
                quality: 'hires', label: 'Hi-Res', playing: true),
            const EqResponseCurve(
                gains: [3, 0, -2, 1], minDb: -12, maxDb: 12),
            const GlassLargeTitle(title: '今天想听点什么？', subtitle: '晚上好'),
          ]),
        ),
      ),
    ));
    expect(find.byKey(const ValueKey('lyrics-share-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('quality-wave-badge')), findsOneWidget);
    expect(find.byKey(const ValueKey('eq-response-curve')), findsOneWidget);
    expect(find.byKey(const ValueKey('glass-large-title')), findsOneWidget);
    expect(find.text('天青色等烟雨'), findsOneWidget);
  });
}
