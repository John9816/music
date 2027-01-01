import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/settings/settings_controller.dart';
import '../../widgets/glass.dart';
import '../home/desktop_navigation.dart';

extension on LibraryCategory {
  (IconData, Color) get style => switch (this) {
        LibraryCategory.local => (
            CupertinoIcons.folder_open,
            const Color(0xff1669ba)
          ),
        LibraryCategory.saved => (
            CupertinoIcons.bookmark,
            const Color(0xff916118)
          ),
        LibraryCategory.created => (
            CupertinoIcons.music_note_list,
            const Color(0xff1669ba)
          ),
        LibraryCategory.favorites => (
            CupertinoIcons.heart,
            const Color(0xffc52b50)
          ),
        LibraryCategory.history => (
            CupertinoIcons.clock,
            const Color(0xff575c6c)
          ),
        LibraryCategory.downloads => (
            CupertinoIcons.tray_arrow_down,
            const Color(0xff1669ba)
          ),
      };
}

class LibraryOrderView extends StatelessWidget {
  const LibraryOrderView({super.key, this.embedded = false});
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final order = settings.libraryOrder;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final background = dark ? const Color(0xff2c2c2e) : Colors.white;
    Color tint(LibraryCategory item) =>
        dark ? Color.lerp(item.style.$2, Colors.white, .43)! : item.style.$2;
    Widget preview(LibraryCategory item) => Material(
          color: background,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      color: tint(item).withValues(alpha: .25)),
                  child: Icon(item.style.$1, size: 22, color: tint(item))),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600))),
            ]),
          ),
        );
    final content = ListView(
      key: const PageStorageKey('category-order-list'),
      padding: EdgeInsets.fromLTRB(embedded ? 0 : 16, 4, embedded ? 0 : 16,
          32 + MediaQuery.paddingOf(context).bottom),
      children: [
        LayoutBuilder(builder: (_, constraints) {
          if (constraints.maxWidth < 335 ||
              MediaQuery.textScalerOf(context).scale(14) > 19) {
            return Column(children: [
              preview(order.first),
              const SizedBox(height: 10),
              preview(order[1])
            ]);
          }
          return Row(children: [
            Expanded(child: preview(order.first)),
            const SizedBox(width: 10),
            Expanded(child: preview(order[1]))
          ]);
        }),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 15, 14, 7),
          child: Text('全部分类',
              style: TextStyle(
                  fontSize: 12,
                  height: 1.33,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant)),
        ),
        Material(
          color: background,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: ReorderableListView.builder(
            primary: false,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            padding: EdgeInsets.zero,
            itemCount: order.length,
            onReorderItem: settings.moveLibraryCategory,
            itemBuilder: (context, index) {
              final item = order[index];
              return Container(
                key: ValueKey(item),
                constraints: const BoxConstraints(minHeight: 54),
                padding: const EdgeInsets.only(left: 16, right: 4),
                child: Row(children: [
                  Icon(item.style.$1, color: tint(item), size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(item.label,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w500))),
                  if (index < 2)
                    DecoratedBox(
                      decoration: BoxDecoration(
                          color: desktopAccent.withValues(alpha: .15),
                          borderRadius: BorderRadius.circular(12)),
                      child: const Padding(
                          padding:
                              EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          child: Text('首排',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: desktopAccent))),
                    ),
                  ReorderableDragStartListener(
                    key: ValueKey('category-handle-${item.name}'),
                    index: index,
                    child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: Semantics(
                            label: '拖动${item.label}调整顺序',
                            child: SizedBox.square(
                                dimension: 42,
                                child: Icon(CupertinoIcons.line_horizontal_3,
                                    size: 18,
                                    color: scheme.onSurface
                                        .withValues(alpha: .45))))),
                  ),
                ]),
              );
            },
          ),
        ),
        Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: Text('拖动手柄调整媒体库分类的顺序。',
                style:
                    TextStyle(fontSize: 11, color: scheme.onSurfaceVariant))),
      ],
    );
    if (embedded) return content;
    return Scaffold(
        appBar: AppBar(title: const Text('资料库分类顺序'), actions: [
          TextButton(
              onPressed: settings.resetLibraryOrder, child: const Text('还原'))
        ]),
        body: SafeArea(
            child: Padding(
                padding: EdgeInsets.only(
                    bottom: FloatingDockInsets.bottomOf(context)),
                child: content)));
  }
}
