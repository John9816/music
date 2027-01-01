import 'dart:convert';
import 'package:duck_music/core/api/api_client.dart';
import 'package:duck_music/core/api/music_api.dart';
import 'package:duck_music/core/models/song.dart';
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
  test('plain public lyrics survive a failed backend and timed lyrics win',
      () async {
    const text = '第一行\n第二行';
    const words = '[100,500](100,500,0)词';
    final api = apiFor((req) async {
      final id = req.url.queryParameters['id'];
      if (req.url.host == 'music.163.com') {
        return ok({
          'code': 200,
          if (id == '3') 'klyric': {'lyric': words},
          'lrc': {'lyric': id == '1' ? text : '[00:00.10]词'}
        });
      }
      if (id == '1') return http.Response('', 503);
      expect(id, '2');
      return ok({
        'code': 0,
        'data': {'official': true, 'karaokeLyrics': words}
      });
    });
    expect(await api.getLyric('1', requireVerified: true), text);
    expect(await api.getLyric('2', requireVerified: true), words);
    expect(await api.getLyric('3', requireVerified: true), words);
  });

  test(
      'plain lyrics accept timing only for the same recording and complete text',
      () async {
    const text = '清风吹过了山顶\n白云停在小河边\n窗边停着一只鸟\n黄昏染红了天空';
    const timed = '[7100,900](7100,500,0)清风(7600,400,0)吹过了山顶\n'
        '[9000,800](9000,800,0)白云停在小河边\n'
        '[12000,600](12000,600,0)窗边停着一只鸟\n'
        '[15000,900](15000,900,0)黄昏染红了天空';
    final song = Song.fromV1({
      'source': 'netease',
      'id': '999',
      'name': '风 和 云',
      'artist': '示例歌手',
      'durationMs': 206424
    });
    var name = '风和云', artist = '示例歌手', duration = '206', lyric = timed;
    var requests = 0;
    MusicApi getApi() => apiFor((req) async {
          if (req.url.host == 'search.kuwo.cn') {
            expect(req.url.queryParameters['all'], '风和云 示例歌手');
            return ok({
              'TOTAL': '1',
              'abslist': [
                {
                  'MUSICRID': 'MUSIC_123',
                  'NAME': name,
                  'ARTIST': artist,
                  'DURATION': duration
                }
              ]
            });
          }
          expect(req.url.path, '/api/v1/music/lyric');
          expect(req.url.queryParameters['id'], '123');
          expect(req.url.queryParameters['source'], 'kuwo');
          requests++;
          return ok({
            'code': 0,
            'data': {'official': true, 'karaokeLyrics': lyric}
          });
        });
    expect(await getApi().findTimedLyrics(song, text), timed);
    lyric = timed.replaceFirst('山顶', '山间');
    expect(await getApi().findTimedLyrics(song, text), isNull);
    lyric = timed;
    name = '风和云 (Live)';
    expect(await getApi().findTimedLyrics(song, text), isNull);
    name = '风和云';
    artist = '另一位歌手';
    expect(await getApi().findTimedLyrics(song, text), isNull);
    artist = '示例歌手';
    duration = '215';
    expect(await getApi().findTimedLyrics(song, text), isNull);
    expect(requests, 2);
  });

  test(
      'unavailable word timing uses verified public seconds without sending credentials',
      () async {
    const text = '一二三四五\n五六七八九\n九八七六五';
    final song = Song.fromV1(
        {'name': '测试', 'id': '400', 'artist': '艺人', 'durationMs': 206000});
    final api = apiFor((req) async {
      if (req.url.host == 'search.kuwo.cn') {
        return ok({
          'TOTAL': '1',
          'abslist': [
            {
              'MUSICRID': 'MUSIC_7',
              'NAME': '测试',
              'ARTIST': '艺人',
              'DURATION': '206'
            }
          ]
        });
      }
      if (req.url.host == 'api.751152.xyz') return http.Response('', 503);
      expect(req.url.host, 'www.kuwo.cn');
      expect(req.url.path, '/openapi/v1/www/lyric/getlyric');
      expect(req.url.queryParameters, {'musicId': '7'});
      return ok({
        'code': 200,
        'data': {
          'lrclist': [
            for (final (i, line) in text.split('\n').indexed)
              {
                'time': ['7.17', '25.921', '63.4'][i],
                'lineLyric': line
              }
          ]
        }
      });
    });
    final result = await api.findTimedLyrics(song, text);
    expect(result, '[0:07.170]一二三四五\n[0:25.921]五六七八九\n[1:03.400]九八七六五');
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
