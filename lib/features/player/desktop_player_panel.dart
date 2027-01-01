import 'dart:async' show Timer;
import 'dart:ui' show ImageFilter;
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';

import '../../core/models/song.dart';
import '../../widgets/async_cover.dart';
import '../home/desktop_navigation.dart';
import 'player_view.dart';
import '../../core/player/lrc_parser.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/settings/lyric_appearance.dart';
import 'karaoke_lyric_text.dart';
import 'queue_view.dart';
import '../../widgets/glass.dart';

enum MiniPlayerPanel { lyrics, queue }

class DesktopFloatingPanel extends StatelessWidget {
  const DesktopFloatingPanel({
    super.key,
    required this.panel,
    required this.onPanelChanged,
    required this.onFavorite,
  });

  final MiniPlayerPanel panel;
  final ValueChanged<MiniPlayerPanel?> onPanelChanged;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    final song =
        context.select<PlayerController, Song?>((player) => player.current);
    if (song == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final radius = BorderRadius.circular(20);
    return DecoratedBox(
      key: const ValueKey('desktop-floating-panel'),
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: dark ? .3 : .14),
              blurRadius: 28,
              offset: const Offset(0, 6))
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: Material(
            color: desktopPageColor(context).withValues(alpha: .95),
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 10, 19),
                child: Row(children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 213),
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                          color: scheme.onSurface.withValues(alpha: .065),
                          borderRadius: BorderRadius.circular(12)),
                      child: Row(children: [
                        _tab(context, '歌词', MiniPlayerPanel.lyrics),
                        _tab(context, '队列', MiniPlayerPanel.queue),
                        _tab(context, '评论', null),
                      ]),
                    ),
                  ),
                  const Spacer(),
                  DesktopChromeButton(
                      icon: CupertinoIcons.xmark,
                      tooltip:
                          panel == MiniPlayerPanel.lyrics ? '关闭歌词' : '关闭播放队列',
                      onPressed: () => onPanelChanged(null)),
                ]),
              ),
              _PanelNowPlaying(song: song, onFavorite: onFavorite),
              const SizedBox(height: 7),
              Expanded(
                child: AnimatedSwitcher(
                  duration: PlatformMotion.duration(context, Motion.fast),
                  child: panel == MiniPlayerPanel.queue
                      ? const PlaybackQueuePage(
                          key: ValueKey('desktop-queue'),
                          embedded: true,
                          desktop: true,
                          sidebar: true)
                      : Padding(
                          key: const ValueKey('desktop-lyrics'),
                          padding: const EdgeInsets.symmetric(horizontal: 44),
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: FractionallySizedBox(
                              heightFactor: .635,
                              child: ScrollConfiguration(
                                behavior: ScrollConfiguration.of(context)
                                    .copyWith(scrollbars: false),
                                child: DesktopSidebarLyrics(song: song),
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _tab(BuildContext context, String title, MiniPlayerPanel? value) {
    final scheme = Theme.of(context).colorScheme;
    final active = panel == value;
    final button = Semantics(
      selected: active,
      child: TextButton(
        onPressed: value == null ? null : () => onPanelChanged(value),
        style: TextButton.styleFrom(
          backgroundColor: active ? scheme.surface : Colors.transparent,
          foregroundColor: active ? scheme.onSurface : scheme.onSurfaceVariant,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          padding: EdgeInsets.zero,
          minimumSize: const Size(0, 32),
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 13.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
      ),
    );
    return Expanded(
        child: value == null
            ? Tooltip(message: '暂不支持歌曲评论', child: button)
            : button);
  }
}

class _PanelNowPlaying extends StatelessWidget {
  const _PanelNowPlaying({required this.song, required this.onFavorite});
  final Song song;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final liked =
        context.select<PlayerController, bool>((player) => player.liked);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 13, 0),
      child: Row(children: [
        Expanded(
            child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => Navigator.of(context).push(buildPlayerRoute(
              reducedMotion: MediaQuery.disableAnimationsOf(context))),
          child: Row(children: [
            AsyncCover(url: song.album.picUrl, size: 44, radius: 11),
            const SizedBox(width: 10),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                  Text(song.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w600)),
                  Text(song.artistNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12.5, color: scheme.onSurfaceVariant)),
                ])),
          ]),
        )),
        IconButton(
          tooltip: liked ? '取消收藏' : '收藏歌曲',
          onPressed: onFavorite,
          icon: Icon(liked ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
              size: 17, color: liked ? desktopAccent : scheme.onSurfaceVariant),
        ),
      ]),
    );
  }
}

class DesktopPlayerPanel extends StatelessWidget {
  const DesktopPlayerPanel({
    super.key,
    required this.panel,
    required this.onClose,
  });

  final MiniPlayerPanel panel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: (dark ? scheme.surfaceContainer : scheme.surface)
                .withValues(alpha: dark ? 0.91 : 0.88),
            border: Border(
              left: BorderSide(color: glassHairline(context)),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.28 : 0.10),
                blurRadius: 30,
                offset: const Offset(-10, 0),
              ),
            ],
          ),
          child: Column(
            children: [
              GWindowControlsSafeRegion(
                  child: _PanelHeader(panel: panel, onClose: onClose)),
              Expanded(
                child: AnimatedSwitcher(
                  duration: Motion.fast,
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  child: panel == MiniPlayerPanel.lyrics
                      ? const _DesktopLyrics(key: ValueKey('desktop-lyrics'))
                      : const PlaybackQueuePage(
                          key: ValueKey('desktop-queue'),
                          embedded: true,
                          desktop: true),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PanelHeader extends StatelessWidget {
  const _PanelHeader({required this.panel, required this.onClose});

  final MiniPlayerPanel panel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return GToolbar(
      centerTitle: false,
      title: Text(
        panel == MiniPlayerPanel.lyrics ? '歌词' : '播放队列',
      ),
      actions: [
        GToolbarButton(
          icon: Icons.close_rounded,
          tooltip: panel == MiniPlayerPanel.lyrics ? '关闭歌词' : '关闭播放队列',
          onTap: onClose,
        ),
      ],
    );
  }
}

class _DesktopLyrics extends StatefulWidget {
  const _DesktopLyrics({super.key});

  @override
  State<_DesktopLyrics> createState() => _DesktopLyricsState();
}

class _DesktopLyricsState extends State<_DesktopLyrics> {
  final ScrollController _scrollController = ScrollController();
  String _source = '';
  List<LrcLine> _lines = const [];
  int _lastLine = -1;
  bool _userScrolling = false;
  Timer? _scrollResumeTimer;
  Object? _layoutSignature;
  final List<double> _lineHeights = [];
  final List<double> _lineOffsets = [];
  double _topPadding = 0;

  @override
  void dispose() {
    _scrollResumeTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final appearance =
        context.select<SettingsController, (int, LyricFontStyle)>(
            (s) => (s.lyricFontSize, s.lyricFontStyle));
    final lyric = player.lyric;
    if (_source != lyric) {
      _source = lyric;
      _lines = parseLrc(lyric);
      _layoutSignature = null;
      _lastLine = -1;
      _userScrolling = false;
      _scrollResumeTimer?.cancel();
    }
    final song = player.current;
    final scheme = Theme.of(context).colorScheme;
    final style = lyricTextStyle(
      DefaultTextStyle.of(context).style.copyWith(color: scheme.onSurface),
      fontSize: appearance.$1,
      fontStyle: appearance.$2,
      scale: 18 / 28,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 14),
          child: Text(
            song == null ? '暂未播放' : '${song.name}  ·  ${song.artistNames}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: _lines.isEmpty
              ? _EmptyLyrics(loading: player.loading && lyric.isEmpty)
              : LayoutBuilder(builder: (context, constraints) {
                  _measureLines(context, constraints, style);
                  return StreamBuilder<int>(
                    stream: player.positionStream.map(_currentLine).distinct(),
                    initialData: _currentLine(player.position),
                    builder: (context, snapshot) {
                      final current =
                          snapshot.data ?? _currentLine(player.position);
                      _scrollToCurrent(current);
                      return Stack(
                        children: [
                          NotificationListener<ScrollNotification>(
                            onNotification: _handleScroll,
                            child: ListView.builder(
                              controller: _scrollController,
                              physics: const BouncingScrollPhysics(),
                              padding: EdgeInsets.fromLTRB(
                                  24,
                                  _topPadding,
                                  24,
                                  math.max(
                                      0,
                                      (constraints.maxHeight -
                                              _lineHeights.last) /
                                          2)),
                              itemCount: _lines.length,
                              itemExtentBuilder: (index, _) =>
                                  _lineHeights[index],
                              itemBuilder: (context, index) {
                                final line = _lines[index];
                                final selected = index == current;
                                return Semantics(
                                  button: true,
                                  selected: selected,
                                  label: '跳转到 ${_formatTime(line.time)}',
                                  child: GPressScale(
                                    onTap: () async {
                                      await player.seek(line.time);
                                      if (mounted) _resumeFollowing();
                                    },
                                    scale: 1,
                                    child: Container(
                                      height: _lineHeights[index],
                                      alignment: Alignment.centerLeft,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 12),
                                      child: selected && line.words.isNotEmpty
                                          ? KaraokeLyricText(
                                              line: line,
                                              style: style,
                                              position: player.position,
                                              positionStream:
                                                  player.positionStream,
                                              playing: player.playing)
                                          : Text(
                                              line.text.isEmpty
                                                  ? '· · ·'
                                                  : line.text,
                                              style: style.copyWith(
                                                color: selected
                                                    ? scheme.onSurface
                                                    : scheme.onSurface
                                                        .withValues(
                                                            alpha:
                                                                _userScrolling
                                                                    ? 0.7
                                                                    : 0.35),
                                              ),
                                            ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          if (_userScrolling)
                            Positioned(
                              right: 16,
                              bottom: 16,
                              child: GButton(
                                label: '回到当前',
                                filled: false,
                                small: true,
                                onTap: _resumeFollowing,
                              ),
                            ),
                        ],
                      );
                    },
                  );
                }),
        ),
      ],
    );
  }

  void _measureLines(
      BuildContext context, BoxConstraints constraints, TextStyle style) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final signature = (constraints, scaler, direction, locale, style);
    if (_layoutSignature == signature) return;
    _layoutSignature = signature;
    _lastLine = -1;
    _lineHeights.clear();
    _lineOffsets.clear();
    final painter = TextPainter(
        textDirection: direction, textScaler: scaler, locale: locale);
    var offset = 0.0;
    for (final line in _lines) {
      painter.text =
          TextSpan(text: line.text.isEmpty ? '· · ·' : line.text, style: style);
      painter.layout(maxWidth: math.max(1, constraints.maxWidth - 48));
      final height = math.max(58.0, painter.height.ceilToDouble() + 24);
      _lineOffsets.add(offset);
      _lineHeights.add(height);
      offset += height;
    }
    painter.dispose();
    _topPadding = math.max(0, (constraints.maxHeight - _lineHeights.first) / 2);
  }

  bool _handleScroll(ScrollNotification notification) {
    if ((notification is ScrollStartNotification &&
            notification.dragDetails != null) ||
        (notification is UserScrollNotification &&
            notification.direction != ScrollDirection.idle)) {
      _scrollResumeTimer?.cancel();
      if (!_userScrolling) setState(() => _userScrolling = true);
    } else if (notification is ScrollEndNotification && _userScrolling) {
      _scrollResumeTimer?.cancel();
      _scrollResumeTimer = Timer(const Duration(seconds: 5), _resumeFollowing);
    }
    return false;
  }

  void _resumeFollowing() {
    _scrollResumeTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _userScrolling = false;
      _lastLine = -1;
    });
  }

  int _currentLine(Duration position) {
    var result = 0;
    for (var i = 0; i < _lines.length; i++) {
      if (_lines[i].time > position) break;
      result = i;
    }
    return result;
  }

  void _scrollToCurrent(int index) {
    if (index == _lastLine) return;
    if (_userScrolling) return; // Don't auto-scroll when user is scrolling
    final initial = _lastLine == -1;
    _lastLine = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _userScrolling || index != _lastLine) return;
      if (!_scrollController.hasClients) {
        _lastLine = -1;
        return;
      }
      final target = (_topPadding +
              _lineOffsets[index] +
              _lineHeights[index] / 2 -
              _scrollController.position.viewportDimension / 2)
          .clamp(
        0.0,
        _scrollController.position.maxScrollExtent,
      );
      final duration = PlatformMotion.duration(context, Motion.normal);
      if (initial || duration == Duration.zero) {
        _scrollController.jumpTo(target);
      } else {
        _scrollController.animateTo(
          target,
          duration: duration,
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  String _formatTime(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class _EmptyLyrics extends StatelessWidget {
  const _EmptyLyrics({required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading) ...[
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(height: 14),
          ],
          Text(
            loading ? '歌词加载中' : '暂无歌词',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
