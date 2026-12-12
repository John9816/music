import 'package:flutter/material.dart';

import 'music_glass_surface.dart';

/// Scroll content extends under the dock; only its trailing padding clears it.
class FloatingDockInsets extends InheritedWidget {
  const FloatingDockInsets(
      {super.key, required this.bottom, required super.child});
  final double bottom;
  static double bottomOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<FloatingDockInsets>()
          ?.bottom ??
      0;
  @override
  bool updateShouldNotify(FloatingDockInsets oldWidget) =>
      bottom != oldWidget.bottom;
}

/// Playback and navigation share the same light-catching glass edge.
class FloatingDockSurface extends StatelessWidget {
  const FloatingDockSurface({
    super.key,
    this.surfaceKey,
    this.radius = const BorderRadius.all(Radius.circular(999)),
    required this.child,
  });
  final Key? surfaceKey;
  final Widget child;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) => MusicGlassSurface(
        key: surfaceKey,
        radius: radius,
        blur: true,
        child: child,
      );
}
