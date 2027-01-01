import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

/// Opens against the button, even when the page is in a nested navigator.
Future<T?> showDesktopActionMenu<T>({
  required BuildContext anchor,
  required List<PopupMenuEntry<T>> items,
  double width = 208,
  bool alignEnd = false,
}) {
  final overlay = Navigator.of(anchor, rootNavigator: true)
      .overlay!
      .context
      .findRenderObject()! as RenderBox;
  final box = anchor.findRenderObject()! as RenderBox;
  final rect = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  final scheme = Theme.of(anchor).colorScheme;
  final left = alignEnd ? rect.right - width : rect.center.dx - width / 2;
  return showMenu<T>(
    context: anchor,
    useRootNavigator: true,
    position: RelativeRect.fromSize(
        Rect.fromLTWH(
            left,
            alignEnd ? rect.top + 5 : rect.center.dy - (width == 208 ? 20 : 22),
            width,
            0),
        overlay.size),
    constraints: BoxConstraints.tightFor(width: width),
    elevation: 3,
    color: Colors.transparent,
    clipBehavior: Clip.antiAlias,
    shadowColor: Colors.black26,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(30),
        side: BorderSide(
            color: scheme.onSurface.withValues(alpha: .16), width: .5)),
    menuPadding: EdgeInsets.zero,
    items: [_DesktopMenuSurface<T>(items)],
  );
}

/// Keep a single blur layer behind all rows. The host menu still supplies
/// keyboard traversal, dismissal, scrolling and screen-edge positioning.
class _DesktopMenuSurface<T> extends PopupMenuEntry<T> {
  const _DesktopMenuSurface(this.items);
  final List<PopupMenuEntry<T>> items;
  static const padding = EdgeInsets.symmetric(vertical: 11, horizontal: 12);

  @override
  double get height =>
      items.fold(padding.vertical, (sum, item) => sum + item.height);

  @override
  bool represents(T? value) => items.any((item) => item.represents(value));

  @override
  State<_DesktopMenuSurface<T>> createState() => _DesktopMenuSurfaceState<T>();
}

class _DesktopMenuSurfaceState<T> extends State<_DesktopMenuSurface<T>> {
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final tint = dark ? const Color(0xff323236) : const Color(0xffffffff);
    return BackdropFilter(
      enabled: !highContrast,
      filter: ImageFilter.blur(sigmaX: 11, sigmaY: 11),
      child: ColoredBox(
        color: tint.withValues(
            alpha: highContrast
                ? 1
                : dark
                    ? .82
                    : .72),
        child: Padding(
          padding: _DesktopMenuSurface.padding,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: widget.items),
        ),
      ),
    );
  }
}

/// Clip the Material ink as well as the child when hovering with a mouse.
class DesktopMenuItem<T> extends PopupMenuItem<T> {
  const DesktopMenuItem(
      {super.key,
      required super.value,
      required super.child,
      required super.height,
      super.enabled,
      super.padding});

  @override
  PopupMenuItemState<T, DesktopMenuItem<T>> createState() =>
      _DesktopMenuItemState<T>();
}

class _DesktopMenuItemState<T>
    extends PopupMenuItemState<T, DesktopMenuItem<T>> {
  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(19),
        clipBehavior: Clip.antiAlias,
        child: super.build(context),
      );
}

PopupMenuItem<T> desktopMenuItem<T>(T value, String label, IconData? icon,
    {bool destructive = false,
    bool enabled = true,
    bool? ascending,
    bool compact = false}) {
  final color = !enabled
      ? const Color(0xff99999e)
      : destructive
          ? const Color(0xffff3b30)
          : null;
  return DesktopMenuItem<T>(
    value: value,
    enabled: enabled,
    height: compact ? 38 : 44,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: Row(children: [
      SizedBox(
          width: 22,
          child: icon == null ? null : Icon(icon, size: 18, color: color)),
      const SizedBox(width: 10),
      Expanded(
          child: Text(label,
              style: TextStyle(
                  fontSize: compact ? 15 : 17,
                  fontWeight: FontWeight.w500,
                  color: color))),
      if (ascending != null)
        Icon(ascending ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down,
            size: 15),
    ]),
  );
}

class DesktopMoreButton<T> extends StatelessWidget {
  const DesktopMoreButton(
      {super.key,
      required this.items,
      required this.onSelected,
      this.tooltip = '更多',
      this.width = 196,
      this.size = 40});
  final List<PopupMenuEntry<T>> items;
  final ValueChanged<T> onSelected;
  final String tooltip;
  final double width, size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: IconButton(
          tooltip: tooltip,
          padding: EdgeInsets.zero,
          icon: const Icon(CupertinoIcons.ellipsis, size: 17),
          onPressed: items.isEmpty
              ? null
              : () async {
                  final value = await showDesktopActionMenu<T>(
                      anchor: context, items: items, width: width);
                  if (context.mounted && value != null) onSelected(value);
                },
        ),
      );
}
