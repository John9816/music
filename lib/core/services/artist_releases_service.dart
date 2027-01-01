import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/music_api.dart';
import '../api/user_api.dart';
import '../models/song.dart';
import 'taste_profile.dart';

/// 「常听艺人的新作」结果。
class ArtistReleasesResult {
  const ArtistReleasesResult({
    required this.releases,
    required this.hasProfile,
    this.fromCache = false,
  });

  final List<ArtistRelease> releases;

  /// 是否有足够口味信号（false = 新用户/无历史，显示引导空状态）。
  final bool hasProfile;
  final bool fromCache;
}

/// 全本地常听艺人新作服务：拉账号已有信号 → 本机建画像（isolate）
/// → 逐个歌手直连平台接口拉最新发行 → 本机排序（isolate）→ 本地缓存。
/// 后端不参与推荐计算，只复用历史/收藏/歌单的既有读取接口。
class ArtistReleasesService {
  ArtistReleasesService({MusicApi? musicApi, UserApi? userApi})
      : _musicApi = musicApi ?? MusicApi(),
        _userApi = userApi ?? UserApi();

  final MusicApi _musicApi;
  final UserApi _userApi;

  static const cacheTtl = Duration(hours: 6);
  static const topArtists = 10;
  static const _concurrency = 3;
  static const _maxPlaylists = 6;

  String _cacheKey(String accountKey) => 'taste_releases_v1_$accountKey';

  Future<ArtistReleasesResult> load({
    required String token,
    required String accountKey,
    bool forceRefresh = false,
    Future<List<Map<String, dynamic>>> Function()? historyLoader,
  }) async {
    if (!forceRefresh) {
      final cached = await _readCache(accountKey);
      if (cached != null) return cached;
    }
    final signals = await _collectSignals(token, historyLoader: historyLoader);
    if (signals.isEmpty) {
      const result = ArtistReleasesResult(releases: [], hasProfile: false);
      await _writeCache(accountKey, result);
      return result;
    }
    final now = DateTime.now();
    final top = await compute(
      buildTasteProfileInIsolate,
      (signals: signals, topN: topArtists, nowMs: now.millisecondsSinceEpoch),
    );
    if (top.isEmpty) {
      const result = ArtistReleasesResult(releases: [], hasProfile: false);
      await _writeCache(accountKey, result);
      return result;
    }
    final candidates = await _fetchReleases(top);
    final ranked = await compute(
      rankArtistReleasesInIsolate,
      (releases: candidates, nowMs: now.millisecondsSinceEpoch),
    );
    final result = ArtistReleasesResult(releases: ranked, hasProfile: true);
    await _writeCache(accountKey, result);
    return result;
  }

  /// 收集口味信号。单个来源失败不影响其他来源；
  /// 全部失败且无信号时抛错，让 UI 显示重试而不是误报新用户。
  Future<List<TasteSignal>> _collectSignals(String token,
      {Future<List<Map<String, dynamic>>> Function()? historyLoader}) async {
    final signals = <TasteSignal>[];
    var failures = 0;
    var sources = 0;

    Future<void> collect(Future<List<Map<String, dynamic>>> Function() fetch,
        TasteSignalKind kind, int cap) async {
      sources++;
      try {
        final items = await fetch();
        for (final item in items.take(cap)) {
          final song = Song.fromUserLibraryItem(item);
          if (song.artists.isEmpty) continue;
          signals.add(TasteSignal(
            artistNames: song.artists.map((a) => a.name).toList(),
            kind: kind,
            playedAtMs: song.playedAt?.millisecondsSinceEpoch,
            playCount: song.playCount,
          ));
        }
      } catch (_) {
        failures++;
      }
    }

    await Future.wait([
      collect(historyLoader ?? () => _userApi.getHistory(token),
          TasteSignalKind.history, 500),
      collect(
          () => _userApi.getFavorites(token), TasteSignalKind.favorite, 300),
      _collectPlaylistSignals(token, signals).then((ok) {
        sources++;
        if (!ok) failures++;
      }),
    ]);
    if (signals.isEmpty && failures >= sources) {
      throw StateError('口味信号加载失败');
    }
    return signals;
  }

  Future<bool> _collectPlaylistSignals(
      String token, List<TasteSignal> signals) async {
    try {
      final playlists = await _userApi.getUserPlaylists(token);
      final ids = <String>[];
      for (final playlist in playlists) {
        final id = playlist['id']?.toString() ?? '';
        if (id.isNotEmpty) ids.add(id);
        if (ids.length >= _maxPlaylists) break;
      }
      await _runLimited(ids, (id) async {
        try {
          final songs = await _userApi.getUserPlaylistSongs(id, token);
          for (final item in songs.take(100)) {
            final song = Song.fromUserLibraryItem(item);
            if (song.artists.isEmpty) continue;
            signals.add(TasteSignal(
              artistNames: song.artists.map((a) => a.name).toList(),
              kind: TasteSignalKind.playlist,
            ));
          }
        } catch (_) {
          // 单个歌单失败跳过。
        }
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 逐个歌手拉最新发行，并发限流，单个失败不影响其他。
  Future<List<ArtistRelease>> _fetchReleases(List<ArtistScore> top) async {
    final releases = <ArtistRelease>[];
    await _runLimited(top, (artist) async {
      try {
        final albums = await _musicApi.getArtistLatestAlbums(artist.name);
        for (final entry in albums) {
          releases.add(ArtistRelease(
            albumId: entry.album.detailId,
            albumName: entry.album.name,
            artistName: artist.name,
            affinity: artist.score,
            coverUrl: entry.album.picUrl,
            artistCoverUrl: entry.artistCoverUrl,
            releaseType: entry.releaseType,
            trackCount: entry.trackCount,
            publishTimeMs: entry.publishTimeMs,
          ));
        }
      } catch (_) {
        // 单个歌手失败跳过。
      }
    });
    return releases;
  }

  Future<void> _runLimited<T>(
      List<T> items, Future<void> Function(T item) task) async {
    var index = 0;
    Future<void> worker() async {
      while (index < items.length) {
        final item = items[index++];
        await task(item);
      }
    }

    await Future.wait([
      for (var i = 0; i < _concurrency && i < items.length; i++) worker(),
    ]);
  }

  Future<ArtistReleasesResult?> _readCache(String accountKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey(accountKey));
      if (raw == null) return null;
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return null;
      final savedAt = (json['savedAt'] as num?)?.toInt() ?? 0;
      final age = DateTime.now().millisecondsSinceEpoch - savedAt;
      if (age < 0 || age > cacheTtl.inMilliseconds) return null;
      final rows = json['releases'];
      return ArtistReleasesResult(
        releases: rows is List
            ? rows
                .whereType<Map>()
                .map(
                    (r) => ArtistRelease.fromJson(Map<String, dynamic>.from(r)))
                .toList()
            : const [],
        hasProfile: json['hasProfile'] == true,
        fromCache: true,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(
      String accountKey, ArtistReleasesResult result) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cacheKey(accountKey),
        jsonEncode({
          'savedAt': DateTime.now().millisecondsSinceEpoch,
          'hasProfile': result.hasProfile,
          'releases': result.releases.map((r) => r.toJson()).toList(),
        }),
      );
    } catch (_) {
      // 缓存失败不影响展示。
    }
  }
}
