import 'package:flutter/cupertino.dart' show CupertinoIcons, CupertinoSwitch;
import 'package:flutter/material.dart';

/// Shared measurements for the two-column desktop preferences.
class DesktopSettingsControls {
  DesktopSettingsControls(BuildContext context)
      : scheme = Theme.of(context).colorScheme;

  final ColorScheme scheme;
  Color get muted => scheme.onSurfaceVariant;
  TextStyle get caption => TextStyle(
      fontSize: 12, height: 1.33, color: muted, fontWeight: FontWeight.w600);

  Widget section(String title, {String? value, bool first = false}) => Padding(
      padding: EdgeInsets.fromLTRB(14, first || value != null ? 4 : 15, 14, 8),
      child: Row(children: [
        Expanded(child: Text(title, style: caption)),
        if (value != null) Text(value, style: caption)
      ]));
  Widget group(List<Widget> rows) => Material(
      color: scheme.brightness == Brightness.dark
          ? const Color(0xff2c2c2e)
          : Colors.white,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0)
            Divider(
                height: .5,
                thickness: .5,
                indent: 14,
                color: scheme.onSurface.withValues(alpha: .075)),
          row
        ]
      ]));
  Widget row(String title, Widget trailing,
          {String? subtitle, VoidCallback? onTap, double? height}) =>
      InkWell(
          onTap: onTap,
          child: Container(
              constraints: BoxConstraints(
                  minHeight: height ?? (subtitle == null ? 42 : 52)),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              child: Row(children: [
                Expanded(
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 14,
                              height: 1.3,
                              fontWeight: FontWeight.w600)),
                      if (subtitle != null)
                        Text(subtitle,
                            style: TextStyle(
                                fontSize: 11.5, height: 1.35, color: muted))
                    ])),
                const SizedBox(width: 8),
                trailing
              ])));
  Widget toggle(String title, bool value, ValueChanged<bool> onChanged,
          {String? subtitle}) =>
      row(
          title,
          SizedBox(
              width: 64,
              height: 32,
              child: Center(
                  child: Transform.scale(
                      scaleX: 1.24,
                      scaleY: .9,
                      child: CupertinoSwitch(
                          activeTrackColor: const Color(0xff66c56b),
                          inactiveTrackColor: const Color(0xffc5c5c7),
                          value: value,
                          onChanged: onChanged)))),
          onTap: () => onChanged(!value),
          subtitle: subtitle);

  Widget menu<T extends Object>(
      String title, Map<T, String> labels, T value, ValueChanged<T> onSelected,
      {bool plain = false}) {
    final label = labels[value]!;
    return PopupMenuButton<T>(
        tooltip: title,
        initialValue: value,
        onSelected: onSelected,
        itemBuilder: (_) => [
              for (final e in labels.entries)
                CheckedPopupMenuItem(
                    value: e.key, checked: value == e.key, child: Text(e.value))
            ],
        child: plain
            ? ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: muted)))
            : Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(alpha: .06),
                    border: Border.all(
                        color: scheme.onSurface.withValues(alpha: .1),
                        width: .5),
                    borderRadius: BorderRadius.circular(18)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(label,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 8),
                  Icon(CupertinoIcons.chevron_up_chevron_down,
                      size: 12, color: muted)
                ])));
  }
}
