import 'package:flutter/material.dart';

import '../../widgets/glass.dart' show GlassSheetSurface;

const playerCardColor = Color(0xff3a3a40);
const playerAccent = Color(0xffff375f);

Future<T?> showPlayerSheet<T>(
  BuildContext context, {
  required double fraction,
  required WidgetBuilder builder,
  String? title,
  String? closeLabel,
}) =>
    showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x99000000),
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      elevation: 0,
      builder: (sheet) {
        final size = MediaQuery.sizeOf(sheet);
        final theme = ThemeData.dark(useMaterial3: true);
        return SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Theme(
              data: theme.copyWith(
                  colorScheme: theme.colorScheme.copyWith(
                      primary: playerAccent,
                      onPrimary: Colors.white,
                      surface: const Color(0xff27272b),
                      surfaceContainerHigh: playerCardColor,
                      onSurface: Colors.white)),
              child: GlassSheetSurface(
                radius: BorderRadius.circular(28),
                tint: const Color(0xff27272b),
                brightness: Brightness.dark,
                child: SizedBox(
                    height: size.height * (size.height < 460 ? .94 : fraction),
                    width: double.infinity,
                    child: Column(children: [
                      if (title != null)
                        Padding(
                            padding: const EdgeInsets.fromLTRB(20, 10, 12, 8),
                            child: Row(children: [
                              Expanded(
                                  child: Text(title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w700))),
                              IconButton(
                                  tooltip: closeLabel ?? '关闭',
                                  onPressed: () => Navigator.pop(sheet),
                                  icon: const Icon(Icons.close_rounded)),
                            ])),
                      Expanded(child: Builder(builder: builder)),
                    ])),
              ),
            ),
          ),
        );
      },
    );

const panelMuted = Color(0xffa2a3aa);

Widget panelGroup(List<Widget> children) => Material(
    color: playerCardColor,
    borderRadius: BorderRadius.circular(16),
    clipBehavior: Clip.antiAlias,
    child: Column(children: children));

Widget panelHeading(String text, {String? value}) => SizedBox(
    height: 35,
    child: Row(children: [
      Expanded(
          child: Text(text,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
      if (value != null)
        Text(value, style: const TextStyle(fontSize: 12, color: panelMuted))
    ]));

Widget panelHeader(BuildContext context, String title, String subtitle) =>
    SizedBox(
        height: 64,
        child: Row(children: [
          Expanded(
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                Text(subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: panelMuted))
              ])),
          IconButton(
              tooltip: '关闭$title',
              onPressed: () => Navigator.pop(context),
              icon:
                  const Icon(Icons.close_rounded, size: 21, color: panelMuted))
        ]));
