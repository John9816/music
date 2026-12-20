import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import 'async_cover.dart';

/// TuneFreeNext 4.3.9 artwork-detail controls, measured on the same Android phone.
/// The initial header is transparent; only the floating controls are frosted.
class ArtworkDetailToolbar extends StatelessWidget {
  const ArtworkDetailToolbar({
    super.key,
    required this.title,
    required this.titleVisible,
    required this.searchOpen,
    required this.onBack,
    required this.onSort,
    required this.onSearch,
    required this.onSearchChanged,
    this.artwork,
  });

  final String title;
  final String? artwork;
  final bool titleVisible, searchOpen;
  final VoidCallback onBack, onSort, onSearch;
  final ValueChanged<String> onSearchChanged;

  static double heightOf(BuildContext context) =>
      (MediaQuery.textScalerOf(context).scale(14) + 18)
          .clamp(40, double.infinity);

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context) ||
        MediaQuery.of(context).accessibleNavigation;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final height = heightOf(context);
    Widget button(String tooltip, IconData icon, VoidCallback action) =>
        SizedBox(
          width: 43.2,
          height: 40,
          child: IconButton(
            tooltip: tooltip,
            padding: EdgeInsets.zero,
            color: Colors.white,
            icon: Icon(icon, size: 23),
            onPressed: action,
          ),
        );
    Widget glass(Widget child, String key) => ClipRRect(
          key: ValueKey(key),
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(
                sigmaX: highContrast ? 0 : 18, sigmaY: highContrast ? 0 : 18),
            child: Material(
              color: highContrast ? const Color(0xE6000000) : Colors.white24,
              shape:
                  const StadiumBorder(side: BorderSide(color: Colors.white24)),
              child: child,
            ),
          ),
        );
    final controls = SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14.5),
        child: SizedBox(
          height: height,
          child: searchOpen
              ? Row(children: [
                  Expanded(
                    child: TextField(
                      autofocus: true,
                      onChanged: onSearchChanged,
                      style:
                          const TextStyle(color: Colors.white, fontSize: 14.3),
                      decoration: const InputDecoration(
                        prefixIcon:
                            Icon(CupertinoIcons.search, color: Colors.white70),
                        hintText: '搜索歌名、歌手或专辑',
                        hintStyle: TextStyle(color: Colors.white70),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: onSearch,
                    style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        minimumSize: const Size(43.2, 40),
                        padding: EdgeInsets.zero),
                    child: const Text('取消'),
                  ),
                ])
              : NavigationToolbar(
                  leading: glass(
                      button('返回', CupertinoIcons.chevron_back, onBack),
                      'artwork-detail-back-glass'),
                  middle: ExcludeSemantics(
                    excluding: !titleVisible,
                    child: AnimatedOpacity(
                      opacity: titleVisible ? 1 : 0,
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      child: Text(
                        title,
                        key: const ValueKey('artwork-detail-toolbar-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            height: 1.3,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  trailing: glass(
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      button('排序', CupertinoIcons.arrow_up_arrow_down, onSort),
                      const SizedBox(width: 7.4),
                      button('搜索歌曲', CupertinoIcons.search, onSearch),
                    ]),
                    'artwork-detail-actions-glass',
                  ),
                ),
        ),
      ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemStatusBarContrastEnforced: false,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Stack(clipBehavior: Clip.none, children: [
          if (titleVisible || searchOpen || highContrast)
            Positioned.fill(
              bottom: highContrast ? 0 : -18,
              child: IgnorePointer(
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) => LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0, .65, .80, 1],
                    colors: [
                      Colors.white,
                      Colors.white,
                      Colors.white,
                      highContrast ? Colors.white : Colors.transparent
                    ],
                  ).createShader(bounds),
                  child: ClipRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(
                          sigmaX: highContrast ? 0 : 18,
                          sigmaY: highContrast ? 0 : 18),
                      child: Stack(fit: StackFit.expand, children: [
                        if (artwork != null)
                          Opacity(
                            opacity: .95,
                            child: ImageFiltered(
                              imageFilter:
                                  ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                              child: OverflowBox(
                                alignment: Alignment.topCenter,
                                minWidth: MediaQuery.sizeOf(context).width,
                                maxWidth: MediaQuery.sizeOf(context).width,
                                minHeight: MediaQuery.sizeOf(context).width,
                                maxHeight: MediaQuery.sizeOf(context).width,
                                child: AsyncCover(
                                    url: artwork,
                                    size: MediaQuery.sizeOf(context).width,
                                    radius: 0),
                              ),
                            ),
                          ),
                        ColoredBox(
                            color: highContrast
                                ? Colors.black87
                                : const Color(0x10000000)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          controls,
        ]),
      ),
    );
  }
}
