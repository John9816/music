import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';

import '../../widgets/glass.dart';
import '../../widgets/mobile_page_toolbar.dart';
import '../../widgets/music_page_background.dart';

class PhoneSettingsPage extends StatelessWidget {
  const PhoneSettingsPage(
      {super.key,
      required this.title,
      required this.children,
      this.embedded = false});
  final String title;
  final List<Widget> children;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    if (embedded) {
      return ListView(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 32),
          children: children);
    }
    final headerHeight =
        topSystemInset(context) + MobilePageToolbar.heightOf(context);
    final insets = MediaQuery.paddingOf(context);
    return _ReferenceSettingsScope(
      child: Scaffold(
        body: MusicPageBackground(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ListView(
                padding: EdgeInsets.fromLTRB(
                  insets.left + 18,
                  headerHeight + 19.7,
                  insets.right + 18,
                  32 + FloatingDockInsets.bottomOf(context) + insets.bottom,
                ),
                children: children,
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: MobilePageToolbar(
                  title: title,
                  leading: SizedBox(
                    width: 40,
                    height: 40,
                    child: IconButton(
                      tooltip: '返回',
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.chevron_left_rounded, size: 23),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReferenceSettingsScope extends InheritedWidget {
  const _ReferenceSettingsScope({required super.child});
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ReferenceSettingsScope>() !=
      null;
  @override
  bool updateShouldNotify(_ReferenceSettingsScope oldWidget) => false;
}

class SettingsSection extends StatelessWidget {
  const SettingsSection(this.title,
      {super.key, this.first = false, this.beta = false});

  final String title;
  final bool first, beta;

  @override
  Widget build(BuildContext context) {
    final reference = _ReferenceSettingsScope.of(context);
    final label = Text(
      title,
      style: TextStyle(
        fontSize: reference ? 12 : 13,
        height: reference ? 1.3 : null,
        fontWeight: TypeScale.medium,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
    return Padding(
        padding: EdgeInsets.fromLTRB(
            reference ? 14 : 16,
            reference
                ? first
                    ? 0
                    : 18
                : 24,
            reference ? 14 : 16,
            reference ? 8 : 8),
        child: beta
            ? Row(children: [
                Expanded(child: label),
                Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: .15),
                        borderRadius: BorderRadius.circular(14)),
                    child: Text('Beta',
                        style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w600))),
              ])
            : label);
  }
}

class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final reference = _ReferenceSettingsScope.of(context);
    return MusicGlassSurface(
      radius: BorderRadius.circular(reference ? 16 : 26),
      tint: reference ? Theme.of(context).colorScheme.surfaceContainer : null,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i != children.length - 1)
              Padding(
                padding: EdgeInsets.only(
                    left: reference ? 14 : 58, right: reference ? 0 : 16),
                child: Divider(
                  height: 0.5,
                  thickness: 0.5,
                  color: glassHairline(context),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.onToggle,
    this.toggleValue,
    this.destructive = false,
    this.iconColor,
    this.fixedIconColor,
    this.iconWidget,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onToggle;
  final bool? toggleValue;
  final bool destructive;
  final Color? iconColor;
  final Widget? iconWidget;

  /// Semantic icon colors, such as favorite red, survive the neutral row style.
  final Color? fixedIconColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reference = _ReferenceSettingsScope.of(context);
    final showIcon = !reference || iconColor != null || iconWidget != null;
    final currentToggleValue = toggleValue ??
        switch (trailing) {
          SettingsSwitch(value: final value) => value,
          Switch(value: final value) => value,
          _ => null,
        };
    final isToggle = onToggle != null && currentToggleValue != null;
    final effectiveOnTap =
        isToggle ? () => onToggle!(!currentToggleValue) : onTap;

    final row = GPressScale(
      onTap: effectiveOnTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(
            minHeight: reference
                ? subtitle != null
                    ? 54.3
                    : toggleValue != null || trailing is SettingsSwitch
                        ? 53.4
                        : 45.1
                : subtitle == null
                    ? 52
                    : 64),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: reference ? 14 : 16, vertical: reference ? 8 : 10),
          child: LayoutBuilder(builder: (context, constraints) {
            final textScaler = MediaQuery.textScalerOf(context);
            final titleStyle = TextStyle(
              fontSize: reference ? 14 : 16,
              height: reference ? 1.3 : null,
              fontWeight: TypeScale.regular,
              color: destructive ? scheme.error : scheme.onSurface,
            );
            final valueStyle = TextStyle(
              fontSize: reference ? 13 : 15,
              color: scheme.onSurfaceVariant,
            );
            double textWidth(String text, TextStyle style) {
              final painter = TextPainter(
                text: TextSpan(
                  text: text,
                  style: DefaultTextStyle.of(context).style.merge(style),
                ),
                textDirection: Directionality.of(context),
                textScaler: textScaler,
                maxLines: 1,
              )..layout();
              final width = painter.width;
              painter.dispose();
              return width;
            }

            final iconWidth = iconWidget != null
                ? 34.0
                : showIcon
                ? iconColor == null
                    ? 24.0
                    : reference
                        ? 26.0
                        : 30.0
                : 0.0;
            final trailingWidth = trailing != null
                ? 64.0
                : onTap != null
                    ? 27.0
                    : 0.0;
            final textRoom = constraints.maxWidth -
                iconWidth -
                (showIcon ? 12 : 0) -
                trailingWidth;
            final stackValue = value != null &&
                (textWidth(title, titleStyle) +
                        textWidth(value!, valueStyle) +
                        12 >
                    textRoom);
            final valueText = value == null
                ? null
                : reference && onTap != null
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                            color: scheme.onSurface.withValues(alpha: .08),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: scheme.onSurface.withValues(alpha: .1),
                                width: .5)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(value!, style: valueStyle),
                          const SizedBox(width: 4),
                          Icon(Icons.unfold_more_rounded,
                              size: 15, color: scheme.onSurfaceVariant)
                        ]))
                    : Text(value!, style: valueStyle);
            return Row(
              children: [
                if (iconWidget != null)
                  SizedBox(width: iconWidth, child: iconWidget)
                else if (showIcon && iconColor != null)
                  Container(
                    width: reference ? 26 : 30,
                    height: reference ? 26 : 30,
                    decoration: BoxDecoration(
                      color: iconColor!.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      icon,
                      size: 20,
                      color: destructive
                          ? scheme.error
                          : fixedIconColor ??
                              iconColor ??
                              scheme.onSurfaceVariant,
                    ),
                  )
                else if (showIcon)
                  SizedBox(
                    width: 24,
                    child: Icon(
                      icon,
                      size: 21,
                      color: destructive
                          ? scheme.error
                          : fixedIconColor ?? scheme.onSurface,
                    ),
                  ),
                if (showIcon) const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        style: titleStyle,
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: reference ? 11.5 : 12.5,
                            height: 1.35,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (stackValue) ...[
                        const SizedBox(height: 5),
                        valueText!,
                      ],
                    ],
                  ),
                ),
                if (valueText != null && !stackValue) ...[
                  const SizedBox(width: 12),
                  valueText,
                ],
                if (trailing != null) ...[
                  const SizedBox(width: 12),
                  ExcludeFocus(excluding: isToggle, child: trailing!),
                ] else if (onTap != null && !(reference && value != null)) ...[
                  const SizedBox(width: 7),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ],
            );
          }),
        ),
      ),
    );
    if (!isToggle) return row;
    return Semantics(
      label: title,
      hint: subtitle,
      toggled: currentToggleValue,
      enabled: effectiveOnTap != null,
      onTap: effectiveOnTap,
      child: ExcludeSemantics(child: row),
    );
  }
}

class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    if (_ReferenceSettingsScope.of(context)) {
      return Transform.scale(
          scale: 45.7 / 51,
          alignment: Alignment.centerRight,
          child: CupertinoSwitch(
              value: value,
              onChanged: onChanged,
              activeTrackColor: const Color(0xFF27CE52)));
    }
    if (platform == TargetPlatform.android || platform == TargetPlatform.iOS) {
      return CupertinoSwitch(
        value: value,
        onChanged: onChanged,
        activeTrackColor: Theme.of(context).colorScheme.primary,
      );
    }
    return Switch.adaptive(
      value: value,
      onChanged: onChanged,
      activeTrackColor: Theme.of(context).colorScheme.primary,
    );
  }
}

Future<T?> showSettingsPicker<T>(
  BuildContext context, {
  required String title,
  required T current,
  required List<({T value, String label, String? detail})> options,
}) {
  final isDesktop = MediaQuery.sizeOf(context).width >= GBreakpoints.sidebar;

  if (isDesktop) {
    return showDialog<T>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: GlassSheetSurface(
          radius: BorderRadius.circular(28),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
                  child: Text(title,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: TypeScale.semibold)),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final option in options)
                          GListTile(
                            selected: option.value == current,
                            title: Text(option.label),
                            subtitle: option.detail != null
                                ? Text(option.detail!)
                                : null,
                            trailing: option.value == current
                                ? const Icon(Icons.check_rounded, size: 19)
                                : null,
                            onTap: () =>
                                Navigator.of(dialogContext).pop(option.value),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (sheetContext) => GlassSheetSurface(
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  title,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: TypeScale.semibold),
                ),
              ),
              for (final option in options)
                GListTile(
                  selected: option.value == current,
                  title: Text(option.label),
                  subtitle: option.detail != null ? Text(option.detail!) : null,
                  trailing: option.value == current
                      ? const Icon(Icons.check_rounded, size: 19)
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(option.value),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    ),
  );
}
