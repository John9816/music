import 'dart:math' as math;

/// 全本地「常听艺人的新作」口味画像与排序。
///
/// 信号来自账号已有的播放历史 / 收藏 / 歌单歌曲（复用现有接口拉取），
/// 亲和度计算与排序全部在本机完成，后端不参与推荐计算。
/// 本文件只含纯逻辑与可跨 isolate 传递的数据类，可用 compute() 后台运行。

enum TasteSignalKind { history, favorite, playlist }

/// 一条口味信号：一首歌对歌手的贡献。
class TasteSignal {
  const TasteSignal({
    required this.artistNames,
    required this.kind,
    this.playedAtMs,
    this.playCount,
  });

  final List<String> artistNames;
  final TasteSignalKind kind;

  /// 播放时间（毫秒），仅历史信号有；用于时间衰减。
  final int? playedAtMs;

  /// 累计播放次数（后端聚合时才有）。
  final int? playCount;
}

/// 歌手亲和度分。
class ArtistScore {
  const ArtistScore({
    required this.name,
    required this.score,
    required this.playCount,
    required this.favoriteCount,
    required this.playlistCount,
  });

  final String name;
  final double score;
  final int playCount;
  final int favoriteCount;
  final int playlistCount;
}

/// 一张候选新作（专辑/单曲），尚未排序。
class ArtistRelease {
  const ArtistRelease({
    required this.albumId,
    required this.albumName,
    required this.artistName,
    required this.affinity,
    this.coverUrl,
    this.artistCoverUrl,
    this.releaseType,
    this.trackCount,
    this.publishTimeMs,
    this.source = 'netease',
  });

  final String albumId;
  final String albumName;
  final String artistName;

  /// 该歌手的亲和度分（原始分，排序时归一化）。
  final double affinity;
  final String? coverUrl;
  final String? artistCoverUrl;
  final String? releaseType;
  final int? trackCount;

  /// 发行时间（毫秒）；未知时为 null，新鲜度按低权重处理。
  final int? publishTimeMs;
  final String source;

  DateTime? get publishDate => publishTimeMs == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(publishTimeMs!);

  Map<String, Object?> toJson() => {
        'albumId': albumId,
        'albumName': albumName,
        'artistName': artistName,
        'affinity': affinity,
        'coverUrl': coverUrl,
        'artistCoverUrl': artistCoverUrl,
        'releaseType': releaseType,
        'trackCount': trackCount,
        'publishTimeMs': publishTimeMs,
        'source': source,
      };

  factory ArtistRelease.fromJson(Map<String, dynamic> json) => ArtistRelease(
        albumId: json['albumId']?.toString() ?? '',
        albumName: json['albumName']?.toString() ?? '',
        artistName: json['artistName']?.toString() ?? '',
        affinity: (json['affinity'] as num?)?.toDouble() ?? 0,
        coverUrl: json['coverUrl']?.toString(),
        artistCoverUrl: json['artistCoverUrl']?.toString(),
        releaseType: json['releaseType']?.toString(),
        trackCount: (json['trackCount'] as num?)?.toInt(),
        publishTimeMs: (json['publishTimeMs'] as num?)?.toInt(),
        source: json['source']?.toString() ?? 'netease',
      );
}

String normalizeArtistKey(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

const _ignoredArtists = {'未知歌手', 'unknown artist', 'various artists', '群星'};

/// 从信号构建歌手亲和度画像。
///
/// 权重：播放历史最高（3.0，带 90 天半衰期时间衰减，播放次数对数加成），
/// 收藏次之（2.0），歌单收录再次（1.0）。合唱时主唱全额、其他歌手 0.6 倍。
class TasteProfileBuilder {
  const TasteProfileBuilder();

  static const historyWeight = 3.0;
  static const favoriteWeight = 2.0;
  static const playlistWeight = 1.0;
  static const halfLifeDays = 90.0;

  List<ArtistScore> build(List<TasteSignal> signals, {DateTime? now}) {
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final scores = <String, _Acc>{};
    for (final signal in signals) {
      final base = switch (signal.kind) {
        TasteSignalKind.history =>
          historyWeight * _historyFactor(signal, nowMs),
        TasteSignalKind.favorite => favoriteWeight,
        TasteSignalKind.playlist => playlistWeight,
      };
      if (base <= 0) continue;
      final seen = <String>{};
      for (var i = 0; i < signal.artistNames.length; i++) {
        final name = signal.artistNames[i].trim();
        final key = normalizeArtistKey(name);
        if (key.isEmpty || _ignoredArtists.contains(key)) continue;
        if (!seen.add(key)) continue;
        final acc = scores.putIfAbsent(key, () => _Acc(name));
        acc.score += base * (i == 0 ? 1.0 : 0.6);
        switch (signal.kind) {
          case TasteSignalKind.history:
            acc.playCount += math.max(1, signal.playCount ?? 1);
          case TasteSignalKind.favorite:
            acc.favoriteCount++;
          case TasteSignalKind.playlist:
            acc.playlistCount++;
        }
      }
    }
    final result = scores.values
        .map((a) => ArtistScore(
              name: a.name,
              score: a.score,
              playCount: a.playCount,
              favoriteCount: a.favoriteCount,
              playlistCount: a.playlistCount,
            ))
        .toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return result;
  }

  double _historyFactor(TasteSignal signal, int nowMs) {
    var factor = 1.0;
    final playedAt = signal.playedAtMs;
    if (playedAt != null && playedAt > 0) {
      final ageDays =
          math.max(0, nowMs - playedAt) / Duration.millisecondsPerDay;
      factor *= math.pow(0.5, ageDays / halfLifeDays).toDouble();
    }
    final count = signal.playCount ?? 1;
    if (count > 1) factor *= 1 + math.log(count) / math.log(10);
    return factor;
  }
}

class _Acc {
  _Acc(this.name);
  final String name;
  double score = 0;
  int playCount = 0;
  int favoriteCount = 0;
  int playlistCount = 0;
}

/// 按亲和度 × 新鲜度排序新作。
///
/// 新鲜度以 180 天为尺度指数衰减；超过 [maxAgeDays] 的老专辑直接过滤
/// （发行时间未知的保留但新鲜度打折）。每位歌手最多 [perArtist] 张，
/// 同一张专辑去重，总数最多 [limit] 张。
class PersonalizedArtistReleaseRanker {
  const PersonalizedArtistReleaseRanker({
    this.maxAgeDays = 730,
    this.perArtist = 2,
    this.limit = 20,
  });

  final int maxAgeDays;
  final int perArtist;
  final int limit;

  static const freshnessScaleDays = 180.0;

  double freshness(ArtistRelease release, DateTime now) {
    final publish = release.publishTimeMs;
    if (publish == null || publish <= 0) return 0.15;
    final ageDays =
        (now.millisecondsSinceEpoch - publish) / Duration.millisecondsPerDay;
    if (ageDays < 0) return 1.0;
    return math.exp(-ageDays / freshnessScaleDays);
  }

  List<ArtistRelease> rank(List<ArtistRelease> releases, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final maxAffinity =
        releases.fold<double>(0, (max, r) => math.max(max, r.affinity));
    final seenAlbums = <String>{};
    final perArtistCount = <String, int>{};
    final scored = <({ArtistRelease release, double score})>[];
    for (final release in releases) {
      if (release.albumId.isEmpty || release.albumName.trim().isEmpty) {
        continue;
      }
      final publish = release.publishTimeMs;
      if (publish != null && publish > 0) {
        final ageDays =
            (at.millisecondsSinceEpoch - publish) / Duration.millisecondsPerDay;
        if (ageDays > maxAgeDays) continue;
      }
      if (!seenAlbums.add('${release.source}:${release.albumId}')) continue;
      final affinityNorm =
          maxAffinity > 0 ? release.affinity / maxAffinity : 0.0;
      // 亲和度与新鲜度都重要：几何平均避免任一为零时全盘归零，
      // 再叠加少量新鲜度保底，让刚发行的作品能露头。
      final fresh = freshness(release, at);
      final score =
          math.sqrt(math.max(affinityNorm, 0.01) * fresh) + fresh * 0.1;
      scored.add((release: release, score: score));
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return (b.release.publishTimeMs ?? 0)
          .compareTo(a.release.publishTimeMs ?? 0);
    });
    final result = <ArtistRelease>[];
    for (final entry in scored) {
      final key = normalizeArtistKey(entry.release.artistName);
      final count = perArtistCount[key] ?? 0;
      if (count >= perArtist) continue;
      perArtistCount[key] = count + 1;
      result.add(entry.release);
      if (result.length >= limit) break;
    }
    return result;
  }
}

/// compute() 入口：后台 isolate 构建画像，返回 Top [topN] 歌手。
List<ArtistScore> buildTasteProfileInIsolate(
    ({List<TasteSignal> signals, int topN, int nowMs}) input) {
  final profile = const TasteProfileBuilder().build(
    input.signals,
    now: DateTime.fromMillisecondsSinceEpoch(input.nowMs),
  );
  return profile.take(input.topN).toList();
}

/// compute() 入口：后台 isolate 排序新作。
List<ArtistRelease> rankArtistReleasesInIsolate(
    ({List<ArtistRelease> releases, int nowMs}) input) {
  return const PersonalizedArtistReleaseRanker().rank(
    input.releases,
    now: DateTime.fromMillisecondsSinceEpoch(input.nowMs),
  );
}
