import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:duck_music/core/api/api_client.dart';
import 'package:duck_music/core/api/music_api.dart';
import 'package:duck_music/core/api/music_recognition_api.dart';
import 'package:duck_music/features/search/music_recognition_page.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response jsonResponse(Object data, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), status);

class _FixtureRecognition extends MusicRecognitionApi {
  int calls = 0;
  @override
  Future<IdentifiedTrack?> identify(http.Client client, Uint8List bytes,
      {required String extension, String token = ''}) async {
    calls++;
    expect(extension, 'mp3');
    expect(bytes, [1, 2, 3]);
    return const IdentifiedTrack('晚风', '测试歌手', '测试专辑');
  }
}

void main() {
  test(
      'NetEase catalog uses first-party pagination, native IDs and no account token',
      () async {
    final client = ApiClient.forTesting(MockClient((req) async {
      expect(req.url.host, 'music.163.com');
      expect(req.url.path, '/api/cloudsearch/pc');
      expect(req.url.queryParameters,
          {'s': '晚风', 'type': '1', 'offset': '30', 'limit': '15'});
      expect(req.headers.containsKey('authorization'), isFalse);
      return jsonResponse({
        'code': 200,
        'result': {
          'songs': [
            {
              'id': 90001,
              'name': '晚风',
              'ar': [
                {'id': 91, 'name': '歌手 A'},
                {'id': 92, 'name': '歌手 B'}
              ],
              'al': {
                'id': 88,
                'name': '专辑',
                'picUrl': 'https://p1.music.126.net/example.jpg'
              },
              'dt': 212345,
            }
          ]
        }
      });
    }))
      ..bearerToken = 'private-session';
    final song = (await MusicApi(client: client)
            .searchSongs('晚风', offset: 30, limit: 15))
        .single;
    expect(song.id, '90001');
    expect(song.durationMs, 212345);
    expect(song.source, 'netease');
    expect(song.artists.last.detailId, '92');
    expect(song.album.detailId, '88');
  });

  test(
      'empty results stay empty and upstream 401 does not affect the DuckMusic session',
      () async {
    final hosts = <String>[];
    var reject = false;
    final client = ApiClient.forTesting(MockClient((req) async {
      hosts.add(req.url.host);
      if (req.url.host == 'music.163.com') {
        expect(req.headers.containsKey('authorization'), isFalse);
        return reject
            ? jsonResponse({}, 401)
            : jsonResponse({
                'code': 200,
                'result': {'songCount': 0}
              });
      }
      expect(req.headers['Authorization'], 'Bearer private-session');
      return jsonResponse({
        'code': 0,
        'data': {'list': []}
      });
    }))
      ..bearerToken = 'private-session';
    var refreshes = 0;
    client.onUnauthorized = () async {
      refreshes++;
    };
    final api = MusicApi(client: client);
    expect(await api.searchSongs('empty'), isEmpty);
    expect(hosts, ['music.163.com']);
    reject = true;
    expect(await api.searchSongs('unavailable'), isEmpty);
    expect(hosts, ['music.163.com', 'music.163.com', 'api.751152.xyz']);
    expect(refreshes, 0);
  });

  test('playlist pagination looks up missing IDs, keeps order and terminates',
      () async {
    final paths = <String>[];
    final api = MusicApi(client: ApiClient.forTesting(MockClient((req) async {
      paths.add(req.url.path);
      if (req.url.path == '/api/v6/playlist/detail') {
        return jsonResponse({
          'code': 200,
          'playlist': {
            'trackCount': 3,
            'trackIds': [
              {'id': 7},
              {'id': 5},
              {'id': 9}
            ],
            'tracks': []
          }
        });
      }
      expect(req.url.queryParameters['ids'], '[5,9]');
      return jsonResponse({
        'code': 200,
        'songs': [
          {'id': 9, 'name': '九'},
          {'id': 5, 'name': '五'}
        ]
      });
    })));
    final page =
        await api.getPlaylistPage('77', source: 'netease', offset: 1, limit: 2);
    expect(page.songs.map((s) => s.id), ['5', '9']);
    expect(page.nextOffset, 3);
    expect(page.hasMore, isFalse);
    expect(paths, ['/api/v6/playlist/detail', '/api/song/detail']);
  });

  test('QQ chart ID and artwork belong to QQ metadata', () async {
    final api = MusicApi(client: ApiClient.forTesting(MockClient((r) async {
      expect(r.url.host, 'c.y.qq.com');
      return jsonResponse({
        'code': 0,
        'data': {
          'topList': [
            {
              'id': 26,
              'topTitle': '热歌',
              'picUrl': 'https://example.com/qq.jpg',
              'listenCount': 77
            }
          ]
        }
      });
    })));
    final chart = (await api.getTopLists(source: 'qq')).single;
    expect(chart.source, 'qq');
    expect(chart.detailId, '26');
    expect(chart.playCount, 77);
  });

  test(
      'recognition posts only a multipart audio sample to AudD and distinguishes misses/errors',
      () async {
    final api = MusicRecognitionApi();
    Object response = {
      'status': 'success',
      'result': {'title': 'Hello', 'artist': 'Adele', 'album': '25'}
    };
    int status = 200;
    final client = MockClient((r) async {
      expect(r.method, 'POST');
      expect(r.url.toString(), 'https://api.audd.io/');
      expect(r.headers.containsKey('Authorization'), isFalse);
      final body = latin1.decode(r.bodyBytes);
      expect(body, contains('name="file"'));
      expect(body, contains('filename="sample.wav"'));
      expect(body, isNot(contains('api_token')));
      return jsonResponse(response, status);
    });
    Future<IdentifiedTrack?> match() =>
        api.identify(client, Uint8List.fromList([1, 2, 3]), extension: 'wav');
    expect((await match())!.query, 'Hello Adele');
    response = {'status': 'success', 'result': null};
    expect(await match(), isNull);
    response = {
      'status': 'error',
      'error': {'error_code': 901}
    };
    await expectLater(match(), throwsA(isA<RecognitionFailure>()));
    status = 429;
    await expectLater(match(), throwsA(isA<RecognitionFailure>()));
    await expectLater(api.identify(client, Uint8List(0), extension: 'wav'),
        throwsA(isA<RecognitionFailure>()));
  });

  testWidgets(
      'file result returns a searchable track and a cancelled picker cannot upload',
      (tester) async {
    final api = _FixtureRecognition();
    final first = Completer<XFile?>();
    int picks = 0;
    final file = XFile.fromData(Uint8List.fromList([1, 2, 3]),
        name: '片段', mimeType: 'audio/mpeg');
    String? query;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () async {
                  query = await Navigator.push<String>(
                      context,
                      MaterialPageRoute(
                          builder: (_) => MusicRecognitionPage(
                              api: api,
                              pickClip: () => ++picks == 1
                                  ? first.future
                                  : Future.value(file))));
                },
                child: const Text('打开识曲')))));
    await tester.tap(find.text('打开识曲'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择音频片段识别'));
    await tester.pump();
    await tester.tap(find.text('取消识别'));
    first.complete(file);
    await tester.pumpAndSettle();
    expect(api.calls, 0);
    await tester.tap(find.text('选择音频片段识别'));
    await tester.pumpAndSettle();
    expect(find.text('晚风'), findsOneWidget);
    expect(api.calls, 1);
    await tester.tap(find.text('在曲库中搜索'));
    await tester.pumpAndSettle();
    expect(query, '晚风 测试歌手');
  });
}
