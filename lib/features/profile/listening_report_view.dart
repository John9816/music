import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/api/music_social_api.dart';
import '../../core/api/user_api.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/models/song.dart';
import '../../widgets/mobile_page_toolbar.dart';
import '../../widgets/async_cover.dart';
import '../../core/api/api_client.dart';
import '../settings/listening_ranking_view.dart';

import '../../core/player/player_controller.dart';
import '../home/desktop_navigation.dart';

part 'desktop_listening_report.dart';

class ListeningReport {
  ListeningReport(List<Map<String, dynamic>> rows, this.time) {
    final tracks = <(String, String), Song>{};
    for (final row in rows) {
      final song = Song.fromUserLibraryItem(row);
      if (song.id.isEmpty) continue;
      final key = (song.source, song.id);
      final old = tracks[key]?.playedAt;
      if (old == null || song.playedAt?.isAfter(old) == true) {
        tracks[key] = song;
      }
    }
    final counts = <String, int>{};
    for (final song in tracks.values) {
      final hour = song.playedAt?.toLocal().hour;
      if (hour != null) hours[hour]++;
      for (final name in song.artists.map((a) => a.name).toSet()) {
        if (name != '未知歌手') {
          counts.update(name, (v) => v + 1, ifAbsent: () => 1);
        }
      }
    }
    total = tracks.length;
    history = tracks;
    final today = DateUtils.dateOnly(DateTime.now());
    activeDays = tracks.values
        .map((s) => s.playedAt?.toLocal())
        .whereType<DateTime>()
        .map(DateUtils.dateOnly)
        .where((d) =>
            !d.isBefore(DateTime(today.year, today.month, today.day - 29)) &&
            !d.isAfter(today))
        .toSet()
        .length;
    artists = counts.entries.toList()
      ..sort((a, b) => a.value == b.value
          ? a.key.compareTo(b.key)
          : b.value.compareTo(a.value));
  }
  final MyListenTime time;
  late final Map<(String, String), Song> history;
  late int activeDays;
  int? artistCount, trackCount;
  List<Map<String, dynamic>> topTracks = [];
  bool detailed = false;
  void applyActivity(Map<String, dynamic> raw) {
    final values = List<int>.from(raw['hourly'] as List);
    if (values.length != 24 ||
        values.any((v) => v < 0) ||
        (raw['playCount'] as int) <= 0) {
      return;
    }
    final ranked = (raw['topArtists'] as List)
        .map((a) => MapEntry(a['name'] as String, a['count'] as int))
        .toList();
    final songs = List<Map<String, dynamic>>.from(raw['topTracks'] as List);
    final n = raw['playCount'] as int,
        days = raw['activeDays'] as int,
        singers = raw['artistCount'] as int,
        distinct = raw['trackCount'] as int;
    hours.setAll(0, values);
    total = n;
    activeDays = days;
    artistCount = singers;
    trackCount = distinct;
    artists = ranked;
    topTracks = songs;
    detailed = true;
  }

  final hours = List<int>.filled(24, 0);
  late int total;
  late List<MapEntry<String, int>> artists;
}

class ListeningReportView extends StatefulWidget {
  const ListeningReportView(
      {super.key,
      required this.initial,
      required this.owner,
      required this.session,
      this.embedded = false});
  final bool embedded;
  final Future<ListeningReport> initial;
  final AuthController owner;
  final int session;
  @override
  State<ListeningReportView> createState() => _ListeningReportViewState();
}

class _ListeningReportViewState extends State<ListeningReportView> {
  late Future<ListeningReport> data = enrich(widget.initial);
  Future<ListeningReport> enrich(Future<ListeningReport> base) async {
    final report = await base;
    if (!mounted || !current(widget.owner)) return report;
    final token = widget.owner.token;
    if (token == null) return report;
    try {
      final activity = await ApiClient.instance
          .getJson('api/user/music/listening/report',
              headers: {'Authorization': 'Bearer $token'},
              retry: false,
              retryUnauthorized: false)
          .timeout(const Duration(seconds: 2));
      if (mounted && current(widget.owner)) report.applyActivity(activity);
    } catch (_) {/* Older servers provide only per-song history. */}
    return report;
  }

  bool current(AuthController auth) =>
      identical(auth, widget.owner) &&
      auth.sessionGeneration == widget.session &&
      auth.isLoggedIn;
  Future<void> reload() async {
    final auth = context.read<AuthController>();
    final token = auth.token;
    if (!current(auth) || token == null) return;
    final next = (
      UserApi().getHistory(token),
      MusicSocialApi().getMyListenTime(token)
    ).wait.then((pair) => ListeningReport(pair.$1, pair.$2));
    setState(() => data = enrich(next));
    await data.then<void>((_) {}, onError: (Object _) {});
  }

  final _scroll = ScrollController();
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = current(context.watch<AuthController>());
    final body = !ok
        ? const Center(child: Text('登录状态已变化，请重新打开报告'))
        : FutureBuilder<ListeningReport>(
            future: data,
            builder: (_, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (!snap.hasData) {
                return Center(
                    child: TextButton(
                        onPressed: reload, child: const Text('报告加载失败，点击重试')));
              }
              if (widget.embedded) {
                return _DesktopReport(report: snap.requireData);
              }
              return RefreshIndicator(
                  onRefresh: reload,
                  child: _content(context, snap.requireData));
            });
    if (widget.embedded) return body;
    return Scaffold(
        body: SizedBox.expand(
            child: Stack(children: [
      Positioned.fill(child: body),
      MobilePageToolbar(
          title: '听歌数据报告',
          scrollController: _scroll,
          leading: IconButton(
              tooltip: '返回',
              icon: const Icon(Icons.chevron_left_rounded, size: 20),
              onPressed: () => Navigator.maybePop(context)))
    ])));
  }

  Widget _content(BuildContext context, ListeningReport r) {
    final c = Theme.of(context).colorScheme;
    final dark = c.brightness == Brightness.dark;
    final accent = dark ? const Color(0xffff375f) : c.primary;
    final muted = dark ? const Color(0xff98989f) : c.onSurfaceVariant;
    final track = dark ? const Color(0xff38383a) : c.surfaceContainerHighest;
    final peak = r.hours.reduce((a, b) => a > b ? a : b);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    Widget panel(Widget child) => DecoratedBox(
        decoration: BoxDecoration(
            color: dark ? const Color(0xff272729) : c.surfaceContainer,
            borderRadius: BorderRadius.circular(16)),
        child: child);
    Widget stat(String value, String unit, String caption) => Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(TextSpan(children: [
                TextSpan(
                    text: value,
                    style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        height: 1.2)),
                TextSpan(
                    text: ' $unit',
                    style: TextStyle(fontSize: 11, color: muted))
              ]))),
          const SizedBox(height: 8),
          Text(caption,
              style: TextStyle(fontSize: 12, height: 1.3, color: muted))
        ]));
    Widget heading(String title, String badge) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 15, 14, 6.3),
        child: Row(children: [
          Expanded(
              child: Text(title,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.onSurface.withValues(alpha: .78)))),
          Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                  color: accent.withValues(alpha: .13),
                  borderRadius: BorderRadius.circular(20)),
              child: Text(badge,
                  style: TextStyle(
                      fontSize: 12,
                      height: 1.25,
                      color: accent,
                      fontWeight: FontWeight.w600)))
        ]));
    Widget stripe(double amount, Color color) => ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: LinearProgressIndicator(
            value: amount.clamp(0, 1),
            minHeight: 4.5,
            color: color,
            backgroundColor: track));
    Widget rank(int i) => SizedBox(
        width: 29,
        child: Text('${i + 1}',
            style: TextStyle(fontSize: 13, color: i < 3 ? accent : muted)));
    Widget artist(int i) {
      final a = r.artists[i];
      return SizedBox(
          height: 48.3 * scale.clamp(1, 3),
          child: Row(children: [
            rank(i),
            Expanded(
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                  Row(children: [
                    Expanded(
                        child: Text(a.key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600))),
                    Text('${a.value} ${r.detailed ? "次" : "首"}',
                        style: TextStyle(color: muted, fontSize: 12))
                  ]),
                  const SizedBox(height: 7),
                  stripe(a.value / r.artists.first.value,
                      accent.withValues(alpha: i == 0 ? 1 : .68))
                ]))
          ]));
    }

    Widget song(int i) {
      final item = r.topTracks[i];
      final cover = r
          .history[(
        item['source']?.toString() ?? '',
        item['songId']?.toString() ?? ''
      )]
          ?.album
          .picUrl;
      return SizedBox(
          height: 54 * scale.clamp(1, 3),
          child: Row(children: [
            rank(i),
            AsyncCover(url: cover, size: 34, radius: 6),
            const SizedBox(width: 10),
            Expanded(
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(item['name']?.toString() ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                  Text(item['artist']?.toString() ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: muted, fontSize: 11))
                ])),
            Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${item['count']} 次'),
                  Text('${((item['seconds'] as num?) ?? 0) ~/ 60} 分钟',
                      style: TextStyle(color: muted, fontSize: 11))
                ])
          ]));
    }

    final secs = r.time.totalSec;
    return ListView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
            18,
            MediaQuery.paddingOf(context).top +
                MobilePageToolbar.heightOf(context) +
                19.7,
            18,
            128),
        children: [
          panel(SizedBox(
              height: 78.6 * scale.clamp(1, 3),
              child: Row(children: [
                stat('${r.total}', '首', '累计听过'),
                VerticalDivider(
                    width: 1, indent: 23, endIndent: 23, color: muted),
                stat('${secs ~/ 3600}', '小时 ${secs ~/ 60 % 60} 分', '累计收听'),
                VerticalDivider(
                    width: 1, indent: 23, endIndent: 23, color: muted),
                stat('${r.activeDays}', '天', '近 30 天活跃')
              ]))),
          heading(
              '24 小时听歌时段分布',
              peak == 0
                  ? '暂无记录'
                  : '高峰 ${r.hours.indexOf(peak).toString().padLeft(2, "0")}:00'),
          panel(Padding(
              padding: const EdgeInsets.fromLTRB(13, 14, 13, 12),
              child: Column(children: [
                SizedBox(
                    height: 101,
                    child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (int i = 0; i < 24; i++)
                            Expanded(
                                child: Tooltip(
                                    message:
                                        '$i 时 · ${r.hours[i]}${r.detailed ? "次" : "首"}',
                                    child: Container(
                                        margin: const EdgeInsets.symmetric(
                                            horizontal: 1.3),
                                        clipBehavior: Clip.antiAlias,
                                        decoration: BoxDecoration(
                                            color: track,
                                            borderRadius:
                                                BorderRadius.circular(6)),
                                        alignment: Alignment.bottomCenter,
                                        child: FractionallySizedBox(
                                            widthFactor: 1,
                                            heightFactor: peak == 0
                                                ? 0
                                                : r.hours[i] / peak,
                                            child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                    color: r.hours[i] == peak
                                                        ? accent
                                                        : accent.withValues(
                                                            alpha: .46),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6)))))))
                        ])),
                const SizedBox(height: 7),
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final label in [
                        '00:00',
                        '06:00',
                        '12:00',
                        '18:00',
                        '23:00'
                      ])
                        Text(label,
                            style: TextStyle(
                                fontSize: 10.5, height: 1.2, color: muted))
                    ])
              ]))),
          heading('最常听的歌手 Top 10', '共 ${r.artistCount ?? r.artists.length} 位'),
          panel(Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(children: [
                if (r.artists.isEmpty) const ListTile(title: Text('暂无歌手记录')),
                for (int i = 0; i < r.artists.length && i < 10; i++) artist(i)
              ]))),
          heading('单曲循环 Top 10', r.detailed ? '共 ${r.trackCount} 首' : '暂无次数'),
          panel(Padding(
              padding: const EdgeInsets.all(14),
              child: Column(children: [
                if (!r.detailed)
                  const Text('现有历史只保留每首歌的最近播放时间，时段与歌手按歌曲统计。暂无重复播放次数。'),
                for (int i = 0; i < r.topTracks.length && i < 10; i++) song(i)
              ]))),
          ListTile(
              title: const Text('听歌时长排行榜'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const ListeningRankingView())))
        ]);
  }
}
