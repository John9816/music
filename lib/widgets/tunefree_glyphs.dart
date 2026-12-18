import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Custom vector glyphs aligned with the phone reference UI.
/// Drawn procedurally with Canvas — no third-party assets or icon fonts needed.

/// Circular audio-wave glyph used on the Discover toolbar and Search bar.
class RoamingWaveGlyph extends StatelessWidget {
  const RoamingWaveGlyph({
    super.key,
    this.size = 21,
    this.color,
  });

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolved =
        color ?? IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _RoamingWavePainter(resolved)),
    );
  }
}

class _RoamingWavePainter extends CustomPainter {
  const _RoamingWavePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size.width * 0.085).clamp(1.4, 2.2)
      ..strokeCap = StrokeCap.round;
    final center = size.center(Offset.zero);
    final radius = size.width * 0.44;
    // Outer ring with subtle top/bottom breaks matching the reference icon.
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi * 0.36,
      math.pi * 0.72,
      false,
      stroke,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      math.pi * 0.64,
      math.pi * 0.72,
      false,
      stroke,
    );
    // Three inner equalizer bars.
    final bars = [
      (dx: -0.22, halfH: 0.14),
      (dx: 0.0, halfH: 0.25),
      (dx: 0.22, halfH: 0.17),
    ];
    for (final bar in bars) {
      final x = center.dx + size.width * bar.dx;
      final h = size.height * bar.halfH;
      canvas.drawLine(
        Offset(x, center.dy - h),
        Offset(x, center.dy + h),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RoamingWavePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Rounded quote speech-bubble glyph used for the player Lyrics button.
class LyricQuoteBubbleGlyph extends StatelessWidget {
  const LyricQuoteBubbleGlyph({
    super.key,
    this.size = 24,
    this.color,
  });

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolved =
        color ?? IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _LyricQuoteBubblePainter(resolved)),
    );
  }
}

class _LyricQuoteBubblePainter extends CustomPainter {
  const _LyricQuoteBubblePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final sw = (w * 0.075).clamp(1.5, 2.2);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    // Rounded rectangular speech bubble with a small bottom-left tail.
    final left = w * 0.12;
    final top = h * 0.14;
    final right = w * 0.88;
    final bottom = h * 0.76;
    final r = w * 0.16;
    final path = Path()
      ..moveTo(left + r, top)
      ..lineTo(right - r, top)
      ..quadraticBezierTo(right, top, right, top + r)
      ..lineTo(right, bottom - r)
      ..quadraticBezierTo(right, bottom, right - r, bottom)
      ..lineTo(left + w * 0.24, bottom)
      ..lineTo(left + w * 0.08, h * 0.89)
      ..lineTo(left + w * 0.11, bottom - w * 0.01)
      ..quadraticBezierTo(left, bottom - w * 0.02, left, bottom - r)
      ..lineTo(left, top + r)
      ..quadraticBezierTo(left, top, left + r, top)
      ..close();
    canvas.drawPath(path, stroke);

    // Double closing quotation marks inside the bubble.
    void drawQuote(double cx) {
      final cy = h * 0.42;
      final dotR = w * 0.055;
      canvas.drawCircle(Offset(cx, cy), dotR, fill);
      final tail = Path()
        ..moveTo(cx + dotR * 0.7, cy + dotR * 0.3)
        ..quadraticBezierTo(
          cx + dotR * 0.5,
          cy + dotR * 2.2,
          cx - dotR * 0.7,
          cy + dotR * 2.4,
        );
      canvas.drawPath(
        tail,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = (w * 0.06).clamp(1.2, 1.8)
          ..strokeCap = StrokeCap.round,
      );
    }

    drawQuote(w * 0.41);
    drawQuote(w * 0.59);
  }

  @override
  bool shouldRepaint(covariant _LyricQuoteBubblePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Concentric-arc audio-output glyph (AirPlay Audio style) for the player tray.
class AudioOutputGlyph extends StatelessWidget {
  const AudioOutputGlyph({
    super.key,
    this.size = 24,
    this.color,
  });

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolved =
        color ?? IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _AudioOutputPainter(resolved)),
    );
  }
}

class _AudioOutputPainter extends CustomPainter {
  const _AudioOutputPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w * 0.5, h * 0.50);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.075).clamp(1.5, 2.1)
      ..strokeCap = StrokeCap.round;

    // Three concentric arcs open at the bottom.
    const startAngle = math.pi * 0.74;
    const sweepAngle = math.pi * 1.52;
    for (final factor in const [0.40, 0.27, 0.14]) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: w * factor),
        startAngle,
        sweepAngle,
        false,
        stroke,
      );
    }

    // Solid upward-pointing triangle centered beneath the arcs.
    final tri = Path()
      ..moveTo(w * 0.50, h * 0.61)
      ..lineTo(w * 0.67, h * 0.86)
      ..lineTo(w * 0.33, h * 0.86)
      ..close();
    canvas.drawPath(
      tri,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _AudioOutputPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Miniature lossless waveform icon displayed inside the player quality pill.
class QualityWaveGlyph extends StatelessWidget {
  const QualityWaveGlyph({
    super.key,
    this.size = 13,
    this.color,
  });

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolved =
        color ?? IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return SizedBox(
      width: size * 1.15,
      height: size,
      child: CustomPaint(painter: _QualityWavePainter(resolved)),
    );
  }
}

class _QualityWavePainter extends CustomPainter {
  const _QualityWavePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(size.width * 0.08, size.height * 0.56)
      ..lineTo(size.width * 0.28, size.height * 0.24)
      ..lineTo(size.width * 0.52, size.height * 0.78)
      ..lineTo(size.width * 0.76, size.height * 0.22)
      ..lineTo(size.width * 0.92, size.height * 0.56);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _QualityWavePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Framed "VIP" wordmark matching the reference profile membership badge.
class VipBadgeGlyph extends StatelessWidget {
  const VipBadgeGlyph({
    super.key,
    this.color = const Color(0xFFC8A348),
    this.fontSize = 8.5,
  });

  final Color color;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: fontSize * 2.1, height: 1, color: color),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 0.8),
            child: Text(
              'VIP',
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                color: color,
                fontSize: fontSize,
                height: 1.0,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
          ),
          Container(width: fontSize * 2.1, height: 1, color: color),
        ],
      ),
    );
  }
}
