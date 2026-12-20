import 'dart:convert';
import 'package:duck_music/core/api/api_client.dart';
import 'package:duck_music/core/api/music_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response reply(Object data) => http.Response(jsonEncode(data), 200);
Map<String, dynamic> qqPage(
        {String id = '7729596131',
        int offset = 0,
        int total = 2,
        List<Object>? rows}) =>
    {
      'code': 0,
      'subcode': 0,
      'cdlist': [
        {
          'disstid': id,
          'dissid': 7729596,
          'song_begin': offset,
          'total_song_num': total,
          'cur_song_num': rows?.length ?? 2,
          'songlist': rows ??
              [
                {
                  'songmid': 'mid1',
                  'songname': 'one',
                  'interval': 149,
                  'albummid': '',
                  'singer': [
                    {'mid': 'artist1', 'name': 'artist'}
                  ]
                },
                {'songmid': 'mid2', 'songname': 'two', 'interval': 180},
              ],
        }
      ],
    };
Map<String, dynamic> kuwoPage(
        {String id = '3701313176',
        int pn = 0,
        int rn = 300,
        int total = 2,
        List<Object>? rows}) =>
    {
      'result': 'ok',
      'id': id,
      'pn': pn,
      'rn': rn,
      'total': total,
      'musiclist': rows ??
          [
            {
              'id': '41',
              'name': 'one',
              'artist': 'a&b',
              'artistid': '8',
              'album': 'album',
              'albumid': '9',
              'duration': '190',
              'albumpic': 'http://img1.kuwo.cn/star/albumcover/120/a.jpg'
            },
            {'id': '42', 'name': 'two', 'duration': '200'},
          ],
    };
void main() {
  test('QQ list uses inclusive pagination and preserves full playlist IDs',
      () async {
    var calls = 0;
    final api = MusicApi(
        client: ApiClient.forTesting(MockClient((r) async {
      calls++;
      expect(r.url.path, '/splcloud/fcgi-bin/fcg_get_diss_by_tag.fcg');
      expect(r.url.queryParameters['sin'], '5');
      expect(r.url.queryParameters['ein'], '5');
      expect(r.headers['authorization'], isNull);
      return reply({
        'code': 0,
        'subcode': 0,
        'data': {
          'sin': 5,
          'ein': 5,
          'sum': 6,
          'list': [
            {
              'dissid': '7729596131',
              'dissname': 'playlist',
              'imgurl': 'https://img.example/a',
              'creator': {'name': 'creator'},
              'listennum': '300'
            }
          ]
        }
      });
    }))
          ..bearerToken = 'private');
    final list = await api.getTopPlaylists(source: 'qq', offset: 5, limit: 1);
    expect(list.single.detailId, '7729596131');
    expect(list.single.creatorName, 'creator');
    expect(list.single.playCount, 300);
    await api.getTopPlaylists(source: 'qq', offset: 5, limit: 1);
    expect(calls, 1);
  });
  test('QQ recommendation uses the official playlist list', () async {
    final api = MusicApi(client: ApiClient.forTesting(MockClient((r) async {
      expect(r.url.host, 'c.y.qq.com');
      return reply({
        'code': 0,
        'subcode': 0,
        'data': {
          'sin': 0,
          'ein': 0,
          'sum': 1,
          'list': [
            {'dissid': '9', 'dissname': 'recommend'}
          ]
        }
      });
    })));
    expect(
        (await api.getRecommendedPlaylists(source: 'qq', limit: 1)).single.name,
        'recommend');
  });
  for (final source in ['qq', 'kuwo']) {
    test('$source details are anonymous, ordered and cached', () async {
      var calls = 0;
      final client = ApiClient.forTesting(MockClient((r) async {
        calls++;
        expect(r.headers['authorization'], isNull);
        expect(r.headers['cookie'], isNull);
        return reply(source == 'qq' ? qqPage() : kuwoPage());
      }))
        ..bearerToken = 'private';
      final id = source == 'qq' ? 7729596131 : 3701313176;
      final api = MusicApi(client: client);
      final songs = await api.getPlaylistDetail(id, source: source);
      expect(songs.map((s) => s.id),
          source == 'qq' ? ['mid1', 'mid2'] : ['41', '42']);
      expect(songs.first.durationMs, source == 'qq' ? 149000 : 190000);
      if (source == 'qq') {
        expect(songs.first.artists.single.sourceId, 'artist1');
      }
      if (source == 'kuwo') {
        expect(songs.first.artistNames, 'a / b');
        expect(songs.first.album.picUrl,
            'https://img1.kuwo.cn/star/albumcover/500/a.jpg');
      }
      await api.getPlaylistDetail(id, source: source);
      expect(calls, 1);
    });
    test('$source pages terminate at an authoritative empty page', () async {
      final api = MusicApi(
          client: ApiClient.forTesting(MockClient((r) async => reply(
              source == 'qq'
                  ? qqPage(offset: 2, total: 2, rows: [])
                  : kuwoPage(pn: 1, rn: 2, total: 2, rows: [])))));
      final page = await api.getPlaylistPage(
          source == 'qq' ? '7729596131' : '3701313176',
          source: source,
          offset: 2,
          limit: 2);
      expect(page.songs, isEmpty);
      expect(page.hasMore, isFalse);
      expect(page.nextOffset, 2);
    });
    for (final defect in ['identity', 'short', 'malformed', 'http']) {
      test('$source $defect failure retains source and backend page', () async {
        var backend = 0;
        final api = MusicApi(
            client: ApiClient.forTesting(MockClient((r) async {
          if (r.url.host == 'api.751152.xyz') {
            backend++;
            expect(r.url.queryParameters['source'], source);
            expect(r.url.queryParameters['page'], '2');
            expect(r.url.queryParameters['pageSize'], '2');
            expect(r.headers['authorization'], 'Bearer private');
            return reply({
              'code': 0,
              'data': {
                'list': [
                  {'id': 'fallback', 'name': 'fallback'}
                ],
                'total': 3
              }
            });
          }
          if (defect == 'http') return http.Response('', 503);
          final rows = defect == 'short'
              ? <Object>[]
              : defect == 'malformed'
                  ? <Object>[{}, {}]
                  : null;
          return reply(source == 'qq'
              ? qqPage(
                  id: defect == 'identity' ? 'wrong' : '7729596131',
                  offset: 2,
                  total: 4,
                  rows: rows)
              : kuwoPage(
                  id: defect == 'identity' ? 'wrong' : '3701313176',
                  pn: 1,
                  rn: 2,
                  total: 4,
                  rows: rows));
        }))
              ..bearerToken = 'private');
        final page = await api.getPlaylistPage(
            source == 'qq' ? '7729596131' : '3701313176',
            source: source,
            offset: 2,
            limit: 2);
        expect(page.songs.single.id, 'fallback');
        expect(backend, 1);
      });
    }
  }
  test('QQ private playlist is neither successful cache nor endpoint outage',
      () async {
    var official = 0, backend = 0;
    final api = MusicApi(client: ApiClient.forTesting(MockClient((r) async {
      if (r.url.host == 'api.751152.xyz') {
        backend++;
        return reply({
          'code': 0,
          'data': {'list': []}
        });
      }
      official++;
      return r.url.queryParameters['disstid'] == '1'
          ? reply({'code': 0, 'subcode': 4000, 'msg': 'check privacy error!'})
          : reply(qqPage());
    })));
    await api.getPlaylistDetail(1, source: 'qq');
    await api.getPlaylistDetail(1, source: 'qq');
    expect((await api.getPlaylistDetail(7729596131, source: 'qq')).length, 2);
    expect(official, 3);
    expect(backend, 2);
  });
}
