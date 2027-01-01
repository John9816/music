part of 'listening_report_view.dart';

class _DesktopReport extends StatefulWidget {
  const _DesktopReport({required this.report});
  final ListeningReport report;
  @override
  State<_DesktopReport> createState() => _DesktopReportState();
}

typedef _RankedTrack = ({Song song, int? count, int? seconds});

class _DesktopReportState extends State<_DesktopReport> {
  bool _songs = false;
  late final _tracks = _rankTracks();
  late final _byArtist = _groupTracks();

  List<_RankedTrack> _rankTracks() {
    final data = widget.report;
    final tracks = <_RankedTrack>[];
    if (data.detailed) {
      for (final row in data.topTracks) {
        final key =
            (row['source']?.toString() ?? '', row['songId']?.toString() ?? '');
        final song = data.history[key] ?? Song.fromUserLibraryItem(row);
        tracks.add((
          song: song,
          count: (row['count'] as num?)?.toInt(),
          seconds: (row['seconds'] as num?)?.toInt()
        ));
      }
    } else {
      for (final song in data.history.values) {
        tracks.add((song: song, count: song.playCount, seconds: null));
      }
      tracks.sort((a, b) => (b.count ?? 0).compareTo(a.count ?? 0));
    }
    return tracks;
  }

  Map<String, List<Song>> _groupTracks() {
    final result = <String, List<Song>>{};
    final seen = <(String, String)>{};
    for (final song in [
      ..._tracks.map((t) => t.song),
      ...widget.report.history.values
    ]) {
      if (!seen.add((song.source, song.id)) || song.id.isEmpty) continue;
      for (final name in song.artists.map((a) => a.name).toSet()) {
        (result[name] ??= []).add(song);
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final secs = report.time.totalSec;
    final count = _songs ? _tracks.length : report.artists.length;
    Widget tab(String label, bool songs) {
      final selected = songs == _songs;
      return Semantics(
          selected: selected,
          button: true,
          child: InkWell(
              onTap: () => setState(() => _songs = songs),
              child: Container(
                  padding: const EdgeInsets.only(bottom: 7),
                  decoration: BoxDecoration(
                      border: Border(
                          bottom: BorderSide(
                              width: 2.5,
                              color: selected
                                  ? desktopAccent
                                  : Colors.transparent))),
                  child: Text(label,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: selected ? null : muted)))));
    }

    Widget header() =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(TextSpan(
                  style: const TextStyle(
                      fontSize: 56,
                      height: 1.16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.6),
                  children: [
                    TextSpan(text: '${secs ~/ 3600}'),
                    const TextSpan(
                        text: ' 小时  ',
                        style: TextStyle(fontSize: 21, letterSpacing: 0)),
                    TextSpan(text: '${secs ~/ 60 % 60}'),
                    const TextSpan(
                        text: ' 分',
                        style: TextStyle(fontSize: 21, letterSpacing: 0))
                  ]))),
          const SizedBox(height: 7),
          DefaultTextStyle.merge(
              style: TextStyle(color: muted, fontSize: 13, height: 1.4),
              child: Wrap(spacing: 18, runSpacing: 4, children: [
                Text('累计听过 ${report.history.length} 首歌'),
                if (report.detailed) Text('近期播放 ${report.total} 次'),
                Text('近30天活跃 ${report.activeDays} 天')
              ])),
          const SizedBox(height: 30),
          _HoursChart(report: report),
          const SizedBox(height: 33),
          SizedBox(
              width: double.infinity,
              child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 6,
                  children: [
                    Wrap(
                        spacing: 22,
                        children: [tab('常听歌手', false), tab('常听单曲', true)]),
                    Text(
                        _songs
                            ? '共 ${report.trackCount ?? _tracks.length} 首'
                            : '共 ${report.artistCount ?? report.artists.length} 位',
                        style: TextStyle(fontSize: 13, color: muted))
                  ])),
          if (!report.detailed)
            Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text('时段与活跃天数按每首歌最近一次播放统计。',
                    style: TextStyle(fontSize: 12, color: muted))),
          const SizedBox(height: 10),
          if (count == 0)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 30),
                child: Center(child: Text('暂无听歌记录')))
        ]);
    return ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: count + 1,
        itemBuilder: (_, index) {
          if (index == 0) return header();
          final i = index - 1;
          if (!_songs) {
            final entry = report.artists[i];
            final tracks = _byArtist[entry.key] ?? const <Song>[];
            return _record(index, entry.key, tracks.firstOrNull?.name ?? '',
                '${entry.value} ${report.detailed ? "次" : "首"}', '', tracks);
          }
          final item = _tracks[i];
          return _record(
              index,
              item.song.name,
              item.song.artistNames,
              item.count == null ? '' : '${item.count} 次',
              item.seconds == null
                  ? ''
                  : '${item.seconds! ~/ 60} 分 ${item.seconds! % 60} 秒',
              item.song.id.isEmpty ? [] : [item.song]);
        });
  }

  Widget _record(int index, String name, String subtitle, String value,
      String time, List<Song> tracks) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final player = context.read<PlayerController?>();
    final playable = player != null && tracks.isNotEmpty;
    final side = _songs ? 48.0 : 54.0;
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(children: [
          SizedBox(
              width: 34,
              child: Text('$index',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: index < 4 ? desktopAccent : muted))),
          Semantics(
              label: playable ? '播放 $name' : null,
              button: playable,
              child: InkWell(
                  onTap: playable ? () => player.playQueue(tracks) : null,
                  child: Stack(children: [
                    AsyncCover(
                        url: tracks.firstOrNull?.album.picUrl,
                        size: side,
                        radius: _songs ? 8 : 27),
                    if (playable)
                      const Positioned(
                          bottom: 0,
                          right: 0,
                          child: CircleAvatar(
                              backgroundColor: Colors.white,
                              radius: 10,
                              child: Icon(Icons.play_arrow_rounded,
                                  color: desktopAccent, size: 15)))
                  ]))),
          const SizedBox(width: 14),
          Expanded(
              flex: 2,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600)),
                    if (subtitle.isNotEmpty)
                      Text(subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: muted, fontSize: 13))
                  ])),
          const SizedBox(width: 6),
          Flexible(
              child: Align(
                  alignment: Alignment.centerRight,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(value,
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w600)),
                        if (time.isNotEmpty)
                          Text(time,
                              style: TextStyle(fontSize: 12, color: muted))
                      ])))
        ]));
  }
}

class _HoursChart extends StatefulWidget {
  const _HoursChart({required this.report});
  final ListeningReport report;
  @override
  State<_HoursChart> createState() => _HoursChartState();
}

class _HoursChartState extends State<_HoursChart> {
  late final peak = widget.report.hours.reduce(math.max);
  late int hour = widget.report.hours.indexOf(peak);
  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final values = widget.report.hours;
    final label = peak == 0
        ? '暂无记录'
        : '${hour.toString().padLeft(2, "0")}:00  ·  ${values[hour]} ${widget.report.detailed ? "次" : "首"}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('听歌时段',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            Text(label,
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: desktopAccent))
          ]),
      const SizedBox(height: 17),
      LayoutBuilder(builder: (_, box) {
        void select(Offset point) {
          final next =
              ((point.dx - 6) * 23 / (box.maxWidth - 12)).round().clamp(0, 23);
          if (hour != next) setState(() => hour = next);
        }

        return MouseRegion(
            cursor: SystemMouseCursors.precise,
            onHover: (e) => select(e.localPosition),
            child: GestureDetector(
                key: const ValueKey('report-hours'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (e) => select(e.localPosition),
                onHorizontalDragUpdate: (e) => select(e.localPosition),
                child: CustomPaint(
                    size: Size(box.maxWidth, 117),
                    painter: _HourPlot(
                        values: values,
                        peak: peak,
                        hour: hour,
                        muted: muted))));
      }),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        for (final h in const ['00', '06', '12', '18', '23'])
          Text(h, style: TextStyle(color: muted, fontSize: 11))
      ])
    ]);
  }
}

class _HourPlot extends CustomPainter {
  const _HourPlot(
      {required this.values,
      required this.peak,
      required this.hour,
      required this.muted});
  final List<int> values;
  final int peak, hour;
  final Color muted;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width - 12, h = size.height - 10;
    final brush = Paint()
      ..strokeWidth = .65
      ..color = muted.withValues(alpha: .18);
    canvas.translate(6, 5);
    for (final i in const [0, 6, 12, 18, 23]) {
      final x = w * i / 23;
      for (double y = 0; y < h; y += 6) {
        canvas.drawLine(Offset(x, y), Offset(x, y + 3), brush);
      }
    }
    for (int i = 0; i <= 4; i++) {
      canvas.drawLine(Offset(0, h * i / 4), Offset(w, h * i / 4), brush);
    }
    if (peak == 0) return;
    final path = Path();
    Offset point(int i) => Offset(w * i / 23, h * (1 - values[i] / peak));
    path.moveTo(0, point(0).dy);
    for (int i = 1; i < 24; i++) {
      final a = point(i - 1), b = point(i);
      final x = (a.dx + b.dx) / 2;
      path.cubicTo(x, a.dy, x, b.dy, b.dx, b.dy);
    }
    final area = Path.from(path)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    brush.shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x35ef4359), Color(0x00ef4359)])
        .createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(area, brush);
    brush
      ..shader = null
      ..color = desktopAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;
    canvas.drawPath(path, brush);
    final p = point(hour);
    canvas.drawLine(p, Offset(p.dx, h), brush..strokeWidth = 1);
    canvas.drawCircle(p, 5, brush..style = PaintingStyle.fill);
    canvas.drawCircle(p, 2.5, brush..color = Colors.white);
  }

  @override
  bool shouldRepaint(_HourPlot old) =>
      old.values != values || old.hour != hour || old.muted != muted;
}
