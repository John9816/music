import 'dart:async';
import 'dart:convert';

import 'package:duck_music/core/api/api_client.dart';
import 'package:duck_music/core/api/notification_api.dart';
import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/features/settings/notifications_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

class _Auth extends AuthController {
  String? account = 'A';
  @override
  String? get token => account;

  void switchTo(String? next) {
    account = next;
    notifyListeners();
  }
}

http.Response _ok(Object? data) => http.Response.bytes(
    utf8.encode(jsonEncode({'code': 0, 'data': data})), 200);

http.Response _page(String title, {int page = 0, int total = 1}) => _ok({
      'page': page,
      'size': 1,
      'total': total,
      'items': [
        {'id': page + 1, 'read': false, 'title': title}
      ],
    });

Future<_Auth> _show(WidgetTester tester, MockClient client) async {
  final previous = ApiClient.instance.onUnauthorized;
  final auth = _Auth();
  addTearDown(() {
    ApiClient.instance.onUnauthorized = previous;
    auth.dispose();
  });
  final api = NotificationApi(client: ApiClient.forTesting(client));
  await tester.pumpWidget(ChangeNotifierProvider<AuthController>.value(
      value: auth, child: MaterialApp(home: NotificationsView(api: api))));
  await tester.pump();
  return auth;
}

void main() {
  testWidgets('未读分段只请求未读通知，切回全部恢复列表', (tester) async {
    await _show(tester, MockClient((req) async {
      final filtered = req.url.queryParameters['unreadOnly'] == 'true';
      return _ok({
        'page': 0,
        'size': 20,
        'total': filtered ? 1 : 2,
        'items': [
          {'id': 1, 'title': '新消息', 'read': false},
          if (!filtered) {'id': 2, 'title': '已有消息', 'read': true}
        ]
      });
    }));
    await tester.pumpAndSettle();
    await tester.tap(find.text('未读 (1)'));
    await tester.pumpAndSettle();
    expect(find.text('已有消息'), findsNothing);
    expect(find.text('新消息'), findsOneWidget);
    await tester.tap(find.text('全部 (2)'));
    await tester.pumpAndSettle();
    expect(find.text('已有消息'), findsOneWidget);
  });
  testWidgets('已读长通知可反复查看，正文滚动时保留关闭按钮，换号隐藏原文', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(364, 792);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final body = List.filled(100, '长消息正文').join('\n');
    final auth = await _show(tester, MockClient((request) async {
      expect(request.method, 'GET');
      if (request.headers['Authorization'] == 'Bearer B') {
        return _page('B only');
      }
      return _ok({
        'page': 0,
        'size': 20,
        'total': 1,
        'items': [
          {
            'id': 1,
            'title': '消息详情',
            'content': body,
            'type': 'urgent',
            'read': true,
            'createdAt': '2026-11-14T10:23:00'
          }
        ]
      });
    }));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('消息详情'));
      await tester.pumpAndSettle();
      expect(find.text('紧急 · 2026.11.14 10:23'), findsOneWidget);
      expect(find.text(body), findsOneWidget);
      final close = find.text('知道了');
      final pos = tester.getCenter(close);
      final before = tester.getTopLeft(find.text(body));
      await tester.drag(find.byKey(const ValueKey('notification-content')),
          const Offset(0, -160));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text(body)).dy, lessThan(before.dy));
      expect(tester.getCenter(close), pos);
      if (i == 0) {
        await tester.tap(close);
        await tester.pumpAndSettle();
      }
    }
    auth.switchTo('B');
    await tester.pumpAndSettle();
    expect(find.text(body), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('B only'), findsOneWidget);
  });

  test('未读总数来自独立接口，拒绝缺失数据和跨账户写入', () async {
    final requests = <http.Request>[];
    final client = ApiClient.forTesting(MockClient((request) async {
      requests.add(request);
      return _ok(requests.length == 1 ? {'count': 123} : {});
    }));
    final api = NotificationApi(client: client);
    expect(await api.getUnreadCount('A'), 123);
    expect(requests.single.url.path,
        endsWith('/api/user/notifications/unread-count'));
    expect(requests.single.headers['Authorization'], 'Bearer A');
    await expectLater(api.getUnreadCount('A'), throwsA(isA<ApiException>()));
    await expectLater(api.getPage('A'), throwsA(isA<ApiException>()));
    client.bearerToken = 'B';
    await expectLater(api.markAllRead('A'), throwsA(isA<ApiException>()));
    expect(requests, hasLength(3));
  });

  testWidgets('翻页失败保留列表，可重试，已读操作成功后才更新', (tester) async {
    final calls = <String>[];
    var pages = 0;
    var writes = 0;
    await _show(tester, MockClient((request) async {
      final page = request.url.queryParameters['page'];
      calls.add(
          '${request.method} ${request.url.path.split('/notifications').last} ${page ?? '-'}');
      if (request.url.path.endsWith('/unread-count')) return _ok({'count': 2});
      if (page == '0') return _page('first', total: 2);
      if (page == '1' && ++pages > 1) return _page('second', page: 1, total: 2);
      if (request.method == 'POST' && ++writes > 1) {
        return _ok(writes == 2 ? null : {'updated': 1});
      }
      return http.Response('{"code":1,"message":"failed"}', 200);
    }));
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('加载更多'));
    expect(find.text('failed'), findsOneWidget);
    expect(find.text('first'), findsOneWidget);
    await tap(find.text('加载更多'));
    expect(find.text('second'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
    await tap(find.text('first'));
    expect(find.byKey(const ValueKey('notification-detail')), findsOneWidget);
    await tap(find.text('知道了'));
    expect(find.byIcon(Icons.circle), findsNWidgets(2));
    await tap(find.text('first'));
    expect(find.byKey(const ValueKey('notification-detail')), findsOneWidget);
    await tap(find.text('知道了'));
    expect(find.byIcon(Icons.circle), findsOneWidget);
    await tap(find.byIcon(Icons.done_all_rounded));
    expect(find.byIcon(Icons.circle), findsNothing);
    expect(calls, [
      'GET  0',
      'GET /unread-count -',
      'GET  1',
      'GET  1',
      'POST /1/read -',
      'POST /1/read -',
      'POST /read-all -'
    ]);
  });

  testWidgets('切换账户丢弃旧响应，退出清空列表', (tester) async {
    final pending = Completer<http.Response>();
    final auth = await _show(tester, MockClient((request) async {
      if (request.headers['Authorization'] == 'Bearer A') return pending.future;
      return _page('B only');
    }));
    auth.switchTo('B');
    await tester.pumpAndSettle();
    pending.complete(_page('A only'));
    await tester.pumpAndSettle();
    expect(find.text('B only'), findsOneWidget);
    expect(find.text('A only'), findsNothing);
    auth.switchTo(null);
    await tester.pumpAndSettle();
    expect(find.text('B only'), findsNothing);
    expect(find.text('请先登录后查看通知'), findsOneWidget);
  });
}
