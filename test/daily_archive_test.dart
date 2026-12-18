import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/features/discover/daily_archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('daily feed keeps seven prior dates per source and replaces same day',
      () async {
    SharedPreferences.setMockInitialValues({});
    final archive = DailyArchive('qq');
    for (var i = 1; i <= 10; i++) {
      final date = DateTime(2026, 12, i);
      for (final title in ['old', 'new']) {
        await archive.save([
          Song.fromV1({'id': '$i', 'source': 'qq', 'name': title})
        ], date);
      }
    }
    final today = DateTime(2026, 12, 10);
    final result = await archive.previous(today);
    expect(result.length, 7);
    expect(result.keys.first, '2026-12-09');
    expect(result.values.first.single.name, 'new');
    expect(await DailyArchive('netease').previous(today), isEmpty);
  });
}
