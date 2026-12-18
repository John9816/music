import 'dart:convert';
import 'package:duck_music/core/api/api_client.dart';
import 'package:duck_music/core/api/music_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response ok(Object data) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
MusicApi apiFor(Future<http.Response> Function(http.Request) handler) =>
    MusicApi(
        client: ApiClient.forTesting(MockClient((r) async {
      if (r.url.host != 'api.751152.xyz') {
        expect(r.headers['Authorization'], isNull);
        expect(r.headers['Cookie'], isNull);
      }
      return handler(r);
    }))
          ..bearerToken = 'private');
void main() {
  const mid = '002mHNSC3AMxG0';
  final track = {
    'mid': 'songMid',
    'name': '音乐',
    'album': {'mid': mid, 'name': '专辑'},
    'singer': [
      {'name': '歌手', 'mid': 'artistMid'}
    ],
    'interval': 200
  };
  test('QQ album page and chart preserve track identity', () async {
    final api = apiFor((req) async {
      expect(req.url.host, 'u.y.qq.com');
      final action = jsonDecode(req.url.queryParameters['data']!)['req_1'];
      final album = action['method'] == 'GetAlbumSongList';
      if (album) {
        expect(action['param'], {'albumMid': mid, 'begin': 3, 'num': 1});
      } else {
        expect(action['param'], {'topId': 26, 'offset': 0, 'num': 300});
      }
      return ok({
        'code': 0,
        'req_1': {
          'code': 0,
          'data': album
              ? {
                  'albumMid': mid,
                  'curBegin': 3,
                  'totalNum': 4,
                  'songList': [
                    {'songInfo': track}
                  ]
                }
              : {
                  'data': {'topId': 26, 'totalNum': 1},
                  'songInfoList': [track]
                }
        }
      });
    });
    for (final songs in [
      await api.getAlbumDetail(mid, source: 'qq', offset: 3, limit: 1),
      await api.getTopListDetail(26, source: 'qq')
    ]) {
      final song = songs.single;
      expect(song.id, 'songMid');
      expect(song.album.detailId, mid);
      expect(song.artists.single.sourceId, 'artistMid');
      expect(song.durationMs, 200000);
    }
  });
  test('QQ incomplete page falls back to the original source and page',
      () async {
    final api = apiFor((req) async {
      if (req.url.host == 'u.y.qq.com') {
        return ok({
          'code': 0,
          'req_1': {
            'code': 0,
            'data': {
              'albumMid': mid,
              'curBegin': 3,
              'totalNum': 7,
              'songList': []
            }
          }
        });
      }
      expect(req.url.queryParameters['page'], '2');
      expect(req.url.queryParameters['source'], 'qq');
      return ok({
        'code': 0,
        'data': {
          'list': [
            {'id': 'fallback', 'name': 'song'}
          ]
        }
      });
    });
    expect(
        (await api.getAlbumDetail(mid, source: 'qq', offset: 3, limit: 3))
            .single
            .id,
        'fallback');
  });
  test('NetEase prefers YRC, then LRC, then verified backend', () async {
    const words = '[100,500](100,500,0)词';
    const line = '[00:01]第一句';
    final api = apiFor((req) async {
      if (req.url.host == 'api.751152.xyz') {
        return ok({
          'code': 0,
          'data': {'lineLyrics': 'fallback', 'official': true}
        });
      }
      expect(req.url.path, '/api/song/lyric/v1');
      final id = req.url.queryParameters['id'];
      return ok({
        'code': 200,
        'yrc': {'lyric': id == '1' ? words : 'bad'},
        'lrc': {'lyric': id == '3' ? '' : line}
      });
    });
    expect(await api.getLyric('1', requireVerified: true), words);
    expect(await api.getLyric('2'), line);
    expect(await api.getLyric('3', requireVerified: true), 'fallback');
  });
  test('QQ search skips repeated failures during cooldown', () async {
    int official = 0, backend = 0;
    final api = apiFor((req) async {
      if (req.url.host == 'c.y.qq.com') {
        official++;
        return http.Response('', 500);
      }
      backend++;
      return ok({
        'code': 0,
        'data': {'list': []}
      });
    });
    await api.searchSongs('a', source: 'qq');
    await api.searchSongs('b', source: 'qq');
    expect(official, 1);
    expect(backend, 2);
  });
}
