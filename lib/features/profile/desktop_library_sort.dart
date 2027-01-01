import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/models/song.dart';
import '../home/desktop_action_menu.dart';
import '../home/desktop_navigation.dart';
import '../playlists/android_detail_sort.dart';

enum DesktopLibraryOrder {
  custom('自定义顺序', CupertinoIcons.list_number, DetailOrder.original),
  reversed('自定义倒序', CupertinoIcons.arrow_up_arrow_down, DetailOrder.reversed),
  recent('最近喜欢', CupertinoIcons.clock_fill),
  earliest('最早喜欢', CupertinoIcons.clock),
  titleAsc('歌名升序', CupertinoIcons.textformat, DetailOrder.titleAsc),
  titleDesc('歌名降序', CupertinoIcons.textformat, DetailOrder.titleDesc),
  artistAsc('歌手升序', CupertinoIcons.person_2, DetailOrder.artistAsc),
  artistDesc('歌手降序', CupertinoIcons.person_2, DetailOrder.artistDesc),
  albumAsc('专辑升序', CupertinoIcons.rectangle_stack, DetailOrder.albumAsc),
  albumDesc('专辑降序', CupertinoIcons.rectangle_stack, DetailOrder.albumDesc),
  shortest('时长从短到长', CupertinoIcons.timer, DetailOrder.shortest),
  longest('时长从长到短', CupertinoIcons.timer, DetailOrder.longest),
  most('播放次数从多到少', CupertinoIcons.play_circle),
  least('播放次数从少到多', CupertinoIcons.play_circle);

  const DesktopLibraryOrder(this.label, this.icon, [this.order]);
  final String label;
  final IconData icon;
  final DetailOrder? order;

  List<Song> apply(List<Song> songs, String query, {required bool history}) {
    final matches = (order ?? DetailOrder.original).apply(songs, query);
    if (order != null) return matches;
    final ranked = matches.indexed.toList();
    DateTime? date(Song song) => history ? song.playedAt : song.favoritedAt;
    if (this == recent || this == earliest) {
      // Preserve server order if some records lack dates.
      if (matches.any((song) => date(song) == null)) {
        return this == earliest ? matches.reversed.toList() : matches;
      }
    }
    ranked.sort((a, b) {
      final delta = this == most || this == least
          ? (a.$2.playCount ?? 1).compareTo(b.$2.playCount ?? 1)
          : date(a.$2)!.compareTo(date(b.$2)!);
      if (delta == 0) return a.$1.compareTo(b.$1);
      return this == most || this == recent ? -delta : delta;
    });
    return ranked.map((entry) => entry.$2).toList();
  }
}

class DesktopLibrarySort extends StatelessWidget {
  const DesktopLibrarySort(
      {super.key,
      this.playlist = false,
      required this.history,
      required this.selected,
      required this.onChanged});
  final bool history, playlist;
  final DesktopLibraryOrder selected;
  final ValueChanged<DesktopLibraryOrder> onChanged;

  @override
  Widget build(BuildContext context) => DesktopActionButton(
        icon: CupertinoIcons.arrow_up_arrow_down,
        iconSize: 20,
        tooltip: playlist
            ? '排序'
            : history
                ? '设置历史排序'
                : '设置喜欢排序',
        onPressed: () async {
          final result = await showDesktopActionMenu<DesktopLibraryOrder>(
            anchor: context,
            alignEnd: true,
            items: [
              for (final option in DesktopLibraryOrder.values)
                if (playlist
                    ? option.order != null
                    : history
                        ? option != DesktopLibraryOrder.custom &&
                            option != DesktopLibraryOrder.reversed
                        : option != DesktopLibraryOrder.most &&
                            option != DesktopLibraryOrder.least)
                  _entry(option),
            ],
          );
          if (context.mounted && result != null) onChanged(result);
        },
      );

  PopupMenuItem<DesktopLibraryOrder> _entry(DesktopLibraryOrder option) {
    final (label, icon) = switch (option) {
      DesktopLibraryOrder.recent when history => (
          '最近播放',
          CupertinoIcons.list_number
        ),
      DesktopLibraryOrder.earliest when history => (
          '最早播放',
          CupertinoIcons.arrow_up_arrow_down
        ),
      _ when playlist => (option.order!.label, option.icon),
      _ => (option.label, option.icon),
    };
    return DesktopMenuItem<DesktopLibraryOrder>(
      value: option,
      height: option == DesktopLibraryOrder.most ||
              option == DesktopLibraryOrder.least
          ? 56
          : 38,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(children: [
        SizedBox(width: 22, child: Icon(icon, size: 18)),
        const SizedBox(width: 10),
        Expanded(
            child: Text(label,
                style: const TextStyle(fontSize: 15, height: 1.25))),
        SizedBox(
            width: 18,
            child: option == selected
                ? const Icon(CupertinoIcons.check_mark,
                    size: 16, color: Color(0xffff2d55))
                : null),
      ]),
    );
  }
}
