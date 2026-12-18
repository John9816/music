import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/models/song.dart';
import '../../core/player/last_playback_store.dart';

/// Local snapshots of the public feed, grouped by provider and calendar date.
class DailyArchive {
  DailyArchive(this.source);
  final String source;
  String get _key => 'daily.archive.v1.$source';
  String _date(DateTime now) =>
      now.toLocal().toIso8601String().split('T').first;

  Future<void> save(List<Song> songs, DateTime now) async {
    if (songs.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final day = _date(now);
      final previous = prefs.getStringList(_key) ?? [];
      final data = jsonEncode(songs.take(30).map(songSnapshot).toList());
      await prefs.setStringList(_key, [
        '$day $data',
        ...previous.where((e) => !e.startsWith('$day ')).take(7)
      ]);
    } catch (_) {
      // Cache failures must not hide today's recommendations.
    }
  }

  Future<Map<String, List<Song>>> previous(DateTime now) async {
    final prefs = await SharedPreferences.getInstance();
    final results = <String, List<Song>>{};
    for (final row in prefs.getStringList(_key) ?? <String>[]) {
      if (row.indexOf(' ') != 10) continue;
      final date = row.substring(0, 10);
      if (date.compareTo(_date(now)) >= 0 || DateTime.tryParse(date) == null) {
        continue;
      }
      try {
        final items = jsonDecode(row.substring(11));
        if (items is! List) continue;
        final songs = items
            .whereType<Map<String, dynamic>>()
            .map(songFromSnapshot)
            .whereType<Song>()
            .toList();
        if (songs.isNotEmpty) results[date] = songs;
      } on FormatException {
        continue;
      }
    }
    return results;
  }
}
