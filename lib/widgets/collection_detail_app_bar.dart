import 'dart:ui' show ImageFilter;
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'glass.dart';
import 'system_chrome.dart';

class CollectionDetailAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  const CollectionDetailAppBar(
      {super.key,
      this.title,
      this.onBack,
      required this.searchOpen,
      required this.onSearch,
      required this.onSort,
      this.desktopActions = const []});
  final String? title;
  final VoidCallback? onBack;
  final VoidCallback onSearch, onSort;
  final bool searchOpen;
  final List<Widget> desktopActions;
  @override
  Size get preferredSize => const Size.fromHeight(GToolbar.height);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final actions = [
      IconButton(
          icon: const Icon(CupertinoIcons.arrow_up_arrow_down, size: 20),
          tooltip: '排序',
          onPressed: onSort),
      const SizedBox(width: 8),
      IconButton(
          icon: Icon(searchOpen ? CupertinoIcons.xmark : CupertinoIcons.search,
              size: 21),
          tooltip: searchOpen ? '关闭搜索' : '搜索歌曲',
          onPressed: onSearch),
    ];
    if (MediaQuery.sizeOf(context).width >= GBreakpoints.sidebar) {
      return GAppBar(
          title: title,
          onBack: onBack,
          actions: desktopActions.isEmpty ? actions : desktopActions);
    }
    Widget glass(Widget child) => ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: DecoratedBox(
                decoration: BoxDecoration(
                    color: scheme.brightness == Brightness.dark
                        ? const Color(0x8056565B)
                        : const Color(0xBBFFFFFF),
                    borderRadius: BorderRadius.circular(32),
                    border: Border.all(
                        color: scheme.onSurface.withValues(alpha: .17),
                        width: .8)),
                child: child)));
    return GStatusBarRegion(
        background: scheme.surfaceContainerLowest,
        child: SafeArea(
            bottom: false,
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                    height: GToolbar.height,
                    child: Row(children: [
                      if (onBack != null)
                        glass(IconButton(
                            tooltip: '返回',
                            onPressed: onBack,
                            icon: const Icon(CupertinoIcons.chevron_back,
                                size: 18))),
                      const Spacer(),
                      glass(Row(
                          key: const ValueKey('collection-tools'),
                          mainAxisSize: MainAxisSize.min,
                          children: actions)),
                    ])))));
  }
}
