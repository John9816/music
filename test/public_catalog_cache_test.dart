import 'dart:async';
import 'dart:convert';

import 'package:duck_music/core/api/api_client.dart';
import 'package:duck_music/core/api/music_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response catalog(Object data) => http.Response(jsonEncode(data), 200);

void main() {
  final uri = Uri.https('music.163.com', '/api/playlist/list', {'limit': '20'});

  test('identical concurrent catalogs share one credential-free request',
      () async {
    final response = Completer<http.Response>();
    var calls = 0;
    var renewals = 0;
    final client = ApiClient.forTesting(MockClient((request) async {
      calls++;
      expect(request.headers['authorization'], isNull);
      expect(request.headers['cookie'], isNull);
      return response.future;
    }))
      ..bearerToken = 'private'
      ..onUnauthorized = () async {
        renewals++;
      };
    final first = client.getPublicCatalog(uri);
    final second = client.getPublicCatalog(uri);
    response.complete(catalog({'code': 200, 'playlists': []}));
    expect(await first, await second);
    expect(await client.getPublicCatalog(uri), {'code': 200, 'playlists': []});
    expect(calls, 1);
    expect(renewals, 0);
  });

  test('catalog TTL expires and query parameters separate pages', () async {
    var now = DateTime(2026);
    var calls = 0;
    final client = ApiClient.forTesting(MockClient((_) async {
      calls++;
      return catalog({'code': 200, 'calls': calls});
    }), now: () => now);
    expect((await client.getPublicCatalog(uri))['calls'], 1);
    now = now.add(const Duration(seconds: 119));
    expect((await client.getPublicCatalog(uri))['calls'], 1);
    expect(
        (await client.getPublicCatalog(
            uri.replace(queryParameters: {'offset': '20'})))['calls'],
        2);
    now = now.add(const Duration(seconds: 1));
    expect((await client.getPublicCatalog(uri))['calls'], 3);
  });

  test('cached catalog cannot be mutated by another consumer', () async {
    final client = ApiClient.forTesting(MockClient((_) async => catalog({
          'code': 200,
          'playlists': [
            {'id': 1, 'name': 'original'}
          ]
        })));
    final data = await client.getPublicCatalog(uri);
    expect(() => data['code'] = 500, throwsUnsupportedError);
    expect(() => (data['playlists'] as List).clear(), throwsUnsupportedError);
    expect(
        () => data['playlists'][0]['name'] = 'changed', throwsUnsupportedError);
    expect((await client.getPublicCatalog(uri))['playlists'][0]['name'],
        'original');
  });

  test('LRU cache is bounded and retains recently used entries', () async {
    var calls = 0;
    final client = ApiClient.forTesting(MockClient((_) async {
      calls++;
      return catalog({'code': 200});
    }));
    Uri page(int n) => uri.replace(queryParameters: {'offset': '$n'});
    for (var i = 0; i < 64; i++) {
      await client.getPublicCatalog(page(i));
    }
    await client.getPublicCatalog(page(0));
    await client.getPublicCatalog(page(64));
    await client.getPublicCatalog(page(0));
    expect(calls, 65);
    await client.getPublicCatalog(page(1));
    expect(calls, 66);
  });

  test('failed endpoint cools down across queries then recovers', () async {
    var now = DateTime(2026);
    var calls = 0;
    var renewals = 0;
    final client = ApiClient.forTesting(MockClient((_) async {
      calls++;
      return calls == 1 ? http.Response('', 401) : catalog({'code': 200});
    }), now: () => now)
      ..onUnauthorized = () async {
        renewals++;
      };
    await expectLater(
        client.getPublicCatalog(uri), throwsA(isA<ApiException>()));
    await expectLater(
        client.getPublicCatalog(uri.replace(queryParameters: {'offset': '20'})),
        throwsA(isA<ApiException>()));
    expect(calls, 1);
    expect(renewals, 0);
    now = now.add(const Duration(seconds: 15));
    expect((await client.getPublicCatalog(uri))['code'], 200);
    expect(calls, 2);
  });

  test('application errors are not cached as successful catalogs', () async {
    var now = DateTime(2026);
    var calls = 0;
    final client = ApiClient.forTesting(MockClient((_) async {
      calls++;
      return catalog({'code': calls == 1 ? 500 : 200});
    }), now: () => now);
    expect((await client.getPublicCatalog(uri))['code'], 500);
    await expectLater(
        client.getPublicCatalog(uri), throwsA(isA<ApiException>()));
    now = now.add(const Duration(seconds: 15));
    expect((await client.getPublicCatalog(uri))['code'], 200);
    expect(calls, 2);
  });

  test('official playlist cache serves different MusicApi instances', () async {
    var calls = 0;
    final client = ApiClient.forTesting(MockClient((request) async {
      calls++;
      expect(request.url.host, 'music.163.com');
      return catalog({
        'code': 200,
        'playlists': [
          {'id': 1, 'name': 'official'}
        ]
      });
    }));
    expect((await MusicApi(client: client).getTopPlaylists()).single.name,
        'official');
    expect((await MusicApi(client: client).getTopPlaylists()).single.name,
        'official');
    expect(calls, 1);
  });

  test(
      'failed official playlist endpoint immediately falls back during cooldown',
      () async {
    var official = 0, backend = 0;
    final api =
        MusicApi(client: ApiClient.forTesting(MockClient((request) async {
      if (request.url.host == 'music.163.com') {
        official++;
        return http.Response('', 503);
      }
      backend++;
      return catalog({
        'code': 0,
        'data': {'list': []}
      });
    })));
    await api.getTopPlaylists();
    await api.getTopPlaylists(offset: 20);
    expect(official, 1);
    expect(backend, 2);
  });
}
