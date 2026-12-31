import 'dart:math' as math;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../widgets/glass.dart';

/// The Android dock keeps the three main destinations available while listening.
class MobileNavigation extends StatelessWidget {
  const MobileNavigation({
    super.key,
    required this.selected,
    required this.onSelect,
    this.unreadNotifications = 0,
    this.minimized = false,
  });

  final int selected;
  final ValueChanged<int> onSelect;
  final int unreadNotifications;
  final bool minimized;
  static double heightOf(BuildContext context) => math.max(
        MediaQuery.highContrastOf(context) ||
                MediaQuery.accessibleNavigationOf(context)
            ? kMinInteractiveDimension
            : 45.1,
        33 + MediaQuery.textScalerOf(context).scale(11) * 1.1,
      );
  static const _labels = ['探索', '资料库', '我的'];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = PlatformMotion.duration(context, Motion.tab);
    final highContrast = MediaQuery.highContrastOf(context);
    final selectedColor = highContrast ? scheme.onSurface : scheme.primary;
    final inactiveInk = highContrast
        ? scheme.onSurface
        : scheme.brightness == Brightness.light
            ? const Color(0xFF999999)
            : Color.lerp(scheme.onSurface, scheme.onSurfaceVariant, .55)!;
    final cutoutColor = scheme.brightness == Brightness.dark
        ? const Color(0xFF1C1C1E)
        : scheme.surface;
    final tier = glassTierOf(context);
    final dark = scheme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedContainer(
      key: const ValueKey('mobile-bottom-nav-surface'),
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      height: minimized ? heightOf(context) * .72 : heightOf(context),
      child: Row(children: [
        for (var index = 0; index < _labels.length; index++)
          Expanded(
            child: Semantics(
              button: true,
              selected: index == selected,
              label: _labels[index],
              hint: index == 2 && unreadNotifications > 0
                  ? '有$unreadNotifications条未读通知'
                  : null,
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
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // 选中态透镜：full 档胶囊真折射（边缘掰弯底栏
                        // 背景）+ 渐变光泽；降级档只留平色，opaque 不画。
                        // 只有选中胶囊挂 backdrop，避免三份折射开销。
                        if (tier != GlassTier.opaque)
                          AnimatedScale(
                            duration: motion,
                            curve: Motion.responsive,
                            scale: index == selected ? 1 : .82,
                            child: AnimatedOpacity(
                              duration: motion,
                              opacity: index == selected ? 1 : 0,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: index != selected
                                    ? _capsule(context, scheme, tier, dark)
                                    : GlassBackdrop(
                                        tier: tier,
                                        profile: GlassRefractionProfile.capsule,
                                        radius: 999,
                                        tint: scheme.primary,
                                        dark: dark,
                                        fallbackFilter: ui.ImageFilter.blur(
                                          sigmaX: 8,
                                          sigmaY: 8,
                                          tileMode: ui.TileMode.clamp,
                                        ),
                                        child: _capsule(
                                            context, scheme, tier, dark),
                                      ),
                              ),
                            ),
                          ),
                        Column(
                          children: [
                            const SizedBox(height: 5),
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                AnimatedScale(
                                  duration: motion,
                                  curve: Motion.responsive,
                                  scale: index == selected ? 1 : .93,
                                  child: CustomPaint(
                                    size: const Size.square(22),
                                    painter: _NavigationGlyph(
                                      index,
                                      index == selected
                                          ? selectedColor
                                          : inactiveInk,
                                      selected: index == selected,
                                      cutoutColor: cutoutColor,
                                    ),
                                  ),
                                ),
                                if (index == 2 && unreadNotifications > 0)
                                  Positioned(
                                    right: -10,
                                    top: -5,
                                    child: Container(
                                      key: const ValueKey(
                                          'mobile-nav-notifications-badge'),
                                      constraints: const BoxConstraints(
                                        minWidth: 16,
                                        minHeight: 16,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 4, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFF3B30),
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      child: Center(
                                        child: Text(
                                          unreadNotifications > 99
                                              ? '99+'
                                              : '$unreadNotifications',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 9.5,
                                            height: 1.05,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            SizedBox(height: minimized ? 0 : 3),
                            Flexible(
                              child: AnimatedOpacity(
                                duration: const Duration(milliseconds: 200),
                                opacity: minimized ? 0 : 1,
                                child: Text(_labels[index],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 11,
                                        height: 1.1,
                                        fontWeight: index == selected
                                            ? FontWeight.w700
                                            : FontWeight.w400,
                                        color: index == selected
                                            ? selectedColor
                                            : inactiveInk)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _capsule(
      BuildContext context, ColorScheme scheme, GlassTier tier, bool dark) {
    return Container(
      width: 68,
      height: heightOf(context) - 7,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: tier == GlassTier.full
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: dark ? .16 : .38),
                  scheme.primary.withValues(alpha: dark ? .22 : .14),
                  scheme.primary.withValues(alpha: dark ? .10 : .07),
                ],
              )
            : null,
        color: tier == GlassTier.reduced
            ? scheme.primary.withValues(alpha: dark ? .18 : .12)
            : null,
        border: Border.all(
          color: Colors.white.withValues(alpha: dark ? .18 : .65),
          width: .6,
        ),
      ),
    );
  }
}

class _NavigationGlyph extends CustomPainter {
  const _NavigationGlyph(
    this.index,
    this.color, {
    required this.selected,
    required this.cutoutColor,
  });
  final int index;
  final Color color;
  final bool selected;
  final Color cutoutColor;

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
        canvas.drawCircle(const Offset(12, 12), 9.5, selected ? fill : stroke);
        final needle = Path()
          ..moveTo(16, 7)
          ..lineTo(13.5, 13.5)
          ..lineTo(7, 16)
          ..lineTo(10, 10)
          ..close();
        canvas.drawPath(
            needle, selected ? (Paint()..color = cutoutColor) : stroke);
      case 1:
        canvas.drawLine(const Offset(7, 2), const Offset(17, 2), stroke);
        canvas.drawLine(const Offset(5, 5), const Offset(19, 5), stroke);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                const Rect.fromLTWH(4, 8, 16, 14), const Radius.circular(2.4)),
            selected ? fill : stroke);
        final note = selected
            ? (Paint()
              ..color = cutoutColor
              ..strokeWidth = 1.7
              ..strokeCap = StrokeCap.round)
            : stroke;
        canvas.drawCircle(
            const Offset(10, 17), 1.5, note..style = PaintingStyle.fill);
        canvas.drawPath(
            Path()
              ..moveTo(11.5, 17)
              ..lineTo(11.5, 12)
              ..lineTo(15, 11),
            note..style = PaintingStyle.stroke);
      case 2:
        canvas.drawCircle(const Offset(12, 7), 4, selected ? fill : stroke);
        canvas.drawPath(
            Path()
              ..moveTo(4, 21)
              ..cubicTo(3, 12, 21, 12, 20, 21)
              ..lineTo(4, 21)
              ..close(),
            selected ? fill : stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _NavigationGlyph oldDelegate) =>
      oldDelegate.index != index ||
      oldDelegate.color != color ||
      oldDelegate.selected != selected ||
      oldDelegate.cutoutColor != cutoutColor;
}
