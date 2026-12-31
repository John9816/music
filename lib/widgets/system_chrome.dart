import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/design_tokens.dart';
import 'music_glass_surface.dart'
    show GlassBackdrop, GlassRefractionProfile, glassTierOf, GlassTier;

/// 顶部/底部系统栏图标的深浅，跟随当前页面底色。
///
/// 背景：Android 15+ 强制 edge-to-edge 之后，状态栏是一条**透明**的带子，
/// 图标颜色完全由应用决定。不主动声明时系统会沿用上一次的取值，于是在浅色
/// 页面出现白图标、在深色页面出现黑图标——也就是「顶部发白/看不见时间」。
///
/// 这里按底色亮度给出整套 style，深色底配白图标、浅色底配黑图标，并清掉
/// 系统在导航栏上强加的对比度遮罩，保持与页面同色。
SystemUiOverlayStyle systemOverlayStyleFor(
  BuildContext context, {
  Color? background,
}) {
  final scheme = Theme.of(context).colorScheme;
  final base = background ?? scheme.surfaceContainerLowest;
  final lightIcons =
      ThemeData.estimateBrightnessForColor(base) == Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemStatusBarContrastEnforced: false,
    statusBarIconBrightness: lightIcons ? Brightness.light : Brightness.dark,
    // iOS 语义相反：dark 表示「深色背景」，即白字。
    statusBarBrightness: lightIcons ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness:
        lightIcons ? Brightness.light : Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );
}

/// One surface behind the system status bar and the app's top controls.
class GStatusBarBackdrop extends StatelessWidget {
  const GStatusBarBackdrop({
    super.key,
    required this.background,
    required this.height,
    this.artwork = 0,
    this.blur = true,
    this.fade = 0,
  });

  final Color background;
  final double height;

  /// How much of the view below the backdrop should show through.
  final double artwork;
  final double fade;
  final bool blur;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        height: height + fade,
        child: GSystemBarGlass(
          background: background,
          artwork: artwork,
          blur: blur,
          fadeStart: fade > 0 ? height / (height + fade) : .76,
          edgeAlpha: fade > 0 ? 0 : .16,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// Frosts the page behind the controls and continues into the system inset.
class GSystemBarGlass extends StatelessWidget {
  const GSystemBarGlass({
    super.key,
    required this.background,
    required this.child,
    this.bottom = false,
    this.artwork = 1,
    this.blur = true,
    this.fadeStart = .72,
    this.edgeAlpha = .16,
    this.specularEdge = true,
  });

  final Color background;
  final Widget child;
  final bool bottom;
  final double artwork;
  final bool blur;
  final double fadeStart;
  final double edgeAlpha;
  final bool specularEdge;

  static List<double> _saturationMatrix(double saturation) {
    final inv = 1.0 - saturation;
    final r = 0.2126 * inv;
    final g = 0.7152 * inv;
    final b = 0.0722 * inv;
    return <double>[
      r + saturation,
      g,
      b,
      0,
      0,
      r,
      g + saturation,
      b,
      0,
      0,
      r,
      g,
      b + saturation,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tier = glassTierOf(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final androidDark = theme.platform == TargetPlatform.android &&
        scheme.brightness == Brightness.dark;
    final opaque = tier == GlassTier.opaque || artwork <= 0;
    final base = androidDark && background == DarkPalette.navigation
        ? (opaque ? DarkPalette.navigation : const Color(0xFF141417))
        : androidDark &&
                !bottom &&
                (background == scheme.surface ||
                    background == scheme.surfaceContainerLowest)
            ? scheme.surface
            : background;
    final dark = ThemeData.estimateBrightnessForColor(base) == Brightness.dark;
    final useBlur = blur && !opaque;
    final strength = opaque
        ? 0.0
        : artwork.clamp(0.0, 1.0) * (tier == GlassTier.reduced ? .55 : 1.0);

    final List<double> stops;
    final List<Color> colors;
    if (bottom) {
      final bottomAlpha =
          opaque ? 1.0 : ui.lerpDouble(1.0, dark ? .92 : .94, strength)!;
      final midLowAlpha =
          opaque ? 1.0 : ui.lerpDouble(1.0, dark ? .85 : .86, strength)!;
      final midHighAlpha =
          opaque ? 1.0 : ui.lerpDouble(1.0, dark ? .81 : .79, strength)!;
      final topAlpha =
          opaque ? 1.0 : ui.lerpDouble(1.0, dark ? .76 : .70, strength)!;
      stops = const [0.0, 0.42, 0.78, 1.0];
      colors = [
        base.withValues(alpha: bottomAlpha),
        base.withValues(alpha: midLowAlpha),
        base.withValues(alpha: midHighAlpha),
        base.withValues(alpha: topAlpha),
      ];
    } else {
      final nearAlpha =
          opaque ? 1.0 : ui.lerpDouble(1.0, dark ? .76 : .86, strength)!;
      final midAlpha =
          opaque ? 1.0 : ui.lerpDouble(1.0, dark ? .46 : .62, strength)!;
      final lowerAlpha =
          opaque ? 1.0 : ui.lerpDouble(1.0, dark ? .24 : .34, strength)!;
      final farAlpha = opaque ? 1.0 : ui.lerpDouble(1.0, edgeAlpha, strength)!;
      final clampedFade = fadeStart.clamp(0.55, 0.92);
      stops = [0.0, 0.44, clampedFade, 1.0];
      colors = [
        base.withValues(alpha: nearAlpha),
        base.withValues(alpha: midAlpha),
        base.withValues(alpha: lowerAlpha),
        base.withValues(alpha: farAlpha),
      ];
    }

    Widget paint = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: bottom ? Alignment.bottomCenter : Alignment.topCenter,
          end: bottom ? Alignment.topCenter : Alignment.bottomCenter,
          stops: stops,
          colors: colors,
        ),
        border: bottom
            ? Border(
                top: BorderSide(
                  color: opaque
                      ? scheme.outlineVariant.withValues(alpha: .35)
                      : Colors.white.withValues(alpha: dark ? .16 : .78),
                  width: .6,
                ),
              )
            : null,
      ),
      child: specularEdge && !opaque
          ? DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: bottom
                      ? const [0.0, 0.08, 0.28, 1.0]
                      : const [0.0, 0.28, 1.0],
                  colors: bottom
                      ? (dark
                          ? [
                              Colors.white.withValues(alpha: .09),
                              Colors.white.withValues(alpha: .03),
                              Colors.transparent,
                              Colors.black.withValues(alpha: .14),
                            ]
                          : [
                              Colors.white.withValues(alpha: .34),
                              Colors.white.withValues(alpha: .10),
                              Colors.transparent,
                              Colors.transparent,
                            ])
                      : [
                          Colors.white
                              .withValues(alpha: (dark ? .05 : .30) * strength),
                          Colors.transparent,
                          Colors.transparent,
                        ],
                ),
              ),
              child: child,
            )
          : child,
    );

    final blurSigma = (bottom ? 28.0 : 24.0) *
        strength *
        (tier == GlassTier.reduced ? .5 : 1.0);
    return GStatusBarRegion(
      background: base,
      child: useBlur
          ? ClipRect(
              // full 档真折射（边缘掰弯 + shader 内饱和/磨砂），
              // reduced 或 shader 不可用时回退原毛玻璃+饱和矩阵。
              child: GlassBackdrop(
                tier: tier,
                profile: GlassRefractionProfile.bar,
                tint: base,
                dark: dark,
                strengthScale: strength,
                saturation: dark ? 1.42 : 1.18,
                fallbackFilter: ui.ImageFilter.compose(
                  outer: ui.ImageFilter.blur(
                    sigmaX: blurSigma,
                    sigmaY: blurSigma,
                    tileMode: ui.TileMode.clamp,
                  ),
                  inner: ui.ColorFilter.matrix(
                    _saturationMatrix(dark ? 1.42 : 1.18),
                  ),
                ),
                child: paint,
              ),
            )
          : paint,
    );
  }
}

/// 让子树的系统栏图标颜色跟随底色。
///
/// 一层就够：`AnnotatedRegion` 取绘制顺序最靠上的那个，所以主框架在最外层
/// 声明一次，二级页若有自己的深色封面背景，可以在页面内部再包一层覆盖。
class GStatusBarRegion extends StatelessWidget {
  const GStatusBarRegion({super.key, required this.child, this.background});

  final Widget child;

  /// 页面实际底色；不传时按主题的 `surfaceContainerLowest` 判断。
  final Color? background;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemOverlayStyleFor(context, background: background),
      child: child,
    );
  }
}
