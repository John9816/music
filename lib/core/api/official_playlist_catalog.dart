part of 'public_music_catalog.dart';

typedef PublicPlaylistPage = ({List<Song> songs, bool hasMore, int nextOffset});

/// Public playlist pages are authoritative only when identity, pagination and
/// every returned track can be validated. Null retains the existing fallback.
extension OfficialPlaylistCatalog on PublicMusicCatalog {
  Future<PublicPlaylistPage?> sourcePlaylistPage(
      String source, String id, int offset, int limit) async {
    if (!RegExp(r'^[1-9][0-9]*$').hasMatch(id) ||
        offset < 0 ||
        limit < 1 ||
        limit > 300 ||
        (source == 'kuwo' && offset % limit != 0)) {
      return null;
    }
    if (source == 'kuwo') return _kuwoPlaylistPage(id, offset, limit);
    if (source == 'qq') return _qqPlaylistPage(id, offset, limit);
    return null;
  }

  Future<List<Playlist>?> qqPlaylists(int offset, int limit) async {
    if (offset < 0 || limit < 1 || limit > 100) return null;
    try {
      final response = await client.getPublicCatalog(Uri.https(
          'c.y.qq.com', '/splcloud/fcgi-bin/fcg_get_diss_by_tag.fcg', {
        ..._qqPlaylistParams,
        'categoryId': '10000000',
        'sortId': '5',
        'sin': '$offset',
        'ein': '${offset + limit - 1}',
      }));
      final data = response['data'];
      if (response['code'] != 0 ||
          response['subcode'] != 0 ||
          data is! Map ||
          _number(data['sin']) != offset ||
          _number(data['ein']) != offset + limit - 1) {
        return null;
      }
      final total = _number(data['sum']);
      final rows = data['list'];
      if (total == null ||
          total < 0 ||
          rows is! List ||
          rows.length != (total - offset).clamp(0, limit)) {
        return null;
      }
      final result = <Playlist>[];
      for (final row in rows) {
        if (row is! _Row ||
            _first(row, 'dissid') == null ||
            _first(row, 'dissname') == null) {
          return null;
        }
        final creator = row['creator'];
        result.add(Playlist.fromV1({
          'id': row['dissid'],
          'name': row['dissname'],
          'source': 'qq',
          'coverUrl': row['imgurl'],
          'description': row['introduction'],
          'creatorName': creator is Map ? creator['name'] : null,
          'playCount': _number(row['listennum']),
        }));
      }
      return result;
    } on Exception {
      return null;
    }
  }

  Future<PublicPlaylistPage?> _qqPlaylistPage(
      String id, int offset, int limit) async {
    try {
      final response = await client.getPublicCatalog(Uri.https(
          'c.y.qq.com', '/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg', {
        ..._qqPlaylistParams,
        'type': '1',
        'json': '1',
        'utf8': '1',
        'onlysong': '0',
        'disstid': id,
        'song_begin': '$offset',
        'song_num': '$limit',
      }));
      final lists = response['cdlist'];
      if (response['code'] != 0 ||
          response['subcode'] != 0 ||
          lists is! List ||
          lists.length != 1 ||
          lists.single is! Map) {
        return null;
      }
      final data = lists.single as Map;
      final total = _number(data['total_song_num']);
      final rows = data['songlist'];
      if (data['disstid'].toString() != id ||
          _number(data['song_begin']) != offset ||
          total == null ||
          total < 0 ||
          rows is! List ||
          _number(data['cur_song_num']) != rows.length ||
          rows.length != (total - offset).clamp(0, limit)) {
        return null;
      }
      final songs = <Song>[];
      for (final row in rows) {
        if (row is! _Row ||
            _first(row, 'songmid') == null ||
            _first(row, 'songname songorig name') == null) {
          return null;
        }
        songs.add(Song.fromV1(_qqRow(row, 'song')));
      }
      return (
        songs: songs,
        hasMore: offset + songs.length < total,
        nextOffset: offset + songs.length
      );
    } on Exception {
      return null;
    }
  }

  Future<PublicPlaylistPage?> _kuwoPlaylistPage(
      String id, int offset, int limit) async {
    try {
      final data = await client
          .getPublicCatalog(Uri.https('nplserver.kuwo.cn', '/pl.svc', {
        'op': 'getlistinfo',
        'pid': id,
        'pn': '${offset ~/ limit}',
        'rn': '$limit',
        'encode': 'utf8',
        'keyset': 'pl2012',
        'vipver': 'MUSIC_9.0.5.0_W1',
      }));
      final total = _number(data['total']);
      final rows = data['musiclist'];
      if (data['result'] != 'ok' ||
          data['id'].toString() != id ||
          _number(data['pn']) != offset ~/ limit ||
          _number(data['rn']) != limit ||
          total == null ||
          total < 0 ||
          rows is! List ||
          rows.length != (total - offset).clamp(0, limit)) {
        return null;
      }
      final songs = <Song>[];
      for (final raw in rows) {
        if (raw is! _Row) return null;
        final row = _kuwoRow(raw, 'song');
        if (_first(row, 'id') == null || _first(row, 'name') == null) {
          return null;
        }
        songs.add(Song.fromV1(row));
      }
      return (
        songs: songs,
        hasMore: offset + songs.length < total,
        nextOffset: offset + songs.length
      );
    } on Exception {
      return null;
    }
  }
}

const _qqPlaylistParams = <String, String>{
  'g_tk': '5381',
  'uin': '0',
  'format': 'json',
  'inCharset': 'utf-8',
  'outCharset': 'utf-8',
  'notice': '0',
  'platform': 'yqq.json',
  'needNewCode': '0',
};
