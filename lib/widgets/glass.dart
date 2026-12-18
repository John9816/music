import 'dart:async';

import 'package:flutter/cupertino.dart' as cupertino;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../core/services/content_insets.dart';
import '../core/theme/design_tokens.dart';
import '../core/theme/platform_motion.dart';
import 'system_chrome.dart';
import 'wave_progress_track.dart';
import 'music_glass_surface.dart';

export 'music_glass_surface.dart';

export '../core/theme/design_tokens.dart';
export '../core/theme/platform_motion.dart';
export '../core/theme/app_theme.dart' show GlassTokens, GlassTheme;
export 'floating_dock_surface.dart' show FloatingDockInsets;

const double _macOSWindowControlsInset = 76;

/// 标记内容已经通过侧栏等布局避开了 macOS 左上角窗口按钮。
class GWindowControlsSafeRegion extends InheritedWidget {
  const GWindowControlsSafeRegion({
    super.key,
    required super.child,
    this.safe = true,
  });

  final bool safe;

  static bool contains(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<GWindowControlsSafeRegion>()
          ?.safe ??
      false;

  @override
  bool updateShouldNotify(GWindowControlsSafeRegion oldWidget) =>
      oldWidget.safe != safe;
}

class GBreakpoints {
  GBreakpoints._();

  static const double compact = 600;
  static const double contentSplit = 720;
  static const double sidebar = 840;
  static const double desktopPlayer = 1080;
  static const double contentMax = 1320;
}

/// 全屏内容需要避让红黄绿按钮；主框架右侧内容已经由侧栏完成避让。
double macOSWindowControlsInset(BuildContext context) {
  final macOS = Theme.of(context).platform == TargetPlatform.macOS;
  return macOS && !GWindowControlsSafeRegion.contains(context)
      ? _macOSWindowControlsInset
      : 0;
}

/// ============================================================
/// 设计系统基础组件（大厂风格）
/// 全部基于 GestureDetector 实现：不注册 MouseRegion，
/// 从根本上规避 macOS 上 MouseTracker._debugDuringDeviceUpdate 断言。
/// ============================================================

/// 顶部系统区（状态栏 + 挖孔）需要让出的高度。
///
/// 设计成「读多少让多少」：`SafeArea` 会把自己已经消费掉的 inset 从子树
/// 的 `MediaQuery` 里移除，所以已经包在 `SafeArea` 里的组件读到的恒为 0，
/// 头部组件可以无条件叠加，不会出现双重避让。
///
/// 统一走 [ContentInsets.topOf]：挖掘/状态栏的补足计算集中在 ContentInsets，
/// 这里只负责读取，保持与改动前逐字一致的语义。
double topSystemInset(BuildContext context) => ContentInsets.topOf(context);

/// 页面大标题（各页顶部统一使用）
TextStyle pageTitleStyle(BuildContext context) => TextStyle(
      fontSize: Theme.of(context).platform == TargetPlatform.android &&
              MediaQuery.sizeOf(context).width < 600
          ? 28
          : MediaQuery.sizeOf(context).width < 600
              ? 27
              : TypeScale.pageTitle,
      fontWeight: TypeScale.semibold,
      letterSpacing: 0,
      color: Theme.of(context).colorScheme.onSurface,
      height: 1.08,
    );

/// 主框架标题的第一行与播放器、详情工具栏共享基线。
class GPageHeader extends StatelessWidget {
  const GPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.padding,
    this.actions,
    this.inlineActions = false,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;
  final List<Widget>? actions;
  final bool inlineActions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final inset = GToolbar.horizontalInset(context);
    final mobileAndroid = PlatformMotion.isAndroid(context) &&
        MediaQuery.sizeOf(context).width < GBreakpoints.sidebar;
    final titleStyle = mobileAndroid
        ? pageTitleStyle(context).copyWith(
            fontSize: 33, letterSpacing: -.8, fontWeight: FontWeight.w700)
        : pageTitleStyle(context);
    // 页面本身已经铺到屏幕顶部时（外层没有 SafeArea），标题需要自己让开
    // 状态栏与挖孔；已经被 SafeArea 处理过的场景读到的 top 为 0，行为不变。
    final base = (padding ??
            EdgeInsets.fromLTRB(
                inset + macOSWindowControlsInset(context), 8, inset, 8))
        .resolve(Directionality.of(context));
    return Padding(
      padding: base.add(EdgeInsets.only(top: topSystemInset(context))),
      child: LayoutBuilder(builder: (context, constraints) {
        final hasActions = actions != null && actions!.isNotEmpty;
        final effectiveTrailing = hasActions
            ? Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: actions!)
            : trailing;
        final stackActions = effectiveTrailing != null &&
            constraints.maxWidth < 420 &&
            (!inlineActions || MediaQuery.textScalerOf(context).scale(1) > 1.5);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints:
                  const BoxConstraints(minHeight: GToolbarButton.extent),
              child: Row(children: [
                Expanded(
                    child: Text(title,
                        style: titleStyle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis)),
                if (!stackActions && effectiveTrailing != null) ...[
                  const SizedBox(width: 16),
                  effectiveTrailing,
                ],
              ]),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: TypeScale.body,
                      color: scheme.onSurfaceVariant)),
              const SizedBox(height: 4),
            ],
            if (stackActions) ...[
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerRight, child: effectiveTrailing),
            ],
          ],
        );
      }),
    );
  }
}

/// 统一的毛玻璃填充色（随明暗主题）
Color glassFill(BuildContext context, {double alpha = 0.06}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final base = dark ? Colors.white : Colors.black;
  final multiplier = MediaQuery.devicePixelRatioOf(context) >= 2 ? 1.0 : 0.78;
  return base.withValues(alpha: (alpha * multiplier).clamp(0.0, 1.0));
}

/// 统一的细分割线颜色
Color glassHairline(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? DarkPalette.hairline
        : LightPalette.hairline;

/// Saved accent hues can be too light for small labels on pearl controls.
Color legibleAccent(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  double contrast(Color a, Color b) {
    final x = a.computeLuminance();
    final y = b.computeLuminance();
    return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
  }

  return contrast(scheme.primary, scheme.surfaceContainerLowest) >= 4.5 &&
          contrast(scheme.primary, scheme.primaryContainer) >= 4.5
      ? scheme.primary
      : scheme.onSurface;
}

/// 按压反馈容器：按下轻微缩小，松手回弹
class GPressScale extends StatefulWidget {
  const GPressScale({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.98,
    this.disabled = false,
    this.borderRadius = const BorderRadius.all(Radius.circular(RadiusToken.sm)),
    this.feedbackColor,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final bool disabled;
  final BorderRadiusGeometry borderRadius;
  final Color? feedbackColor;

  @override
  State<GPressScale> createState() => _GPressScaleState();
}

class _GPressScaleState extends State<GPressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pressure;
  int? _pointer;
  Offset? _pointerOrigin;
  bool _focused = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _pressure = AnimationController(vsync: this);
    FocusManager.instance.addHighlightModeListener(_highlightModeChanged);
  }

  void _highlightModeChanged(FocusHighlightMode mode) {
    if (mounted) setState(() {});
  }

  void _press(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _pointerOrigin = event.position;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pressure.value = 1;
    } else {
      _pressure.animateTo(1, duration: Motion.press, curve: Motion.standard);
    }
  }

  void _release() {
    _pointer = null;
    _pointerOrigin = null;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pressure.value = 0;
      return;
    }
    // A tap can complete between frames. Give it a small visible impulse,
    // then release immediately rather than keeping the control held down.
    if (_pressure.value < .35) _pressure.value = .35;
    _pressure.animateWith(SpringSimulation(
      const SpringDescription(mass: 1, stiffness: 500, damping: 38),
      _pressure.value,
      0,
      0,
    ));
  }

  void _cancelPress() {
    _pointer = null;
    _pointerOrigin = null;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pressure.value = 0;
    } else {
      _pressure.animateBack(0, duration: Motion.fast, curve: Motion.standard);
    }
  }

  @override
  void dispose() {
    _pressure.dispose();
    FocusManager.instance.removeHighlightModeListener(_highlightModeChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(GPressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.disabled || widget.onTap == null) {
      _pointer = null;
      _pointerOrigin = null;
      _pressure.value = 0;
      _hovered = false;
    }
  }

  /// 统一的激活入口：点按与键盘 Enter/Space 都经过这里，
  /// 保证整个设计系统的触觉反馈一致（按下后取消不会触发）。
  void _activate() {
    final onTap = widget.onTap;
    if (widget.disabled || onTap == null) return;
    PlatformMotion.selectionFeedback(context);
    onTap();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !widget.disabled && widget.onTap != null;
    final ios = PlatformMotion.isIOS(context);
    final platform = Theme.of(context).platform;
    final desktopPointer =
        platform == TargetPlatform.windows || platform == TargetPlatform.linux;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    Widget result = Semantics(
      button: enabled,
      enabled: enabled,
      child: Focus(
        canRequestFocus: enabled,
        onFocusChange: (value) {
          if (mounted) setState(() => _focused = value);
        },
        onKeyEvent: (_, event) {
          if (!enabled || event is! KeyDownEvent) {
            return KeyEventResult.ignored;
          }
          if (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.space) {
            _activate();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Listener(
          onPointerDown: enabled ? _press : null,
          onPointerMove: enabled
              ? (event) {
                  if (event.pointer == _pointer &&
                      _pointerOrigin != null &&
                      (event.position - _pointerOrigin!).distance > 18) {
                    _cancelPress();
                  }
                }
              : null,
          onPointerUp: enabled
              ? (event) {
                  if (event.pointer == _pointer) _release();
                }
              : null,
          onPointerCancel: enabled ? (_) => _cancelPress() : null,
          child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: enabled ? _activate : null,
              onTapCancel: enabled ? _cancelPress : null,
              child: AnimatedBuilder(
                animation: _pressure,
                child: widget.child,
                builder: (context, child) {
                  final pressure = _pressure.value;
                  return Transform.scale(
                      scale: reduceMotion || ios
                          ? 1
                          : 1 - (1 - widget.scale) * pressure,
                      child: DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          borderRadius: widget.borderRadius,
                          color: Color.lerp(
                              Colors.transparent,
                              widget.feedbackColor ??
                                  Theme.of(context)
                                      .colorScheme
                                      .onSurface
                                      .withValues(alpha: .055),
                              _hovered ? 1 : pressure),
                          border: _focused &&
                                  FocusManager.instance.highlightMode ==
                                      FocusHighlightMode.traditional
                              ? Border.all(
                                  color: Theme.of(context).colorScheme.primary,
                                  width: 2,
                                )
                              : null,
                        ),
                        child: Opacity(
                          opacity: ios ? 1 - .28 * pressure : 1,
                          child: child,
                        ),
                      ));
                },
              )),
        ),
      ),
    );
    if (desktopPointer) {
      result = MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: enabled ? (_) => setState(() => _hovered = true) : null,
        onExit: enabled ? (_) => setState(() => _hovered = false) : null,
        child: result,
      );
    }
    return result;
  }
}

/// Shared toolbar geometry. SafeArea belongs to the containing page or GAppBar.
class GToolbar extends StatelessWidget {
  const GToolbar(
      {super.key,
      this.leading,
      this.title,
      this.actions = const [],
      this.centerTitle = true,
      this.includeTopInset = false});

  static const double height = 64;
  static double horizontalInset(BuildContext context) =>
      MediaQuery.sizeOf(context).width < GBreakpoints.compact ? 20 : 24;

  final Widget? leading;
  final Widget? title;
  final List<Widget> actions;
  final bool centerTitle;

  /// 页面自己铺到屏幕顶部时置 true，让工具栏让开状态栏与挖孔。
  final bool includeTopInset;

  @override
  Widget build(BuildContext context) {
    final inset = horizontalInset(context);
    final windowInset = macOSWindowControlsInset(context);
    final top = includeTopInset ? topSystemInset(context) : 0.0;
    return SizedBox(
      height: height + top,
      child: Padding(
        padding: EdgeInsets.fromLTRB(inset + windowInset, 8 + top, inset, 8),
        child: NavigationToolbar(
          leading: leading,
          middle: title == null
              ? null
              : MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: DefaultTextStyle(
                      style: Theme.of(context).textTheme.titleMedium!.copyWith(
                          fontSize: 17,
                          fontWeight: TypeScale.semibold,
                          color: Theme.of(context).colorScheme.onSurface),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: title!),
                ),
          trailing: actions.isEmpty
              ? null
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < actions.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    actions[i],
                  ],
                ]),
          centerMiddle: centerTitle && windowInset == 0,
          middleSpacing: 8,
        ),
      ),
    );
  }
}

/// A single touch target and feedback style for every navigation action.
class GToolbarButton extends StatelessWidget {
  const GToolbarButton(
      {super.key,
      required this.icon,
      this.onTap,
      this.tooltip,
      this.tint,
      this.backgroundColor,
      this.disabled = false});

  static const double extent = 48;
  static const double iconSize = 22;
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color? tint;
  final Color? backgroundColor;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final enabled = !disabled && onTap != null;
    final foreground = tint ?? Theme.of(context).colorScheme.onSurface;
    final android = Theme.of(context).platform == TargetPlatform.android;
    final immersive = foreground.computeLuminance() > .7 &&
        Theme.of(context).brightness == Brightness.light;
    final content = SizedBox.square(
      dimension: extent,
      child: Icon(icon,
          size: iconSize,
          color: enabled ? foreground : foreground.withValues(alpha: .3)),
    );
    final button = Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      onTap: enabled ? onTap : null,
      excludeSemantics: tooltip != null,
      child: GPressScale(
        onTap: enabled ? onTap : null,
        disabled: !enabled,
        scale: 0.96,
        borderRadius: BorderRadius.circular(RadiusToken.pill),
        feedbackColor: foreground.withValues(alpha: .08),
        child: android
            ? DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: backgroundColor != null &&
                          backgroundColor != Colors.transparent
                      ? backgroundColor
                      : immersive
                          ? Colors.black.withValues(alpha: .64)
                          : Theme.of(context)
                              .colorScheme
                              .surfaceContainerHigh
                              .withValues(alpha: .58),
                ),
                child: content,
              )
            : MusicGlassSurface(
                radius: BorderRadius.circular(RadiusToken.pill),
                tint: backgroundColor == Colors.transparent
                    ? null
                    : backgroundColor,
                brightness: immersive ? Brightness.dark : null,
                child: content,
              ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Themed toolbar surface with exactly one top safe area.
class GAppBar extends StatelessWidget implements PreferredSizeWidget {
  const GAppBar(
      {super.key,
      this.title,
      this.titleWidget,
      this.onBack,
      this.actions,
      this.transparent = false});

  final String? title;
  final Widget? titleWidget;
  final VoidCallback? onBack;
  final List<Widget>? actions;
  final bool transparent;

  @override
  Size get preferredSize => const Size.fromHeight(GToolbar.height);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mobile = MediaQuery.sizeOf(context).width < GBreakpoints.sidebar;
    return GStatusBarRegion(
      background: transparent
          ? null
          : mobile
              ? scheme.surfaceContainerLowest
              : scheme.surfaceContainer,
      child: Container(
        key: const ValueKey('g-app-bar-surface'),
        decoration: const BoxDecoration(
          color: Colors.transparent,
        ),
        child: Stack(
          children: [
            if (mobile && !transparent)
              Positioned.fill(
                child: IgnorePointer(
                  child: GSystemBarGlass(
                    background: scheme.surfaceContainerLowest,
                    artwork: .65,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            SafeArea(
              bottom: false,
              child: GToolbar(
                leading: onBack == null ? null : GBackButton(onTap: onBack!),
                title: titleWidget ?? (title == null ? null : Text(title!)),
                actions: actions ?? const [],
                centerTitle: mobile,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class GBackButton extends StatelessWidget {
  const GBackButton(
      {super.key, required this.onTap, this.tint, this.backgroundColor});
  final VoidCallback onTap;
  final Color? tint;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) => GToolbarButton(
      icon: cupertino.CupertinoIcons.chevron_back,
      tooltip: '返回',
      onTap: onTap,
      tint: tint,
      backgroundColor: backgroundColor);
}

/// 玻璃卡片容器：统一毛玻璃质感 + 细边框 + 圆角
class GSurface extends StatelessWidget {
  const GSurface({
    super.key,
    this.child,
    this.padding,
    this.radius = RadiusToken.lg,
    this.alpha = 0.06,
    this.onTap,
    this.color,
  });

  final Widget? child;
  final EdgeInsetsGeometry? padding;
  final double radius;
  final double alpha;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    Widget content = MusicGlassSurface(
      radius: BorderRadius.circular(radius),
      tint: color,
      child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
    );
    if (onTap != null) {
      content = GPressScale(onTap: onTap, child: content);
    }
    return content;
  }
}

/// 区块标题（大标题 + 可选副标题/右侧操作）
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.subtitle, this.action});

  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
      child: LayoutBuilder(
          builder: (context, constraints) => Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: TypeScale.section,
                            fontWeight: TypeScale.semibold,
                            letterSpacing: 0,
                            height: 1.1,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 5),
                          Text(
                            subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: TypeScale.small,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (action != null) ...[
                    const SizedBox(width: 12),
                    ConstrainedBox(
                      constraints:
                          BoxConstraints(maxWidth: constraints.maxWidth * 0.45),
                      child: action!,
                    ),
                  ],
                ],
              )),
    );
  }
}

/// 大按钮：主色渐变胶囊 / 柔和主色两种形态
class GButton extends StatelessWidget {
  const GButton({
    super.key,
    required this.label,
    this.onTap,
    this.icon,
    this.filled = true,
    this.loading = false,
    this.expand = false,
    this.small = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool filled;
  final bool loading;
  final bool expand;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onTap != null && !loading;
    final inactive = onTap == null && !loading;
    final foreground = inactive
        ? scheme.onSurface.withValues(alpha: 0.35)
        : filled
            ? scheme.onPrimary
            : scheme.primary;
    // Keep the label in layout while loading so surrounding controls do not move.
    final child = Stack(
      alignment: Alignment.center,
      children: [
        Opacity(
          opacity: loading ? 0 : 1,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(
                  icon!,
                  size: small ? 15 : 18,
                  color: foreground,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                  child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: small ? 14 : 16,
                  fontWeight: TypeScale.semibold,
                  color: foreground,
                ),
              )),
            ],
          ),
        ),
        if (loading)
          Positioned.fill(
            child: Center(
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: foreground),
              ),
            ),
          ),
      ],
    );
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      value: loading ? '正在加载' : null,
      liveRegion: loading,
      onTap: enabled
          ? () {
              PlatformMotion.selectionFeedback(context);
              onTap!();
            }
          : null,
      child: ExcludeSemantics(
        child: GPressScale(
          onTap: enabled ? onTap : null,
          disabled: !enabled,
          borderRadius: BorderRadius.circular(RadiusToken.pill),
          child: AnimatedContainer(
            duration: PlatformMotion.duration(context, Motion.fast),
            width: expand ? double.infinity : null,
            constraints: BoxConstraints(
              minHeight: switch (Theme.of(context).platform) {
                TargetPlatform.android => 48,
                TargetPlatform.iOS => 44,
                _ => 36,
              },
            ),
            padding: EdgeInsets.symmetric(
              horizontal: small ? 16 : 22,
              vertical: small ? 7 : 11,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(RadiusToken.pill),
              color: inactive
                  ? scheme.onSurface.withValues(alpha: 0.06)
                  : filled
                      ? scheme.primary
                      : scheme.primary.withValues(alpha: 0.10),
            ),
            child: Center(widthFactor: 1, heightFactor: 1, child: child),
          ),
        ),
      ),
    );
  }
}

/// 圆形图标按钮（无 hover，规避 macOS 断言）
class GIconButton extends StatelessWidget {
  const GIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.size = 22,
    this.padding = 10,
    this.tint,
    this.disabled = false,
    this.filled = false,
    this.backgroundColor,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final double padding;
  final Color? tint;
  final bool disabled;
  final bool filled;
  final Color? backgroundColor;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final platform = Theme.of(context).platform;
    final minimumTargetSize = switch (platform) {
      TargetPlatform.android => 48.0,
      TargetPlatform.iOS => 44.0,
      _ => 36.0,
    };
    final visualSize = size + padding * 2;
    final targetSize =
        visualSize > minimumTargetSize ? visualSize : minimumTargetSize;
    final enabled = !disabled && onTap != null;
    final color = enabled
        ? (filled ? scheme.onPrimary : tint ?? scheme.onSurface)
        : scheme.onSurface.withValues(alpha: 0.30);
    final bg = !enabled && filled
        ? scheme.onSurface.withValues(alpha: 0.06)
        : backgroundColor ??
            (filled
                ? scheme.primary.withValues(alpha: 0.92)
                : scheme.onSurface.withValues(alpha: 0.06));
    final button = SizedBox.square(
      dimension: targetSize,
      child: GPressScale(
        onTap: enabled ? onTap : null,
        disabled: !enabled,
        scale: 0.96,
        borderRadius: BorderRadius.circular(RadiusToken.pill),
        feedbackColor: color.withValues(alpha: 0.08),
        child: Center(
          child: Container(
            padding: EdgeInsets.all(padding),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: bg,
            ),
            child: Icon(
              icon,
              size: size,
              color: color,
            ),
          ),
        ),
      ),
    );
    final semanticButton = Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      onTap: enabled
          ? () {
              PlatformMotion.selectionFeedback(context);
              onTap!();
            }
          : null,
      child: tooltip == null ? button : ExcludeSemantics(child: button),
    );
    return tooltip == null
        ? semanticButton
        : Tooltip(message: tooltip!, child: semanticButton);
  }
}

/// 列表行（替代 ListTile，无 MouseRegion）
class GListTile extends StatelessWidget {
  const GListTile({
    super.key,
    this.leading,
    this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.selected = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.margin = const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
  });

  final Widget? leading;
  final Widget? title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool selected;
  final EdgeInsets padding;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    return GPressScale(
      onTap: onTap,
      scale: 1,
      child: AnimatedContainer(
        duration: PlatformMotion.duration(context, Motion.fast),
        constraints: BoxConstraints(minHeight: ios ? 56 : 0),
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(RadiusToken.md),
          color: selected
              ? scheme.onSurface.withValues(alpha: 0.07)
              : Colors.transparent,
        ),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null)
                    DefaultTextStyle(
                      style: Theme.of(context).textTheme.bodyLarge!.copyWith(
                            fontSize: TypeScale.bodyLarge,
                            fontWeight: selected
                                ? TypeScale.semibold
                                : TypeScale.medium,
                            color: selected ? scheme.primary : scheme.onSurface,
                          ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: title!,
                    ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    DefaultTextStyle(
                      style: Theme.of(context).textTheme.bodySmall!.copyWith(
                            fontSize: TypeScale.small,
                            color: scheme.onSurfaceVariant,
                          ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: subtitle!,
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    );
  }
}

/// 播放进度条（替代 Slider，支持点击/拖动 seek，自带圆点滑块）
class GProgressBar extends StatefulWidget {
  const GProgressBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.onPreviewChanged,
    this.bufferedPosition,
    this.height = 4,
    this.showThumb = true,
    this.activeColor,
    this.trackColor,
    this.thumbColor,
    this.semanticLabel = '播放进度',
    this.touchTargetHeight,
    this.wave = false,
    this.playing = false,
  });

  final Duration position;
  final Duration duration;
  final FutureOr<void> Function(Duration) onSeek;

  /// Preview while scrubbing or waiting for a seek; null resumes the live clock.
  final ValueChanged<Duration?>? onPreviewChanged;

  /// 已缓冲进度，绘制为轨道上的二级进度。为空则不显示。
  final Duration? bufferedPosition;
  final double height;
  final bool showThumb;
  final Color? activeColor;
  final Color? trackColor;
  final Color? thumbColor;
  final String semanticLabel;
  final double? touchTargetHeight;
  final bool wave;
  final bool playing;

  @override
  State<GProgressBar> createState() => _GProgressBarState();
}

/// Shared progress calculation for full-size and compact playback controls.
double playbackProgressFraction(Duration position, Duration duration) {
  final totalMs = duration.inMilliseconds;
  if (totalMs <= 0) return 0.0;
  return (position.inMilliseconds / totalMs).clamp(0.0, 1.0).toDouble();
}

class _GProgressBarState extends State<GProgressBar> {
  double? _dragFraction;
  Duration? _pendingPosition;
  int _seekGeneration = 0;
  final FocusNode _focusNode = FocusNode(debugLabel: 'playback-progress');
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_highlightModeChanged);
  }

  void _highlightModeChanged(FocusHighlightMode mode) {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_highlightModeChanged);
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _seekTo(int milliseconds) async {
    final total = widget.duration.inMilliseconds;
    if (total <= 0) return;
    final target = milliseconds.clamp(0, total);
    final position = Duration(milliseconds: target);
    final generation = ++_seekGeneration;
    setState(() {
      _dragFraction = null;
      _pendingPosition = position;
    });
    widget.onPreviewChanged?.call(position);
    try {
      await widget.onSeek(position);
    } catch (_) {
      if (mounted && generation == _seekGeneration) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('暂时无法调整播放进度，请重试')),
        );
      }
    } finally {
      if (mounted && generation == _seekGeneration) {
        setState(() => _pendingPosition = null);
        widget.onPreviewChanged?.call(null);
      }
    }
  }

  String _timeLabel(int milliseconds) {
    final seconds = milliseconds < 0 ? 0 : milliseconds ~/ 1000;
    final minutes = seconds ~/ 60;
    final tail = (seconds % 60).toString().padLeft(2, '0');
    if (minutes < 60) return '$minutes:$tail';
    return '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')}:$tail';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = widget.activeColor ?? scheme.primary;
    final total = widget.duration.inMilliseconds.toDouble();
    final fraction = playbackProgressFraction(
        _pendingPosition ?? widget.position, widget.duration);
    final displayedFraction = _dragFraction ?? fraction;
    final buffered = widget.bufferedPosition == null
        ? 0.0
        : playbackProgressFraction(widget.bufferedPosition!, widget.duration);
    // 拖动中加粗轨道、放大滑块，给出「已抓住」的手感。
    final dragging = _dragFraction != null;
    final motion = PlatformMotion.duration(context, Motion.fast);
    final trackHeight = dragging ? widget.height + 2 : widget.height;
    final thumbSize = dragging ? 15.0 : 11.0;
    final enabled = total > 0;
    final platform = Theme.of(context).platform;
    final touchTargetHeight = widget.touchTargetHeight ??
        (platform == TargetPlatform.android || platform == TargetPlatform.iOS
            ? 44.0
            : 28.0);
    final displayedMilliseconds = (displayedFraction * total).round();
    String timeValue(int milliseconds) =>
        '${_timeLabel(milliseconds)} / ${_timeLabel(total.round())}';

    return Semantics(
      slider: enabled,
      enabled: enabled,
      label: widget.semanticLabel,
      value: enabled ? timeValue(displayedMilliseconds) : '时长未知',
      increasedValue: enabled
          ? timeValue((displayedMilliseconds + 5000).clamp(0, total.round()))
          : null,
      decreasedValue: enabled
          ? timeValue((displayedMilliseconds - 5000).clamp(0, total.round()))
          : null,
      onIncrease: enabled ? () => _seekTo(displayedMilliseconds + 5000) : null,
      onDecrease: enabled ? () => _seekTo(displayedMilliseconds - 5000) : null,
      child: Focus(
        focusNode: _focusNode,
        canRequestFocus: enabled,
        onFocusChange: (focused) {
          if (mounted) setState(() => _focused = focused);
        },
        onKeyEvent: (_, event) {
          if (!enabled || event is! KeyDownEvent && event is! KeyRepeatEvent) {
            return KeyEventResult.ignored;
          }
          final keyboard = HardwareKeyboard.instance;
          if (keyboard.isControlPressed ||
              keyboard.isMetaPressed ||
              keyboard.isShiftPressed ||
              keyboard.isAltPressed) {
            return KeyEventResult.ignored;
          }
          final target = switch (event.logicalKey) {
            LogicalKeyboardKey.arrowLeft ||
            LogicalKeyboardKey.arrowDown =>
              displayedMilliseconds - 5000,
            LogicalKeyboardKey.arrowRight ||
            LogicalKeyboardKey.arrowUp =>
              displayedMilliseconds + 5000,
            LogicalKeyboardKey.home => 0,
            LogicalKeyboardKey.end => total.round(),
            _ => null,
          };
          if (target == null) return KeyEventResult.ignored;
          _seekTo(target);
          return KeyEventResult.handled;
        },
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(RadiusToken.sm),
            border: _focused &&
                    FocusManager.instance.highlightMode ==
                        FocusHighlightMode.traditional
                ? Border.all(color: active, width: 2)
                : null,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              double? fractionAt(double dx) {
                if (total <= 0 || constraints.maxWidth <= 0) return null;
                return (dx / constraints.maxWidth).clamp(0.0, 1.0).toDouble();
              }

              void commitAt(double dx) {
                final ratio = fractionAt(dx);
                if (ratio == null) return;
                PlatformMotion.selectionFeedback(context);
                _focusNode.requestFocus();
                _seekTo((total * ratio).round());
              }

              void previewAt(double dx) {
                final ratio = fractionAt(dx);
                if (ratio == null) return;
                setState(() => _dragFraction = ratio);
                widget.onPreviewChanged
                    ?.call(Duration(milliseconds: (total * ratio).round()));
              }

              void commitDrag() {
                final ratio = _dragFraction;
                if (ratio == null || total <= 0) return;
                PlatformMotion.selectionFeedback(context);
                _seekTo((total * ratio).round());
              }

              void cancelDrag() {
                if (_dragFraction == null) return;
                setState(() => _dragFraction = null);
                widget.onPreviewChanged?.call(null);
              }

              return Listener(
                // An accepted drag may end on a canceled pointer. Clear its
                // preview before the drag recognizer can commit that position.
                onPointerCancel: (_) => cancelDrag(),
                child: GestureDetector(
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) => commitAt(details.localPosition.dx),
                  onHorizontalDragStart: total <= 0
                      ? null
                      : (details) {
                          ++_seekGeneration;
                          _pendingPosition = null;
                          previewAt(details.localPosition.dx);
                        },
                  onHorizontalDragUpdate: total <= 0
                      ? null
                      : (details) => previewAt(details.localPosition.dx),
                  onHorizontalDragEnd: total <= 0 ? null : (_) => commitDrag(),
                  onHorizontalDragCancel: total <= 0 ? null : cancelDrag,
                  child: SizedBox(
                    height: touchTargetHeight,
                    child: widget.wave
                        ? WaveProgressTrack(
                            fraction: displayedFraction,
                            buffered: buffered,
                            playing: widget.playing && enabled,
                            dragging: dragging,
                            activeColor: active,
                            trackColor: scheme.onSurface.withValues(alpha: .10),
                            height: touchTargetHeight,
                          )
                        : Center(
                            child: AnimatedContainer(
                              duration: motion,
                              curve: Motion.standard,
                              height: trackHeight,
                              child: Stack(
                                clipBehavior: Clip.none,
                                alignment: Alignment.centerLeft,
                                children: [
                                  // 轨道
                                  Container(
                                    height: trackHeight,
                                    decoration: BoxDecoration(
                                      color: widget.trackColor ??
                                          scheme.surfaceContainerHighest
                                              .withValues(alpha: 0.55),
                                      borderRadius: BorderRadius.circular(
                                          trackHeight / 2),
                                    ),
                                  ),
                                  // 已缓冲（二级进度）
                                  if (buffered > displayedFraction)
                                    FractionallySizedBox(
                                      widthFactor: buffered,
                                      heightFactor: 1,
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.22),
                                          borderRadius: BorderRadius.circular(
                                              trackHeight / 2),
                                        ),
                                      ),
                                    ),
                                  // 已播放
                                  FractionallySizedBox(
                                    widthFactor: displayedFraction,
                                    heightFactor: 1,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        gradient: AppBrand.gradient(active),
                                        borderRadius: BorderRadius.circular(
                                            trackHeight / 2),
                                      ),
                                    ),
                                  ),
                                  if (enabled && (widget.showThumb || dragging))
                                    Positioned(
                                      left: (constraints.maxWidth *
                                              displayedFraction) -
                                          thumbSize / 2,
                                      top: (trackHeight - thumbSize) / 2,
                                      child: AnimatedContainer(
                                        duration: motion,
                                        curve: Motion.standard,
                                        width: thumbSize,
                                        height: thumbSize,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: widget.thumbColor ??
                                              scheme.onPrimary,
                                          boxShadow: [
                                            BoxShadow(
                                              color: scheme.shadow.withValues(
                                                  alpha:
                                                      dragging ? 0.36 : 0.28),
                                              blurRadius: dragging ? 6 : 4,
                                              offset: const Offset(0, 1),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 分类筛选胶囊（替代 ChoiceChip）
class GChoiceChip extends StatelessWidget {
  const GChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.mini = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool mini;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GPressScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: PlatformMotion.duration(context, Motion.fast),
        margin: const EdgeInsets.only(right: 8),
        padding: EdgeInsets.symmetric(
          horizontal: mini ? 12 : 15,
          vertical: mini ? 6 : 8,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(RadiusToken.pill),
          color: selected ? scheme.primary : scheme.surfaceContainerHigh,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: mini ? TypeScale.small : TypeScale.body,
            fontWeight: selected ? TypeScale.semibold : TypeScale.medium,
            color: selected ? scheme.onPrimary : scheme.onSurface,
          ),
        ),
      ),
    );
  }
}

/// 分段选择控件（搜索类型等场景）
class GSegmented extends StatelessWidget {
  const GSegmented({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  final List<String> items;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = PlatformMotion.duration(context, Motion.normal);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      // 选中滑块在轨道上滑动（对齐 Apple 分段控件），而不是逐项跳变底色。
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = items.length;
          if (count == 0) return const SizedBox.shrink();
          final hasBoundedWidth = constraints.hasBoundedWidth &&
              constraints.maxWidth.isFinite &&
              constraints.maxWidth > 0;

          final labels = <Widget>[
            for (var i = 0; i < count; i++)
              _GSegmentedLabel(
                label: items[i],
                selected: i == selected,
                duration: duration,
                onTap: () => onSelected(i),
                expand: hasBoundedWidth,
              ),
          ];

          // 宽度不确定时（如被 Row 包裹）退回无滑块的紧凑排列，
          // 避免用 FractionallySizedBox 触发无界宽度断言。
          if (!hasBoundedWidth) {
            return Row(mainAxisSize: MainAxisSize.min, children: labels);
          }

          final index = selected.clamp(0, count - 1);
          return Stack(
            children: [
              Positioned.fill(
                child: AnimatedAlign(
                  duration: duration,
                  curve: Motion.standard,
                  // -1 → 最左，1 → 最右；单项时居中。
                  alignment: Alignment(
                    count == 1 ? 0 : (index / (count - 1)) * 2 - 1,
                    0,
                  ),
                  child: FractionallySizedBox(
                    widthFactor: 1 / count,
                    // 必须显式撑满高度，否则 Align 下的子级高度会塌成 0。
                    heightFactor: 1,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        color: scheme.surfaceContainerHigh,
                        boxShadow: [
                          BoxShadow(
                            color: scheme.shadow.withValues(alpha: 0.16),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [for (final label in labels) Expanded(child: label)],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 分段控件的单个标签。滑块由父级统一绘制，这里只负责文字与点击。
class _GSegmentedLabel extends StatelessWidget {
  const _GSegmentedLabel({
    required this.label,
    required this.selected,
    required this.duration,
    required this.onTap,
    required this.expand,
  });

  final String label;
  final bool selected;
  final Duration duration;
  final VoidCallback onTap;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GPressScale(
      onTap: onTap,
      child: AnimatedDefaultTextStyle(
        duration: duration,
        curve: Motion.standard,
        style: Theme.of(context).textTheme.bodyMedium!.copyWith(
              fontSize: TypeScale.body,
              fontWeight: selected ? TypeScale.semibold : TypeScale.medium,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

/// 加载占位
class GLoading extends StatelessWidget {
  const GLoading({super.key, this.padding = 60});

  final double padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: padding),
      child: Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: scheme.primary,
          ),
        ),
      ),
    );
  }
}

/// 骨架屏占位块：内容加载期间代替转圈，保持版式稳定、感知更快。
/// 开启「减弱动态效果」时退化为静态色块，不做流光。
class GSkeleton extends StatefulWidget {
  const GSkeleton({
    super.key,
    this.width,
    this.height = 14,
    this.radius = RadiusToken.sm,
    this.shape = BoxShape.rectangle,
  });

  /// 圆形骨架（头像等），尺寸取 [height]。
  const GSkeleton.circle({super.key, required double size})
      : width = size,
        height = size,
        radius = 0,
        shape = BoxShape.circle;

  final double? width;
  final double height;
  final double radius;
  final BoxShape shape;

  @override
  State<GSkeleton> createState() => _GSkeletonState();
}

class _GSkeletonState extends State<GSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmer;

  @override
  void initState() {
    super.initState();
    _shimmer = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 无障碍设置变化时同步启停，避免在减弱动态效果下空转。
    if (MediaQuery.disableAnimationsOf(context)) {
      _shimmer.stop();
    } else if (!_shimmer.isAnimating) {
      _shimmer.repeat();
    }
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = glassFill(context, alpha: 0.07);
    final highlight = glassFill(context, alpha: 0.13);
    final borderRadius = widget.shape == BoxShape.circle
        ? null
        : BorderRadius.circular(widget.radius);

    if (MediaQuery.disableAnimationsOf(context)) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: base,
          shape: widget.shape,
          borderRadius: borderRadius,
        ),
      );
    }

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: AnimatedBuilder(
        animation: _shimmer,
        builder: (context, _) {
          // 流光从左到右扫过，两端留白让循环看起来连续。
          final t = _shimmer.value * 2 - 1;
          return DecoratedBox(
            decoration: BoxDecoration(
              shape: widget.shape,
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment(t - 1, 0),
                end: Alignment(t + 1, 0),
                colors: [base, highlight, base],
                stops: const [0.0, 0.5, 1.0],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 列表骨架屏：封面方块 + 两行文字，形状对齐 [GListTile] / SongRow。
class GSkeletonList extends StatelessWidget {
  const GSkeletonList({
    super.key,
    this.itemCount = 6,
    this.leadingSize = 48,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
  });

  final int itemCount;
  final double leadingSize;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < itemCount; i++)
          Padding(
            padding: padding,
            child: Row(
              children: [
                GSkeleton(
                  width: leadingSize,
                  height: leadingSize,
                  radius: RadiusToken.md,
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 宽度递减，避免整列骨架看起来像表格。
                      GSkeleton(width: 120 + (i % 3) * 46, height: 13),
                      const SizedBox(height: Space.sm),
                      GSkeleton(width: 80 + (i % 4) * 28, height: 11),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 状态切换时「弹一下」的图标。用于收藏、下载等开关型操作：
/// 图标交叉淡入 + 一次轻微过冲缩放，让操作有确定的落点反馈。
/// 开启「减弱动态效果」时退化为直接切换。
class GPopIcon extends StatefulWidget {
  const GPopIcon({
    super.key,
    required this.icon,
    required this.active,
    this.size = 22,
    this.color,
    this.activeColor,
  });

  final IconData icon;

  /// 激活态。变化时触发弹跳。
  final bool active;
  final double size;
  final Color? color;
  final Color? activeColor;

  @override
  State<GPopIcon> createState() => _GPopIconState();
}

class _GPopIconState extends State<GPopIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _pop = AnimationController(
      vsync: this,
      duration: Motion.slow,
      value: 1,
    );
    // 0 → 1 走一段过冲曲线：0.82 弹到 1.12 再回到 1。
    _scale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.82, end: 1.12), weight: 45),
      TweenSequenceItem(tween: Tween(begin: 1.12, end: 1.0), weight: 55),
    ]).animate(CurvedAnimation(parent: _pop, curve: Motion.standard));
  }

  @override
  void didUpdateWidget(GPopIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pop.value = 1;
      return;
    }
    _pop.forward(from: 0);
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = widget.active
        ? (widget.activeColor ?? scheme.primary)
        : (widget.color ?? scheme.onSurfaceVariant);
    return ScaleTransition(
      scale: _scale,
      child: AnimatedSwitcher(
        duration: PlatformMotion.duration(context, Motion.fast),
        child: Icon(
          widget.icon,
          // Key 必须区分状态，否则 AnimatedSwitcher 不会触发过渡。
          key: ValueKey('${widget.icon.codePoint}-${widget.active}'),
          size: widget.size,
          color: tint,
        ),
      ),
    );
  }
}

/// 列表项入场动画：按索引错峰淡入并轻微上浮。
/// 仅在首屏出现时播放一次，滚动复用不会重复触发。
class GListEntrance extends StatefulWidget {
  const GListEntrance({
    super.key,
    required this.index,
    required this.child,
    this.stagger = const Duration(milliseconds: 28),
    this.maxStaggeredItems = 12,
  });

  final int index;
  final Widget child;

  /// 相邻两项之间的延迟。
  final Duration stagger;

  /// 超过该数量后不再累加延迟，避免长列表末尾等待过久。
  final int maxStaggeredItems;

  @override
  State<GListEntrance> createState() => _GListEntranceState();
}

class _GListEntranceState extends State<GListEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  Timer? _startTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: Motion.slow);
    _curved = CurvedAnimation(parent: _controller, curve: Motion.standard);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        widget.index >= widget.maxStaggeredItems) {
      _startTimer?.cancel();
      _startTimer = null;
      _controller.value = 1;
      return;
    }
    if (_controller.value > 0 || _startTimer != null) return;
    final steps = widget.index.clamp(0, widget.maxStaggeredItems);
    _startTimer = Timer(widget.stagger * steps, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _startTimer?.cancel();
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.08),
          end: Offset.zero,
        ).animate(_curved),
        child: widget.child,
      ),
    );
  }
}

/// 统一的页面转场：淡入 + 轻微上浮。比 MaterialPageRoute 的默认转场更克制，
/// 且在 macOS / Windows 上不会出现移动端味道过重的整页横移。
///
/// iOS 保留系统默认的边缘返回手势体验，因此仍走 [MaterialPageRoute]。
Route<T> buildAppRoute<T>(
  BuildContext context,
  WidgetBuilder builder, {
  RouteSettings? settings,
}) {
  final platform = Theme.of(context).platform;
  if (platform == TargetPlatform.iOS) {
    return MaterialPageRoute<T>(builder: builder, settings: settings);
  }
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  return PageRouteBuilder<T>(
    settings: settings,
    transitionDuration: reduceMotion ? Duration.zero : Motion.slow,
    reverseTransitionDuration: reduceMotion ? Duration.zero : Motion.normal,
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (reduceMotion) return child;
      return _AppRouteTransition(animation: animation, child: child);
    },
  );
}

/// Keep the curve alive across route frames, including a reversal before the
/// entrance finishes. Disposing it also releases its parent status listener.
class _AppRouteTransition extends StatefulWidget {
  const _AppRouteTransition({required this.animation, required this.child});
  final Animation<double> animation;
  final Widget child;

  @override
  State<_AppRouteTransition> createState() => _AppRouteTransitionState();
}

class _AppRouteTransitionState extends State<_AppRouteTransition> {
  late CurvedAnimation _curve;

  void _createCurve() {
    _curve = CurvedAnimation(
        parent: widget.animation,
        curve: Motion.standard,
        reverseCurve: Motion.standard.flipped);
  }

  @override
  void initState() {
    super.initState();
    _createCurve();
  }

  @override
  void didUpdateWidget(_AppRouteTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      _curve.dispose();
      _createCurve();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _curve,
        child: SlideTransition(
          position:
              Tween<Offset>(begin: const Offset(0, 0.035), end: Offset.zero)
                  .animate(_curve),
          child: widget.child,
        ),
      );
}

/// 通用空状态 / 错误提示（图标 + 文字 + 可选重试按钮）
class GEmptyState extends StatelessWidget {
  const GEmptyState({
    super.key,
    required this.icon,
    required this.text,
    this.onRetry,
    this.title,
    this.actionLabel,
  });

  final IconData icon;
  final String text;
  final String? title;
  final VoidCallback? onRetry;
  final String? actionLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  scheme.primary.withValues(alpha: 0.18),
                  scheme.primary.withValues(alpha: 0.05),
                ],
              ),
              border: Border.all(color: glassHairline(context)),
            ),
            child: Icon(
              icon,
              size: 30,
              color: scheme.primary.withValues(alpha: 0.8),
            ),
          ),
          const SizedBox(height: 16),
          if (title != null) ...[
            Text(
              title!,
              style: const TextStyle(
                fontSize: TypeScale.subhead,
                fontWeight: TypeScale.semibold,
              ),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: TypeScale.body, color: scheme.onSurfaceVariant),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            GButton(label: actionLabel ?? '重试', filled: false, onTap: onRetry),
          ],
        ],
      ),
    );
  }
}
