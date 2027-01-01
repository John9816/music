import 'package:flutter/material.dart';

import '../home/desktop_navigation.dart';

Future<String?> showCreatePlaylistDialog(BuildContext context) =>
    showDialog<String>(
      context: context,
      barrierColor:
          usesDesktopNavigation(context) ? const Color(0x33000000) : null,
      builder: (_) => const CreatePlaylistDialog(),
    );

/// Returns a non-empty playlist name; the caller owns the server request.
class CreatePlaylistDialog extends StatefulWidget {
  const CreatePlaylistDialog({super.key});

  @override
  State<CreatePlaylistDialog> createState() => _CreatePlaylistDialogState();
}

class _CreatePlaylistDialogState extends State<CreatePlaylistDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    if (usesDesktopNavigation(context)) return _desktopDialog();
    final line = scheme.onSurface.withValues(alpha: .15);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(7),
      borderSide: BorderSide(color: line, width: .5),
    );
    return Dialog(
      constraints: const BoxConstraints.tightFor(width: 280),
      insetPadding: const EdgeInsets.all(20),
      backgroundColor: dark ? const Color(0xff282828) : scheme.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 18),
          const Text('新建歌单',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: TextField(
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.done,
              style: const TextStyle(fontSize: 17),
              decoration: InputDecoration(
                filled: true,
                fillColor:
                    dark ? const Color(0xff151515) : scheme.surfaceContainerLow,
                hintText: '给歌单起个名字',
                hintStyle:
                    TextStyle(color: scheme.onSurface.withValues(alpha: .36)),
                enabledBorder: border,
                focusedBorder: border,
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
          ),
          Divider(color: line, height: .5, thickness: .5),
          IntrinsicHeight(
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                Expanded(
                    child: TextButton(
                  style: TextButton.styleFrom(
                      foregroundColor: scheme.onSurfaceVariant,
                      textStyle: const TextStyle(fontSize: 17)),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                )),
                VerticalDivider(color: line, width: .5, thickness: .5),
                Expanded(
                    child: TextButton(
                  style: TextButton.styleFrom(
                      textStyle: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w600)),
                  onPressed: _controller.text.trim().isEmpty ? null : _submit,
                  child: const Text('创建歌单'),
                )),
              ])),
        ]),
      ),
    );
  }

  Widget _desktopDialog() {
    final enabled = _controller.text.trim().isNotEmpty;
    return DesktopPlaylistDialog(
      title: '新建歌单',
      confirmLabel: '创建歌单',
      onConfirm: enabled ? _submit : null,
      child: DesktopPlaylistField(
        controller: _controller,
        hint: '给歌单起个名字',
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
      ),
    );
  }
}

Future<bool> confirmPlaylistAction(
  BuildContext context, {
  required String title,
  required String content,
  required String confirmLabel,
  bool destructive = true,
}) async {
  final desktop = usesDesktopNavigation(context);
  return await showDialog<bool>(
        context: context,
        barrierColor: desktop ? const Color(0x33000000) : null,
        builder: (ctx) => desktop
            ? DesktopPlaylistDialog(
                title: title,
                confirmLabel: confirmLabel,
                destructive: destructive,
                onConfirm: () => Navigator.pop(ctx, true),
                child: Text(content,
                    style: TextStyle(
                        fontSize: 14,
                        height: 1.45,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
              )
            : AlertDialog(
                title: Text(title),
                content: Text(content),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消')),
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(confirmLabel)),
                ],
              ),
      ) ??
      false;
}

class DesktopPlaylistDialog extends StatelessWidget {
  const DesktopPlaylistDialog(
      {super.key,
      required this.title,
      required this.confirmLabel,
      required this.onConfirm,
      required this.child,
      this.destructive = false});
  final String title, confirmLabel;
  final VoidCallback? onConfirm;
  final Widget child;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final neutral = scheme.onSurface.withValues(alpha: .13);
    Widget action(String label, VoidCallback? onTap, {bool primary = false}) {
      return Expanded(
          child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.standard,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          backgroundColor: primary
              ? (destructive
                  ? const Color(0xffff3b30)
                  : const Color(0xffff2d55))
              : neutral,
          disabledBackgroundColor: neutral,
          foregroundColor: primary ? Colors.white : scheme.onSurface,
          disabledForegroundColor: scheme.onSurface.withValues(alpha: .28),
          shape: const StadiumBorder(),
          textStyle: Theme.of(context)
              .textTheme
              .labelLarge
              ?.copyWith(fontSize: 16.5, fontWeight: FontWeight.w600),
        ),
        child: Text(label, textAlign: TextAlign.center),
      ));
    }

    return Dialog(
      constraints: const BoxConstraints.tightFor(width: 320),
      elevation: 3,
      shadowColor: Colors.black26,
      backgroundColor: scheme.brightness == Brightness.dark
          ? const Color(0xff353538)
          : const Color(0xffe1e1e6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(34),
        side: BorderSide(color: scheme.outlineVariant, width: .5),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
              padding: const EdgeInsets.only(left: 14, right: 14),
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 17,
                      height: 20 / 17,
                      fontWeight: FontWeight.w700))),
          const SizedBox(height: 10),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: child),
          const SizedBox(height: 20),
          Row(children: [
            action('取消', () => Navigator.of(context).pop()),
            const SizedBox(width: 8),
            action(confirmLabel, onConfirm, primary: true),
          ]),
        ]),
      ),
    );
  }
}

class DesktopPlaylistField extends StatefulWidget {
  const DesktopPlaylistField(
      {super.key,
      required this.controller,
      required this.hint,
      required this.onChanged,
      required this.onSubmitted,
      this.prefix,
      this.suffix,
      this.enabled = true});
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged, onSubmitted;
  final Widget? prefix, suffix;
  final bool enabled;
  @override
  State<DesktopPlaylistField> createState() => _DesktopPlaylistFieldState();
}

class _DesktopPlaylistFieldState extends State<DesktopPlaylistField> {
  bool _focused = false;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(14);
    final height = (MediaQuery.textScalerOf(context).scale(14) * 1.4 + 24)
        .clamp(48.0, double.infinity);
    return Focus(
      onFocusChange: (value) => setState(() => _focused = value),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow:
              _focused && Theme.of(context).platform == TargetPlatform.macOS
                  ? const [
                      BoxShadow(
                          color: Color(0x442181ef),
                          blurRadius: 9,
                          spreadRadius: 5),
                      BoxShadow(color: Color(0xff2484eb), spreadRadius: 3),
                      BoxShadow(color: Color(0xffb0d2fa), spreadRadius: 1.5),
                    ]
                  : null,
        ),
        child: Theme(
            data: Theme.of(context)
                .copyWith(visualDensity: VisualDensity.standard),
            child: TextField(
              controller: widget.controller,
              autofocus: true,
              enabled: widget.enabled,
              textInputAction: TextInputAction.done,
              cursorColor: const Color(0xffff2d55),
              style: const TextStyle(fontSize: 14, height: 1.3),
              textAlignVertical: TextAlignVertical.center,
              decoration: InputDecoration(
                constraints: BoxConstraints.tightFor(height: height),
                filled: true,
                fillColor: scheme.brightness == Brightness.dark
                    ? const Color(0xff222226)
                    : Colors.white,
                hintText: widget.hint,
                prefixIcon: widget.prefix,
                suffixIcon: widget.suffix,
                prefixIconConstraints: const BoxConstraints(minWidth: 38),
                hintStyle:
                    TextStyle(color: scheme.onSurface.withValues(alpha: .36)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: radius, borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(
                    borderRadius: radius,
                    borderSide:
                        BorderSide(color: scheme.onSurface, width: 1.3)),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              ),
              onChanged: widget.onChanged,
              onSubmitted: widget.onSubmitted,
            )),
      ),
    );
  }
}
