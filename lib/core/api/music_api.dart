import '../config/app_config.dart';
import '../models/artist_info.dart';
import '../models/playlist.dart';
import '../models/playback_info.dart';
import '../models/song.dart';
import '../player/lrc_parser.dart';
import 'api_client.dart';
import 'public_music_catalog.dart';

/// 搜索歌手结果（api/v1/music/search type=ARTIST）
class SearchArtist {
  const SearchArtist({
    required this.id,
    required this.name,
    this.coverUrl,
    this.trackCount,
    this.source,
  });

  final String id;
  final String name;
  final String? coverUrl;
  final int? trackCount;
  final String? source;

  factory SearchArtist.fromJson(Map<String, dynamic> json) => SearchArtist(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        coverUrl: _textOrNull(json['coverUrl']),
        trackCount: (json['trackCount'] as num?)?.toInt(),
        source: _textOrNull(json['source']),
      );
}

/// 搜索专辑结果（api/v1/music/search type=ALBUM）
class SearchAlbum {
  const SearchAlbum({
    required this.id,
    required this.name,
    this.artist,
    this.coverUrl,
    this.trackCount,
    this.source,
  });

  final String id;
  final String name;
  final String? artist;
  final String? coverUrl;
  final int? trackCount;
  final String? source;

  factory SearchAlbum.fromJson(Map<String, dynamic> json) => SearchAlbum(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        artist: _textOrNull(json['artist']),
        coverUrl: _textOrNull(json['coverUrl']),
        trackCount: (json['trackCount'] as num?)?.toInt(),
        source: _textOrNull(json['source']),
      );
}

/// 歌手页使用的专辑及其歌曲。
class ArtistAlbum {
  const ArtistAlbum({required this.album, required this.songs});

  final Album album;
  final List<Song> songs;
}

/// 歌手页音乐目录。当前由歌曲搜索结果聚合，后续可无缝替换专用接口。
class ArtistCatalog {
  const ArtistCatalog({
    required this.songs,
    required this.albums,
    this.hasMore = false,
    this.nextOffset = 0,
  });

  final List<Song> songs;
  final List<ArtistAlbum> albums;
  final bool hasMore;
  final int nextOffset;

  factory ArtistCatalog.fromSongs({
    required String artistName,
    required List<Song> searchedSongs,
    bool hasMore = false,
    int? nextOffset,
  }) {
    final normalizedName = _normalizeArtistName(artistName);
    final songs = searchedSongs.where((song) {
      return song.artists.any(
        (artist) => _normalizeArtistName(artist.name) == normalizedName,
      );
    }).toList();

    final albumGroups = <String, List<Song>>{};
    final albums = <String, Album>{};
    for (final song in songs) {
      final album = song.album;
      if (album.name.trim().isEmpty) continue;
      final key = album.id != 0
          ? 'id:${album.id}'
          : 'name:${album.name.trim().toLowerCase()}';
      albums.putIfAbsent(key, () => album);
      albumGroups.putIfAbsent(key, () => []).add(song);
    }

    return ArtistCatalog(
      songs: List.unmodifiable(songs),
      albums: List.unmodifiable([
        for (final entry in albums.entries)
          ArtistAlbum(
            album: entry.value,
            songs: List.unmodifiable(albumGroups[entry.key]!),
          ),
      ]),
      hasMore: hasMore,
      nextOffset: nextOffset ?? searchedSongs.length,
    );
  }
}

/// 本地默认分类目录（与 Android/macOS 版一致）
const List<PlaylistCategoryGroup> kPlaylistCategories =
    kPlaylistCategoryCatalog;

class PlaylistSongPage {
  const PlaylistSongPage(
      {required this.songs, required this.hasMore, required this.nextOffset});
  final List<Song> songs;
  final bool hasMore;
  final int nextOffset;
}

/// 音乐接口，对应 macOS 版 MusicApiService。
class MusicApi {
  MusicApi({ApiClient? client}) : _client = client ?? ApiClient.instance;

  final ApiClient _client;
  late final _public = PublicMusicCatalog(_client);
  Future<Song?> qqTrack(String mid) => _public.qqTrack(mid);

  static const _defaultSource = 'netease';

  /// 每日推荐 / 最新歌曲
  Future<List<Song>> getDailyRecommend({String source = _defaultSource}) async {
    if (source == 'netease') {
      final result = await _public.newSongs();
      if (result != null) return result;
    }
    final data = await _client.getJson('api/v1/music/new', params: {
      'source': source,
      'page': '1',
      'pageSize': '30',
    });
    return _songList(data);
  }

  /// 最新专辑
  Future<List<Album>> getNewestAlbums({String source = _defaultSource}) async {
    if (source == 'netease') {
      final result = await _public.newAlbums();
      if (result != null) return result;
    }
    final data = await _client.getJson('api/v1/music/new', params: {
      'source': source,
      'page': '1',
      'pageSize': '12',
    });
    return _albumList(data);
  }

  /// 热门歌单
  Future<List<Playlist>> getTopPlaylists({
    String source = _defaultSource,
    String? category,
    int offset = 0,
    int limit = 20,
  }) async {
    if (source == 'netease') {
      final result = await _public.playlists(category, offset, limit);
      if (result != null) return result;
    } else if (source == 'kuwo' &&
        (category == null || category.isEmpty || category == '全部')) {
      final result = await _public.kuwoPlaylists(offset, limit);
      if (result != null) return result;
    } else if (source == 'qq' &&
        (category == null || category.isEmpty || category == '全部')) {
      final result = await _public.qqPlaylists(offset, limit);
      if (result != null) return result;
    }
    final data = await _client.getJson('api/v1/music/playlist', params: {
      'source': source,
      'order': 'hot',
      'page': '${(offset ~/ limit) + 1}',
      'pageSize': '$limit',
      if (category != null) 'category': category,
    });
    return _playlistList(data);
  }

  /// 首页匿名推荐歌单。
  Future<List<Playlist>> getRecommendedPlaylists({
    String source = _defaultSource,
    int limit = 20,
  }) async {
    if (source == 'netease' && limit > 0) {
      final rows = await _public.recommendations(limit);
      if (rows != null) return rows;
    } else if (source == 'kuwo') {
      final rows = await _public.kuwoPlaylists(0, limit);
      if (rows != null) return rows;
    } else if (source == 'qq') {
      final rows = await _public.qqPlaylists(0, limit);
      if (rows != null) return rows;
    }
    final data = await _client.getJson('api/v1/music/playlist/recommend',
        params: {'source': source, 'limit': '$limit'});
    return _playlistList(data);
  }

  /// 歌单分类目录（本地默认值，不依赖后端）
  List<PlaylistCategoryGroup> getPlaylistCategories() => kPlaylistCategories;

  /// 排行榜列表
  Future<List<Playlist>> getTopLists({String source = _defaultSource}) async {
    final official = await _public.charts(source);
    if (official != null) return official;
    final data = await _client.getJson('api/v1/music/toplist', params: {
      'source': source,
    });
    return _playlistList(data);
  }

  /// 歌单详情
  Future<List<Song>> getPlaylistDetail(
    int id, {
    String source = _defaultSource,
  }) async {
    if (source == 'netease') {
      final page = await _public.trackPage(id.toString(), 0, 300);
      if (page != null) return page.songs;
    }
    if (source == 'qq' || source == 'kuwo') {
      final page = await _public.sourcePlaylistPage(source, '$id', 0, 300);
      if (page != null) return page.songs;
    }
    final data = await _client.getJson('api/v1/music/playlist/detail', params: {
      'source': source,
      'page': '1',
      'pageSize': '300',
      'id': '$id',
    });
    return _songList(data);
  }

  Future<PlaylistSongPage> getPlaylistPage(
    String id, {
    required String source,
    int offset = 0,
    int limit = 100,
  }) async {
    final size = limit.clamp(1, 100);
    if (source == 'netease') {
      final page = await _public.trackPage(id, offset, size);
      if (page != null) {
        return PlaylistSongPage(
            songs: page.songs,
            hasMore: page.hasMore,
            nextOffset: page.nextOffset);
      }
    }
    if (source == 'qq' || source == 'kuwo') {
      final page = await _public.sourcePlaylistPage(source, id, offset, size);
      if (page != null) {
        return PlaylistSongPage(
            songs: page.songs,
            hasMore: page.hasMore,
            nextOffset: page.nextOffset);
      }
    }
    final data = await _client.getJson('api/v1/music/playlist/detail', params: {
      'source': AppConfig.normalizeMusicSource(source),
      'id': id,
      'page': '${offset ~/ size + 1}',
      'pageSize': '$size',
    });
    final songs = _songList(data);
    final total = (data['total'] as num?)?.toInt();
    return PlaylistSongPage(
        songs: songs,
        hasMore: songs.isNotEmpty &&
            (total == null
                ? songs.length >= size
                : offset + songs.length < total),
        nextOffset: offset + size);
  }

  /// 排行榜详情
  Future<List<Song>> getTopListDetail(
    int id, {
    String source = _defaultSource,
  }) =>
      _topListSongs(id, source, 300);

  Future<List<Song>> getTopListPreview(
    int id, {
    String source = _defaultSource,
  }) =>
      _topListSongs(id, source, 3);

  Future<List<Song>> _topListSongs(int id, String source, int limit) async {
    if (source == 'netease') {
      final page = await _public.trackPage(id.toString(), 0, limit);
      if (page != null) return page.songs.take(limit).toList();
    }
    if (source == 'qq' && id > 0) {
      final songs = await _public.qqSongs(chart: id);
      if (songs != null) {
        return limit == 300 ? songs : songs.take(limit).toList();
      }
    }
    final data = await _client.getJson('api/v1/music/toplist/detail', params: {
      'source': source,
      'page': '1',
      'pageSize': '$limit',
      'id': '$id',
    });
    return _songList(data).take(limit).toList();
  }

  /// 搜索歌曲
  Future<List<Song>> searchSongs(
    String keyword, {
    String source = _defaultSource,
    int offset = 0,
    int limit = 30,
  }) async {
    if (source == 'netease') {
      final rows = await _public.search(keyword, 1, 'songs', offset, limit);
      if (rows != null) return rows.map(PublicMusicCatalog.song).toList();
    } else {
      final rows =
          await _public.searchV1(source, keyword, 'song', offset, limit);
      if (rows != null) return rows.map(Song.fromV1).toList();
    }
    final data = await _client.getJson('api/v1/music/search', params: {
      'source': source,
      'keyword': keyword,
      'type': 'SONG',
      'page': '${(offset ~/ limit) + 1}',
      'pageSize': '$limit',
    });
    return _songList(data);
  }

  /// 搜索歌单
  Future<List<Playlist>> searchPlaylists(
    String keyword, {
    String source = _defaultSource,
    int offset = 0,
    int limit = 30,
  }) async {
    if (source == 'netease') {
      final rows =
          await _public.search(keyword, 1000, 'playlists', offset, limit);
      if (rows != null) return rows.map(PublicMusicCatalog.playlist).toList();
    } else if (source == 'kuwo') {
      final rows =
          await _public.searchV1(source, keyword, 'playlist', offset, limit);
      if (rows != null) return rows.map(Playlist.fromV1).toList();
    }
    final data = await _client.getJson('api/v1/music/search', params: {
      'source': source,
      'keyword': keyword,
      'type': 'PLAYLIST',
      'page': '${(offset ~/ limit) + 1}',
      'pageSize': '$limit',
    });
    return _playlistList(data);
  }

  /// 搜索专辑
  Future<List<SearchAlbum>> searchAlbums(
    String keyword, {
    String source = _defaultSource,
    int offset = 0,
    int limit = 30,
  }) async {
    if (source == 'netease') {
      final rows = await _public.search(keyword, 10, 'albums', offset, limit);
      if (rows != null) {
        return rows.map((r) {
          final a = PublicMusicCatalog.album(r);
          return SearchAlbum(
              id: a.detailId,
              name: a.name,
              artist: a.artistName,
              coverUrl: a.picUrl,
              trackCount: int.tryParse(r['size'].toString()),
              source: source);
        }).toList();
      }
    } else {
      final rows =
          await _public.searchV1(source, keyword, 'album', offset, limit);
      if (rows != null) return rows.map(SearchAlbum.fromJson).toList();
    }
    final data = await _client.getJson('api/v1/music/search', params: {
      'source': source,
      'keyword': keyword,
      'type': 'ALBUM',
      'page': '${(offset ~/ limit) + 1}',
      'pageSize': '$limit',
    });
    return _jsonList(data['albums'])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .map(SearchAlbum.fromJson)
        .toList();
  }

  /// 搜索歌手（返回歌手列表，点击后可用歌手名再搜歌曲）
  Future<List<SearchArtist>> searchArtists(
    String keyword, {
    String source = _defaultSource,
    int offset = 0,
    int limit = 30,
  }) async {
    if (source == 'netease') {
      final rows = await _public.search(keyword, 100, 'artists', offset, limit);
      if (rows != null) {
        return rows
            .map((r) => SearchArtist(
                id: r['id'].toString(),
                name: r['name'] as String,
                coverUrl: r['picUrl']?.toString(),
                trackCount: int.tryParse(r['musicSize'].toString()),
                source: source))
            .toList();
      }
    } else {
      final rows =
          await _public.searchV1(source, keyword, 'artist', offset, limit);
      if (rows != null) return rows.map(SearchArtist.fromJson).toList();
    }
    final data = await _client.getJson('api/v1/music/search', params: {
      'source': source,
      'keyword': keyword,
      'type': 'ARTIST',
      'page': '${(offset ~/ limit) + 1}',
      'pageSize': '$limit',
    });
    return _jsonList(data['artists'])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .map(SearchArtist.fromJson)
        .toList();
  }

  /// 按歌手名解析网易云歌手并拉最新发行（专辑/单曲）。
  ///
  /// 历史/收藏里只有歌手名没有平台 ID，先搜歌手并要求名字精确匹配，
  /// 避免同名歌手串号。找不到或接口不可用返回空列表。
  /// 目前只有网易云有免签名直连接口，QQ/酷我暂不支持。
  Future<List<ArtistAlbumEntry>> getArtistLatestAlbums(
      String artistName) async {
    final name = artistName.trim();
    if (name.isEmpty) return const [];
    final artists = await searchArtists(name, source: 'netease', limit: 5);
    SearchArtist? match;
    for (final artist in artists) {
      if (artist.name.trim().toLowerCase() == name.toLowerCase()) {
        match = artist;
        break;
      }
    }
    if (match == null || match.id.isEmpty) return const [];
    return await _public.artistLatestAlbums(match.id,
            artistCoverUrl: match.coverUrl) ??
        const [];
  }

  /// 获取专辑歌曲。
  Future<List<Song>> getAlbumDetail(
    String id, {
    String source = _defaultSource,
    int offset = 0,
    int limit = 100,
  }) async {
    if (source == 'netease') {
      final rows = await _public.albumPage(id, offset, limit);
      if (rows != null) return rows;
    }
    if (source == 'qq') {
      final songs =
          await _public.qqSongs(album: id, offset: offset, limit: limit);
      if (songs != null) return songs;
    }
    final data = await _client.getJson('api/v1/music/album/detail', params: {
      'source': source,
      'id': id,
      'page': '${(offset ~/ limit) + 1}',
      'pageSize': '$limit',
    });
    return _songList(data);
  }

  /// Prefer the source catalog for public artist metadata.
  Future<ArtistInfo> getArtistInfo(
    String artistId, {
    String source = _defaultSource,
    String fallbackName = '',
  }) async {
    if (source == 'netease') {
      final info = await _public.artistInfo(artistId);
      if (info != null) return info;
    }
    final data = await _client.getJson('api/v1/music/artist', params: {
      'source': source,
      'ids': artistId,
    });
    final items = _jsonList(data['list']);
    final raw = items.isEmpty
        ? const <String, dynamic>{}
        : Map<String, dynamic>.from(items.first as Map);
    return ArtistInfo.fromJson(raw, fallbackName: fallbackName);
  }

  /// 获取歌手歌曲与专辑目录。
  ///
  /// 有歌手 ID 时使用后端专用作品接口；旧数据没有 ID 时保留搜索聚合回退。
  Future<ArtistCatalog> getArtistCatalog(
    String artistName, {
    String source = _defaultSource,
    String? artistId,
    int limit = 30,
  }) async {
    return getArtistCatalogPage(
      artistName,
      artistId: artistId,
      source: source,
      limit: limit,
    );
  }

  Future<ArtistCatalog> getArtistCatalogPage(
    String artistName, {
    String source = _defaultSource,
    String? artistId,
    int offset = 0,
    int limit = 30,
  }) async {
    if (artistId != null && artistId.trim().isNotEmpty) {
      final pageSize = limit;
      if (source == 'netease') {
        final page = await _public.artistSongs(artistId, offset, limit);
        if (page != null) {
          return ArtistCatalog.fromSongs(
              artistName: artistName,
              searchedSongs: page.songs,
              hasMore: page.hasMore,
              nextOffset: offset + limit);
        }
      }
      final data = await _client.getJson('api/v1/music/artist/works', params: {
        'source': source,
        'id': artistId,
        'type': 'song',
        'page': '${(offset ~/ pageSize) + 1}',
        'pageSize': '$pageSize',
      });
      final songs = _songListValue(data['songs']);
      final total = (data['total'] as num?)?.toInt();
      return ArtistCatalog.fromSongs(
        artistName: artistName,
        searchedSongs: songs,
        hasMore: total == null
            ? songs.length >= pageSize
            : offset + songs.length < total,
        nextOffset: offset + pageSize,
      );
    }
    final searched = await searchSongs(
      artistName,
      source: source,
      offset: offset,
      limit: limit,
    );
    return ArtistCatalog.fromSongs(
      artistName: artistName,
      searchedSongs: searched,
      hasMore: searched.length >= limit,
      // The API paginates by page/pageSize. Advance by the requested page
      // size so a short page cannot map the next request back to page 1.
      nextOffset: offset + limit,
    );
  }

  /// Convenience for callers that only need the audio URL.
  Future<String?> getSongUrl(
    String id, {
    String source = _defaultSource,
    String quality = 'exhigh',
    bool prefetch = false,
  }) async {
    return (await getPlaybackInfo(
      id,
      source: source,
      quality: quality,
      prefetch: prefetch,
    ))
        .playUrl;
  }

  /// Resolve audio together with the recording identity used for its lyrics.
  Future<PlaybackInfo> getPlaybackInfo(
    String id, {
    String source = _defaultSource,
    String quality = 'exhigh',
    bool prefetch = false,
  }) async {
    final data = await _client.getJson(
      'api/v1/music/play',
      params: {
        'source': source,
        'id': id,
        'quality': AppConfig.qualityValues[quality] ?? '320k',
        if (prefetch) 'prefetch': 'true',
      },
      retry: false,
    );
    // Same-origin streams are relative for web clients. Native playback and
    // downloads need the full API URL, preserving the encoded stream ticket.
    final playUrl = _textOrNull(data['playUrl']);
    final uri = playUrl == null ? null : Uri.parse(playUrl);
    return PlaybackInfo.fromJson(
      {
        ...data,
        if (uri != null && !uri.hasScheme)
          'playUrl': Uri.parse(AppConfig.apiBaseUrl).resolveUri(uri).toString(),
      },
      id: id,
      source: source,
    );
  }

  Future<Map<String, dynamic>> _neteaseLyrics(String id) => _client
          .getPublicCatalog(Uri.https('music.163.com', '/api/song/lyric/v1', {
        'id': id,
        'lv': '-1',
        'kv': '-1',
        'tv': '-1',
        'yv': '-1',
        'rv': '-1',
      }));

  Future<List<LrcLine>> translatedLyrics(String id) async {
    if (!RegExp(r'^[1-9][0-9]*$').hasMatch(id)) return const [];
    final result = await _neteaseLyrics(id);
    final translation = result['tlyric'];
    if (result['code'] != 200 || translation is! Map) return const [];
    return parseLrc(_lyricBody(translation['lyric']) ?? '');
  }

  /// Prefer verified word timing; keep ordinary lyrics for unsupported formats.
  Future<String?> getLyric(
    String id, {
    String source = _defaultSource,
    bool requireVerified = false,
  }) async {
    String? original;
    if (source == 'netease' && RegExp(r'^[1-9][0-9]*$').hasMatch(id)) {
      try {
        final result = await _neteaseLyrics(id);
        if (result['code'] == 200) {
          for (final key in ['yrc', 'klyric']) {
            final payload = result[key];
            final words = payload is Map ? _lyricBody(payload['lyric']) : null;
            if (words != null && parseKaraokeLrc(words).isNotEmpty) {
              return words;
            }
          }
          final lrc = result['lrc'];
          original = lrc is Map ? _lyricBody(lrc['lyric']) : null;
        }
      } on Exception {/* Existing backend handles unavailable lyrics. */}
    }
    try {
      final data = await _client
          .getJson('api/v1/music/lyric',
              params: {
                'source': source,
                'id': id,
                'timestamp': '${DateTime.now().millisecondsSinceEpoch}',
              },
              retry: false)
          .timeout(Duration(seconds: original == null ? 6 : 2));
      if (requireVerified && data['official'] == false) return original;
      String? timed;
      for (final key in ['ttmlLyrics', 'ttml', 'karaokeLyrics', 'lineLyrics']) {
        final raw = _lyricBody(data[key]);
        if (raw == null) continue;
        final parsed = parseLrc(raw);
        if (parsed.any((line) => line.words.isNotEmpty)) return raw;
        if (parsed.any((line) => line.text.isNotEmpty)) timed ??= raw;
        if (key == 'lineLyrics' && !raw.startsWith('<')) original ??= raw;
      }
      return timed ?? original;
    } on Exception {
      if (original != null) return original;
      rethrow;
    }
  }

  /// A candidate must identify the same recording and account for the
  /// entire untimed text, including repetitions.
  Future<String?> findTimedLyrics(Song song, String plain) async {
    String compact(String text) => text.replaceAll(RegExp(r'\s+'), '');
    String normalize(String text) =>
        text.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
    final title = compact(song.name);
    final artist = song.artistNames.trim();
    if (song.source != 'netease' ||
        title.isEmpty ||
        artist.isEmpty ||
        artist == '未知歌手' ||
        song.durationMs <= 0 ||
        parseLrc(plain).isNotEmpty ||
        plain.split('\n').where((s) => s.trim().isNotEmpty).length < 3) {
      return null;
    }
    final expected = normalize(plain);
    if (expected.length < 12) return null;
    final hits = await _public.searchV1('kuwo', '$title $artist', 'song', 0, 8);
    if (hits == null) return null;
    for (final candidate in hits.map(Song.fromV1)) {
      if (!RegExp(r'^[1-9]\d*$').hasMatch(candidate.id) ||
          compact(candidate.name).toLowerCase() != title.toLowerCase() ||
          compact(candidate.artistNames).toLowerCase() !=
              compact(artist).toLowerCase() ||
          candidate.durationMs <= 0 ||
          (candidate.durationMs - song.durationMs).abs() > 1000) {
        continue;
      }
      String? raw;
      try {
        raw =
            await getLyric(candidate.id, source: 'kuwo', requireVerified: true)
                .timeout(const Duration(seconds: 3));
      } on Exception {/* Try the public line timestamps below. */}
      if (raw == null || parseLrc(raw).isEmpty) {
        try {
          raw = await _kuwoLineTiming(candidate.id);
        } on Exception {
          return null;
        }
      }
      if (raw == null) return null;
      final lines =
          parseLrc(raw).where((line) => line.text.trim().isNotEmpty).toList();
      if (lines.length < 3 ||
          lines.first.time == lines.last.time ||
          lines.last.time.inMilliseconds >= song.durationMs ||
          normalize(lines.map((line) => line.text).join()) != expected) {
        return null;
      }
      return raw;
    }
    return null;
  }

  Future<String?> _kuwoLineTiming(String id) async {
    final result = await _client.getPublicCatalog(Uri.https(
        'www.kuwo.cn', '/openapi/v1/www/lyric/getlyric', {'musicId': id}));
    final data = result['data'];
    if (result['code'] != 200 || data is! Map) return null;
    final lines = <String>[];
    for (final row in _jsonList(data['lrclist'])) {
      final seconds = double.tryParse('${row['time']}');
      final text = row['lineLyric'];
      if (seconds == null ||
          !seconds.isFinite ||
          seconds < 0 ||
          seconds >= 6000 ||
          text is! String ||
          text.trim().isEmpty) {
        continue;
      }
      final ms = (seconds * 1000).round();
      lines.add(
          '[${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}.${(ms % 1000).toString().padLeft(3, '0')}]${text.trim()}');
    }
    return lines.isEmpty ? null : lines.join('\n');
  }

  List<Song> _songList(Map<String, dynamic> data) {
    return _songListValue(data['list']);
  }

  List<Song> _songListValue(Object? value) {
    return _jsonList(value)
        .map((e) => Song.fromV1(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  List<Playlist> _playlistList(Map<String, dynamic> data) {
    return _jsonList(data['playlists'] ?? data['list'])
        .map((e) => Playlist.fromV1(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  List<Album> _albumList(Map<String, dynamic> data) {
    final seen = <String>{};
    final result = <Album>[];
    for (final raw in _jsonList(data['list'])) {
      final album = _albumFromSong(Map<String, dynamic>.from(raw as Map));
      final dedupeKey = album.sourceId != null && album.sourceId!.isNotEmpty
          ? 'id:${album.sourceId}'
          : album.id != 0
              ? 'id:${album.id}'
              : 'name:${album.name.trim().toLowerCase()}';
      if (album.name.trim().isNotEmpty && seen.add(dedupeKey)) {
        result.add(album);
      }
    }
    return result;
  }

  Album _albumFromSong(Map<String, dynamic> json) {
    final sourceId = json['albumId']?.toString().trim() ?? '';
    final id = int.tryParse(sourceId) ?? 0;
    final albumName = json['album']?.toString() ?? '';
    return Album(
      id: id,
      sourceId: sourceId.isEmpty ? null : sourceId,
      name: albumName.isEmpty ? (json['name']?.toString() ?? '') : albumName,
      picUrl: _textOrNull(json['coverUrl']),
      artistName: _textOrNull(json['artist'] ?? json['artistName']),
    );
  }
}

Iterable<dynamic> _jsonList(Object? value) {
  if (value is! List) return const [];
  return value.whereType<Map>();
}

/// NetEase may return only JSON credit rows, sometimes followed by an
/// empty timestamp. Keep genuine plain text and timed rows for all readers.
String? _lyricBody(Object? payload) {
  if (payload is! String) return null;
  final metadata = RegExp(r'^\[(?:ar|ti|al|by|re|ve|offset):[^\]]*\]$',
      caseSensitive: false);
  final timestamps = RegExp(r'\[\d{1,2}:\d{1,2}(?:[.:]\d{1,3})?\]');
  final rows = payload.trim().split(RegExp(r'\r\n?|\n')).where((row) {
    final text = row.trim();
    if (text.startsWith('{') && text.contains('"t"') && text.contains('"c"')) {
      return false;
    }
    return !metadata.hasMatch(text);
  }).toList();
  if (!rows.any((row) => row.replaceAll(timestamps, '').trim().isNotEmpty)) {
    return null;
  }
  return rows.join('\n').trim();
}

String? _textOrNull(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

String _normalizeArtistName(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), '').toLowerCase();
