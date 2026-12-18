import 'dart:convert';

import 'package:duck_music/core/api/api_client.dart';
import 'package:duck_music/core/api/music_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response reply(String body) => http.Response.bytes(utf8.encode(body), 200);

void main() {
  test('QQ track lookup preserves MID, album and anonymous transport',
      () async {
    final client = ApiClient.forTesting(MockClient((req) async {
      expect(req.url.host, 'u.y.qq.com');
      expect(req.headers['Authorization'], isNull);
      return reply(jsonEncode({
        'code': 0,
        'req_1': {
          'code': 0,
          'data': {
            'track_info': {
              'mid': '12345678901234',
              'name': '曲名',
              'album': {'mid': 'album1', 'name': '专辑'},
              'singer': [
                {'name': '歌手'}
              ],
              'interval': 281
            }
          }
        }
      }));
    }))
      ..bearerToken = 'private';
    final api = MusicApi(client: client);
    final song = await api.qqTrack('12345678901234');
    expect(song?.name, '曲名');
    expect(song?.artistNames, '歌手');
    expect(song?.album.picUrl, contains('album1'));
    expect(song?.durationMs, 281000);
    expect(await api.qqTrack('12345678901235'), isNull);
  });
  test('Kuwo search uses zero-based pages and accepts escaped quotes',
      () async {
    final client = ApiClient.forTesting(MockClient((req) async {
      expect(req.url.host, 'search.kuwo.cn');
      expect(req.url.queryParameters['pn'], '2');
      expect(req.url.queryParameters['all'], '风 & 雨');
      expect(req.headers['Authorization'], isNull);
      return reply(
          r'''{'abslist':[{'MUSICRID':'MUSIC_41','NAME':'Don\'t','DURATION':'123','ARTIST':'甲','ARTISTID':8}]}''');
    }))
      ..bearerToken = 'private';
    final song = (await MusicApi(client: client)
            .searchSongs('风 & 雨', source: 'kuwo', offset: 30, limit: 15))
        .single;
    expect(song.id, '41');
    expect(song.name, "Don't");
    expect(song.durationMs, 123000);
    expect(song.artists.single.sourceId, '8');
  });

  test('Kuwo recommendations use the nested playlist page', () async {
    final api = MusicApi(client: ApiClient.forTesting(MockClient((req) async {
      expect(req.url.host, 'wapi.kuwo.cn');
      expect(req.url.queryParameters['pn'], '1');
      return reply(
          '{"code":200,"data":{"data":[{"id":9,"name":"晚风","total":"12","listencnt":"300"}]}}');
    })));
    final list = (await api.getRecommendedPlaylists(source: 'kuwo')).single;
    expect(list.source, 'kuwo');
    expect(list.trackCount, 12);
    expect(list.playCount, 300);
  });

  test('QQ keeps song, album and singer mids and one-based page', () async {
    final api = MusicApi(client: ApiClient.forTesting(MockClient((req) async {
      expect(req.url.host, 'c.y.qq.com');
      expect(req.url.queryParameters['p'], '2');
      return reply(
          '{"code":0,"data":{"song":{"list":[{"songmid":"s1","songname":"雨","albummid":"a1","singer":[{"mid":"m1","name":"甲"}]}]}}}');
    })));
    final song = (await api.searchSongs('雨', source: 'qq', offset: 30)).single;
    expect(song.id, 's1');
    expect(song.album.detailId, 'a1');
    expect(song.artists.single.sourceId, 'm1');
  });

  test('Only backend gets credentials and upstream 401 never refreshes',
      () async {
    var fallbacks = 0;
    final client = ApiClient.forTesting(MockClient((req) async {
      if (req.url.host == 'c.y.qq.com') {
        expect(req.headers['Authorization'], isNull);
        expect(req.headers['Cookie'], isNull);
        return switch (req.url.queryParameters['w']) {
          'empty' =>
            reply('{"code":0,"data":{"song":{"list":[],"totalnum":0}}}'),
          'broken' => reply('{"code":0,"data":{"song":{"list":[{}]}}}'),
          _ => http.Response('', 401),
        };
      }
      expect(req.url.path, endsWith('/music/search'));
      expect(req.headers['Authorization'], 'Bearer private');
      fallbacks++;
      return reply('{"code":0,"data":{"list":[]}}');
    }))
      ..bearerToken = 'private';
    client.onUnauthorized = () async {
      fail('unexpected session renewal');
    };
    final api = MusicApi(client: client);
    expect(await api.searchSongs('empty', source: 'qq'), isEmpty);
    expect(fallbacks, 0);
    await api.searchSongs('broken', source: 'qq');
    await api.searchSongs('reject', source: 'qq');
    expect(fallbacks, 2);
  });
}
