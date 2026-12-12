import 'package:flutter/material.dart';

/// Static ambient light gives the floating controls a quiet, consistent backdrop.
class MusicPageBackground extends StatelessWidget {
  const MusicPageBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accessible = MediaQuery.highContrastOf(context);
    final android = Theme.of(context).platform == TargetPlatform.android;
    final surface = Theme.of(context).colorScheme.surfaceContainerLowest;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: surface,
        gradient: accessible || android
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                stops: const [0, .48, 1],
                colors: dark
                    ? const [
                        Color(0xFF202D43),
                        Color(0xFF131E30),
                        Color(0xFF0D1421)
                      ]
                    : const [
                        Color(0xFFF1F5FA),
                        Color(0xFFE9E5F5),
                        Color(0xFFF6F9FC)
                      ],
              ),
      ),
      child: child,
    );
  }
}
