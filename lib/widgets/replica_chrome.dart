import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'glass.dart';

/// 底栏滚动缩小状态（对标 GlassTabBarMinimizeController）：
/// 向下滚动超过阈值缩小，向上滚动或回顶部恢复。
class DockMinimize {
  DockMinimize._();
  static final ValueNotifier<bool> minimized = ValueNotifier<bool>(false);
  static double _lastPixels = 0;

  /// 纯逻辑：给定滚动位置与增量，返回是否应缩小。便于测试。
  static bool shouldMinimize({
    required double pixels,
    required double delta,
    required bool current,
  }) {
    if (pixels <= 24) return false;
    if (delta > 6 && pixels > 120) return true;
    if (delta < -6) return false;
    return current;
  }

  static bool handleScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final pixels = notification.metrics.pixels;
    final delta = pixels - _lastPixels;
    _lastPixels = pixels;
    final next =
        shouldMinimize(pixels: pixels, delta: delta, current: minimized.value);
    if (next != minimized.value) minimized.value = next;
    return false;
  }

  static void reset() {
    _lastPixels = 0;
    minimized.value = false;
  }
}

/// 大标题玻璃头（对标 GlassLargeTitle）：宋式留白大字 + 玻璃底，
/// 滚动时由外层 sliver 自然收起，这里只负责视觉。
class GlassLargeTitle extends StatelessWidget {
  const GlassLargeTitle({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 8 + topSystemInset(context), 16, 10),
      child: MusicGlassSurface(
        key: const ValueKey('glass-large-title'),
        radius: BorderRadius.circular(22),
        tint: scheme.surfaceContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (subtitle != null) ...[
                      Text(subtitle!,
                          style: TextStyle(
                              fontSize: 12,
                              letterSpacing: 2.4,
                              color: scheme.primary,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                    ],
                    Text(title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 30,
                            height: 1.15,
                            letterSpacing: -.6,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface)),
                    const SizedBox(height: 8),
                    Container(
                      width: 34,
                      height: 2.5,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        color: dark
                            ? const Color(0xFF9DB8A4)
                            : const Color(0xFF5F7A68),
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
    );
  }
}

/// 音质档位：决定波形条数与徽章配色。
enum QualityTier { standard, high, lossless, hires }

QualityTier qualityTierOf(String quality) => switch (quality) {
      'hires' => QualityTier.hires,
      'lossless' => QualityTier.lossless,
      'exhigh' || 'high' => QualityTier.high,
      _ => QualityTier.standard,
    };

extension QualityTierX on QualityTier {
  int get bars => switch (this) {
        QualityTier.standard => 2,
        QualityTier.high => 3,
        QualityTier.lossless => 4,
        QualityTier.hires => 5,
      };
  String get mark => switch (this) {
        QualityTier.standard => '128K',
        QualityTier.high => '320K',
        QualityTier.lossless => 'SQ',
        QualityTier.hires => 'Hi-Res',
      };
}

/// 音质波形徽章（对标 quality_wave + lossless_mark）：
/// 波形条数随档位增加，无损/Hi-Res 用天青/金色，播放时条高呼吸。
class QualityWaveBadge extends StatefulWidget {
  const QualityWaveBadge({
    super.key,
    required this.quality,
    required this.label,
    this.playing = false,
  });

  final String quality;
  final String label;
  final bool playing;

  @override
  State<QualityWaveBadge> createState() => _QualityWaveBadgeState();
}

class _QualityWaveBadgeState extends State<QualityWaveBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    if (widget.playing) _controller.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant QualityWaveBadge old) {
    super.didUpdateWidget(old);
    if (widget.playing && !_controller.isAnimating) {
      _controller.forward(from: 0);
    } else if (!widget.playing && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tier = qualityTierOf(widget.quality);
    final dark = scheme.brightness == Brightness.dark;
    final accent = switch (tier) {
      QualityTier.hires =>
        dark ? const Color(0xFFE3C878) : const Color(0xFF9A7B2D),
      QualityTier.lossless =>
        dark ? const Color(0xFF9DB8A4) : const Color(0xFF4E6E5D),
      _ => scheme.onSurfaceVariant,
    };
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
      key: const ValueKey('quality-wave-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: dark ? .18 : .12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withValues(alpha: .45), width: .6),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        AnimatedBuilder(
          animation: _controller,
          builder: (_, __) => CustomPaint(
            size: const Size(18, 11),
            painter: _WaveBarsPainter(
              bars: tier.bars,
              color: accent,
              phase: (widget.playing && !reduceMotion) ? _controller.value : .5,
            ),
          ),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 10.5, fontWeight: FontWeight.w600, color: accent)),
        ),
        if ((tier == QualityTier.lossless || tier == QualityTier.hires) &&
            !widget.label.contains(tier.mark)) ...[
          const SizedBox(width: 4),
          Text(tier.mark,
              style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .4,
                  color: accent)),
        ],
      ]),
      ),
    );
  }
}

class _WaveBarsPainter extends CustomPainter {
  const _WaveBarsPainter(
      {required this.bars, required this.color, required this.phase});
  final int bars;
  final Color color;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final step = size.width / 5;
    for (var i = 0; i < 5; i++) {
      final active = i < bars;
      final base = .35 + .55 * math.sin((i + 1) * 1.1).abs();
      final h = size.height *
          (active ? (base * (.75 + .45 * phase)).clamp(.2, 1.0) : .22);
      paint.color = color.withValues(alpha: active ? 1 : .28);
      final x = step * i + step / 2;
      canvas.drawLine(Offset(x, (size.height - h) / 2),
          Offset(x, (size.height + h) / 2), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveBarsPainter old) =>
      old.bars != bars || old.color != color || old.phase != phase;
}

/// 均衡器预设响应曲线（对标 TuneEqualizerPreset/Response）：
/// 把各频段增益连成平滑曲线，零线与填充一目了然。
class EqResponseCurve extends StatelessWidget {
  const EqResponseCurve({
    super.key,
    required this.gains,
    required this.minDb,
    required this.maxDb,
    this.height = 92,
  });

  final List<double> gains;
  final double minDb;
  final double maxDb;
  final double height;

  /// 纯逻辑：增益映射到 0..1 纵坐标（0=顶部）。便于测试。
  static double normalize(double gain, double minDb, double maxDb) {
    if (maxDb <= minDb) return .5;
    return (1 - (gain - minDb) / (maxDb - minDb)).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '均衡器响应曲线',
      child: SizedBox(
        key: const ValueKey('eq-response-curve'),
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _EqCurvePainter(
            gains: gains,
            minDb: minDb,
            maxDb: maxDb,
            line: scheme.primary,
            fill: scheme.primary.withValues(alpha: .16),
            grid: scheme.onSurfaceVariant.withValues(alpha: .25),
          ),
        ),
      ),
    );
  }
}

class _EqCurvePainter extends CustomPainter {
  const _EqCurvePainter({
    required this.gains,
    required this.minDb,
    required this.maxDb,
    required this.line,
    required this.fill,
    required this.grid,
  });
  final List<double> gains;
  final double minDb;
  final double maxDb;
  final Color line;
  final Color fill;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (gains.isEmpty) return;
    final zeroY = size.height * EqResponseCurve.normalize(0, minDb, maxDb);
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = .7;
    for (final f in [.25, .5, .75]) {
      canvas.drawLine(Offset(0, size.height * f),
          Offset(size.width, size.height * f), gridPaint);
    }
    canvas.drawLine(Offset(0, zeroY), Offset(size.width, zeroY),
        gridPaint..strokeWidth = 1.1);
    final points = <Offset>[
      for (var i = 0; i < gains.length; i++)
        Offset(
          gains.length == 1
              ? size.width / 2
              : size.width * i / (gains.length - 1),
          size.height * EqResponseCurve.normalize(gains[i], minDb, maxDb),
        ),
    ];
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final cur = points[i];
      final midX = (prev.dx + cur.dx) / 2;
      path.cubicTo(midX, prev.dy, midX, cur.dy, cur.dx, cur.dy);
    }
    final fillPath = Path.from(path)
      ..lineTo(size.width, zeroY)
      ..lineTo(0, zeroY)
      ..close();
    canvas.drawPath(fillPath, Paint()..color = fill);
    canvas.drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round);
    final dot = Paint()..color = line;
    for (final p in points) {
      canvas.drawCircle(p, 2.6, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _EqCurvePainter old) =>
      old.gains != gains || old.line != line;
}
