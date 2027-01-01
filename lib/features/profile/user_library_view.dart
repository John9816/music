import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/user_api.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/models/song.dart';
import '../playlists/create_playlist_dialog.dart';
import '../../core/player/player_controller.dart';
import '../../core/services/song_download_service.dart';
import '../../core/services/user_playlist_library.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/async_cover.dart';
import '../../widgets/glass.dart';
import '../../widgets/collection_detail_app_bar.dart';
import '../../widgets/song_action_menu.dart';
import '../../widgets/song_favorite_button.dart';
import '../../widgets/song_row.dart';
import '../library/collection_header.dart';
import '../home/desktop_navigation.dart';
import '../home/desktop_action_menu.dart';
import '../playlists/android_detail_sort.dart';
import '../playlists/desktop_collection.dart';
import 'desktop_library_sort.dart';

/// 通用的用户歌曲列表页（收藏 / 播放历史 / 歌单详情等）。
class UserLibraryView extends StatefulWidget {
  const UserLibraryView({
    super.key,
    required this.title,
    required this.loader,
    this.coverUrl,
    this.playlist,
    this.api,
    this.embedded = false,
    this.active = true,
    this.onRemove,
    this.onClear,
    this.onSync,
    this.playlistSession,
    this.kind = UserLibraryKind.playlist,
  });

  factory UserLibraryView.fromPlaylist({
    required Map<String, dynamic> playlist,
    required UserApi api,
    required String id,
    required String token,
  }) {
    final source = playlist['source']?.toString().trim();
    final sourceId = playlist['sourceId']?.toString().trim();
    final canSync = source != null &&
        source.isNotEmpty &&
        source != 'local' &&
        sourceId != null &&
        sourceId.isNotEmpty;
    return UserLibraryView(
      title: userPlaylistName(playlist),
      coverUrl: userPlaylistCoverUrl(playlist),
      playlist: playlist,
      api: api,
      loader: () async =>
          (await api.getUserPlaylistSongs(id, token)).map(itemToSong).toList(),
      playlistSession: token,
      onSync: canSync ? () => api.syncPlaylist(id, token) : null,
      onRemove: UserApi.isFavoritePlaylist(playlist)
          ? null
          : (song) async {
              final recordId = song.libraryId;
              if (recordId == null || recordId.isEmpty) {
                throw StateError('歌曲记录暂不可用，请刷新歌单');
              }
              await api.deleteUserPlaylistSong(id, recordId, token);
            },
    );
  }

  final Map<String, dynamic>? playlist;
  final UserApi? api;
  final String title;
  final String? coverUrl;
  final Future<List<Song>> Function() loader;
  final bool embedded;
  final bool active;
  final Future<void> Function(Song song)? onRemove;
  final Future<void> Function(List<Song> songs)? onClear;
  final Future<void> Function()? onSync;
  final String? playlistSession;
  final UserLibraryKind kind;

  @override
  State<UserLibraryView> createState() => _UserLibraryViewState();
}

/// Describes the source of this list explicitly. Titles are user content and
/// must not be used to decide whether a playlist is history or favorites.
enum UserLibraryKind { favorites, history, playlist }

class _UserLibraryViewState extends State<UserLibraryView> {
  Future<List<Song>>? _future;
  Future<List<Song>>? _loadingFuture;
  final _scroll = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String _sortMode = 'default';
  DetailOrder _desktopOrder = DetailOrder.original;
  DesktopLibraryOrder? _libraryOrder;
  DesktopLibraryOrder get _currentOrder =>
      _libraryOrder ??
      (_history ? DesktopLibraryOrder.recent : DesktopLibraryOrder.custom);
  bool _mutating = false;
  bool _filterLiked = false;
  bool _downloading = false;
  bool get _savedPlaylist =>
      widget.playlist != null && UserApi.isFavoritePlaylist(widget.playlist!);
  bool _selectionMode = false;
  bool _searchOpen = false;
  bool _hasLoaded = false;
  List<Song> _loadedSongs = const <Song>[];
  final Set<String> _selected = <String>{};

  @override
  void initState() {
    super.initState();
    UserPlaylistLibrary.instance.addListener(_onLibraryChanged);
    if (widget.active) _future = _startLoad(opening: true);
  }

  @override
  void didUpdateWidget(covariant UserLibraryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final contentChanged = oldWidget.kind != widget.kind ||
        (widget.kind == UserLibraryKind.playlist &&
            (oldWidget.playlistSession != widget.playlistSession ||
                oldWidget.title != widget.title ||
                oldWidget.playlist?['id'] != widget.playlist?['id']));
    if (contentChanged) {
      _future = null;
      _loadingFuture = null;
      _loadedSongs = const <Song>[];
      _hasLoaded = false;
      _searchController.clear();
      _query = '';
      _desktopOrder = DetailOrder.original;
      _libraryOrder = null;
      _filterLiked = false;
      _searchOpen = false;
      _selectionMode = false;
      _selected.clear();
    }
    if (widget.active && (!oldWidget.active || contentChanged)) {
      _reload(opening: true);
    }
  }

  @override
  void dispose() {
    UserPlaylistLibrary.instance.removeListener(_onLibraryChanged);
    _scroll.dispose();
    _searchController.dispose();
    super.dispose();
  }

  bool _syncingOnOpen = false;
  void _onLibraryChanged() {
    if (!_syncingOnOpen && !_history && widget.active) _reload();
  }

  bool get _favorites => widget.kind == UserLibraryKind.favorites;
  bool get _history => widget.kind == UserLibraryKind.history;

  Future<List<Song>> _startLoad({bool opening = false}) {
    final sync = widget.onSync;
    final session = widget.playlistSession;
    final shouldSync = opening &&
        !_syncingOnOpen &&
        sync != null &&
        widget.kind == UserLibraryKind.playlist &&
        context.read<SettingsController?>()?.syncPlaylistsOnOpen == true &&
        (session == null || context.read<AuthController?>()?.token == session);
    final load = widget.loader;
    final future = Future<List<Song>>.sync(() async {
      if (shouldSync) {
        _syncingOnOpen = true;
        try {
          await sync();
        } catch (_) {
          if (mounted && widget.active && widget.loader == load) {
            _message('同步失败，已改为读取已保存的歌单');
          }
        } finally {
          _syncingOnOpen = false;
        }
        if (!mounted ||
            !widget.active ||
            widget.playlistSession != session ||
            (session != null &&
                context.read<AuthController?>()?.token != session)) {
          return const [];
        }
      }
      return load();
    });
    _loadingFuture = future;
    future.then<void>(
      (_) {
        if (identical(_loadingFuture, future)) _loadingFuture = null;
      },
      onError: (Object error, StackTrace stackTrace) {
        if (identical(_loadingFuture, future)) _loadingFuture = null;
      },
    );
    return future;
  }

  Future<List<Song>>? _reload({bool opening = false}) {
    if (!mounted) return null;
    final future = _startLoad(opening: opening);
    if (!identical(_future, future)) {
      setState(() {
        _future = future;
      });
    }
    return future;
  }

  void _toggleSearch() {
    if (!_searchOpen && _scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _searchOpen = !_searchOpen;
      if (!_searchOpen) {
        _searchController.clear();
        _query = '';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width < GBreakpoints.sidebar;
    final desktop = usesDesktopNavigation(context);
    final bar = desktop
        ? DesktopCollectionToolbar(
            order: _desktopOrder,
            onChanged: (value) => setState(() => _desktopOrder = value),
            showBack: !widget.embedded,
            librarySort: _history || _favorites
                ? DesktopLibrarySort(
                    history: _history,
                    selected: _currentOrder,
                    onChanged: (order) => setState(() => _libraryOrder = order),
                  )
                : null,
            searchLabel: _history
                ? '搜索播放历史'
                : _favorites
                    ? '搜索喜欢的音乐'
                    : '搜索歌曲',
            searchField: _searchOpen
                ? DesktopTrackSearch(
                    key: ObjectKey(this),
                    query: _query,
                    onChanged: (value) => setState(() {
                          _query = value;
                          _searchController.text = value;
                        }))
                : null,
            onToggleSearch: _toggleSearch,
          )
        : CollectionDetailAppBar(
            onBack:
                widget.embedded ? null : () => Navigator.of(context).maybePop(),
            searchOpen: _searchOpen,
            onSearch: _toggleSearch,
            onSort: _showSortMenu);
    final body = SafeArea(top: false, child: _buildBody());
    final content = Material(
        color:
            desktop ? desktopPageColor(context) : _libraryBackground(context),
        child: mobile
            ? Stack(fit: StackFit.expand, children: [
                body,
                Positioned(top: 0, left: 0, right: 0, child: bar)
              ])
            : Column(children: [bar, Expanded(child: body)]));
    if (widget.embedded) return content;
    return Scaffold(body: content);
  }

  Future<void> _unfavoritePlaylist() async {
    if (_mutating || !_savedPlaylist) return;
    final auth = context.read<AuthController>();
    final token = auth.token;
    final session = auth.sessionGeneration;
    final source = widget.playlist!['source']?.toString().trim() ?? '';
    final id = widget.playlist!['sourceId']?.toString().trim() ?? '';
    if (token == null || source.isEmpty || id.isEmpty) {
      _message('无法取消收藏，请刷新歌单后重试');
      return;
    }
    final confirmed = await confirmPlaylistAction(context,
        title: '取消收藏歌单？', content: '歌单会从收藏列表移除。', confirmLabel: '取消收藏');
    if (!mounted || !confirmed || session != auth.sessionGeneration) return;
    setState(() => _mutating = true);
    try {
      await (widget.api ?? UserApi()).removePlaylistFavorite(source, id, token);
      if (!mounted || session != auth.sessionGeneration) return;
      _message('已取消收藏');
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).maybePop();
      }
    } catch (_) {
      if (mounted && session == auth.sessionGeneration) {
        _message('取消收藏失败，请稍后重试');
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _syncPlaylist() async {
    if (_mutating || _syncingOnOpen || widget.onSync == null) return;
    setState(() => _mutating = true);
    try {
      await widget.onSync!();
      if (!mounted) return;
      _message('歌单已同步');
      _reload();
    } catch (error) {
      if (mounted) _message(error.toString());
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Color _libraryBackground(BuildContext context) {
    return Theme.of(context).colorScheme.surfaceContainerLowest;
  }

  Widget _buildBody() {
    final future = _future;
    if (future == null) return const SizedBox.shrink();
    return FutureBuilder<List<Song>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _buildImmersiveLibrary(
            _loadedSongs,
            history: _history,
            loading: !_hasLoaded,
            refreshing: _hasLoaded,
          );
        }
        if (snapshot.hasError) {
          if (_hasLoaded) {
            return _buildImmersiveLibrary(
              _loadedSongs,
              history: _history,
              refreshFailed: true,
            );
          }
          if (usesDesktopNavigation(context)) {
            return Column(children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(48, 12, 48, 0),
                  child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(widget.title,
                          style: const TextStyle(
                              fontSize: 30, fontWeight: FontWeight.w800)))),
              Expanded(
                  child: GEmptyState(
                      icon: Icons.error_outline_rounded,
                      text: '加载失败，请稍后重试',
                      onRetry: _reload)),
            ]);
          }
          return GEmptyState(
            icon: Icons.error_outline_rounded,
            text: '加载失败，请稍后重试',
            onRetry: _reload,
          );
        }
        final songs = snapshot.data ?? const <Song>[];
        _hasLoaded = true;
        _loadedSongs = songs;
        if (_favorites) return _buildFavorites(songs);
        return _buildTrackList(songs, history: _history);
      },
    );
  }

  Widget _buildFavorites(List<Song> songs) {
    return _buildImmersiveLibrary(songs, history: false);
  }

  Future<void> _downloadAll(List<Song> songs) async {
    if (_downloading || songs.isEmpty) return;
    if (usesDesktopNavigation(context)) {
      final confirmed = await confirmPlaylistAction(context,
          title: '下载全部歌曲',
          content: '将下载列表中的 ${songs.length} 首歌曲。',
          confirmLabel: '下载',
          destructive: false);
      if (!mounted || !confirmed) return;
    }
    setState(() => _downloading = true);
    try {
      await _downloadSongs(songs);
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _downloadSongs(List<Song> songs) async {
    final service = context.read<SongDownloadService>();
    final quality = context.read<SettingsController>().downloadQuality;
    final pending = songs.where((song) => !service.isDownloaded(song)).toList();
    if (pending.isEmpty) {
      _message('这些歌曲都已下载');
      return;
    }
    _message('开始下载 ${pending.length} 首歌曲');
    var failed = 0;
    for (final song in pending) {
      try {
        await service.download(song, quality: quality);
      } catch (_) {
        failed++;
      }
    }
    if (!mounted) return;
    _message(failed == 0 ? '全部下载完成' : '下载完成，$failed 首失败');
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Widget _buildTrackList(List<Song> songs, {required bool history}) {
    return _buildImmersiveLibrary(songs, history: history);
  }

  Widget _buildImmersiveLibrary(
    List<Song> songs, {
    required bool history,
    bool loading = false,
    bool refreshing = false,
    bool refreshFailed = false,
    AsyncSnapshot<Set<String>>? likes,
    VoidCallback? retryLikes,
  }) {
    final desktop = usesDesktopNavigation(context);
    final playlist = desktop && widget.kind == UserLibraryKind.playlist;
    if (playlist && _filterLiked && likes == null) {
      return SongFavoritesBuilder(
          api: widget.api,
          builder: (_, snapshot, retry) => _buildImmersiveLibrary(songs,
              history: history,
              loading: loading,
              refreshing: refreshing,
              refreshFailed: refreshFailed,
              likes: snapshot,
              retryLikes: retry));
    }
    final visible = _visibleSongs(playlist && _filterLiked
        ? songs
            .where((song) =>
                likes?.data?.contains('${song.source}:${song.id}') == true)
            .toList()
        : songs);
    final creator = widget.playlist?['creatorName']?.toString().trim();
    final plays = desktop && history
        ? songs.fold<int>(0, (sum, song) => sum + (song.playCount ?? 1))
        : 0;
    final phone = Theme.of(context).platform == TargetPlatform.android &&
        MediaQuery.sizeOf(context).width < GBreakpoints.sidebar;
    final title = switch (widget.kind) {
      UserLibraryKind.favorites => '我喜欢的音乐',
      UserLibraryKind.history => '播放历史',
      UserLibraryKind.playlist => widget.title,
    };
    final emptyTitle = playlist && _filterLiked && _query.isEmpty
        ? '没有喜欢的歌曲'
        : _query.trim().isEmpty
            ? switch (widget.kind) {
                UserLibraryKind.favorites => '还没有喜欢的音乐',
                UserLibraryKind.history => '还没有播放记录',
                UserLibraryKind.playlist => '歌单为空',
              }
            : (history ? '没有匹配的播放记录' : '没有匹配的歌曲');

    final content = RefreshIndicator(
      onRefresh: _refreshFromUi,
      child: Stack(
        children: [
          if (!desktop) const Positioned.fill(child: _LibraryTintBackground()),
          CustomScrollView(
            controller: _scroll,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              if (desktop)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(48, 12, 48, 18),
                  sliver: SliverToBoxAdapter(
                      child: GestureDetector(
                          onSecondaryTapDown: _favorites || _savedPlaylist
                              ? (details) {
                                  final overlay =
                                      Navigator.of(context, rootNavigator: true)
                                          .overlay!
                                          .context
                                          .findRenderObject()! as RenderBox;
                                  final point = overlay
                                      .globalToLocal(details.globalPosition);
                                  showMenu<String>(
                                    context: context,
                                    useRootNavigator: true,
                                    position: RelativeRect.fromSize(
                                        point & Size.zero, overlay.size),
                                    items: _moreActions(),
                                  ).then(_handleMoreAction);
                                }
                              : null,
                          child: DesktopCollectionHero(
                            type: history || _favorites
                                ? '媒体库'
                                : _savedPlaylist
                                    ? '收藏歌单'
                                    : '歌单',
                            description:
                                widget.playlist?['description']?.toString(),
                            neutralDot: _favorites,
                            title: title,
                            coverUrl: widget.coverUrl ??
                                songs.firstOrNull?.album.picUrl,
                            fallbackIcon: _favorites
                                ? CupertinoIcons.heart_fill
                                : history
                                    ? CupertinoIcons.clock
                                    : null,
                            metadata: loading
                                ? '正在加载'
                                : history
                                    ? '${songs.length} 首歌曲 · 累计播放 $plays 次'
                                    : [
                                        if (creator != null &&
                                            creator.isNotEmpty)
                                          creator,
                                        '${songs.length} 首歌曲'
                                      ].join(' · '),
                            songs: visible,
                            actions: [
                              if (_savedPlaylist)
                                DesktopPlaylistBookmark(
                                    saved: true,
                                    onPressed:
                                        _mutating ? null : _unfavoritePlaylist),
                              if (playlist)
                                DesktopPlaylistActions(
                                  songs: visible,
                                  api: widget.api,
                                  playlistId: widget.playlist == null
                                      ? null
                                      : userPlaylistId(widget.playlist!),
                                  onDownload: _downloading
                                      ? null
                                      : () => _downloadAll(visible),
                                  onExtra: _handleMoreAction,
                                  extra: [
                                    if (!_savedPlaylist) ...[
                                      desktopMenuItem('refresh', '刷新列表',
                                          CupertinoIcons.refresh,
                                          compact: true),
                                      if (widget.onRemove != null)
                                        desktopMenuItem(
                                            'manage',
                                            _selectionMode ? '退出管理' : '管理歌曲',
                                            CupertinoIcons.checkmark_circle,
                                            compact: true),
                                      if (widget.onSync != null)
                                        desktopMenuItem('sync', '同步歌单',
                                            CupertinoIcons.arrow_2_circlepath,
                                            compact: true),
                                    ],
                                  ],
                                )
                              else if (!_favorites || _selectionMode)
                                DesktopMoreButton<String>(
                                  width: 208,
                                  onSelected: _handleMoreAction,
                                  items: [
                                    if (history && widget.onClear != null)
                                      desktopMenuItem('clear', '清空播放历史',
                                          CupertinoIcons.trash,
                                          destructive: true,
                                          enabled:
                                              songs.isNotEmpty && !_mutating)
                                    else ...[
                                      desktopMenuItem('refresh', '刷新列表',
                                          CupertinoIcons.refresh),
                                      if (visible.isNotEmpty)
                                        desktopMenuItem('download', '全部下载',
                                            CupertinoIcons.arrow_down_circle),
                                      if (widget.onRemove != null)
                                        desktopMenuItem(
                                            'manage',
                                            _selectionMode ? '退出管理' : '管理歌曲',
                                            CupertinoIcons.checkmark_circle),
                                      if (widget.onSync != null)
                                        desktopMenuItem('sync', '同步歌单',
                                            CupertinoIcons.arrow_2_circlepath),
                                    ],
                                  ],
                                ),
                            ],
                          ))),
                )
              else ...[
                SliverPadding(
                  padding:
                      MediaQuery.sizeOf(context).width < GBreakpoints.sidebar
                          ? EdgeInsets.zero
                          : const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  sliver: SliverToBoxAdapter(
                    child: _LibraryHero(
                      title: title,
                      coverUrl: widget.coverUrl,
                      songs: songs,
                      history: history,
                      kind: widget.kind,
                      loading: loading,
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _LibraryPlayBar(
                    songs: visible,
                    count: loading ? null : visible.length,
                    onPlay: visible.isEmpty
                        ? null
                        : () =>
                            context.read<PlayerController>().playQueue(visible),
                    onDownload:
                        visible.isEmpty ? null : () => _downloadAll(visible),
                    onClear:
                        history && songs.isNotEmpty && widget.onClear != null
                            ? () => _clearHistory(songs)
                            : null,
                    onFilter: _toggleSearch,
                    onMore: _showMoreActions,
                    showMore: !_favorites || songs.isNotEmpty,
                  ),
                ),
              ],
              if (_favorites && songs.isEmpty && !loading && !_searchOpen)
                const SliverToBoxAdapter(
                    child: CollectionHint('在歌曲菜单或播放页点亮红心，歌曲就会出现在这里。')),
              if (!desktop)
                SliverToBoxAdapter(
                  child: Offstage(
                    offstage: !_searchOpen,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: _searchField(history: history),
                    ),
                  ),
                ),
              if (_selectionMode)
                SliverToBoxAdapter(
                  child: _SongSelectionToolbar(
                    selectedCount: _selected.length,
                    totalCount: visible.length,
                    mutating: _mutating,
                    onSelectAll: () => _selectAll(visible),
                    onDelete: _selected.isEmpty
                        ? null
                        : () => _deleteSelected(visible),
                  ),
                ),
              if (desktop)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 48),
                  sliver: SliverToBoxAdapter(
                      child: DesktopTrackHeading(
                    filtered: _filterLiked,
                    onFilter: !playlist || _selectionMode
                        ? null
                        : (enabled) {
                            if (context.read<AuthController?>()?.token ==
                                null) {
                              _message('请先登录后查看喜欢的歌曲');
                              return;
                            }
                            setState(() => _filterLiked = enabled);
                          },
                  )),
                ),
              if (likes?.hasError == true)
                SliverToBoxAdapter(
                    child: TextButton(
                        onPressed: retryLikes,
                        child: const Text('读取喜欢的歌曲失败，点击重试')))
              else if (likes != null && !likes.hasData)
                const SliverToBoxAdapter(child: LinearProgressIndicator())
              else if (loading)
                const SliverToBoxAdapter(
                  child: ExcludeSemantics(
                    child: GSkeletonList(
                      itemCount: 5,
                      padding:
                          EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                    ),
                  ),
                )
              else if (visible.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _favorites && _query.trim().isEmpty
                      ? CollectionEmpty(
                          icon: Icons.favorite_border_rounded, text: emptyTitle)
                      : _LibraryEmptyState(
                          icon: _query.trim().isEmpty
                              ? switch (widget.kind) {
                                  UserLibraryKind.history =>
                                    Icons.history_rounded,
                                  UserLibraryKind.favorites =>
                                    Icons.favorite_border_rounded,
                                  UserLibraryKind.playlist =>
                                    Icons.queue_music_rounded,
                                }
                              : Icons.search_off_rounded,
                          title: emptyTitle,
                          subtitle: _query.trim().isEmpty
                              ? switch (widget.kind) {
                                  UserLibraryKind.history => '播放过的歌曲会按时间出现在这里',
                                  UserLibraryKind.favorites => '',
                                  UserLibraryKind.playlist =>
                                    '在歌曲菜单中选择“收藏到歌单”，添加到这个歌单',
                                }
                              : '换个歌曲或歌手名称试试',
                        ),
                )
              else ...[
                if (!desktop &&
                    MediaQuery.sizeOf(context).width >= GBreakpoints.sidebar)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(22, 8, 18, 8),
                      child: Text(
                        history ? _historyGroupTitle(visible) : '歌曲',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: TypeScale.bold,
                        ),
                      ),
                    ),
                  ),
                if (desktop && !_selectionMode)
                  const SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: 48),
                    sliver:
                        SliverToBoxAdapter(child: DesktopTrackTableHeader()),
                  ),
                SliverPadding(
                  padding: desktop
                      ? EdgeInsets.fromLTRB(
                          48, 0, 48, 30 + FloatingDockInsets.bottomOf(context))
                      : phone
                          ? const EdgeInsets.fromLTRB(11, 7, 6, 30)
                          : const EdgeInsets.fromLTRB(12, 10, 12, 30),
                  sliver: SliverList.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, index) {
                      final song = visible[index];
                      if (desktop && !_selectionMode) {
                        return DesktopTrackTableRow(
                          song: song,
                          userApi: widget.api,
                          playCount: history ? song.playCount ?? 1 : null,
                          index: index,
                          onPlay: () => context
                              .read<PlayerController>()
                              .playQueue(visible, index: index),
                          onRemove: widget.onRemove == null
                              ? null
                              : () => _removeSong(song),
                          removeLabel: _removeLabel,
                          showFavorite: !_favorites || widget.onRemove == null,
                        );
                      }
                      return _LibrarySongRow(
                        history: history,
                        index: widget.kind == UserLibraryKind.favorites
                            ? index + 1
                            : null,
                        song: song,
                        selected: _selected.contains(_songKey(song)),
                        selectionMode: _selectionMode,
                        onTap: _selectionMode
                            ? () => _toggleSelection(song)
                            : () => context
                                .read<PlayerController>()
                                .playQueue(visible, index: index),
                        onDelete: widget.onRemove == null || _selectionMode
                            ? null
                            : () => _removeSong(song),
                        removeLabel: _removeLabel,
                        showFavoriteAction:
                            !_favorites || widget.onRemove == null,
                        onSelect: () => _toggleSelection(song),
                      );
                    },
                  ),
                ),
              ],
              if (phone &&
                  _favorites &&
                  songs.isEmpty &&
                  !loading &&
                  !_searchOpen)
                const SliverToBoxAdapter(child: SizedBox(height: 33)),
            ],
          ),
          if (refreshing)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(
                minHeight: 2,
                semanticsLabel: '正在刷新列表',
              ),
            ),
        ],
      ),
    );
    return Column(
      children: [
        if (refreshFailed)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      '刷新失败，仍显示上次的内容',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
                TextButton(onPressed: _reload, child: const Text('重试')),
              ],
            ),
          ),
        Expanded(child: content),
      ],
    );
  }

  Future<void> _showSortMenu() async {
    final value = await showCollectionSort(context);
    if (mounted && value != null) setState(() => _sortMode = value);
  }

  void _showMoreActions() {
    showMenu<String>(
      context: context,
      position:
          const RelativeRect.fromLTRB(150, kToolbarHeight, 0, double.infinity),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      items: _moreActions(),
    ).then(_handleMoreAction);
  }

  List<PopupMenuEntry<String>> _moreActions() => [
        const PopupMenuItem(value: 'refresh', child: Text('刷新列表')),
        if (_visibleSongs(_loadedSongs).isNotEmpty)
          const PopupMenuItem(value: 'download', child: Text('全部下载')),
        if (widget.onRemove != null)
          PopupMenuItem(
              value: 'manage', child: Text(_selectionMode ? '退出管理' : '管理歌曲')),
        if (widget.onSync != null)
          const PopupMenuItem(value: 'sync', child: Text('同步歌单')),
        if (_history && widget.onClear != null)
          const PopupMenuItem(value: 'clear', child: Text('清空播放历史')),
      ];

  void _handleMoreAction(String? value) {
    if (!mounted) return;
    if (value == 'refresh') _reload();
    if (value == 'download') _downloadAll(_visibleSongs(_loadedSongs));
    if (value == 'manage') {
      _selectionMode ? _exitSelection() : _enterSelection();
    }
    if (value == 'sync') _syncPlaylist();
    if (value == 'clear') _clearHistory(_loadedSongs);
  }

  List<Song> _visibleSongs(List<Song> songs) => usesDesktopNavigation(context)
      ? _history || _favorites
          ? _currentOrder.apply(songs, _query, history: _history)
          : _desktopOrder.apply(songs, _query)
      : visibleCollectionSongs(songs, _query, _sortMode);

  Widget _searchField({required bool history}) {
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      controller: _searchController,
      autofocus: _searchOpen,
      onChanged: (value) => setState(() => _query = value),
      style: TextStyle(fontSize: 14, color: scheme.onSurface),
      cursorColor: scheme.primary,
      decoration: InputDecoration(
        hintText: history ? '搜索播放记录' : '搜索歌曲',
        hintStyle: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
        prefixIcon: Icon(Icons.search_rounded,
            size: 20, color: scheme.onSurfaceVariant),
        prefixIconConstraints: const BoxConstraints(minWidth: 40),
        filled: true,
        fillColor: scheme.surfaceContainer,
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.primary.withValues(alpha: 0.35)),
        ),
      ),
    );
  }

  String _historyGroupTitle(List<Song> songs) {
    if (songs.isEmpty) return '最近';
    final playedAt = songs.first.playedAt?.toLocal();
    if (playedAt == null) return '最近';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(playedAt.year, playedAt.month, playedAt.day);
    final difference = today.difference(day).inDays;
    if (difference <= 0) return '今天';
    if (difference == 1) return '昨天';
    return '更早';
  }

  Future<void> _refresh() async {
    final future = _reload();
    if (future != null) await future;
  }

  Future<void> _refreshFromUi() async {
    try {
      await _refresh();
    } catch (_) {
      // FutureBuilder displays a retry state while preserving cached content.
    }
  }

  String get _removeLabel => switch (widget.kind) {
        UserLibraryKind.playlist => '从歌单移除',
        UserLibraryKind.favorites => '取消喜欢',
        UserLibraryKind.history => '删除播放记录',
      };

  Future<void> _removeSong(Song song) async {
    final remove = widget.onRemove;
    if (remove == null || _mutating) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('$_removeLabel？'),
        content: Text('“${song.name}”'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_removeLabel),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _mutating) return;
    setState(() => _mutating = true);
    try {
      await remove(song);
      if (!mounted) return;
      if (_favorites) {
        final player = context.read<PlayerController>();
        if (player.current?.id == song.id &&
            player.current?.source == song.source) {
          player.setLiked(false);
        }
      }
      await _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('删除失败：$error')),
        );
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  void _enterSelection() {
    if (_mutating || widget.onRemove == null) return;
    setState(() => _selectionMode = true);
  }

  void _exitSelection() {
    if (_mutating) return;
    setState(() {
      _selectionMode = false;
      _selected.clear();
    });
  }

  String _songKey(Song song) => '${song.source}:${song.id}:${song.libraryId}';

  void _toggleSelection(Song song) {
    final key = _songKey(song);
    setState(() {
      if (!_selected.add(key)) _selected.remove(key);
    });
  }

  void _selectAll(List<Song> songs) {
    setState(() {
      final keys = songs.map(_songKey).toSet();
      if (keys.isNotEmpty && _selected.containsAll(keys)) {
        _selected.removeAll(keys);
      } else {
        _selected.addAll(keys);
      }
    });
  }

  Future<void> _deleteSelected(List<Song> songs) async {
    final remove = widget.onRemove;
    if (remove == null || _mutating || _selected.isEmpty) return;
    final selected = songs
        .where((song) => _selected.contains(_songKey(song)))
        .toList(growable: false);
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('删除所选歌曲？'),
            content: Text('将删除 ${selected.length} 首歌曲。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('删除'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;
    setState(() => _mutating = true);
    var failed = 0;
    try {
      for (final song in selected) {
        try {
          await remove(song);
        } catch (_) {
          failed++;
        }
      }
      _selectionMode = false;
      _selected.clear();
      await _refresh();
      if (mounted) _message(failed == 0 ? '歌曲已删除' : '$failed 首歌曲删除失败');
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _clearHistory(List<Song> songs) async {
    final clear = widget.onClear;
    if (clear == null || _mutating) return;
    final confirmed = await confirmPlaylistAction(context,
        title: '清空播放历史？', content: '此操作会删除当前账号的全部播放记录。', confirmLabel: '清空');
    if (confirmed != true || !mounted) return;
    setState(() => _mutating = true);
    try {
      await clear(songs);
      await _refresh();
    } catch (_) {
      if (mounted) {
        _reload();
        _message('清空播放历史失败，请稍后重试');
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }
}

class _LibraryTintBackground extends StatelessWidget {
  const _LibraryTintBackground();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(color: scheme.surfaceContainerLowest);
  }
}

class _LibraryHero extends StatelessWidget {
  const _LibraryHero({
    required this.title,
    this.coverUrl,
    required this.songs,
    required this.history,
    required this.kind,
    this.loading = false,
  });

  final String title;
  final String? coverUrl;
  final List<Song> songs;
  final bool history;
  final UserLibraryKind kind;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final desktop = MediaQuery.sizeOf(context).width >= GBreakpoints.sidebar;
    final coverSize = desktop ? 200.0 : 132.0;
    final song = songs.isEmpty ? null : songs.first;
    final artwork =
        coverUrl?.trim().isNotEmpty == true ? coverUrl : song?.album.picUrl;
    final label = switch (kind) {
      UserLibraryKind.favorites => '我的音乐',
      UserLibraryKind.history => '最近播放',
      UserLibraryKind.playlist => '歌单',
    };
    final counted = history &&
        songs.isNotEmpty &&
        songs.every((song) => (song.playCount ?? 0) > 0);
    final metadata = loading
        ? '正在加载歌曲…'
        : history
            ? counted
                ? '${songs.length} 首歌曲 · 累计播放 ${songs.fold<int>(0, (sum, s) => sum + s.playCount!)} 次'
                : '${songs.length} 首歌曲'
            : '${songs.length} 首歌曲';
    final placeholderIcon = switch (kind) {
      UserLibraryKind.history => Icons.history_rounded,
      UserLibraryKind.favorites => Icons.favorite_rounded,
      UserLibraryKind.playlist => Icons.queue_music_rounded,
    };
    final placeholderColor = kind == UserLibraryKind.favorites
        ? AppBrand.favoriteRed
        : scheme.primary;
    if (!desktop) {
      return CollectionHeader(
          title: title,
          history: history,
          detail: songs.isEmpty && !loading && kind != UserLibraryKind.playlist
              ? ''
              : metadata,
          cover: artwork,
          loading: loading);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: coverSize,
          height: coverSize,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(desktop ? 18 : 14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.24),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: loading
              ? const GSkeleton(radius: 18)
              : artwork == null || artwork.isEmpty
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(desktop ? 18 : 14),
                      ),
                      child: Icon(
                        placeholderIcon,
                        size: coverSize * 0.34,
                        color: placeholderColor,
                      ),
                    )
                  : AsyncCover(
                      url: artwork,
                      size: coverSize,
                      radius: desktop ? 18 : 14,
                    ),
        ),
        SizedBox(width: desktop ? 26 : 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 12,
                  fontWeight: TypeScale.semibold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: desktop ? 30 : 25,
                  height: 1.08,
                  fontWeight: TypeScale.heavy,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                metadata,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LibraryPlayBar extends StatelessWidget {
  const _LibraryPlayBar({
    required this.songs,
    required this.count,
    required this.onPlay,
    required this.onDownload,
    required this.onClear,
    required this.onFilter,
    required this.onMore,
    required this.showMore,
  });

  final List<Song> songs;
  final int? count;
  final VoidCallback? onPlay;
  final VoidCallback? onDownload;
  final VoidCallback? onClear;
  final VoidCallback onFilter;
  final VoidCallback onMore;
  final bool showMore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onPlay != null;
    if (MediaQuery.sizeOf(context).width < GBreakpoints.sidebar) {
      final trailing = IconButton(
          tooltip: '更多',
          icon: const Icon(Icons.more_horiz_rounded),
          onPressed: onMore);
      return CollectionPlaybackButtons(
        onPlay: onPlay,
        onShuffle: enabled
            ? () => context
                .read<PlayerController>()
                .playQueue(List<Song>.of(songs)..shuffle())
            : null,
        extra: [if (showMore) trailing],
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 14),
      child: Row(
        children: [
          GPressScale(
            onTap: onPlay,
            disabled: !enabled,
            child: Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: enabled
                    ? scheme.primary
                    : scheme.primary.withValues(alpha: 0.35),
              ),
              child: Icon(
                Icons.play_arrow_rounded,
                size: 30,
                color: scheme.onPrimary,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: GPressScale(
              onTap: onPlay,
              disabled: !enabled,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '播放全部',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: TypeScale.bold,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    count == null ? '正在加载…' : '$count 首歌曲',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
          GIconButton(
            icon: Icons.download_rounded,
            tooltip: '全部下载',
            size: 23,
            padding: 10,
            backgroundColor: Colors.transparent,
            tint: enabled ? scheme.onSurface : scheme.outline,
            onTap: onDownload,
            disabled: !enabled,
          ),
          GIconButton(
            icon: onClear == null
                ? Icons.tune_rounded
                : Icons.delete_outline_rounded,
            tooltip: onClear == null ? '筛选歌曲' : '清空播放历史',
            size: 23,
            padding: 10,
            backgroundColor: Colors.transparent,
            tint: onClear == null ? scheme.onSurface : scheme.error,
            onTap: onClear ?? onFilter,
          ),
        ],
      ),
    );
  }
}

class _SongSelectionToolbar extends StatelessWidget {
  const _SongSelectionToolbar({
    required this.selectedCount,
    required this.totalCount,
    required this.onSelectAll,
    required this.onDelete,
    this.mutating = false,
  });

  final int selectedCount;
  final int totalCount;
  final VoidCallback onSelectAll;
  final VoidCallback? onDelete;
  final bool mutating;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: mutating
          ? Row(
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '正在处理...',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: Text('$selectedCount/$totalCount 已选')),
                TextButton(onPressed: onSelectAll, child: const Text('全选')),
                GIconButton(
                  icon: Icons.delete_outline_rounded,
                  tooltip: '删除所选歌曲',
                  size: 18,
                  padding: 9,
                  onTap: onDelete,
                ),
              ],
            ),
    );
  }
}

class _LibrarySongRow extends StatelessWidget {
  const _LibrarySongRow({
    required this.history,
    required this.song,
    required this.onTap,
    this.index,
    this.onDelete,
    this.removeLabel = '从歌单移除',
    this.showFavoriteAction = true,
    this.selected = false,
    this.selectionMode = false,
    this.onSelect,
  });

  final Song song;
  final bool history;
  final VoidCallback onTap;
  final int? index;
  final VoidCallback? onDelete;
  final String removeLabel;
  final bool showFavoriteAction;
  final bool selected;
  final bool selectionMode;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final android = Theme.of(context).platform == TargetPlatform.android;
    if ((history || (android && index == null)) &&
        MediaQuery.sizeOf(context).width < GBreakpoints.sidebar) {
      final scheme = Theme.of(context).colorScheme;
      return Column(children: [
        GListTile(
            margin: EdgeInsets.zero,
            padding: EdgeInsets.symmetric(vertical: android ? 4.8 : 5),
            onTap: onTap,
            leading: AsyncCover(
                url: song.album.picUrl, size: android ? 40 : 44, radius: 6),
            title: Text(song.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: android ? 14 : 16,
                    height: 1.25,
                    fontWeight: FontWeight.w500)),
            subtitle: Row(children: [
              if (history && (song.playCount ?? 0) > 0) ...[
                DecoratedBox(
                    decoration: BoxDecoration(
                        color: scheme.onSurface.withValues(alpha: .09),
                        borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        child: Row(children: [
                          const Icon(Icons.headphones_outlined, size: 12),
                          const SizedBox(width: 3),
                          Text(song.playCount.toString(),
                              style: const TextStyle(fontSize: 11))
                        ]))),
                const SizedBox(width: 6)
              ],
              Expanded(
                  child: Text(
                      [
                        song.artistNames,
                        if (song.album.name.isNotEmpty) song.album.name
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: scheme.onSurfaceVariant, fontSize: 13))),
            ]),
            trailing: selectionMode
                ? Checkbox(value: selected, onChanged: (_) => onSelect?.call())
                : IconButton(
                    constraints: android
                        ? const BoxConstraints.tightFor(width: 42, height: 40)
                        : null,
                    tooltip: '更多：${song.name}',
                    icon: const Icon(Icons.more_horiz_rounded, size: 20),
                    onPressed: () => showSongActions(context,
                        song: song,
                        onPlay: onTap,
                        showFavoriteAction: showFavoriteAction,
                        onRemove: onDelete,
                        removeLabel: removeLabel))),
        Divider(
            indent: android ? 52 : 56,
            height: 1,
            color: scheme.onSurface.withValues(alpha: .12))
      ]);
    }
    return SongRow(
      song: song,
      index: index,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 10),
      trailing: selectionMode
          ? Checkbox(value: selected, onChanged: (_) => onSelect?.call())
          : Row(mainAxisSize: MainAxisSize.min, children: [
              SongFavoriteButton(song: song),
              SongActionButton(
                  song: song,
                  onPlay: onTap,
                  onRemove: onDelete,
                  removeLabel: removeLabel,
                  showFavoriteAction: showFavoriteAction),
            ]),
    );
  }
}

class _LibraryEmptyState extends StatelessWidget {
  const _LibraryEmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 36),
        child: Transform.translate(
          offset: const Offset(0, -10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.surfaceContainer,
                ),
                child: Icon(icon, size: 27, color: scheme.outline),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: TypeScale.bold,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- helpers for converting user API items to Song ----

String? userPlaylistId(Map<String, dynamic> json) {
  final raw = json['id'] ?? json['playlistId'];
  if (raw is num) return raw.toInt().toString();
  if (raw is String && raw.trim().isNotEmpty) return raw.trim();
  return null;
}

String userPlaylistName(Map<String, dynamic> json) {
  final name = json['name'] ?? json['playlistName'];
  return name is String && name.trim().isNotEmpty ? name.trim() : '未命名歌单';
}

String? userPlaylistCoverUrl(Map<String, dynamic> playlist) {
  for (final field in const ['coverUrl', 'picUrl', 'coverImgUrl', 'cover']) {
    final url = playlist[field]?.toString().trim();
    if (url != null && url.isNotEmpty) return url;
  }
  return null;
}

Song itemToSong(Map<String, dynamic> json) {
  return Song.fromUserLibraryItem(json);
}
