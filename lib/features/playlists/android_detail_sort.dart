import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/models/song.dart';

enum DetailOrder {
  original('歌单顺序', Icons.format_list_numbered_rounded),
  reversed('歌单倒序', Icons.format_list_numbered_rtl_rounded),
  titleAsc('歌名升序', Icons.music_note_outlined),
  titleDesc('歌名降序', Icons.music_note_outlined),
  artistAsc('歌手升序', Icons.person_outline),
  artistDesc('歌手降序', Icons.person_outline),
  albumAsc('专辑升序', Icons.album_outlined),
  albumDesc('专辑降序', Icons.album_outlined),
  shortest('时长从短到长', Icons.timer_outlined),
  longest('时长从长到短', Icons.timer_outlined);

  const DetailOrder(this.label, this.icon);
  final String label;
  final IconData icon;

  List<Song> apply(List<Song> songs, String query) {
    final term = query.trim().toLowerCase();
    final matches = songs.indexed.where((entry) {
      final song = entry.$2;
      return term.isEmpty ||
          song.name.toLowerCase().contains(term) ||
          song.artistNames.toLowerCase().contains(term) ||
          song.album.name.toLowerCase().contains(term);
    }).toList();
    if (this != original) {
      matches.sort((a, b) {
        final left = a.$2;
        final right = b.$2;
        final comparison = switch (this) {
          original || reversed => a.$1.compareTo(b.$1),
          titleAsc ||
          titleDesc =>
            left.name.toLowerCase().compareTo(right.name.toLowerCase()),
          artistAsc || artistDesc => left.artistNames
              .toLowerCase()
              .compareTo(right.artistNames.toLowerCase()),
          albumAsc || albumDesc => left.album.name
              .toLowerCase()
              .compareTo(right.album.name.toLowerCase()),
          shortest || longest => left.durationMs.compareTo(right.durationMs),
        };
        if (comparison == 0) return a.$1.compareTo(b.$1);
        return index.isOdd ? -comparison : comparison;
      });
    }
    return matches.map((entry) => entry.$2).toList();
  }
}

Future<DetailOrder?> showDetailOrder(
    BuildContext context, DetailOrder selected) {
  return showDialog<DetailOrder>(
    context: context,
    useSafeArea: false,
    barrierColor: Colors.transparent,
    builder: (context) => LayoutBuilder(builder: (context, constraints) {
      final inset = MediaQuery.paddingOf(context);
      final top =
          (constraints.maxHeight * .109).clamp(inset.top, double.infinity);
      return Padding(
        padding: EdgeInsets.only(top: top, bottom: inset.bottom + 8),
        child: Align(
          alignment: const Alignment(.26, -1),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Material(
                color: const Color(0xdc362924),
                child: SizedBox(
                    width: 204,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        for (final order in DetailOrder.values)
                          Semantics(
                              selected: selected == order,
                              button: true,
                              child: InkWell(
                                onTap: () => Navigator.pop(context, order),
                                child: Container(
                                  constraints:
                                      const BoxConstraints(minHeight: 39.75),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                  child: Row(children: [
                                    Icon(order.icon,
                                        color: Colors.white, size: 17),
                                    const SizedBox(width: 10),
                                    Expanded(
                                        child: Text(order.label,
                                            style: const TextStyle(
                                                fontSize: 13,
                                                color: Colors.white))),
                                    if (selected == order)
                                      const Icon(Icons.check_rounded,
                                          size: 16, color: Colors.white),
                                  ]),
                                ),
                              )),
                      ]),
                    )),
              ),
            ),
          ),
        ),
      );
    }),
  );
}
