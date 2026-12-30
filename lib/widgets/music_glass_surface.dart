import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/settings/settings_controller.dart';
import '../core/theme/glass_tier.dart';

export '../core/theme/glass_tier.dart' show GlassTier;

/// 当前上下文应使用的玻璃档位：用户设置 + 无障碍 + 实时性能。
/// 没有 Provider 的场景（单测/独立页面）按默认全效处理。
GlassTier glassTierOf(BuildContext context) {
  final settings = context.watch<SettingsController?>();
  final monitor = context.watch<GlassPerformanceMonitor?>();
  return resolveGlassTier(
    liquidEnabled: settings?.liquidNavigation ?? true,
    qualitySetting: settings?.glassQuality ?? 'auto',
    highContrast: MediaQuery.highContrastOf(context),
    accessibleNavigation: MediaQuery.accessibleNavigationOf(context),
    performanceTier: monitor?.tier ?? GlassTier.full,
  );
}

/// Quiet content surfaces and a bounded frosted material for floating controls.
///
/// 液态玻璃模拟：BackdropFilter 毛玻璃 + 半透明渐变 + 高光描边 +
/// 顶部镜面光泽。没有真折射；档位由 [glassTierOf] 决定，
/// reduced 缩小模糊半径并提高不透明度，opaque 为纯色无模糊。
class MusicGlassSurface extends StatelessWidget {
  const MusicGlassSurface({
    super.key,
    required this.child,
    this.radius = const BorderRadius.all(Radius.circular(28)),
    this.blur = false,
    this.tint,
    this.brightness,
  });

  final Widget child;
  final BorderRadius radius;
  final bool blur;
  final Color? tint;
  final Brightness? brightness;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = (brightness ?? scheme.brightness) == Brightness.dark;
    final tier = glassTierOf(context);
    final opaque = tier == GlassTier.opaque;
    final reduced = tier == GlassTier.reduced;
    final useBlur = blur && !opaque;
    final androidDark =
        dark && Theme.of(context).platform == TargetPlatform.android;
    final base = tint ??
        (androidDark
            ? scheme.surfaceContainer
            : dark
                ? const Color(0xFF1C2026)
                : Colors.white);
    // 全效更透、降级更实：降级时模糊半径减半，不透明度抬高保可读性。
    final topAlpha = opaque || !blur
        ? 1.0
        : reduced
            ? (dark ? .86 : .94)
            : (dark ? .72 : .88);
    final bottomAlpha = opaque || !blur
        ? 1.0
        : reduced
            ? (dark ? .80 : .90)
            : (dark ? .62 : .80);
    final sigma = reduced ? 12.0 : 24.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: blur
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .24 : .08),
                  blurRadius: 24,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          enabled: useBlur,
          filter: ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: ui.TileMode.clamp,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  base.withValues(alpha: topAlpha),
                  (androidDark
                          ? base
                          : dark
                              ? const Color(0xFF20252C)
                              : const Color(0xFFF8FAFC))
                      .withValues(alpha: bottomAlpha),
                ],
              ),
              border: Border.all(
                color: opaque
                    ? scheme.outline
                    : blur
                        ? Colors.white.withValues(alpha: dark ? .16 : .76)
                        : scheme.outlineVariant.withValues(alpha: .18),
                width: .6,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, .14, .65, 1],
                  colors: [
                    Colors.white.withValues(
                        alpha: opaque || !blur
                            ? 0
                            : reduced
                                ? (dark ? .04 : .10)
                                : (dark ? .08 : .20)),
                    Colors.transparent,
                    Colors.transparent,
                    Colors.transparent,
                  ],
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// bottom sheet / 弹窗的玻璃外壳：毛玻璃 + 半透明 + 高光描边，
/// 档位降级时自动变实。内部 Material 透明，墨水效果照常。
class GlassSheetSurface extends StatelessWidget {
  const GlassSheetSurface({
    super.key,
    required this.child,
    this.radius = const BorderRadius.vertical(top: Radius.circular(28)),
    this.tint,
    this.brightness,
  });

  final Widget child;
  final BorderRadius radius;
  final Color? tint;
  final Brightness? brightness;

  @override
  Widget build(BuildContext context) {
    return MusicGlassSurface(
      radius: radius,
      blur: true,
      tint: tint,
      brightness: brightness,
      child: Material(color: Colors.transparent, child: child),
    );
  }
}
