import 'package:duck_music/core/services/app_update_service.dart';
import 'package:duck_music/core/services/auto_update_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _release = UpdateRelease(
  version: '1.2.0',
  releasePageUrl: 'https://example.com/releases/1.2.0',
  assetUrl: 'https://example.com/app.apk',
  notes: '修复若干问题',
);

class _UncachedUpdateService extends AppUpdateService {
  @override
  Future<String?> cachedApk(String url, String version) async => null;
}

class _MemoryStore implements AutoUpdateDismissalStore {
  ({String version, DateTime at})? value;

  @override
  Future<({String version, DateTime at})?> read() async => value;

  @override
  Future<void> save(String version, DateTime at) async {
    value = (version: version, at: at);
  }
}

AutoUpdateChecker _checker({
  required Future<UpdateCheckResult> Function() checkLatest,
  _MemoryStore? store,
  DateTime? now,
  bool android = true,
}) {
  return AutoUpdateChecker(
    service: _UncachedUpdateService(),
    isWifi: () async => false,
    checkLatest: checkLatest,
    store: store ?? _MemoryStore(),
    clock: () => now ?? DateTime(2026, 12, 23, 12),
    isAndroid: () => android,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('shouldShowAutoUpdatePrompt', () {
    final now = DateTime(2026, 12, 23, 12);

    test('有新版且未点过稍后时弹', () {
      expect(
        shouldShowAutoUpdatePrompt(
          result: const UpdateCheckResult.available(_release),
          dismissedVersion: null,
          dismissedAt: null,
          now: now,
        ),
        isTrue,
      );
    });

    test('同一版本 24 小时内点过稍后不弹', () {
      expect(
        shouldShowAutoUpdatePrompt(
          result: const UpdateCheckResult.available(_release),
          dismissedVersion: '1.2.0',
          dismissedAt: now.subtract(const Duration(hours: 23)),
          now: now,
        ),
        isFalse,
      );
    });

    test('同一版本超过 24 小时恢复弹', () {
      expect(
        shouldShowAutoUpdatePrompt(
          result: const UpdateCheckResult.available(_release),
          dismissedVersion: '1.2.0',
          dismissedAt: now.subtract(const Duration(hours: 25)),
          now: now,
        ),
        isTrue,
      );
    });

    test('更新的版本不受旧版本稍后记录影响', () {
      expect(
        shouldShowAutoUpdatePrompt(
          result: const UpdateCheckResult.available(_release),
          dismissedVersion: '1.1.0',
          dismissedAt: now.subtract(const Duration(hours: 1)),
          now: now,
        ),
        isTrue,
      );
    });

    test('无新版不弹', () {
      expect(
        shouldShowAutoUpdatePrompt(
          result: const UpdateCheckResult.upToDate(_release),
          dismissedVersion: null,
          dismissedAt: null,
          now: now,
        ),
        isFalse,
      );
    });

    test('检查失败不弹', () {
      expect(
        shouldShowAutoUpdatePrompt(
          result: const UpdateCheckResult.failed('无法连接更新服务'),
          dismissedVersion: null,
          dismissedAt: null,
          now: now,
        ),
        isFalse,
      );
    });
  });

  group('AutoUpdateChecker.releaseToPrompt', () {
    test('有新版返回 release', () async {
      final checker = _checker(
        checkLatest: () async => const UpdateCheckResult.available(_release),
      );
      expect((await checker.releaseToPrompt())?.version, '1.2.0');
    });

    test('24 小时内同版本已稍后返回 null', () async {
      final store = _MemoryStore()
        ..value = (
          version: '1.2.0',
          at: DateTime(2026, 12, 23, 11),
        );
      final checker = _checker(
        checkLatest: () async => const UpdateCheckResult.available(_release),
        store: store,
      );
      expect(await checker.releaseToPrompt(), isNull);
    });

    test('检查抛异常静默返回 null', () async {
      final checker = _checker(
        checkLatest: () async => throw StateError('boom'),
      );
      expect(await checker.releaseToPrompt(), isNull);
    });

    test('非 Android 不检查', () async {
      var called = false;
      final checker = _checker(
        checkLatest: () async {
          called = true;
          return const UpdateCheckResult.available(_release);
        },
        android: false,
      );
      expect(await checker.releaseToPrompt(), isNull);
      expect(called, isFalse);
    });

    test('dismiss 记录版本与时间', () async {
      final store = _MemoryStore();
      final checker = _checker(
        checkLatest: () async => const UpdateCheckResult.available(_release),
        store: store,
      );
      await checker.dismiss('1.2.0');
      expect(store.value?.version, '1.2.0');
      expect(store.value?.at, DateTime(2026, 12, 23, 12));
    });
  });

  test('SharedPreferences 存储可读写稍后记录', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SharedPreferencesAutoUpdateDismissalStore();
    expect(await store.read(), isNull);
    final at = DateTime(2026, 12, 23, 12, 30);
    await store.save('1.2.0', at);
    final read = await store.read();
    expect(read?.version, '1.2.0');
    expect(read?.at, at);
  });

  group('maybeShowAutoUpdatePrompt', () {
    setUp(resetAutoUpdatePromptGuard);

    Future<void> pumpHost(
      WidgetTester tester,
      AutoUpdateChecker checker,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => maybeShowAutoUpdatePrompt(
                  context,
                  checker: checker,
                  delay: Duration.zero,
                ),
                child: const Text('host'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('host'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('有新版弹对话框，稍后再说记录冷却', (tester) async {
      final store = _MemoryStore();
      await pumpHost(
        tester,
        _checker(
          checkLatest: () async => const UpdateCheckResult.available(_release),
          store: store,
        ),
      );
      expect(find.text('发现新版本 1.2.0'), findsOneWidget);
      expect(find.text('修复若干问题'), findsOneWidget);
      await tester.tap(find.text('稍后再说'));
      await tester.pumpAndSettle();
      expect(find.text('发现新版本 1.2.0'), findsNothing);
      expect(store.value?.version, '1.2.0');
    });

    testWidgets('无新版不弹', (tester) async {
      await pumpHost(
        tester,
        _checker(
          checkLatest: () async => const UpdateCheckResult.upToDate(_release),
        ),
      );
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('检查失败静默不弹', (tester) async {
      await pumpHost(
        tester,
        _checker(
          checkLatest: () async => const UpdateCheckResult.failed('无法连接更新服务'),
        ),
      );
      expect(find.byType(AlertDialog), findsNothing);
    });
  });
}
