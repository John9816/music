import 'package:flutter/material.dart';

import 'glass.dart';

/// Scale the navigator and its overlays together. A narrow desktop window
/// must still leave the desktop settings page available to undo a zoom.
class DesktopScale extends StatelessWidget {
  const DesktopScale({super.key, required this.percent, required this.child});

  final int percent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    if (platform != TargetPlatform.macOS &&
        platform != TargetPlatform.windows &&
        platform != TargetPlatform.linux) {
      return child;
    }
    final media = MediaQuery.of(context);
    final width = media.size.width;
    final compact = width < GBreakpoints.sidebar || width < media.size.height;
    final zoom =
        compact ? 1.0 : (percent / 100).clamp(.8, width / GBreakpoints.sidebar);
    final size = media.size / zoom;
    return FittedBox(
      fit: BoxFit.fill,
      child: SizedBox.fromSize(
        size: size,
        child: MediaQuery(
          data: media.copyWith(
            size: size,
            devicePixelRatio: media.devicePixelRatio * zoom,
            padding: media.padding / zoom,
            viewPadding: media.viewPadding / zoom,
            viewInsets: media.viewInsets / zoom,
            systemGestureInsets: media.systemGestureInsets / zoom,
          ),
          child: child,
        ),
      ),
    );
  }
}
