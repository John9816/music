part of 'public_music_catalog.dart';

typedef _Row = Map<String, dynamic>;

/// Normalize anonymous catalog responses to the same fields as the V1 models.
extension KuwoQqCatalog on PublicMusicCatalog {
  Future<List<Song>?> qqSongs(
      {int? chart, String? album, int offset = 0, int limit = 300}) async {
    if (offset < 0 ||
        limit < 1 ||
        limit > 300 ||
        (chart == null &&
            !RegExp(r'^[A-Za-z0-9]{14}$').hasMatch(album ?? ''))) {
      return null;
    }
    final request = chart != null
        ? {
            'module': 'musicToplist.ToplistInfoServer',
            'method': 'GetDetail',
            'param': {'topId': chart, 'offset': offset, 'num': limit}
          }
        : {
            'module': 'music.musichallAlbum.AlbumSongList',
            'method': 'GetAlbumSongList',
            'param': {'albumMid': album, 'begin': offset, 'num': limit}
          };
    try {
      final response = await client
          .getPublicCatalog(Uri.https('u.y.qq.com', '/cgi-bin/musicu.fcg', {
        'data': jsonEncode({'req_1': request})
      }));
      final result = response['req_1'];
      if (response['code'] != 0 || result is! Map || result['code'] != 0) {
        return null;
      }
      final data = result['data'];
      if (data is! Map) return null;
      final meta = chart != null ? data['data'] : data;
      if (meta is! Map) return null;
      if (chart != null
          ? _number(meta['topId']) != chart
          : (meta['albumMid'] != album ||
              _number(meta['curBegin']) != offset)) {
        return null;
      }
      final rows = data[chart != null ? 'songInfoList' : 'songList'];
      final total = _number(meta['totalNum']);
      if (rows is! List ||
          total == null ||
          total < 0 ||
          rows.length != (total - offset).clamp(0, limit)) {
        return null;
      }
      final songs = <Song>[];
      for (final row in rows) {
        if (row is! _Row) return null;
        final track = chart != null ? row : row['songInfo'];
        if (track is! _Row ||
            _first(track, 'mid') == null ||
            _first(track, 'name') == null) {
          return null;
        }
        final record = track['album'];
        songs.add(Song.fromV1(_qqRow({
          ...track,
          'songmid': track['mid'],
          'mid': null,
          if (record is Map) ...{
            'albummid': record['mid'],
            'albumname': record['name']
          },
        }, 'song')));
      }
      return songs;
    } on Exception {
      return null;
    }
  }

  Future<Song?> qqTrack(String mid) async {
    if (!RegExp(r'^[A-Za-z0-9]{14}$').hasMatch(mid)) return null;
    try {
      final response = await client
          .getPublicCatalog(Uri.https('u.y.qq.com', '/cgi-bin/musicu.fcg', {
        'data': jsonEncode({
          'req_1': {
            'module': 'music.pf_song_detail_svr',
            'method': 'get_song_detail_yqq',
            'param': {'song_mid': mid}
          }
        })
      }));
      final request = response['req_1'];
      if (response['code'] != 0 ||
          request is! Map ||
          request['code'] != 0 ||
          request['data'] is! Map) {
        return null;
      }
      final track = request['data']['track_info'];
      if (track is! _Row ||
          track['mid'] != mid ||
          _first(track, 'name') == null) {
        return null;
      }
      final album = track['album'];
      if (album is! Map || album['mid'] == null) return null;
      return Song.fromV1(_qqRow({
        ...track,
        'songmid': mid,
        'albummid': album['mid'],
        'albumname': album['name']
      }, 'song'));
    } on Exception {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>?> searchV1(
      String source, String keyword, String type, int offset, int limit) async {
    if (limit < 1 || offset < 0 || keyword.trim().isEmpty) return null;
    final page = offset ~/ limit;
    try {
      if (source == 'kuwo') {
        final data =
            await client.getPublicCatalog(Uri.https('search.kuwo.cn', '/r.s', {
          'client': 'kt',
          'all': keyword,
          'pn': '$page',
          'rn': '$limit',
          'ft': type == 'song' ? 'music' : type,
          'encoding': 'utf8',
          'rformat': 'json',
          'vipver': 'MUSIC_9.0.5.0_W1',
          'newver': '1',
        }));
        if (!_kuwoOk(data)) return null;
        return _page(
            data['abslist'] ?? (type == 'album' ? data['albumlist'] : null),
            (r) => _kuwoRow(r, type),
            offset,
            limit,
            data['TOTAL'] ?? data['total'] ?? data['HIT']);
      }
      if (source != 'qq' || type == 'playlist') return null;
      final smart = type == 'artist';
      final uri = smart
          ? Uri.https('c.y.qq.com', '/splcloud/fcgi-bin/smartbox_new.fcg', {
              'format': 'json',
              'inCharset': 'utf8',
              'outCharset': 'utf-8',
              'key': keyword,
            })
          : Uri.https('c.y.qq.com', '/soso/fcgi-bin/search_for_qq_cp', {
              'g_tk': '5381',
              'uin': '0',
              'format': 'json',
              'inCharset': 'utf-8',
              'outCharset': 'utf-8',
              'notice': '0',
              'platform': 'h5',
              'needNewCode': '1',
              'w': keyword,
              'zhidaqu': '1',
              'catZhida': '1',
              't': type == 'album' ? '8' : '0',
              'flag': '1',
              'ie': 'utf-8',
              'sem': '1',
              'aggr': '0',
              'perpage': '$limit',
              'n': '$limit',
              'p': '${page + 1}',
              'remoteplace': 'txt.mqq.all',
            });
      final response = await client.getPublicCatalog(uri);
      final data = response['data'];
      if (_number(response['code']) != 0 || data is! Map) return null;
      final group = data[smart ? 'singer' : type];
      if (group is! Map) return null;
      final rows = group[smart ? 'itemlist' : 'list'];
      // Smartbox returns the full, short suggestion list on every call.
      if (smart && rows is List) {
        return _page(rows.skip(offset).toList(), (r) => _qqRow(r, type), offset,
            limit, rows.length);
      }
      return _page(
          rows, (r) => _qqRow(r, type), offset, limit, group['totalnum']);
    } on Exception {
      return null;
    }
  }

  Future<List<Playlist>?> kuwoPlaylists(int offset, int limit) async {
    if (limit < 1 || offset < 0) return null;
    try {
      final response = await client.getPublicCatalog(Uri.https(
          'wapi.kuwo.cn', '/api/pc/classify/playlist/getRcmPlayList', {
        'loginUid': '0',
        'loginSid': '0',
        'appUid': '76039576',
        'pn': '${offset ~/ limit + 1}',
        'rn': '$limit',
      }));
      final data = response['data'];
      if (!_kuwoOk(response) || data is! Map) return null;
      final rows = _page(data['data'], (r) => _kuwoRow(r, 'playlist'), offset,
          limit, data['total']);
      return rows?.map(Playlist.fromV1).toList();
    } on Exception {
      return null;
    }
  }
}

bool _kuwoOk(_Row data) =>
    (data['code'] == null || const {0, 200}.contains(_number(data['code']))) &&
    data['success'] != false;

List<_Row>? _page(Object? rows, _Row Function(_Row) convert, int offset,
    int limit, Object? total) {
  if (rows is! List) return null;
  if (rows.isEmpty) {
    final count = _number(total);
    return count != null && count >= 0 && count <= offset ? [] : null;
  }
  final result = <_Row>[];
  for (final raw in rows.take(limit)) {
    if (raw is! _Row) return null;
    final row = convert(raw);
    if (row['id'] == null || row['id'] == '' || row['name'] == null) {
      return null;
    }
    result.add(row);
  }
  return result;
}

int? _number(Object? value) => int.tryParse('$value');
String? _first(_Row row, String keys) {
  for (final key in keys.split(' ')) {
    final value = row[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is int) return '$value';
  }
  return null;
}

String? _kuwoImage(String? path, String base) {
  if (path == null) return null;
  final url = path.startsWith('http')
      ? path.replaceFirst('http://', 'https://')
      : 'https://img1.kuwo.cn/$base/${path.replaceFirst(RegExp(r'^/+'), '')}';
  return url.replaceFirst('/star/albumcover/120/', '/star/albumcover/500/');
}

_Row _kuwoRow(_Row r, String type) {
  String? field(String keys) => _first(r, keys);
  switch (type) {
    case 'artist':
      return {
        'source': 'kuwo',
        'id': field('ARTISTID artistid DC_TARGETID id'),
        'name': field('ARTIST name'),
        'coverUrl': _kuwoImage(
            field('hts_PICPATH PICPATH artistpic'), 'star/starheads'),
        'trackCount': _number(field('SONGNUM songnum'))
      };
    case 'album':
      return {
        'source': 'kuwo',
        'id': field('albumid id DC_TARGETID'),
        'name': field('name album ALBUM'),
        'artist': field('artist ARTIST fartist'),
        'coverUrl': _kuwoImage(field('hts_img img pic'), 'star/albumcover'),
        'trackCount': _number(field('musiccnt songnum'))
      };
    case 'playlist':
      return {
        'source': 'kuwo',
        'id': field('playlistid id DC_TARGETID'),
        'name': field('name title'),
        'creatorName': field('nickname uname'),
        'description': field('info desc'),
        'coverUrl':
            field('hts_pic pic img')?.replaceFirst('http://', 'https://'),
        'trackCount': _number(field('songnum total')),
        'playCount': _number(field('playcnt listencnt'))
      };
    default:
      final ids = field(
          'ALLARTISTID allartistid ARTISTIDS ARTISTID artistid DC_ARTISTID');
      return {
        'source': 'kuwo',
        'id': field('DC_TARGETID MUSICRID id')
            ?.replaceFirst(RegExp(r'^MUSIC_'), ''),
        'name': field('NAME SONGNAME name'),
        'artist': field('ARTIST artist')?.replaceAll('&', '/'),
        'artistIds': ids?.split(RegExp(r'[,;&|/\s]+')),
        'album': field('ALBUM album'),
        'albumId': field('ALBUMID albumid'),
        'coverUrl': _kuwoImage(
                field('albumpic pic web_albumpic_short'), 'star/albumcover') ??
            _kuwoImage(field('hts_MVPIC MVPIC'), 'wmvpic') ??
            _kuwoImage(field('web_artistpic_short PICPATH'), 'star/starheads'),
        'durationMs': (_number(r['DURATION'] ?? r['duration']) ?? 0) * 1000
      };
  }
}

_Row _qqRow(_Row r, String type) {
  String? field(String keys) => _first(r, keys);
  if (type == 'artist') {
    return {
      'source': 'qq',
      'id': field('mid id docid'),
      'name': field('name singer'),
      'coverUrl': field('pic')
    };
  }
  final mid = field('albummid albumMID albumMid mid');
  final cover = field('pic') ??
      (mid == null
          ? null
          : 'https://y.gtimg.cn/music/photo_new/T002R500x500M000$mid.jpg');
  if (type == 'album') {
    return {
      'source': 'qq',
      'id': mid ?? field('albumID id'),
      'name': field('albumName name'),
      'artist': field('singerName singer'),
      'coverUrl': cover
    };
  }
  final singers = r['singer'];
  final names = <String>[];
  final ids = <String>[];
  if (singers is List) {
    for (final singer in singers.whereType<_Row>()) {
      final name = _first(singer, 'name');
      if (name == null) continue;
      if (ids.length == names.length) {
        final id = _first(singer, 'mid id');
        if (id != null) ids.add(id);
      }
      names.add(name);
    }
  }
  return {
    'source': 'qq',
    'id': field('songmid songid'),
    'name': field('songname songorig name'),
    'artist': names.join(' / '),
    'artistIds': ids,
    'album': field('albumname albumdesc'),
    'albumId': mid,
    'coverUrl': cover,
    'durationMs': (_number(r['interval']) ?? 0) * 1000
  };
}
