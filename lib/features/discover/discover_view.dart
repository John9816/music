import 'dart:async';
import 'daily_archive.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/music_api.dart';
import '../../core/api/user_api.dart';
import '../../core/config/app_config.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/models/playlist.dart';
import '../../core/models/song.dart';
import '../../core/player/player_controller.dart';
import '../../core/player/roaming_controller.dart';
import '../../core/services/artist_releases_service.dart';
import '../../core/services/taste_profile.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/async_cover.dart';
import '../../widgets/glass.dart';
import '../../widgets/music_page_background.dart';
import '../../widgets/mobile_page_toolbar.dart';
import '../../widgets/record_sleeve.dart';
import '../../widgets/playlist_card.dart';
import '../../widgets/song_row.dart';
import '../../widgets/sticky_top_bar.dart';
import '../../widgets/system_chrome.dart';
import '../../widgets/tunefree_glyphs.dart';
import '../playlists/playlist_detail_view.dart';
import '../playlists/playlists_view.dart';
import '../search/artist_names_link.dart';
import '../search/music_recognition_page.dart';
import '../search/search_view.dart';
import '../roaming/roaming_view.dart';
import '../profile/login_view.dart';
import 'charts_view.dart';
import 'mobile_feature_card.dart';

/// 发现页：问候 + 主推横幅 + 最新专辑 + 每日推荐
class DiscoverView extends StatefulWidget {
  const DiscoverView({
    super.key,
    this.title = '发现',
    this.subtitle,
    this.api,
    this.userApi,
    this.onSearch,
    this.onRecognized,
    this.onBrowse,
  });

  final String title;
  final String? subtitle;
  final MusicApi? api;
  final UserApi? userApi;
  final VoidCallback? onSearch, onBrowse;
  final ValueChanged<String>? onRecognized;

  @override
  State<DiscoverView> createState() => _DiscoverViewState();
}

class _DiscoverViewState extends State<DiscoverView> {
  late final MusicApi _api;
  late final UserApi _userApi;
  final ScrollController _albumController = ScrollController();

  /// 页面主滚动容器；悬浮顶栏按它的偏移决定底色与标题的显隐。
  final ScrollController _pageScroll = ScrollController();
  final _daily = _DiscoverSection<Song>();
  final _albums = _DiscoverSection<Album>();
  final _playlists = _DiscoverSection<Playlist>();
  final _charts = _DiscoverSection<Playlist>();
  String? _playlistCategory;
  int _playlistRequestVersion = 0;
  final _recent = _DiscoverSection<Song>();
  final _releases = _DiscoverSection<ArtistRelease>();
  bool _releasesHasProfile = true;
  late final ArtistReleasesService _releasesService;
  Future<List<Map<String, dynamic>>>? _historyFuture;
  String? _historyFutureToken;
  bool _mobileSectionsStarted = false;
  AuthController? _recentAuth;
  String? _recentToken;
  int? _recentGeneration;
  int _recentRequestVersion = 0;
  bool _albumAtStart = true;
  bool _albumAtEnd = false;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? MusicApi();
    _userApi = widget.userApi ?? UserApi();
    _releasesService = ArtistReleasesService(musicApi: _api, userApi: _userApi);
    _albumController.addListener(_syncAlbumScrollState);
    _reloadDaily();
    _reloadAlbums();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final androidHome = _androidHomeLayout(context);
    if (androidHome && !_mobileSectionsStarted) {
      _mobileSectionsStarted = true;
      _reloadPlaylists();
      _reloadCharts();
    }
    final auth = context.watch<AuthController?>();
    final token = auth?.token;
    final generation = auth?.sessionGeneration;
    if (identical(_recentAuth, auth) &&
        _recentToken == token &&
        _recentGeneration == generation) {
      return;
    }
    _recentAuth = auth;
    _recentToken = token;
    _recentGeneration = generation;
    _historyFuture = null;
    _historyFutureToken = null;
    final version = ++_recentRequestVersion;
    _recent.data = token == null ? const [] : null;
    _recent.error = null;
    _recent.loading = null;
    _releases.data = token == null ? const [] : null;
    _releases.error = null;
    _releases.loading = null;
    _releasesHasProfile = true;
    if (auth != null && token != null && generation != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_isCurrentRecent(auth, token, generation, version)) {
          if (androidHome) _reloadRecent();
          _reloadReleases();
        }
      });
    }
  }

  @override
  void dispose() {
    _albumController
      ..removeListener(_syncAlbumScrollState)
      ..dispose();
    _pageScroll.dispose();
    super.dispose();
  }

  Future<void> _reloadDaily() => _loadSection(
        _daily,
        () async {
          final source = context.read<SettingsController>().source;
          final songs = await _api.getDailyRecommend(source: source);
          if (mounted && PlatformMotion.isAndroid(context)) {
            unawaited(DailyArchive(source).save(songs, DateTime.now()));
          }
          return songs;
        },
      );

  Future<void> _reloadAlbums() => _loadSection(
        _albums,
        () => _api.getNewestAlbums(
          source: context.read<SettingsController>().source,
        ),
      );

  Future<void> _reloadPlaylists({bool replace = false}) {
    if (!replace && _playlists.loading != null) return _playlists.loading!;
    final version = ++_playlistRequestVersion;
    final source = context.read<SettingsController>().source;
    final category = _playlistCategory;
    final future = Future<List<Playlist>>.sync(() => category == null
        ? _api.getRecommendedPlaylists(source: source, limit: 10)
        : _api.getTopPlaylists(
            source: source,
            category: category == '全部' ? null : category,
            limit: 10)).then<void>((data) {
      if (!mounted || version != _playlistRequestVersion) return;
      setState(() {
        _playlists.data = data;
        _playlists.loading = null;
      });
    }, onError: (Object error, StackTrace _) {
      if (!mounted || version != _playlistRequestVersion) return;
      setState(() {
        _playlists.error = error;
        _playlists.loading = null;
      });
    });
    setState(() {
      _playlists.error = null;
      _playlists.loading = future;
    });
    return future;
  }

  Future<void> _reloadCharts() => _loadSection(
      _charts,
      () =>
          _api.getTopLists(source: context.read<SettingsController>().source));

  bool _isCurrentRecent(
          AuthController auth, String token, int generation, int version) =>
      mounted &&
      identical(_recentAuth, auth) &&
      _recentToken == token &&
      _recentGeneration == generation &&
      auth.token == token &&
      auth.sessionGeneration == generation &&
      _recentRequestVersion == version;

  /// 最近播放与口味画像共用同一次历史请求，避免重复拉取。
  Future<List<Map<String, dynamic>>> _sharedHistory(String token) {
    if (_historyFuture == null || _historyFutureToken != token) {
      _historyFutureToken = token;
      _historyFuture = _userApi.getHistory(token);
    }
    return _historyFuture!;
  }

  Future<void> _reloadReleases({bool forceRefresh = false}) {
    final auth = _recentAuth;
    final token = _recentToken;
    final generation = _recentGeneration;
    if (auth == null || token == null || generation == null) {
      return Future<void>.value();
    }
    if (_releases.loading != null && !forceRefresh) {
      return _releases.loading!;
    }
    final version = _recentRequestVersion;
    final accountKey = auth.userId ?? auth.username ?? 'account';
    final future = _releasesService
        .load(
      token: token,
      accountKey: accountKey,
      forceRefresh: forceRefresh,
      historyLoader: () => _sharedHistory(token),
    )
        .then<void>((result) {
      if (!_isCurrentRecent(auth, token, generation, version)) return;
      setState(() {
        _releases.data = result.releases;
        _releasesHasProfile = result.hasProfile;
        _releases.error = null;
        _releases.loading = null;
      });
    }, onError: (Object error, StackTrace stack) {
      if (!_isCurrentRecent(auth, token, generation, version)) return;
      setState(() {
        _releases.error = error;
        _releases.loading = null;
      });
    });
    setState(() {
      _releases.error = null;
      _releases.loading = future;
    });
    return future;
  }

  Future<void> _reloadRecent() {
    final auth = _recentAuth;
    final token = _recentToken;
    final generation = _recentGeneration;
    if (auth == null ||
        token == null ||
        generation == null ||
        !_isCurrentRecent(auth, token, generation, _recentRequestVersion)) {
      return Future<void>.value();
    }
    final existing = _recent.loading;
    if (existing != null) return existing;
    final version = ++_recentRequestVersion;
    final future =
        Future<List<Map<String, dynamic>>>.sync(() => _sharedHistory(token))
            .then<void>((items) {
      if (!_isCurrentRecent(auth, token, generation, version)) return;
      final songs = items.map(Song.fromUserLibraryItem).toList();
      songs.sort((a, b) =>
          (b.playedAt ?? DateTime.fromMillisecondsSinceEpoch(0))
              .compareTo(a.playedAt ?? DateTime.fromMillisecondsSinceEpoch(0)));
      final seen = <String>{};
      setState(() {
        _recent.data = songs
            .where((song) => seen.add('${song.source}:${song.id}'))
            .take(10)
            .toList();
        _recent.loading = null;
      });
    }, onError: (Object error, StackTrace stack) {
      if (!_isCurrentRecent(auth, token, generation, version)) return;
      setState(() {
        _recent.error = error;
        _recent.loading = null;
      });
    });
    setState(() {
      _recent.error = null;
      _recent.loading = future;
    });
    return future;
  }

  Future<void> _loadSection<T>(
    _DiscoverSection<T> section,
    Future<List<T>> Function() loader,
  ) {
    final existing = section.loading;
    if (existing != null) return existing;
    if (!mounted) return Future<void>.value();

    // Each request owns its result and error; cached content stays mounted.
    final future = Future<List<T>>.sync(loader).then<void>(
      (data) {
        if (!mounted) return;
        setState(() {
          section.data = data;
          section.loading = null;
        });
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!mounted) return;
        setState(() {
          section.error = error;
          section.loading = null;
        });
      },
    );
    setState(() {
      section.error = null;
      section.loading = future;
    });
    return future;
  }

  Future<void> _reload() async {
    await Future.wait([
      _reloadDaily(),
      _reloadAlbums(),
      if (_androidHomeLayout(context)) ...[
        _reloadPlaylists(),
        _reloadRecent(),
        _reloadCharts()
      ],
    ]);
  }

  double _featureHeight(BuildContext context) {
    if (_androidCompactLayout(context)) {
      return 184 + (MediaQuery.textScalerOf(context).scale(20) - 20) * 5;
    }
    if (MediaQuery.sizeOf(context).width < GBreakpoints.compact) {
      return 300 + (MediaQuery.textScalerOf(context).scale(22) - 22) * 3;
    }
    final minimum =
        MediaQuery.sizeOf(context).width < GBreakpoints.compact ? 144.0 : 160.0;
    return (MediaQuery.textScalerOf(context).scale(20) * 5 + 24)
        .clamp(minimum, double.infinity)
        .toDouble();
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 6) return '夜深了';
    if (h < 12) return '早上好';
    if (h < 18) return '下午好';
    return '晚上好';
  }

  void _syncAlbumScrollState() {
    if (!_albumController.hasClients) return;
    final position = _albumController.position;
    final atStart = position.pixels <= position.minScrollExtent + 0.5;
    final atEnd = position.pixels >= position.maxScrollExtent - 0.5;
    if (atStart == _albumAtStart && atEnd == _albumAtEnd) return;
    if (!mounted) return;
    setState(() {
      _albumAtStart = atStart;
      _albumAtEnd = atEnd;
    });
  }

  void _scrollAlbums(BuildContext context, int direction) {
    if (!_albumController.hasClients) return;
    final position = _albumController.position;
    final target =
        (position.pixels + position.viewportDimension * 0.82 * direction)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
    final duration = PlatformMotion.duration(context, Motion.slow);
    if (duration == Duration.zero) {
      _albumController.jumpTo(target);
      return;
    }
    _albumController.animateTo(
      target,
      duration: duration,
      curve: PlatformMotion.curve(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final daily = _daily.data;
    final albums = _albums.data;
    final androidHome = _androidHomeLayout(context);
    final pinnedHeader = androidHome;
    final headerHeight = pinnedHeader
        ? topSystemInset(context) + MobilePageToolbar.heightOf(context)
        : 0.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncAlbumScrollState();
    });
    return GStatusBarRegion(
      child: MusicPageBackground(
          child: Stack(
        fit: StackFit.expand,
        children: [
          Scaffold(
            backgroundColor: Colors.transparent,
            body: RefreshIndicator(
              onRefresh: _reload,
              edgeOffset: headerHeight,
              child: CustomScrollView(
                controller: _pageScroll,
                key: const PageStorageKey('discover-scroll'),
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: pinnedHeader
                        ? SizedBox(height: headerHeight)
                        : _buildHeader(
                            context,
                            refreshing: _daily.loading != null ||
                                _albums.loading != null,
                          ),
                  ),
                  if (androidHome)
                    ..._buildAndroidSections(context, daily)
                  else ...[
                    SliverToBoxAdapter(
                      child: daily != null
                          ? _buildHero(context, daily)
                          : _daily.loading != null
                              ? _buildHeroSkeleton(context)
                              : const SizedBox.shrink(),
                    ),
                    SliverToBoxAdapter(
                      child: SectionHeader(
                        '最新专辑',
                        action: albums == null
                            ? null
                            : _buildAlbumHeaderAction(context, albums.length),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Column(
                        children: [
                          if (_albums.error != null)
                            _buildSectionError(
                              context,
                              title: '最新专辑',
                              hasData: albums != null,
                              onRetry: _reloadAlbums,
                            )
                          else
                            const SizedBox.shrink(),
                          if (albums != null)
                            _buildAlbums(context, albums)
                          else if (_albums.loading != null)
                            _buildAlbumSkeleton(context),
                        ],
                      ),
                    ),
                    const SliverToBoxAdapter(
                      child: SectionHeader('常听艺人的新作'),
                    ),
                    SliverToBoxAdapter(
                      child: Builder(builder: _buildArtistReleases),
                    ),
                    const SliverToBoxAdapter(child: RoamingSection()),
                    SliverToBoxAdapter(
                      child: SectionHeader(
                        '每日推荐',
                        subtitle:
                            daily == null || daily.isEmpty ? null : '根据你的口味精选',
                        action: daily == null || daily.isEmpty
                            ? null
                            : Text(
                                '${daily.length} 首',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).colorScheme.outline,
                                ),
                              ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: _daily.error == null
                          ? const SizedBox.shrink()
                          : _buildSectionError(
                              context,
                              title: '每日推荐',
                              hasData: daily != null,
                              onRetry: _reloadDaily,
                            ),
                    ),
                    if (daily == null)
                      SliverToBoxAdapter(
                        child: _daily.loading == null
                            ? const SizedBox.shrink()
                            : const GSkeletonList(itemCount: 5),
                      )
                    else if (daily.isEmpty)
                      SliverToBoxAdapter(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 150),
                          child: const GEmptyState(
                            icon: Icons.music_off_rounded,
                            text: '暂时没有推荐歌曲，稍后再来看看',
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: EdgeInsets.zero,
                        sliver: SliverList.builder(
                          itemCount: daily.length,
                          itemBuilder: (context, i) {
                            final song = daily[i];
                            // 首屏错峰淡入上浮；滚动复用不会重复播放。
                            return GListEntrance(
                              key: ValueKey('${song.source}:${song.id}'),
                              index: i,
                              child: SongRow(
                                song: song,
                                leading: MediaQuery.sizeOf(context).width >=
                                        GBreakpoints.compact
                                    ? _RankCover(
                                        index: i,
                                        coverUrl: song.album.picUrl,
                                        scheme: Theme.of(context).colorScheme,
                                      )
                                    : null,
                                onTap: () => _play(context, daily, i),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                  SliverToBoxAdapter(
                      child: SizedBox(
                          height: 24 + FloatingDockInsets.bottomOf(context))),
                ],
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: pinnedHeader
                ? _buildAndroidHeader(context)
                : GStickyTopBar(
                    controller: _pageScroll,
                    title: _mobileLayout(context)
                        ? (widget.onSearch == null ? widget.title : '探索')
                        : null,
                    actions: _mobileLayout(context)
                        ? [
                            if (widget.onBrowse != null)
                              GToolbarButton(
                                icon: Icons.explore_outlined,
                                tooltip: '发现',
                                onTap: widget.onBrowse,
                              ),
                            if (widget.onSearch != null)
                              GToolbarButton(
                                icon: Icons.search_rounded,
                                tooltip: '搜索',
                                onTap: widget.onSearch,
                              ),
                          ]
                        : null,
                  ),
          ),
        ],
      )),
    );
  }

  Widget _buildAndroidHeader(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final source = settings.source;
    final color = switch (source) {
      'qq' => const Color(0xFF31C75A),
      'kuwo' => const Color(0xFFF8C82B),
      _ => const Color(0xFFFF2D55),
    };
    final label = switch (source) {
      'netease' => '红源',
      'qq' => '绿源',
      'kuwo' => '黄源',
      _ => AppConfig.browsingMusicSources[source] ?? source
    };
    return MobilePageToolbar(
      title: '探索',
      scrollController: _pageScroll,
      leading: PopupMenuButton<String>(
        tooltip: '选择音乐源',
        onSelected: settings.setSource,
        itemBuilder: (_) => AppConfig.browsingMusicSources.entries
            .map((entry) =>
                PopupMenuItem(value: entry.key, child: Text(entry.value)))
            .toList(),
        child: SizedBox(
            height: 40,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  width: 12.5,
                  height: 12.5,
                  decoration:
                      BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 7),
              Text(label,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600)),
            ])),
      ),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
            width: 40,
            height: 40,
            child: IconButton(
                tooltip: '听歌识曲',
                onPressed: () async {
                  final query = await Navigator.of(context, rootNavigator: true)
                      .push<String>(MaterialPageRoute(
                          builder: (_) => const MusicRecognitionPage()));
                  if (!context.mounted || query == null) return;
                  final onRecognized = widget.onRecognized;
                  if (onRecognized != null) {
                    onRecognized(query);
                  } else {
                    Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => SearchView(initialQuery: query)));
                  }
                },
                padding: EdgeInsets.zero,
                icon: RoamingWaveGlyph(
                    size: 20, color: Theme.of(context).colorScheme.onSurface))),
        SizedBox(
            width: 40,
            height: 40,
            child: IconButton(
                tooltip: '搜索',
                onPressed: widget.onSearch,
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.search_rounded, size: 22))),
      ]),
    );
  }

  List<Widget> _buildAndroidSections(BuildContext context, List<Song>? daily) {
    final albums = _albums.data;
    final charts = _charts.data;
    return [
      SliverToBoxAdapter(
          child: _mobileSection(context, '专属精选',
              first: true,
              trailing: SizedBox(
                  height: 40,
                  child: GPressScale(
                      onTap: _openArchive,
                      child: Center(
                          child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: .055),
                            borderRadius: BorderRadius.circular(20)),
                        child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.history_rounded, size: 14),
                              SizedBox(width: 4),
                              Text('往期',
                                  style: TextStyle(fontSize: 12, height: 1.15)),
                              Icon(Icons.chevron_right_rounded, size: 13)
                            ]),
                      )))))),
      SliverToBoxAdapter(
          child: Column(children: [
        if (_daily.error != null)
          _buildSectionError(context,
              title: '专属精选', hasData: daily != null, onRetry: _reloadDaily),
        if (daily != null && daily.isNotEmpty)
          _buildMobileFeatures(context, daily)
        else if (_daily.loading != null)
          _buildHeroSkeleton(context)
        else if (daily != null)
          const GEmptyState(
              icon: Icons.music_off_rounded, text: '暂时没有推荐歌曲，稍后再来看看'),
      ])),
      SliverToBoxAdapter(child: _mobileSection(context, '最近播放')),
      SliverToBoxAdapter(child: Builder(builder: _buildRecent)),
      SliverToBoxAdapter(child: _mobileSection(context, '此刻想听')),
      SliverToBoxAdapter(child: Builder(builder: _buildMobileRoaming)),
      SliverToBoxAdapter(
          child: _mobileSection(context, '精选歌单',
              trailing: _playlistHeaderActions(context))),
      SliverToBoxAdapter(child: _buildRecommendedPlaylists(context)),
      SliverToBoxAdapter(child: _mobileSection(context, '常听艺人的新作')),
      SliverToBoxAdapter(child: Builder(builder: _buildArtistReleases)),
      SliverToBoxAdapter(
        child: _mobileSection(
          context,
          '新歌速递',
          trailing: daily != null && daily.isNotEmpty
              ? Semantics(
                  button: true,
                  label: '查看全部新歌速递',
                  child: GPressScale(
                    key: const ValueKey('home-new-songs-all'),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => PlaylistDetailView(
                          playlist: Playlist(id: 0, name: '新歌速递'),
                          musicApi: _api,
                          loader: () async => daily,
                        ),
                      ),
                    ),
                    borderRadius: BorderRadius.circular(20),
                    child:
                        _headerPill(context, '全部', Icons.chevron_right_rounded),
                  ),
                )
              : null,
        ),
      ),
      SliverToBoxAdapter(child: _buildMobileNewSongs(context, daily)),
      SliverToBoxAdapter(
        child: _mobileSection(
          context,
          '新碟上架',
          trailing: Semantics(
            button: true,
            label: '查看全部新碟上架',
            child: GPressScale(
              key: const ValueKey('home-albums-all'),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) =>
                      NewAlbumsView(api: _api, initialAlbums: albums),
                ),
              ),
              borderRadius: BorderRadius.circular(20),
              child: _headerPill(context, '全部', Icons.chevron_right_rounded),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(child: _buildMobileNewAlbums(context)),
      SliverToBoxAdapter(
        child: _mobileSection(
          context,
          '榜单',
          trailing: Semantics(
            button: true,
            label: '查看全部榜单',
            child: GPressScale(
              key: const ValueKey('home-charts-all'),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => ChartsView(api: _api, initialCharts: charts),
                ),
              ),
              borderRadius: BorderRadius.circular(20),
              child: _headerPill(context, '全部', Icons.chevron_right_rounded),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(child: _buildCharts(context)),
    ];
  }

  Widget _buildMobileNewSongs(BuildContext context, List<Song>? songs) {
    return Column(children: [
      if (_daily.error != null)
        _buildSectionError(context,
            title: '新歌速递', hasData: songs != null, onRetry: _reloadDaily),
      if (songs == null && _daily.loading != null)
        const GSkeletonList(itemCount: 3)
      else if (songs != null && songs.isEmpty)
        const GEmptyState(icon: Icons.music_off_rounded, text: '暂时没有新歌，稍后再来看看')
      else if (songs != null)
        for (var index = 0; index < math.min(songs.length, 4); index++)
          SongRow(
            song: songs[index],
            onTap: () => _play(context, songs, index),
          ),
    ]);
  }

  Widget _buildMobileNewAlbums(BuildContext context) {
    final albums = _albums.data;
    return Column(children: [
      if (_albums.error != null)
        _buildSectionError(context,
            title: '新碟上架', hasData: albums != null, onRetry: _reloadAlbums),
      if (albums != null)
        _buildAlbums(context, albums)
      else if (_albums.loading != null)
        _buildAlbumSkeleton(context),
    ]);
  }

  Future<void> _openArchive() async {
    final archive = DailyArchive(context.read<SettingsController>().source);
    final history = archive.previous(DateTime.now());
    final selected = await showModalBottomSheet<MapEntry<String, List<Song>>>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
        builder: (sheet) => FutureBuilder<Map<String, List<Song>>>(
            future: history,
            builder: (_, snapshot) => SafeArea(
                    child: ListView(shrinkWrap: true, children: [
                  const ListTile(title: Text('往期每日推荐')),
                  if (snapshot.hasError)
                    const ListTile(title: Text('读取本机记录失败'))
                  else if (!snapshot.hasData)
                    const Center(child: CircularProgressIndicator())
                  else if (snapshot.data!.isEmpty)
                    const ListTile(title: Text('暂无往期记录，从今天起在本机保留最近 7 期'))
                  else
                    for (final entry in snapshot.data!.entries.take(7))
                      ListTile(
                          title: Text(entry.key),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.pop(sheet, entry)),
                ]))));
    if (!mounted || selected == null) return;
    Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => PlaylistDetailView(
            playlist: Playlist(id: 0, name: '每日推荐 ${selected.key}'),
            musicApi: _api,
            loader: () async => selected.value)));
  }

  Widget _mobileSection(BuildContext context, String title,
          {bool first = false, Widget? trailing}) =>
      Padding(
          padding: EdgeInsets.fromLTRB(
              18, first ? 28 : Space.xl, 18, first ? 10.6 : Space.md),
          child: Semantics(
              label: title,
              header: true,
              explicitChildNodes: true,
              child: trailing == null
                  ? ExcludeSemantics(
                      child: Text(title,
                          style: const TextStyle(
                              fontSize: 20,
                              height: 1.13,
                              fontWeight: FontWeight.w700)))
                  : MediaQuery.textScalerOf(context).scale(14) > 18.2
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                              _sectionTitle(title),
                              const SizedBox(height: 8),
                              trailing
                            ])
                      : Row(children: [
                          Expanded(child: _sectionTitle(title)),
                          trailing
                        ])));

  Widget _sectionTitle(String title) => ExcludeSemantics(
      child: Text(title,
          style: const TextStyle(
              fontSize: 20, height: 1.13, fontWeight: FontWeight.w700)));

  Widget _playlistHeaderActions(BuildContext context) {
    final source = context.watch<SettingsController>().source;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      PopupMenuButton<String>(
        key: const ValueKey('home-playlist-filter'),
        tooltip: '选择歌单分类',
        onSelected: (value) {
          final category = value == '推荐' ? null : value;
          if (category == _playlistCategory) return;
          setState(() {
            _playlistCategory = category;
            _playlists.data = null;
          });
          _reloadPlaylists(replace: true);
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: '推荐', child: Text('推荐')),
          const PopupMenuItem(value: '全部', child: Text('全部')),
          if (source == 'netease')
            for (final group in _api.getPlaylistCategories())
              for (final category in group.categories)
                PopupMenuItem(value: category.name, child: Text(category.name)),
        ],
        child: _headerPill(context, _playlistCategory ?? '推荐',
            Icons.keyboard_arrow_down_rounded),
      ),
      const SizedBox(width: 5.4),
      Semantics(
          button: true,
          label: '查看全部歌单',
          child: GestureDetector(
              key: const ValueKey('home-playlist-all'),
              onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(
                  builder: (_) => const PlaylistsView(title: '歌单'))),
              child: _headerPill(context, '全部', Icons.chevron_right_rounded))),
    ]);
  }

  Widget _headerPill(BuildContext context, String label, IconData icon) =>
      DecoratedBox(
          decoration: BoxDecoration(
              color: Theme.of(context)
                  .colorScheme
                  .onSurface
                  .withValues(alpha: .055),
              borderRadius: BorderRadius.circular(20)),
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(label,
                    style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
                Icon(icon,
                    size: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ])));

  Widget _buildCharts(BuildContext context) {
    final charts = _charts.data;
    return Column(children: [
      if (_charts.error != null)
        _buildSectionError(context,
            title: '榜单', hasData: charts != null, onRetry: _reloadCharts),
      if (charts == null && _charts.loading != null)
        _buildMobileCardSkeleton(context)
      else if (charts != null && charts.isEmpty)
        const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Text('暂时没有榜单，稍后再来看看'))
      else if (charts != null)
        SizedBox(
            height: _playlistCardHeight(context),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              itemCount: charts.length,
              separatorBuilder: (_, __) => const SizedBox(width: 11),
              itemBuilder: (_, index) => SizedBox(
                  width: 151,
                  child: PlaylistCard(
                      playlist: charts[index],
                      onTap: () {
                        final chart = charts[index];
                        Navigator.of(context).push<void>(MaterialPageRoute(
                            builder: (_) => PlaylistDetailView(
                                playlist: chart,
                                musicApi: _api,
                                loader: () => _api.getTopListDetail(chart.id,
                                    source: chart.source ??
                                        context
                                            .read<SettingsController>()
                                            .source))));
                      })),
            )),
    ]);
  }

  Widget _buildMobileFeatures(BuildContext context, List<Song> daily) {
    final personalActive = context.select<RoamingController?, bool>(
        (r) => r?.active == true && r?.session.modeId == null);
    final extra = (MediaQuery.textScalerOf(context).scale(28) - 28)
        .clamp(0, double.infinity);
    final width = extra > 5.6
        ? MediaQuery.sizeOf(context).width - 36
        : MediaQuery.sizeOf(context).width * .756;
    return SizedBox(
        height: _mobileFeatureHeight(context),
        child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            children: [
              SizedBox(
                  width: width,
                  child: MobileFeatureCard(
                      title: '每日推荐',
                      subtitle: '从 ${daily.first.artistNames} 出发，发现更多喜欢',
                      detail: '${daily.length} 首 · 稳一点',
                      onTap: () => _openDailyPlaylist(context, daily),
                      onPlay: () => _play(context, daily, 0))),
              const SizedBox(width: 11),
              SizedBox(
                  key: const ValueKey('home-personal-recommendation'),
                  width: width,
                  child: MobileFeatureCard(
                      title: '为你推荐',
                      roaming: true,
                      subtitle:
                          personalActive ? '正在为你推荐，点击返回播放页' : '好音乐，顺着你的口味继续',
                      detail: '音乐漫游 · 随时开听',
                      onTap: () => startMusicRoaming(context))),
            ]));
  }

  double _mobileFeatureHeight(BuildContext context) =>
      171.4 +
      (MediaQuery.textScalerOf(context).scale(28) - 28)
              .clamp(0, double.infinity) *
          8;

  void _openDailyPlaylist(BuildContext context, List<Song> daily) {
    Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => PlaylistDetailView(
            playlist: Playlist(id: 0, name: '每日推荐'),
            loader: () async => daily,
            musicApi: _api)));
  }

  Widget _buildArtistReleases(BuildContext context) {
    final auth = context.watch<AuthController?>();
    if (auth?.isLoggedIn != true) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: MusicGlassSurface(
          radius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('登录后，根据你常听的歌手为你找新作'),
              const SizedBox(height: 8),
              GButton(
                  label: '登录',
                  filled: false,
                  onTap: auth == null
                      ? null
                      : () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                              builder: (_) => const LoginView()))),
            ]),
          ),
        ),
      );
    }
    final releases = _releases.data;
    return Column(children: [
      if (_releases.error != null)
        _buildSectionError(context,
            title: '常听艺人的新作',
            hasData: releases != null && releases.isNotEmpty,
            onRetry: () => _reloadReleases(forceRefresh: true)),
      if (releases == null && _releases.error == null)
        _buildAlbumSkeleton(context)
      else if (releases != null && releases.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: MusicGlassSurface(
            radius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(children: [
                Icon(Icons.album_outlined,
                    size: 19,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _releasesHasProfile
                        ? '你常听的歌手最近没有新作，过段时间再来看看'
                        : '多听几首歌、收藏喜欢的歌手，这里会为你找他们的新作',
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ]),
            ),
          ),
        )
      else if (releases != null)
        SizedBox(
          height: _albumSectionHeight(context) +
              MediaQuery.textScalerOf(context).scale(11) * 1.3 * 2 +
              4,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            itemCount: releases.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (context, i) => _ArtistReleaseCard(
              release: releases[i],
              onTap: () => _openRelease(context, releases[i]),
            ),
          ),
        ),
    ]);
  }

  void _openRelease(BuildContext context, ArtistRelease release) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaylistDetailView(
          kind: PlaylistDetailKind.album,
          playlist: Playlist(
            id: int.tryParse(release.albumId) ?? 0,
            sourceId: release.albumId,
            name: release.albumName,
            source: release.source,
            coverUrl: release.coverUrl,
          ),
          loader: () =>
              _api.getAlbumDetail(release.albumId, source: release.source),
        ),
      ),
    );
  }

  Widget _buildRecent(BuildContext context) {
    final auth = context.watch<AuthController?>();
    final current = context.select<PlayerController?, Song?>((p) => p?.current);
    final songs = _recent.data?.map((song) {
      if (current != null &&
          current.source == song.source &&
          current.id == song.id &&
          current.name != current.id &&
          (song.name.isEmpty || song.name == song.id)) {
        return current;
      }
      return song;
    }).toList(growable: false);
    if (auth?.isLoggedIn != true) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: MusicGlassSurface(
            child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('登录后查看最近播放的音乐'),
            const SizedBox(height: 8),
            GButton(
                label: '登录',
                filled: false,
                onTap: auth == null
                    ? null
                    : () => Navigator.of(context).push<void>(
                        MaterialPageRoute(builder: (_) => const LoginView()))),
          ]),
        )),
      );
    }
    return Column(children: [
      if (_recent.error != null)
        _buildSectionError(context,
            title: '最近播放', hasData: songs != null, onRetry: _reloadRecent),
      if (songs == null && _recent.error == null)
        _buildMobileCardSkeleton(context)
      else if (songs != null && songs.isEmpty)
        const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            child: Text('暂无播放记录，听过的歌曲会显示在这里'))
      else if (songs != null)
        SizedBox(
          height: 151 +
              8.1 +
              MediaQuery.textScalerOf(context).scale(13) * 1.3 +
              MediaQuery.textScalerOf(context).scale(11) * 1.3,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            itemCount: songs.length,
            separatorBuilder: (_, __) => const SizedBox(width: 11),
            itemBuilder: (context, index) {
              final song = songs[index];
              return GPressScale(
                onTap: () => _play(context, songs, index),
                child: SizedBox(
                    width: 151,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AsyncCover(
                            url: song.album.picUrl, size: 151, radius: 8),
                        const SizedBox(height: 4),
                        Text(song.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, height: 1.3)),
                        Text(song.artistNames,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11,
                                height: 1.3,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant)),
                      ],
                    )),
              );
            },
          ),
        ),
    ]);
  }

  Widget _buildMobileRoaming(BuildContext context) =>
      const RoamingSection(showHeading: false, compact: true);

  Widget _buildMobileCardSkeleton(BuildContext context) => SizedBox(
      height: _playlistCardHeight(context),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        itemCount: 3,
        separatorBuilder: (_, __) => const SizedBox(width: 11),
        itemBuilder: (_, __) => const SizedBox(
            width: 151,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GSkeleton(width: 151, height: 151, radius: 10),
                SizedBox(height: 8),
                GSkeleton(width: 132, height: 16)
              ],
            )),
      ));

  double _playlistCardHeight(BuildContext context) =>
      151 +
      14 +
      MediaQuery.textScalerOf(context).scale(13) * 2.5 +
      MediaQuery.textScalerOf(context).scale(11.5) * 1.2;

  Widget _buildRecommendedPlaylists(BuildContext context) {
    final playlists = _playlists.data;
    return Column(children: [
      if (_playlists.error != null)
        _buildSectionError(context,
            title: '精选歌单',
            hasData: playlists != null,
            onRetry: _reloadPlaylists),
      if (playlists == null && _playlists.loading != null)
        _buildMobileCardSkeleton(context)
      else if (playlists != null && playlists.isEmpty)
        const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            child: Text('暂时没有推荐歌单，稍后再来看看'))
      else if (playlists != null)
        SizedBox(
            height: _playlistCardHeight(context),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              itemCount: playlists.length,
              separatorBuilder: (_, __) => const SizedBox(width: 11),
              itemBuilder: (context, index) => SizedBox(
                width: 151,
                child: PlaylistCard(
                    playlist: playlists[index],
                    onTap: () =>
                        _openRecommendedPlaylist(context, playlists[index])),
              ),
            )),
    ]);
  }

  void _openRecommendedPlaylist(BuildContext context, Playlist playlist) {
    final source = playlist.source ?? context.read<SettingsController>().source;
    Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => PlaylistDetailView(
              playlist: playlist,
              musicApi: _api,
              loader: () async {
                final songs = <Song>[];
                var offset = 0;
                while (true) {
                  final page = await _api.getPlaylistPage(playlist.detailId,
                      source: source, offset: offset);
                  songs.addAll(page.songs);
                  if (!page.hasMore ||
                      page.songs.isEmpty ||
                      page.nextOffset <= offset) {
                    return songs;
                  }
                  offset = page.nextOffset;
                }
              },
            )));
  }

  Widget _buildHeroSkeleton(BuildContext context) {
    if (_androidCompactLayout(context)) {
      final large = MediaQuery.textScalerOf(context).scale(28) > 33.6;
      final width = MediaQuery.sizeOf(context).width;
      return SizedBox(
          height: _mobileFeatureHeight(context),
          child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              children: [
                GSkeleton(
                    width: large ? width - 36 : width * .756,
                    height: _mobileFeatureHeight(context),
                    radius: 14),
                const SizedBox(width: 11),
                GSkeleton(
                    width: large ? width - 36 : width * .756,
                    height: _mobileFeatureHeight(context),
                    radius: 14),
              ]));
    }
    if (MediaQuery.sizeOf(context).width < GBreakpoints.compact) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: GSkeleton(
          width: double.infinity,
          height: _featureHeight(context),
          radius: 20,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: SizedBox(
        height: _featureHeight(context),
        child: const Row(
          children: [
            GSkeleton(width: 112, height: 112, radius: 8),
            SizedBox(width: 16),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GSkeleton(width: 64, height: 12),
                  SizedBox(height: 12),
                  GSkeleton(width: double.infinity, height: 22),
                  SizedBox(height: 14),
                  GSkeleton(width: 88, height: 14),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  double _albumSectionHeight(BuildContext context) =>
      _albumCoverSize(context) +
      (Theme.of(context).platform == TargetPlatform.android ? 20 : 26) +
      MediaQuery.textScalerOf(context).scale(_albumTitleSize(context)) * 1.35;

  Widget _buildAlbumSkeleton(BuildContext context) {
    return SizedBox(
      height: _albumSectionHeight(context),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        itemCount: 5,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GSkeleton(
              width: _albumCoverSize(context),
              height: _albumCoverSize(context),
              radius: 10,
            ),
            const SizedBox(height: 10),
            GSkeleton(
              width: _albumCoverSize(context),
              height: _albumTitleSize(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlbums(BuildContext context, List<Album> albums) {
    if (albums.isEmpty) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 132),
        child: const GEmptyState(
          icon: Icons.album_outlined,
          text: '暂时没有新专辑',
        ),
      );
    }
    return SizedBox(
      height: _albumSectionHeight(context),
      child: ListView.separated(
        controller: _albumController,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: albums.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (context, i) => _AlbumCard(
          album: albums[i],
          key: ValueKey(albums[i].detailId),
          onTap: () => _openAlbum(context, albums[i]),
        ),
      ),
    );
  }

  Widget _buildSectionError(
    BuildContext context, {
    required String title,
    required bool hasData,
    required VoidCallback onRetry,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$title${hasData ? '刷新' : '加载'}失败，请稍后重试',
            style: TextStyle(
              fontSize: TypeScale.body,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          GButton(label: '重试$title', filled: false, onTap: onRetry),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, {bool refreshing = false}) {
    if (_mobileLayout(context)) {
      return GPageHeader(
        title: widget.onSearch == null ? widget.title : '探索',
        inlineActions: true,
        actions: [
          if (widget.onBrowse != null)
            GToolbarButton(
                icon: Icons.explore_outlined,
                tooltip: '发现',
                onTap: widget.onBrowse),
          if (widget.onSearch != null)
            GToolbarButton(
                icon: Icons.search_rounded,
                tooltip: '搜索',
                onTap: widget.onSearch)
        ],
        subtitle: widget.subtitle,
      );
    }
    return GPageHeader(
      title: widget.title,
      subtitle: widget.subtitle ?? '${_greeting()}，看看今天的新鲜声音',
      actions: [
        if (widget.onBrowse != null)
          GToolbarButton(
              icon: Icons.explore_outlined,
              tooltip: '发现',
              onTap: widget.onBrowse),
        if (widget.onSearch != null)
          GToolbarButton(
              icon: Icons.search_rounded,
              tooltip: '搜索',
              onTap: widget.onSearch),
        GToolbarButton(
          icon: Icons.refresh_rounded,
          tooltip: '刷新',
          disabled: refreshing,
          onTap: _reload,
        ),
      ],
    );
  }

  Widget _buildAlbumHeaderAction(BuildContext context, int albumCount) {
    final count = Text(
      '$albumCount 张',
      style: TextStyle(
        fontSize: 12,
        color: Theme.of(context).colorScheme.outline,
      ),
    );
    final platform = Theme.of(context).platform;
    final desktop = platform == TargetPlatform.macOS ||
        platform == TargetPlatform.windows ||
        platform == TargetPlatform.linux;
    if (!desktop) {
      return count;
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        count,
        const SizedBox(width: 8),
        GIconButton(
          icon: Icons.arrow_back_rounded,
          tooltip: '上一组专辑',
          size: 18,
          padding: 7,
          disabled: _albumAtStart,
          backgroundColor: Colors.transparent,
          onTap: () => _scrollAlbums(context, -1),
        ),
        const SizedBox(width: 2),
        GIconButton(
          icon: Icons.arrow_forward_rounded,
          tooltip: '下一组专辑',
          size: 18,
          padding: 7,
          disabled: _albumAtEnd || albumCount == 0,
          backgroundColor: Colors.transparent,
          onTap: () => _scrollAlbums(context, 1),
        ),
      ],
    );
  }

  Widget _buildHero(BuildContext context, List<Song> daily) {
    if (daily.isEmpty) return const SizedBox.shrink();
    if (_androidCompactLayout(context)) {
      return _buildCompactFeature(context, daily);
    }
    if (MediaQuery.sizeOf(context).width < GBreakpoints.compact) {
      return _buildFeaturedArtwork(context, daily);
    }
    final scheme = Theme.of(context).colorScheme;
    final hero = daily.first;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: SizedBox(
        height: _featureHeight(context),
        child: Row(
          children: [
            GPressScale(
              onTap: () => _play(context, daily, 0),
              child: Semantics(
                label: '播放 ${hero.name}',
                child:
                    AsyncCover(url: hero.album.picUrl, size: 112, radius: 10),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '今日主推',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: _mobileLayout(context) ? 13 : TypeScale.small,
                      fontWeight: TypeScale.medium,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    hero.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: TypeScale.title,
                      height: 1.15,
                      fontWeight: TypeScale.bold,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: ArtistNamesLink(
                          artists: hero.artists,
                          source: hero.source,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize:
                                _mobileLayout(context) ? 15 : TypeScale.body,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      GIconButton(
                        icon: Icons.play_arrow_rounded,
                        tooltip: '播放每日推荐',
                        filled: true,
                        onTap: () => _play(context, daily, 0),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactFeature(BuildContext context, List<Song> daily) {
    final song = daily.first;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Container(
        height: _featureHeight(context),
        padding: const EdgeInsets.fromLTRB(18, 16, 10, 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [scheme.primaryContainer, scheme.surfaceContainer],
          ),
          border:
              Border.all(color: scheme.outlineVariant.withValues(alpha: .25)),
        ),
        child: LayoutBuilder(builder: (context, bounds) {
          final coverSize = (bounds.maxWidth * .46).clamp(88.0, 158.0);
          return Row(children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('今日主推',
                      style: TextStyle(
                          fontSize: 12,
                          color: legibleAccent(context),
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(song.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 24,
                          height: 1.12,
                          letterSpacing: -.7,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface)),
                  const SizedBox(height: 4),
                  ArtistNamesLink(
                      artists: song.artists,
                      source: song.source,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13, color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  GIconButton(
                      icon: Icons.play_arrow_rounded,
                      tooltip: '播放每日推荐',
                      size: 24,
                      padding: 12,
                      tint: scheme.onPrimary,
                      backgroundColor: scheme.primary,
                      onTap: () => _play(context, daily, 0)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Semantics(
              button: true,
              label: '播放 ${song.name}',
              onTap: () => _play(context, daily, 0),
              child: GPressScale(
                  onTap: () => _play(context, daily, 0),
                  child: RecordSleeve(
                      size: coverSize,
                      cover: AsyncCover(
                          url: song.album.picUrl,
                          size: coverSize,
                          radius: 11))),
            ),
          ]);
        }),
      ),
    );
  }

  Widget _buildFeaturedArtwork(BuildContext context, List<Song> daily) {
    final song = daily.first;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: SizedBox(
        height: _featureHeight(context),
        child: LayoutBuilder(builder: (context, box) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(30),
            child: Stack(fit: StackFit.expand, children: [
              GPressScale(
                onTap: () => _play(context, daily, 0),
                child: Semantics(
                  button: true,
                  label: '播放 ${song.name}',
                  child: AsyncCover(
                      url: song.album.picUrl, size: box.maxWidth, radius: 0),
                ),
              ),
              const IgnorePointer(
                  child: DecoratedBox(
                decoration: BoxDecoration(
                    gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x1A000000),
                    Colors.transparent,
                    Color(0x66000000)
                  ],
                  stops: [0, .4, 1],
                )),
              )),
              Positioned(
                left: 16,
                top: 16,
                child: MusicGlassSurface(
                  radius: BorderRadius.circular(999),
                  blur: true,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                    child: Text('今日主推',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface)),
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: MusicGlassSurface(
                  blur: true,
                  radius: BorderRadius.circular(22),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
                    child: Row(children: [
                      Expanded(
                          child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(song.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 22,
                                  height: 1.2,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface)),
                          const SizedBox(height: 6),
                          ArtistNamesLink(
                              artists: song.artists,
                              source: song.source,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant)),
                        ],
                      )),
                      const SizedBox(width: 8),
                      GIconButton(
                          icon: Icons.play_arrow_rounded,
                          tooltip: '播放每日推荐',
                          size: 28,
                          padding: 12,
                          tint: scheme.onPrimary,
                          backgroundColor: scheme.primary,
                          onTap: () => _play(context, daily, 0)),
                    ]),
                  ),
                ),
              ),
            ]),
          );
        }),
      ),
    );
  }

  void _play(BuildContext context, List<Song> songs, int index) {
    context.read<PlayerController>().playQueue(songs, index: index);
  }

  void _openAlbum(BuildContext context, Album album) {
    final source = context.read<SettingsController>().source;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaylistDetailView(
          kind: PlaylistDetailKind.album,
          playlist: Playlist(
            id: album.id,
            name: album.name,
            source: source,
            coverUrl: album.picUrl,
          ),
          loader: () => _api.getAlbumDetail(
            album.detailId,
            source: source,
          ),
        ),
      ),
    );
  }
}

class _DiscoverSection<T> {
  List<T>? data;
  Object? error;
  Future<void>? loading;
}

/// 每日推荐：序号 + 封面（前 3 名红色高亮，网易云榜单风格）
class _RankCover extends StatelessWidget {
  const _RankCover({
    required this.index,
    required this.coverUrl,
    required this.scheme,
  });

  final int index;
  final String? coverUrl;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final top = index < 3;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 30,
          child: Text(
            '${index + 1}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: top ? 15 : 13,
              fontWeight: top ? FontWeight.w800 : FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: top ? scheme.primary : scheme.outline,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: AsyncCover(url: coverUrl, size: 48, radius: 10),
        ),
      ],
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({super.key, required this.album, required this.onTap});

  final Album album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final coverSize = _albumCoverSize(context);
    return GPressScale(
      onTap: onTap,
      child: SizedBox(
        width: coverSize,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AsyncCover(url: album.picUrl, size: coverSize, radius: 10),
            const SizedBox(height: 10),
            Text(
              album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: _albumTitleSize(context),
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: scheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArtistReleaseCard extends StatelessWidget {
  const _ArtistReleaseCard({required this.release, required this.onTap});

  final ArtistRelease release;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final coverSize = _albumCoverSize(context);
    final date = release.publishDate;
    final dateText = date == null
        ? release.artistName
        : '${release.artistName} · ${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    return GPressScale(
      onTap: onTap,
      child: SizedBox(
        width: coverSize,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AsyncCover(url: release.coverUrl, size: coverSize, radius: 10),
            const SizedBox(height: 10),
            Text(
              release.albumName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: _albumTitleSize(context),
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: scheme.onSurface,
              ),
            ),
            Text(
              dateText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool _mobileLayout(BuildContext context) {
  final platform = Theme.of(context).platform;
  return platform == TargetPlatform.android || platform == TargetPlatform.iOS;
}

bool _androidCompactLayout(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.android &&
    MediaQuery.sizeOf(context).width < GBreakpoints.compact;

bool _androidHomeLayout(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.android &&
    MediaQuery.sizeOf(context).width < GBreakpoints.sidebar;

double _albumCoverSize(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.android
        ? 132
        : _mobileLayout(context)
            ? 160
            : 140;

double _albumTitleSize(BuildContext context) =>
    _mobileLayout(context) ? 15 : 13;
