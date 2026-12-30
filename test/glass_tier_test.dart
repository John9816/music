import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/glass_tier.dart';
import 'package:duck_music/widgets/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('resolveGlassTier', () {
    GlassTier resolve({
      bool liquid = true,
      String quality = 'auto',
      bool highContrast = false,
      bool accessible = false,
      GlassTier performance = GlassTier.full,
    }) =>
        resolveGlassTier(
          liquidEnabled: liquid,
          qualitySetting: quality,
          highContrast: highContrast,
          accessibleNavigation: accessible,
          performanceTier: performance,
        );

    test('关液态玻璃 / 高对比度 / 无障碍导航强制 opaque', () {
      expect(resolve(liquid: false), GlassTier.opaque);
      expect(resolve(highContrast: true), GlassTier.opaque);
      expect(resolve(accessible: true), GlassTier.opaque);
      // 即使用户选了全效也一样。
      expect(
          resolve(quality: 'detailed', highContrast: true), GlassTier.opaque);
    });

    test('detailed 全效、smooth 降级、auto 跟随性能档', () {
      expect(resolve(quality: 'detailed', performance: GlassTier.reduced),
          GlassTier.full);
      expect(resolve(quality: 'smooth'), GlassTier.reduced);
      expect(resolve(performance: GlassTier.reduced), GlassTier.reduced);
      expect(resolve(), GlassTier.full);
      expect(resolve(quality: 'unknown'), GlassTier.full);
    });
  });

  group('GlassPerformanceGovernor', () {
    test('持续慢帧降到 reduced，持续快帧升回 full', () {
      final governor = GlassPerformanceGovernor();
      var changed = false;
      for (var i = 0; i < 400; i++) {
        changed =
            governor.addFrame(const Duration(milliseconds: 40)) || changed;
      }
      expect(changed, isTrue);
      expect(governor.tier, GlassTier.reduced);

      changed = false;
      for (var i = 0; i < 2000; i++) {
        changed = governor.addFrame(const Duration(milliseconds: 8)) || changed;
      }
      expect(changed, isTrue);
      expect(governor.tier, GlassTier.full);
    });

    test('正常帧率不降级，偶发卡顿不误判', () {
      final governor = GlassPerformanceGovernor();
      for (var i = 0; i < 600; i++) {
        governor.addFrame(const Duration(milliseconds: 16));
      }
      expect(governor.tier, GlassTier.full);
      // 一次 500ms 加载卡顿不应把整机打成低端。
      governor.addFrame(const Duration(milliseconds: 500));
      for (var i = 0; i < 120; i++) {
        governor.addFrame(const Duration(milliseconds: 16));
      }
      expect(governor.tier, GlassTier.full);
    });

    test('性能降级只到 reduced，永不自动 opaque', () {
      final governor = GlassPerformanceGovernor();
      for (var i = 0; i < 5000; i++) {
        governor.addFrame(const Duration(milliseconds: 100));
      }
      expect(governor.tier, GlassTier.reduced);
    });
  });

  testWidgets('MusicGlassSurface 按档位开关模糊', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsController();
    addTearDown(settings.dispose);
    Future<void> pump() => tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: settings,
            child: const MaterialApp(
              home: MusicGlassSurface(
                blur: true,
                child: SizedBox(width: 200, height: 60),
              ),
            ),
          ),
        );

    await pump();
    expect(tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
        isTrue);
    await settings.setGlassQuality('smooth');
    await pump();
    // reduced 仍有模糊，只是半径更小。
    expect(tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
        isTrue);
    await settings.setLiquidNavigation(false);
    await pump();
    expect(tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
        isFalse);
    expect(tester.takeException(), isNull);
  });
}
