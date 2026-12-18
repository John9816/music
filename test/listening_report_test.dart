import 'package:duck_music/core/api/music_social_api.dart';
import 'package:duck_music/features/profile/listening_report_view.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('report preserves historical summary until real playback events arrive',
      () {
    final report = ListeningReport([
      {'source': 'qq', 'songId': 'a'}
    ], MyListenTime.fromJson({'totalSec': 4000}));
    final hours = List<int>.filled(24, 0);
    report.applyActivity({'hourly': hours, 'playCount': 0});
    expect(report.total, 1);
    expect(report.detailed, isFalse);
    hours[23] = 3;
    report.applyActivity({
      'hourly': hours,
      'playCount': 3,
      'trackCount': 1,
      'activeDays': 2,
      'artistCount': 1,
      'topArtists': [
        {'name': 'Artist', 'count': 3}
      ],
      'topTracks': [
        {
          'source': 'qq',
          'songId': 'a',
          'name': 'Song',
          'artist': 'Artist',
          'seconds': 70,
          'count': 3
        }
      ]
    });
    expect(report.total, 3);
    expect(report.hours.last, 3);
    expect(report.topTracks.single['seconds'], 70);
    expect(report.activeDays, 2);
    expect(report.artists.single.value, 3);
  });
  test('latest timestamp per provider and track; artist credits deduplicated',
      () {
    final report = ListeningReport([
      {
        'source': 'qq',
        'songId': '1',
        'artist': 'A/A/B',
        'playedAt': '2026-12-18T23:00:00'
      },
      {
        'source': 'qq',
        'songId': '1',
        'artist': 'A',
        'playedAt': '2026-12-18T01:00:00'
      },
      {
        'source': 'netease',
        'songId': '1',
        'artist': 'A',
        'playedAt': '2026-12-18T00:00:00'
      },
      {'source': 'qq', 'songId': '2', 'playedAt': 'invalid'},
    ], MyListenTime.fromJson({'totalSec': 4000}));
    expect(report.total, 3);
    expect(report.artists.first.key, 'A');
    expect(report.artists.first.value, 2);
    expect(report.artists.last.value, 1);
    expect(report.hours[23], 1);
    expect(report.hours[0], 1);
    expect(report.hours.reduce((a, b) => a + b), 2);
    expect(report.time.totalSec, 4000);
  });
}
