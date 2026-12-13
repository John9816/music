import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../widgets/glass.dart';

/// The Android dock keeps the three main destinations available while listening.
class MobileNavigation extends StatelessWidget {
  const MobileNavigation(
      {super.key, required this.selected, required this.onSelect});

  final int selected;
  final ValueChanged<int> onSelect;
  static double heightOf(BuildContext context) => math.max(
        45.1,
        30 + MediaQuery.textScalerOf(context).scale(12) * 1.1,
      );
  static const _labels = ['探索', '资料库', '我的'];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = PlatformMotion.duration(context, Motion.tab);
    final selectedColor = legibleAccent(context);
    return SizedBox(
      key: const ValueKey('mobile-bottom-nav-surface'),
      height: heightOf(context),
      child: Stack(children: [
        Positioned(
          left: 0,
          right: 0,
          top: 2,
          height: 24,
          child: AnimatedAlign(
            duration: motion,
            curve: Motion.responsive,
            alignment: Alignment((selected - 1).toDouble(), 0),
            child: FractionallySizedBox(
              widthFactor: 1 / 3,
              child: Center(
                child: Container(
                  width: 54,
                  height: 28,
                  decoration: BoxDecoration(
                    color: selectedColor.withValues(alpha: .15),
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ),
        ),
        Row(children: [
          for (var index = 0; index < _labels.length; index++)
            Expanded(
              child: Semantics(
                button: true,
                selected: index == selected,
                label: _labels[index],
                onTap: () => onSelect(index),
                excludeSemantics: true,
                child: Tooltip(
                  message: _labels[index],
                  excludeFromSemantics: true,
                  child: GPressScale(
                    scale: .96,
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => onSelect(index),
                    child: SizedBox.expand(
                      child: Column(
                        children: [
                          const SizedBox(height: 3),
                          AnimatedScale(
                            duration: motion,
                            curve: Motion.responsive,
                            scale: index == selected ? 1.05 : 1,
                            child: CustomPaint(
                              size: const Size.square(24),
                              painter: _NavigationGlyph(
                                  index,
                                  index == selected
                                      ? selectedColor
                                      : scheme.onSurfaceVariant),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Flexible(
                            child: Text(_labels[index],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12,
                                    height: 1.1,
                                    fontWeight: index == selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: index == selected
                                        ? selectedColor
                                        : scheme.onSurfaceVariant)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}

class _NavigationGlyph extends CustomPainter {
  const _NavigationGlyph(this.index, this.color);
  final int index;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;
    canvas.scale(size.width / 24, size.height / 24);
    switch (index) {
      case 0:
        canvas.drawCircle(const Offset(12, 12), 8.5, stroke);
        canvas.drawCircle(const Offset(12, 12), 1.6, fill);
        canvas.drawArc(const Rect.fromLTWH(6.8, 6.8, 10.4, 10.4), -2.9, 1.2,
            false, stroke);
        canvas.drawArc(
            const Rect.fromLTWH(6.8, 6.8, 10.4, 10.4), .24, 1.2, false, stroke);
      case 1:
        canvas.drawRRect(
            RRect.fromRectAndRadius(const Rect.fromLTWH(4, 5, 12.5, 15),
                const Radius.circular(2.4)),
            stroke);
        canvas.drawPath(
            Path()
              ..moveTo(19.5, 7)
              ..lineTo(20.5, 17.8),
            stroke);
        canvas.drawPath(
            Path()
              ..moveTo(8, 11)
              ..lineTo(12.5, 11)
              ..moveTo(8, 14.5)
              ..lineTo(11, 14.5),
            stroke);
      case 2:
        canvas.drawCircle(const Offset(12, 8), 3.5, stroke);
        canvas.drawPath(
            Path()
              ..moveTo(4.5, 19)
              ..cubicTo(4.5, 12.3, 19.5, 12.3, 19.5, 19)
              ..lineTo(4.5, 19),
            stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _NavigationGlyph oldDelegate) =>
      oldDelegate.index != index || oldDelegate.color != color;
}
