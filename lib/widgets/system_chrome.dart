import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  });

  final Color background;
  final Widget child;
  final bool bottom;
  final double artwork;
  final bool blur;
  final double fadeStart;
  final double edgeAlpha;

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final androidDark = theme.platform == TargetPlatform.android &&
        scheme.brightness == Brightness.dark;
    final standardChrome = androidDark &&
        (bottom
            ? background == DarkPalette.navigation
            : background == scheme.surface ||
                background == scheme.surfaceContainerLowest);
    final base = standardChrome && !bottom ? scheme.surface : background;
    final dark = ThemeData.estimateBrightnessForColor(base) == Brightness.dark;
    final tint = standardChrome
        ? 1.0
        : 1 - (dark ? .43 : .41) * (highContrast ? 0 : artwork);
    final paint = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: bottom ? Alignment.bottomCenter : Alignment.topCenter,
          end: bottom ? Alignment.topCenter : Alignment.bottomCenter,
          stops: [0, fadeStart, 1],
          colors: [
            base.withValues(alpha: tint),
            base.withValues(alpha: tint),
            base.withValues(
                alpha: standardChrome || highContrast ? 1 : edgeAlpha),
          ],
        ),
      ),
      child: child,
    );
    return GStatusBarRegion(
      background: base,
      child: blur && !highContrast && artwork > 0
          ? ClipRect(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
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
