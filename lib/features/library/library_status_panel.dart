import 'package:flutter/material.dart';

import 'package:provider/provider.dart';
import '../../core/models/song.dart';
import '../../core/player/player_controller.dart';
import '../../widgets/collection_detail_app_bar.dart';
import 'collection_header.dart';
import '../../widgets/glass.dart';

/// A summary of the device library above its scrollable song list.
class LibraryStatusPanel extends StatelessWidget {
  const LibraryStatusPanel({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final stackAction = MediaQuery.textScalerOf(context).scale(14) > 20;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
      child: MusicGlassSurface(
        radius: BorderRadius.circular(18),
        tint: scheme.surfaceContainer,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SizedBox.square(
                dimension: 52,
                child: Icon(icon, color: scheme.onPrimaryContainer, size: 22),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                      header: true,
                      child: Text(title,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface))),
                  if (detail != null) ...[
                    const SizedBox(height: 3),
                    Text(detail!,
                        style: TextStyle(
                            fontSize: 13, color: scheme.onSurfaceVariant)),
                  ],
                  if (stackAction && action != null) action!,
                ],
              ),
            ),
            if (!stackAction && action != null) action!,
          ]),
        ),
      ),
    );
  }
}

/// A device list keeps its cover, controls and rows in the same viewport.
class DeviceSongCollection extends StatefulWidget {
  const DeviceSongCollection(
      {super.key,
      required this.title,
      required this.detail,
      required this.icon,
      required this.songs,
      required this.empty,
      required this.row,
      required this.controls,
      required this.emptyHint,
      this.action,
      this.notice,
      this.loading = false});
  final String title, detail;
  final IconData icon;
  final List<Song> songs;
  final Widget empty;
  final Widget Function(BuildContext, List<Song>, int) row;
  final List<Widget> controls;
  final String emptyHint;
  final Widget? action, notice;
  final bool loading;

  @override
  State<DeviceSongCollection> createState() => _DeviceSongCollectionState();
}

class _DeviceSongCollectionState extends State<DeviceSongCollection> {
  bool searching = false;
  String query = '', sort = 'default';
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width < GBreakpoints.sidebar;
    final player = context.read<PlayerController>();
    final songs = visibleCollectionSongs(widget.songs, query, sort);
    final empty = widget.songs.isEmpty && !widget.loading;
    return Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
        extendBodyBehindAppBar: mobile,
        appBar: CollectionDetailAppBar(
            title: widget.title,
            onBack: () => Navigator.maybePop(context),
            searchOpen: searching,
            desktopActions: widget.controls,
            onSearch: () {
              setState(() {
                searching = !searching;
                query = '';
              });
              if (scroll.hasClients) scroll.jumpTo(0);
            },
            onSort: () async {
              final result = await showCollectionSort(context);
              if (mounted && result != null) setState(() => sort = result);
            }),
        body: SafeArea(
            top: false,
            child: CustomScrollView(controller: scroll, slivers: [
              SliverToBoxAdapter(
                  child: mobile
                      ? CollectionHeader(
                          title: widget.title,
                          detail: empty ? '' : widget.detail,
                          loading: widget.loading,
                          cover: widget.songs.firstOrNull?.album.picUrl)
                      : LibraryStatusPanel(
                          icon: widget.icon,
                          title: widget.title,
                          detail: widget.detail,
                          action: widget.action)),
              if (mobile) ...[
                SliverToBoxAdapter(
                    child: CollectionPlaybackButtons(
                        onPlay: songs.isEmpty
                            ? null
                            : () => player.playQueue(songs),
                        onShuffle: songs.isEmpty
                            ? null
                            : () => player
                                .playQueue(List<Song>.of(songs)..shuffle()),
                        extra: widget.controls)),
                if (empty)
                  SliverToBoxAdapter(child: CollectionHint(widget.emptyHint)),
                if (widget.action != null)
                  SliverToBoxAdapter(child: Center(child: widget.action)),
              ],
              if (searching)
                SliverToBoxAdapter(
                    child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 8),
                        child: TextField(
                            autofocus: true,
                            onChanged: (s) => setState(() => query = s),
                            decoration: const InputDecoration(
                                prefixIcon: Icon(Icons.search),
                                hintText: '搜索歌曲或歌手')))),
              if (widget.notice != null)
                SliverToBoxAdapter(child: widget.notice),
              if (songs.isEmpty)
                SliverFillRemaining(
                    hasScrollBody: false,
                    child: query.trim().isEmpty
                        ? widget.empty
                        : const Center(child: Text('没有匹配的歌曲')))
              else
                SliverPadding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
                    sliver: SliverList.builder(
                        itemCount: songs.length,
                        itemBuilder: (context, i) =>
                            widget.row(context, songs, i))),
            ])));
  }
}
