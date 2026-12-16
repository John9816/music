import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/settings/settings_controller.dart';
import 'glass.dart';
import 'system_chrome.dart';

/// The compact, centered toolbar used by the phone reference screens.
class MobilePageToolbar extends StatelessWidget {
  const MobilePageToolbar({
    super.key,
    required this.title,
    this.leading,
    this.trailing,
  });

  final String title;
  final Widget? leading, trailing;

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
    final featherBase = dark ? scheme.surface : scheme.surfaceContainerLowest;
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          GSystemBarGlass(
            background: scheme.surfaceContainerLowest,
            blur: true,
            fadeStart: .76,
            edgeAlpha: .28,
            child: Padding(
              padding: EdgeInsets.only(top: topSystemInset(context)),
              child: SizedBox(
                height: heightOf(context),
                child: Stack(alignment: Alignment.center, children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 90),
                    child: Semantics(
                      header: true,
                      child: Text(title,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14,
                              height: 1.5,
                              fontWeight: FontWeight.w600)),
                    ),
                  ),
                  if (leading != null) Positioned(left: 14, child: leading!),
                  if (trailing != null) Positioned(right: 14, child: trailing!),
                ]),
              ),
            ),
          ),
          // Soft progressive blur feather below the toolbar so scrolling cards
          // dissolve organically into the liquid glass bar without a hard seam.
          if (liquid)
            Positioned(
              left: 0,
              right: 0,
              bottom: -14,
              height: 14,
              child: IgnorePointer(
                child: ClipRect(
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            featherBase.withValues(alpha: dark ? .28 : .26),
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
      ),
    );
  }
}
