import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/settings/settings_controller.dart';
import '../core/theme/design_tokens.dart';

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

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context) ||
        MediaQuery.of(context).accessibleNavigation;
    final settings = context.watch<SettingsController?>();
    final liquid = settings?.liquidNavigation ?? true;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final androidDark = theme.platform == TargetPlatform.android &&
        scheme.brightness == Brightness.dark;
    final base = androidDark && background == DarkPalette.navigation
        ? const Color(0xFF1C1C1E)
        : androidDark &&
                !bottom &&
                (background == scheme.surface ||
                    background == scheme.surfaceContainerLowest)
            ? scheme.surface
            : background;
    final dark = ThemeData.estimateBrightnessForColor(base) == Brightness.dark;
    final opaque = highContrast || !liquid || artwork <= 0;
    final useBlur = blur && !opaque;
    final strength = opaque ? 0.0 : artwork.clamp(0.0, 1.0);
    final nearAlpha = opaque
        ? 1.0
        : bottom
            ? 1 - (dark ? .18 : .14) * strength
            : 1 - (dark ? .22 : .20) * strength;
    final midAlpha = opaque
        ? 1.0
        : bottom
            ? 1 - (dark ? .34 : .28) * strength
            : 1 - (dark ? .38 : .34) * strength;
    final farAlpha = opaque
        ? 1.0
        : bottom
            ? 1 - (dark ? .50 : .46) * strength
            : ui.lerpDouble(1.0, edgeAlpha, strength)!;

    Widget paint = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: bottom ? Alignment.bottomCenter : Alignment.topCenter,
          end: bottom ? Alignment.topCenter : Alignment.bottomCenter,
          stops: [0, bottom ? .56 : fadeStart, 1],
          colors: [
            base.withValues(alpha: nearAlpha),
            base.withValues(alpha: midAlpha),
            base.withValues(alpha: farAlpha),
          ],
        ),
        border: bottom
            ? Border(
                top: BorderSide(
                  color: opaque
                      ? scheme.outlineVariant.withValues(alpha: .35)
                      : Colors.white.withValues(alpha: dark ? .14 : .72),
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
                  stops: bottom ? const [0, .18, .48] : const [0, .24, 1],
                  colors: bottom
                      ? [
                          Colors.white.withValues(alpha: dark ? .075 : .26),
                          Colors.white.withValues(alpha: dark ? .018 : .06),
                          Colors.transparent,
                        ]
                      : [
                          Colors.white.withValues(alpha: dark ? .04 : .28),
                          Colors.transparent,
                          Colors.transparent,
                        ],
                ),
              ),
              child: child,
            )
          : child,
    );

    return GStatusBarRegion(
      background: base,
      child: useBlur
          ? ClipRect(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: bottom ? 28 : 24,
                  sigmaY: bottom ? 28 : 24,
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
