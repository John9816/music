import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/settings/settings_controller.dart';
import 'system_chrome.dart';

/// Fixed phone controls. A scrolling page can drive the frost with its own list.
class MobilePageToolbar extends StatelessWidget {
  const MobilePageToolbar({
    super.key,
    required this.title,
    this.leading,
    this.trailing,
    this.scrollController,
  });

  final String title;
  final Widget? leading, trailing;
  final ScrollController? scrollController;

  static double heightOf(BuildContext context) =>
      (MediaQuery.textScalerOf(context).scale(14) + 18)
          .clamp(40, double.infinity);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final settings = context.watch<SettingsController?>();
    final highContrast = MediaQuery.highContrastOf(context) ||
        MediaQuery.of(context).accessibleNavigation;
    final liquid = (settings?.liquidNavigation ?? true) && !highContrast;
    final controls = SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: SizedBox(
          width: double.infinity,
          height: heightOf(context),
          child: NavigationToolbar(
            leading: leading,
            trailing: trailing,
            middle: Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final controller = scrollController ?? PrimaryScrollController.maybeOf(context);
    final featherBase = dark ? scheme.surface : scheme.surfaceContainerLowest;
    Widget surface(BuildContext context, Widget? controls) {
      final position = controller?.positions.singleOrNull;
      final progress = controller == null
          ? 1.0
          : position != null && position.hasPixels
              ? (position.pixels / heightOf(context))
                  .clamp(0.0, 1.0)
              : 0.0;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: GSystemBarGlass(
                background: scheme.surfaceContainerLowest,
                artwork: .65 * progress,
                fadeStart: .72,
                edgeAlpha: .22,
                child: const SizedBox.expand(),
              ),
            ),
          ),
          if (liquid)
            Positioned(
              left: 0, right: 0, bottom: 0,
              height: 1 / MediaQuery.devicePixelRatioOf(context),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      stops: const [0, .35, 1],
                      colors: [
                        Colors.transparent,
                        scheme.onSurface.withValues(alpha: .06 + .11 * progress),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          controls!,
          // Soft progressive blur feather below the toolbar so scrolling cards
          // dissolve organically into the liquid glass bar without a hard seam.
          if (liquid && progress > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: -16,
              height: 16,
              child: IgnorePointer(
                child: ClipRect(
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(
                      sigmaX: 9 * progress,
                      sigmaY: 9 * progress,
                      tileMode: ui.TileMode.clamp,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            featherBase.withValues(alpha: (dark ? .14 : .18) * progress),
                            featherBase.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }

    return Material(
      type: MaterialType.transparency,
      child: controller != null && liquid
          ? ListenableBuilder(
              listenable: controller, builder: surface, child: controls)
          : surface(context, controls),
    );
  }
}
