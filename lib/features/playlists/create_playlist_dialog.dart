import 'package:flutter/material.dart';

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
}
