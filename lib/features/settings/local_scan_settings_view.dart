import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import '../../core/services/local_music_service.dart';
import '../../core/services/local_scan_settings.dart';
import 'settings_components.dart';

class LocalScanSettingsView extends StatefulWidget {
  const LocalScanSettingsView({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<LocalScanSettingsView> createState() => _LocalScanSettingsViewState();
}

class _LocalScanSettingsViewState extends State<LocalScanSettingsView> {
  final service = LocalMusicService.instance;
  final input = TextEditingController();
  late final ready = service.initialize();
  bool saving = false;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> save(LocalScanSettings value, {bool clear = false}) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await service.saveScanSettings(value);
      if (mounted && clear) input.clear();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('保存失败，请重试')));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void add() {
    final word = input.text.trim();
    if (word.isEmpty) return;
    final s = service.scanSettings;
    if (s.keywords.any((k) => k.toLowerCase() == word.toLowerCase())) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('关键词已存在')));
      return;
    }
    save(s.copyWith(keywords: [...s.keywords, word]), clear: true);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
      future: ready,
      builder: (context, snapshot) {
        final s = service.scanSettings;
        final muted = Theme.of(context).colorScheme.onSurfaceVariant;
        final caption = TextStyle(fontSize: 12, color: muted);
        return PhoneSettingsPage(
            title: '本地音乐扫描',
            embedded: widget.embedded,
            children: [
              if (snapshot.hasError)
                const Center(child: Text('读取扫描设置失败'))
              else if (snapshot.connectionState == ConnectionState.done) ...[
                SettingsSection(widget.embedded ? '扫描过滤' : '过滤', first: true),
                SettingsGroup(children: [
                  if (widget.embedded) ...[
                    _ScanOptions('最短时长', LocalScanSettings.durations, s.seconds,
                        (v) => save(s.copyWith(seconds: v))),
                    _ScanOptions('最小文件大小', LocalScanSettings.sizes, s.kilobytes,
                        (v) => save(s.copyWith(kilobytes: v))),
                  ] else ...[
                    _Picker('最短时长', LocalScanSettings.durations, s.seconds,
                        (v) => save(s.copyWith(seconds: v))),
                    _Picker('最小文件大小', LocalScanSettings.sizes, s.kilobytes,
                        (v) => save(s.copyWith(kilobytes: v))),
                  ],
                  SizedBox(
                      height: 54,
                      child: SettingsRow(
                          icon: Icons.visibility_off_outlined,
                          title: '跳过隐藏文件与文件夹',
                          toggleValue: s.skipHidden,
                          onToggle: (v) => save(s.copyWith(skipHidden: v)),
                          trailing: SettingsSwitch(
                              value: s.skipHidden,
                              onChanged: (v) =>
                                  save(s.copyWith(skipHidden: v))))),
                ]),
                if (widget.embedded) ...[
                  const SettingsSection('过滤示例'),
                  SettingsGroup(children: [
                    for (final (name, duration, size) in const [
                      ('午后.flac', 231, 28740),
                      ('提示音.mp3', 7, 110),
                      ('录音.m4a', 67, 390),
                      ('.副本.mp3', 167, 3920)
                    ])
                      SettingsRow(
                          icon: Icons.audio_file_outlined,
                          title: name,
                          subtitle: '$duration 秒 · $size KB',
                          value: s.exclusionReason({
                                'durationMs': duration * 1000,
                                'sizeBytes': size * 1024,
                                'fileName': name
                              }) ??
                              '收录')
                  ]),
                ],
                SettingsSection(widget.embedded
                    ? '排除关键词    ${s.keywords.length} 项'
                    : '排除关键词'),
                SettingsGroup(children: [
                  for (final word in s.keywords)
                    Padding(
                        padding: const EdgeInsets.only(left: 15, right: 8),
                        child: SizedBox(
                            height: 51,
                            child: Row(children: [
                              Expanded(
                                  child: Text(word,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 14))),
                              IconButton(
                                  tooltip: '删除 $word',
                                  onPressed: saving
                                      ? null
                                      : () => save(s.copyWith(
                                          keywords: s.keywords
                                              .where((item) => item != word))),
                                  icon: Icon(
                                      Icons.remove_circle_outline_rounded,
                                      size: 19,
                                      color: muted)),
                            ]))),
                  Padding(
                      padding: const EdgeInsets.only(left: 15, right: 8),
                      child: TextField(
                          controller: input,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => add(),
                          style: const TextStyle(fontSize: 14),
                          decoration: InputDecoration(
                              border: InputBorder.none,
                              hintText: '添加关键词',
                              isDense: true,
                              suffixIcon:
                                  ValueListenableBuilder<TextEditingValue>(
                                      valueListenable: input,
                                      builder: (_, value, child) => value.text
                                              .trim()
                                              .isEmpty
                                          ? const SizedBox.shrink()
                                          : IconButton(
                                              tooltip: '添加关键词',
                                              onPressed: saving ? null : add,
                                              icon: const Icon(
                                                  Icons.add_circle_outline,
                                                  size: 20)))))),
                ]),
                Padding(
                    padding: const EdgeInsets.fromLTRB(15, 9, 15, 20),
                    child: Text('路径包含关键词的文件会被跳过。', style: caption)),
                Center(child: Text('过滤条件在下次扫描时生效。', style: caption)),
                const SizedBox(height: 60),
              ]
            ]);
      });
}

class _ScanOptions extends StatelessWidget {
  const _ScanOptions(this.label, this.options, this.current, this.onChanged);
  final String label;
  final Map<int, String> options;
  final int current;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    textStyle: const TextStyle(fontSize: 12)),
                segments: [
                  for (final e in options.entries)
                    ButtonSegment<int>(value: e.key, label: Text(e.value))
                ],
                selected: {current},
                onSelectionChanged: (values) => onChanged(values.single)))
      ]));
}

class _Picker extends StatelessWidget {
  const _Picker(this.label, this.options, this.current, this.onChanged);
  final String label;
  final Map<int, String> options;
  final int current;
  final ValueChanged<int> onChanged;

  Future<void> open(BuildContext context) async {
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final box = context.findRenderObject()! as RenderBox;
    final edge =
        box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final value = await showMenu<int>(
        context: context,
        position: RelativeRect.fromLTRB(
            edge.dx - 198, edge.dy + 5, overlay.size.width - edge.dx - 10, 0),
        constraints: const BoxConstraints.tightFor(width: 208),
        color: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        menuPadding: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        items: [
          for (final e in options.entries)
            PopupMenuItem<int>(
                value: e.key,
                padding: EdgeInsets.zero,
                height: 40,
                child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                    child: Container(
                        height: 40,
                        color: dark
                            ? const Color(0xb32b2b2b)
                            : const Color(0xd9ffffff),
                        padding: const EdgeInsets.symmetric(horizontal: 15),
                        child: Row(children: [
                          Expanded(
                              child: Text(e.value,
                                  style: TextStyle(
                                      fontSize: 14,
                                      color: theme.colorScheme.onSurface))),
                          if (current == e.key)
                            const Icon(Icons.check_rounded,
                                color: Color(0xffff375f), size: 19)
                        ])))),
        ]);
    if (context.mounted && value != null && value != current) onChanged(value);
  }

  @override
  Widget build(BuildContext context) => InkWell(
      onTap: () => open(context),
      child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15),
          child: SizedBox(
              height: 46,
              child: Row(children: [
                Expanded(
                    child: Text(label, style: const TextStyle(fontSize: 14))),
                Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: .09),
                        borderRadius: BorderRadius.circular(9)),
                    child: Row(children: [
                      Text(options[current]!,
                          style: const TextStyle(fontSize: 13)),
                      const SizedBox(width: 6),
                      const Icon(Icons.unfold_more_rounded, size: 15)
                    ]))
              ]))));
}
