import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/config/app_config.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/glass.dart';
import 'package:provider/provider.dart';

const desktopAccent = Color(0xFFEF4359);

bool usesDesktopNavigation(BuildContext context) {
  final platform = Theme.of(context).platform;
  return (platform == TargetPlatform.macOS ||
          platform == TargetPlatform.windows ||
          platform == TargetPlatform.linux) &&
      MediaQuery.sizeOf(context).width >= GBreakpoints.sidebar;
}

Color desktopPageColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF1E1E22)
        : const Color(0xFFF5F4F9);

class DesktopNavigationBar extends StatelessWidget {
  const DesktopNavigationBar({
    super.key,
    required this.title,
    required this.showSidebar,
    required this.unread,
    required this.onToggleSidebar,
    required this.onNotifications,
    required this.onSettings,
    this.onCreatePlaylist,
    this.toolbar,
    this.onBack,
    this.onForward,
  });

  final DesktopToolbarController? toolbar;
  final String title;
  final bool showSidebar;
  final int unread;
  final VoidCallback? onCreatePlaylist;
  final VoidCallback? onBack;
  final VoidCallback? onForward;
  final VoidCallback onToggleSidebar;
  final VoidCallback onNotifications;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    if (toolbar == null) return _bar(context, null);
    return ValueListenableBuilder<DesktopPageToolbar?>(
      valueListenable: toolbar!,
      builder: (context, page, _) => _bar(context, page),
    );
  }

  Widget _bar(BuildContext context, DesktopPageToolbar? page) {
    final scheme = Theme.of(context).colorScheme;
    final leading =
        !showSidebar && Theme.of(context).platform == TargetPlatform.macOS
            ? 76.0
            : 12.0;
    return ColoredBox(
      key: const ValueKey('desktop-navigation-bar'),
      color: desktopPageColor(context),
      child: SizedBox(
        height: 52,
        child: Padding(
          padding: EdgeInsets.only(left: leading, right: 15),
          child: Row(
            children: [
              if (!showSidebar)
                DesktopChromeButton(
                  icon: CupertinoIcons.sidebar_left,
                  tooltip: '展开侧栏',
                  onPressed: onToggleSidebar,
                ),
              if (page?.showBack == true) ...[
                const SizedBox(width: 2),
                DesktopActionButton(
                  icon: CupertinoIcons.chevron_left,
                  tooltip: '返回',
                  iconSize: 16,
                  onPressed: onBack,
                ),
              ] else ...[
                DesktopChromeButton(
                  icon: CupertinoIcons.chevron_left,
                  tooltip: '上一步',
                  onPressed: onBack,
                ),
                DesktopChromeButton(
                  icon: CupertinoIcons.chevron_right,
                  tooltip: '下一步',
                  onPressed: onForward,
                ),
              ],
              const SizedBox(width: 5),
              Expanded(
                child: page?.searchField ??
                    Text(
                      page?.title ?? title,
                      key: const ValueKey('desktop-navigation-title'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
              ),
              if (page != null) ...[
                page.actions,
                const SizedBox(width: 6),
              ] else if (onCreatePlaylist != null)
                Tooltip(
                  message: '新建歌单',
                  child: TextButton.icon(
                    icon: const Icon(CupertinoIcons.plus, size: 16),
                    label: const Text('新建',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600)),
                    onPressed: onCreatePlaylist,
                    style: TextButton.styleFrom(
                      backgroundColor: scheme.onSurface.withValues(alpha: .065),
                      foregroundColor: scheme.onSurface,
                      minimumSize: const Size(88, 36),
                      visualDensity: VisualDensity.standard,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                  ),
                ),
              DesktopChromeButton(
                icon: CupertinoIcons.bell,
                tooltip: '通知',
                onPressed: onNotifications,
                badge: unread > 0,
              ),
              DesktopChromeButton(
                icon: CupertinoIcons.gear_alt,
                tooltip: '设置',
                onPressed: onSettings,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DesktopChromeButton extends StatelessWidget {
  const DesktopChromeButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.badge = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool badge;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 34,
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        iconSize: 17,
        padding: EdgeInsets.zero,
        icon: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(icon),
            if (badge)
              const Positioned(
                right: -2,
                top: -1,
                child: CircleAvatar(radius: 3, backgroundColor: desktopAccent),
              ),
          ],
        ),
      ),
    );
  }
}

class DesktopBrowseHeader extends StatelessWidget {
  const DesktopBrowseHeader({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final source = settings.source;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 12, 28, 19),
      child: Row(
        children: [
          Expanded(
            child: Text(title,
                style: const TextStyle(
                    fontSize: 30, fontWeight: FontWeight.w800, height: 1.15)),
          ),
          PopupMenuButton<String>(
            tooltip: '选择音乐源',
            initialValue: source,
            onSelected: settings.setSource,
            itemBuilder: (_) => [
              for (final entry in AppConfig.browsingMusicSources.entries)
                PopupMenuItem(
                  value: entry.key,
                  child: _SourceLabel(
                    source: entry.key,
                    fallback: entry.value,
                    checked: entry.key == source,
                  ),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SourceLabel(source: source),
                  const SizedBox(width: 5),
                  Icon(CupertinoIcons.chevron_down,
                      size: 10,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceLabel extends StatelessWidget {
  const _SourceLabel({
    required this.source,
    this.fallback,
    this.checked = false,
  });

  final String source;
  final String? fallback;
  final bool checked;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (source) {
      'netease' => ('红源', desktopAccent),
      'qq' => ('绿源', const Color(0xFF58BB64)),
      'kuwo' => ('橙源', const Color(0xFFF19632)),
      _ => (fallback ?? source, const Color(0xFF828284)),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircleAvatar(radius: 3.5, backgroundColor: color),
        const SizedBox(width: 8),
        Text(label,
            style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
        if (checked) ...[
          const SizedBox(width: 12),
          const Icon(CupertinoIcons.check_mark, size: 14),
        ],
      ],
    );
  }
}

/// Each tab owns its actions so a background route can't replace the visible
/// toolbar when its data finishes loading.
class DesktopToolbarController extends ValueNotifier<DesktopPageToolbar?> {
  DesktopToolbarController() : super(null);
  @override
  void dispose() {
    value = null;
    super.dispose();
  }
}

class DesktopPageToolbar extends StatefulWidget {
  const DesktopPageToolbar({
    super.key,
    required this.actions,
    this.searchField,
    this.title = '',
    this.showBack = true,
  });

  final String title;
  final Widget actions;
  final Widget? searchField;
  final bool showBack;

  @override
  State<DesktopPageToolbar> createState() => _DesktopPageToolbarState();
}

class _DesktopPageToolbarState extends State<DesktopPageToolbar> {
  DesktopToolbarController? _host;
  DesktopPageToolbar? _published;

  @override
  Widget build(BuildContext context) {
    final host = context.read<DesktopToolbarController?>();
    if (host != null) {
      _host = host;
      final current = ModalRoute.isCurrentOf(context) ?? true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (current) {
          host.value = _published = widget;
        } else if (host.value == _published) {
          host.value = null;
        }
      });
      return const SizedBox.shrink();
    }
    return SizedBox(
        height: 52,
        child: Row(children: [
          const SizedBox(width: 12),
          if (widget.showBack)
            DesktopActionButton(
                icon: CupertinoIcons.chevron_left,
                tooltip: '返回',
                onPressed: () => Navigator.of(context).maybePop()),
          Expanded(
              child: widget.searchField ??
                  Text(widget.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis)),
          widget.actions,
          const SizedBox(width: 16),
        ]));
  }

  @override
  void dispose() {
    final host = _host;
    final published = _published;
    if (host != null && published != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (host.value == published) host.value = null;
      });
    }
    super.dispose();
  }
}

class DesktopActionButton extends StatelessWidget {
  const DesktopActionButton(
      {super.key,
      required this.icon,
      required this.tooltip,
      required this.onPressed,
      this.size = 38,
      this.iconSize = 17});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size, iconSize;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return SizedBox.square(
      dimension: size,
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: Icon(icon, size: iconSize),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          shape: const CircleBorder(),
          foregroundColor: ink,
          backgroundColor: ink.withValues(alpha: .065),
          visualDensity: VisualDensity.standard,
        ),
      ),
    );
  }
}
