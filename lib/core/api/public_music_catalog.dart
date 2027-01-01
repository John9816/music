import 'dart:convert';
import '../models/playlist.dart';
import '../models/artist_info.dart';
import '../models/song.dart';
import 'api_client.dart';

part 'kuwo_qq_catalog.dart';
part 'official_playlist_catalog.dart';

typedef ArtistAlbumEntry = ({
  Album album,
  int? publishTimeMs,
  String? artistCoverUrl,
  String? releaseType,
  int? trackCount,
});

/// Anonymous source catalog calls. A null result means the existing provider
/// should be tried. An empty list is an authoritative empty page.
class PublicMusicCatalog {
  const PublicMusicCatalog(this.client);
  final ApiClient client;

  Future<List<Map<String, dynamic>>?> _rows(
      Uri uri, int success, List<String> path,
      {String? countKey}) async {
    try {
      final data = await client.getPublicCatalog(uri);
      if (data['code'] != success) return null;
      dynamic node = data;
      for (final key in path) {
        if (node is! Map) return null;
        if (key == path.last &&
            node[key] == null &&
            countKey != null &&
            node[countKey] == 0) {
          return [];
        }
        node = node[key];
      }
      if (node is! List) return null;
      final rows = <Map<String, dynamic>>[];
      for (final row in node) {
        if (row is! Map<String, dynamic> ||
            row['id'] == null ||
            (row['name'] ?? row['topTitle']) is! String) {
          return null;
        }
        rows.add(row);
      }
      return rows;
    } on Exception {
      return null;
    }
  }

  Uri _netease(String path, [Map<String, String>? query]) =>
      Uri.https('music.163.com', path, query);

  Future<List<Map<String, dynamic>>?> search(
          String keyword, int type, String key, int offset, int limit) =>
      _rows(
          _netease('/api/cloudsearch/pc', {
            's': keyword,
            'type': '$type',
            'offset': '$offset',
            'limit': '$limit'
          }),
          200,
          ['result', key],
          countKey: '${key.substring(0, key.length - 1)}Count');

  Future<List<Song>?> newSongs() async => (await _rows(
          _netease('/api/discovery/new/songs', {'areaId': '0'}), 200, ['data']))
      ?.take(30)
      .map(song)
      .toList();

  Future<List<Album>?> newAlbums() async => (await _rows(
          _netease('/api/discovery/newAlbum',
              {'area': 'ALL', 'offset': '0', 'limit': '12'}),
          200,
          ['albums']))
      ?.take(12)
      .map(album)
      .toList();

  Future<List<Playlist>?> playlists(
          String? category, int offset, int limit) async =>
      (await _rows(
              _netease('/api/playlist/list', {
                'cat': category ?? '全部',
                'order': 'hot',
                'offset': '$offset',
                'limit': '$limit'
              }),
              200,
              ['playlists']))
          ?.map(playlist)
          .toList();

  Future<List<Playlist>?> charts(String source) async {
    if (source == 'netease') {
      return (await _rows(_netease('/api/toplist/detail'), 200, ['list']))
          ?.map(playlist)
          .toList();
    }
    if (source != 'qq') return null;
    final rows = await _rows(
        Uri.https('c.y.qq.com', '/v8/fcg-bin/fcg_myqq_toplist.fcg',
            {'format': 'json'}),
        0,
        ['data', 'topList']);
    return rows
        ?.map((r) => Playlist.fromV1({
              ...r,
              'name': r['topTitle'],
              'source': 'qq',
              'coverUrl': r['picUrl'],
              'playCount': _int(r['listenCount']),
              'trackCount': _int(r['trackCount']),
            }))
        .toList();
  }

  Future<List<Song>?> albumPage(String id, int offset, int limit) async {
    if (!RegExp(r'^[0-9]+$').hasMatch(id) || offset < 0 || limit < 1) {
      return null;
    }
    return (await _rows(_netease('/api/v1/album/$id'), 200, ['songs']))
        ?.skip(offset)
        .take(limit)
        .map(song)
        .toList();
  }

  Future<({List<Song> songs, bool hasMore, int nextOffset})?> trackPage(
      String id, int offset, int limit) async {
    if (!RegExp(r'^[0-9]+$').hasMatch(id) || offset < 0 || limit < 1) {
      return null;
    }
    try {
      final data = await client.getPublicCatalog(_netease(
          '/api/v6/playlist/detail',
          {'id': id, 'n': offset == 0 ? '$limit' : '0', 's': '0'}));
      final list = data['playlist'];
      if (data['code'] != 200 || list is! Map || list['trackIds'] is! List) {
        return null;
      }
      final count = int.tryParse(list['trackCount'].toString());
      if (count == null || count < 0) return null;
      final end = (offset + limit).clamp(0, count);
      if (offset >= count) {
        return (songs: <Song>[], hasMore: false, nextOffset: offset);
      }
      final ordered = <String>[];
      for (final entry
          in (list['trackIds'] as List).skip(offset).take(end - offset)) {
        if (entry is! Map || int.tryParse(entry['id'].toString()) == null) {
          return null;
        }
        ordered.add(entry['id'].toString());
      }
      if (ordered.length != end - offset) return null;
      final tracks = <String, Song>{};
      final embedded = list['tracks'];
      if (embedded is List) {
        for (final r in embedded.whereType<Map<String, dynamic>>()) {
          if (r['id'] != null && r['name'] is String) {
            tracks[r['id'].toString()] = song(r);
          }
        }
      }
      final missing = ordered.where((id) => !tracks.containsKey(id)).toSet();
      if (missing.isNotEmpty) {
        final rows = await _rows(
            _netease('/api/song/detail', {'ids': '[${missing.join(',')}]'}),
            200,
            ['songs']);
        if (rows == null) return null;
        for (final r in rows) {
          tracks[r['id'].toString()] = song(r);
        }
      }
      if (ordered.any((id) => !tracks.containsKey(id))) return null;
      return (
        songs: ordered.map((id) => tracks[id]!).toList(),
        hasMore: end < count,
        nextOffset: end
      );
    } on Exception {
      return null;
    }
  }

  static int _int(Object? value) => int.tryParse(value?.toString() ?? '') ?? 0;
  static List<Artist> artists(Object? value) {
    if (value is! List) return [];
    return value
        .whereType<Map>()
        .where((a) => a['name'] is String)
        .map((a) => Artist(
            id: _int(a['id']),
            sourceId: a['id']?.toString(),
            name: a['name'] as String))
        .toList();
  }

  static Album album(Map<String, dynamic> row) => Album(
      id: _int(row['id']),
      sourceId: row['id']?.toString(),
      name: row['name']?.toString() ?? '',
      picUrl: row['picUrl']?.toString(),
      artistName: artists(row['artists']).map((a) => a.name).join(' / '));

  static Song song(Map<String, dynamic> row) {
    final rawAlbum = row['al'] ?? row['album'];
    final names = artists(row['ar'] ?? row['artists']);
    return Song(
        id: row['id'].toString(),
        name: row['name'] as String,
        source: 'netease',
        artists: names.isEmpty ? const [Artist(id: 0, name: '未知歌手')] : names,
        album: album(rawAlbum is Map<String, dynamic> ? rawAlbum : {}),
        durationMs: _int(row['dt'] ?? row['duration']));
  }

  Future<List<Playlist>?> recommendations(int limit) async => (await _rows(
          _netease('/api/personalized/playlist', {'limit': '$limit'}),
          200,
          ['result']))
      ?.take(limit)
      .map(playlist)
      .toList();

  Future<ArtistInfo?> artistInfo(String id) async {
    if (!RegExp(r'^[0-9]+$').hasMatch(id)) return null;
    try {
      final data = await client.getPublicCatalog(_netease('/api/artist/$id'));
      final raw = data['artist'];
      if (data['code'] != 200 ||
          raw is! Map ||
          raw['id'].toString() != id ||
          raw['name'] is! String) {
        return null;
      }
      return ArtistInfo.fromJson({
        'name': raw['name'],
        'picUrl': raw['picUrl'],
        'profile': raw['briefDesc'],
        'songCount': raw['musicSize'],
        'albumCount': raw['albumSize']
      });
    } on Exception {
      return null;
    }
  }

  Future<({List<Song> songs, bool hasMore})?> artistSongs(
      String id, int offset, int limit) async {
    if (!RegExp(r'^[0-9]+$').hasMatch(id) || limit < 1 || offset < 0) {
      return null;
    }
    try {
      final data = await client.getPublicCatalog(_netease(
          '/api/v2/artist/songs',
          {'id': id, 'offset': '$offset', 'limit': '$limit'}));
      final rows = data['songs'];
      if (data['code'] != 200 || rows is! List || data['more'] is! bool) {
        return null;
      }
      final songs = <Song>[];
      for (final r in rows) {
        if (r is! Map<String, dynamic> ||
            r['id'] == null ||
            r['name'] is! String) {
          return null;
        }
        songs.add(song(r));
      }
      if (songs.isEmpty && data['more'] == true) return null;
      return (songs: songs, hasMore: data['more'] as bool);
    } on Exception {
      return null;
    }
  }

  /// 歌手最新发行：按时间倒序拉歌手歌曲，聚合出最近的专辑/单曲。
  ///
  /// 网易云公开的歌手专辑端点（/api/artist/albums）常被风控，
  /// 而已在用的歌手歌曲端点支持 order=time，歌曲行里带完整专辑信息
  /// （含 publishTime），聚合去重即可拿到最新发行，无需签名。
  /// 返回 null 表示接口不可用；空列表表示确实没有。
  Future<List<ArtistAlbumEntry>?> artistLatestAlbums(String id,
      {String? artistCoverUrl, int songLimit = 30, int albumLimit = 3}) async {
    if (!RegExp(r'^[0-9]+$').hasMatch(id)) return null;
    try {
      final data = await client.getPublicCatalog(_netease(
          '/api/v2/artist/songs',
          {'id': id, 'offset': '0', 'limit': '$songLimit', 'order': 'time'}));
      final rows = data['songs'];
      if (data['code'] != 200 || rows is! List) return null;
      final seen = <String>{};
      final albums = <ArtistAlbumEntry>[];
      for (final r in rows) {
        if (r is! Map<String, dynamic>) continue;
        final rawAlbum = r['album'] ?? r['al'];
        if (rawAlbum is! Map<String, dynamic>) continue;
        final albumId = rawAlbum['id']?.toString() ?? '';
        final albumName = rawAlbum['name']?.toString().trim() ?? '';
        if (albumId.isEmpty || albumId == '0' || albumName.isEmpty) continue;
        if (!seen.add(albumId)) continue;
        final publish = rawAlbum['publishTime'];
        final count = _int(rawAlbum['size']);
        final type = rawAlbum['type']?.toString().trim();
        albums.add((
          artistCoverUrl: artistCoverUrl,
          releaseType: type == null || type.isEmpty ? null : type,
          trackCount: count > 0 ? count : null,
          album: Album(
            id: _int(rawAlbum['id']),
            sourceId: albumId,
            name: albumName,
            picUrl: rawAlbum['picUrl']?.toString(),
            artistName:
                artists(rawAlbum['artists']).map((a) => a.name).join(' / '),
          ),
          publishTimeMs: publish is num && publish > 0 ? publish.toInt() : null,
        ));
        if (albums.length >= albumLimit) break;
      }
      return albums;
    } on Exception {
      return null;
    }
  }

  static Playlist playlist(Map<String, dynamic> row) => Playlist.fromV1({
        ...row,
        'source': 'netease',
        'trackCount': int.tryParse(row['trackCount'].toString()),
        'playCount': int.tryParse(row['playCount'].toString()),
        if (row['creator'] is Map) 'creatorName': row['creator']['nickname'],
      });
}
