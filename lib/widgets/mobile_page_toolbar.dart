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
    this.titleWidget,
  });

  final String title;
  final Widget? titleWidget;
  final Widget? leading, trailing;
  final ScrollController? scrollController;

  static double heightOf(BuildContext context) =>
      (MediaQuery.textScalerOf(context).scale(14) + 18)
          .clamp(40, double.infinity);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
              child: titleWidget ??
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.3,
                      height: 1.52,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
            ),
          ),
        ),
      ),
    );
    final controller =
        scrollController ?? PrimaryScrollController.maybeOf(context);
    Widget surface(BuildContext context, Widget? controls) {
      final position = controller?.positions.singleOrNull;
      final progress = controller == null
          ? 1.0
          : position != null && position.hasPixels
              ? (position.pixels / heightOf(context)).clamp(0.0, 1.0)
              : 0.0;
      // Fade the filtered backdrop itself, not just its tint. Keep the controls
      // outside the mask so the title and buttons stay sharp while scrolling.
      Widget backdrop = GSystemBarGlass(
        background: scheme.surfaceContainerLowest,
        artwork: .65 * progress,
        specularEdge: false,
        child: const SizedBox.expand(),
      );
      if (liquid) {
        backdrop = ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, .62, .72, .81, .90, 1],
            colors: [
              Colors.white,
              Colors.white,
              Color(0xEDFFFFFF),
              Color(0x80FFFFFF),
              Color(0x12FFFFFF),
              Color(0x00FFFFFF)
            ],
          ).createShader(bounds),
          child: backdrop,
        );
      }
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            bottom: liquid ? -16 : 0,
            child: IgnorePointer(child: backdrop),
          ),
          controls!,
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
