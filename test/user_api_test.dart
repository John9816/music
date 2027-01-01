import 'dart:convert';

import 'package:duck_music/core/api/api_client.dart';
import 'package:duck_music/core/api/user_api.dart';
import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/core/services/user_playlist_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:duck_music/core/api/music_social_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
      'top inserts preserve batch order, duplicates, account boundaries and append mode',
      () async {
    SharedPreferences.setMockInitialValues(
        {'auth_user_id': 'one', 'add_new_songs_at_top': true});
    final rows = ['a', 'b'];
    final api =
        UserApi(client: ApiClient.forTesting(MockClient((request) async {
      http.Response response(Object data) =>
          http.Response(jsonEncode({'code': 0, 'data': data}), 200);
      if (request.method == 'GET') {
        return response({
          'items': [
            for (final id in rows) {'id': id, 'songId': id}
          ]
        });
      }
      final id = jsonDecode(request.body)['songId'] as String;
      if (!rows.contains(id)) rows.add(id);
      return response({'id': id});
    })));
    Future<void> add(String ids) => api.addSongsToPlaylist(
        '8',
        [
          for (final id in ids.split('')) Song.fromV1({'id': id, 'name': id})
        ],
        'token',
        isCurrent: () => true);
    Future<String> order() async =>
        (await api.getUserPlaylistSongs('8', 'token'))
            .map((r) => r['songId'])
            .join();
    await add('cbd');
    expect(await order(), 'cdab');
    await add('e');
    expect(await order(), 'ecdab');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('add_new_songs_at_top', false);
    await add('f');
    expect(await order(), 'ecdabf');
    rows.remove('c');
    expect(await order(), 'edabf');
    await prefs.setString('auth_user_id', 'two');
    expect(await order(), 'abdef');
  });

  test('share history keeps metadata only and never crosses accounts',
      () async {
    SharedPreferences.setMockInitialValues({'auth_user_id': 'account'});
    final api = MusicSocialApi(
        client:
            ApiClient.forTesting(MockClient((request) async => http.Response(
                jsonEncode({
                  'code': 0,
                  'data': {'token': 'test-public-link'}
                }),
                200))));
    for (var i = 0; i < 2; i++) {
      await api.saveShare(
          source: 'qq',
          songId: 'song',
          name: 'name',
          artist: 'artist',
          album: 'album',
          coverUrl: '',
          durationSec: 8,
          token: 'session');
    }
    final prefs = await SharedPreferences.getInstance();
    final history = (await ShareHistory.current())!;
    expect(history.entries.single.identity, 'qq:song');
    expect(prefs.getStringList('shares.index.account').toString(),
        isNot(contains('test-public-link')));
    await prefs.setString('auth_user_id', 'second');
    expect((await ShareHistory.current())!.entries, isEmpty);
    await history.record(history.entries.single, remove: true);
    expect(history.entries, isEmpty);
  });

  test('loads only the latest playback history item for startup restore',
      () async {
    late http.Request captured;
    final client = ApiClient.forTesting(
      MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'items': [
                {
                  'id': 'history-1',
                  'songId': 'song-1',
                  'name': '最后播放',
                },
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final latest = await UserApi(client: client).getLatestHistory('token');

    expect(latest?['songId'], 'song-1');
    expect(captured.url.path, '/api/user/music/history');
    expect(captured.url.queryParameters, {'page': '0', 'size': '1'});
    expect(captured.headers['authorization'], 'Bearer token');
  });

  test('saving a collection refreshes once and stops when the account changes',
      () async {
    final saved = <String>[];
    final revision = UserPlaylistLibrary.instance.revision;
    final client = ApiClient.forTesting(MockClient((request) async {
      expect(request.url.path, '/api/user/music/playlists/42/items');
      expect(request.method, 'POST');
      final song = jsonDecode(request.body);
      saved.add("${song['source']}:${song['songId']}");
      expect(UserPlaylistLibrary.instance.revision, revision);
      return http.Response(jsonEncode({'code': 0, 'data': null}), 200,
          headers: {'content-type': 'application/json'});
    }));
    final progress = <int>[];
    await UserApi(client: client).addSongsToPlaylist(
        '42',
        [
          for (final source in ['netease', 'qq', 'kuwo'])
            Song.fromUserLibraryItem(
                {'id': 'a', 'name': 'test', 'source': source}),
        ],
        'token',
        isCurrent: () => progress.length < 2,
        onProgress: progress.add);
    expect(saved, ['netease:a', 'qq:a']);
    expect(progress, [1, 2]);
    expect(UserPlaylistLibrary.instance.revision, revision + 1);
  });

  test('deletes a playlist and a playlist item through the user API', () async {
    final requests = <http.Request>[];
    final client = ApiClient.forTesting(
      MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({'code': 0, 'data': null}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final api = UserApi(client: client);

    await api.deleteUserPlaylist('42', 'token');
    await api.deleteUserPlaylistSong('42', '9', 'token');

    expect(requests.map((request) => request.method), ['DELETE', 'DELETE']);
    expect(
      requests.map((request) => request.url.path),
      [
        '/api/user/music/playlists/42',
        '/api/user/music/playlists/42/items/9',
      ],
    );
    expect(
      requests.map((request) => request.headers['authorization']),
      ['Bearer token', 'Bearer token'],
    );
  });
}
