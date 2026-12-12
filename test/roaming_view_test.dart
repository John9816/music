import 'dart:async';

import 'package:duck_music/core/api/auth_api.dart';
import 'package:duck_music/core/api/qishui_feed_api.dart';
import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/auth/legacy_auth_session.dart';
import 'package:duck_music/core/player/player_controller.dart';
import 'package:duck_music/core/player/roaming_controller.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/player/player_view.dart';
import 'package:duck_music/features/roaming/roaming_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(const {}));

  testWidgets('Android scene starts in place and opens the player once',
      (tester) async {
    final roaming = await _pumpRoaming(tester);
    await tester.tap(find.text('驾车'));
    await tester.pump();

    expect(find.byType(RoamingView), findsNothing);
    expect(find.byType(PlayerView), findsNothing);
    expect(roaming.requestedMode, 'drive');
    await tester.tap(find.text('驾车'));
    await tester.pump();
    expect(roaming.starts, 1);

    roaming.result.complete(true);
    await tester.pumpAndSettle();
    expect(find.byType(PlayerView), findsOneWidget);
    expect(find.byType(RoamingView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'failed Android scene stays on the page with its recovery message',
      (tester) async {
    final roaming = await _pumpRoaming(tester);
    await tester.tap(find.text('驾车'));
    await tester.pump();
    roaming.result.complete(false);
    await tester.pumpAndSettle();

    expect(find.byType(RoamingSection), findsOneWidget);
    expect(find.byType(RoamingView), findsNothing);
    expect(find.byType(PlayerView), findsNothing);
    expect(find.text('授权已过期，请在黑源账号里刷新授权'), findsOneWidget);
    expect(find.text('管理账号'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android all scenes waits for a choice and has a close action',
      (tester) async {
    final roaming = await _pumpRoaming(tester);
    await tester.tap(find.text('全部场景'));
    await tester.pumpAndSettle();
    expect(find.byType(RoamingView), findsOneWidget);
    expect(roaming.starts, 0);
    await tester.tap(find.byTooltip('关闭音乐漫游'));
    await tester.pumpAndSettle();
    expect(find.byType(RoamingView), findsNothing);
    expect(find.byType(RoamingSection), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('delayed scene does not open a player over another root route',
      (tester) async {
    final roaming = await _pumpRoaming(tester, nestedNavigator: true);
    final sceneContext = tester.element(find.byType(RoamingSection));
    await tester.tap(find.text('驾车'));
    await tester.pump();
    Navigator.of(sceneContext, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => const Scaffold(body: Text('用户打开的页面'))),
    );
    await tester.pumpAndSettle();
    roaming.result.complete(true);
    await tester.pumpAndSettle();

    expect(find.text('用户打开的页面'), findsOneWidget);
    expect(find.byType(PlayerView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('delayed scene does not duplicate a player opened from the dock',
      (tester) async {
    final roaming = await _pumpRoaming(tester, nestedNavigator: true);
    final sceneContext = tester.element(find.byType(RoamingSection));
    await tester.tap(find.text('驾车'));
    await tester.pump();
    Navigator.of(sceneContext, rootNavigator: true)
        .push(buildPlayerRoute(reducedMotion: true));
    await tester.pump();
    roaming.result.complete(true);
    await tester.pumpAndSettle();

    expect(find.byType(PlayerView, skipOffstage: false), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('delayed scene respects an inactive tab', (tester) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    final roaming = await _pumpRoaming(tester, active: active);
    await tester.tap(find.text('驾车'));
    await tester.pump();
    active.value = false;
    await tester.pump();
    roaming.result.complete(true);
    await tester.pumpAndSettle();

    expect(find.byType(PlayerView), findsNothing);
    expect(roaming.starts, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('successful scene picker recovery clears a previous start error',
      (tester) async {
    final roaming = await _pumpRoaming(tester);
    await tester.tap(find.text('驾车'));
    await tester.pump();
    roaming.result.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('授权已过期，请在黑源账号里刷新授权'), findsOneWidget);

    roaming.result = Completer<bool>();
    await tester.tap(find.text('全部场景'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(RoamingView), matching: find.text('为你推荐')));
    await tester.pump();
    roaming.result.complete(true);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(PlayerView))).pop();
    await tester.pumpAndSettle();

    expect(find.byType(RoamingSection), findsOneWidget);
    expect(find.text('授权已过期，请在黑源账号里刷新授权'), findsNothing);
    expect(find.text('管理账号'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final action in ['logout', 'account change']) {
    testWidgets('pending scene does not restore an error after $action',
        (tester) async {
      final auth = AuthController(
          api: _SessionApi(), legacySessionSource: _NoopLegacySession());
      expect(
          await tester.runAsync(() => auth.login('first-listener', 'password')),
          isTrue);
      final generation = auth.sessionGeneration;
      final settings = SettingsController();
      final player = PlayerController(settings: settings);
      final api = _PendingFeedApi();
      final roaming = RoamingController(player: player, auth: auth, api: api);
      addTearDown(() async {
        if (!api.pending.isCompleted) api.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        roaming.dispose();
        player.dispose();
        auth.dispose();
        settings.dispose();
        tester.view.resetDevicePixelRatio();
        tester.view.resetPhysicalSize();
      });
      await _pumpRoamingPage(tester,
          settings: settings, auth: auth, player: player, roaming: roaming);
      await tester.tap(find.text('驾车'));
      await tester.pump();
      expect(api.starts, 1);

      if (action == 'logout') {
        await tester.runAsync(auth.logout);
        expect(auth.isLoggedIn, isFalse);
      } else {
        expect(
            await tester
                .runAsync(() => auth.login('second-listener', 'password')),
            isTrue);
        expect(auth.isLoggedIn, isTrue);
      }
      expect(auth.sessionGeneration, generation + 1);
      await tester.pump();
      api.complete();
      await tester.pumpAndSettle();

      expect(roaming.active, isFalse);
      expect(roaming.error, isNull);
      expect(find.byType(PlayerView), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('暂时无法开始漫游，请重试'), findsNothing);
      expect(find.text('管理账号'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}

Future<_Roaming> _pumpRoaming(WidgetTester tester,
    {bool nestedNavigator = false, ValueNotifier<bool>? active}) async {
  final settings = SettingsController();
  final auth = _Auth();
  final player = PlayerController(settings: settings);
  final roaming = _Roaming(player: player, auth: auth);
  addTearDown(() async {
    if (!roaming.result.isCompleted) roaming.result.complete(false);
    await tester.pumpWidget(const SizedBox.shrink());
    roaming.dispose();
    player.dispose();
    auth.dispose();
    settings.dispose();
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });
  await _pumpRoamingPage(tester,
      settings: settings,
      auth: auth,
      player: player,
      roaming: roaming,
      nestedNavigator: nestedNavigator,
      active: active);
  return roaming;
}

Future<void> _pumpRoamingPage(WidgetTester tester,
    {required SettingsController settings,
    required AuthController auth,
    required PlayerController player,
    required RoamingController roaming,
    bool nestedNavigator = false,
    ValueNotifier<bool>? active}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<SettingsController>.value(value: settings),
      ChangeNotifierProvider<AuthController>.value(value: auth),
      ChangeNotifierProvider<PlayerController>.value(value: player),
      ChangeNotifierProvider<RoamingController>.value(value: roaming),
    ],
    child: MaterialApp(
      theme:
          AppTheme.byId('dark').data.copyWith(platform: TargetPlatform.android),
      home: Builder(builder: (context) {
        Widget content = const Scaffold(body: RoamingSection());
        if (active != null) {
          content = ValueListenableBuilder<bool>(
              valueListenable: active,
              child: content,
              builder: (_, enabled, child) =>
                  TickerMode(enabled: enabled, child: child!));
        }
        if (nestedNavigator) {
          final page = content;
          return Navigator(
              onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => page));
        }
        return content;
      }),
    ),
  ));
  await tester.pumpAndSettle();
}

class _SessionApi extends AuthApi {
  @override
  Future<Map<String, dynamic>> login(String account, String password) async => {
        'accessToken': 'access-$account',
        'refreshToken': 'refresh-$account',
        'expiresInSeconds': 3600,
        'username': account,
        'email': '$account@example.invalid',
        'avatarUrl': 'https://example.invalid/avatar.png',
      };

  @override
  Future<void> logout(String refreshToken, {String? accessToken}) async {}
}

class _NoopLegacySession implements LegacyAuthSessionSource {
  @override
  Future<LegacyAuthSession?> read() async => null;

  @override
  Future<void> clear() async {}
}

class _PendingFeedApi extends QishuiFeedApi {
  final pending = Completer<RoamingPage>();
  int starts = 0;

  @override
  Future<List<RoamingMode>> modes() async => const [
        RoamingMode(id: 'drive', name: '驾车'),
        RoamingMode(id: 'workout', name: '健身'),
      ];

  @override
  Future<RoamingPage> start({String? modeId}) {
    starts++;
    return pending.future;
  }

  void complete() => pending.complete(RoamingPage.fromJson({
        'sessionId': 'stale-session',
        'nextSequence': 1,
        'hasMore': false,
        'list': [
          {'id': 'stale-song', 'name': 'stale-song', 'source': 'qishui'}
        ],
      }));

  @override
  Future<void> close(String sessionId) async {}
}

class _Auth extends AuthController {
  @override
  bool get isLoggedIn => true;
}

class _Roaming extends RoamingController {
  _Roaming({required super.player, required super.auth});
  var result = Completer<bool>();
  int starts = 0;
  String? requestedMode;
  bool _pending = false;
  bool _active = false;
  String? _failure;

  @override
  List<RoamingMode> get modes => const [
        RoamingMode(id: 'drive', name: '驾车'),
        RoamingMode(id: 'workout', name: '健身'),
      ];
  @override
  bool get loading => _pending;
  @override
  bool get active => _active;
  @override
  String? get error => _failure;
  @override
  Future<void> loadModes() async {}
  @override
  Future<bool> start({String? modeId}) async {
    starts++;
    requestedMode = modeId;
    _pending = true;
    _failure = null;
    notifyListeners();
    final started = await result.future;
    _pending = false;
    _active = started;
    if (!started) _failure = '授权已过期，请在黑源账号里刷新授权';
    notifyListeners();
    return started;
  }
}
