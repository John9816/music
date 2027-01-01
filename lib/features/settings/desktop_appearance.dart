import 'package:flutter/cupertino.dart' show CupertinoIcons, CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/settings/settings_controller.dart';
import '../home/desktop_navigation.dart';

class DesktopAppearance extends StatelessWidget {
  const DesktopAppearance({super.key, required this.onOrder});
  final VoidCallback onOrder;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final card = dark ? const Color(0xff2c2c2e) : Colors.white;
    const modes = {'system': '跟随系统', 'light': '浅色', 'dark': '深色'};
    Widget label(String text, {bool first = false}) => Padding(
        padding: EdgeInsets.fromLTRB(14, first ? 4 : 15, 14, 8),
        child: Text(text,
            style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: 12,
                height: 1.33,
                fontWeight: FontWeight.w600)));
    Widget row(String title,
            {Widget? trailing,
            String? subtitle,
            Widget? leading,
            double height = 42,
            VoidCallback? onTap}) =>
        InkWell(
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: height),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            child: Row(children: [
              if (leading != null) ...[leading, const SizedBox(width: 10)],
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 14,
                            height: 1.3,
                            fontWeight: FontWeight.w600)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle,
                          style: TextStyle(
                              fontSize: 11,
                              height: 1.35,
                              color: scheme.onSurfaceVariant)),
                    ],
                  ])),
              const SizedBox(width: 6),
              if (trailing != null) trailing,
              if (onTap != null) ...[
                const SizedBox(width: 8),
                Icon(CupertinoIcons.chevron_right,
                    size: 12, color: scheme.onSurface.withValues(alpha: .4))
              ],
            ]),
          ),
        );
    final divider = Divider(
        height: .5,
        thickness: .5,
        indent: 14,
        color: scheme.onSurface.withValues(alpha: .075));
    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      label('常规', first: true),
      Material(
          color: card,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            row('深浅模式',
                trailing: PopupMenuButton<String>(
                  tooltip: '深浅模式',
                  initialValue: settings.themeModeId,
                  onSelected: settings.setThemeMode,
                  itemBuilder: (_) => [
                    for (final mode in modes.entries)
                      CheckedPopupMenuItem(
                          value: mode.key,
                          checked: mode.key == settings.themeModeId,
                          child: Text(mode.value))
                  ],
                  child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                          color: scheme.onSurface.withValues(alpha: .06),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                              color: scheme.onSurface.withValues(alpha: .1),
                              width: .5)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(modes[settings.themeModeId] ?? '跟随系统',
                            style: const TextStyle(
                                fontSize: 13,
                                height: 1.3,
                                fontWeight: FontWeight.w600)),
                        const SizedBox(width: 8),
                        Icon(CupertinoIcons.chevron_up_chevron_down,
                            size: 12, color: scheme.onSurfaceVariant),
                      ])),
                )),
            divider,
            row('界面缩放',
                trailing: Text('${settings.desktopScale}%',
                    style: TextStyle(
                        fontSize: 13, color: scheme.onSurfaceVariant)),
                onTap: () => showDesktopScalePicker(context, settings)),
            divider,
            row('减弱动态效果',
                subtitle: '减少页面转场和持续动画',
                height: 51,
                trailing: SizedBox(
                    width: 64,
                    child: Center(
                        child: Transform.scale(
                            scaleX: 1.24,
                            scaleY: .9,
                            child: CupertinoSwitch(
                                activeTrackColor: const Color(0xff66c56b),
                                value: settings.reduceMotion,
                                onChanged: settings.setReduceMotion))))),
          ])),
      label('资料库'),
      Material(
          color: card,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: row('资料库分类顺序',
              height: 58,
              subtitle: '${settings.libraryOrder.first.label}优先',
              onTap: onOrder,
              leading: SizedBox(
                  width: 64,
                  height: 44,
                  child: Stack(children: [
                    for (final (offset, angle, name) in const [
                      (0.0, -.09, 'morning'),
                      (23.0, .07, 'moon')
                    ])
                      Positioned(
                          left: offset,
                          top: 2,
                          child: Transform.rotate(
                              angle: angle,
                              child: ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: Image.asset('assets/browse/$name.webp',
                                      width: 40,
                                      height: 40,
                                      fit: BoxFit.cover)))),
                  ])))),
    ]);
  }
}

Future<void> showDesktopScalePicker(
    BuildContext context, SettingsController settings) async {
  var value = settings.desktopScale;
  final selection = await showModalBottomSheet<int>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 420),
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x520d0c16),
    elevation: 0,
    builder: (context) => StatefulBuilder(builder: (context, update) {
      final scheme = Theme.of(context).colorScheme;
      final dark = scheme.brightness == Brightness.dark;
      final buttonStyle = TextButton.styleFrom(
          foregroundColor: scheme.onSurface,
          backgroundColor: scheme.onSurface.withValues(alpha: .065),
          minimumSize: const Size.fromHeight(48),
          visualDensity: VisualDensity.standard,
          textStyle: Theme.of(context)
              .textTheme
              .labelLarge
              ?.copyWith(fontSize: 15, fontWeight: FontWeight.w700));
      return SafeArea(
          minimum: const EdgeInsets.symmetric(vertical: 8),
          child: Material(
              key: const ValueKey('desktop-scale-sheet'),
              color: dark ? const Color(0xff1c1c1e) : const Color(0xfff0f0f5),
              borderRadius: BorderRadius.circular(34),
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(
                        height: 44,
                        child: Row(children: [
                          const Expanded(
                              child: Text('界面缩放',
                                  style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700))),
                          IconButton(
                              tooltip: '关闭界面缩放',
                              onPressed: () => Navigator.pop(context),
                              style: IconButton.styleFrom(
                                  backgroundColor:
                                      scheme.onSurface.withValues(alpha: .065),
                                  minimumSize: const Size.square(34)),
                              icon: const Icon(CupertinoIcons.xmark, size: 14)),
                          const SizedBox(width: 5),
                        ])),
                    const SizedBox(height: 16),
                    Material(
                        color: dark ? const Color(0xff2c2c2e) : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                            child: Column(children: [
                              Row(children: [
                                const Expanded(
                                    child: Text('缩放比例',
                                        style: TextStyle(
                                            fontSize: 14, height: 1.4))),
                                Text('$value%',
                                    style: TextStyle(
                                        fontSize: 13,
                                        color: scheme.onSurfaceVariant))
                              ]),
                              SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                      activeTrackColor: desktopAccent,
                                      inactiveTrackColor: scheme.onSurface
                                          .withValues(alpha: .07),
                                      thumbColor: Colors.white,
                                      trackHeight: 4,
                                      thumbShape: const RoundSliderThumbShape(
                                          enabledThumbRadius: 11,
                                          elevation: 3)),
                                  child: Slider(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 13, vertical: 10),
                                    value: value.toDouble(),
                                    min: SettingsController.minDesktopScale
                                        .toDouble(),
                                    max: SettingsController.maxDesktopScale
                                        .toDouble(),
                                    semanticFormatterCallback: (v) =>
                                        '${v.round()}%',
                                    onChanged: (v) =>
                                        update(() => value = v.round()),
                                  )),
                            ]))),
                    const SizedBox(height: 16),
                    TextButton(
                        style: buttonStyle.copyWith(
                            backgroundColor: WidgetStatePropertyAll(
                                dark ? Colors.white : const Color(0xff15141b)),
                            foregroundColor: WidgetStatePropertyAll(
                                dark ? Colors.black : Colors.white)),
                        onPressed: () => Navigator.pop(context, value),
                        child: const Text('应用')),
                    const SizedBox(height: 10),
                    TextButton(
                        style: buttonStyle,
                        onPressed: value == 100
                            ? null
                            : () => update(() => value = 100),
                        child: const Text('恢复 100%')),
                  ]))));
    }),
  );
  if (selection != null && context.mounted) {
    await settings.setDesktopScale(selection);
  }
}
