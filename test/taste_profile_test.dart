import 'package:duck_music/core/services/taste_profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 23);
  int daysAgo(int days) =>
      now.subtract(Duration(days: days)).millisecondsSinceEpoch;

  group('TasteProfileBuilder', () {
    test('播放权重最高、收藏次之、歌单再次', () {
      final profile = const TasteProfileBuilder().build([
        TasteSignal(
            artistNames: const ['歌手甲'],
            kind: TasteSignalKind.history,
            playedAtMs: daysAgo(0)),
        const TasteSignal(artistNames: ['歌手乙'], kind: TasteSignalKind.favorite),
        const TasteSignal(artistNames: ['歌手丙'], kind: TasteSignalKind.playlist),
      ], now: now);
      expect(profile.map((a) => a.name), ['歌手甲', '歌手乙', '歌手丙']);
      expect(profile[0].score, greaterThan(profile[1].score));
      expect(profile[1].score, greaterThan(profile[2].score));
    });

    test('历史带时间衰减：久远播放分更低', () {
      final profile = const TasteProfileBuilder().build([
        TasteSignal(
            artistNames: const ['最近歌手'],
            kind: TasteSignalKind.history,
            playedAtMs: daysAgo(1)),
        TasteSignal(
            artistNames: const ['久远歌手'],
            kind: TasteSignalKind.history,
            playedAtMs: daysAgo(360)),
      ], now: now);
      expect(profile.first.name, '最近歌手');
      expect(profile.first.score, greaterThan(profile.last.score * 4));
    });

    test('播放次数加成，合唱其他歌手降权，未知歌手忽略', () {
      final profile = const TasteProfileBuilder().build([
        TasteSignal(
            artistNames: const ['主唱', '合唱'],
            kind: TasteSignalKind.history,
            playedAtMs: daysAgo(0),
            playCount: 10),
        const TasteSignal(
            artistNames: ['未知歌手'], kind: TasteSignalKind.favorite),
      ], now: now);
      expect(profile.map((a) => a.name), ['主唱', '合唱']);
      expect(profile.first.playCount, 10);
      expect(profile.first.score, greaterThan(3.0));
      expect(profile.last.score, lessThan(profile.first.score));
    });

    test('空信号返回空画像', () {
      expect(const TasteProfileBuilder().build([], now: now), isEmpty);
    });

    test('同名歌手大小写/空格归一合并', () {
      final profile = const TasteProfileBuilder().build([
        const TasteSignal(
            artistNames: ['Jay Chou'], kind: TasteSignalKind.favorite),
        const TasteSignal(
            artistNames: ['jay  chou'], kind: TasteSignalKind.favorite),
      ], now: now);
      expect(profile, hasLength(1));
      expect(profile.single.favoriteCount, 2);
    });
  });

  group('PersonalizedArtistReleaseRanker', () {
    ArtistRelease release(
            String id, String artist, double affinity, int? publishDaysAgo) =>
        ArtistRelease(
          albumId: id,
          albumName: '专辑$id',
          artistName: artist,
          affinity: affinity,
          publishTimeMs:
              publishDaysAgo == null ? null : daysAgo(publishDaysAgo),
        );

    test('亲和度 × 新鲜度排序：高亲和新作靠前', () {
      final ranked = const PersonalizedArtistReleaseRanker().rank([
        release('1', '低亲和', 1, 1),
        release('2', '高亲和', 10, 30),
        release('3', '高亲和', 10, 400),
      ], now: now);
      expect(ranked.first.albumId, '2');
      expect(ranked.last.albumId, '3');
    });

    test('过滤超过两年的老专辑', () {
      final ranked = const PersonalizedArtistReleaseRanker().rank([
        release('old', '歌手', 10, 800),
        release('new', '歌手', 10, 10),
      ], now: now);
      expect(ranked.map((r) => r.albumId), ['new']);
    });

    test('每位歌手最多两张且专辑去重', () {
      final ranked = const PersonalizedArtistReleaseRanker().rank([
        release('1', '歌手', 10, 1),
        release('2', '歌手', 10, 2),
        release('3', '歌手', 10, 3),
        release('1', '歌手', 10, 1),
      ], now: now);
      expect(ranked, hasLength(2));
    });

    test('空候选与无发行时间不报错', () {
      expect(
          const PersonalizedArtistReleaseRanker().rank([], now: now), isEmpty);
      final ranked = const PersonalizedArtistReleaseRanker()
          .rank([release('x', '歌手', 5, null)], now: now);
      expect(ranked, hasLength(1));
    });
  });

  test('新作缓存兼容旧数据并保留艺人图片、发行类型和曲目数', () {
    const release = ArtistRelease(
        albumId: '9',
        albumName: '专辑',
        artistName: '歌手',
        affinity: 1,
        artistCoverUrl: 'portrait',
        releaseType: '单曲',
        trackCount: 2);
    final stored = release.toJson();
    expect(ArtistRelease.fromJson(stored).toJson(), stored);
    stored.remove('artistCoverUrl');
    stored.remove('releaseType');
    stored.remove('trackCount');
    final old = ArtistRelease.fromJson(stored);
    expect(old.artistCoverUrl, isNull);
    expect(old.releaseType, isNull);
    expect(old.trackCount, isNull);
  });

  test('isolate 入口可直接调用', () {
    final top = buildTasteProfileInIsolate((
      signals: [
        const TasteSignal(artistNames: ['歌手'], kind: TasteSignalKind.favorite)
      ],
      topN: 10,
      nowMs: now.millisecondsSinceEpoch,
    ));
    expect(top.single.name, '歌手');
    final ranked = rankArtistReleasesInIsolate((
      releases: [
        ArtistRelease(
            albumId: '1',
            albumName: '新专辑',
            artistName: '歌手',
            affinity: 2,
            publishTimeMs: daysAgo(1)),
      ],
      nowMs: now.millisecondsSinceEpoch,
    ));
    expect(ranked.single.albumId, '1');
  });
}
