import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/music_api.dart';
import '../../core/models/playlist.dart';
import '../../core/models/song.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/async_cover.dart';
import '../../widgets/glass.dart';
import '../../widgets/mobile_page_toolbar.dart';
import '../../widgets/music_page_background.dart';
import '../../widgets/playlist_card.dart';
import '../../widgets/system_chrome.dart';
import '../playlists/playlist_detail_view.dart';

/// 全部榜单页：展示当前音源下所有官方排行榜，支持下拉刷新与直达榜单详情。
class ChartsView extends StatefulWidget {
  const ChartsView({
    super.key,
    this.api,
    this.initialCharts,
    this.title = '排行榜',
  });

  final MusicApi? api;
  final List<Playlist>? initialCharts;
  final String title;

  @override
  State<ChartsView> createState() => _ChartsViewState();
}

class _ChartsViewState extends State<ChartsView> {
  late final MusicApi _api = widget.api ?? MusicApi();
  List<Playlist>? _charts;
  Object? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _charts = widget.initialCharts;
    if (_charts == null || _charts!.isEmpty) {
      _reload();
    }
  }

  Future<void> _reload() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final source = context.read<SettingsController>().source;
      final data = await _api.getTopLists(source: source);
      if (!mounted) return;
      setState(() {
        _charts = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _openChart(Playlist chart) {
    final source = chart.source ?? context.read<SettingsController>().source;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PlaylistDetailView(
          playlist: chart,
          musicApi: _api,
          loader: () => _api.getTopListDetail(chart.id, source: source),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final androidPhone = PlatformMotion.isAndroid(context) &&
        MediaQuery.sizeOf(context).width < GBreakpoints.sidebar;
    final headerHeight = androidPhone
        ? topSystemInset(context) + MobilePageToolbar.heightOf(context)
        : 0.0;
    final charts = _charts;

    final body = RefreshIndicator(
      onRefresh: _reload,
      edgeOffset: headerHeight,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (androidPhone)
            SliverToBoxAdapter(child: SizedBox(height: headerHeight + 14)),
          if (_error != null && (charts == null || charts.isEmpty))
            SliverFillRemaining(
              hasScrollBody: false,
              child: GEmptyState(
                icon: Icons.bar_chart_rounded,
                title: '榜单加载失败',
                text: '请检查网络后重试',
                onRetry: _reload,
              ),
            )
          else if (charts == null && _loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: GLoading()),
            )
          else if (charts != null && charts.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: GEmptyState(
                icon: Icons.bar_chart_rounded,
                text: '暂时没有可用榜单',
              ),
            )
          else if (charts != null)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  final textScaler = MediaQuery.textScalerOf(context);
                  final crossAxisCount = constraints.crossAxisExtent >= 680
                      ? 4
                      : constraints.crossAxisExtent >= 480
                          ? 3
                          : 2;
                  const spacing = 12.0;
                  final tileWidth = (constraints.crossAxisExtent -
                          spacing * (crossAxisCount - 1)) /
                      crossAxisCount;
                  final tileHeight = tileWidth +
                      10 +
                      textScaler.scale(13) * 1.35 * 2 +
                      textScaler.scale(11.5) * 1.3;
                  return SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      crossAxisSpacing: spacing,
                      mainAxisSpacing: 16,
                      mainAxisExtent: tileHeight,
                    ),
                    itemCount: charts.length,
                    itemBuilder: (_, index) => PlaylistCard(
                      playlist: charts[index],
                      showPlayCount: false,
                      maxTitleLines: 1,
                      onTap: () => _openChart(charts[index]),
                    ),
                  );
                },
              ),
            ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 28 +
                  FloatingDockInsets.bottomOf(context) +
                  MediaQuery.paddingOf(context).bottom,
            ),
          ),
        ],
      ),
    );

    if (androidPhone) {
      return GStatusBarRegion(
        child: Scaffold(
          backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
          body: MusicPageBackground(
            child: Stack(
              fit: StackFit.expand,
              children: [
                body,
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: MobilePageToolbar(
                    title: widget.title,
                    leading: SizedBox(
                      width: 40,
                      height: 40,
                      child: IconButton(
                        tooltip: '返回',
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.chevron_left_rounded, size: 23),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: GAppBar(
        title: widget.title,
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: MusicPageBackground(child: body),
    );
  }
}

/// 新碟上架全部列表页：展示当前音源最新专辑，点击进入专辑详情。
class NewAlbumsView extends StatefulWidget {
  const NewAlbumsView({
    super.key,
    this.api,
    this.initialAlbums,
    this.title = '新碟上架',
  });

  final MusicApi? api;
  final List<Album>? initialAlbums;
  final String title;

  @override
  State<NewAlbumsView> createState() => _NewAlbumsViewState();
}

class _NewAlbumsViewState extends State<NewAlbumsView> {
  late final MusicApi _api = widget.api ?? MusicApi();
  List<Album>? _albums;
  Object? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _albums = widget.initialAlbums;
    if (_albums == null || _albums!.isEmpty) {
      _reload();
    }
  }

  Future<void> _reload() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final source = context.read<SettingsController>().source;
      final data = await _api.getNewestAlbums(source: source);
      if (!mounted) return;
      setState(() {
        _albums = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _openAlbum(Album album) {
    final source = context.read<SettingsController>().source;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PlaylistDetailView(
          kind: PlaylistDetailKind.album,
          musicApi: _api,
          playlist: Playlist(
            id: album.id,
            name: album.name,
            source: source,
            coverUrl: album.picUrl,
            creatorName: album.artistName,
          ),
          loader: () => _api.getAlbumDetail(album.detailId, source: source),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final androidPhone = PlatformMotion.isAndroid(context) &&
        MediaQuery.sizeOf(context).width < GBreakpoints.sidebar;
    final headerHeight = androidPhone
        ? topSystemInset(context) + MobilePageToolbar.heightOf(context)
        : 0.0;
    final albums = _albums;

    final body = RefreshIndicator(
      onRefresh: _reload,
      edgeOffset: headerHeight,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (androidPhone)
            SliverToBoxAdapter(child: SizedBox(height: headerHeight + 14)),
          if (_error != null && (albums == null || albums.isEmpty))
            SliverFillRemaining(
              hasScrollBody: false,
              child: GEmptyState(
                icon: Icons.album_outlined,
                title: '新碟加载失败',
                text: '请检查网络后重试',
                onRetry: _reload,
              ),
            )
          else if (albums == null && _loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: GLoading()),
            )
          else if (albums != null && albums.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: GEmptyState(
                icon: Icons.album_outlined,
                text: '暂时没有新碟上架',
              ),
            )
          else if (albums != null)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  final textScaler = MediaQuery.textScalerOf(context);
                  final crossAxisCount = constraints.crossAxisExtent >= 680
                      ? 4
                      : constraints.crossAxisExtent >= 480
                          ? 3
                          : 2;
                  const spacing = 12.0;
                  final tileWidth = (constraints.crossAxisExtent -
                          spacing * (crossAxisCount - 1)) /
                      crossAxisCount;
                  final tileHeight = tileWidth +
                      10 +
                      textScaler.scale(13) * 1.35 +
                      textScaler.scale(11.5) * 1.35 +
                      6;
                  return SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      crossAxisSpacing: spacing,
                      mainAxisSpacing: 16,
                      mainAxisExtent: tileHeight,
                    ),
                    itemCount: albums.length,
                    itemBuilder: (_, index) {
                      final album = albums[index];
                      return GPressScale(
                        onTap: () => _openAlbum(album),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AspectRatio(
                              aspectRatio: 1,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: dark
                                      ? Border.all(
                                          color: Colors.white
                                              .withValues(alpha: 0.06),
                                          width: 0.5,
                                        )
                                      : null,
                                ),
                                child: AsyncCover(
                                  url: album.picUrl,
                                  size: double.infinity,
                                  radius: 10,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              album.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.25,
                                fontWeight: TypeScale.medium,
                                color: scheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              album.artistName != null &&
                                      album.artistName!.isNotEmpty
                                  ? album.artistName!
                                  : '新专辑',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.25,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 28 +
                  FloatingDockInsets.bottomOf(context) +
                  MediaQuery.paddingOf(context).bottom,
            ),
          ),
        ],
      ),
    );

    if (androidPhone) {
      return GStatusBarRegion(
        child: Scaffold(
          backgroundColor: scheme.surfaceContainerLowest,
          body: MusicPageBackground(
            child: Stack(
              fit: StackFit.expand,
              children: [
                body,
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: MobilePageToolbar(
                    title: widget.title,
                    leading: SizedBox(
                      width: 40,
                      height: 40,
                      child: IconButton(
                        tooltip: '返回',
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.chevron_left_rounded, size: 23),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: GAppBar(
        title: widget.title,
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: MusicPageBackground(child: body),
    );
  }
}
