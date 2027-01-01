part of 'player_view.dart';

/// The panels follow the application palette, independently of the artwork.
Future<T?> _desktopPanel<T>(
  BuildContext context, {
  required Song song,
  required String title,
  required String subtitle,
  required WidgetBuilder builder,
  Song? artwork,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierLabel: '关闭$title',
    barrierDismissible: true,
    barrierColor: const Color(0x84000000),
    transitionDuration: PlatformMotion.duration(context, Motion.normal),
    transitionBuilder: (context, animation, _, child) {
      final progress = animation.drive(CurveTween(curve: Curves.easeOutCubic));
      return FadeTransition(
          opacity: progress,
          child: SlideTransition(
              position: Tween(begin: const Offset(0, .12), end: Offset.zero)
                  .animate(progress),
              child: child));
    },
    pageBuilder: (sheet, _, __) {
      final sameTrack = sheet.select<PlayerController, bool>((player) =>
          player.current?.id == song.id &&
          player.current?.source == song.source);
      if (!sameTrack) {
        // Never apply the previous track's actions or lyric edits to a new song.
        final route = ModalRoute.of(sheet);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (route != null && route.isActive) {
            route.navigator?.removeRoute(route);
          }
        });
        return const SizedBox.shrink();
      }
      final scheme = Theme.of(sheet).colorScheme;
      final light = scheme.brightness == Brightness.light;
      return SafeArea(
        minimum: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: 440,
                maxHeight: MediaQuery.sizeOf(sheet).height * .94),
            child: Material(
              key: ValueKey('desktop-sheet-$title'),
              color: light ? const Color(0xfff0f0f5) : const Color(0xff1c1c1e),
              borderRadius: BorderRadius.circular(34),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    if (artwork != null) ...[
                      AsyncCover(
                          url: artwork.album.picUrl, size: 44, radius: 10),
                      const SizedBox(width: 9),
                    ],
                    Expanded(
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2)),
                          const SizedBox(height: 5),
                          Text(subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13,
                                  height: 1.3,
                                  color: scheme.onSurfaceVariant)),
                        ])),
                    IconButton(
                        tooltip: '关闭$title',
                        style: IconButton.styleFrom(
                            minimumSize: const Size.square(34),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            backgroundColor:
                                scheme.onSurface.withValues(alpha: .065)),
                        onPressed: () => Navigator.pop(sheet),
                        icon: const Icon(CupertinoIcons.xmark, size: 14)),
                    const SizedBox(width: 5),
                  ]),
                  const SizedBox(height: 15),
                  Flexible(
                      child: SingleChildScrollView(
                          child: Builder(builder: builder))),
                ]),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _PanelGroup extends StatelessWidget {
  const _PanelGroup(this.rows,
      {this.heading, this.note, this.indent = 14, this.transparent = false});
  final List<Widget> rows;
  final String? heading, note;
  final double indent;
  final bool transparent;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (heading != null)
        Padding(
            padding: const EdgeInsets.fromLTRB(4, 15, 4, 8),
            child: Row(children: [
              Expanded(
                  child: Text(heading!,
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant))),
              if (note != null)
                Flexible(
                    child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(note!,
                            style: TextStyle(
                                fontSize: 11.5,
                                color:
                                    scheme.onSurface.withValues(alpha: .45))))),
            ])),
      Material(
          color: transparent
              ? Colors.transparent
              : scheme.brightness == Brightness.light
                  ? Colors.white
                  : const Color(0xff2c2c2e),
          borderRadius: BorderRadius.circular(19),
          clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (i, row) in rows.indexed) ...[
              if (i != 0)
                Divider(
                    height: .5,
                    thickness: .5,
                    indent: indent,
                    endIndent: 14,
                    color: scheme.onSurface.withValues(alpha: .075)),
              row,
            ],
          ])),
    ]);
  }
}

class _PanelRow extends StatelessWidget {
  const _PanelRow(this.title,
      {this.icon,
      this.onTap,
      this.detail,
      this.trailing,
      this.chevron = false,
      this.disabled = false});
  final String title;
  final IconData? icon;
  final VoidCallback? onTap;
  final String? detail;
  final Widget? trailing;
  final bool chevron, disabled;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink =
        disabled ? scheme.onSurface.withValues(alpha: .45) : scheme.onSurface;
    return InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(children: [
            if (icon != null) ...[
              Icon(icon, color: ink, size: 18),
              const SizedBox(width: 16)
            ],
            Expanded(
                child: Text(title,
                    style: TextStyle(
                        color: ink,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        height: 1.22))),
            const SizedBox(width: 6),
            if (trailing != null)
              trailing!
            else if (detail != null)
              Flexible(
                  child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(detail!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13.5,
                              color: scheme.onSurfaceVariant)))),
            if (chevron) ...[
              const SizedBox(width: 8),
              Icon(CupertinoIcons.chevron_right,
                  size: 12, color: scheme.onSurface.withValues(alpha: .35))
            ],
          ]),
        ));
  }
}

enum _DesktopAction {
  playlist,
  download,
  share,
  sleep,
  artist,
  album,
  roaming,
  eq,
  lyrics,
  speed,
  audio,
  quality,
  card
}

Future<void> _showDesktopMore(
    {required BuildContext context, required Song song}) async {
  final action = await _desktopPanel<_DesktopAction>(context,
      song: song,
      title: song.name,
      artwork: song,
      subtitle: [song.artistNames, song.album.name]
          .where((v) => v.isNotEmpty)
          .join(' · '), builder: (sheet) {
    final player = sheet.watch<PlayerController>();
    final settings = sheet.watch<SettingsController>();
    final scheme = Theme.of(sheet).colorScheme;
    final mac = Theme.of(sheet).platform == TargetPlatform.macOS;
    final roaming = sheet.read<RoamingController?>() != null;
    final quality =
        player.effectiveQuality ?? settings.qualityForSource(song.source);
    void choose(_DesktopAction value) => Navigator.pop(sheet, value);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        for (final item in const [
          (_DesktopAction.playlist, CupertinoIcons.text_badge_plus, '收藏'),
          (_DesktopAction.download, CupertinoIcons.arrow_down_to_line, '下载'),
          (_DesktopAction.share, CupertinoIcons.share, '分享'),
          (_DesktopAction.sleep, CupertinoIcons.timer, '定时'),
        ])
          Expanded(
              child: InkWell(
                  onTap: () => choose(item.$1),
                  borderRadius: BorderRadius.circular(18),
                  child: Column(children: [
                    CircleAvatar(
                        radius: 23,
                        backgroundColor: scheme.brightness == Brightness.light
                            ? Colors.white
                            : const Color(0xff2c2c2e),
                        child:
                            Icon(item.$2, size: 20, color: scheme.onSurface)),
                    const SizedBox(height: 5),
                    Text(item.$3,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600)),
                  ]))),
      ]),
      const SizedBox(height: 12),
      _PanelGroup(indent: 48, [
        const _PanelRow('歌曲评论',
            icon: CupertinoIcons.chat_bubble_text,
            disabled: true,
            detail: '暂不支持'),
        _PanelRow('查看歌手',
            icon: CupertinoIcons.person,
            detail: song.artistNames,
            chevron: true,
            disabled: song.artists.isEmpty,
            onTap: song.artists.isEmpty
                ? null
                : () => choose(_DesktopAction.artist)),
        _PanelRow('查看专辑',
            icon: CupertinoIcons.circle_grid_hex,
            detail: song.album.name,
            chevron: true,
            disabled: song.album.detailId == '0',
            onTap: song.album.detailId == '0'
                ? null
                : () => choose(_DesktopAction.album)),
        _PanelRow('音乐漫游',
            icon: CupertinoIcons.compass,
            chevron: true,
            disabled: !roaming,
            onTap: roaming ? () => choose(_DesktopAction.roaming) : null),
        const _PanelRow('听相似歌曲',
            icon: CupertinoIcons.sparkles, disabled: true, detail: '暂不支持'),
        const _PanelRow('一起听',
            icon: CupertinoIcons.person_2, disabled: true, detail: '暂不支持'),
      ]),
      _PanelGroup(heading: '播放与声音', indent: 48, [
        ListenableBuilder(
            listenable: player.equalizer,
            builder: (_, __) => _PanelRow('均衡器',
                icon: CupertinoIcons.slider_horizontal_3,
                detail: player.equalizer.enabled ? '开启' : '关闭',
                chevron: true,
                onTap: () => choose(_DesktopAction.eq))),
        _PanelRow('歌词设置',
            icon: CupertinoIcons.text_bubble,
            chevron: true,
            onTap: () => choose(_DesktopAction.lyrics)),
        _PanelRow('播放速度',
            icon: CupertinoIcons.speedometer,
            detail: '${player.playbackSpeed}x',
            chevron: true,
            onTap: () => choose(_DesktopAction.speed)),
        _PanelRow('音频详情与音效',
            icon: CupertinoIcons.waveform,
            detail: _desktopQuality(song.source, quality),
            chevron: true,
            onTap: () => choose(_DesktopAction.audio)),
        if (mac)
          _PanelRow('状态栏歌词',
              icon: CupertinoIcons.chat_bubble_text,
              detail: settings.statusBarLyrics ? '已开启' : '已关闭',
              onTap: () =>
                  settings.setStatusBarLyrics(!settings.statusBarLyrics)),
      ]),
      _PanelGroup(heading: '显示', indent: 48, [
        _PanelRow('屏幕常亮',
            icon: CupertinoIcons.sun_max,
            trailing: CupertinoSwitch(
                value: sheet.watch<SettingsController>().keepPlayerAwake,
                onChanged: sheet.read<SettingsController>().setKeepPlayerAwake))
      ]),
    ]);
  });
  if (context.mounted && action != null) {
    await _runDesktopAction(context, song, action);
  }
}

Future<void> _runDesktopAction(
    BuildContext context, Song song, _DesktopAction action) async {
  final player = context.read<PlayerController>();
  switch (action) {
    case _DesktopAction.playlist:
      await showAddSongToPlaylist(context, song: song);
    case _DesktopAction.download:
      await showSongActions(context, song: song, downloadOnly: true);
    case _DesktopAction.share:
      await _shareFromPlayer(context, song);
    case _DesktopAction.sleep:
      showReferenceSleepTimer(context);
    case _DesktopAction.artist:
      await openArtistInfo(context, artists: song.artists, source: song.source);
    case _DesktopAction.album:
      final album = song.album;
      await Navigator.of(context).push(buildAppRoute<void>(
          context,
          (_) => PlaylistDetailView(
              kind: PlaylistDetailKind.album,
              playlist: Playlist(
                  id: album.id,
                  sourceId: album.sourceId,
                  name: album.name,
                  source: song.source,
                  coverUrl: album.picUrl),
              loader: () => MusicApi()
                  .getAlbumDetail(album.detailId, source: song.source))));
    case _DesktopAction.roaming:
      await showMusicRoaming(context, openPlayer: false);
    case _DesktopAction.eq:
      await showEqualizer(context);
    case _DesktopAction.lyrics:
      await _showDesktopLyrics(context, song);
    case _DesktopAction.speed:
      final speed = await _desktopPanel<double>(context,
          song: song,
          title: '播放速度',
          subtitle: song.name,
          builder: (sheet) => _PanelGroup([
                for (final speed in SettingsController.playbackSpeeds)
                  _PanelRow('${speed}x',
                      trailing: player.playbackSpeed == speed
                          ? const Icon(CupertinoIcons.check_mark, size: 16)
                          : null,
                      onTap: () => Navigator.pop(sheet, speed)),
              ]));
      if (speed == null || !context.mounted) return;
      try {
        await player.setPlaybackSpeed(speed);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('未能应用或保存播放速度')));
        }
      }
    case _DesktopAction.audio:
      await _showDesktopAudio(context, song);
    case _DesktopAction.quality:
      await _showPlaybackQualitySheet(context);
    case _DesktopAction.card:
      await showLyricsShareCard(context,
          song: song,
          lrc: PlayerLyrics.forSong(song).candidate ?? player.lyric,
          position: player.position);
  }
}

Future<void> _showDesktopAudio(BuildContext context, Song song) async {
  final action = await _desktopPanel<_DesktopAction>(context,
      song: song,
      title: '音频详情',
      subtitle: '${song.name} · ${song.artistNames}', builder: (sheet) {
    final player = sheet.watch<PlayerController>();
    final settings = sheet.watch<SettingsController>();
    final scheme = Theme.of(sheet).colorScheme;
    final source = player.effectiveSource ?? song.source;
    final isLocal = source == 'local';
    final quality = isLocal
        ? 'local'
        : player.effectiveQuality ?? settings.qualityForSource(song.source);
    final rate = switch (player.effectiveQuality) {
      'standard' => '~128 kbps',
      'exhigh' || 'high' => '~320 kbps',
      _ => '未知',
    };
    final mode = switch (player.audioLoadingMode) {
      AudioLoadingMode.local => '本地文件',
      AudioLoadingMode.downloaded => '已下载文件',
      AudioLoadingMode.cached => '本地缓存',
      AudioLoadingMode.streaming => '在线流式播放',
      null => player.loading ? '加载中' : '未知',
    };
    void choose(_DesktopAction value) => Navigator.pop(sheet, value);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      _PanelGroup([
        Container(
            constraints: const BoxConstraints(minHeight: 75),
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(children: [
              for (final (i, item) in [
                (isLocal ? '本地' : sourceDisplayName(source), '当前音源'),
                (
                  _desktopQuality(source, quality),
                  player.effectiveQuality == null ? '设置音质' : '实际音质'
                ),
                (rate, '预估码率'),
              ].indexed) ...[
                if (i > 0)
                  const SizedBox(
                      height: 34,
                      child: VerticalDivider(width: 1, thickness: .5)),
                Expanded(
                    child: InkWell(
                        onTap: i == 1 && !isLocal
                            ? () => choose(_DesktopAction.quality)
                            : null,
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(item.$1,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 5),
                          Text(item.$2,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant)),
                        ]))),
              ],
            ])),
      ]),
      _PanelGroup(heading: '音频流详情', [
        const _PanelRow('采样率 / 格式', detail: '未知'),
        _PanelRow('加载方式', detail: mode),
      ]),
      _PanelGroup(heading: '播放处理', [
        _PanelRow('智能衔接（AutoMix）',
            detail: settings.autoMix ? '已开启' : '已关闭',
            onTap: () => settings.setAutoMix(!settings.autoMix)),
        ListenableBuilder(
            listenable: player.equalizer,
            builder: (_, __) => _PanelRow('均衡器（EQ）',
                detail: player.equalizer.enabled ? '已开启' : '已关闭',
                onTap: () => choose(_DesktopAction.eq))),
        const _PanelRow('响度均衡（音量归一化）', disabled: true, detail: '暂不支持'),
        _PanelRow('播放速度',
            detail: '${player.playbackSpeed}x',
            chevron: true,
            onTap: () => choose(_DesktopAction.speed)),
      ]),
    ]);
  });
  if (context.mounted && action != null) {
    await _runDesktopAction(context, song, action);
  }
}

Future<void> _showDesktopLyrics(BuildContext context, Song song) async {
  final edits = PlayerLyrics.forSong(song);
  final action = await _desktopPanel<_DesktopAction>(context,
      song: song,
      title: '歌词设置',
      subtitle: song.name,
      builder: (sheet) => ListenableBuilder(
          listenable: edits,
          builder: (_, __) => _DesktopLyricOptions(song, edits)));
  if (context.mounted && action != null) {
    await _runDesktopAction(context, song, action);
  }
}

class _DesktopLyricOptions extends StatelessWidget {
  const _DesktopLyricOptions(this.song, this.edits);
  final Song song;
  final PlayerLyrics edits;
  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final player = context.watch<PlayerController>();
    final scheme = Theme.of(context).colorScheme;
    final size = settings.lyricFontSize;
    final raw = edits.candidate ?? player.lyric;
    final lines = edits.adjust(parseLrc(raw));
    final subtitle = lines.isEmpty
        ? '暂无歌词'
        : lines
            .lastWhere((line) => line.time <= player.position,
                orElse: () => lines.first)
            .text;
    final changed = size != defaultLyricFontSize ||
        settings.lyricFontStyle != LyricFontStyle.bold ||
        !edits.translation ||
        !edits.roman;
    void reset() {
      settings.resetLyricAppearance();
      edits.change(() {
        edits.translation = true;
        edits.roman = true;
      });
    }

    Widget adjust(String title, int? step) => Expanded(
        child: TextButton(
            onPressed: step == null
                ? null
                : () => edits.change(() => edits.steps = step),
            style: TextButton.styleFrom(
                backgroundColor: scheme.onSurface
                    .withValues(alpha: step == null ? .035 : .065),
                minimumSize: const Size(0, 44),
                visualDensity: VisualDensity.standard,
                foregroundColor: scheme.onSurface,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            child: Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600))));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(children: [
            if (song.album.picUrl?.isNotEmpty == true)
              Positioned.fill(
                  child: AsyncCover(
                      url: song.album.picUrl,
                      size: double.infinity,
                      radius: 0)),
            Container(
              constraints: const BoxConstraints(minHeight: 195),
              decoration: const BoxDecoration(
                  gradient: LinearGradient(
                      colors: [Color(0xd81b2b49), Color(0xce291d30)])),
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      const Expanded(
                          child: Text('歌词预览',
                              style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600))),
                      TextButton.icon(
                          onPressed: changed ? reset : null,
                          icon: const Icon(
                              CupertinoIcons.arrow_counterclockwise,
                              size: 14),
                          style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 20),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              disabledForegroundColor: Colors.white38),
                          label: const Text('恢复默认显示',
                              style: TextStyle(fontSize: 12))),
                    ]),
                    const SizedBox(height: 9),
                    Text(subtitle,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: lyricTextStyle(
                                const TextStyle(color: Colors.white),
                                fontSize: size,
                                fontStyle: settings.lyricFontStyle)
                            .copyWith(height: 1.2)),
                  ]),
            ),
          ])),
      const SizedBox(height: 12),
      _PanelGroup([
        Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 5),
            child: Column(children: [
              Row(children: [
                const Expanded(
                    child: Text('歌词字号',
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600))),
                Text('$size pt',
                    style: TextStyle(
                        color: scheme.onSurfaceVariant, fontSize: 13)),
              ]),
              const SizedBox(height: 2),
              _LyricSizeSlider(
                  size: size, onChanged: settings.setLyricFontSize),
            ])),
        Container(
            margin: const EdgeInsets.all(6),
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
                color: scheme.onSurface.withValues(alpha: .065),
                borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              for (final preset in const [
                ('小', 20),
                ('标准', 28),
                ('大', 34),
                ('特大', 40)
              ])
                Expanded(
                    child: Semantics(
                        selected: preset.$2 == size,
                        child: TextButton(
                            onPressed: () =>
                                settings.setLyricFontSize(preset.$2),
                            style: TextButton.styleFrom(
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(9)),
                                minimumSize: const Size(0, 32),
                                visualDensity: VisualDensity.standard,
                                padding: EdgeInsets.zero,
                                foregroundColor: size == preset.$2
                                    ? scheme.surface
                                    : scheme.onSurfaceVariant,
                                backgroundColor: size == preset.$2
                                    ? scheme.onSurface
                                    : Colors.transparent),
                            child: Text(preset.$1,
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600))))),
            ])),
      ]),
      const SizedBox(height: 12),
      _PanelGroup(indent: 48, [
        _PanelRow('显示翻译',
            icon: CupertinoIcons.globe,
            trailing: _LyricSwitch(
                value: edits.translation,
                onChanged: (value) =>
                    edits.change(() => edits.translation = value))),
        _PanelRow('显示音译',
            icon: Icons.abc,
            trailing: _LyricSwitch(
                value: edits.roman,
                onChanged: (value) => edits.change(() => edits.roman = value))),
      ]),
      _PanelGroup(transparent: true, heading: '时间轴偏移', note: '仅本曲 · 点数值归零', [
        Row(spacing: 8, children: [
          adjust('− 延后 0.5s', edits.steps <= -20 ? null : edits.steps - 1),
          adjust('${(edits.steps / 2).toStringAsFixed(1)} 秒',
              edits.steps == 0 ? null : 0),
          adjust('+ 提前 0.5s', edits.steps >= 20 ? null : edits.steps + 1),
        ]),
      ]),
      const SizedBox(height: 12),
      _PanelGroup(indent: 48, [
        _PanelRow('切换歌词',
            icon: CupertinoIcons.search,
            chevron: true,
            onTap: () => chooseSongLyrics(context, song, edits)),
        _PanelRow('分享歌词卡片',
            icon: CupertinoIcons.photo_fill,
            chevron: true,
            disabled: raw.trim().isEmpty,
            onTap: raw.trim().isEmpty
                ? null
                : () => Navigator.pop(context, _DesktopAction.card)),
      ]),
    ]);
  }
}

class _LyricSwitch extends StatelessWidget {
  const _LyricSwitch({required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 64,
        height: 40,
        child: Center(
          child: Transform.scale(
            scaleX: 1.24,
            scaleY: .9,
            child: CupertinoSwitch(
              activeTrackColor: const Color(0xff66c56b),
              value: value,
              onChanged: onChanged,
            ),
          ),
        ),
      );
}

/// The standard size is centered, with two-point steps on both sides.
class _LyricSizeSlider extends StatelessWidget {
  const _LyricSizeSlider({required this.size, required this.onChanged});
  final int size;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    const below = defaultLyricFontSize - minLyricFontSize;
    const above = maxLyricFontSize - defaultLyricFontSize;
    final delta = size - defaultLyricFontSize;
    final value = .5 + .5 * delta / (delta < 0 ? below : above);
    return Semantics(
      slider: true,
      excludeSemantics: true,
      label: '歌词字号',
      value: '$size pt',
      increasedValue: size < maxLyricFontSize ? '${size + 2} pt' : null,
      decreasedValue: size > minLyricFontSize ? '${size - 2} pt' : null,
      onIncrease: size < maxLyricFontSize ? () => onChanged(size + 2) : null,
      onDecrease: size > minLyricFontSize ? () => onChanged(size - 2) : null,
      child: SizedBox(
        width: double.infinity,
        child: CupertinoSlider(
          value: value,
          activeColor: const Color(0xffea4564),
          onChanged: (v) {
            final steps = ((v - .5) * (v < .5 ? below : above)).round();
            final next = defaultLyricFontSize + steps * 2;
            if (next != size) onChanged(next);
          },
        ),
      ),
    );
  }
}
