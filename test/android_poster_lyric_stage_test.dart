import 'package:duck_music/features/player/poster_lyric_stage.dart';
import 'package:duck_music/features/player/reference_player_effects.dart';
import 'package:duck_music/widgets/async_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('纯音乐分两行，计数从 01 开始', () {
    for (final source in ['[00:00]纯音乐，请欣赏', 'Instrumental']) {
      expect(posterLines(source).single.text, '纯音乐\n请欣赏');
    }
    expect(posterCounter(0, 1), '01  /  01');
    expect(posterCounter(9, 108), '10  /  108');
  });

  test('前奏预显第一句，空时间戳不占行，回拖同步', () {
    final lines = posterLines('[00:03]第一句\n[00:04]\n[00:05]第二句');
    expect(lines, hasLength(2));
    expect(posterLineIndex(lines, Duration.zero), 0);
    expect(posterLineIndex(lines, const Duration(seconds: 5)), 1);
    expect(posterLineIndex(lines, const Duration(seconds: 4)), 0);
    expect(posterLines('English lyrics').single.text, 'English lyrics');
    expect(posterLines('[0,500](0,500,0)唱').single.words, hasLength(1));
  });

  testWidgets('海报与歌词切换保留清晰封面并调整遮罩', (tester) async {
    Widget page(bool lyrics) => MaterialApp(
        home: ReferenceArtworkBackground(
            coverUrl: null, androidPoster: true, showingLyrics: lyrics));
    await tester.pumpWidget(page(false));
    final cover = tester.element(find.byType(AsyncCover));
    final mask = find.descendant(
        of: find.byType(ReferenceArtworkBackground),
        matching: find.byType(AnimatedOpacity));
    expect(tester.widget<AnimatedOpacity>(mask).opacity, 0);
    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    expect(tester.element(find.byType(AsyncCover)), same(cover));
    expect(tester.widget<AnimatedOpacity>(mask).opacity, 1);
  });
}
