import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/user_api.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/models/song.dart';
import '../../core/player/player_controller.dart';
import '../../widgets/async_cover.dart';
import '../../widgets/glass.dart';
import '../../widgets/song_action_menu.dart';
import '../../widgets/playback_mode_button.dart';
import '../playlists/create_playlist_dialog.dart';
import '../search/artist_names_link.dart';

/// Android uses a full page; other platforms retain the resizable sheet.
Future<void> showQueueSheet(BuildContext context) {
  if (PlatformMotion.isAndroid(context)) {
    return Navigator.of(context, rootNavigator: true).push<void>(
        buildAppRoute<void>(context, (_) => const PlaybackQueuePage()));
  }
  final overlayContext = Navigator.of(context, rootNavigator: true).context;
  return showModalBottomSheet<void>(
    context: overlayContext,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: false,
    sheetAnimationStyle: AnimationStyle(
      duration: PlatformMotion.duration(context, Motion.slow),
      reverseDuration: PlatformMotion.duration(context, Motion.normal),
    ),
    builder: (context) => DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.42,
      maxChildSize: 0.94,
      expand: false,
      snap: !MediaQuery.disableAnimationsOf(context),
      snapSizes: const [0.72],
      snapAnimationDuration: Motion.normal,
      builder: (context, scrollController) =>
          _QueueSheet(scrollController: scrollController),
    ),
  );
}

class PlaybackQueuePage extends StatefulWidget {
  const PlaybackQueuePage({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<PlaybackQueuePage> createState() => _PlaybackQueuePageState();
}

class _PlaybackQueuePageState extends State<PlaybackQueuePage> {
  final _scroll = ScrollController();
  bool _saving = false;
  bool _clearing = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  double get _rowHeight => math.max(
      52.6,
      MediaQuery.textScalerOf(context).scale(15) * 1.2 +
          MediaQuery.textScalerOf(context).scale(12) * 1.2 +
          14);

  void _message(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _setMode(PlaybackMode mode) async {
    try {
      await context.read<PlayerController>().setPlaybackMode(mode);
    } catch (_) {
      if (mounted) _message('暂时无法切换播放模式，请重试');
    }
  }

  void _locateCurrent() {
    if (!_scroll.hasClients) return;
    final index = context.read<PlayerController>().queueIndex;
    if (index < 0) return;
    final offset =
        (index * _rowHeight).clamp(0.0, _scroll.position.maxScrollExtent);
    final duration = PlatformMotion.duration(context, Motion.normal);
    if (duration == Duration.zero) {
      _scroll.jumpTo(offset);
    } else {
      _scroll.animateTo(offset, duration: duration, curve: Motion.standard);
    }
  }

  Future<void> _clearQueue() async {
    if (_clearing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空播放队列？'),
        content: const Text('当前播放也会停止。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('清空')),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _clearing = true);
    try {
      await context
          .read<PlayerController>()
          .stopAndClear(clearSavedPlayback: true);
    } catch (_) {
      if (mounted) _message('清空播放队列失败，请重试');
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  Future<void> _saveQueue() async {
    if (_saving) return;
    final auth = context.read<AuthController>();
    final token = auth.token;
    final session = auth.sessionGeneration;
    bool currentSession() =>
        mounted && auth.token == token && auth.sessionGeneration == session;
    if (token == null) {
      _message('请先登录后再存为歌单');
      return;
    }
    final songs = List<Song>.of(context.read<PlayerController>().queue);
    if (songs.isEmpty) return;
    setState(() => _saving = true);
    var saved = 0;
    try {
      final name = await showDialog<String>(
          context: context, builder: (_) => const CreatePlaylistDialog());
      if (name == null || !currentSession()) return;
      final api = UserApi();
      final playlist = await api.createPlaylist(name, null, token);
      if (!currentSession()) return;
      final nested = playlist['playlist'];
      final id = playlist['id'] ??
          playlist['playlistId'] ??
          (nested is Map ? nested['id'] : null);
      if (id == null) throw StateError('Missing playlist id');
      for (final song in songs) {
        if (!currentSession()) return;
        await api.addSongToPlaylist(id.toString(), song, token);
        if (!currentSession()) return;
        saved++;
      }
      if (currentSession()) {
        _message('已将 $saved 首歌曲存为歌单“$name”');
      }
    } catch (_) {
      if (currentSession()) {
        _message(saved == 0 ? '存为歌单失败，请重试' : '已保存 $saved 首歌曲，其余歌曲保存失败');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final queue = context.select<PlayerController, List<Song>>((p) => p.queue);
    final index = context.select<PlayerController, int>((p) => p.queueIndex);
    final current = context.select<PlayerController, Song?>((p) => p.current);
    final mode =
        context.select<PlayerController, PlaybackMode>((p) => p.playbackMode);
    final scheme = Theme.of(context).colorScheme;
    final secondaryText = scheme.brightness == Brightness.light
        ? scheme.onSurface
        : scheme.onSurfaceVariant;
    final content = Column(children: [
      if (!widget.embedded)
        SizedBox(
            height: 44,
            child: Row(children: [
              GToolbarButton(
                  icon: Icons.keyboard_arrow_down_rounded,
                  tooltip: '关闭播放队列',
                  onTap: () => Navigator.of(context).pop()),
              const Expanded(child: Text('播放队列', textAlign: TextAlign.center)),
              const SizedBox(width: 44),
            ])),
      if (!widget.embedded && current != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
          child: Row(children: [
            AsyncCover(url: current.album.picUrl, size: 65.1, radius: 6),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(current.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 22.6, height: 1.2)),
                const SizedBox(height: 5),
                ArtistNamesLink(
                    artists: current.artists,
                    source: current.source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: secondaryText)),
              ],
            )),
          ]),
        ),
      Padding(
        padding: EdgeInsets.fromLTRB(
            widget.embedded ? 21.7 : 18, widget.embedded ? 2.3 : 0, 18, 0),
        child: Align(
            alignment:
                widget.embedded ? Alignment.centerLeft : Alignment.center,
            child: Wrap(spacing: 9, runSpacing: 8, children: [
              _QueueModeChip(
                embedded: widget.embedded,
                icon: mode == PlaybackMode.shuffle
                    ? Icons.shuffle_rounded
                    : Icons.arrow_forward_rounded,
                label: mode == PlaybackMode.shuffle ? '随机播放' : '顺序播放',
                modes: const [PlaybackMode.sequential, PlaybackMode.shuffle],
                onSelect: _setMode,
              ),
              _QueueModeChip(
                  embedded: widget.embedded,
                  icon: mode.icon,
                  label: mode == PlaybackMode.sequential
                      ? '不循环'
                      : mode == PlaybackMode.singleLoop
                          ? '单曲循环'
                          : '列表循环',
                  modes: const [
                    PlaybackMode.sequential,
                    PlaybackMode.listLoop,
                    PlaybackMode.singleLoop
                  ],
                  onSelect: _setMode),
            ])),
      ),
      Padding(
        padding: widget.embedded
            ? const EdgeInsets.fromLTRB(21.7, 9, 21.7, 7)
            : const EdgeInsets.fromLTRB(18, 12, 18, 6),
        child: Row(children: [
          const Expanded(
              child: Text('接下来播放',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
          Text('${queue.length} 首',
              style: TextStyle(fontSize: 12, color: secondaryText)),
          const SizedBox(width: 8),
          _QueueAction(
              icon: Icons.my_location_rounded,
              label: '定位当前播放歌曲',
              embedded: widget.embedded,
              onTap: queue.isEmpty ? null : _locateCurrent),
          if (widget.embedded) const SizedBox(width: 7.3),
          _QueueAction(
              icon: Icons.playlist_add_rounded,
              label: _saving ? '正在存为歌单' : '存为歌单',
              embedded: widget.embedded,
              onTap: queue.isEmpty || _saving ? null : _saveQueue),
          if (widget.embedded) const SizedBox(width: 7.3),
          _QueueAction(
              icon: Icons.delete_outline_rounded,
              label: '清空播放队列',
              embedded: widget.embedded,
              onTap: queue.isEmpty || _clearing ? null : _clearQueue),
        ]),
      ),
      Expanded(
          child: queue.isEmpty
              ? const Center(child: Text('播放队列为空'))
              : ListView.builder(
                  controller: _scroll,
                  itemExtent: _rowHeight,
                  itemCount: queue.length,
                  itemBuilder: (context, i) {
                    final song = queue[i];
                    final selected = i == index;
                    return Semantics(
                      selected: selected,
                      button: true,
                      label:
                          '${selected ? '正在播放' : '播放'}${song.name}，${song.artistNames}',
                      child: GPressScale(
                        key: ValueKey((song.source, song.id, i)),
                        onTap: () => player.playAt(i),
                        child: Container(
                          margin: widget.embedded
                              ? const EdgeInsets.symmetric(horizontal: 14)
                              : null,
                          padding: EdgeInsets.symmetric(
                              horizontal: widget.embedded ? 8 : 14),
                          decoration: widget.embedded && selected
                              ? BoxDecoration(
                                  color: Colors.white.withValues(alpha: .12),
                                  borderRadius: BorderRadius.circular(12))
                              : null,
                          child: Row(children: [
                            AsyncCover(
                                url: song.album.picUrl, size: 39.7, radius: 4),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(song.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: widget.embedded ? 13 : 15,
                                        height: 1.2,
                                        color: selected && !widget.embedded
                                            ? legibleAccent(context)
                                            : scheme.onSurface)),
                                const SizedBox(height: 2),
                                ArtistNamesLink(
                                    artists: song.artists,
                                    source: song.source,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: widget.embedded ? 11 : 12,
                                        height: 1.2,
                                        color: secondaryText)),
                              ],
                            )),
                            if (selected) const _NowPlayingEQ(),
                            SongActionButton(
                                song: song,
                                queueIndex: i,
                                onPlay: () => player.playAt(i)),
                          ]),
                        ),
                      ),
                    );
                  },
                )),
    ]);
    if (widget.embedded) {
      return Material(
          type: MaterialType.transparency,
          child: SizedBox(
              key: const ValueKey('playback-queue-inline'), child: content));
    }
    return Scaffold(
        key: const ValueKey('playback-queue-page'),
        backgroundColor: scheme.surfaceContainerLowest,
        body: SafeArea(child: content));
  }
}

class _QueueModeChip extends StatelessWidget {
  const _QueueModeChip(
      {required this.embedded,
      required this.icon,
      required this.label,
      required this.modes,
      required this.onSelect});
  final bool embedded;
  final IconData icon;
  final String label;
  final List<PlaybackMode> modes;
  final ValueChanged<PlaybackMode> onSelect;

  @override
  Widget build(BuildContext context) => PopupMenuButton<PlaybackMode>(
        tooltip: label,
        onSelected: onSelect,
        itemBuilder: (_) => [
          for (final mode in modes)
            PopupMenuItem(value: mode, child: Text(mode.label))
        ],
        child: Container(
          constraints: BoxConstraints(minHeight: embedded ? 39.7 : 0),
          padding:
              EdgeInsets.symmetric(horizontal: embedded ? 5 : 12, vertical: 10),
          decoration: BoxDecoration(
              color: Theme.of(context)
                  .colorScheme
                  .onSurface
                  .withValues(alpha: .07),
              borderRadius: BorderRadius.circular(22)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 13)),
          ]),
        ),
      );
}

class _QueueAction extends StatelessWidget {
  const _QueueAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.embedded = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    if (embedded) {
      return Tooltip(
        message: label,
        child: Semantics(
          button: true,
          label: label,
          enabled: onTap != null,
          excludeSemantics: true,
          child: GPressScale(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: Container(
              width: 29,
              height: 29,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.12),
              ),
              child: Icon(
                icon,
                size: 18,
                color: onTap == null ? Colors.white38 : Colors.white,
              ),
            ),
          ),
        ),
      );
    }
    return IconButton(
      tooltip: label,
      onPressed: onTap,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 28.9, height: 40),
      icon: Icon(icon, size: 22),
    );
  }
}

class _QueueSheet extends StatelessWidget {
  const _QueueSheet({required this.scrollController});

  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final queue = context.select<PlayerController, List<Song>>((p) => p.queue);
    final queueIndex =
        context.select<PlayerController, int>((p) => p.queueIndex);
    final scheme = Theme.of(context).colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final headerHeight = 37.0 +
        math.max(48.0, scaler.scale(18) * 1.2 + 4 + scaler.scale(13) * 1.3);
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: ColoredBox(
        color: scheme.surface,
        child: SafeArea(
          top: false,
          child: CustomScrollView(
            controller: scrollController,
            physics: const AlwaysScrollableScrollPhysics(
              parent: ClampingScrollPhysics(),
            ),
            slivers: [
              SliverPersistentHeader(
                pinned: true,
                delegate:
                    _QueueHeader(count: queue.length, height: headerHeight),
              ),
              if (queue.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.queue_music_rounded, size: 40),
                      SizedBox(height: 12),
                      Text('播放队列为空'),
                      SizedBox(height: 6),
                      Text('播放一首歌曲，音乐就会出现在这里'),
                    ],
                  ),
                )
              else
                SliverPadding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  sliver: SliverList.builder(
                    itemCount: queue.length,
                    itemBuilder: (context, i) {
                      final song = queue[i];
                      final isCurrent = i == queueIndex;
                      return GListTile(
                        key: ValueKey((song.source, song.id, i)),
                        selected: isCurrent,
                        leading: AsyncCover(
                          url: song.album.picUrl,
                          size: 42,
                          radius: 8,
                        ),
                        title: Text(
                          song.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: scheme.onSurface,
                            fontSize: 15,
                            fontWeight:
                                isCurrent ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                        subtitle: ArtistNamesLink(
                          artists: song.artists,
                          source: song.source,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: scheme.onSurface.withValues(alpha: 0.72),
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isCurrent) ...[
                              const _NowPlayingEQ(),
                              const SizedBox(width: 6),
                            ],
                            SongActionButton(
                              song: song,
                              queueIndex: i,
                              onPlay: () => player.playAt(i),
                            ),
                          ],
                        ),
                        onTap: () => player.playAt(i),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QueueHeader extends SliverPersistentHeaderDelegate {
  const _QueueHeader({required this.count, required this.height});

  final int count;
  final double height;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surface,
      child: Column(
        children: [
          Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(top: 10, bottom: 6),
            decoration: BoxDecoration(
              color: scheme.outlineVariant,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            child: Center(
              child: MusicSheetHeader(
                title: '播放队列',
                subtitle: '$count 首歌曲',
                closeLabel: '关闭播放队列',
              ),
            ),
          ),
          const Divider(height: 1),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _QueueHeader oldDelegate) =>
      count != oldDelegate.count || height != oldDelegate.height;
}

/// 当前播放动效均衡器（网易云风格：4 根红色音柱跳动）
class _NowPlayingEQ extends StatefulWidget {
  const _NowPlayingEQ();

  @override
  State<_NowPlayingEQ> createState() => _NowPlayingEQState();
}

class _NowPlayingEQState extends State<_NowPlayingEQ>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool? _lastAnimating;
  static const _barCount = 4;
  static const _heights = [14, 22, 18, 10];

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playing = context.select<PlayerController, bool>((p) => p.playing);
    final animate = playing &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (_lastAnimating != animate) {
      _lastAnimating = animate;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (animate) {
          _ctrl.repeat(reverse: true);
        } else {
          _ctrl.stop();
        }
      });
    }
    return SizedBox(
      key: const ValueKey('queue-now-playing-eq'),
      width: 24,
      height: 24,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(_barCount, (i) {
              // 每根音柱相位偏移，做出逐条弹跳效果
              final phase = (i / _barCount + _ctrl.value * 0.5) % 1.0;
              final barH = _heights[i] * (0.4 + 0.6 * phase);
              return Container(
                width: 3,
                height: barH.clamp(4.0, 24.0),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(2),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
