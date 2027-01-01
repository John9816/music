part of 'playback_settings_view.dart';

class _DesktopPlaybackSettings extends StatelessWidget {
  const _DesktopPlaybackSettings(this.settings);
  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final controls = DesktopSettingsControls(context);
    final options = qualityOptionsForSource(settings.source);
    final quality = settings.qualityForSource(settings.source);
    final detail = options.firstWhere((q) => q.id == quality).detail;
    final arrow = Icon(CupertinoIcons.chevron_right, size: 13, color: muted);
    return ListView(padding: const EdgeInsets.only(bottom: 36), children: [
      controls.section('播放音质', value: quality == 'auto' ? '由音源选择' : detail),
      controls.group([_QualityGrid(options, quality, settings)]),
      const SizedBox(height: 14),
      controls.group([
        controls.toggle('智能衔接', settings.autoMix, settings.setAutoMix),
        _DesktopMixDemo(
            enabled: settings.autoMix, reduceMotion: settings.reduceMotion)
      ]),
      Padding(
          padding: const EdgeInsets.fromLTRB(14, 7, 14, 0),
          child: Text('仅标准和高品质参与，衔接时不使用均衡器。',
              style: controls.caption.copyWith(fontWeight: FontWeight.w400))),
      controls.section('播放'),
      controls.group([
        controls.toggle('跳过无法播放的歌曲', settings.autoSkipUnplayable,
            settings.setAutoSkipUnplayable),
        controls.toggle(
            '播放页常亮', settings.keepPlayerAwake, settings.setKeepPlayerAwake),
      ]),
      controls.section('歌词'),
      controls.group([
        _PreviewLine(
            words: settings.preferWordLyrics,
            reduceMotion: settings.reduceMotion),
        controls.toggle(
            '优先逐字歌词', settings.preferWordLyrics, settings.setPreferWordLyrics,
            subtitle: '在线音乐优先使用 TTML 歌词'),
      ]),
      controls.section('歌单'),
      controls.group([
        controls.toggle('同步歌单更新', settings.syncPlaylistsOnOpen, (value) async {
          if (value &&
              await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                              title: const Text('开启同步歌单更新？'),
                              content: const Text(
                                  '打开导入或收藏的歌单时，将以上游曲目替换当前列表。仅在本地添加或移除的歌曲可能被还原。'),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('取消')),
                                FilledButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('开启同步'))
                              ])) !=
                  true) {
            return;
          }
          if (context.mounted) await settings.setSyncPlaylistsOnOpen(value);
        }, subtitle: '打开歌单时同步上游更新'),
        controls.row(
            '新歌加入位置',
            controls.menu('新歌加入位置', const {true: '歌单顶部', false: '歌单底部'},
                settings.addNewSongsAtTop, settings.setAddNewSongsAtTop)),
      ]),
      controls.section('更多播放选项'),
      controls.group([
        controls.toggle(
            '自动换源', settings.autoSourceFallback, settings.setAutoSourceFallback,
            subtitle: '解析失败时匹配其他音源，纯文本歌词可匹配同一录音的时间轴'),
        controls.row('歌词显示', arrow,
            subtitle: '字体大小、字形样式与实时预览',
            onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const LyricSettingsView()))),
        controls.row('均衡器', arrow, onTap: () => showEqualizer(context)),
      ]),
    ]);
  }
}

class _QualityGrid extends StatelessWidget {
  const _QualityGrid(this.options, this.current, this.settings);
  final List<AudioQualityOption> options;
  final String current;
  final SettingsController settings;
  static const labels = {
    'auto': '自动',
    'standard': '标准',
    'exhigh': '高品质',
    'lossless': '无损',
    'hires': 'Hi-Res'
  };
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final gold = scheme.brightness == Brightness.dark
        ? const Color(0xffffca67)
        : const Color(0xffa86f0a);
    return Padding(
        padding: const EdgeInsets.all(6),
        child: LayoutBuilder(builder: (context, box) {
          final count =
              ((box.maxWidth + 4) / 74).floor().clamp(1, options.length);
          final width = (box.maxWidth - 4 * (count - 1)) / count;
          return Wrap(spacing: 4, runSpacing: 4, children: [
            for (final option in options)
              SizedBox(
                  width: width,
                  child: Semantics(
                      selected: current == option.id,
                      child: OutlinedButton(
                          onPressed: () => settings.setQualityForSource(
                              settings.source, option.id),
                          style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 62),
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              visualDensity: VisualDensity.standard,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9)),
                              foregroundColor: current == option.id
                                  ? gold
                                  : scheme.onSurface,
                              backgroundColor: current == option.id
                                  ? gold.withValues(alpha: .10)
                                  : Colors.transparent,
                              side: BorderSide(
                                  color: current == option.id
                                      ? gold.withValues(alpha: .6)
                                      : Colors.transparent)),
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            if (option.id == 'auto')
                              const Icon(CupertinoIcons.wand_stars, size: 21)
                            else
                              SizedBox(
                                  height: 21,
                                  child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        for (int i = 0; i < 5; i++)
                                          Container(
                                              width: 3,
                                              height: 5 + 3.5 * i,
                                              margin:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 1,
                                                      vertical: 1),
                                              decoration: BoxDecoration(
                                                  borderRadius:
                                                      BorderRadius.circular(2),
                                                  color: (current == option.id
                                                          ? gold
                                                          : scheme.onSurface)
                                                      .withValues(
                                                          alpha: i <=
                                                                  labels.keys
                                                                      .toList()
                                                                      .indexOf(
                                                                          option
                                                                              .id)
                                                              ? 1
                                                              : .17)))
                                      ])),
                            const SizedBox(height: 5),
                            Text(labels[option.id] ?? option.label,
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600))
                          ])))),
          ]);
        }));
  }
}

class _PreviewLine extends StatelessWidget {
  const _PreviewLine({required this.words, required this.reduceMotion});
  final bool words, reduceMotion;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (song, raw, loading) =
        context.select<PlayerController?, (Song?, String, bool)>(
            (p) => (p?.current, p?.lyric ?? '', p?.lyricLoading ?? false));
    if (song != null && raw.isEmpty && !loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final player = context.read<PlayerController?>();
        if (player != null && identical(player.current, song)) {
          player.loadRestoredLyrics();
        }
      });
    }
    final lines = parseLrc(raw);
    final type = switch ((loading, raw.isEmpty, lines.isEmpty)) {
      (true, _, _) => '正在匹配歌词',
      (_, true, _) => '暂无歌词',
      (_, _, true) => '纯文本',
      _ => words && lines.any((l) => l.words.length > 1) ? '逐字歌词' : '逐行歌词',
    };
    return Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(CupertinoIcons.mic_fill,
                size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 5),
            Text('歌词预览',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            if (song != null)
              Expanded(
                  child: Text('当前歌曲 · $type',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                          fontSize: 11, color: scheme.onSurfaceVariant)))
          ]),
          const SizedBox(height: 9),
          TweenAnimationBuilder<double>(
              key: ValueKey(words),
              tween: Tween(begin: words ? .05 : 1.0, end: words ? .56 : 1.0),
              duration: reduceMotion || MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 1450),
              builder: (context, progress, child) => ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: (rect) => LinearGradient(colors: [
                        desktopAccent,
                        desktopAccent,
                        scheme.onSurface.withValues(alpha: .25),
                        scheme.onSurface.withValues(alpha: .25)
                      ], stops: [
                        0,
                        progress,
                        progress,
                        1
                      ]).createShader(rect),
                  child: child),
              child: const Text('风把晚霞送到窗前',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)))
        ]));
  }
}

class _DesktopMixDemo extends StatelessWidget {
  const _DesktopMixDemo({required this.enabled, required this.reduceMotion});
  final bool enabled, reduceMotion;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final songs = context
        .select<PlayerController?, List<Song>>((p) => p?.queue ?? const []);
    final current = context.select<PlayerController?, Song?>((p) => p?.current);
    final index =
        current == null ? 0 : songs.indexOf(current).clamp(0, songs.length);
    final motion = !reduceMotion && !MediaQuery.disableAnimationsOf(context);
    return Padding(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
        child: TweenAnimationBuilder<double>(
            key: ValueKey(enabled),
            tween: Tween(begin: enabled ? .15 : .84, end: .84),
            duration:
                motion ? const Duration(milliseconds: 3400) : Duration.zero,
            builder: (context, x, _) => Column(children: [
                  SizedBox(
                      height: 168,
                      child: LayoutBuilder(builder: (context, box) {
                        Widget track(int i, Color color) {
                          final song = songs.length > index + i
                              ? songs[index + i]
                              : null;
                          return Container(
                              width: box.maxWidth * (enabled ? .69 : .60),
                              height: 77,
                              padding: const EdgeInsets.symmetric(
                                  vertical: 8, horizontal: 10),
                              decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  color: color.withValues(alpha: .105)),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(children: [
                                      AsyncCover(
                                          url: song?.album.picUrl,
                                          size: 24,
                                          radius: 5),
                                      const SizedBox(width: 7),
                                      Expanded(
                                          child: Text(
                                              song?.name ??
                                                  (i == 0 ? '当前歌曲' : '下一首歌曲'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: scheme.onSurface))),
                                      Text(i == 0 ? '淡出' : '淡入',
                                          style: TextStyle(
                                              color: color, fontSize: 11))
                                    ]),
                                    const SizedBox(height: 7),
                                    Expanded(
                                        child: CustomPaint(
                                            painter: _FadeWave(
                                                color, i == 0, enabled),
                                            size: Size.infinite))
                                  ]));
                        }

                        return Stack(children: [
                          Positioned(
                              top: 0,
                              left: 0,
                              child: track(0, const Color(0xffef4374))),
                          Positioned(
                              bottom: 0,
                              right: 0,
                              child: track(1, const Color(0xff248aff))),
                          Positioned(
                              left: box.maxWidth * x,
                              top: 0,
                              bottom: 0,
                              child: Container(
                                  width: 1.5,
                                  color:
                                      scheme.onSurface.withValues(alpha: .6))),
                        ]);
                      })),
                  const SizedBox(height: 12),
                  Text(enabled ? '智能衔接已开启' : '智能衔接已关闭',
                      style: TextStyle(
                          fontSize: 12,
                          height: 1.66,
                          color: scheme.onSurfaceVariant))
                ])));
  }
}

class _FadeWave extends CustomPainter {
  const _FadeWave(this.color, this.out, this.mix);
  final Color color;
  final bool out, mix;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeWidth = 2.3
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: .76);
    for (var x = 1.5; x < size.width; x += 4) {
      final i = x ~/ 4;
      final scale = mix
          ? ((out ? size.width - x : x) / size.width * 2.2).clamp(.1, 1)
          : 1.0;
      final h = size.height *
          (.14 + ((i * 17 + i ~/ 3 + (out ? 1 : 8)) % 23) / 30) *
          scale;
      canvas.drawLine(Offset(x, (size.height - h) / 2),
          Offset(x, (size.height + h) / 2), paint);
    }
  }

  @override
  bool shouldRepaint(_FadeWave old) =>
      old.color != color || old.mix != mix || old.out != out;
}
