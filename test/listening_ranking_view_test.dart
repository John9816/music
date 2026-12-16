import 'dart:async';
import 'dart:convert';

import 'package:duck_music/core/api/api_client.dart';
import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/settings/listening_ranking_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

final _rankings = <({String period, Completer<http.Response> response})>[];
final _personal =
    <({String? authorization, Completer<http.Response> response})>[];

void main() {
  setUpAll(() {
    http.runWithClient(
      () => ApiClient.instance,
      () => MockClient((request) {
        final response = Completer<http.Response>();
        if (request.url.path == '/api/public/music/listening/ranking') {
          expectSync(request.url.queryParameters['limit'], '50');
          _rankings.add((
            period: request.url.queryParameters['period']!,
            response: response,
          ));
        } else {
          expectSync(request.url.path, '/api/user/music/listening/me');
          _personal.add((
            authorization: request.headers['Authorization'],
            response: response,
          ));
        }
        return response.future;
      }),
    );
  });

  setUp(() {
    _rankings.clear();
    _personal.clear();
    ApiClient.instance.bearerToken = null;
    ApiClient.instance.onUnauthorized = null;
  });

  testWidgets('logged in pending personal data shows loading, not login',
      (tester) async {
    await _pumpPage(tester);
    expect(find.text('正在获取我的听歌数据'), findsOneWidget);
    expect(find.text('登录后可查看我的听歌时长与排名'), findsNothing);
    expect(find.text('0 分钟'), findsNothing);
    await _finishRequests(tester);
  });

  testWidgets(
      'personal failure preserves the public ranking and retries to zero',
      (tester) async {
    await _pumpPage(tester);
    _rankings.single.response.complete(_ranking('本周听众'));
    _personal.single.response.complete(_failure('个人服务不可用'));
    await _frames(tester);

    expect(find.text('本周听众'), findsOneWidget);
    expect(find.text('暂时无法获取我的听歌数据'), findsOneWidget);
    expect(find.text('0 分钟'), findsNothing);
    expect(find.text('未上榜'), findsNothing);
    expect(find.text('登录后可查看我的听歌时长与排名'), findsNothing);
    final retry = find.widgetWithText(FilledButton, '重试');
    await tester.tap(retry);
    await tester.tap(retry);
    await _frames(tester);
    expect(_personal, hasLength(2));
    expect(_personal.last.authorization, 'Bearer first-account');
    _personal.last.response.complete(_time(0));
    if (_rankings.length > 1) {
      _rankings.last.response.complete(_ranking('本周听众'));
    }
    await _frames(tester);

    expect(find.text('0 分钟'), findsNWidgets(3));
    expect(find.text('未上榜'), findsNWidgets(2));
    expect(find.text('暂时无法获取我的听歌数据'), findsNothing);
    expect(find.text('本周听众'), findsOneWidget);
  });

  for (final succeeds in [false, true]) {
    testWidgets(
        'personal completion is visible while public ranking is pending; success=$succeeds',
        (tester) async {
      await _pumpPage(tester);
      _personal.single.response
          .complete(succeeds ? _time(4860) : _failure('个人服务不可用'));
      await _frames(tester);

      expect(
        find.text(succeeds ? '1 小时 21 分' : '暂时无法获取我的听歌数据'),
        findsOneWidget,
      );
      expect(find.text('登录后可查看我的听歌时长与排名'), findsNothing);
      await _finishRequests(tester);
    });
  }

  testWidgets(
      'public failure leaves successful personal data visible and can retry',
      (tester) async {
    await _pumpPage(tester);
    _personal.single.response.complete(_time(4860));
    _rankings.single.response.complete(_failure('排行榜服务不可用'));
    await _frames(tester);

    expect(find.text('1 小时 21 分'), findsOneWidget);
    expect(find.text('排行榜服务不可用'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '重试'));
    await _frames(tester);
    _rankings.last.response.complete(_ranking('恢复的听众'));
    if (_personal.length > 1) _personal.last.response.complete(_time(4860));
    await _frames(tester);
    expect(find.text('恢复的听众'), findsOneWidget);
    expect(find.text('排行榜服务不可用'), findsNothing);
    expect(find.text('1 小时 21 分'), findsOneWidget);
  });

  testWidgets(
      'a failed personal refresh clears previously successful statistics',
      (tester) async {
    await _pumpPage(tester);
    _rankings.single.response.complete(_ranking('本周听众'));
    _personal.single.response.complete(_time(4860));
    await _frames(tester);
    expect(find.text('1 小时 21 分'), findsOneWidget);

    await tester.tap(find.byTooltip('刷新'));
    await _frames(tester);
    _rankings.last.response.complete(_ranking('本周听众'));
    _personal.last.response.complete(_failure('个人服务不可用'));
    await _frames(tester);
    expect(find.text('暂时无法获取我的听歌数据'), findsOneWidget);
    expect(find.text('1 小时 21 分'), findsNothing);
    expect(find.text('0 分钟'), findsNothing);
  });

  testWidgets('login on an open anonymous page fetches personal data',
      (tester) async {
    final auth = await _pumpPage(tester, loggedIn: false);
    _rankings.single.response.complete(_ranking('公开听众'));
    await _frames(tester);
    expect(_personal, isEmpty);
    expect(find.text('登录后可查看我的听歌时长与排名'), findsOneWidget);

    auth.changeSession('first-account');
    await _frames(tester);
    expect(_personal, hasLength(1));
    expect(_personal.single.authorization, 'Bearer first-account');
    _personal.single.response.complete(_time(4860));
    if (_rankings.length > 1) {
      _rankings.last.response.complete(_ranking('公开听众'));
    }
    await _frames(tester);
    expect(find.text('1 小时 21 分'), findsOneWidget);
    expect(find.text('登录后可查看我的听歌时长与排名'), findsNothing);
  });

  for (final oldFails in [false, true]) {
    testWidgets('logout ignores pending personal completion; failure=$oldFails',
        (tester) async {
      final auth = await _pumpPage(tester);
      final oldPersonal = _personal.single;
      final oldRanking = _rankings.single;
      auth.changeSession(null);
      await _frames(tester);
      oldPersonal.response.complete(oldFails ? _failure('旧账号错误') : _time(4860));
      oldRanking.response.complete(_ranking('公开听众'));
      if (_rankings.length > 1) {
        _rankings.last.response.complete(_ranking('公开听众'));
      }
      await _frames(tester);
      expect(find.text('登录后可查看我的听歌时长与排名'), findsOneWidget);
      expect(find.text('1 小时 21 分'), findsNothing);
      expect(find.text('暂时无法获取我的听歌数据'), findsNothing);
      expect(_personal, hasLength(1));

      auth.changeSession('first-account');
      await _frames(tester);
      expect(find.text('正在获取我的听歌数据'), findsOneWidget);
      expect(find.text('1 小时 21 分'), findsNothing);
      expect(find.text('0 分钟'), findsNothing);
      await _finishRequests(tester);
    });

    for (final change in ['account', 'same-token session', 'token rotation']) {
      testWidgets(
          '$change discards old completion after current data; failure=$oldFails',
          (tester) async {
        final auth = await _pumpPage(tester);
        final oldPersonal = _personal.single;
        final oldRanking = _rankings.single;
        if (change == 'token rotation') {
          auth.rotateToken('refreshed-token');
        } else {
          auth.changeSession(
              change == 'account' ? 'second-account' : 'first-account');
        }
        await _frames(tester);
        expect(_personal, hasLength(2));
        expect(_personal.last.authorization, 'Bearer ${auth.token}');
        _personal.last.response.complete(_time(120));
        _rankings.last.response.complete(_ranking('当前听众'));
        await _frames(tester);
        expect(find.text('2 分钟'), findsOneWidget);

        oldPersonal.response
            .complete(oldFails ? _failure('旧账号错误') : _time(4860));
        oldRanking.response.complete(_ranking('旧请求听众'));
        await _frames(tester);
        expect(find.text('2 分钟'), findsOneWidget);
        expect(find.text('当前听众'), findsOneWidget);
        expect(find.text('1 小时 21 分'), findsNothing);
        expect(find.text('旧请求听众'), findsNothing);
        expect(find.text('暂时无法获取我的听歌数据'), findsNothing);
      });
    }

    testWidgets(
        'older refresh cannot overwrite newer data or error; failure=$oldFails',
        (tester) async {
      await _pumpPage(tester);
      final oldPersonal = _personal.single;
      final oldRanking = _rankings.single;
      await tester.tap(find.byTooltip('刷新'));
      await _frames(tester);
      _personal.last.response.complete(_time(120));
      _rankings.last.response.complete(_ranking('当前听众'));
      await _frames(tester);
      oldPersonal.response.complete(oldFails ? _failure('旧请求错误') : _time(4860));
      oldRanking.response
          .complete(oldFails ? _failure('旧榜单错误') : _ranking('旧请求听众'));
      await _frames(tester);

      expect(find.text('2 分钟'), findsOneWidget);
      expect(find.text('当前听众'), findsOneWidget);
      expect(find.text('1 小时 21 分'), findsNothing);
      expect(find.text('旧请求听众'), findsNothing);
      expect(find.text('旧榜单错误'), findsNothing);
      expect(find.widgetWithText(FilledButton, '重试'), findsNothing);
    });

    testWidgets(
        'completion after leaving the page is ignored; failure=$oldFails',
        (tester) async {
      await _pumpPage(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      _personal.single.response
          .complete(oldFails ? _failure('个人错误') : _time(4860));
      _rankings.single.response
          .complete(oldFails ? _failure('榜单错误') : _ranking('公开听众'));
      await _frames(tester);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a new session clears already rendered personal statistics',
      (tester) async {
    final auth = await _pumpPage(tester);
    _personal.single.response.complete(_time(4860));
    _rankings.single.response.complete(_ranking('公开听众'));
    await _frames(tester);
    auth.changeSession('first-account');
    await _frames(tester);
    expect(find.text('1 小时 21 分'), findsNothing);
    expect(find.text('正在获取我的听歌数据'), findsOneWidget);
    expect(find.text('0 分钟'), findsNothing);
    await _finishRequests(tester);
  });

  testWidgets('late week ranking cannot overwrite the selected month',
      (tester) async {
    await _pumpPage(tester);
    final week = _rankings.single;
    final oldPersonal = _personal.single;
    await tester.tap(find.text('本月').last);
    await _frames(tester);
    expect(_rankings.last.period, 'month');
    _rankings.last.response.complete(_ranking('月榜听众', period: 'month'));
    _personal.last.response.complete(_time(120));
    await _frames(tester);
    week.response.complete(_ranking('周榜听众'));
    oldPersonal.response.complete(_time(4860));
    await _frames(tester);

    expect(find.text('月榜听众'), findsOneWidget);
    expect(find.text('周榜听众'), findsNothing);
    expect(find.text('2 分钟'), findsOneWidget);
  });
}

Future<_RankingAuth> _pumpPage(WidgetTester tester,
    {bool loggedIn = true}) async {
  final auth = _RankingAuth(loggedIn ? 'first-account' : null);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(() async {
    await _finishRequests(tester);
    auth.dispose();
    ApiClient.instance.onUnauthorized = null;
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
    expect(tester.takeException(), isNull);
  });
  await tester.pumpWidget(ChangeNotifierProvider<AuthController>.value(
    value: auth,
    child: MaterialApp(
      theme:
          AppTheme.byId('dark').data.copyWith(platform: TargetPlatform.android),
      home: const ListeningRankingView(),
    ),
  ));
  await _frames(tester);
  return auth;
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

// Finish controlled HTTP futures before Flutter checks for pending timers.
Future<void> _finishRequests(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  for (final request in _rankings) {
    if (!request.response.isCompleted) {
      request.response.complete(_ranking('结束', period: request.period));
    }
  }
  for (final request in _personal) {
    if (!request.response.isCompleted) request.response.complete(_time(0));
  }
  await _frames(tester);
}

http.Response _response(Map<String, dynamic> data) => http.Response(
      jsonEncode({'code': 0, 'data': data}),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

http.Response _ranking(String listener, {String period = 'week'}) => _response({
      'period': period,
      'from': '2026-12-14',
      'to': '2026-12-20',
      'source': 'playback',
      'participants': 1,
      'items': [
        {
          'rank': 1,
          'userId': 42,
          'username': listener,
          'avatarUrl': null,
          'seconds': 600,
        },
      ],
    });

http.Response _time(int totalSec) => _response({
      'totalSec': totalSec,
      'weekSec': 0,
      'monthSec': 0,
      'weekRank': 0,
      'monthRank': 0,
      'weekParticipants': 1,
      'monthParticipants': 1,
      'weekSource': 'playback',
      'monthSource': 'playback',
    });

http.Response _failure(String message) => http.Response(
      jsonEncode({'code': 503, 'message': message}),
      503,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

class _RankingAuth extends AuthController {
  _RankingAuth(this._currentToken);
  String? _currentToken;
  int _generation = 1;

  @override
  String? get token => _currentToken;
  @override
  bool get isLoggedIn => token != null;
  @override
  int get sessionGeneration => _generation;

  void changeSession(String? token) {
    _currentToken = token;
    _generation++;
    notifyListeners();
  }

  void rotateToken(String token) {
    _currentToken = token;
    notifyListeners();
  }
}
