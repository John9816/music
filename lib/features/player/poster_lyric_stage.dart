import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/models/song.dart';
import '../../core/player/lrc_parser.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/settings/lyric_appearance.dart';
import '../../core/theme/platform_motion.dart';
import 'karaoke_lyric_text.dart';
import '../settings/lyric_settings_view.dart';

const instrumentalPosterText = '纯音乐\n请欣赏';

List<LrcLine> posterLines(String source) {
  final lines = parseLrc(source)
    ..removeWhere((line) => line.text.trim().isEmpty);
  if (lines.isEmpty) {
    for (final raw in source.split('\n')) {
      final text = raw.trim();
      if (text.isNotEmpty && !text.startsWith('[')) {
        lines.add(LrcLine(time: Duration.zero, text: text));
        break;
      }
    }
  }
  if (lines.isEmpty) return [LrcLine(time: Duration.zero, text: '暂无歌词')];
  if ((lines.length == 1 &&
      RegExp(r'^(?:纯音乐(?:曲目)?(?:[，,。\s]*请欣赏)?[。！!]?|Instrumental)$',
              caseSensitive: false)
          .hasMatch(lines.single.text))) {
    return [LrcLine(time: Duration.zero, text: instrumentalPosterText)];
  }
  return lines;
}

int posterLineIndex(List<LrcLine> lines, Duration position) {
  final index = lines.lastIndexWhere((line) => line.time <= position);
  return math.max(0, index);
}

String posterCounter(int index, int count) =>
    '${(index + 1).toString().padLeft(2, '0')}  /  ${count.toString().padLeft(2, '0')}';

/// Poster layout measured from the installed reference, not its preview art.
class PosterLyricStage extends StatefulWidget {
  const PosterLyricStage(
      {super.key,
      required this.song,
      required this.lrc,
      required this.onLyrics});
  final Song song;
  final String lrc;
  final VoidCallback onLyrics;
  @override
  State<PosterLyricStage> createState() => _PosterLyricStageState();
}

class _PosterLyricStageState extends State<PosterLyricStage> {
  late List<LrcLine> _lines = parseLrc(widget.lrc);
  late List<LrcLine> _poster = posterLines(widget.lrc);
  void _refresh() {
    final edits = context.read<PlayerLyrics?>();
    _lines = parseLrc(widget.lrc);
    _poster = posterLines(widget.lrc);
    if (edits != null) {
      _lines = edits.adjust(_lines);
      _poster = edits.adjust(_poster);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Provider.of<PlayerLyrics?>(context);
    _refresh();
  }

  @override
  void didUpdateWidget(covariant PosterLyricStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lrc != widget.lrc) {
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final android = PlatformMotion.isAndroid(context);
    final playing = context.select<PlayerController, bool>((p) => p.playing);
    final scale =
        context.select<SettingsController, int>((s) => s.lyricFontSize) /
            (android ? defaultLyricFontSize : 30);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: '大字海报播放画面，打开歌词',
      child: GestureDetector(
          onTap: widget.onLyrics,
          behavior: HitTestBehavior.opaque,
          child: StreamBuilder<Duration>(
              stream: player.positionStream,
              initialData: player.position,
              builder: (context, snapshot) {
                final time = snapshot.data ?? player.position;
                if (android) {
                  final current = posterLineIndex(_poster, time);
                  return _androidPoster(_poster[current], current, scale, time,
                      player, playing, reduced);
                }
                var index = -1;
                for (var i = 0;
                    i < _lines.length && _lines[i].time <= time;
                    i++) {
                  index = i;
                }
                final line = index < 0 ? null : _lines[index];
                final text = line == null || line.text.trim().isEmpty
                    ? widget.song.name
                    : line.text;
                return LayoutBuilder(builder: (context, size) {
                  final width = math.max(1.0, size.maxWidth - 44);
                  final style = TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: (size.maxWidth * .19 * scale).clamp(32.0, 88.0),
                      letterSpacing: -1.4,
                      height: 1.06);
                  return Stack(children: [
                    Positioned(
                        top: 10,
                        left: 24,
                        child: Text(
                            '${math.max(0, index + 1)}  /  ${_lines.length}',
                            style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                                letterSpacing: 1.6))),
                    Positioned(
                        top: 12,
                        right: 10,
                        bottom: 20,
                        child: Align(
                            alignment: Alignment.topRight,
                            child: RotatedBox(
                                quarterTurns: 1,
                                child: Text(
                                    '${widget.song.name} — ${widget.song.artistNames}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600))))),
                    Positioned.fill(
                        top: 55,
                        bottom: 28,
                        left: 22,
                        right: 22,
                        child: Align(
                            alignment: const Alignment(-1, -.1),
                            child: AnimatedSwitcher(
                                duration: reduced
                                    ? Duration.zero
                                    : const Duration(milliseconds: 360),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: (child, animation) =>
                                    FadeTransition(
                                        opacity: animation,
                                        child: SlideTransition(
                                            position: Tween<Offset>(
                                                    begin: const Offset(0, .08),
                                                    end: Offset.zero)
                                                .animate(animation),
                                            child: child)),
                                child: FittedBox(
                                    key: ValueKey((widget.song.id, index)),
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: SizedBox(
                                        width: width,
                                        child: CustomPaint(
                                            painter: _MarkerPainter(
                                                text, style, width, MediaQuery.textScalerOf(context)),
                                            child: line != null && line.words.isNotEmpty ? KaraokeLyricText(line: line, style: style, position: time, positionStream: player.positionStream, playing: playing, textAlign: TextAlign.left) : Text(text, style: style))))))),
                  ]);
                });
              })),
    );
  }

  Widget _androidPoster(LrcLine line, int index, double scale, Duration time,
      PlayerController player, bool playing, bool reduced) {
    return LayoutBuilder(builder: (context, box) {
      final inset = box.maxWidth * .06;
      final width = box.maxWidth * .84;
      final text = line.text;
      final instrumental = text == instrumentalPosterText;
      final latin = RegExp(r'^[\x00-\x7F]+$').hasMatch(text);
      final ratio = latin && text.length > 24
          ? .105
          : text.length > 8
              ? .165
              : .19;
      final font = (box.maxWidth * ratio * scale).clamp(30.0, 96.0);
      final style = TextStyle(
          fontSize: font,
          height: latin ? 1.12 : 1.02,
          letterSpacing: -font * .025,
          fontWeight: FontWeight.w900,
          color: Colors.white);
      final outline = style.copyWith(
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = font * .04
            ..color = const Color(0xaaffffff));
      return Stack(children: [
        Positioned(
            left: inset,
            top: 10,
            child: Text(posterCounter(index, _poster.length),
                style: const TextStyle(
                    color: Color(0xd7ffffff),
                    fontSize: 14,
                    letterSpacing: 1.6,
                    fontWeight: FontWeight.w700))),
        Positioned(
            right: box.maxWidth * .03,
            top: 10,
            bottom: 18,
            child: Align(
                alignment: Alignment.topRight,
                child: RotatedBox(
                    quarterTurns: 1,
                    child: Text(
                        '${widget.song.name} — ${widget.song.artistNames}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Color(0xd7ffffff),
                            fontSize: 13,
                            fontWeight: FontWeight.w700))))),
        Positioned.fill(
            left: inset,
            right: box.maxWidth * .10,
            top: 36,
            bottom: 30,
            child: Align(
                alignment: Alignment.centerLeft,
                child: AnimatedSwitcher(
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    child: FittedBox(
                        key: ValueKey(
                            (widget.song.source, widget.song.id, index, text)),
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                            width: width,
                            child: line.words.isNotEmpty
                                ? KaraokeLyricText(
                                    line: line,
                                    style: style,
                                    position: time,
                                    positionStream: player.positionStream,
                                    playing: playing)
                                : Text(text,
                                    style: instrumental ? outline : style))))))
      ]);
    });
  }
}

class _MarkerPainter extends CustomPainter {
  _MarkerPainter(this.text, this.style, this.width, this.textScaler);
  final TextScaler textScaler;
  final String text;
  final TextStyle style;
  final double width;
  @override
  void paint(Canvas canvas, Size size) {
    final paragraph = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: textScaler)
      ..layout(maxWidth: width);
    final paint = Paint()..color = const Color(0xC9C58D57);
    for (final line in paragraph.computeLineMetrics()) {
      canvas.drawRect(
          Rect.fromLTWH(line.left - 4, line.baseline - line.ascent * .20,
              line.width + 8, line.ascent * .43),
          paint);
    }
    paragraph.dispose();
  }

  @override
  bool shouldRepaint(covariant _MarkerPainter old) =>
      old.text != text ||
      old.style != style ||
      old.width != width ||
      old.textScaler != textScaler;
}
