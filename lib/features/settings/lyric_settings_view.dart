import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter/services.dart';
import '../../core/api/music_api.dart';
import '../../core/models/song.dart';
import '../../core/player/player_controller.dart';
import '../player/player_sheet.dart';

import '../../core/player/lrc_parser.dart';
import '../../core/settings/lyric_appearance.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/glass.dart';
import '../player/karaoke_lyric_text.dart';
import 'settings_components.dart';

class LyricSettingsView extends StatelessWidget {
  const LyricSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final scheme = Theme.of(context).colorScheme;
    final style = lyricTextStyle(
      Theme.of(context).textTheme.bodyLarge!.copyWith(color: Colors.white),
      fontSize: settings.lyricFontSize,
      fontStyle: settings.lyricFontStyle,
    );
    return Scaffold(
      appBar: GAppBar(
        title: '歌词显示',
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
                20, 12, 20, 32 + MediaQuery.paddingOf(context).bottom),
            children: [
              _LyricPreview(style: style),
              const SettingsSection('字体大小'),
              SettingsGroup(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
                  child: Column(children: [
                    Row(children: [
                      const Expanded(child: Text('字号')),
                      Text('${settings.lyricFontSize}',
                          style: TextStyle(
                              fontSize: 20,
                              fontWeight: TypeScale.semibold,
                              color: scheme.onSurface)),
                    ]),
                    Semantics(
                      label: '歌词字号',
                      child: Slider(
                        value: settings.lyricFontSize.toDouble(),
                        min: minLyricFontSize.toDouble(),
                        max: maxLyricFontSize.toDouble(),
                        divisions: (maxLyricFontSize - minLyricFontSize) ~/ 2,
                        semanticFormatterCallback: (value) =>
                            '${value.round()}',
                        onChanged: (value) =>
                            settings.setLyricFontSize(value.round()),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [Text('小'), Text('大')],
                      ),
                    ),
                  ]),
                ),
              ]),
              const SettingsSection('字形样式'),
              SettingsGroup(children: [
                for (final preset in LyricFontStyle.values)
                  _StyleChoice(
                    preset: preset,
                    selected: settings.lyricFontStyle == preset,
                    onTap: () => settings.setLyricFontStyle(preset),
                  ),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                child: Text(
                  '调整会自动保存，并应用到播放器歌词。紧凑视图会按比例缩放。',
                  style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: scheme.onSurfaceVariant),
                ),
              ),
              GButton(
                label: '恢复默认',
                filled: false,
                onTap: settings.lyricFontSize != defaultLyricFontSize ||
                        settings.lyricFontStyle != LyricFontStyle.bold
                    ? settings.resetLyricAppearance
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StyleChoice extends StatelessWidget {
  const _StyleChoice(
      {required this.preset, required this.selected, required this.onTap});

  final LyricFontStyle preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '${preset.label}，${preset.description}',
      checked: selected,
      inMutuallyExclusiveGroup: true,
      onTap: onTap,
      child: ExcludeSemantics(
        child: GPressScale(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(preset.label,
                        style: TextStyle(
                            fontSize: 19,
                            fontWeight: preset.weight,
                            letterSpacing: preset.spacing)),
                    const SizedBox(height: 4),
                    Text(preset.description,
                        style: TextStyle(
                            fontSize: 12, color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                  selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                  size: 22,
                  color: selected ? scheme.primary : scheme.outlineVariant),
            ]),
          ),
        ),
      ),
    );
  }
}

class _LyricPreview extends StatelessWidget {
  const _LyricPreview({required this.style});
  final TextStyle style;

  static final _line = LrcLine(
    time: Duration.zero,
    text: '让旋律慢慢靠近',
    words: [
      for (var i = 0; i < '让旋律慢慢靠近'.length; i++)
        LrcWord(
            time: Duration(milliseconds: i * 400),
            duration: const Duration(milliseconds: 400),
            text: '让旋律慢慢靠近'[i]),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 26),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF35443F), Color(0xFF1C2624), Color(0xFF151A1A)],
        ),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        // Reserve the largest selectable text height so dragging the slider
        // never moves that slider away from the user's finger.
        final painter = TextPainter(
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
        );
        var lineHeight = 0.0;
        for (final preset in LyricFontStyle.values) {
          for (final text in ['把喧嚣留在身后', _line.text, '听见此刻的自己']) {
            painter.text = TextSpan(
                text: text,
                style: lyricTextStyle(style,
                    fontSize: maxLyricFontSize, fontStyle: preset));
            painter.layout(maxWidth: constraints.maxWidth);
            if (painter.height > lineHeight) lineHeight = painter.height;
          }
        }
        painter.dispose();
        Widget previewRow(Widget child) => SizedBox(
              height: lineHeight.ceilToDouble(),
              child: Align(alignment: Alignment.centerLeft, child: child),
            );
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('效果预览',
              style: TextStyle(fontSize: 12, color: Color(0xB3FFFFFF))),
          const SizedBox(height: 22),
          previewRow(Text('把喧嚣留在身后',
              style:
                  style.copyWith(color: Colors.white.withValues(alpha: 0.30)))),
          const SizedBox(height: 18),
          previewRow(KaraokeLyricText(
            line: _line,
            style: style,
            position: const Duration(milliseconds: 1500),
            positionStream: const Stream<Duration>.empty(),
            playing: false,
          )),
          const SizedBox(height: 18),
          previewRow(Text('听见此刻的自己',
              style:
                  style.copyWith(color: Colors.white.withValues(alpha: 0.30)))),
        ]);
      }),
    );
  }
}

class PlayerLyrics extends ChangeNotifier {
  static final _cache = Expando<PlayerLyrics>();
  static PlayerLyrics forSong(Song song) => _cache[song] ??= PlayerLyrics();
  int steps = 0;
  String? candidate;
  bool translation = true, roman = true;
  void change(VoidCallback fn) {
    fn();
    notifyListeners();
  }

  List<LrcLine> adjust(List<LrcLine> lines) {
    if (steps == 0 && translation && roman) return lines;
    final delta = Duration(milliseconds: 500 * steps);
    final counts = <Duration, int>{};
    final result = <LrcLine>[];
    for (final line in lines) {
      final index = counts.update(line.time, (n) => n + 1, ifAbsent: () => 0);
      if ((index == 1 && !translation) || (index == 2 && !roman)) continue;
      result.add(LrcLine(time: line.time - delta, text: line.text, words: [
        for (final word in line.words)
          LrcWord(
              time: word.time - delta, duration: word.duration, text: word.text)
      ]));
    }
    return result;
  }
}

Future<void> showPlayerLyricSettings(BuildContext context) =>
    showPlayerSheet<void>(context, fraction: .786, builder: (sheet) {
      if (!PlatformMotion.isAndroid(sheet)) return const LyricSettingsView();
      final player = sheet.watch<PlayerController>();
      final song = player.current;
      if (song == null) return const SizedBox.shrink();
      final edits = PlayerLyrics.forSong(song);
      return ListenableBuilder(
          listenable: edits,
          builder: (context, child) =>
              _LyricPanel(song, edits, edits.candidate ?? player.lyric));
    });

class _LyricPanel extends StatelessWidget {
  const _LyricPanel(this.song, this.edits, this.raw);
  final Song song;
  final PlayerLyrics edits;
  final String raw;
  Future<void> search(BuildContext context) async {
    final api = MusicApi();
    final results = api.searchSongs('${song.name} ${song.artistNames}',
        source: song.source);
    final choice = await showPlayerSheet<Song>(context,
        fraction: .68,
        title: '搜索/切换歌词',
        builder: (sheet) => FutureBuilder<List<Song>>(
            future: results,
            builder: (_, snapshot) {
              if (snapshot.hasError) {
                return const Center(child: Text('搜索失败，请稍后再试'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              return ListView(children: [
                ListTile(
                    title: const Text('恢复原歌词'),
                    onTap: () {
                      edits.change(() => edits.candidate = null);
                      Navigator.pop(sheet);
                    }),
                if (snapshot.data!.isEmpty) const Center(child: Text('没有匹配曲目')),
                for (final item in snapshot.data!)
                  ListTile(
                      title: Text(item.name),
                      subtitle: Text(item.artistNames),
                      onTap: () => Navigator.pop(sheet, item))
              ]);
            }));
    if (choice == null || !context.mounted) return;
    try {
      final text = await api.getLyric(choice.id, source: choice.source);
      if (!context.mounted) return;
      if (text != null && parseLrc(text).isNotEmpty) {
        edits.change(() => edits.candidate = text);
        return;
      }
    } catch (_) {
      if (!context.mounted) return;
    }
    if (context.mounted) {
      showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(content: Text('未能获取该曲目的同步歌词')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final lines =
        parseLrc(raw).where((line) => line.text.trim().isNotEmpty).toList();
    Widget button(String label, VoidCallback? tap) => Expanded(
        child: Material(
            color: const Color(0xff505156),
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
                onTap: tap,
                child: SizedBox(
                    height: 34,
                    child: Center(
                        child: Text(label,
                            style: TextStyle(
                                fontSize: 12,
                                color: tap == null
                                    ? panelMuted
                                    : Colors.white)))))));
    Widget toggle(String label, bool value, ValueChanged<bool> change) =>
        SizedBox(
            height: 59,
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 13),
                child: Row(children: [
                  Expanded(child: Text(label)),
                  Switch(
                      value: value,
                      activeTrackColor: const Color(0xff30d158),
                      activeThumbColor: Colors.white,
                      onChanged: (v) => edits.change(() => change(v)))
                ])));
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(children: [
          panelHeader(context, '歌词设置', song.name),
          Expanded(
              child: ListView(padding: EdgeInsets.zero, children: [
            panelHeading('显示内容'),
            panelGroup([
              toggle('显示翻译', edits.translation, (v) => edits.translation = v),
              toggle('显示音译', edits.roman, (v) => edits.roman = v)
            ]),
            panelHeading('歌词字号', value: '${settings.lyricFontSize} pt'),
            panelGroup([
              Slider(
                  min: 20,
                  max: 40,
                  divisions: 10,
                  value: settings.lyricFontSize.toDouble(),
                  onChanged: (v) => settings.setLyricFontSize(v.round())),
              Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 9),
                  child: Row(spacing: 5, children: [
                    for (final preset in const [
                      ('小', 20),
                      ('标准', 28),
                      ('大', 34),
                      ('特大', 40)
                    ])
                      button(
                          preset.$1, () => settings.setLyricFontSize(preset.$2))
                  ]))
            ]),
            panelHeading('时间轴偏移',
                value: '${(edits.steps / 2).toStringAsFixed(1)} 秒'),
            panelGroup([
              Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(children: [
                    Row(spacing: 5, children: [
                      button(
                          '− 延后 0.5s',
                          edits.steps <= -20
                              ? null
                              : () => edits.change(() => edits.steps--)),
                      button('重置', () => edits.change(() => edits.steps = 0)),
                      button(
                          '+ 提前 0.5s',
                          edits.steps >= 20
                              ? null
                              : () => edits.change(() => edits.steps++))
                    ]),
                    const SizedBox(height: 8),
                    const Text('正值让歌词提前出现，负值让歌词延后出现（范围 ±10 秒，仅对当前歌曲生效）。',
                        style: TextStyle(fontSize: 11, color: panelMuted))
                  ]))
            ]),
            panelHeading('候选歌词与分享'),
            panelGroup([
              ListTile(
                  leading: const Icon(Icons.search),
                  title: const Text('搜索/切换歌词'),
                  subtitle: const Text('在当前音源中搜索匹配曲目'),
                  onTap: () => search(context)),
              ListTile(
                  leading:
                      const Icon(Icons.ios_share_rounded, color: playerAccent),
                  title: const Text('分享歌词卡片',
                      style: TextStyle(color: playerAccent)),
                  subtitle: const Text('选取 1–12 句歌词，复制分享'),
                  enabled: lines.isNotEmpty,
                  onTap: () => share(context, lines))
            ]),
            const SizedBox(height: 16)
          ]))
        ]));
  }

  void share(BuildContext context, List<LrcLine> lines) {
    final selected = <int>{};
    showPlayerSheet<void>(context,
        fraction: .72,
        title: '分享歌词卡片',
        builder: (sheet) => StatefulBuilder(
            builder: (_, update) => Column(children: [
                  Expanded(
                      child: ListView.builder(
                          itemCount: lines.length,
                          itemBuilder: (_, index) => CheckboxListTile(
                              title: Text(lines[index].text),
                              value: selected.contains(index),
                              onChanged: selected.length >= 12 &&
                                      !selected.contains(index)
                                  ? null
                                  : (v) => update(() {
                                        if (v == true) {
                                          selected.add(index);
                                        } else {
                                          selected.remove(index);
                                        }
                                      })))),
                  FilledButton(
                      onPressed: selected.isEmpty
                          ? null
                          : () async {
                              final text = (selected.toList()..sort())
                                  .map((i) => lines[i].text)
                                  .join('\n');
                              await Clipboard.setData(ClipboardData(
                                  text:
                                      '$text\n—— ${song.artistNames}《${song.name}》'));
                              if (sheet.mounted) Navigator.pop(sheet);
                            },
                      child: Text('复制歌词（${selected.length}/12）')),
                  const SizedBox(height: 12)
                ])));
  }
}
