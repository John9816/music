import 'dart:async';

import 'package:duck_music/core/api/music_social_api.dart';
import 'package:duck_music/core/api/user_api.dart';
import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/profile/profile_summary_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(const {}));

  testWidgets('summary renders unique history songs and real listening time',
      (tester) async {
    final harness = await _pump(tester);
    harness.history.requests.single
        .complete([_song('one'), _song('one'), _song('two')]);
    harness.social.requests.single.complete(_time(4860));
    await tester.pumpAndSettle();
    expect(find.text('2 首', findRichText: true), findsOneWidget);
    expect(find.text('1 小时 21 分', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'summary failure retains independent success and deduplicates retry',
      (tester) async {
    final harness = await _pump(tester);
    harness.history.requests.single.completeError(StateError('offline'));
    harness.social.requests.single.complete(_time(4860));
    await tester.pumpAndSettle();
    expect(find.text('— 首', findRichText: true), findsOneWidget);
    expect(find.text('0 首', findRichText: true), findsNothing);
    expect(find.text('1 小时 21 分', findRichText: true), findsOneWidget);
    final retry = find.text('获取失败，点击重试');
    await tester.tap(retry);
    await tester.tap(retry);
    await tester.pump();
    expect(harness.history.requests, hasLength(2));
    expect(harness.social.requests, hasLength(2));
    harness.history.requests.last.complete([_song('recovered')]);
    harness.social.requests.last.complete(_time(60));
    await tester.pumpAndSettle();
    expect(find.text('1 首', findRichText: true), findsOneWidget);
    expect(find.text('获取失败，点击重试'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('summary ignores old data after a same-token new session',
      (tester) async {
    final harness = await _pump(tester);
    harness.auth.newSession();
    await tester.pumpAndSettle();
    harness.history.requests.last.complete([_song('current')]);
    harness.social.requests.last.complete(_time(60));
    await tester.pumpAndSettle();
    harness.history.requests.first
        .complete(List.generate(9, (i) => _song('$i')));
    harness.social.requests.first.complete(_time(4860));
    await tester.pumpAndSettle();
    expect(find.text('1 首', findRichText: true), findsOneWidget);
    expect(find.text('9 首', findRichText: true), findsNothing);
    expect(find.text('0 小时 1 分', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Map<String, dynamic> _song(String id) => {'source': 'netease', 'songId': id};
MyListenTime _time(int seconds) => MyListenTime(
    totalSec: seconds,
    weekSec: 0,
    monthSec: 0,
    weekRank: 0,
    monthRank: 0,
    weekParticipants: 0,
    monthParticipants: 0);

Future<({_SummaryAuth auth, _History history, _Social social})> _pump(
    WidgetTester tester) async {
  final auth = _SummaryAuth();
  final history = _History();
  final social = _Social();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    auth.dispose();
  });
  await tester.pumpWidget(ChangeNotifierProvider<AuthController>.value(
    value: auth,
    child: MaterialApp(
        theme: AppTheme.byId('dark').data,
        home: Scaffold(
            body: ProfileSummaryCard(
                onTap: () {}, userApi: history, socialApi: social))),
  ));
  await tester.pumpAndSettle();
  return (auth: auth, history: history, social: social);
}

class _SummaryAuth extends AuthController {
  int _session = 1;
  @override
  String get token => 'same-token';
  @override
  bool get isLoggedIn => true;
  @override
  int get sessionGeneration => _session;
  void newSession() {
    _session++;
    notifyListeners();
  }
}

class _History extends UserApi {
  final requests = <Completer<List<Map<String, dynamic>>>>[];
  @override
  Future<List<Map<String, dynamic>>> getHistory(String token) {
    final request = Completer<List<Map<String, dynamic>>>();
    requests.add(request);
    return request.future;
  }
}

class _Social extends MusicSocialApi {
  final requests = <Completer<MyListenTime>>[];
  @override
  Future<MyListenTime> getMyListenTime(String token) {
    final request = Completer<MyListenTime>();
    requests.add(request);
    return request.future;
  }
}
