import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/song.dart';
import '../../core/player/player_controller.dart';
import '../../widgets/async_cover.dart';
import '../../widgets/glass.dart';
import '../../widgets/song_action_menu.dart';
import '../search/artist_names_link.dart';

/// 弹出播放队列面板（底部弹层，不再整窗跳转）
Future<void> showQueueSheet(BuildContext context) {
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
