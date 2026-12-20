import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/models/playlist.dart';
import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/core/player/player_controller.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/playlists/playlist_detail_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends PlayerController {
  _Player(SettingsController settings) : super(settings: settings);
  Song? selected;
  @override
  Song? get current => selected;
  void selectSong(Song song) {
    selected = song;
    notifyListeners();
  }
}

void main() {
  testWidgets('current song updates do not rebuild the playlist scroll body',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final settings = SettingsController();
    final player = _Player(settings);
    final auth = AuthController();
    addTearDown(settings.dispose);
    addTearDown(player.dispose);
    addTearDown(auth.dispose);
    var loads = 0;
    final songs = List.generate(
        100,
        (i) => Song(
              id: '$i',
              name: 'track $i',
              source: 'netease',
              artists: const [Artist(id: 1, name: 'artist')],
              album: const Album(id: 1, name: 'album'),
              durationMs: 180000,
            ));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<PlayerController>.value(value: player),
        ChangeNotifierProvider<SettingsController>.value(value: settings),
        ChangeNotifierProvider<AuthController>.value(value: auth),
      ],
      child: MaterialApp(
        theme:
            AppTheme.byId('light').data.copyWith(platform: TargetPlatform.iOS),
        home: PlaylistDetailView(
          playlist: Playlist(id: 1, name: 'playlist'),
          loader: () async {
            loads++;
            return songs;
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final before =
        tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    final offset = before.controller!.offset;
    player.selectSong(songs.last);
    await tester.pumpAndSettle();
    final after =
        tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    expect(identical(before, after), isTrue);
    expect(after.controller!.offset, offset);
    expect(loads, 1);
    expect(
        find.text('继续播放：track 99-artist', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
