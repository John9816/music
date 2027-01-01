import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/music_api.dart';
import '../../core/config/app_config.dart';
import '../../core/models/playlist.dart';
import '../../core/models/song.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/async_cover.dart';
import '../../widgets/glass.dart';
import '../../widgets/music_page_background.dart';
import '../../widgets/playlist_card.dart';
import '../../widgets/song_row.dart';
import '../../widgets/system_chrome.dart';
import '../../widgets/tunefree_glyphs.dart';
import '../../core/utils/image_cache_manager.dart';
import '../home/desktop_navigation.dart';
import '../playlists/playlist_detail_view.dart';
import '../playlists/playlists_view.dart';
import '../roaming/roaming_view.dart';
import 'artist_names_link.dart';
import 'music_recognition_page.dart';

/// 搜索类型
enum _SearchType { all, song, artist, album, playlist }

/// 搜索页：综合 / 单曲 / 歌手 / 专辑 / 歌单搜索 + 多源切换 + 连续加载。
class SearchView extends StatefulWidget {
  const SearchView(
      {super.key, this.api, this.initialQuery, this.focusNode, this.onCancel});

  final MusicApi? api;
  final String? initialQuery;
  final VoidCallback? onCancel;

  /// Borrowed from the shell when provided; ownership stays with the caller.
  final FocusNode? focusNode;

  @override
  State<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<SearchView> {
  late final MusicApi _api;
  late final SettingsController _settings;
  late String _lastSource;
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  // Keep the editable subtree mounted when the available height changes
  // between a pinned header and ordinary scrolling content.
  final GlobalKey _fieldKey = GlobalKey(debugLabel: 'search-field');
  final GlobalKey _controlsKey = GlobalKey(debugLabel: 'search-controls');
  Timer? _debounce;
  List<Song> _results = [];
  List<SearchArtist> _artists = [];
  List<SearchAlbum> _albums = [];
  List<Playlist> _playlists = [];
  final List<_SearchBatch> _combinedBatches = [];
  final _firstPageResults = <_SearchType, List<Object>>{};
  final _firstPageFailures = <_SearchType>{};
  bool _searching = false;
  bool _hasNextPage = false;
  int _page = 1;
  int? _retryPage;
  int _requestVersion = 0;
  String? _pageError;
  String _keyword = '';
  _SearchType _type = _SearchType.song;
  bool _initialScopeChosen = false;

  static const _historyKey = 'search_history';
  static const _maxHistory = 10;
  static const _pageSize = 30;
  List<String> _history = [];

  static const _hotKeywords = [
    '周杰伦',
    '邓紫棋',
    '陈奕迅',
    '林俊杰',
    '五月天',
    '纯音乐',
    '抖音',
    '经典老歌',
    '说唱',
    '轻音乐',
  ];

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_loadMoreNearBottom);
    _api = widget.api ?? MusicApi();
    _settings = context.read<SettingsController>();
    _lastSource = _settings.searchSource;
    _settings.addListener(_onSourceChanged);
    final initialQuery = widget.initialQuery?.trim() ?? '';
    if (initialQuery.isNotEmpty) {
      _controller.text = initialQuery;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search(initialQuery, clearResults: true);
      });
    }
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_historyKey);
    if (list != null && mounted) {
      setState(() => _history = list);
    }
  }

  Future<void> _saveHistory(String kw) async {
    final prefs = await SharedPreferences.getInstance();
    // 去重、置顶、截断
    _history =
        [kw, ..._history.where((e) => e != kw)].take(_maxHistory).toList();
    await prefs.setStringList(_historyKey, _history);
  }

  Future<void> _clearHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_historyKey);
    if (mounted) setState(() => _history = []);
  }

  @override
  void dispose() {
    _settings.removeListener(_onSourceChanged);
    _debounce?.cancel();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onSourceChanged() {
    final source = _settings.searchSource;
    if (source == _lastSource) return;
    _lastSource = source;
    if (mounted && _keyword.isNotEmpty) {
      _search(_keyword, clearResults: true);
    }
  }

  void _submit(String kw) {
    _controller.text = kw;
    _controller.selection = TextSelection.fromPosition(
      TextPosition(offset: kw.length),
    );
    _debounce?.cancel();
    _search(kw, clearResults: true);
    // 只在显式提交时保存历史
    if (kw.trim().isNotEmpty) {
      unawaited(_saveHistory(kw.trim()));
    }
  }

  Future<void> _recognize() async {
    FocusScope.of(context).unfocus();
    final query = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const MusicRecognitionPage()));
    if (mounted && query != null && query.isNotEmpty) _submit(query);
  }

  void _openArtist(SearchArtist artist) {
    openArtistInfo(
      context,
      artists: [
        Artist(id: 0, name: artist.name, picUrl: artist.coverUrl),
      ],
      artistId: artist.id,
      source: artist.source ?? _settings.searchSource,
      initialTrackCount: artist.trackCount,
    );
  }

  void _openAlbum(SearchAlbum album) {
    final source = album.source ?? _settings.searchSource;
    final numericId = int.tryParse(album.id) ?? album.id.hashCode;
    Navigator.of(context).push(
      buildAppRoute(
        context,
        (_) => PlaylistDetailView(
          kind: PlaylistDetailKind.album,
          playlist: Playlist(
            id: numericId,
            name: album.name,
            source: source,
            coverUrl: album.coverUrl,
            creatorName: album.artist,
            trackCount: album.trackCount,
          ),
          loader: () => _api.getAlbumDetail(album.id, source: source),
        ),
      ),
    );
  }

  void _openPlaylist(Playlist playlist) {
    final source = playlist.source ?? _settings.searchSource;
    final resolved = playlist.source != null
        ? playlist
        : Playlist(
            id: playlist.id,
            sourceId: playlist.sourceId,
            name: playlist.name,
            source: source,
            coverUrl: playlist.coverUrl,
            description: playlist.description,
            creatorName: playlist.creatorName,
            trackCount: playlist.trackCount,
            playCount: playlist.playCount,
          );
    Navigator.of(context).push(
      buildAppRoute(
        context,
        (_) => PlaylistDetailView(
          playlist: resolved,
          musicApi: _api,
        ),
      ),
    );
  }

  void _switchType(_SearchType type) {
    if (type == _type) return;
    setState(() => _type = type);
    if (_keyword.isNotEmpty) _search(_keyword, clearResults: true);
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _requestVersion++;
    final keyword = value.trim();
    if (keyword.isEmpty) {
      setState(() {
        _keyword = '';
        _results = [];
        _artists = [];
        _albums = [];
        _playlists = [];
        _combinedBatches.clear();
        _searching = false;
        _page = 1;
        _hasNextPage = false;
        _pageError = null;
        _retryPage = null;
      });
      return;
    }
    setState(() {
      _keyword = keyword;
      _results = [];
      _artists = [];
      _albums = [];
      _playlists = [];
      _combinedBatches.clear();
      _hasNextPage = false;
      _searching = true;
      _page = 1;
      _pageError = null;
      _retryPage = null;
    });
    _debounce = Timer(
      const Duration(milliseconds: 400),
      () {
        if (mounted && keyword.isNotEmpty) {
          _search(keyword, clearResults: true);
          // 移除这里的自动保存历史
        }
      },
    );
  }

  Future<void> _search(
    String keyword, {
    int page = 1,
    bool clearResults = false,
    bool retryCategories = false,
  }) async {
    _debounce?.cancel();
    if (page > 1 && _searching) return;
    final requestVersion = ++_requestVersion;
    final type = _type;
    final source = _settings.searchSource;
    setState(() {
      _keyword = keyword;
      _searching = true;
      _pageError = null;
      _retryPage = null;
      if (clearResults) {
        _firstPageResults.clear();
        _firstPageFailures.clear();
        _results = [];
        _artists = [];
        _albums = [];
        _playlists = [];
        _combinedBatches.clear();
        _page = 1;
        _hasNextPage = false;
      }
    });
    if (clearResults) _resetScroll();
    try {
      // The scope belongs to the query. Resizing while loading, retrying or
      // paging must not change which result kinds the user requested.
      if (type == _SearchType.all) {
        if (page == 1) {
          await _loadFirstCombinedPage(keyword, requestVersion, source,
              retryCategories: retryCategories);
          return;
        }
        final values = await Future.wait<dynamic>([
          _searchPlaylistsAll(
            keyword,
            offset: (page - 1) * _pageSize,
            limit: _pageSize,
          ),
          _searchSongsAll(
            keyword,
            offset: (page - 1) * _pageSize,
            limit: _pageSize,
          ),
          _searchArtistsAll(
            keyword,
            offset: (page - 1) * _pageSize,
            limit: _pageSize,
          ),
          _searchAlbumsAll(
            keyword,
            offset: (page - 1) * _pageSize,
            limit: _pageSize,
          ),
        ]);
        if (!_isCurrentRequest(requestVersion, keyword, type, source)) {
          return;
        }
        final playlists = values[0] as List<Playlist>;
        final songs = values[1] as List<Song>;
        final artists = values[2] as List<SearchArtist>;
        final albums = values[3] as List<SearchAlbum>;

        if (playlists.isEmpty &&
            songs.isEmpty &&
            artists.isEmpty &&
            albums.isEmpty) {
          setState(() => _hasNextPage = false);
          return;
        }

        // 预加载封面
        final coverUrls = <String?>[
          ...songs.map((s) => s.album.picUrl),
          ...albums.map((a) => a.coverUrl),
          ...playlists.map((p) => p.coverUrl),
        ];
        ImageCacheManager.preloadCovers(coverUrls, limit: 15);

        setState(() {
          _combinedBatches.add(_SearchBatch(
            playlists: playlists,
            songs: songs,
            artists: artists,
            albums: albums,
            songOffset: _results.length,
          ));
          _playlists = [..._playlists, ...playlists];
          _results = [..._results, ...songs];
          _artists = [..._artists, ...artists];
          _albums = [..._albums, ...albums];
          _page = page;
          _hasNextPage = playlists.length >= _pageSize ||
              songs.length >= _pageSize ||
              artists.length >= _pageSize ||
              albums.length >= _pageSize;
        });
        return;
      }
      switch (type) {
        case _SearchType.all:
          // Combined results were handled above.
          return;
        case _SearchType.song:
          final list = await _searchSongsAll(
            keyword,
            offset: (page - 1) * _pageSize,
            limit: _pageSize,
          );
          if (!_isCurrentRequest(requestVersion, keyword, type, source)) {
            return;
          }
          if (page > 1 && list.isEmpty) {
            setState(() => _hasNextPage = false);
            return;
          }
          setState(() {
            _results = page == 1 ? list : [..._results, ...list];
            _page = page;
            _hasNextPage = list.length >= _pageSize;
          });
        case _SearchType.artist:
          final list = await _searchArtistsAll(
            keyword,
            offset: (page - 1) * _pageSize,
            limit: _pageSize,
          );
          if (!_isCurrentRequest(requestVersion, keyword, type, source)) {
            return;
          }
          if (page > 1 && list.isEmpty) {
            setState(() => _hasNextPage = false);
            return;
          }
          setState(() {
            _artists = page == 1 ? list : [..._artists, ...list];
            _page = page;
            _hasNextPage = list.length >= _pageSize;
          });
        case _SearchType.album:
          final list = await _searchAlbumsAll(
            keyword,
            offset: (page - 1) * _pageSize,
            limit: _pageSize,
          );
          if (!_isCurrentRequest(requestVersion, keyword, type, source)) {
            return;
          }
          if (page > 1 && list.isEmpty) {
            setState(() => _hasNextPage = false);
            return;
          }
          setState(() {
            _albums = page == 1 ? list : [..._albums, ...list];
            _page = page;
            _hasNextPage = list.length >= _pageSize;
          });
        case _SearchType.playlist:
          final list = await _searchPlaylistsAll(
            keyword,
            offset: (page - 1) * _pageSize,
            limit: _pageSize,
          );
          if (!_isCurrentRequest(requestVersion, keyword, type, source)) {
            return;
          }
          if (page > 1 && list.isEmpty) {
            setState(() => _hasNextPage = false);
            return;
          }
          setState(() {
            _playlists = page == 1 ? list : [..._playlists, ...list];
            _page = page;
            _hasNextPage = list.length >= _pageSize;
          });
      }
      // 移除这里的自动保存历史，只在_submit里保存
    } catch (error) {
      if (_isCurrentRequest(requestVersion, keyword, type, source)) {
        setState(() {
          _pageError = error.toString();
          _retryPage = page;
        });
      }
    } finally {
      if (_isCurrentRequest(requestVersion, keyword, type, source)) {
        setState(() => _searching = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              _scrollController.hasClients &&
              _scrollController.position.pixels > 0) {
            _loadMoreNearBottom();
          }
        });
      }
    }
  }

  Future<void> _loadFirstCombinedPage(
    String keyword,
    int requestVersion,
    String source, {
    required bool retryCategories,
  }) async {
    bool current() =>
        _isCurrentRequest(requestVersion, keyword, _SearchType.all, source);

    final requests = <_SearchType, Future<List<Object>> Function()>{
      _SearchType.song: () =>
          _searchSongsAll(keyword, offset: 0, limit: _pageSize),
      _SearchType.artist: () =>
          _searchArtistsAll(keyword, offset: 0, limit: _pageSize),
      _SearchType.playlist: () =>
          _searchPlaylistsAll(keyword, offset: 0, limit: _pageSize),
      _SearchType.album: () =>
          _searchAlbumsAll(keyword, offset: 0, limit: _pageSize),
    };
    final types = retryCategories
        ? _firstPageFailures.toList(growable: false)
        : requests.keys;
    await Future.wait(types.map((type) async {
      try {
        final results = await requests[type]!();
        if (!current()) return;
        _firstPageResults[type] = results;
        _firstPageFailures.remove(type);
      } catch (_) {
        if (!current()) return;
        _firstPageFailures.add(type);
      }
      setState(() {
        List<T> items<T>(_SearchType type) =>
            _firstPageResults[type]?.cast<T>() ?? <T>[];
        _results = items<Song>(_SearchType.song);
        _artists = items<SearchArtist>(_SearchType.artist);
        _playlists = items<Playlist>(_SearchType.playlist);
        _albums = items<SearchAlbum>(_SearchType.album);
        _combinedBatches
          ..clear()
          ..add(_SearchBatch(
            songs: _results,
            artists: _artists,
            playlists: _playlists,
            albums: _albums,
            songOffset: 0,
          ));
      });
    }));
    if (!current()) return;
    setState(() {
      _hasNextPage = _firstPageFailures.isEmpty &&
          _firstPageResults.values.any((items) => items.length >= _pageSize);
      if (_currentResultsEmpty && _firstPageFailures.isNotEmpty) {
        _pageError = '搜索失败，请重试';
        _retryPage = 1;
      }
    });
  }

  void _retryCategories() {
    unawaited(_search(_keyword, retryCategories: true));
  }

  Future<void> _retrySearch() => _search(
        _keyword,
        page: _retryPage ?? _page,
        clearResults: _currentResultsEmpty,
      );

  void _resetScroll() {
    if (!_scrollController.hasClients) return;
    final distance = _scrollController.offset.abs();
    if (distance == 0) return;
    if (PlatformMotion.isAndroid(context) &&
        !MediaQuery.disableAnimationsOf(context) &&
        distance < _scrollController.position.viewportDimension) {
      unawaited(_scrollController.animateTo(0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic));
    } else {
      _scrollController.jumpTo(0);
    }
  }

  void _loadMoreNearBottom() {
    if (_scrollController.hasClients &&
        _scrollController.position.extentAfter <= 240) {
      _loadNextPage();
    }
  }

  void _loadNextPage() {
    if (_searching || !_hasNextPage || _pageError != null || _keyword.isEmpty) {
      return;
    }
    unawaited(_search(_keyword, page: _page + 1));
  }

  Widget _buildSourcePicker({required bool showLabel}) {
    final settings = context.watch<SettingsController>();
    final scheme = Theme.of(context).colorScheme;
    const colors = [
      Color(0xffef4352),
      Color(0xff36c681),
      Color(0xffffa23d),
      Color(0xff3b3c42)
    ];
    return Container(
        key: const ValueKey('search-source-picker'),
        margin: const EdgeInsets.fromLTRB(20, 8, 20, 6),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
            color: scheme.surface.withValues(alpha: .52),
            border: Border.all(color: scheme.surface.withValues(alpha: .8)),
            borderRadius: BorderRadius.circular(999)),
        child: Row(children: [
          for (var i = 0; i < AppConfig.musicSources.length; i++)
            Expanded(child: Builder(builder: (context) {
              final source = AppConfig.musicSources.entries.elementAt(i);
              final selected = source.key == settings.searchSource;
              return Semantics(
                  button: true,
                  selected: selected,
                  label: source.value,
                  child: GPressScale(
                      key: ValueKey('search_source_${source.key}'),
                      onTap: () => settings.setSearchSource(source.key),
                      child: AnimatedContainer(
                          duration:
                              PlatformMotion.duration(context, Motion.fast),
                          constraints: const BoxConstraints(minHeight: 48),
                          decoration: BoxDecoration(
                              color: selected
                                  ? scheme.primaryContainer
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(999)),
                          child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: colors[i],
                                        border: i == 3
                                            ? Border.all(color: Colors.white24)
                                            : null)),
                                const SizedBox(width: 6),
                                Flexible(
                                    child: Text(source.value,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 13,
                                            color: selected
                                                ? legibleAccent(context)
                                                : scheme.onSurfaceVariant,
                                            fontWeight: selected
                                                ? FontWeight.w600
                                                : FontWeight.w400))),
                              ]))));
            })),
        ]));
  }

  Future<List<Song>> _searchSongsAll(
    String keyword, {
    required int offset,
    required int limit,
  }) async {
    return _api.searchSongs(
      keyword,
      source: _settings.searchSource,
      offset: offset,
      limit: limit,
    );
  }

  Future<List<Playlist>> _searchPlaylistsAll(
    String keyword, {
    required int offset,
    required int limit,
  }) async {
    return _api.searchPlaylists(
      keyword,
      source: _settings.searchSource,
      offset: offset,
      limit: limit,
    );
  }

  Future<List<SearchArtist>> _searchArtistsAll(
    String keyword, {
    required int offset,
    required int limit,
  }) async {
    return _api.searchArtists(
      keyword,
      source: _settings.searchSource,
      offset: offset,
      limit: limit,
    );
  }

  Future<List<SearchAlbum>> _searchAlbumsAll(
    String keyword, {
    required int offset,
    required int limit,
  }) async {
    return _api.searchAlbums(
      keyword,
      source: _settings.searchSource,
      offset: offset,
      limit: limit,
    );
  }

  bool _isCurrentRequest(
    int requestVersion,
    String keyword,
    _SearchType type,
    String source,
  ) {
    if (!mounted || requestVersion != _requestVersion) return false;
    return _keyword == keyword &&
        _type == type &&
        _settings.searchSource == source;
  }

  bool get _currentResultsEmpty {
    return switch (_type) {
      _SearchType.all => _results.isEmpty &&
          _artists.isEmpty &&
          _albums.isEmpty &&
          _playlists.isEmpty,
      _SearchType.song => _results.isEmpty,
      _SearchType.artist => _artists.isEmpty,
      _SearchType.album => _albums.isEmpty,
      _SearchType.playlist => _playlists.isEmpty,
    };
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= GBreakpoints.contentSplit;
        // Choose a useful initial scope once. Every later scope change is an
        // explicit user action, never a side effect of a window resize.
        if (!_initialScopeChosen) {
          _type = wide || widget.initialQuery?.trim().isNotEmpty != true
              ? _SearchType.all
              : _SearchType.song;
          _initialScopeChosen = true;
        }
        return _buildContent(context,
            wide: wide,
            // Let controls scroll away when a keyboard or landscape layout
            // leaves too little room for the results below them.
            pinControls: !wide && constraints.maxHeight >= 420);
      },
    );
  }

  int get _resultCount => switch (_type) {
        _SearchType.all => _results.length +
            _artists.length +
            _albums.length +
            _playlists.length,
        _SearchType.song => _results.length,
        _SearchType.artist => _artists.length,
        _SearchType.album => _albums.length,
        _SearchType.playlist => _playlists.length,
      };

  void _openCategory(String category) {
    if (_settings.searchSource == 'netease') {
      Navigator.of(context).push(
        buildAppRoute(
          context,
          (_) => PlaylistsView(
            title: category,
            initialCategory: category,
          ),
        ),
      );
      return;
    }
    _submit(category);
  }

  Widget _buildAndroidReferenceToolbar() {
    final settings = context.watch<SettingsController>();
    final scheme = Theme.of(context).colorScheme;
    final sourceColor = switch (settings.searchSource) {
      'qq' => const Color(0xFF31C75A),
      'kuwo' => const Color(0xFFF8C82B),
      'qishui' => const Color(0xFF6E6E73),
      _ => const Color(0xFFFF2D55),
    };
    final sourceLabel =
        AppConfig.musicSources[settings.searchSource] ?? settings.searchSource;
    return Padding(
      padding: const EdgeInsets.fromLTRB(11, 2, 11, 4),
      child: Row(children: [
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Center(
              child: Container(
                constraints: const BoxConstraints(minHeight: 40),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer.withValues(
                    alpha: scheme.brightness == Brightness.dark ? .86 : .94,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: scheme.brightness == Brightness.dark
                        ? Colors.white.withValues(alpha: .07)
                        : scheme.outlineVariant.withValues(alpha: .28),
                    width: .5,
                  ),
                ),
                child: TextField(
                  controller: _controller,
                  focusNode: widget.focusNode,
                  style: TextStyle(fontSize: 14.5, color: scheme.onSurface),
                  cursorColor: scheme.primary,
                  textAlignVertical: TextAlignVertical.center,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '搜索音乐',
                    hintStyle: TextStyle(
                        fontSize: 14.5, color: scheme.onSurfaceVariant),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    prefixIcon: Tooltip(
                      message: '返回',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          FocusScope.of(context).unfocus();
                          if (_keyword.isNotEmpty) {
                            _clearSearch();
                          } else if (widget.onCancel != null) {
                            widget.onCancel!();
                          } else {
                            Navigator.of(context).maybePop();
                          }
                        },
                        child: SizedBox(
                          width: 38,
                          height: 40,
                          child: Icon(Icons.chevron_left_rounded,
                              size: 24, color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                    prefixIconConstraints:
                        const BoxConstraints.tightFor(width: 38, height: 40),
                    suffixIcon: _keyword.isEmpty
                        ? Tooltip(
                            message: '听歌识曲',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: _recognize,
                              child: SizedBox(
                                width: 38,
                                height: 40,
                                child: Center(
                                  child: RoamingWaveGlyph(
                                      size: 20, color: scheme.primary),
                                ),
                              ),
                            ),
                          )
                        : Tooltip(
                            message: '清除搜索',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: _clearSearch,
                              child: SizedBox(
                                width: 38,
                                height: 40,
                                child: Icon(Icons.cancel_rounded,
                                    size: 18, color: scheme.onSurfaceVariant),
                              ),
                            ),
                          ),
                    suffixIconConstraints:
                        const BoxConstraints.tightFor(width: 38, height: 40),
                  ),
                  textInputAction: TextInputAction.search,
                  onSubmitted: (value) {
                    final trimmed = value.trim();
                    if (trimmed.isNotEmpty) _submit(trimmed);
                  },
                  onChanged: _onChanged,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 7.5),
        PopupMenuButton<String>(
          key: const ValueKey('search-source-picker'),
          tooltip: '选择搜索音源',
          onSelected: settings.setSearchSource,
          itemBuilder: (_) {
            const dotColors = {
              'netease': Color(0xFFFF2D55),
              'qq': Color(0xFF31C75A),
              'kuwo': Color(0xFFF8C82B),
              'qishui': Color(0xFF6E6E73),
            };
            return AppConfig.musicSources.entries.map((entry) {
              final selected = entry.key == settings.searchSource;
              return PopupMenuItem<String>(
                key: ValueKey('search_source_${entry.key}'),
                value: entry.key,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: dotColors[entry.key] ?? const Color(0xFFFF2D55),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    entry.value,
                    style: TextStyle(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected ? legibleAccent(context) : null,
                    ),
                  ),
                ]),
              );
            }).toList();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer.withValues(
                    alpha: scheme.brightness == Brightness.dark ? .86 : .94,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: scheme.brightness == Brightness.dark
                        ? Colors.white.withValues(alpha: .07)
                        : scheme.outlineVariant.withValues(alpha: .28),
                    width: .5,
                  ),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 7.5,
                    height: 7.5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: sourceColor,
                    ),
                  ),
                  const SizedBox(width: 5.5),
                  Text(
                    sourceLabel,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.keyboard_arrow_down_rounded,
                      size: 16, color: scheme.onSurfaceVariant),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _searchField(ColorScheme scheme, {required bool wide}) =>
      MusicGlassSurface(
        blur: true,
        radius: BorderRadius.circular(999),
        child: TextField(
          key: _fieldKey,
          controller: _controller,
          focusNode: widget.focusNode,
          style: TextStyle(fontSize: 15, color: scheme.onSurface),
          cursorColor: scheme.primary,
          decoration: InputDecoration(
            hintText: '搜索音乐',
            hintStyle: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.fromLTRB(wide ? 0 : 14, 12, 0, 12),
            prefixIcon: Icon(Icons.search_rounded,
                size: 20, color: scheme.onSurfaceVariant),
            prefixIconConstraints:
                const BoxConstraints.tightFor(width: 48, height: 48),
            suffixIcon: _keyword.isEmpty
                ? null
                : GToolbarButton(
                    icon: Icons.cancel_rounded,
                    tooltip: '清除搜索',
                    backgroundColor: Colors.transparent,
                    onTap: _clearSearch,
                  ),
            suffixIconConstraints:
                const BoxConstraints.tightFor(width: 48, height: 48),
          ),
          textInputAction: TextInputAction.search,
          onSubmitted: (value) {
            final trimmed = value.trim();
            if (trimmed.isNotEmpty) _submit(trimmed);
          },
          onChanged: _onChanged,
        ),
      );

  Widget _desktopSearchToolbar() {
    final settings = context.watch<SettingsController>();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 12, 28, 15),
      child: LayoutBuilder(builder: (context, box) {
        final inline = box.maxWidth >= 590 &&
            MediaQuery.textScalerOf(context).scale(16) <= 24;
        const title = Text('搜索',
            style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800));
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (!inline)
            const Padding(padding: EdgeInsets.only(bottom: 10), child: title),
          Row(children: [
            if (inline) const Expanded(child: title),
            Flexible(
              flex: inline ? 2 : 1,
              child: SizedBox(
                width: inline ? 420 : double.infinity,
                child: _searchField(scheme, wide: true),
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: '听歌识曲',
              onPressed: _recognize,
              icon: const Icon(Icons.graphic_eq_rounded),
            ),
            PopupMenuButton<String>(
              key: const ValueKey('search-source-picker'),
              tooltip: '搜索音源',
              initialValue: settings.searchSource,
              icon: const Icon(Icons.language_rounded),
              onSelected: settings.setSearchSource,
              itemBuilder: (_) => [
                for (final entry in AppConfig.musicSources.entries)
                  CheckedPopupMenuItem(
                    key: ValueKey('search_source_${entry.key}'),
                    value: entry.key,
                    checked: entry.key == settings.searchSource,
                    child: Text(entry.value),
                  ),
              ],
            ),
          ]),
        ]);
      }),
    );
  }

  Widget _buildToolbar({required bool wide}) {
    if (!wide && PlatformMotion.isAndroid(context)) {
      return _buildAndroidReferenceToolbar();
    }
    final scheme = Theme.of(context).colorScheme;
    final inset = wide || Theme.of(context).platform == TargetPlatform.macOS
        ? GToolbar.horizontalInset(context)
        : 20.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          inset + macOSWindowControlsInset(context), 0, inset, 4),
      child: Row(children: [
        Expanded(child: _searchField(scheme, wide: wide)),
        IconButton(
            tooltip: '听歌识曲',
            onPressed: _recognize,
            icon: const Icon(Icons.graphic_eq_rounded)),
        const SizedBox(width: 8),
        TextButton(
            onPressed: () {
              FocusScope.of(context).unfocus();
              _clearSearch();
              widget.onCancel?.call();
            },
            style: TextButton.styleFrom(
                foregroundColor: legibleAccent(context),
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 8)),
            child: const Text('取消', style: TextStyle(fontSize: 16))),
      ]),
    );
  }

  Widget _buildContent(BuildContext context,
      {required bool wide, required bool pinControls}) {
    final scheme = Theme.of(context).colorScheme;
    final android = PlatformMotion.isAndroid(context);
    final desktop = usesDesktopNavigation(context);
    final mobileAndroid = !wide && android;
    final pinnedGlass = android && pinControls;
    final top = android ? topSystemInset(context) : 0.0;
    final controlsContent = Column(children: [
      KeyedSubtree(
        key: const ValueKey('search-input-toolbar'),
        child: desktop ? _desktopSearchToolbar() : _buildToolbar(wide: wide),
      ),
      if (!mobileAndroid && !desktop) _buildSourcePicker(showLabel: true),
      if (_keyword.isNotEmpty)
        Row(children: [
          Expanded(child: _buildTypeTabs()),
          if (wide && _resultCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 24),
              child: Text('$_resultCount 条结果',
                  style:
                      TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ),
        ]),
    ]);
    final controls = android
        ? GSystemBarGlass(
            key: _controlsKey,
            background: scheme.surfaceContainerLowest,
            fadeStart: .80,
            edgeAlpha: .22,
            child: Padding(
              padding: EdgeInsets.only(top: pinnedGlass ? top : 0),
              child: controlsContent,
            ),
          )
        : DecoratedBox(
            key: _controlsKey,
            decoration: BoxDecoration(
              color: desktop
                  ? desktopPageColor(context)
                  : scheme.surfaceContainerLowest,
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(24)),
            ),
            child: controlsContent,
          );
    final textScaler = MediaQuery.textScalerOf(context);
    final pinnedOverlayHeight = top +
        math.max(54.0, textScaler.scale(14.5) * 1.4 + 28) +
        (_keyword.isNotEmpty
            ? math.max(52.0, textScaler.scale(14) * 1.4 + 32)
            : 0.0);
    final scrollView = CustomScrollView(
      key: const ValueKey('search-results-scroll'),
      controller: _scrollController,
      physics: android && !MediaQuery.disableAnimationsOf(context)
          ? const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())
          : null,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (pinnedGlass)
          SliverToBoxAdapter(child: SizedBox(height: pinnedOverlayHeight))
        else if (pinControls)
          PinnedHeaderSliver(child: controls)
        else
          SliverToBoxAdapter(child: controls),
        if (_keyword.isEmpty)
          SliverToBoxAdapter(child: _buildHome(shrinkWrap: true, wide: wide))
        else if (_searching && _currentResultsEmpty)
          SliverToBoxAdapter(
              child: Semantics(
            label: '正在搜索',
            liveRegion: true,
            child: const GSkeletonList(itemCount: 8),
          ))
        else if (_pageError != null && _currentResultsEmpty)
          SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: GEmptyState(
                  icon: Icons.error_outline_rounded,
                  title: '搜索失败，请重试',
                  text: '也可以在上方切换音源，再搜一次。',
                  onRetry: _retrySearch,
                ),
              ))
        else
          ..._buildResultSlivers(compact: !wide),
        SliverToBoxAdapter(
            child: SizedBox(height: FloatingDockInsets.bottomOf(context))),
      ],
    );
    return MusicPageBackground(
        child: Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: EdgeInsets.only(top: pinnedGlass ? 0 : top),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1320),
            child: pinnedGlass
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      scrollView,
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: controls,
                      ),
                    ],
                  )
                : scrollView,
          ),
        ),
      ),
    ));
  }

  void _clearSearch() {
    _debounce?.cancel();
    _requestVersion++;
    _controller.clear();
    setState(() {
      _keyword = '';
      _results = [];
      _artists = [];
      _albums = [];
      _playlists = [];
      _combinedBatches.clear();
      _searching = false;
      _page = 1;
      _hasNextPage = false;
      _pageError = null;
      _retryPage = null;
    });
    _resetScroll();
  }

  /// The same explicit scopes remain available on both sides of a breakpoint.
  Widget _buildTypeTabs() {
    final labels = ['全部', '歌曲', '艺人', '歌单', '专辑'];
    final types = [
      _SearchType.all,
      _SearchType.song,
      _SearchType.artist,
      _SearchType.playlist,
      _SearchType.album
    ];
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Semantics(
                selected: _type == types[i],
                child: GPressScale(
                  onTap: () => _switchType(types[i]),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 12),
                    decoration: BoxDecoration(
                      border: Border(
                          bottom: BorderSide(
                        color: _type == types[i]
                            ? legibleAccent(context)
                            : Colors.transparent,
                        width: 2,
                      )),
                    ),
                    child: Text(labels[i],
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: _type == types[i]
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: _type == types[i]
                              ? legibleAccent(context)
                              : scheme.onSurfaceVariant,
                        )),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildResultSlivers({required bool compact}) {
    if (_currentResultsEmpty) {
      final (icon, text) = switch (_type) {
        _SearchType.all => (Icons.search_off, '没有找到相关内容'),
        _SearchType.song => (Icons.search_off, '没有找到相关歌曲'),
        _SearchType.artist => (Icons.person_search_outlined, '没有找到相关歌手'),
        _SearchType.album => (Icons.album_outlined, '没有找到相关专辑'),
        _SearchType.playlist => (Icons.queue_music, '没有找到相关歌单'),
      };
      return [
        SliverFillRemaining(
            hasScrollBody: false, child: GEmptyState(icon: icon, text: text))
      ];
    }
    return [
      if (_type == _SearchType.all &&
          !_searching &&
          _firstPageFailures.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 2),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('search-retry-categories'),
                onPressed: _retryCategories,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('部分结果未加载，重试'),
              ),
            ),
          ),
        ),
      if (_type == _SearchType.all)
        ..._buildCombinedSlivers(compact: compact)
      else if (_type == _SearchType.song)
        _songSliver()
      else if (_type == _SearchType.artist)
        _artistSliver()
      else if (_type == _SearchType.album)
        _albumSliver()
      else
        _buildPlaylistGrid(),
      SliverToBoxAdapter(child: _buildLoadMoreFooter()),
    ];
  }

  Widget _songSliver({List<Song>? songs, int offset = 0}) {
    final items = songs ?? _results;
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) => RepaintBoundary(
            child: SongRow(
          song: items[index],
          index: offset + index + 1,
          onTap: () => context
              .read<PlayerController>()
              .playQueue(_results, index: offset + index),
        )),
        childCount: items.length,
      ),
    );
  }

  Widget _artistSliver({List<SearchArtist>? artists}) {
    final items = artists ?? _artists;
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) => RepaintBoundary(
            child: _ArtistRow(
                artist: items[index], onTap: () => _openArtist(items[index]))),
        childCount: items.length,
      ),
    );
  }

  Widget _albumSliver({List<SearchAlbum>? albums}) {
    final items = albums ?? _albums;
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) => RepaintBoundary(
            child: _AlbumRow(
                album: items[index], onTap: () => _openAlbum(items[index]))),
        childCount: items.length,
      ),
    );
  }

  double _playlistCardHeight(double coverSize) {
    final scaler = MediaQuery.textScalerOf(context);
    // Reserve two title lines and one creator line using the card's type scale.
    return coverSize + 18 + scaler.scale(13) * 2.5 + scaler.scale(11.5) * 1.5;
  }

  Widget _buildPlaylistGrid() => SliverLayoutBuilder(
        builder: (context, constraints) {
          const spacing = 16.0;
          final width =
              (constraints.crossAxisExtent - 28).clamp(0.0, double.infinity);
          final columns = ((width + spacing) / (168 + spacing)).ceil();
          final count = columns < 1 ? 1 : columns;
          final coverSize = (width - spacing * (count - 1)) / count;
          return SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 20),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: count,
                mainAxisSpacing: spacing,
                crossAxisSpacing: spacing,
                mainAxisExtent: _playlistCardHeight(coverSize),
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final playlist = _playlists[index];
                return PlaylistCard(
                    playlist: playlist, onTap: () => _openPlaylist(playlist));
              }, childCount: _playlists.length),
            ),
          );
        },
      );

  List<Widget> _buildCombinedSlivers({required bool compact}) {
    Widget heading(String title) => SliverToBoxAdapter(
            child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
          child: Text(title,
              style: const TextStyle(
                  fontSize: 19, fontWeight: TypeScale.semibold)),
        ));
    return [
      for (final batch in _combinedBatches) ...[
        if (compact &&
            PlatformMotion.isAndroid(context) &&
            batch.songs.isNotEmpty) ...[
          heading('歌曲'),
          _songSliver(songs: batch.songs, offset: batch.songOffset),
        ],
        if (batch.artists.isNotEmpty) ...[
          heading('艺人'),
          if (compact)
            _artistSliver(artists: batch.artists)
          else
            SliverToBoxAdapter(
                child: SizedBox(
              height: 106,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: batch.artists.length,
                separatorBuilder: (_, __) => const SizedBox(width: 18),
                itemBuilder: (_, index) => _DesktopArtistCard(
                    artist: batch.artists[index],
                    onTap: () => _openArtist(batch.artists[index])),
              ),
            )),
        ],
        if ((!compact || !PlatformMotion.isAndroid(context)) &&
            batch.songs.isNotEmpty) ...[
          heading('歌曲'),
          _songSliver(songs: batch.songs, offset: batch.songOffset),
        ],
        if (batch.playlists.isNotEmpty)
          SliverToBoxAdapter(
              child: _SearchSection(
            title: '歌单',
            child: SizedBox(
              height: _playlistCardHeight(148).clamp(218.0, double.infinity),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: batch.playlists.length,
                separatorBuilder: (_, __) => const SizedBox(width: 14),
                itemBuilder: (context, index) => SizedBox(
                  width: 148,
                  child: PlaylistCard(
                      playlist: batch.playlists[index],
                      onTap: () => _openPlaylist(batch.playlists[index])),
                ),
              ),
            ),
          )),
        if (batch.albums.isNotEmpty) ...[
          heading('专辑'),
          if (compact)
            _albumSliver(albums: batch.albums)
          else
            SliverToBoxAdapter(
                child: SizedBox(
              height: 106,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: batch.albums.length,
                separatorBuilder: (_, __) => const SizedBox(width: 18),
                itemBuilder: (_, index) => _DesktopAlbumCard(
                    album: batch.albums[index],
                    onTap: () => _openAlbum(batch.albums[index])),
              ),
            )),
        ],
      ],
    ];
  }

  Widget _buildLoadMoreFooter() {
    final scheme = Theme.of(context).colorScheme;
    Widget child;
    if (_searching) {
      child = const Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              key: ValueKey('search-load-more-progress'),
              strokeWidth: 2,
              semanticsLabel: '正在加载更多搜索结果',
            )),
        SizedBox(width: 10),
        Text('正在加载更多…', style: TextStyle(fontSize: 13)),
      ]);
    } else if (_pageError != null) {
      child = TextButton.icon(
        key: const ValueKey('search-load-more-retry'),
        onPressed: _retrySearch,
        style: TextButton.styleFrom(
            minimumSize: const Size(48, 48), foregroundColor: scheme.error),
        icon: const Icon(Icons.refresh_rounded, size: 18),
        label: const Text('加载更多失败，点击重试'),
      );
    } else if (_hasNextPage) {
      // Keep an explicit action for keyboard and screen-reader users, and for
      // short result sections that do not fill the viewport yet.
      child = TextButton(
        onPressed: _loadNextPage,
        style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: scheme.onSurfaceVariant),
        child: const Text('继续下滑加载更多', style: TextStyle(fontSize: 13)),
      );
    } else if (_type == _SearchType.all && _firstPageFailures.isNotEmpty) {
      return const SizedBox.shrink();
    } else {
      child = Text('已显示全部结果',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant));
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Center(child: child),
      ),
    );
  }

  /// 搜索首页：搜索历史 + 热门搜索
  Future<void> _removeHistory(String keyword) async {
    setState(() => _history.remove(keyword));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_historyKey, _history);
  }

  Widget _buildHome({bool shrinkWrap = false, bool wide = false}) {
    final scheme = Theme.of(context).colorScheme;
    final mobileAndroid = !wide && PlatformMotion.isAndroid(context);
    return ListView(
        shrinkWrap: shrinkWrap,
        primary: shrinkWrap ? false : null,
        physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
        padding: EdgeInsets.fromLTRB(mobileAndroid ? 18 : 20,
            mobileAndroid ? 14 : 8, mobileAndroid ? 18 : 20, 32),
        children: [
          if (_history.isNotEmpty) ...[
            Row(children: [
              const Expanded(
                  child: Text('最近搜索',
                      style: TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w600))),
              if (mobileAndroid)
                IconButton(
                    tooltip: '音乐漫游',
                    onPressed: () => showMusicRoaming(context),
                    icon: const Icon(Icons.radio_rounded)),
              TextButton(
                  onPressed: _clearHistory,
                  style: TextButton.styleFrom(
                      foregroundColor: scheme.onSurfaceVariant),
                  child: const Text('清除')),
            ]),
            for (final keyword in _history)
              SizedBox(
                  height: 48,
                  child: Row(children: [
                    Icon(Icons.history_rounded,
                        size: 20, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 12),
                    Expanded(
                        child: InkWell(
                            onTap: () => _submit(keyword),
                            child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(keyword,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 16))))),
                    IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        tooltip: '删除搜索记录 $keyword',
                        onPressed: () => _removeHistory(keyword)),
                  ])),
            const SizedBox(height: 20),
          ],
          if (mobileAndroid) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('分类浏览',
                        style: TextStyle(
                            fontSize: 20,
                            height: 1.13,
                            fontWeight: FontWeight.w700)),
                    if (_history.isEmpty)
                      Tooltip(
                          message: '音乐漫游',
                          excludeFromSemantics: true,
                          child: TextButton.icon(
                              onPressed: () => showMusicRoaming(context),
                              icon: const Icon(Icons.radio_rounded),
                              label: const Text('音乐漫游'))),
                  ]),
            ),
            LayoutBuilder(builder: (context, c) {
              const spacing = 11.0;
              final columns = c.maxWidth >= 520 ? 3 : 2;
              final cardWidth =
                  (c.maxWidth - spacing * (columns - 1)) / columns;
              final extraText =
                  (MediaQuery.textScalerOf(context).scale(16) - 16)
                      .clamp(0.0, double.infinity);
              final cardHeight =
                  (cardWidth / 1.77).clamp(84.0, 140.0) + extraText;
              return Wrap(
                spacing: spacing,
                runSpacing: 12.55,
                children: [
                  for (final item in _browseCategories)
                    SizedBox(
                      width: cardWidth,
                      height: cardHeight,
                      child: _BrowseCategoryCard(
                        category: item,
                        onTap: () => _openCategory(item.name),
                      ),
                    ),
                ],
              );
            }),
          ] else ...[
            const Padding(
                padding: EdgeInsets.only(bottom: 14),
                child: Text('搜索推荐',
                    style:
                        TextStyle(fontSize: 20, fontWeight: FontWeight.w600))),
            LayoutBuilder(builder: (context, c) {
              final columns = c.maxWidth >= 720 ? 4 : 2;
              final width = (c.maxWidth - 12 * (columns - 1)) / columns;
              return Wrap(spacing: 12, runSpacing: 12, children: [
                for (var i = 0; i < _hotKeywords.length; i++)
                  SizedBox(
                      width: width,
                      height: 64 +
                          (MediaQuery.textScalerOf(context).scale(15) - 15) * 2,
                      child: _HotSearchCard(
                          label: _hotKeywords[i],
                          onTap: () => _submit(_hotKeywords[i]))),
              ]);
            }),
          ],
        ]);
  }
}

class _SearchBatch {
  const _SearchBatch(
      {required this.playlists,
      required this.songs,
      required this.artists,
      required this.albums,
      required this.songOffset});

  final List<Playlist> playlists;
  final List<Song> songs;
  final List<SearchArtist> artists;
  final List<SearchAlbum> albums;
  final int songOffset;
}

class _SearchSection extends StatelessWidget {
  const _SearchSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 19,
              height: 1.15,
              fontWeight: TypeScale.semibold,
            ),
          ),
        ),
        child,
        const SizedBox(height: 16),
      ],
    );
  }
}

class _DesktopArtistCard extends StatelessWidget {
  const _DesktopArtistCard({required this.artist, required this.onTap});

  final SearchArtist artist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GPressScale(
      onTap: onTap,
      child: SizedBox(
        width: 210,
        child: Row(
          children: [
            ClipOval(
                child: AsyncCover(url: artist.coverUrl, size: 58, radius: 29)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(artist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text('${artist.trackCount ?? 0} 首歌曲',
                      style: TextStyle(
                          fontSize: 12,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopAlbumCard extends StatelessWidget {
  const _DesktopAlbumCard({required this.album, required this.onTap});

  final SearchAlbum album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GPressScale(
      onTap: onTap,
      child: SizedBox(
        width: 240,
        child: Row(
          children: [
            AsyncCover(url: album.coverUrl, size: 58, radius: 9),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(album.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(album.artist ?? '查看专辑',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 歌手结果行：圆形头像 + 名字 + 歌曲数
class _ArtistRow extends StatelessWidget {
  const _ArtistRow({required this.artist, required this.onTap});

  final SearchArtist artist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GListTile(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      onTap: onTap,
      leading: ClipOval(
        child: AsyncCover(url: artist.coverUrl, size: 48, radius: 24),
      ),
      title: Text(artist.name,
          style: const TextStyle(fontSize: 16, fontWeight: TypeScale.regular)),
      subtitle: Text(
        artist.trackCount != null ? '${artist.trackCount} 首歌曲' : '查看歌手',
        style: const TextStyle(fontSize: 14),
      ),
      trailing: const Icon(Icons.chevron_right, size: 18),
    );
  }
}

/// 专辑结果行：方形封面 + 专辑名 + 歌手/歌曲数
class _AlbumRow extends StatelessWidget {
  const _AlbumRow({required this.album, required this.onTap});

  final SearchAlbum album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final details = <String>[
      if (album.artist != null) album.artist!,
      if (album.trackCount != null) '${album.trackCount} 首歌曲',
    ];
    return GListTile(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      onTap: onTap,
      leading: AsyncCover(url: album.coverUrl, size: 48, radius: 8),
      title: Text(album.name,
          style: const TextStyle(fontSize: 16, fontWeight: TypeScale.regular)),
      subtitle: Text(details.isEmpty ? '查看专辑' : details.join(' · '),
          style: const TextStyle(fontSize: 14)),
      trailing: const Icon(Icons.chevron_right, size: 18),
    );
  }
}

class _BrowseCategorySpec {
  const _BrowseCategorySpec(
    this.name, {
    required this.colors,
    required this.asset,
    required this.icon,
    this.subtitle = '',
  });

  final String name;
  final List<Color> colors;
  final String asset;
  final IconData icon;
  final String subtitle;
}

const _browseCategories = <_BrowseCategorySpec>[
  _BrowseCategorySpec(
    '综艺',
    colors: [Color(0xFF47080F), Color(0xFF8C1421), Color(0xFF2B0508)],
    asset: 'assets/browse/stage.webp',
    icon: Icons.mic_rounded,
  ),
  _BrowseCategorySpec(
    '流行',
    colors: [Color(0xFF5A1E30), Color(0xFFD65A7D), Color(0xFF3E1522)],
    asset: 'assets/browse/pop.webp',
    icon: Icons.album_rounded,
  ),
  _BrowseCategorySpec(
    '怀旧',
    colors: [Color(0xFF4E2A06), Color(0xFFB56713), Color(0xFF2C1603)],
    asset: 'assets/browse/retro.webp',
    icon: Icons.radio_rounded,
  ),
  _BrowseCategorySpec(
    '清晨',
    colors: [Color(0xFF6B3A2E), Color(0xFFE0813C), Color(0xFF4D2922)],
    asset: 'assets/browse/morning.webp',
    icon: Icons.wb_sunny_rounded,
  ),
  _BrowseCategorySpec(
    '华语',
    colors: [Color(0xFF3E050B), Color(0xFF9F1622), Color(0xFF280307)],
    asset: 'assets/browse/mandarin.webp',
    icon: Icons.music_note_rounded,
  ),
  _BrowseCategorySpec(
    '影视原声',
    colors: [Color(0xFF1F143B), Color(0xFF4C3384), Color(0xFF150E2A)],
    asset: 'assets/browse/cinema.webp',
    icon: Icons.movie_filter_rounded,
  ),
  _BrowseCategorySpec(
    '摇滚',
    colors: [Color(0xFF4A0C0C), Color(0xFFA6291A), Color(0xFF230505)],
    asset: 'assets/browse/rock.webp',
    icon: Icons.electric_bolt_rounded,
  ),
  _BrowseCategorySpec(
    '夜晚',
    colors: [Color(0xFF0A1626), Color(0xFF18365C), Color(0xFF07101C)],
    asset: 'assets/browse/night.webp',
    icon: Icons.nightlight_round,
  ),
  _BrowseCategorySpec(
    '清新',
    colors: [Color(0xFF0B3B2B), Color(0xFF257A4B), Color(0xFF07251B)],
    asset: 'assets/browse/fresh.webp',
    icon: Icons.eco_rounded,
  ),
  _BrowseCategorySpec(
    '欧美',
    colors: [Color(0xFF0E214B), Color(0xFF254D9E), Color(0xFF091430)],
    asset: 'assets/browse/west.webp',
    icon: Icons.headphones_rounded,
  ),
  _BrowseCategorySpec(
    'ACG',
    colors: [Color(0xFF2B184B), Color(0xFF7D3EB8), Color(0xFF1C1033)],
    asset: 'assets/browse/acg.webp',
    icon: Icons.auto_awesome,
  ),
  _BrowseCategorySpec(
    '民谣',
    colors: [Color(0xFF472A10), Color(0xFF9E6126), Color(0xFF291808)],
    asset: 'assets/browse/folk.webp',
    icon: Icons.queue_music_rounded,
  ),
  _BrowseCategorySpec(
    '学习',
    colors: [Color(0xFF102A3A), Color(0xFF21627A), Color(0xFF0A1B26)],
    asset: 'assets/browse/study.webp',
    icon: Icons.menu_book_rounded,
  ),
  _BrowseCategorySpec(
    '浪漫',
    colors: [Color(0xFF49132E), Color(0xFFB3386F), Color(0xFF2B0B1B)],
    asset: 'assets/browse/romance.webp',
    icon: Icons.favorite_rounded,
  ),
  _BrowseCategorySpec(
    '古琴',
    colors: [Color(0xFF2E3B33), Color(0xFF7FA08C), Color(0xFF1C2620)],
    asset: 'assets/browse/guqin.webp',
    icon: Icons.spa_rounded,
    subtitle: '宋式清音',
  ),
  _BrowseCategorySpec(
    '黑胶',
    colors: [Color(0xFF2A1A0C), Color(0xFFB56713), Color(0xFF170D05)],
    asset: 'assets/browse/vinyl.webp',
    icon: Icons.album_rounded,
    subtitle: '暖灯慢转',
  ),
  _BrowseCategorySpec(
    '雨声',
    colors: [Color(0xFF16232E), Color(0xFF3E6178), Color(0xFF0B141C)],
    asset: 'assets/browse/rain.webp',
    icon: Icons.umbrella_rounded,
    subtitle: '江南夜雨',
  ),
  _BrowseCategorySpec(
    '月夜',
    colors: [Color(0xFF0A1B2E), Color(0xFF2C5A7A), Color(0xFF050F1A)],
    asset: 'assets/browse/moon.webp',
    icon: Icons.dark_mode_rounded,
    subtitle: '湖月清辉',
  ),
  _BrowseCategorySpec(
    '钢琴',
    colors: [Color(0xFF4A3A28), Color(0xFFD9B380), Color(0xFF2C2115)],
    asset: 'assets/browse/piano.webp',
    icon: Icons.piano_rounded,
    subtitle: '晨光琴键',
  ),
  _BrowseCategorySpec(
    '吉他',
    colors: [Color(0xFF2E4020), Color(0xFF7AA653), Color(0xFF1A2612)],
    asset: 'assets/browse/guitar.webp',
    icon: Icons.music_note_rounded,
    subtitle: '窗边木香',
  ),
  _BrowseCategorySpec(
    '爵士',
    colors: [Color(0xFF331A08), Color(0xFFB5721E), Color(0xFF1D0E04)],
    asset: 'assets/browse/jazz.webp',
    icon: Icons.nightlife_rounded,
    subtitle: '琥珀酒吧',
  ),
  _BrowseCategorySpec(
    '电音',
    colors: [Color(0xFF0B2A33), Color(0xFF7D3EB8), Color(0xFF120826)],
    asset: 'assets/browse/electronic.webp',
    icon: Icons.graphic_eq_rounded,
    subtitle: '霓虹合成',
  ),
];

class _BrowseCategoryCard extends StatelessWidget {
  const _BrowseCategoryCard({
    required this.category,
    required this.onTap,
  });

  final _BrowseCategorySpec category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '浏览${category.name}',
      onTap: onTap,
      excludeSemantics: true,
      child: GPressScale(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: category.colors,
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(category.asset,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                    errorBuilder: (_, __, ___) => Align(
                        alignment: Alignment.centerRight,
                        child: Icon(category.icon,
                            size: 54, color: Colors.white38))),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0.35, 1.0],
                      colors: [Colors.transparent, Color(0xA6000000)],
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 10,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        category.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          shadows: [
                            Shadow(
                              color: Color(0x66000000),
                              blurRadius: 6,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                      if (category.subtitle.isNotEmpty)
                        Text(
                          category.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xD9FFFFFF),
                            fontSize: 11.5,
                            height: 1.25,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HotSearchCard extends StatelessWidget {
  const _HotSearchCard({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: GPressScale(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(children: [
            Expanded(
                child: Text(label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: scheme.onSurface,
                        fontSize: 15,
                        fontWeight: FontWeight.w500))),
            const SizedBox(width: 6),
            Icon(Icons.north_west_rounded,
                size: 16, color: scheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}
