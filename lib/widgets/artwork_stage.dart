import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../core/theme/glass_tier.dart';

/// 播放页封面舞台渐进模糊：封面上部清晰、向下渐进模糊压暗，
/// 复刻 TuneFreeNext 5.0 player_artwork 的舞台感（自研 shader）。
/// full 档走 shader，reduced/opaque 或 shader 不可用时不渲染
/// （调用方已有渐变蒙层兜底），不崩、不闪。

class ArtworkStageParams {
  const ArtworkStageParams({
    required this.blurStart,
    required this.blurEnd,
    required this.maxRadius,
    required this.darken,
    required this.saturation,
  });

  final double blurStart;
  final double blurEnd;
  final double maxRadius;
  final double darken;
  final double saturation;
}

/// 纯函数：由档位算舞台参数，非 full 返回 null。
ArtworkStageParams? resolveArtworkStageParams({
  required GlassTier tier,
  required Size size,
}) {
  if (tier != GlassTier.full) return null;
  if (size.width < 8 || size.height < 8) return null;
  return const ArtworkStageParams(
    blurStart: 0.42,
    blurEnd: 0.92,
    maxRadius: 26,
    darken: 0.34,
    saturation: 1.18,
  );
}

class ArtworkStageShader {
  ArtworkStageShader._();

  static const assetPath = 'shaders/artwork_stage.frag';

  static ui.FragmentProgram? _program;
  static bool _loadStarted = false;
  static final ValueNotifier<bool> readyListenable = ValueNotifier(false);

  static bool get isSupported => ui.ImageFilter.isShaderFilterSupported;
  static bool get isReady => _program != null && isSupported;
  static ui.FragmentProgram? get program => _program;

  static void ensureLoaded() {
    if (_loadStarted || !isSupported) return;
    _loadStarted = true;
    ui.FragmentProgram.fromAsset(assetPath).then((program) {
      _program = program;
      readyListenable.value = true;
    }).catchError((Object _) {});
  }

  @visibleForTesting
  static void debugReset() {
    _program = null;
    _loadStarted = false;
    readyListenable.value = false;
  }
}

/// 覆盖在封面背景之上、控件之下的渐进模糊层。
class ArtworkStageBlur extends StatefulWidget {
  const ArtworkStageBlur({super.key, required this.tier});

  final GlassTier tier;

  @override
  State<ArtworkStageBlur> createState() => _ArtworkStageBlurState();
}

class _ArtworkStageBlurState extends State<ArtworkStageBlur> {
  ui.FragmentShader? _shader;
  ui.ImageFilter? _filter;

  @override
  void initState() {
    super.initState();
    ArtworkStageShader.readyListenable.addListener(_onReady);
  }

  @override
  void dispose() {
    ArtworkStageShader.readyListenable.removeListener(_onReady);
    _shader?.dispose();
    super.dispose();
  }

  void _onReady() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tier != GlassTier.full) return const SizedBox.expand();
    ArtworkStageShader.ensureLoaded();
    if (!ArtworkStageShader.isReady) return const SizedBox.expand();
    if (_shader == null) {
      _shader = ArtworkStageShader.program!.fragmentShader();
      _filter = ui.ImageFilter.shader(_shader!);
    }
    return BackdropFilter(
      filter: _filter!,
      child: _ArtworkStageUniformSync(
        shader: _shader!,
        tier: widget.tier,
        devicePixelRatio: View.of(context).devicePixelRatio,
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _ArtworkStageUniformSync extends SingleChildRenderObjectWidget {
  const _ArtworkStageUniformSync({
    required this.shader,
    required this.tier,
    required this.devicePixelRatio,
    required super.child,
  });

  final ui.FragmentShader shader;
  final GlassTier tier;
  final double devicePixelRatio;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderArtworkStageUniformSync(this);

  @override
  void updateRenderObject(
      BuildContext context, _RenderArtworkStageUniformSync renderObject) {
    renderObject.config = this;
  }
}

class _RenderArtworkStageUniformSync extends RenderProxyBox {
  _RenderArtworkStageUniformSync(this.config);

  _ArtworkStageUniformSync config;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (hasSize && size.width > 0 && size.height > 0) {
      final dpr = config.devicePixelRatio;
      final rect =
          MatrixUtils.transformRect(getTransformTo(null), Offset.zero & size);
      final p = resolveArtworkStageParams(tier: config.tier, size: size);
      // uniform 顺序与 artwork_stage.frag 一致；0/1 引擎写入 u_size。
      config.shader
        ..setFloat(2, rect.left * dpr)
        ..setFloat(3, rect.top * dpr)
        ..setFloat(4, rect.width * dpr)
        ..setFloat(5, rect.height * dpr)
        ..setFloat(6, p?.blurStart ?? 1)
        ..setFloat(7, p?.blurEnd ?? 1)
        ..setFloat(8, (p?.maxRadius ?? 0) * dpr)
        ..setFloat(9, p?.darken ?? 0)
        ..setFloat(10, p?.saturation ?? 1);
    }
    super.paint(context, offset);
  }
}
