import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/features/playlists/android_detail_sort.dart';
import 'package:duck_music/features/playlists/android_music_detail.dart';
import 'package:duck_music/widgets/async_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final songs = [
    for (final name in ['B', 'A', 'C'])
      Song(
          id: name,
          name: name,
          source: 'test',
          artists: [Artist(id: 1, name: 'Singer $name')],
          album: Album(id: 1, name: 'Album $name'),
          durationMs: name.codeUnitAt(0) * 1000),
  ];
  test('十种排序保留源顺序且可叠加搜索', () {
    expect(DetailOrder.values.length, 10);
    for (final order in DetailOrder.values) {
      final ids = order.apply(songs, ' singer ').map((s) => s.id).join();
      expect(
          ids,
          [
            'BAC',
            'CAB',
            'ABC',
            'CBA',
            'ABC',
            'CBA',
            'ABC',
            'CBA',
            'ABC',
            'CBA'
          ][order.index]);
      expect(order.apply(songs, 'album B').single, songs.first);
    }
    expect(songs.map((s) => s.name).join(), 'BAC');
  });
  for (final album in [true, false]) {
    testWidgets(album ? '专辑序号与排序搜索' : '歌手封面与排序搜索', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 3.5;
      tester.view.physicalSize = const Size(1272, 2772);
      addTearDown(tester.view.reset);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(MaterialApp(
          home: AndroidMusicDetail(
              identity: 'test',
              title: 'Title',
              artwork: null,
              songs: songs,
              controller: controller,
              refresh: () {},
              loading: false,
              failed: false,
              album: album)));
      await tester.pumpAndSettle();
      expect(find.text('1'), album ? findsOneWidget : findsNothing);
      expect(find.byWidgetPredicate((w) => w is AsyncCover && w.size == 39),
          findsNWidgets(album ? 0 : 3));
      await tester.tap(find.byTooltip('排序'));
      await tester.pumpAndSettle();
      for (final order in DetailOrder.values) {
        expect(find.text(order.label), findsOneWidget);
      }
      await tester.tap(find.text('歌名升序'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('A')).dy,
          lessThan(tester.getTopLeft(find.text('B')).dy));
      await tester.tap(find.byTooltip('搜索歌曲'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'album C');
      await tester.pump();
      expect(find.text('B'), findsNothing);
      expect(find.text('C'), findsOneWidget);
    });
  }
}
