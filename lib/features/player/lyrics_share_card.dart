import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/models/song.dart';
import '../../core/player/lrc_parser.dart';
import '../../widgets/async_cover.dart';
import 'player_sheet.dart';

/// 歌词分享卡（对标 LyricsShareCard）：宋式海报，选当前行上下文，
/// 可保存 PNG / 复制歌词文本。品牌为 DuckMusic 奶油鸭，不照抄对方文案。

/// 纯逻辑：取当前播放行前后共 [count] 行非空歌词，返回 (行列表, 当前行下标)。
(List<String>, int) pickLyricWindow(List<LrcLine> lines, Duration position,
    {int count = 5}) {
  final clean = lines.where((l) => l.text.trim().isNotEmpty).toList();
  if (clean.isEmpty) return (const [], -1);
  var current = 0;
  for (var i = 0; i < clean.length; i++) {
    if (clean[i].time <= position) current = i;
  }
  var start = current - count ~/ 2;
  if (start < 0) start = 0;
  if (start + count > clean.length) {
    start = clean.length > count ? clean.length - count : 0;
  }
  final end = (start + count).clamp(0, clean.length);
  return (
    [for (var i = start; i < end; i++) clean[i].text.trim()],
    current - start,
  );
}

enum LyricCardStyle { celadon, moon, ink }

extension on LyricCardStyle {
  String get label => switch (this) {
        LyricCardStyle.celadon => '天青',
        LyricCardStyle.moon => '月白',
        LyricCardStyle.ink => '墨色',
      };
  (Color, Color, Color) get colors => switch (this) {
        // (背景, 主字, 辅色)
        LyricCardStyle.celadon => (
            const Color(0xFFE7EFE9),
            const Color(0xFF24352B),
            const Color(0xFF5F7A68)
          ),
        LyricCardStyle.moon => (
            const Color(0xFFF6F1E7),
            const Color(0xFF3A3428),
            const Color(0xFF9A7B2D)
          ),
        LyricCardStyle.ink => (
            const Color(0xFF1E2422),
            const Color(0xFFF0EBDD),
            const Color(0xFF9DB8A4)
          ),
      };
}

class LyricsShareCard extends StatelessWidget {
  const LyricsShareCard({
    super.key,
    required this.song,
    required this.lines,
    required this.currentIndex,
    this.style = LyricCardStyle.celadon,
  });

  final Song song;
  final List<String> lines;
  final int currentIndex;
  final LyricCardStyle style;

  @override
  Widget build(BuildContext context) {
    final (bg, ink, accent) = style.colors;
    return Container(
      key: const ValueKey('lyrics-share-card'),
      width: 340,
      padding: const EdgeInsets.fromLTRB(28, 30, 28, 24),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            AsyncCover(url: song.album.picUrl, size: 56, radius: 12),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(song.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: ink)),
                  const SizedBox(height: 3),
                  Text(song.artistNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: accent)),
                ],
              ),
            ),
          ]),
          const SizedBox(height: 26),
          Container(width: 30, height: 2.5, color: accent),
          const SizedBox(height: 20),
          if (lines.isEmpty)
            Text('暂无歌词',
                style:
                    TextStyle(fontSize: 16, color: ink.withValues(alpha: .6)))
          else
            for (var i = 0; i < lines.length; i++) ...[
              Text(lines[i],
                  style: TextStyle(
                    fontSize: i == currentIndex ? 21 : 16,
                    height: 1.45,
                    fontWeight:
                        i == currentIndex ? FontWeight.w700 : FontWeight.w400,
                    color: i == currentIndex ? ink : ink.withValues(alpha: .48),
                  )),
              const SizedBox(height: 10),
            ],
          const SizedBox(height: 14),
          Row(children: [
            Icon(Icons.music_note_rounded, size: 15, color: accent),
            const SizedBox(width: 6),
            Text('DuckMusic · 听见留白',
                style: TextStyle(
                    fontSize: 11.5, letterSpacing: 1.2, color: accent)),
          ]),
        ],
      ),
    );
  }
}

Future<void> showLyricsShareCard(
  BuildContext context, {
  required Song song,
  required String lrc,
  required Duration position,
}) {
  final (lines, current) = pickLyricWindow(parseLrc(lrc), position);
  return showPlayerSheet<void>(
    context,
    title: '歌词分享卡',
    fraction: .82,
    builder: (_) =>
        _LyricsShareCardSheet(song: song, lines: lines, currentIndex: current),
  );
}

class _LyricsShareCardSheet extends StatefulWidget {
  const _LyricsShareCardSheet(
      {required this.song, required this.lines, required this.currentIndex});
  final Song song;
  final List<String> lines;
  final int currentIndex;
  @override
  State<_LyricsShareCardSheet> createState() => _LyricsShareCardSheetState();
}

class _LyricsShareCardSheetState extends State<_LyricsShareCardSheet> {
  final GlobalKey _cardKey = GlobalKey();
  LyricCardStyle _style = LyricCardStyle.celadon;
  bool _saving = false;

  Future<void> _savePng() async {
    if (_saving) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final boundary =
          _cardKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('render failed');
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/lyrics-cards');
      await folder.create(recursive: true);
      final file = File(
          '${folder.path}/${widget.song.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}-${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(bytes.buffer.asUint8List());
      messenger.showSnackBar(SnackBar(content: Text('歌词卡已保存：${file.path}')));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('保存失败，请稍后再试')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _copyText() async {
    final text = [
      ...widget.lines,
      '——《${widget.song.name}》${widget.song.artistNames}',
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('歌词已复制')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
      child: Column(children: [
        RepaintBoundary(
          key: _cardKey,
          child: LyricsShareCard(
            song: widget.song,
            lines: widget.lines,
            currentIndex: widget.currentIndex,
            style: _style,
          ),
        ),
        const SizedBox(height: 18),
        SegmentedButton<LyricCardStyle>(
          segments: [
            for (final s in LyricCardStyle.values)
              ButtonSegment(value: s, label: Text(s.label)),
          ],
          selected: {_style},
          onSelectionChanged: (v) => setState(() => _style = v.first),
        ),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: _saving ? null : _savePng,
              icon: const Icon(Icons.image_outlined),
              label: Text(_saving ? '保存中…' : '保存图片'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _copyText,
              icon: const Icon(Icons.copy_rounded),
              label: const Text('复制歌词'),
            ),
          ),
        ]),
      ]),
    );
  }
}
