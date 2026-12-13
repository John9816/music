import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/services/sleep_timer.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/profile/login_view.dart';
import 'package:duck_music/features/profile/profile_view.dart';
import 'package:duck_music/features/settings/settings_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('appearance route saves preferences without changing playback',
      (tester) async {
    final settings = await _pump(tester, const SettingsView());
    await tester.tap(find.text('外观与显示'));
    await tester.pumpAndSettle();
    expect(find.text('常规'), findsOneWidget);
    await tester.tap(find.text('深浅模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('浅色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('减弱动态效果'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('动态流体背景'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('动态歌曲封面'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('液态玻璃导航'));
    await tester.tap(find.text('液态玻璃导航'));
    await tester.pumpAndSettle();
    final restored = SettingsController();
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.themeModeId, 'light');
    expect(restored.reduceMotion, isTrue);
    expect(restored.fluidBackground, isFalse);
    expect(restored.animatedArtwork, isFalse);
    expect(restored.liquidNavigation, isFalse);
    expect(restored.autoMix, settings.autoMix);
    expect(restored.source, 'netease');
    expect(tester.takeException(), isNull);
  });

  testWidgets('playback route keeps supported switches and source quality',
      (tester) async {
    final settings = await _pump(tester, const SettingsView());
    await settings.setQualityForSource('qq', 'exhigh');
    await tester.tap(find.text('播放设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('智能衔接').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('跳过无法播放的歌曲'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('播放音质'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('无损 SQ'));
    await tester.pumpAndSettle();
    final restored = SettingsController();
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.autoMix, isTrue);
    expect(restored.autoSkipUnplayable, isFalse);
    expect(restored.qualityForSource('netease'), 'lossless');
    expect(restored.qualityForSource('qq'), settings.qualityForSource('qq'));
    expect(restored.reduceMotion, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile report requests login and does not invent statistics',
      (tester) async {
    await _pump(tester, const ProfileView(embedded: true));
    expect(find.text('查看听歌数据报告'), findsOneWidget);
    expect(find.textContaining('累计收听'), findsNothing);
    await tester.tap(find.text('查看听歌数据报告'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile opens appearance directly from settings group',
      (tester) async {
    await _pump(tester, const ProfileView(embedded: true));
    await tester.scrollUntilVisible(find.text('外观与显示'), 240);
    await tester.tap(find.text('外观与显示'));
    await tester.pumpAndSettle();
    expect(find.text('实验性功能'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'profile settings remain reachable with large text on small phone',
      (tester) async {
    await _pump(tester, const ProfileView(embedded: true),
        size: const Size(320, 700), scale: 2);
    await tester.scrollUntilVisible(find.text('外观与显示'), 220);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('外观与显示'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('音乐节奏响应'), 180);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

Future<SettingsController> _pump(WidgetTester tester, Widget home,
    {Size size = const Size(390, 844), double scale = 1}) async {
  SharedPreferences.setMockInitialValues(const {});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  final settings = SettingsController();
  final auth = AuthController();
  final sleepTimer = SleepTimer();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    settings.dispose();
    auth.dispose();
    sleepTimer.dispose();
    tester.view.resetDevicePixelRatio();
    tester.view.resetPhysicalSize();
  });
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<SettingsController>.value(value: settings),
      ChangeNotifierProvider<AuthController>.value(value: auth),
      ChangeNotifierProvider<SleepTimer>.value(value: sleepTimer),
    ],
    child: MaterialApp(
      theme:
          AppTheme.byId('dark').data.copyWith(platform: TargetPlatform.android),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: home,
    ),
  ));
  await tester.pumpAndSettle();
  return settings;
}
