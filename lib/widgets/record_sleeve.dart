import 'package:flutter/material.dart';

/// Places a record behind its cover. The cover remains square and unobscured.
class RecordSleeve extends StatelessWidget {
  const RecordSleeve({super.key, required this.size, required this.cover});

  final double size;
  final Widget cover;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: size * 1.23,
      height: size,
      child: Stack(children: [
        Positioned(
          right: 0,
          top: size * .045,
          width: size * .91,
          height: size * .91,
          child: CustomPaint(painter: _RecordGrooves(scheme.primary)),
        ),
        Positioned(left: 0, top: 0, width: size, height: size, child: cover),
      ]),
    );
  }
}

class _RecordGrooves extends CustomPainter {
  const _RecordGrooves(this.tint);

  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final bounds = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xff3a4959), Color(0xff131c28), Color(0xff293745)],
            stops: [0, .48, 1],
          ).createShader(bounds));
    final groove = Paint()
      ..color = const Color(0x356b88a3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .65;
    for (var i = 3; i < 16; i++) {
      canvas.drawCircle(center, radius * i / 16, groove);
    }
    canvas.drawArc(bounds.deflate(radius * .07), -.86, 1.17, false,
        groove..color = tint.withValues(alpha: .44));
  }

  @override
  bool shouldRepaint(covariant _RecordGrooves oldDelegate) =>
      tint != oldDelegate.tint;
}
