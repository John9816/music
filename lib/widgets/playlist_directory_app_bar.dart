import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import 'glass.dart';
import 'system_chrome.dart';

class PlaylistDirectoryAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  const PlaylistDirectoryAppBar(
      {super.key,
      required this.title,
      required this.onBack,
      required this.action,
      this.onManage});
  final String title;
  final VoidCallback onBack;
  final Widget action;
  final VoidCallback? onManage;

  @override
  Size get preferredSize => const Size.fromHeight(GToolbar.height);

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width >= GBreakpoints.sidebar) {
      return GAppBar(title: title, onBack: onBack, actions: [
        action,
        if (onManage != null)
          IconButton(
              tooltip: '管理歌单',
              icon: const Icon(Icons.checklist_rounded),
              onPressed: onManage)
      ]);
    }
    final scheme = Theme.of(context).colorScheme;
    return GStatusBarRegion(
        background: scheme.surfaceContainerLowest,
        child: SafeArea(
            bottom: false,
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: NavigationToolbar(
                  leading: IconButton(
                      tooltip: '返回',
                      onPressed: onBack,
                      icon: const Icon(CupertinoIcons.chevron_back, size: 18)),
                  middle: Semantics(
                      header: true,
                      child: Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface))),
                  trailing: action,
                ))));
  }
}
