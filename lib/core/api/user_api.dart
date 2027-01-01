import 'package:shared_preferences/shared_preferences.dart';

import '../settings/settings_controller.dart';
import '../models/song.dart';
import '../services/user_playlist_library.dart';
import 'api_client.dart';

class UserApi {
  UserApi({ApiClient? client}) : _client = client ?? ApiClient.instance;

  final ApiClient _client;

  Future<List<Map<String, dynamic>>> getFavorites(String token) async {
    return _getAllPages('api/user/music/favorites', token);
  }

  Future<void> addFavorite(Song song, String token) async {
    await _client.postJson('api/user/music/favorites',
        body: _songBody(song), headers: {'Authorization': 'Bearer $token'});
    UserPlaylistLibrary.instance.markChanged();
  }

  Future<void> removeFavorite(
      String songId, String source, String token) async {
    await _client.deleteJson(
      'api/user/music/favorites',
      params: {'source': source, 'songId': songId},
      headers: {'Authorization': 'Bearer $token'},
    );
    UserPlaylistLibrary.instance.markChanged();
  }

  Future<Map<String, dynamic>> getPlaylistFavoriteStatus(
    String source,
    String playlistId,
    String token,
  ) async {
    return _client.getJson(
      'api/user/music/playlist-favorites/status',
      params: {'source': source, 'playlistId': playlistId},
      headers: {'Authorization': 'Bearer $token'},
    );
  }

  Future<Map<String, dynamic>> addPlaylistFavorite(
    String source,
    String playlistId,
    String token,
  ) async {
    final playlist = await _client.postJson(
      'api/user/music/playlist-favorites',
      body: {'source': source, 'playlistId': playlistId},
      headers: {'Authorization': 'Bearer $token'},
    );
    UserPlaylistLibrary.instance.markChanged();
    return playlist;
  }

  Future<void> removePlaylistFavorite(
    String source,
    String playlistId,
    String token,
  ) async {
    await _client.deleteJson(
      'api/user/music/playlist-favorites',
      params: {'source': source, 'playlistId': playlistId},
      headers: {'Authorization': 'Bearer $token'},
    );
    UserPlaylistLibrary.instance.markChanged();
  }

  Future<void> deleteHistory(String recordId, String token) async {
    await _client.deleteJson(
      'api/user/music/history/${Uri.encodeComponent(recordId)}',
      headers: {'Authorization': 'Bearer $token'},
    );
  }

  Future<List<Map<String, dynamic>>> getHistory(String token) async {
    return _getAllPages('api/user/music/history', token);
  }

  Future<Map<String, dynamic>?> getLatestHistory(String token) async {
    final data = await _client.getJson(
      'api/user/music/history',
      params: const {'page': '0', 'size': '1'},
      headers: {'Authorization': 'Bearer $token'},
    );
    final items = _items(data);
    return items.isEmpty ? null : items.first;
  }

  Future<void> addHistory(Song song, String token) async {
    await _client.postJson('api/user/music/history',
        body: _songBody(song), headers: {'Authorization': 'Bearer $token'});
  }

  Future<List<Map<String, dynamic>>> getUserPlaylists(String token) async {
    return _getAllPages('api/user/music/playlists', token);
  }

  /// The backend stores local/ imported playlists and remote favorites in the
  /// same collection. Remote favorites have no source URL; local and imported
  /// playlists do. Keep the split here so every screen uses the same meaning.
  Future<List<Map<String, dynamic>>> getOwnedPlaylists(String token) async {
    final items = await getUserPlaylists(token);
    return items.where(isOwnedPlaylist).toList();
  }

  Future<List<Map<String, dynamic>>> getFavoritePlaylists(String token) async {
    final items = await getUserPlaylists(token);
    return items.where(isFavoritePlaylist).toList();
  }

  static bool isOwnedPlaylist(Map<String, dynamic> item) {
    final source = item['source']?.toString().trim().toLowerCase();
    final sourceUrl = item['sourceUrl']?.toString().trim();
    return source == null ||
        source.isEmpty ||
        source == 'local' ||
        (sourceUrl != null && sourceUrl.isNotEmpty);
  }

  static bool isFavoritePlaylist(Map<String, dynamic> item) {
    final source = item['source']?.toString().trim().toLowerCase();
    final sourceUrl = item['sourceUrl']?.toString().trim();
    return source != null &&
        source.isNotEmpty &&
        source != 'local' &&
        (sourceUrl == null || sourceUrl.isEmpty);
  }

  Future<Map<String, dynamic>> createPlaylist(
      String name, String? description, String token) async {
    final data = await _client.postJson('api/user/music/playlists', body: {
      'name': name,
      if (description != null) 'description': description
    }, headers: {
      'Authorization': 'Bearer $token'
    });
    UserPlaylistLibrary.instance.markChanged();
    return data;
  }

  /// 从音乐平台歌单链接导入到当前用户的歌单库。
  Future<Map<String, dynamic>> importPlaylist(String url, String token) async {
    final playlist =
        await _client.postJson('api/user/music/playlists/import', body: {
      'url': url,
    }, headers: {
      'Authorization': 'Bearer $token'
    });
    UserPlaylistLibrary.instance.markChanged();
    return playlist;
  }

  Future<Map<String, dynamic>> syncPlaylist(
    String playlistId,
    String token,
  ) async {
    final playlist = await _client.postJson(
      'api/user/music/playlists/${Uri.encodeComponent(playlistId)}/sync',
      body: null,
      headers: {'Authorization': 'Bearer $token'},
    );
    UserPlaylistLibrary.instance.markChanged();
    return playlist;
  }

  Future<void> deleteUserPlaylist(String playlistId, String token) async {
    await _client.deleteJson(
      'api/user/music/playlists/${Uri.encodeComponent(playlistId)}',
      headers: {'Authorization': 'Bearer $token'},
    );
    UserPlaylistLibrary.instance.markChanged();
  }

  Future<void> deleteUserPlaylistSong(
    String playlistId,
    String itemId,
    String token,
  ) async {
    final playlist = Uri.encodeComponent(playlistId);
    final item = Uri.encodeComponent(itemId);
    await _client.deleteJson(
      'api/user/music/playlists/$playlist/items/$item',
      headers: {'Authorization': 'Bearer $token'},
    );
    UserPlaylistLibrary.instance.markChanged();
  }

  Future<void> addSongToPlaylist(
    String playlistId,
    Song song,
    String token,
  ) async {
    await addSongsToPlaylist(playlistId, [song], token, isCurrent: () => true);
  }

  /// The server accepts one track per request. Refresh the library once, even
  /// if the user switches accounts or a request fails partway through.
  Future<void> addSongsToPlaylist(
    String playlistId,
    List<Song> songs,
    String token, {
    required bool Function() isCurrent,
    void Function(int count)? onProgress,
  }) async {
    final id = Uri.encodeComponent(playlistId);
    var saved = 0;
    final order = await _PlaylistOrder.read(id);
    final newIds = <String>[];
    // The server returns the existing row for a duplicate. Snapshot its IDs
    // only for top insertion so a repeated add never moves an old track.
    Set<String>? before;
    if (order?.insertAtTop == true && isCurrent()) {
      try {
        before = (await getUserPlaylistSongs(playlistId, token))
            .map((row) => row['id'].toString())
            .toSet();
      } on Exception {/* A failed lookup still allows normal appends. */}
    }
    try {
      for (final song in songs) {
        if (!isCurrent()) return;
        final item = await _client.postJson(
          'api/user/music/playlists/$id/items',
          body: _songBody(song),
          headers: {'Authorization': 'Bearer $token'},
        );
        final itemId = item['id']?.toString();
        if (before != null && itemId != null && before.add(itemId)) {
          newIds.add(itemId);
        }
        saved++;
        onProgress?.call(saved);
      }
    } finally {
      if (newIds.isNotEmpty) await order?.prepend(newIds);
      if (saved > 0) UserPlaylistLibrary.instance.markChanged();
    }
  }

  /// 获取用户歌单中的歌曲。
  /// 后端响应为 data.items.items，兼容直接返回 data.items 的旧格式。
  Future<List<Map<String, dynamic>>> getUserPlaylistSongs(
      String playlistId, String token) async {
    const pageSize = 100;
    const maxPages = 50;
    final result = <Map<String, dynamic>>[];
    final order = await _PlaylistOrder.read(Uri.encodeComponent(playlistId));
    final path = 'api/user/music/playlists/'
        '${Uri.encodeComponent(playlistId)}';

    for (var pageNumber = 0; pageNumber < maxPages; pageNumber++) {
      final data = await _client.getJson(
        path,
        params: {'page': '$pageNumber', 'size': '$pageSize'},
        headers: {'Authorization': 'Bearer $token'},
      );
      final page = data['items'];
      final pageData = page is Map
          ? Map<String, dynamic>.from(page)
          : <String, dynamic>{'items': page};
      final items = _items(pageData);
      result.addAll(items);
      final total = (pageData['total'] as num?)?.toInt();
      if (items.isEmpty || items.length < pageSize) break;
      if (total != null && result.length >= total) break;
    }
    return order?.apply(result) ?? result;
  }

  Map<String, dynamic> _songBody(Song s) => {
        'source': s.source,
        'songId': s.id,
        'name': s.name,
        'artist': s.artistNames,
        'album': s.album.name,
        'coverUrl': s.album.picUrl ?? '',
        'durationSec': s.durationMs > 0 ? (s.durationMs / 1000).round() : null,
      };

  Future<List<Map<String, dynamic>>> _getAllPages(
    String path,
    String token,
  ) async {
    const pageSize = 100;
    const maxPages = 50;
    final result = <Map<String, dynamic>>[];

    for (var page = 0; page < maxPages; page++) {
      final data = await _client.getJson(
        path,
        params: {'page': '$page', 'size': '$pageSize'},
        headers: {'Authorization': 'Bearer $token'},
      );
      final items = _items(data);
      result.addAll(items);
      final total = (data['total'] as num?)?.toInt();
      if (items.isEmpty || items.length < pageSize) break;
      if (total != null && result.length >= total) break;
    }
    return result;
  }

  List<Map<String, dynamic>> _items(Map<String, dynamic> data) {
    final raw = data['items'] ?? data['content'] ?? data['list'];
    if (raw is Map) return _items(Map<String, dynamic>.from(raw));
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }
}

// The playlist endpoint can append but cannot reorder. Store only server
// row IDs, scoped to the account. Removed or resynced rows no longer match.
class _PlaylistOrder {
  _PlaylistOrder(this.prefs, this.key);
  final SharedPreferences prefs;
  final String key;
  bool get insertAtTop =>
      prefs.get(SettingsController.addNewSongsAtTopKey) == true;

  static Future<_PlaylistOrder?> read(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final user = prefs.getString('auth_user_id');
      if (user == null || user.isEmpty) return null;
      return _PlaylistOrder(
          prefs, 'playlist.front.${Uri.encodeComponent(user)}.$id');
    } catch (_) {
      return null;
    }
  }

  List<String> get ids {
    final raw = prefs.get(key);
    return raw is List ? raw.whereType<String>().toList() : const [];
  }

  Future<void> prepend(List<String> added) async {
    try {
      await prefs.setStringList(key, {...added, ...ids}.take(5000).toList());
    } on Exception {/* The remote add has already succeeded. */}
  }

  List<Map<String, dynamic>> apply(List<Map<String, dynamic>> rows) {
    final front = ids;
    if (front.isEmpty) return rows;
    final byId = {for (final row in rows) row['id'].toString(): row};
    final pinned = front.toSet();
    return [
      for (final id in pinned)
        if (byId[id] case final row?) row,
      for (final row in rows)
        if (!pinned.contains(row['id'].toString())) row,
    ];
  }
}
