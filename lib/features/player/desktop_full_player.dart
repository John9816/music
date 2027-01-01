part of 'player_view.dart';

class _DesktopFullPlayer extends StatefulWidget {
  const _DesktopFullPlayer({
    required this.song,
    required this.pane,
    required this.onPaneChanged,
  });

  final Song? song;
  final _PlayerPane pane;
  final ValueChanged<_PlayerPane> onPaneChanged;

  @override
  State<_DesktopFullPlayer> createState() => _DesktopFullPlayerState();
}

class _DesktopFullPlayerState extends State<_DesktopFullPlayer>
    with WidgetsBindingObserver {
  static const _window = MethodChannel('duckmusic/window');
  bool _fullscreen = false;
  bool _changingFullscreen = false;
  bool _openedFullscreen = false;
  bool _openingOutput = false;
  bool _collapsed = false;
  final _display = _PlayerDisplay();
  Timer? _resizeCheck;
  int _windowQuery = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_readFullscreen());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _display.setAwake(Provider.of<SettingsController>(context).keepPlayerAwake);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resizeCheck?.cancel();
    _display.restore();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    // AppKit also allows exiting fullscreen from its native window controls.
    _resizeCheck?.cancel();
    _resizeCheck = Timer(const Duration(milliseconds: 180), _readFullscreen);
  }

  Future<void> _readFullscreen() async {
    final query = ++_windowQuery;
    try {
      final fullscreen = await _window.invokeMethod<bool>('isFullScreen');
      if (!mounted || query != _windowQuery || fullscreen == null) return;
      if (_fullscreen != fullscreen && !_changingFullscreen) {
        setState(() => _fullscreen = fullscreen);
      }
    } on MissingPluginException {
      // Widget tests and unsupported window runners may omit the channel.
    } on PlatformException {
      // The next window metrics change will query its state again.
    }
  }

  Future<void> _toggleFullscreen() async {
    if (_changingFullscreen) return;
    _changingFullscreen = true;
    try {
      final wasFullscreen =
          await _window.invokeMethod<bool>('isFullScreen') ?? _fullscreen;
      if (!mounted) return;
      final accepted = await _window.invokeMethod<bool>(
        'setFullScreen',
        !wasFullscreen,
      );
      if (!mounted) {
        if (accepted == true && !wasFullscreen) {
          await _window.invokeMethod<bool>('setFullScreen', false);
        }
        return;
      }
      if (accepted != true) {
        _message('暂时无法切换全屏');
        return;
      }
      _openedFullscreen = !wasFullscreen;
      setState(() => _fullscreen = !wasFullscreen);
    } on MissingPluginException {
      _message('当前平台暂不支持播放器全屏');
    } on PlatformException {
      _message('暂时无法切换全屏');
    } finally {
      _changingFullscreen = false;
    }
  }

  Future<void> _restoreWindow() async {
    if (!_openedFullscreen) return;
    _openedFullscreen = false;
    try {
      await _window.invokeMethod<bool>('setFullScreen', false);
    } on MissingPluginException {
      // There is no native fullscreen to restore.
    } on PlatformException {
      // The platform controls can still exit fullscreen.
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _showOutput() async {
    if (_openingOutput) return;
    _openingOutput = true;
    try {
      if (Theme.of(context).platform == TargetPlatform.windows) {
        final opened = await _window.invokeMethod<bool>('showAudioOutput');
        if (opened != true) _message('无法打开系统声音设置');
        return;
      }
      final cast = CastService(observeNativeChanges: false);
      try {
        if (!await cast.showDevicePicker()) _message(cast.message);
      } finally {
        cast.dispose();
      }
    } on MissingPluginException {
      _message('当前平台暂不支持音频输出选择');
    } on PlatformException {
      _message('无法打开音频输出设备');
    } finally {
      _openingOutput = false;
    }
  }

  void _togglePane(_PlayerPane pane) {
    if (pane == _PlayerPane.queue) {
      widget.onPaneChanged(widget.pane == pane ? _PlayerPane.lyrics : pane);
    } else {
      setState(
          () => _collapsed = widget.pane == _PlayerPane.lyrics && !_collapsed);
      widget.onPaneChanged(pane);
    }
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final theme = Theme.of(context);
    final hidePane = _collapsed && widget.pane != _PlayerPane.queue;
    // The artwork supplies the background on both light and dark desktops.
    final playerTheme = theme.copyWith(
      colorScheme: const ColorScheme.dark(
        surface: Color(0xff18191b),
        onSurface: Colors.white,
        onSurfaceVariant: Color(0xbfffffff),
      ),
      textTheme: theme.textTheme
          .apply(displayColor: Colors.white, bodyColor: Colors.white),
      iconTheme: const IconThemeData(color: Colors.white),
    );
    final player = context.read<PlayerController>();
    void seekBy(int seconds) =>
        unawaited(player.seek(player.position + Duration(seconds: seconds)));
    return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.of(context).maybePop(),
          const SingleActivator(LogicalKeyboardKey.space,
              includeRepeats: false): player.togglePlay,
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => seekBy(-5),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => seekBy(5),
          const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true):
              () => seekBy(-30),
          const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true):
              () => seekBy(30),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              player.setVolume((player.volume + .05).clamp(0, 1)),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              player.setVolume((player.volume - .05).clamp(0, 1)),
          const SingleActivator(LogicalKeyboardKey.arrowLeft, meta: true):
              player.previous,
          const SingleActivator(LogicalKeyboardKey.arrowRight, meta: true):
              player.next,
          const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true):
              player.previous,
          const SingleActivator(LogicalKeyboardKey.arrowRight, control: true):
              player.next,
        },
        child: Focus(
            autofocus: true,
            child: PopScope<void>(
              onPopInvokedWithResult: (didPop, _) {
                if (didPop) unawaited(_restoreWindow());
              },
              child: Theme(
                data: playerTheme,
                child: Scaffold(
                  key: const ValueKey('desktop-full-player'),
                  backgroundColor: const Color(0xff17191f),
                  body: LayoutBuilder(builder: (context, bounds) {
                    final duration =
                        PlatformMotion.duration(context, Motion.normal);
                    final half = bounds.maxWidth / 2;
                    return Stack(fit: StackFit.expand, children: [
                      if (song == null)
                        const Center(child: Text('暂无播放'))
                      else ...[
                        _DesktopBackdrop(url: song.album.picUrl),
                        AnimatedPositioned(
                          duration: duration,
                          curve: Curves.easeInOutCubic,
                          top: 0,
                          bottom: 0,
                          width: half,
                          left: hidePane ? half / 2 : 0,
                          child: _DesktopPlayerControls(
                            song: song,
                            pane: hidePane ? null : widget.pane,
                            onPaneChanged: _togglePane,
                            onOutput: _showOutput,
                            onMore: () => _showDesktopMore(
                                context: this.context, song: song),
                            onDetails: () =>
                                _showDesktopAudio(this.context, song),
                          ),
                        ),
                        Positioned(
                          top: 0,
                          bottom: 0,
                          left: half,
                          right: 0,
                          child: IgnorePointer(
                            ignoring: hidePane,
                            child: AnimatedSwitcher(
                              duration: duration,
                              child: hidePane
                                  ? const SizedBox.shrink()
                                  : widget.pane == _PlayerPane.queue
                                      ? const PlaybackQueuePage(
                                          key: ValueKey('desktop-full-queue'),
                                          embedded: true,
                                          desktop: true,
                                          fullPlayer: true,
                                        )
                                      : ChangeNotifierProvider.value(
                                          key: ValueKey((song.source, song.id)),
                                          value: PlayerLyrics.forSong(song),
                                          child: _DesktopFullLyrics(
                                            song: song,
                                            onSettings: () =>
                                                _showDesktopLyrics(
                                                    this.context, song),
                                          ),
                                        ),
                            ),
                          ),
                        ),
                      ],
                      Positioned(
                        top: 7,
                        right: 17,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          _DesktopPlayerButton(
                            tooltip: _fullscreen ? '退出全屏' : '全屏',
                            icon: _fullscreen
                                ? CupertinoIcons.arrow_down_right_arrow_up_left
                                : CupertinoIcons.arrow_up_left_arrow_down_right,
                            onPressed: _toggleFullscreen,
                            size: 17,
                            extent: 42,
                          ),
                          _DesktopPlayerButton(
                            tooltip: '关闭播放器',
                            icon: CupertinoIcons.xmark,
                            size: 17,
                            extent: 42,
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                        ]),
                      ),
                    ]);
                  }),
                ),
              ),
            )));
  }
}

class _DesktopBackdrop extends StatefulWidget {
  const _DesktopBackdrop({required this.url});
  final String? url;

  @override
  State<_DesktopBackdrop> createState() => _DesktopBackdropState();
}

class _DesktopBackdropState extends State<_DesktopBackdrop>
    with SingleTickerProviderStateMixin {
  late final _drift =
      AnimationController(vsync: this, duration: const Duration(seconds: 42));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(_DesktopBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  void _syncMotion() {
    final animate = widget.url?.isNotEmpty == true &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        context.read<PlayerController>().playing;
    if (animate && !_drift.isAnimating) {
      _drift.repeat();
    } else if (!animate && _drift.isAnimating) {
      _drift.stop();
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    context.select<PlayerController, bool>((p) => p.playing);
    final url = widget.url;
    return ExcludeSemantics(
        child: IgnorePointer(
            child: ClipRect(
      child: Stack(fit: StackFit.expand, children: [
        const DecoratedBox(
            decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
              Color(0xff6f7174),
              Color(0xff252e3a),
              Color(0xff475365)
            ]))),
        AnimatedSwitcher(
          duration: PlatformMotion.duration(
              context, const Duration(milliseconds: 650)),
          layoutBuilder: (current, previous) => Stack(
              fit: StackFit.expand,
              children: [...previous, if (current != null) current]),
          child: url == null || url.isEmpty
              ? const SizedBox.shrink()
              : AnimatedBuilder(
                  key: ValueKey(url),
                  animation: _drift,
                  // Move a cached, blurred texture. The original cover does
                  // not have to be decoded or filtered on every frame.
                  child: RepaintBoundary(
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(
                          sigmaX: 78, sigmaY: 78, tileMode: TileMode.clamp),
                      child: AsyncCover(
                          url: url,
                          size: double.infinity,
                          radius: 0,
                          memCacheWidth: 160,
                          memCacheHeight: 160),
                    ),
                  ),
                  builder: (context, cover) {
                    final angle = _drift.value * math.pi * 2;
                    return FractionalTranslation(
                      translation:
                          Offset(.09 * math.sin(angle), .1 * math.cos(angle)),
                      child: Transform.scale(scale: 1.28, child: cover),
                    );
                  },
                ),
        ),
        const ColoredBox(color: Color(0x94000000)),
      ]),
    )));
  }
}

class _DesktopPlayerControls extends StatelessWidget {
  const _DesktopPlayerControls({
    required this.song,
    required this.pane,
    required this.onPaneChanged,
    required this.onOutput,
    required this.onMore,
    required this.onDetails,
  });
  final Song song;
  final _PlayerPane? pane;
  final ValueChanged<_PlayerPane> onPaneChanged;
  final VoidCallback onOutput, onMore, onDetails;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final (playing, loading, error, canAdvance) =
        context.select<PlayerController, (bool, bool, String?, bool)>((p) => (
              p.playing,
              p.loading,
              p.error,
              p.canAdvance,
            ));
    return LayoutBuilder(builder: (context, constraints) {
      // Reserve room for transport and output controls before sizing the art.
      final height = constraints.maxHeight;
      final width = math.max(1.0, math.min(424.0, constraints.maxWidth - 40));
      final scale = ((height - 300) / 500).clamp(.48, 1.25);
      final art =
          math.min(playing && !loading ? 424 * scale : 314 * scale, width);
      // Reserve the full artwork area even while paused. Transport controls
      // and the seek target must stay still during the cover animation.
      final stage = math.max(art, height - 313);
      return SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 24),
        child: Center(
            child: SizedBox(
                width: width,
                child: Column(children: [
                  SizedBox(
                      height: stage,
                      child: Padding(
                          padding: const EdgeInsets.only(top: 13),
                          child: Center(
                              child: AnimatedContainer(
                            duration:
                                PlatformMotion.duration(context, Motion.slow),
                            curve: Curves.easeOutCubic,
                            width: art,
                            height: art,
                            key: const ValueKey('desktop-player-artwork'),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: const [
                                BoxShadow(
                                    color: Color(0x33000000),
                                    blurRadius: 20,
                                    offset: Offset(0, 8))
                              ],
                            ),
                            child: Semantics(
                                image: true,
                                label: '当前歌曲封面',
                                child: AnimatedSwitcher(
                                    duration: PlatformMotion.duration(
                                        context, Motion.slow),
                                    child: AsyncCover(
                                        key: ValueKey(song.album.picUrl),
                                        url: song.album.picUrl,
                                        size: art,
                                        radius: 10))),
                          )))),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 51),
                    child: Row(children: [
                      Expanded(
                          child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(song.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 21,
                                  height: 1.24,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          ArtistNamesLink(
                              artists: song.artists,
                              source: song.source,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white70,
                                  height: 1.25,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500)),
                        ],
                      )),
                      SongFavoriteButton(
                          key: ValueKey((song.source, song.id)),
                          song: song,
                          star: true),
                      const SizedBox(width: 5),
                      _DesktopPlayerButton(
                          icon: CupertinoIcons.ellipsis,
                          tooltip: '更多',
                          size: 22,
                          extent: 44,
                          onPressed: onMore),
                    ]),
                  ),
                  if (error != null)
                    _PlaybackErrorBanner(
                        message: error,
                        actionLabel: _playbackActionLabel(player),
                        onAction: () => _handlePlaybackError(context, player)),
                  const SizedBox(height: 7),
                  _DesktopPlayerTimeline(
                      key: ValueKey((song.source, song.id)),
                      onDetails: onDetails),
                  const SizedBox(height: 10),
                  SizedBox(
                      height: 76,
                      width: 324,
                      child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _DesktopPlayerButton(
                                icon: CupertinoIcons.backward_fill,
                                tooltip: '上一首',
                                size: 46,
                                extent: 76,
                                onPressed: player.previous),
                            _DesktopPlayerButton(
                                icon: playing
                                    ? CupertinoIcons.pause_fill
                                    : CupertinoIcons.play_fill,
                                tooltip: playing ? '暂停' : '播放',
                                size: 57,
                                extent: 76,
                                loading: loading,
                                onPressed: player.togglePlay),
                            _DesktopPlayerButton(
                                icon: CupertinoIcons.forward_fill,
                                tooltip: '下一首',
                                size: 46,
                                extent: 76,
                                onPressed: canAdvance ? player.next : null),
                          ])),
                  const SizedBox(height: 9),
                  const _MobileVolumeBar(desktop: true),
                  const SizedBox(height: 8),
                  SizedBox(
                      width: 204,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _DesktopPlayerButton(
                              icon: pane == _PlayerPane.lyrics
                                  ? CupertinoIcons.quote_bubble_fill
                                  : CupertinoIcons.quote_bubble,
                              tooltip: '歌词',
                              size: 24,
                              extent: 44,
                              selected: pane == _PlayerPane.lyrics,
                              onPressed: () =>
                                  onPaneChanged(_PlayerPane.lyrics)),
                          _DesktopPlayerButton(
                              icon: Icons.airplay_rounded,
                              tooltip: '音频输出',
                              size: 22,
                              extent: 44,
                              selected: false,
                              onPressed: onOutput,
                              glyph: const AudioOutputGlyph(
                                  size: 23, desktop: true)),
                          _DesktopPlayerButton(
                              icon: CupertinoIcons.list_bullet,
                              tooltip: '播放队列',
                              size: 23,
                              extent: 44,
                              selected: pane == _PlayerPane.queue,
                              onPressed: () =>
                                  onPaneChanged(_PlayerPane.queue)),
                        ],
                      )),
                ]))),
      );
    });
  }
}

class _DesktopPlayerTimeline extends StatefulWidget {
  const _DesktopPlayerTimeline({super.key, required this.onDetails});
  final VoidCallback onDetails;
  @override
  State<_DesktopPlayerTimeline> createState() => _DesktopPlayerTimelineState();
}

String _desktopQuality(String source, String quality) => switch (quality) {
      'high' || 'exhigh' => '高品质',
      'local' => '本地音乐',
      _ => qualityLabelForSource(source, quality),
    };

class _DesktopPlayerTimelineState extends State<_DesktopPlayerTimeline> {
  Duration? _preview;
  bool _hovered = false;
  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final duration =
        context.select<PlayerController, Duration?>((p) => p.duration);
    final source = context
        .select<PlayerController, String>((p) => p.current?.source ?? 'local');
    final quality =
        context.select<PlayerController, String?>((p) => p.effectiveQuality);
    final requested = context
        .select<SettingsController, String>((s) => s.qualityForSource(source));
    final label = _desktopQuality(
        source, source == 'local' ? 'local' : quality ?? requested);
    const timeStyle = TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: Colors.white70,
        fontFeatures: [FontFeature.tabularFigures()]);
    return StreamBuilder<Duration>(
        stream: player.positionStream,
        initialData: player.position,
        builder: (context, snapshot) {
          final position = snapshot.data ?? player.position;
          final time = PlaybackTime(
              position: _preview ?? position,
              duration: duration,
              padMinutes: false);
          return Column(children: [
            MouseRegion(
              onEnter: (_) => setState(() => _hovered = true),
              onExit: (_) => setState(() => _hovered = false),
              child: GProgressBar(
                key: const ValueKey('desktop-track-progress'),
                position: position,
                duration: duration ?? Duration.zero,
                onSeek: player.seek,
                onPreviewChanged: (p) => setState(() => _preview = p),
                height: 5,
                touchTargetHeight: 28,
                activeColor: Colors.white70,
                trackColor: Colors.white24,
                showThumb: _hovered || _preview != null,
                thumbColor: Colors.white,
                semanticLabel: '${time.elapsed}，总时长${time.total}，播放进度',
              ),
            ),
            Row(children: [
              Expanded(
                  child: Text(time.elapsed, style: timeStyle, maxLines: 1)),
              Flexible(
                  flex: 2,
                  fit: FlexFit.tight,
                  child: Center(
                    child: Semantics(
                        button: true,
                        label: '音质：$label，点击查看音频详情',
                        child: Tooltip(
                            message: '音频详情',
                            child: InkWell(
                              onTap: widget.onDetails,
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 3.5),
                                child: Container(
                                  key: const ValueKey('desktop-quality-badge'),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 1.5),
                                  decoration: BoxDecoration(
                                      color: Colors.white12,
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(
                                          color: Colors.white12, width: .5)),
                                  child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const QualityWaveGlyph(
                                            size: 12, color: Colors.white70),
                                        const SizedBox(width: 4),
                                        Flexible(
                                            child: Text(label,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                    fontSize: 10,
                                                    height: 1.3,
                                                    fontWeight: FontWeight.w700,
                                                    color: Colors.white70))),
                                      ]),
                                ),
                              ),
                            ))),
                  )),
              Expanded(
                  child: Text(time.remaining,
                      key: const ValueKey('desktop-time-remaining'),
                      style: timeStyle,
                      textAlign: TextAlign.end,
                      maxLines: 1)),
            ]),
          ]);
        });
  }
}

class _DesktopFullLyrics extends StatelessWidget {
  const _DesktopFullLyrics({required this.song, required this.onSettings});
  final Song song;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final lrc = context.watch<PlayerLyrics>().candidate ??
        context.select<PlayerController, String>((p) => p.lyric);
    final empty = lrc.trim().isEmpty;
    final waiting = empty &&
        context
            .select<PlayerController, bool>((p) => p.loading || p.lyricLoading);
    return LayoutBuilder(
        key: const ValueKey('desktop-immersive-lyrics'),
        builder: (context, bounds) {
          final right = (bounds.maxWidth * .15).clamp(26.0, 96.0);
          final left = (bounds.maxWidth * .078125).clamp(18.0, 50.0);
          return Stack(fit: StackFit.expand, children: [
            Positioned(
                top: empty ? 0 : bounds.maxHeight * .068,
                left: empty ? 0 : left,
                right: empty ? bounds.maxWidth * .1 : right,
                bottom: empty ? 0 : bounds.maxHeight * .335,
                child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context)
                        .copyWith(scrollbars: false),
                    child:
                        _LyricView(lrc: lrc, immersive: true, desktop: true))),
            if (!waiting)
              Positioned(
                  right: right,
                  bottom: bounds.maxHeight * .12,
                  child: Container(
                      key: const ValueKey('desktop-lyric-tools'),
                      decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .10),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                              color: Colors.white12,
                              width: .5,
                              strokeAlign: BorderSide.strokeAlignOutside)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        _DesktopPlayerButton(
                            tooltip: '歌词设置',
                            icon: CupertinoIcons.textformat_size,
                            size: 16,
                            extent: 34,
                            onPressed: onSettings),
                        const SizedBox(width: 3),
                        const SizedBox(
                            height: 16,
                            child: VerticalDivider(
                                width: 1, color: Colors.white24)),
                        const SizedBox(width: 3),
                        _DesktopPlayerButton(
                            tooltip: '分享歌词卡片',
                            icon: CupertinoIcons.photo_on_rectangle,
                            size: 16,
                            extent: 34,
                            onPressed: empty
                                ? null
                                : () => showLyricsShareCard(context,
                                    song: song,
                                    lrc: lrc,
                                    position: context
                                        .read<PlayerController>()
                                        .position)),
                      ]))),
          ]);
        });
  }
}

class _DesktopPlayerButton extends StatelessWidget {
  const _DesktopPlayerButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 20,
    this.extent = 40,
    this.selected,
    this.loading = false,
    this.glyph,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size, extent;
  final bool? selected;
  final bool loading;
  final Widget? glyph;

  @override
  Widget build(BuildContext context) {
    final active = selected == true;
    return Semantics(
        selected: selected,
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            foregroundColor: active
                ? const Color(0xff333333)
                : selected == false
                    ? Colors.white70
                    : Colors.white,
            backgroundColor: active ? Colors.white70 : Colors.transparent,
            disabledForegroundColor: Colors.white30,
            hoverColor: Colors.white.withValues(alpha: .085),
            fixedSize: Size.square(extent),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: EdgeInsets.zero,
          ),
          icon: loading
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : glyph ?? Icon(icon, size: size),
        ));
  }
}
