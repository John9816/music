import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/settings/settings_controller.dart';

/// Quiet content surfaces and a bounded frosted material for floating controls.
class MusicGlassSurface extends StatelessWidget {
  const MusicGlassSurface({
    super.key,
    required this.child,
    this.radius = const BorderRadius.all(Radius.circular(28)),
    this.blur = false,
    this.tint,
    this.brightness,
  });

  final Widget child;
  final BorderRadius radius;
  final bool blur;
  final Color? tint;
  final Brightness? brightness;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = (brightness ?? scheme.brightness) == Brightness.dark;
    final settings = context.watch<SettingsController?>();
    final opaque = MediaQuery.highContrastOf(context) ||
        MediaQuery.of(context).accessibleNavigation ||
        settings?.liquidNavigation == false;
    final useBlur = blur && !opaque;
    final androidDark =
        dark && Theme.of(context).platform == TargetPlatform.android;
    final base = tint ??
        (androidDark
            ? scheme.surfaceContainer
            : dark
                ? const Color(0xFF1C2026)
                : Colors.white);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: blur
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .24 : .08),
                  blurRadius: 24,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          enabled: useBlur,
          filter: ui.ImageFilter.blur(
            sigmaX: 24,
            sigmaY: 24,
            tileMode: ui.TileMode.clamp,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  base.withValues(
                    alpha: opaque || !blur ? 1 : (dark ? .72 : .88),
                  ),
                  (androidDark
                          ? base
                          : dark
                              ? const Color(0xFF20252C)
                              : const Color(0xFFF8FAFC))
                      .withValues(
                    alpha: opaque || !blur ? 1 : (dark ? .62 : .80),
                  ),
                ],
              ),
              border: Border.all(
                color: opaque
                    ? scheme.outline
                    : blur
                        ? Colors.white.withValues(alpha: dark ? .16 : .76)
                        : scheme.outlineVariant.withValues(alpha: .18),
                width: .6,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, .14, .65, 1],
                  colors: [
                    Colors.white.withValues(
                        alpha: opaque || !blur ? 0 : (dark ? .08 : .20)),
                    Colors.transparent,
                    Colors.transparent,
                    Colors.transparent,
                  ],
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
