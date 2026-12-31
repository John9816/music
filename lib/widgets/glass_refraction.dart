import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../core/theme/glass_tier.dart';

/// 液态玻璃真折射：fragment shader（shaders/liquid_glass.frag）经
/// [ui.ImageFilter.shader] 作用在 backdrop 上，玻璃边缘按圆角矩形
/// SDF 法线偏移采样背景，中心近直通，附色散/磨砂/边缘高光。
///
/// 只在 Impeller 上可用（iOS/Android/macOS）；加载失败或平台不支持时
/// [GlassBackdrop] 自动回退到调用方给的毛玻璃 filter，不崩、不闪。
/// 档位分工不变：full=真折射，reduced=毛玻璃，opaque=无 filter，
/// 帧率自动降档仍由 GlassPerformanceGovernor 驱动 tier 变化。

/// 玻璃体的折射性格：大面克制、胶囊凸镜感强、整条栏以磨砂为主。
enum GlassRefractionProfile { surface, capsule, bar }

/// 一组已解析的折射参数（逻辑像素，纯数据可单测）。
class GlassRefractionParams {
  const GlassRefractionParams({
    required this.radius,
    required this.band,
    required this.strength,
    required this.frost,
    required this.dispersion,
    required this.tint,
    required this.tintAmount,
    required this.saturation,
    required this.highlight,
  });

  /// 圆角半径（已 clamp 到短边一半）。
  final double radius;

  /// 折射边缘带宽。
  final double band;

  /// 边缘最大采样偏移。
  final double strength;

  /// 磨砂环形采样半径。
  final double frost;

  /// 色散系数（相对偏移量）。
  final double dispersion;

  final Color tint;
  final double tintAmount;
  final double saturation;

  /// 边缘高光强度。
  final double highlight;
}

/// 由档位/尺寸/主题算折射参数（纯函数）。非 full 档、尺寸过小或
/// 强度被压到 0 时返回 null，调用方回退毛玻璃。
GlassRefractionParams? resolveGlassRefractionParams({
  required GlassTier tier,
  required Size size,
  required double radius,
  required bool dark,
  required Color tint,
  GlassRefractionProfile profile = GlassRefractionProfile.surface,
  double strengthScale = 1,
  double? saturation,
}) {
  if (tier != GlassTier.full) return null;
  if (size.width < 8 || size.height < 8) return null;
  final scale = strengthScale.clamp(0.0, 1.0);
  if (scale <= 0) return null;
  final shortSide = size.shortestSide;
  final (band, strength, frost, tintAmount, highlight) = switch (profile) {
    GlassRefractionProfile.surface => (
        22.0,
        16.0,
        3.5,
        dark ? 0.16 : 0.20,
        dark ? 0.10 : 0.18,
      ),
    GlassRefractionProfile.capsule => (
        20.0,
        15.0,
        2.0,
        0.05,
        dark ? 0.14 : 0.22,
      ),
    GlassRefractionProfile.bar => (
        16.0,
        11.0,
        7.0,
        0.0,
        dark ? 0.06 : 0.10,
      ),
  };
  final clampedBand = band.clamp(0.0, shortSide / 2);
  return GlassRefractionParams(
    radius: radius.clamp(0.0, shortSide / 2),
    band: clampedBand,
    strength: (strength * scale).clamp(0.0, clampedBand * 0.9),
    frost: frost,
    dispersion: 0.06,
    tint: tint,
    tintAmount: tintAmount,
    saturation: saturation ?? (dark ? 1.32 : 1.22),
    highlight: highlight,
  );
}

/// shader 程序的全局加载器：只加载一次，失败永久回退毛玻璃。
class LiquidGlassShader {
  LiquidGlassShader._();

  static const assetPath = 'shaders/liquid_glass.frag';

  static ui.FragmentProgram? _program;
  static bool _loadStarted = false;

  /// 程序就绪后翻 true，玻璃面据此从毛玻璃切到真折射（并调浅罩层）。
  static final ValueNotifier<bool> readyListenable = ValueNotifier(false);

  static bool get isSupported => ui.ImageFilter.isShaderFilterSupported;

  static bool get isReady => _program != null && isSupported;

  static ui.FragmentProgram? get program => _program;

  /// 首次有 full 档玻璃面时触发；不支持 Impeller 时直接放弃。
  static void ensureLoaded() {
    if (_loadStarted || !isSupported) return;
    _loadStarted = true;
    ui.FragmentProgram.fromAsset(assetPath).then((program) {
      _program = program;
      readyListenable.value = true;
    }).catchError((Object _) {
      // 加载/编译失败：保持毛玻璃回退，不重试、不抛。
    });
  }

  @visibleForTesting
  static void debugReset() {
    _program = null;
    _loadStarted = false;
    readyListenable.value = false;
  }
}

/// 玻璃 backdrop：full 档且 shader 就绪时真折射，否则用
/// [fallbackFilter]（毛玻璃）。始终渲染一个 [BackdropFilter]，
/// [enabled] 为 false 时整层不生效（opaque/非玻璃面）。
class GlassBackdrop extends StatefulWidget {
  const GlassBackdrop({
    super.key,
    required this.child,
    required this.tier,
    required this.fallbackFilter,
    this.enabled = true,
    this.radius = 0,
    this.tint = Colors.white,
    this.dark = false,
    this.profile = GlassRefractionProfile.surface,
    this.strengthScale = 1,
    this.saturation,
  });

  final Widget child;
  final GlassTier tier;

  /// reduced 档与 shader 不可用时的毛玻璃 filter（调用方按档位算好）。
  final ui.ImageFilter fallbackFilter;
  final bool enabled;

  /// 玻璃体圆角半径（逻辑像素），SDF 据此弯折边缘。
  final double radius;
  final Color tint;
  final bool dark;
  final GlassRefractionProfile profile;

  /// 折射强度缩放（0..1），如系统栏按 artwork 渐入。
  final double strengthScale;
  final double? saturation;

  @override
  State<GlassBackdrop> createState() => _GlassBackdropState();
}

class _GlassBackdropState extends State<GlassBackdrop> {
  ui.FragmentShader? _shader;
  ui.ImageFilter? _shaderFilter;

  @override
  void initState() {
    super.initState();
    LiquidGlassShader.readyListenable.addListener(_onReady);
  }

  @override
  void dispose() {
    LiquidGlassShader.readyListenable.removeListener(_onReady);
    _shader?.dispose();
    super.dispose();
  }

  void _onReady() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final wantsRefraction = widget.enabled &&
        widget.tier == GlassTier.full &&
        widget.strengthScale > 0;
    if (wantsRefraction) LiquidGlassShader.ensureLoaded();
    final refract = wantsRefraction && LiquidGlassShader.isReady;
    if (refract && _shader == null) {
      _shader = LiquidGlassShader.program!.fragmentShader();
      _shaderFilter = ui.ImageFilter.shader(_shader!);
    }
    return BackdropFilter(
      enabled: widget.enabled,
      filter: refract ? _shaderFilter! : widget.fallbackFilter,
      child: refract
          ? _GlassUniformSync(
              shader: _shader!,
              tier: widget.tier,
              radius: widget.radius,
              tint: widget.tint,
              dark: widget.dark,
              profile: widget.profile,
              strengthScale: widget.strengthScale,
              saturation: widget.saturation,
              devicePixelRatio: View.of(context).devicePixelRatio,
              child: widget.child,
            )
          : widget.child,
    );
  }
}

/// paint 时把玻璃体的全局矩形与参数写进 shader uniform。
///
/// shader 的 fragCoord 是全局设备像素（实测，见 liquid_glass.frag），
/// 滚动/入场动画中位置逐帧变，build 时的位置会过期；paint 在
/// backdrop layer 光栅化之前执行，此时写 uniform 恰好赶上本帧。
class _GlassUniformSync extends SingleChildRenderObjectWidget {
  const _GlassUniformSync({
    required this.shader,
    required this.tier,
    required this.radius,
    required this.tint,
    required this.dark,
    required this.profile,
    required this.strengthScale,
    required this.saturation,
    required this.devicePixelRatio,
    required super.child,
  });

  final ui.FragmentShader shader;
  final GlassTier tier;
  final double radius;
  final Color tint;
  final bool dark;
  final GlassRefractionProfile profile;
  final double strengthScale;
  final double? saturation;
  final double devicePixelRatio;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlassUniformSync(this);

  @override
  void updateRenderObject(
      BuildContext context, _RenderGlassUniformSync renderObject) {
    renderObject.config = this;
  }
}

class _RenderGlassUniformSync extends RenderProxyBox {
  _RenderGlassUniformSync(this.config);

  _GlassUniformSync config;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (hasSize && size.width > 0 && size.height > 0) {
      final dpr = config.devicePixelRatio;
      // 全局矩形（含祖先缩放，如胶囊 AnimatedScale）。
      final rect =
          MatrixUtils.transformRect(getTransformTo(null), Offset.zero & size);
      // 参数按实际尺寸解析：滚动列表里 build 时约束可能无界。
      final p = resolveGlassRefractionParams(
        tier: config.tier,
        size: size,
        radius: config.radius,
        dark: config.dark,
        tint: config.tint,
        profile: config.profile,
        strengthScale: config.strengthScale,
        saturation: config.saturation,
      );
      // uniform 顺序与 liquid_glass.frag 声明一致；0/1 是引擎写入的
      // u_size，不要覆盖。sampler 由引擎绑定 backdrop。
      // 尺寸过小解析不出参数时写直通值（只留轻磨砂），不崩。
      config.shader
        ..setFloat(2, rect.left * dpr)
        ..setFloat(3, rect.top * dpr)
        ..setFloat(4, rect.width * dpr)
        ..setFloat(5, rect.height * dpr)
        ..setFloat(6, (p?.radius ?? 0) * dpr)
        ..setFloat(7, (p?.band ?? 1) * dpr)
        ..setFloat(8, (p?.strength ?? 0) * dpr)
        ..setFloat(9, (p?.frost ?? 4) * dpr)
        ..setFloat(10, p?.dispersion ?? 0)
        ..setFloat(11, p?.tintAmount ?? 0)
        ..setFloat(12, config.tint.r)
        ..setFloat(13, config.tint.g)
        ..setFloat(14, config.tint.b)
        ..setFloat(15, config.tint.a)
        ..setFloat(16, p?.saturation ?? 1)
        ..setFloat(17, p?.highlight ?? 0);
    }
    super.paint(context, offset);
  }
}
