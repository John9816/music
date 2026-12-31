import 'dart:ui' as ui;

import 'package:duck_music/core/theme/glass_tier.dart';
import 'package:duck_music/widgets/glass_refraction.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

GlassRefractionParams? resolve({
  GlassTier tier = GlassTier.full,
  Size size = const Size(320, 64),
  double radius = 28,
  bool dark = false,
  GlassRefractionProfile profile = GlassRefractionProfile.surface,
  double strengthScale = 1,
}) =>
    resolveGlassRefractionParams(
      tier: tier,
      size: size,
      radius: radius,
      dark: dark,
      tint: Colors.white,
      profile: profile,
      strengthScale: strengthScale,
    );

void main() {
  group('resolveGlassRefractionParams', () {
    test('只有 full 档折射，reduced/opaque 回退毛玻璃', () {
      expect(resolve(), isNotNull);
      expect(resolve(tier: GlassTier.reduced), isNull);
      expect(resolve(tier: GlassTier.opaque), isNull);
    });

    test('尺寸过小或强度为 0 时不折射', () {
      expect(resolve(size: const Size(6, 64)), isNull);
      expect(resolve(size: const Size(320, 6)), isNull);
      expect(resolve(strengthScale: 0), isNull);
    });

    test('band/radius/strength 按短边 clamp，胶囊不溢出', () {
      final capsule = resolve(
        size: const Size(68, 38),
        radius: 999,
        profile: GlassRefractionProfile.capsule,
      )!;
      expect(capsule.radius, 19);
      expect(capsule.band, lessThanOrEqualTo(19));
      expect(capsule.strength, lessThanOrEqualTo(capsule.band * 0.9));
    });

    test('strengthScale 缩放偏移（系统栏渐入）', () {
      final half = resolve(
        profile: GlassRefractionProfile.bar,
        strengthScale: 0.5,
      )!;
      final full = resolve(profile: GlassRefractionProfile.bar)!;
      expect(half.strength, closeTo(full.strength / 2, 0.001));
      expect(half.band, full.band);
    });

    test('深浅色 tint/高光/饱和度不同，bar 不加 tint', () {
      final light = resolve()!;
      final dark = resolve(dark: true)!;
      expect(dark.tintAmount, lessThan(light.tintAmount));
      expect(dark.highlight, lessThan(light.highlight));
      expect(dark.saturation, greaterThan(light.saturation));
      expect(resolve(profile: GlassRefractionProfile.bar)!.tintAmount, 0);
    });

    test('胶囊比大面更凸：磨砂更轻、高光更强', () {
      final surface = resolve()!;
      final capsule = resolve(profile: GlassRefractionProfile.capsule)!;
      expect(capsule.frost, lessThan(surface.frost));
      expect(capsule.highlight, greaterThan(surface.highlight));
    });
  });

  testWidgets('shader 不可用时 GlassBackdrop 回退毛玻璃不崩', (tester) async {
    // 默认 flutter test 是 Skia，ImageFilter.shader 不支持，
    // 应走 fallbackFilter 且 BackdropFilter 照常开关。
    for (final (tier, enabled) in [
      (GlassTier.full, true),
      (GlassTier.reduced, true),
      (GlassTier.opaque, false),
    ]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: GlassBackdrop(
            tier: tier,
            enabled: enabled,
            radius: 28,
            fallbackFilter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: const SizedBox(width: 200, height: 60),
          ),
        ),
      ));
      expect(tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
          enabled,
          reason: '$tier');
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Impeller 下边缘采样被掰弯（中心直通）', (tester) async {
    if (!ui.ImageFilter.isShaderFilterSupported) {
      // 默认 Skia 测试环境跳过；flutter test --enable-impeller 时真验。
      return;
    }
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(LiquidGlassShader.debugReset);

    LiquidGlassShader.ensureLoaded();
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && !LiquidGlassShader.isReady; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    expect(LiquidGlassShader.isReady, isTrue,
        reason: 'liquid_glass.frag 应能加载编译');

    final key = GlobalKey();
    // 竖条纹背景：20px 一条，x∈[80,100) 白、[100,120) 黑。
    // 玻璃体 x∈[100,300)：左边缘内侧 x=104 未折射时是黑条纹，
    // 折射向外采样约 15px 后应采到白条纹。
    await tester.pumpWidget(MaterialApp(
      home: RepaintBoundary(
        key: key,
        child: Stack(children: [
          Positioned.fill(
            child: CustomPaint(painter: _StripesPainter()),
          ),
          Positioned(
            left: 100,
            top: 100,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: GlassBackdrop(
                tier: GlassTier.full,
                radius: 28,
                fallbackFilter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: const SizedBox(width: 200, height: 80),
              ),
            ),
          ),
        ]),
      ),
    ));
    await tester.pump();
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 1));
    final bytes = await tester
        .runAsync(() => image!.toByteData(format: ui.ImageByteFormat.rawRgba));
    double luminance(int x, int y) {
      final i = (y * image!.width + x) * 4;
      return (bytes!.getUint8(i) +
              bytes.getUint8(i + 1) +
              bytes.getUint8(i + 2)) /
          (3 * 255);
    }

    // 左边缘内侧：被掰弯采到玻璃体外的白条纹 → 明显变亮。
    expect(luminance(104, 140), greaterThan(0.55), reason: '边缘应向外采样掰弯背景');
    // 中心黑条纹（x=190 ∈ [180,200) 黑）近直通 → 仍暗。
    expect(luminance(190, 140), lessThan(0.35), reason: '中心应近直通');
    // 玻璃体外背景不受影响。
    expect(luminance(90, 140), greaterThan(0.9));
    expect(luminance(110, 60), lessThan(0.1));
  });
}

class _StripesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    for (var x = 0.0; x < size.width; x += 20) {
      final white = (x / 20).round().isEven;
      canvas.drawRect(
        Rect.fromLTWH(x, 0, 20, size.height),
        Paint()..color = white ? Colors.white : Colors.black,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
