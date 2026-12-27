import 'dart:async';
import 'dart:convert';

import 'package:duck_music/core/api/api_client.dart';
import 'package:duck_music/core/api/auth_api.dart';
import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response ok([Map<String, Object> data = const {}]) =>
    http.Response(jsonEncode({'code': 0, 'data': data}), 200);
http.Response denied() => http.Response('{"code":401}', 401);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({
        'auth_token': 'old',
        'auth_refresh_token': 'refresh',
      }));

  test('login and refresh ignore the active bearer and never renew on 401',
      () async {
    final headers = <String?>[];
    var renewals = 0;
    final client = ApiClient.forTesting(MockClient((req) async {
      headers.add(req.headers['authorization']);
      return denied();
    }))
      ..bearerToken = 'old'
      ..onUnauthorized = () async {
        renewals++;
      };
    final api = AuthApi(client: client);
    await expectLater(api.login('b', 'bad'), throwsA(isA<ApiException>()));
    await expectLater(
        api.refreshToken('refresh'), throwsA(isA<ApiException>()));
    expect(headers, [null, null]);
    expect(renewals, 0);
  });

  test('late 401 reuses a completed rotation', () async {
    final pending = Completer<http.Response>();
    var renewals = 0;
    final client = ApiClient.forTesting(MockClient((req) async {
      if (req.headers['authorization'] == 'Bearer new') return ok();
      if (req.url.path == '/slow') return pending.future;
      return denied();
    }))
      ..bearerToken = 'old';
    client.onUnauthorized = () async {
      renewals++;
      client.bearerToken = 'new';
    };
    final slow = client.getJson('slow');
    await client.getJson('fast');
    pending.complete(denied());
    await slow;
    expect(renewals, 1);
  });

  test('an upstream error message cannot invalidate a session', () async {
    var renewals = 0;
    final client = ApiClient.forTesting(MockClient(
        (_) async => http.Response('{"message":"upstream unauthorized"}', 503)))
      ..bearerToken = 'old'
      ..onUnauthorized = () async {
        renewals++;
      };
    await expectLater(client.getJson('songs'), throwsA(isA<ApiException>()));
    expect(renewals, 0);
  });

  test('a lost rotation response is recovered immediately and persisted',
      () async {
    var calls = 0;
    final client = ApiClient.forTesting(MockClient((req) async {
      if (req.url.path != '/api/auth/refresh') return denied();
      if (++calls == 1) throw http.ClientException('connection lost');
      return ok({'token': 'recovered', 'refreshToken': 'replacement'});
    }));
    final auth = AuthController(api: AuthApi(client: client));
    await auth.load();
    expect(calls, 2);
    expect(auth.token, 'recovered');
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    expect(prefs.getString('auth_refresh_token'), 'replacement');
  });
  for (final code in ['TOKEN_EXPIRED', 'INVALID_REFRESH_TOKEN', '401']) {
    test('refresh rejection requires refresh-specific evidence ($code)',
        () async {
      final client = ApiClient.forTesting(MockClient((req) async {
        if (req.url.path != '/api/auth/refresh') return denied();
        return http.Response(
            jsonEncode({
              'code': code,
              'message':
                  code == '401' ? 'Invalid refresh token' : 'unauthorized',
            }),
            401);
      }));
      final auth = AuthController(api: AuthApi(client: client));
      await auth.load();
      final prefs = await SharedPreferences.getInstance();
      expect(auth.isLoggedIn, code == 'TOKEN_EXPIRED');
      expect(prefs.containsKey('auth_refresh_token'), auth.isLoggedIn);
    });
  }

  test('concurrent 401s share renewal and a restart uses the replacement',
      () async {
    final tokens = <String>[];
    final client = ApiClient.forTesting(MockClient((req) async {
      if (req.url.path == '/api/user/me') return ok();
      if (req.url.path != '/api/auth/refresh') {
        return req.headers['authorization'] == 'Bearer old' ? denied() : ok();
      }
      tokens.add(jsonDecode(req.body)['refresh_token'] as String);
      await Future<void>.delayed(Duration.zero);
      return ok({'token': 'next', 'refreshToken': 'r2', 'expiresInMinutes': 1});
    }));
    final auth = AuthController(api: AuthApi(client: client));
    await auth.load();
    await Future.wait([client.getJson('a'), client.getJson('b')]);
    expect(tokens, ['refresh']);
    auth.dispose();
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await AuthController(api: AuthApi(client: client)).load();
    expect(tokens, ['refresh', 'r2']);
  });
  for (final status in [400, 401, 403, 503]) {
    test('generic refresh failure $status preserves saved credentials',
        () async {
      final client = ApiClient.forTesting(MockClient((req) async {
        if (req.url.path == '/api/auth/refresh') {
          return http.Response('{"message":"gateway error"}', status);
        }
        return denied();
      }));
      final auth = AuthController(api: AuthApi(client: client));
      await auth.load();
      expect(auth.token, 'old');
      expect(
          (await SharedPreferences.getInstance())
              .getString('auth_refresh_token'),
          'refresh');
    });
  }
  test(
      'requests during playback renew once before expiry, including JWT fallback',
      () async {
    final jwt = base64Url.encode(utf8.encode('{"exp":200}'));
    SharedPreferences.setMockInitialValues(
        {'auth_token': 'x.$jwt.y', 'auth_refresh_token': 'r'});
    var seconds = 100;
    var calls = 0;
    final headers = <String?>[];
    final client = ApiClient.forTesting(MockClient((req) async {
      if (req.url.path == '/api/auth/refresh') {
        calls++;
        return ok({
          'accessToken': 'next',
          'refreshToken': 'rotated',
          'expiresInMinutes': 120
        });
      }
      if (req.url.path != '/api/user/me') {
        headers.add(req.headers['authorization']);
      }
      return ok();
    }));
    final auth = AuthController(
        api: AuthApi(client: client),
        now: () => DateTime.fromMillisecondsSinceEpoch(seconds * 1000));
    await auth.load();
    expect(calls, 0);
    seconds = 145;
    await Future.wait([client.getJson('songs'), client.getJson('playlist')]);
    expect(calls, 1);
    expect(headers, ['Bearer next', 'Bearer next']);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth_refresh_token'), 'rotated');
    expect(prefs.getInt('auth_expires_at_ms'), 7345000);
  });

  for (final logout in [true, false]) {
    test(
        'pending renewal cannot undo logout or overwrite a replacement account (logout=$logout)',
        () async {
      final started = Completer<void>();
      final pending = Completer<http.Response>();
      final client = ApiClient.forTesting(MockClient((req) async {
        switch (req.url.path) {
          case '/api/auth/refresh':
            started.complete();
            return pending.future;
          case '/api/auth/login':
            return ok({'accessToken': 'b', 'refreshToken': 'rb', 'userId': 2});
          case '/write':
            return denied();
          default:
            return ok();
        }
      }));
      final auth = AuthController(api: AuthApi(client: client));
      await auth.load();
      final failed =
          expectLater(client.postJson('write'), throwsA(isA<ApiException>()));
      await started.future;
      if (logout) {
        await auth.logout();
      } else {
        await auth.login('second', 'pw');
      }
      pending.complete(logout ? ok({'accessToken': 'stale'}) : denied());
      await failed;
      expect(auth.token, logout ? null : 'b');
      expect(auth.userId, logout ? null : '2');
      expect(
          (await SharedPreferences.getInstance())
              .getString('auth_refresh_token'),
          logout ? null : 'rb');
    });
  }

  test('an ordinary 401 cannot clear access-only credentials', () async {
    SharedPreferences.setMockInitialValues({'auth_token': 'old'});
    final client = ApiClient.forTesting(MockClient(
        (req) async => req.url.path == '/api/user/me' ? ok() : denied()));
    final auth = AuthController(api: AuthApi(client: client));
    await auth.load();
    await expectLater(client.getJson('music'), throwsA(isA<ApiException>()));
    expect(auth.token, 'old');
  });
  test('resetting a different email leaves the active account signed in',
      () async {
    final client = ApiClient.forTesting(
        MockClient((_) async => ok({'email': 'a@example.org'})));
    final auth = AuthController(api: AuthApi(client: client));
    await auth.load();
    await auth.clearSessionAfterPasswordReset(email: 'b@example.org');
    expect(auth.token, 'old');
    await auth.clearSessionAfterPasswordReset(email: 'A@example.org');
    expect(auth.token, isNull);
  });
  test('concurrent startup retries share one validation and renewal', () async {
    SharedPreferences.setMockInitialValues({
      'auth_token': 'old',
      'auth_refresh_token': 'r',
      'auth_expires_at_ms': 1
    });
    final calls = <String>[];
    final client = ApiClient.forTesting(MockClient((req) async {
      calls.add(req.url.path);
      if (req.url.path == '/api/auth/refresh') return http.Response('{}', 503);
      return denied();
    }));
    final auth = AuthController(api: AuthApi(client: client));
    await Future.wait([auth.load(), auth.load()]);
    expect(calls, ['/api/auth/refresh', '/api/user/me']);
    expect(auth.token, 'old');
  });
}
