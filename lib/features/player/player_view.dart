import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart'
    show
        CupertinoActivityIndicator,
        CupertinoIcons,
        CupertinoSwitch,
        CupertinoSlider;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import 'package:flutter/services.dart';
// Supplied by the existing video playback dependency.
// ignore: depend_on_referenced_packages
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../core/api/music_api.dart';
import '../../core/api/music_social_api.dart';
import '../../core/models/playlist.dart';
import '../../core/services/floating_lyrics_service.dart';
import '../playlists/playlist_detail_view.dart';
import '../settings/floating_lyrics_view.dart';

import '../../core/api/user_api.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/config/app_config.dart';
import '../../core/config/audio_quality_policy.dart';
import '../../core/models/song.dart';
import '../../core/player/lrc_parser.dart';
import '../../core/player/player_controller.dart';
import '../../core/player/playback_time.dart';
import '../../core/services/sleep_timer.dart';
import '../../core/services/cast_service.dart';
import '../../core/settings/settings_controller.dart';
import '../../core/settings/lyric_appearance.dart';
import '../../widgets/async_cover.dart';
import '../../widgets/glass.dart';
import '../../widgets/record_sleeve.dart';
import '../../widgets/system_chrome.dart';
import '../../widgets/tunefree_glyphs.dart';
import '../../widgets/playback_mode_button.dart';
import '../profile/login_view.dart';
import '../profile/profile_view.dart';
import '../search/artist_names_link.dart';
import '../settings/lyric_settings_view.dart';
import '../../widgets/song_action_menu.dart';
import '../../widgets/song_favorite_button.dart';
import 'queue_view.dart';
import 'karaoke_lyric_text.dart';
import 'reference_player_effects.dart';
import 'spectrum_player_view.dart';
import 'sleep_timer_dialog.dart';
import 'player_sheet.dart';
import 'player_skin_stage.dart';
import 'poster_lyric_stage.dart';
import 'equalizer_view.dart';
import 'lyrics_share_card.dart';
import '../../widgets/replica_chrome.dart';
import '../roaming/roaming_view.dart';
import '../../core/player/roaming_controller.dart';
import '../../core/settings/player_appearance.dart';

part 'android_player_panels.dart';
part 'desktop_full_player.dart';
part 'desktop_player_panels.dart';

enum _PlayerPane { lyrics, queue }

/// Full-screen player route with the same bottom-sheet-like motion used by
/// the mobile player. Popping this route automatically runs the reverse
/// transition, so the player returns along the path it entered.
Route<void> buildPlayerRoute({required bool reducedMotion}) {
  return PageRouteBuilder<void>(
    // The desktop backdrop completely covers the shell. Retire the mini
    // player from hit testing and accessibility when the fade completes.
    opaque: defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.windows,
    barrierColor: Colors.transparent,
    transitionDuration: reducedMotion ? Duration.zero : Motion.slow,
    reverseTransitionDuration: reducedMotion ? Duration.zero : Motion.slow,
    pageBuilder: (context, animation, secondaryAnimation) => const PlayerView(),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (reducedMotion) return child;
      final platform = Theme.of(context).platform;
      if (platform == TargetPlatform.macOS ||
          platform == TargetPlatform.windows) {
        return FadeTransition(
          opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)),
          child: child,
        );
      }
      return _PlayerRouteTransition(animation: animation, child: child);
    },
  );
}

class _PlayerRouteProgress extends InheritedWidget {
  const _PlayerRouteProgress({required this.progress, required super.child});
  final Animation<double> progress;
  @override
  bool updateShouldNotify(_PlayerRouteProgress oldWidget) =>
      progress != oldWidget.progress;
}

class _PlayerRouteTransition extends StatefulWidget {
  const _PlayerRouteTransition({required this.animation, required this.child});
  final Animation<double> animation;
  final Widget child;
  @override
  State<_PlayerRouteTransition> createState() => _PlayerRouteTransitionState();
}

class _PlayerRouteTransitionState extends State<_PlayerRouteTransition> {
  late final CurvedAnimation _progress = CurvedAnimation(
    parent: widget.animation,
    curve: Motion.responsive,
    reverseCurve: Curves.easeInCubic,
  );
  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _PlayerRouteProgress(
        progress: _progress,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 1), end: Offset.zero)
              .animate(_progress),
          child: widget.child,
        ),
      );
}

/// 全屏播放页：左侧封面与播放控制，右侧歌词/队列原位切换。
class PlayerView extends StatefulWidget {
  const PlayerView({super.key});

  @override
  State<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends State<PlayerView>
    with SingleTickerProviderStateMixin {
  _PlayerPane _pane = _PlayerPane.lyrics;
  late final AnimationController _dismissOffset;
  bool _draggingToDismiss = false;
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _dismissOffset = AnimationController(vsync: this);
  }

  @override
  void dispose() {
    _dismissOffset.dispose();
    super.dispose();
  }

  void _startDismissDrag(DragStartDetails details) {
    if (_dismissing || !Navigator.of(context).canPop()) return;
    _dismissOffset.stop();
    _draggingToDismiss = true;
  }

  void _updateDismissDrag(DragUpdateDetails details) {
    if (!_draggingToDismiss) return;
    final height = MediaQuery.sizeOf(context).height;
    if (height <= 0) return;
    _dismissOffset.value =
        (_dismissOffset.value + (details.primaryDelta ?? 0) / height)
            .clamp(0.0, 1.0)
            .toDouble();
  }

  void _endDismissDrag(DragEndDetails details) {
    if (!_draggingToDismiss) return;
    _draggingToDismiss = false;
    final distance = _dismissOffset.value * MediaQuery.sizeOf(context).height;
    final shouldDismiss = _dismissOffset.value >= 0.18 ||
        (distance >= 24 && (details.primaryVelocity ?? 0) >= 850);
    if (shouldDismiss) {
      _dismissing = true;
      Navigator.of(context).maybePop().then((popped) {
        if (!mounted || popped) return;
        _dismissing = false;
        _returnFromDismissDrag();
      });
    } else {
      _returnFromDismissDrag();
    }
  }

  void _returnFromDismissDrag() {
    _draggingToDismiss = false;
    _dismissOffset.animateTo(
      0,
      duration: PlatformMotion.duration(context, Motion.normal),
      curve: Motion.standard,
    );
  }

  @override
  Widget build(BuildContext context) {
    final current =
        context.select<PlayerController, Song?>((player) => player.current);
    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.macOS ||
        platform == TargetPlatform.windows) {
      return _DesktopFullPlayer(
        song: current,
        pane: _pane,
        onPaneChanged: (pane) => setState(() => _pane = pane),
      );
    }
    if (current == null) {
      return const Scaffold(body: Center(child: Text('暂无播放')));
    }
    return LayoutBuilder(
      builder: (context, constraints) => _buildPlayerSurface(
        context,
        current,
        wide: constraints.maxWidth >= GBreakpoints.sidebar &&
            constraints.maxHeight >= 600,
      ),
    );
  }

  Widget _buildPlayerSurface(
    BuildContext context,
    Song current, {
    required bool wide,
  }) {
    final content = Scaffold(
      backgroundColor:
          wide ? null : Theme.of(context).colorScheme.surfaceContainerLowest,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (wide) _AmbientBackground(coverUrl: current.album.picUrl),
          SafeArea(
            top: wide && Theme.of(context).platform != TargetPlatform.macOS,
            bottom: wide,
            child: wide
                ? Column(
                    children: [
                      const _TopBar(),
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(
                              flex: 9,
                              child: _CoverAndControls(
                                song: current,
                                pane: _pane,
                                onPaneChanged: (pane) {
                                  setState(() => _pane = pane);
                                },
                              ),
                            ),
                            Expanded(
                              flex: 11,
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(8, 8, 34, 26),
                                child: AnimatedSwitcher(
                                  duration: PlatformMotion.duration(
                                    context,
                                    Motion.normal,
                                  ),
                                  child: _pane == _PlayerPane.lyrics
                                      ? const _SelectedLyricView(
                                          key: ValueKey('lyrics'),
                                        )
                                      : const _InlineQueueView(
                                          key: ValueKey('queue'),
                                        ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : ChangeNotifierProvider.value(
                    value: PlayerLyrics.forSong(current),
                    child: _MobilePlayer(
                      song: current,
                      onDismissDragStart: _startDismissDrag,
                      onDismissDragUpdate: _updateDismissDrag,
                      onDismissDragEnd: _endDismissDrag,
                      onDismissDragCancel: _returnFromDismissDrag,
                    )),
          ),
        ],
      ),
    );
    if (wide) return content;
    final routeProgress = context
        .dependOnInheritedWidgetOfExactType<_PlayerRouteProgress>()
        ?.progress;
    return AnimatedBuilder(
      animation: Listenable.merge(
          [_dismissOffset, if (routeProgress != null) routeProgress]),
      child: content,
      builder: (context, child) => Transform.translate(
        key: const ValueKey('player-dismiss-surface'),
        offset: Offset(
          0,
          // Hand the drag to the route's reverse transition. Both transforms
          // together travel only the remaining distance to the screen edge.
          _dismissOffset.value *
              (routeProgress?.value ?? 1) *
              MediaQuery.sizeOf(context).height,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(
              math
                  .max(_dismissOffset.value * 160,
                      (1 - (routeProgress?.value ?? 1)) * 24)
                  .clamp(0.0, 24.0)
                  .toDouble(),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _SelectedLyricView extends StatelessWidget {
  const _SelectedLyricView({super.key});

  @override
  Widget build(BuildContext context) {
    final lyric =
        context.select<PlayerController, String>((player) => player.lyric);
    return _LyricView(lrc: lyric);
  }
}

/// 氛围背景：模糊封面 + 深色/浅色蒙层 + 顶部品牌渐变
class _AmbientBackground extends StatelessWidget {
  const _AmbientBackground({
    required this.coverUrl,
  });

  final String? coverUrl;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 模糊封面铺底
          ClipRect(
            child: Transform.scale(
              scale: 1.08,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: 70,
                  sigmaY: 70,
                ),
                child: AsyncCover(
                  url: coverUrl,
                  size: double.infinity,
                  radius: 0,
                  memCacheWidth: 256,
                  memCacheHeight: 256,
                ),
              ),
            ),
          ),
          // 蒙层：保证文字可读
          ColoredBox(
            color: dark
                ? Colors.black.withValues(alpha: 0.68)
                : Colors.white.withValues(alpha: 0.82),
          ),
          // 封面主色渐变过渡（对标 TuneFreeNext 的 DynamicArtworkController）。
          ValueListenableBuilder<Color>(
            valueListenable: context.read<PlayerController>().artworkColor,
            builder: (context, tint, _) => AnimatedContainer(
              duration: const Duration(milliseconds: 650),
              curve: Curves.easeInOutCubic,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    tint.withValues(alpha: dark ? 0.22 : 0.10),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          // 顶部品牌渐变氛围
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  scheme.primary.withValues(alpha: dark ? 0.20 : 0.10),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 顶部栏仅保留关闭按钮，让内容和原生红绿灯共享顶边。
class _TopBar extends StatelessWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context) {
    return GToolbar(
      actions: [
        GToolbarButton(
          icon: Icons.close_rounded,
          tooltip: '关闭播放器',
          onTap: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }
}

/// A tonal mobile player with a quiet transport and an expanded reading pane.
class _MobilePlayer extends StatefulWidget {
  const _MobilePlayer({
    required this.song,
    required this.onDismissDragStart,
    required this.onDismissDragUpdate,
    required this.onDismissDragEnd,
    required this.onDismissDragCancel,
  });

  final Song song;
  final GestureDragStartCallback onDismissDragStart;
  final GestureDragUpdateCallback onDismissDragUpdate;
  final GestureDragEndCallback onDismissDragEnd;
  final VoidCallback onDismissDragCancel;

  @override
  State<_MobilePlayer> createState() => _MobilePlayerState();
}

class _MobilePlayerState extends State<_MobilePlayer>
    with SingleTickerProviderStateMixin {
  final _pageController = PageController();
  final _castService = CastService();
  final _pagesKey = GlobalKey();
  final _controlsKey = GlobalKey();
  int _page = 0;
  bool _queueVisible = false;
  late final AnimationController _lyricsTransition;
  late final Animation<double> _controlsVisibility;
  bool _addingPlaylist = false;

  @override
  void initState() {
    super.initState();
    _lyricsTransition = AnimationController(vsync: this, duration: Motion.tab);
    _controlsVisibility = ReverseAnimation(
      _lyricsTransition.drive(CurveTween(curve: Motion.responsive)),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _display.setAwake(Provider.of<SettingsController>(context).keepPlayerAwake);
    if (MediaQuery.disableAnimationsOf(context)) {
      _lyricsTransition.value = _page.toDouble();
    }
  }

  /// 动态皮肤底部被播放控件遮挡的高度（逻辑像素）。
  ///
  /// 渲染器按 insets 把歌词舞台限制在顶栏与控件之间，取控件实测高度可避免
  /// 歌词被控件压住；数值稳定后不再 setState，不会造成重复布局。
  double _stageBottomInset = 0;

  void _scheduleStageMeasure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _controlsKey.currentContext;
      if (ctx == null) return;
      final box = ctx.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      // 控件底边缘到屏幕底之间还有系统手势区，皮肤 WebView 铺满整页，
      // 因此底部内缩要把这段安全区一并算进去。
      final height =
          box.size.height + MediaQuery.paddingOf(context).bottom + 20;
      if ((height - _stageBottomInset).abs() >= 1) {
        setState(() => _stageBottomInset = height);
      }
    });
  }

  @override
  void didUpdateWidget(covariant _MobilePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.id != widget.song.id ||
        oldWidget.song.source != widget.song.source) {
      _page = 0;
      _lyricsTransition.value = 0;
      if (_pageController.hasClients) _pageController.jumpToPage(0);
    }
  }

  @override
  void dispose() {
    _display.restore();
    _lyricsTransition.dispose();
    _pageController.dispose();
    _castService.dispose();
    super.dispose();
  }

  void _showPage(int page) {
    if (_queueVisible) setState(() => _queueVisible = false);
    if (!_pageController.hasClients ||
        ((_pageController.page ?? 0) - page).abs() < .001) {
      return;
    }
    final duration = PlatformMotion.duration(context, Motion.tab);
    if (duration == Duration.zero) {
      _pageController.jumpToPage(page);
    } else {
      _pageController.animateToPage(page,
          duration: duration, curve: Motion.responsive);
    }
  }

  void _pageChanged(int page) {
    setState(() {
      _page = page;
      _queueVisible = false;
    });
    final duration = PlatformMotion.duration(context, Motion.tab);
    if (duration == Duration.zero) {
      _lyricsTransition.value = page.toDouble();
    } else {
      _lyricsTransition.animateTo(page.toDouble(), duration: duration);
    }
  }

  @override
  Widget build(BuildContext context) {
    final original = Theme.of(context);
    final skin =
        context.select<SettingsController, PlayerSkin>((s) => s.playerSkin);
    final lightCover = original.brightness == Brightness.light &&
        skin == PlayerSkin.classic &&
        _page == 0;
    final theme = lightCover
        ? original
        : original.copyWith(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: Colors.black,
            colorScheme: original.colorScheme.copyWith(
              brightness: Brightness.dark,
              surface: const Color(0xff16191e),
              onSurface: const Color(0xfff3f5fa),
              onSurfaceVariant: const Color(0xffc1ccd8),
              primary: const Color(0xffc5dcee),
            ),
          );
    final edits = context.watch<PlayerLyrics>();
    final state = context.select<PlayerController, (String, String?)>(
      (player) => (edits.candidate ?? player.lyric, player.error),
    );
    final systemBackground = lightCover
        ? original.colorScheme.surfaceContainerLowest
        : const Color(0xff1f222e);
    return GStatusBarRegion(
      background: systemBackground,
      child: Theme(
          data: theme,
          child: Builder(builder: (context) {
            final lyrics = _page == 1;
            final queue = _queueVisible && !lyrics;
            final android = PlatformMotion.isAndroid(context);
            final skin = context
                .select<SettingsController, PlayerSkin>((s) => s.playerSkin);
            final dynamicStage =
                skin != PlayerSkin.classic && skin != PlayerSkin.poster;
            if (!lyrics && dynamicStage) _scheduleStageMeasure();
            return PopScope<void>(
              canPop: !lyrics && !queue,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop && lyrics) _showPage(0);
                if (!didPop && queue) setState(() => _queueVisible = false);
              },
              child: Stack(fit: StackFit.expand, children: [
                if (lightCover)
                  _AmbientBackground(coverUrl: widget.song.album.picUrl)
                else
                  ReferenceArtworkBackground(
                      coverUrl: widget.song.album.picUrl,
                      androidPoster:
                          android && skin == PlayerSkin.poster && !queue,
                      showingLyrics: lyrics,
                      poster: android && (lyrics || queue) ||
                          skin == PlayerSkin.poster && !lyrics),
                if (dynamicStage)
                  // Keep one renderer alive while lyrics slide over it. Its sky
                  // fills the page; only the lyric composition uses safe insets.
                  LayoutBuilder(builder: (context, box) {
                    final wide =
                        box.maxWidth >= 600 && box.maxWidth > box.maxHeight;
                    final padding = MediaQuery.paddingOf(context);
                    return Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: wide ? box.maxWidth / 2 : box.maxWidth,
                        height: box.maxHeight,
                        child: FadeTransition(
                          opacity: _controlsVisibility,
                          child: IgnorePointer(
                            ignoring: lyrics,
                            child: ExcludeSemantics(
                              excluding: lyrics,
                              child: ClipRect(
                                child: Stack(fit: StackFit.expand, children: [
                                  PlayerSkinStage(
                                    key: ValueKey('player-stage-${skin.name}'),
                                    song: widget.song,
                                    skin: skin,
                                    lrc: state.$1,
                                    visible: !lyrics,
                                    topInset: padding.top + (android ? 31 : 48),
                                    bottomInset: wide
                                        ? padding.bottom + 16
                                        : _stageBottomInset,
                                    onLyrics: () => _showPage(1),
                                  ),
                                  if (!android)
                                    const Positioned(
                                      left: 0,
                                      right: 0,
                                      top: 0,
                                      height: 150,
                                      child: IgnorePointer(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [
                                                Color(0x9910101c),
                                                Color(0x0010101c)
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (!wide)
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 0,
                                      height: math.min(box.maxHeight,
                                          _stageBottomInset + 110),
                                      child: const IgnorePointer(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              stops: [0, .32, 1],
                                              colors: [
                                                Color(0x0010101c),
                                                Color(0xe610101c),
                                                Color(0xfa10101c)
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ]),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                if (android)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: GStatusBarBackdrop(
                      background: systemBackground,
                      height: topSystemInset(context),
                      artwork: 1,
                      blur: false,
                      fade: 70,
                    ),
                  ),
                SafeArea(child: LayoutBuilder(builder: (context, constraints) {
                  final compact =
                      constraints.maxHeight < 680 || constraints.maxWidth < 360;
                  final landscape = constraints.maxWidth >= 600 &&
                      constraints.maxWidth > constraints.maxHeight;
                  final pages = PageView(
                    key: _pagesKey,
                    controller: _pageController,
                    physics: const BouncingScrollPhysics(),
                    onPageChanged: _pageChanged,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onVerticalDragStart:
                            lyrics ? null : widget.onDismissDragStart,
                        onVerticalDragUpdate:
                            lyrics ? null : widget.onDismissDragUpdate,
                        onVerticalDragEnd:
                            lyrics ? null : widget.onDismissDragEnd,
                        onVerticalDragCancel:
                            lyrics ? null : widget.onDismissDragCancel,
                        child: skin == PlayerSkin.classic
                            ? _MobileCoverStage(
                                key: ValueKey(
                                    'mobile-cover-${widget.song.source}:${widget.song.id}'),
                                song: widget.song)
                            : dynamicStage
                                // The persistent stage below owns rendering; this page
                                // owns taps and horizontal navigation only.
                                ? Semantics(
                                    button: true,
                                    label: '打开完整歌词',
                                    child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _showPage(1)))
                                : PlayerSkinStage(
                                    song: widget.song,
                                    skin: skin,
                                    visible: !lyrics,
                                    lrc: state.$1,
                                    onLyrics: () => _showPage(1)),
                      ),
                      _LyricView(
                          key: ValueKey(
                              'mobile-lyrics-${widget.song.source}:${widget.song.id}'),
                          lrc: state.$1,
                          immersive: true,
                          compact: compact),
                    ],
                  );
                  final controls = SingleChildScrollView(
                    key: _controlsKey,
                    primary: false,
                    child: _MobileControls(
                        song: widget.song,
                        skin: skin,
                        lrc: state.$1,
                        error: state.$2,
                        compact: compact || skin != PlayerSkin.classic,
                        onMore: _showMore,
                        onLyrics: () => _showPage(1),
                        queueVisible: queue,
                        onQueue: android &&
                                constraints.maxHeight >= 560 &&
                                MediaQuery.textScalerOf(context).scale(14) <=
                                    19.6 &&
                                !landscape
                            ? () => setState(() => _queueVisible = !queue)
                            : () => showQueueSheet(context),
                        onDevice: _showDevice),
                  );
                  final topBar = _MobilePlayerTopBar(
                      song: widget.song,
                      showingLyrics: lyrics || queue,
                      showingQueue: queue,
                      onShowCover: () => _showPage(0));
                  final headerDuration =
                      PlatformMotion.duration(context, Motion.tab);
                  return Column(children: [
                    GestureDetector(
                      key: const ValueKey('mobile-player-dismiss-region'),
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragStart:
                          lyrics ? null : widget.onDismissDragStart,
                      onVerticalDragUpdate:
                          lyrics ? null : widget.onDismissDragUpdate,
                      onVerticalDragEnd:
                          lyrics ? null : widget.onDismissDragEnd,
                      onVerticalDragCancel:
                          lyrics ? null : widget.onDismissDragCancel,
                      child: headerDuration == Duration.zero
                          ? topBar
                          : AnimatedSize(
                              duration: headerDuration,
                              curve: Motion.responsive,
                              alignment: Alignment.topCenter,
                              child: topBar,
                            ),
                    ),
                    Expanded(
                        child: landscape && !lyrics
                            ? Row(children: [
                                Expanded(
                                    child: queue
                                        ? const PlaybackQueuePage(
                                            embedded: true)
                                        : pages),
                                Expanded(child: controls)
                              ])
                            : LayoutBuilder(
                                builder: (context, body) => Column(children: [
                                      Expanded(
                                          child: queue
                                              ? const PlaybackQueuePage(
                                                  embedded: true)
                                              : pages),
                                      SizeTransition(
                                        sizeFactor: _controlsVisibility,
                                        alignment:
                                            AlignmentDirectional.bottomStart,
                                        child: FadeTransition(
                                          opacity: _controlsVisibility,
                                          child: IgnorePointer(
                                            ignoring: lyrics,
                                            child: ExcludeSemantics(
                                              excluding: lyrics,
                                              child: ExcludeFocus(
                                                excluding: lyrics,
                                                child: TickerMode(
                                                  enabled: !lyrics,
                                                  child: ConstrainedBox(
                                                      constraints: BoxConstraints(
                                                          maxHeight: math.max(
                                                              180,
                                                              body.maxHeight -
                                                                  80)),
                                                      child: controls),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ]))),
                  ]);
                })),
              ]),
            );
          })),
    );
  }

  Future<void> _addPlaylist() async {
    if (_addingPlaylist) return;
    _addingPlaylist = true;
    try {
      await showAddSongToPlaylist(context, song: widget.song);
    } finally {
      _addingPlaylist = false;
    }
  }

  Future<void> _showDevice() async {
    await _castService.showDevicePicker();
    if (mounted && _castService.message.isNotEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(_castService.message)));
    }
  }

  final _display = _PlayerDisplay();

  Future<void> _showMore() async {
    final player = context.read<PlayerController>();
    final settings = context.read<SettingsController>();
    final android = PlatformMotion.isAndroid(context);
    final hasRoaming = context.read<RoamingController?>() != null;
    final overlayContext = Navigator.of(context, rootNavigator: true).context;
    var action = android
        ? await showPlayerSheet<String>(context,
            fraction: .805, builder: (_) => const _MorePanel())
        : await showPlayerSheet<String>(
            overlayContext,
            fraction: .805,
            builder: (sheet) {
              Widget item(String value, IconData icon, String label,
                  {String? subtitle}) {
                return ListTile(
                  minTileHeight: 52,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  leading: Icon(icon, size: 23),
                  title: Text(label, style: const TextStyle(fontSize: 16)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (subtitle != null)
                      Text(subtitle,
                          style: const TextStyle(color: Colors.white60)),
                    const Icon(Icons.chevron_right_rounded, size: 20),
                  ]),
                  onTap: () => Navigator.of(sheet).pop(value),
                );
              }

              Widget section(String label) => Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(label,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: TypeScale.medium,
                              color: Theme.of(sheet)
                                  .colorScheme
                                  .onSurfaceVariant)),
                    ),
                  );

              return SafeArea(
                top: false,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(sheet).height * .84),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    MusicSheetHeader(
                      title: widget.song.name,
                      subtitle: widget.song.artistNames,
                      subtitleWidget: ArtistNamesLink(
                        artists: widget.song.artists,
                        source: widget.song.source,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      leading: AsyncCover(
                          url: widget.song.album.picUrl, size: 48, radius: 10),
                      closeLabel: '关闭播放菜单',
                    ),
                    const Divider(height: 1),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(bottom: 16),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            child: Row(children: [
                              for (final action in const [
                                (
                                  'playlist',
                                  Icons.playlist_add_rounded,
                                  '添加到歌单'
                                ),
                                ('song', Icons.download_rounded, '下载歌曲'),
                                ('sleep', Icons.timer_outlined, '睡眠定时'),
                              ])
                                Expanded(
                                    child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 4),
                                        child: Material(
                                            color: playerCardColor,
                                            borderRadius:
                                                BorderRadius.circular(16),
                                            child: InkWell(
                                                borderRadius:
                                                    BorderRadius.circular(16),
                                                onTap: () => Navigator.of(sheet)
                                                    .pop(action.$1),
                                                child: Padding(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        vertical: 12),
                                                    child: Column(children: [
                                                      Icon(action.$2),
                                                      const SizedBox(height: 6),
                                                      Text(action.$3,
                                                          style:
                                                              const TextStyle(
                                                                  fontSize: 13))
                                                    ])))))),
                            ]),
                          ),
                          section('播放设置'),
                          Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 18),
                              child: Material(
                                  color: playerCardColor,
                                  borderRadius: BorderRadius.circular(16),
                                  child: Column(children: [
                                    Selector<PlayerController, PlaybackMode>(
                                      selector: (_, player) =>
                                          player.playbackMode,
                                      builder: (_, mode, control) => ListTile(
                                        minTileHeight: 52,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                horizontal: 20),
                                        leading: Icon(mode.icon, size: 23),
                                        title: const Text('播放模式'),
                                        subtitle: Text(mode.label),
                                        trailing: control,
                                      ),
                                      child: const PlaybackModeButton(),
                                    ),
                                    item('speed', Icons.speed_rounded, '播放速度',
                                        subtitle: '${player.playbackSpeed}×'),
                                    item('eq', Icons.equalizer_rounded, '均衡器'),
                                    item(
                                        'skin', Icons.palette_outlined, '播放页皮肤',
                                        subtitle: settings.playerSkin.label),
                                    item('spectrum', Icons.graphic_eq_rounded,
                                        '频谱视图'),
                                    item('lyriccard', Icons.image_outlined,
                                        '歌词分享卡'),
                                    if (hasRoaming)
                                      item('roaming', Icons.auto_awesome,
                                          '音乐漫游'),
                                  ]))),
                          const Divider(height: 20, indent: 20, endIndent: 20),
                          section('歌曲与设备'),
                          Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 18),
                              child: Material(
                                  color: playerCardColor,
                                  borderRadius: BorderRadius.circular(16),
                                  child: Column(children: [
                                    item(
                                        'device',
                                        android
                                            ? Icons.speaker_group_outlined
                                            : Icons.airplay_rounded,
                                        android ? '蓝牙与投屏' : 'AirPlay 或蓝牙'),
                                    item('info', Icons.info_outline_rounded,
                                        '歌曲百科'),
                                  ]))),
                        ]),
                      ),
                    ),
                  ]),
                ),
              );
            },
          );
    if (mounted && action == 'audio') {
      action = await showPlayerSheet<String>(context,
          fraction: .72, builder: (_) => const _AudioPanel());
    }
    if (!mounted || action == null) return;
    switch (action) {
      case 'quality':
        await _showPlaybackQualitySheet(context);
      case 'lyrics':
        await showPlayerLyricSettings(context);
      case 'floating':
        await Navigator.of(context).push(
            buildAppRoute<void>(context, (_) => const FloatingLyricsView()));
      case 'artist':
        await openArtistInfo(context,
            artists: widget.song.artists, source: widget.song.source);
      case 'album':
        final song = widget.song;
        final album = song.album;
        await Navigator.of(context).push(buildAppRoute<void>(
            context,
            (_) => PlaylistDetailView(
                kind: PlaylistDetailKind.album,
                playlist: Playlist(
                    id: album.id,
                    name: album.name,
                    source: song.source,
                    coverUrl: album.picUrl),
                loader: () => MusicApi()
                    .getAlbumDetail(album.detailId, source: song.source))));
      case 'share':
        await _shareFromPlayer(context, widget.song);
      case 'lyriccard':
        await showLyricsShareCard(context,
            song: widget.song, lrc: player.lyric, position: player.position);
      case 'rotate':
        await _display.rotate(MediaQuery.orientationOf(context));
      case 'speed':
        const rates = SettingsController.playbackSpeeds;
        var rate = player.playbackSpeed;
        final chosen = await showPlayerSheet<double>(context,
            fraction: .345,
            title: '播放速度',
            closeLabel: '关闭速度选择',
            builder: (sheet) => StatefulBuilder(
                builder: (context, update) => ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        children: [
                          const Text('常用速度'),
                          const SizedBox(height: 12),
                          GridView.count(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              crossAxisCount: 4,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                              mainAxisExtent: 42,
                              children: [
                                for (final value in rates)
                                  FilledButton(
                                      style: FilledButton.styleFrom(
                                          padding: EdgeInsets.zero,
                                          backgroundColor: value == rate
                                              ? playerAccent
                                              : playerCardColor,
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12))),
                                      onPressed: () =>
                                          Navigator.pop(sheet, value),
                                      child: Text('$value×')),
                              ]),
                          const SizedBox(height: 16),
                          Material(
                              color: playerCardColor,
                              borderRadius: BorderRadius.circular(16),
                              child: Column(children: [
                                Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        16, 12, 16, 0),
                                    child: Row(children: [
                                      const Expanded(child: Text('调整速度')),
                                      Text('$rate×')
                                    ])),
                                Slider(
                                    min: rates.first,
                                    max: rates.last,
                                    value: rate
                                        .clamp(rates.first, rates.last)
                                        .toDouble(),
                                    thumbColor: Colors.white,
                                    onChanged: (v) => update(() => rate =
                                        rates.reduce((a, b) =>
                                            (a - v).abs() < (b - v).abs()
                                                ? a
                                                : b)),
                                    onChangeEnd: (_) =>
                                        Navigator.pop(sheet, rate)),
                              ])),
                        ])));
        if (chosen != null && mounted) {
          try {
            await player.setPlaybackSpeed(chosen);
          } catch (_) {
            if (mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('未能应用或保存播放速度')));
            }
          }
        }
      case 'roaming':
        await showMusicRoaming(context, openPlayer: false);
      case 'skin':
        await showPlayerSkins(context);
      case 'eq':
        await showEqualizer(context);
      case 'sleep':
        showReferenceSleepTimer(context);
      case 'spectrum':
        Navigator.of(context).push(
            buildAppRoute<void>(context, (_) => const SpectrumPlayerView()));
      case 'playlist':
        await _addPlaylist();
      case 'song':
        showSongActions(context,
            song: widget.song,
            queueIndex: player.queueIndex,
            downloadOnly: true);
      case 'device':
        await _showDevice();
      case 'info':
        final quality = player.effectiveQuality ??
            settings.qualityForSource(widget.song.source);
        _showSongInfoSheet(context, widget.song, quality);
    }
  }
}

class _MobilePlayerTopBar extends StatelessWidget {
  const _MobilePlayerTopBar(
      {required this.song,
      required this.showingLyrics,
      this.showingQueue = false,
      required this.onShowCover});
  final Song song;
  final bool showingLyrics;
  final bool showingQueue;
  final VoidCallback onShowCover;
  @override
  Widget build(BuildContext context) {
    if (!showingLyrics) {
      final scheme = Theme.of(context).colorScheme;
      final android = PlatformMotion.isAndroid(context);
      return SizedBox(
          height: android ? 31 : 48,
          child: Stack(children: [
            Positioned.fill(
                child: Tooltip(
              message: '收起播放器',
              child: Semantics(
                button: true,
                label: '收起播放器',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                            width: 32,
                            height: 4,
                            decoration: BoxDecoration(
                                color: scheme.onSurface.withValues(alpha: .34),
                                borderRadius: BorderRadius.circular(3))),
                      ]),
                ),
              ),
            )),
            Positioned(
              right: 12,
              top: 0,
              bottom: 0,
              child: IconButton(
                tooltip: '更换播放页皮肤',
                padding: EdgeInsets.zero,
                iconSize: 20,
                icon: const Icon(Icons.palette_outlined),
                onPressed: () => showPlayerSkins(context),
              ),
            ),
          ]));
    }
    if (PlatformMotion.isAndroid(context)) {
      final scheme = Theme.of(context).colorScheme;
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          height: 31,
          width: double.infinity,
          child: Tooltip(
            message: '返回封面',
            child: Semantics(
              button: true,
              label: '返回封面',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onShowCover,
                child: Center(
                  child: Container(
                    width: 32,
                    height: 4,
                    decoration: BoxDecoration(
                      color: scheme.onSurface.withValues(alpha: .34),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 7, 18, 12),
          child: Semantics(
            key: const ValueKey('lyric-title'),
            label: '${song.name}，${song.artistNames}',
            child: Row(children: [
              Tooltip(
                message: '通过封面返回',
                child: GPressScale(
                  key: const ValueKey('lyric-cover-return'),
                  scale: .92,
                  borderRadius: BorderRadius.circular(14),
                  onTap: onShowCover,
                  child: AsyncCover(
                      url: song.album.picUrl, size: 65.1, radius: 14),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(song.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface)),
                    const SizedBox(height: 5),
                    ArtistNamesLink(
                      artists: song.artists,
                      source: song.source,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ]);
    }
    return GToolbar(
      leading: GToolbarButton(
          icon: showingLyrics
              ? Icons.close_rounded
              : Icons.arrow_downward_rounded,
          tooltip: showingLyrics ? '返回封面' : '收起播放器',
          onTap: showingLyrics
              ? onShowCover
              : () => Navigator.of(context).maybePop()),
      title: SizedBox(
          key: ValueKey(showingLyrics ? 'lyric-spacer' : 'cover-title')),
      actions: [
        if (showingLyrics)
          Semantics(
              key: const ValueKey('lyric-title'),
              label: '${song.name}，${song.artistNames}',
              child: Tooltip(
                  message: '通过封面返回',
                  child: GPressScale(
                      key: const ValueKey('lyric-cover-return'),
                      scale: 0.92,
                      borderRadius: BorderRadius.circular(8),
                      onTap: onShowCover,
                      child: AsyncCover(
                          url: song.album.picUrl,
                          size: GToolbarButton.extent,
                          radius: 8))))
      ],
    );
  }
}

class _MobileCoverStage extends StatelessWidget {
  const _MobileCoverStage({super.key, required this.song});
  final Song song;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final size = math.max(
          0.0,
          math.min(math.min(constraints.maxWidth - 48, 420.0),
              constraints.maxHeight - 16));
      final android = PlatformMotion.isAndroid(context);
      final coverSize = android
          ? math.max(0.0,
              math.min(constraints.maxWidth / 1.23, constraints.maxHeight - 16))
          : size;
      final artwork = AnimatedSongArtwork(song: song, size: coverSize);
      final cover = RepaintBoundary(
        child: android
            ? DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withValues(alpha: .20),
                        blurRadius: 14,
                        offset: const Offset(0, 6)),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: Colors.white.withValues(alpha: .22),
                          width: .7),
                    ),
                    child: artwork,
                  ),
                ),
              )
            : artwork,
      );
      return Center(
        child: android ? RecordSleeve(size: coverSize, cover: cover) : cover,
      );
    });
  }
}

class _MobileControls extends StatelessWidget {
  const _MobileControls(
      {required this.song,
      required this.skin,
      required this.lrc,
      required this.error,
      required this.compact,
      required this.onMore,
      required this.onLyrics,
      required this.onDevice,
      required this.onQueue,
      this.queueVisible = false});
  final Song song;
  final PlayerSkin skin;
  final String lrc;
  final String? error;
  final bool compact;
  final VoidCallback onMore, onLyrics, onDevice;
  final VoidCallback onQueue;
  final bool queueVisible;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final android = PlatformMotion.isAndroid(context);
    final state = context.select<PlayerController, (bool, bool, String?)>(
        (p) => (p.playing, p.loading, p.effectiveQuality));
    final requested = context.select<SettingsController, String>(
        (s) => s.qualityForSource(song.source));
    return Center(
        child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 500),
      child: Padding(
        padding: EdgeInsets.fromLTRB(android ? 25.4 : 28, compact ? 0 : 16,
            android ? 25.4 : 28, compact ? 0 : 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (error != null)
            _PlaybackErrorBanner(
                message: error!,
                actionLabel: _playbackActionLabel(player),
                onAction: () => _handlePlaybackError(context, player)),
          if (skin == PlayerSkin.poster || queueVisible)
            _PosterNextLine(
                song: song,
                lrc: lrc,
                onMore: onMore,
                androidPoster: android && !queueVisible)
          else
            _MobileSongSummary(song: song, compact: compact, onMore: onMore),
          SizedBox(height: compact ? 2 : 18),
          _MobileProgressRow(
              key: ValueKey((song.source, song.id)),
              qualityLabel: _mobileQualityLabel(state.$3 ?? requested),
              qualityId: state.$3 ?? requested,
              compact: compact,
              onQualityTap: () => _showPlaybackQualitySheet(context)),
          Padding(
            padding: EdgeInsets.symmetric(vertical: compact ? 0 : 8),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _ImmersiveIconButton(
                      icon: android
                          ? CupertinoIcons.backward_fill
                          : CupertinoIcons.backward_end_fill,
                      tooltip: '上一首',
                      size: android ? 32.5 : 28,
                      buttonSize: android ? 57.7 : 56,
                      onTap: player.previous),
                  _PlayPauseButton(
                      playing: state.$1,
                      loading: state.$2,
                      onTap: player.togglePlay,
                      useAccent: PlatformMotion.isAndroid(context) &&
                              skin == PlayerSkin.classic ||
                          Theme.of(context).brightness == Brightness.light,
                      large: true,
                      compact: compact),
                  _ImmersiveIconButton(
                      icon: android
                          ? CupertinoIcons.forward_fill
                          : CupertinoIcons.forward_end_fill,
                      tooltip: '下一首',
                      size: android ? 32.5 : 28,
                      buttonSize: android ? 57.7 : 56,
                      onTap: player.next),
                ]),
          ),
          if (android) ...[
            const SizedBox(height: .2),
            const _MobileVolumeBar(),
            const SizedBox(height: 1.7),
          ] else
            SizedBox(height: compact ? 6 : 12),
          _PlayerUtilityTray(children: [
            _PlayerUtilityAction(
                icon: android
                    ? CupertinoIcons.chat_bubble_text
                    : Icons.lyrics_outlined,
                iconWidget:
                    android ? const LyricQuoteBubbleGlyph(size: 24) : null,
                label: '歌词',
                compact: compact,
                tooltip: android ? '显示歌词' : '查看歌词',
                onTap: onLyrics),
            _PlayerUtilityAction(
                icon: Icons.airplay_rounded,
                iconWidget: android ? const AudioOutputGlyph(size: 24) : null,
                label: '设备',
                compact: compact,
                tooltip: android ? '音频输出' : '播放设备',
                onTap: onDevice),
            _PlayerUtilityAction(
                icon: CupertinoIcons.list_bullet,
                label: '队列',
                compact: compact,
                tooltip: queueVisible ? '关闭播放队列' : '播放队列',
                selected: queueVisible,
                onTap: onQueue),
          ]),
        ]),
      ),
    ));
  }
}

class _PlayerUtilityTray extends StatelessWidget {
  const _PlayerUtilityTray({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!PlatformMotion.isAndroid(context)) {
      return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: children);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: SizedBox(
          width: 184.6,
          child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: children)),
    );
  }
}

class _PlayerUtilityAction extends StatelessWidget {
  const _PlayerUtilityAction({
    required this.icon,
    this.iconWidget,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.compact = false,
    this.selected = false,
  });

  final IconData icon;
  final Widget? iconWidget;
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final bool compact;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    if (PlatformMotion.isAndroid(context)) {
      final button = _ImmersiveIconButton(
          icon: icon,
          iconWidget: iconWidget,
          tooltip: tooltip,
          size: 24,
          buttonSize: 40,
          exactSize: true,
          color: selected ? Colors.black : null,
          onTap: onTap);
      return selected
          ? DecoratedBox(
              decoration: const BoxDecoration(
                  color: Colors.white, shape: BoxShape.circle),
              child: IconTheme(
                  data: const IconThemeData(color: Colors.black),
                  child: button))
          : button;
    }
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        onTap: onTap,
        excludeSemantics: true,
        child: GPressScale(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints:
                BoxConstraints(minWidth: 56, minHeight: compact ? 48 : 56),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: 8, vertical: compact ? 2 : 4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 21, color: color),
                SizedBox(height: compact ? 3 : 5),
                Text(label, style: TextStyle(fontSize: 11, color: color)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _MobileVolumeBar extends StatefulWidget {
  const _MobileVolumeBar({this.desktop = false});

  final bool desktop;

  @override
  State<_MobileVolumeBar> createState() => _MobileVolumeBarState();
}

class _MobileVolumeBarState extends State<_MobileVolumeBar> {
  int _changeGeneration = 0;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final value = context
        .select<PlayerController, double>((p) => p.volume)
        .clamp(0.0, 1.0);
    final scheme = Theme.of(context).colorScheme;
    Future<void> change(double volume) async {
      final generation = ++_changeGeneration;
      try {
        await player.setVolume(volume.clamp(0.0, 1.0));
      } catch (_) {
        if (!context.mounted || generation != _changeGeneration) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('暂时无法调整音量，请重试')));
      }
    }

    return Semantics(
      key: ValueKey(
          widget.desktop ? 'desktop-player-volume' : 'mobile-player-volume'),
      slider: true,
      label: '${(value * 100).round()}%, 播放器音量',
      onIncrease: value < 1 ? () => change(value + .05) : null,
      onDecrease: value > 0 ? () => change(value - .05) : null,
      excludeSemantics: true,
      child: SizedBox(
        height: widget.desktop ? 32 : 38,
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            // Material adds 2 to the painted active track.
            trackHeight: widget.desktop ? 3 : 3.5,
            trackShape:
                widget.desktop ? const RoundedRectSliderTrackShape() : null,
            activeTrackColor:
                widget.desktop ? Colors.white70 : scheme.onSurface,
            inactiveTrackColor: scheme.onSurface.withValues(alpha: .26),
            thumbColor: scheme.onSurface,
            thumbShape: widget.desktop
                ? SliderComponentShape.noThumb
                : const RoundSliderThumbShape(enabledThumbRadius: 4),
            overlayShape: SliderComponentShape.noOverlay,
          ),
          child: Row(children: [
            Icon(CupertinoIcons.speaker_fill,
                size: widget.desktop ? 14 : 18, color: scheme.onSurfaceVariant),
            SizedBox(width: widget.desktop ? 9 : 8),
            Expanded(
                child: Slider(
                    value: value, padding: EdgeInsets.zero, onChanged: change)),
            SizedBox(width: widget.desktop ? 10 : 8),
            Icon(CupertinoIcons.speaker_3_fill,
                size: widget.desktop ? 17 : 20, color: scheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

class _MobileSongSummary extends StatelessWidget {
  const _MobileSongSummary(
      {required this.song, required this.compact, required this.onMore});
  final Song song;
  final bool compact;
  final VoidCallback onMore;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(children: [
      Expanded(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            Text(song.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.left,
                style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: compact ? 20 : 24,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -.4,
                    height: 1.2)),
            const SizedBox(height: 5),
            Semantics(
                button: true,
                excludeSemantics: true,
                label: '查看${song.artistNames}的歌手信息',
                onTap: () => openArtistInfo(context,
                    artists: song.artists, source: song.source),
                child: ArtistNamesLink(
                    artists: song.artists,
                    source: song.source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.left,
                    style: TextStyle(
                        color: scheme.onSurfaceVariant, fontSize: 15))),
          ])),
      _FavoriteBtn(song: song),
      const SizedBox(width: 6),
      DecoratedBox(
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.onSurface.withValues(alpha: .06)),
          child: _ImmersiveIconButton(
              icon: Icons.more_horiz_rounded, tooltip: '更多', onTap: onMore)),
    ]);
  }
}

class _PosterNextLine extends StatefulWidget {
  const _PosterNextLine(
      {required this.song,
      required this.lrc,
      required this.androidPoster,
      required this.onMore});
  final bool androidPoster;
  final Song song;
  final String lrc;
  final VoidCallback onMore;
  @override
  State<_PosterNextLine> createState() => _PosterNextLineState();
}

class _PosterNextLineState extends State<_PosterNextLine> {
  late List<LrcLine> _lines = _parse();
  List<LrcLine> _parse() =>
      context.read<PlayerLyrics?>()?.adjust(widget.androidPoster
          ? posterLines(widget.lrc)
          : parseLrc(widget.lrc)) ??
      parseLrc(widget.lrc);
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Provider.of<PlayerLyrics?>(context);
    _lines = _parse();
  }

  @override
  void didUpdateWidget(covariant _PosterNextLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lrc != widget.lrc ||
        oldWidget.androidPoster != widget.androidPoster) {
      _lines = _parse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    return Row(children: [
      Expanded(
          child: StreamBuilder<Duration>(
              stream: player.positionStream,
              initialData: player.position,
              builder: (context, snapshot) {
                final time = snapshot.data ?? player.position;
                final next = widget.androidPoster
                    ? _lines.elementAtOrNull(posterLineIndex(_lines, time) + 1)
                    : _lines
                        .where((line) =>
                            line.time > time && line.text.trim().isNotEmpty)
                        .firstOrNull;
                if (widget.androidPoster && next == null) {
                  return const SizedBox(height: 48);
                }
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(next == null ? widget.song.artistNames : '下一句',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 12)),
                      const SizedBox(height: 3),
                      Text(next?.text ?? widget.song.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w600)),
                    ]);
              })),
      _FavoriteBtn(song: widget.song),
      const SizedBox(width: 6),
      DecoratedBox(
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: .14)),
          child: _ImmersiveIconButton(
              icon: Icons.more_horiz_rounded,
              tooltip: '更多',
              onTap: widget.onMore)),
    ]);
  }
}

Future<void> _showSongInfoSheet(
  BuildContext context,
  Song song,
  String quality,
) {
  return showPlayerSheet<void>(
    context,
    fraction: .717,
    builder: (sheetContext) => _SongInfoSheet(song: song, quality: quality),
  );
}

class _SongInfoSheet extends StatelessWidget {
  const _SongInfoSheet({required this.song, required this.quality});

  final Song song;
  final String quality;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '歌曲百科',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: TypeScale.bold,
                      ),
                    ),
                  ),
                  GIconButton(
                    icon: Icons.close_rounded,
                    tooltip: '关闭歌曲信息',
                    backgroundColor: Colors.transparent,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  AsyncCover(url: song.album.picUrl, size: 64, radius: 8),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: TypeScale.semibold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          song.artistNames,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _SongArtistsSection(song: song),
              const SizedBox(height: 10),
              Material(
                  color: playerCardColor,
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(children: [
                        _SongInfoRow(label: '专辑', value: song.album.name),
                        _SongInfoRow(
                            label: '音乐源', value: _sourceLabel(song.source)),
                        _SongInfoRow(
                          label: '时长',
                          value: _ProgressRow._fmt(
                            Duration(milliseconds: song.durationMs),
                          ),
                        ),
                        _SongInfoRow(
                            label: '当前音质', value: _mobileQualityLabel(quality)),
                      ]))),
            ],
          ),
        ),
      ),
    );
  }
}

class _SongArtistsSection extends StatelessWidget {
  const _SongArtistsSection({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final artists = song.artists.where((artist) {
      final name = artist.name.trim();
      return name.isNotEmpty && name != '未知' && name != '未知歌手';
    }).toList();
    if (artists.isEmpty) {
      return const _SongInfoRow(label: '歌手信息', value: '未知');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '歌手信息',
          style: TextStyle(
            fontSize: 13,
            fontWeight: TypeScale.semibold,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        for (var index = 0; index < artists.length; index++) ...[
          _SongArtistRow(song: song, artist: artists[index]),
          if (index != artists.length - 1) const SizedBox(height: 6),
        ],
      ],
    );
  }
}

class _SongArtistRow extends StatelessWidget {
  const _SongArtistRow({required this.song, required this.artist});

  final Song song;
  final Artist artist;

  @override
  Widget build(BuildContext context) {
    final artistId = artist.id == 0 ? null : '${artist.id}';
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          ClipOval(
            child: AsyncCover(url: artist.picUrl, size: 38, radius: 19),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ArtistNamesLink(
              artists: [artist],
              source: song.source,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: TypeScale.semibold,
              ),
            ),
          ),
          GIconButton(
            icon: Icons.arrow_forward_ios_rounded,
            tooltip: '查看${artist.name}的歌手资料',
            size: 14,
            padding: 9,
            backgroundColor: Colors.transparent,
            onTap: () => openArtistInfo(
              context,
              artists: [artist],
              source: song.source,
              artistId: artistId,
            ),
          ),
        ],
      ),
    );
  }
}

class _SongInfoRow extends StatelessWidget {
  const _SongInfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(
              label,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(child: Text(value.isEmpty ? '未知' : value)),
        ],
      ),
    );
  }
}

String _sourceLabel(String source) => switch (source.toLowerCase()) {
      'netease' => '网易云音乐',
      'qq' => 'QQ 音乐',
      'kugou' => '酷狗音乐',
      'kuwo' => '酷我音乐',
      _ => source,
    };

class _MobileProgressRow extends StatefulWidget {
  const _MobileProgressRow({
    super.key,
    required this.qualityLabel,
    required this.compact,
    required this.onQualityTap,
    this.qualityId = 'exhigh',
  });

  final String qualityLabel;
  final String qualityId;
  final bool compact;
  final VoidCallback onQualityTap;

  @override
  State<_MobileProgressRow> createState() => _MobileProgressRowState();
}

class _MobileProgressRowState extends State<_MobileProgressRow> {
  Duration? _previewPosition;

  @override
  Widget build(BuildContext context) {
    final duration =
        context.select<PlayerController, Duration?>((p) => p.duration);
    final player = context.read<PlayerController>();
    final scheme = Theme.of(context).colorScheme;
    final playing = context.select<PlayerController, bool>((p) => p.playing);
    final timeStyle = TextStyle(
      color: scheme.onSurfaceVariant,
      fontSize: 12,
      fontWeight: TypeScale.semibold,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return StreamBuilder<Duration>(
      stream: player.positionStream,
      initialData: player.position,
      builder: (context, snapshot) {
        final position = _previewPosition ?? snapshot.data ?? player.position;
        final total = duration ?? Duration.zero;
        final time = PlaybackTime(position: position, duration: duration);
        final android = PlatformMotion.isAndroid(context);
        return Column(
          children: [
            GProgressBar(
              position: snapshot.data ?? player.position,
              duration: total,
              bufferedPosition: player.bufferedPosition,
              onSeek: player.seek,
              onPreviewChanged: (value) =>
                  setState(() => _previewPosition = value),
              semanticLabel:
                  android ? '${time.elapsed}，总时长${time.total}, 播放进度' : '播放进度',
              height: 6,
              showThumb: android,
              trackColor:
                  android ? scheme.onSurface.withValues(alpha: .26) : null,
              thumbColor: android ? scheme.onSurface : null,
              touchTargetHeight: android ? 30 : null,
              wave: false,
              playing: playing,
              activeColor: scheme.onSurface,
            ),
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: ExcludeSemantics(
                            excluding: android,
                            child: Text(time.elapsed, style: timeStyle))),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Tooltip(
                    message: '切换音质',
                    child: Semantics(
                      button: true,
                      label: '切换音质，当前${widget.qualityLabel}',
                      onTap: widget.onQualityTap,
                      excludeSemantics: true,
                      child: GPressScale(
                        onTap: widget.onQualityTap,
                        child: SizedBox(
                          height: android ? 24 : 48,
                          child: Center(
                            child: android
                                ? QualityWaveBadge(
                                    key: const ValueKey('mobile-quality-pill'),
                                    quality: widget.qualityId,
                                    label: widget.qualityLabel,
                                    playing: playing,
                                  )
                                : Text(
                                    widget.qualityLabel,
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: timeStyle.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: ExcludeSemantics(
                            excluding: android,
                            child: Text(time.remaining, style: timeStyle))),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

String _mobileQualityLabel(String quality) => switch (quality) {
      'standard' => AppConfig.qualityLabels['standard']!,
      'lossless' => AppConfig.qualityLabels['lossless']!,
      'hires' => AppConfig.qualityLabels['hires']!,
      _ => '高清臻音',
    };

Future<void> _showPlaybackQualitySheet(BuildContext context) async {
  final settings = context.read<SettingsController>();
  final player = context.read<PlayerController>();
  final song = player.current;
  if (song == null) return;
  final source = song.source;
  final currentQuality = settings.qualityForSource(source);
  final selected = await showModalBottomSheet<String>(
    context: Navigator.of(context, rootNavigator: true).context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.44),
    sheetAnimationStyle: AnimationStyle(
      duration: PlatformMotion.duration(context, Motion.slow),
      reverseDuration: PlatformMotion.duration(context, Motion.normal),
    ),
    builder: (sheetContext) => _PlaybackQualitySheet(
      source: source,
      selected: normalizeQualityForSource(
        source,
        player.effectiveQuality ?? currentQuality,
      ),
    ),
  );
  if (selected == null || selected == currentQuality || !context.mounted) {
    return;
  }

  final position = player.position;
  final wasPlaying = player.playing;
  bool isCurrentSong() =>
      player.current?.id == song.id && player.current?.source == song.source;
  await settings.setQualityForSource(source, selected);
  if (!context.mounted || !isCurrentSong()) return;

  await player.retry();
  if (!context.mounted || !isCurrentSong()) return;
  if (player.error == null) {
    await player.seek(position);
    if (!context.mounted || !isCurrentSong()) return;
    if (!wasPlaying) await player.pause();
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          '已切换为 ${qualityLabelForSource(source, selected)}',
        ),
        duration: const Duration(milliseconds: 1400),
      ),
    );
}

class _PlaybackQualitySheet extends StatelessWidget {
  const _PlaybackQualitySheet({required this.source, required this.selected});

  final String source;
  final String selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              decoration: BoxDecoration(
                color: scheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            MusicSheetHeader(
              title: '播放音质',
              subtitle: '${sourceDisplayName(source)} · 当前歌曲',
              closeLabel: '关闭音质选择',
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final option in qualityOptionsForSource(source))
                    ListTile(
                      minTileHeight: 72,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 12),
                      leading: Icon(
                        option.id == 'hires'
                            ? Icons.graphic_eq_rounded
                            : option.id == 'lossless'
                                ? Icons.album_outlined
                                : Icons.music_note_rounded,
                        size: 23,
                        color: scheme.onSurfaceVariant,
                      ),
                      title: Text(option.label,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: option.id == selected
                                  ? TypeScale.semibold
                                  : TypeScale.regular)),
                      subtitle: Text(option.detail,
                          style: TextStyle(
                              fontSize: 12, color: scheme.onSurfaceVariant)),
                      trailing: option.id == selected
                          ? Icon(Icons.check_rounded, color: scheme.primary)
                          : null,
                      onTap: () => Navigator.of(context).pop(option.id),
                    ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _ImmersiveIconButton extends StatelessWidget {
  const _ImmersiveIconButton({
    required this.icon,
    this.iconWidget,
    required this.tooltip,
    required this.onTap,
    this.size = 22,
    this.buttonSize = 46,
    this.exactSize = false,
    this.color,
  });

  final IconData icon;
  final Widget? iconWidget;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  final double buttonSize;
  final bool exactSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolvedColor =
        color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        onTap: onTap,
        excludeSemantics: true,
        child: GPressScale(
          onTap: onTap,
          scale: 0.92,
          borderRadius: BorderRadius.circular(RadiusToken.pill),
          feedbackColor:
              Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08),
          child: SizedBox(
            width: exactSize
                ? buttonSize
                : math.max(
                    PlatformMotion.isAndroid(context) ? 48 : 44, buttonSize),
            height: exactSize
                ? buttonSize
                : math.max(
                    PlatformMotion.isAndroid(context) ? 48 : 44, buttonSize),
            child: iconWidget != null
                ? Center(
                    child: IconTheme(
                      data: IconThemeData(color: resolvedColor, size: size),
                      child: iconWidget!,
                    ),
                  )
                : Icon(
                    icon,
                    size: size,
                    color: resolvedColor,
                  ),
          ),
        ),
      ),
    );
  }
}

/// 宽屏：封面 + 歌名 + 控制（左侧）
class _CoverAndControls extends StatelessWidget {
  const _CoverAndControls({
    required this.song,
    required this.pane,
    required this.onPaneChanged,
  });

  final Song song;
  final _PlayerPane pane;
  final ValueChanged<_PlayerPane> onPaneChanged;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final state = context.select<PlayerController, (bool, bool, String?)>(
      (player) => (
        player.playing,
        player.loading,
        player.error,
      ),
    );
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final coverSize = (constraints.maxHeight * 0.43).clamp(220.0, 340.0);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(42, 18, 28, 24),
          child: Center(
            child: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: ShadowToken.cover(context, radius: 38),
                    ),
                    child: AsyncCover(
                      url: song.album.picUrl,
                      size: coverSize,
                      radius: 12,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              song.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 21,
                                fontWeight: TypeScale.heavy,
                              ),
                            ),
                            const SizedBox(height: 4),
                            ArtistNamesLink(
                              artists: song.artists,
                              source: song.source,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _FavoriteBtn(song: song),
                      GIconButton(
                        icon: Icons.more_horiz_rounded,
                        tooltip: '更多',
                        size: 24,
                        backgroundColor: Colors.transparent,
                        onTap: () => showSongActions(
                          context,
                          song: song,
                          queueIndex: player.queueIndex,
                          downloadOnly: true,
                        ),
                      ),
                    ],
                  ),
                  if (state.$3 != null) ...[
                    const SizedBox(height: 14),
                    _PlaybackErrorBanner(
                      message: state.$3!,
                      actionLabel: _playbackActionLabel(player),
                      onAction: () => _handlePlaybackError(context, player),
                    ),
                  ],
                  const SizedBox(height: 24),
                  _ProgressRow(key: ValueKey((song.source, song.id))),
                  const SizedBox(height: 13),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      const PlaybackModeButton(size: 26),
                      GIconButton(
                        icon: Icons.skip_previous_rounded,
                        tooltip: '上一首',
                        size: 34,
                        padding: 10,
                        onTap: player.previous,
                      ),
                      _PlayPauseButton(
                        playing: state.$1,
                        loading: state.$2,
                        onTap: player.togglePlay,
                        large: true,
                      ),
                      GIconButton(
                        icon: Icons.skip_next_rounded,
                        tooltip: '下一首',
                        size: 34,
                        padding: 10,
                        onTap: player.next,
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _PaneButton(
                        icon: Icons.lyrics_outlined,
                        tooltip: '歌词',
                        selected: pane == _PlayerPane.lyrics,
                        onTap: () => onPaneChanged(_PlayerPane.lyrics),
                      ),
                      _PaneButton(
                        icon: Icons.timer_outlined,
                        tooltip: '睡眠定时',
                        onTap: () => _showSleepTimer(context),
                      ),
                      _PaneButton(
                        icon: Icons.queue_music_rounded,
                        tooltip: '播放队列',
                        selected: pane == _PlayerPane.queue,
                        onTap: () => onPaneChanged(_PlayerPane.queue),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PaneButton extends StatelessWidget {
  const _PaneButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        onTap: onTap,
        excludeSemantics: true,
        child: GPressScale(
          onTap: onTap,
          child: AnimatedContainer(
            duration: PlatformMotion.duration(context, Motion.fast),
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected
                  ? glassFill(context, alpha: 0.16)
                  : Colors.transparent,
            ),
            child: Icon(icon, size: 21, color: scheme.onSurface),
          ),
        ),
      ),
    );
  }
}

void _showSleepTimer(BuildContext context) {
  final timer = context.read<SleepTimer>();
  final player = context.read<PlayerController>();
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
    sheetAnimationStyle: AnimationStyle(
      duration: PlatformMotion.duration(context, Motion.slow),
      reverseDuration: PlatformMotion.duration(context, Motion.normal),
    ),
    builder: (sheetContext) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  '睡眠定时',
                  style: TextStyle(fontSize: 17, fontWeight: TypeScale.bold),
                ),
              ),
              if (timer.isActive)
                GListTile(
                  leading: const Icon(Icons.timer_off_outlined),
                  title: Text('取消定时 · 剩余 ${timer.displayText}'),
                  onTap: () {
                    timer.stop();
                    Navigator.of(sheetContext).pop();
                  },
                ),
              for (final minutes in [15, 30, 45, 60, 90])
                GListTile(
                  leading: const Icon(Icons.timer_outlined),
                  title: Text('$minutes 分钟后暂停'),
                  onTap: () {
                    timer.start(
                      Duration(minutes: minutes),
                      onTimeout: player.pause,
                    );
                    Navigator.of(sheetContext).pop();
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    ),
  );
}

class _InlineQueueView extends StatelessWidget {
  const _InlineQueueView({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final queue = context.select<PlayerController, List<Song>>((p) => p.queue);
    final queueIndex =
        context.select<PlayerController, int>((p) => p.queueIndex);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 28, 12, 12),
          child: Row(
            children: [
              const Text(
                '接下来播放',
                style: TextStyle(fontSize: 18, fontWeight: TypeScale.bold),
              ),
              const Spacer(),
              Text(
                '${queue.length} 首',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Expanded(
          child: queue.isEmpty
              ? Center(
                  child: Text(
                    '播放队列为空',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 20),
                  itemCount: queue.length,
                  itemBuilder: (context, index) {
                    final song = queue[index];
                    final current = index == queueIndex;
                    return GPressScale(
                      onTap: () => player.playAt(index),
                      child: AnimatedContainer(
                        duration: PlatformMotion.duration(context, Motion.fast),
                        constraints: const BoxConstraints(minHeight: 68),
                        margin: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: current
                              ? scheme.onSurface.withValues(alpha: 0.07)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Row(
                          children: [
                            AsyncCover(
                              url: song.album.picUrl,
                              size: 44,
                              radius: 8,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    song.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: current
                                          ? TypeScale.bold
                                          : TypeScale.semibold,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  ArtistNamesLink(
                                    artists: song.artists,
                                    source: song.source,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (current)
                              Icon(
                                Icons.graphic_eq_rounded,
                                size: 18,
                                color: scheme.onSurface,
                              ),
                            SongActionButton(
                              song: song,
                              queueIndex: index,
                              onPlay: () => player.playAt(index),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

String _playbackActionLabel(PlayerController player) {
  if (player.requiresMembership) return '查看会员状态';
  if (player.requiresLogin) return '去登录';
  return '重试';
}

void _handlePlaybackError(BuildContext context, PlayerController player) {
  if (player.requiresMembership) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ProfileView()),
    );
  } else if (player.requiresLogin) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LoginView()),
    );
  } else {
    player.retry();
  }
}

class _PlaybackErrorBanner extends StatelessWidget {
  const _PlaybackErrorBanner({
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final immersive = Theme.of(context).scaffoldBackgroundColor == Colors.black;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: immersive
            ? scheme.error.withValues(alpha: 0.16)
            : scheme.error.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(RadiusToken.md),
        border: Border.all(
          color: immersive
              ? AppBrand.cueYellow.withValues(alpha: 0.60)
              : scheme.error.withValues(alpha: 0.24),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: immersive ? Colors.white : scheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: immersive ? Colors.white : scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 6),
          GButton(
            label: actionLabel,
            small: true,
            filled: false,
            onTap: onAction,
          ),
        ],
      ),
    );
  }
}

/// 主播放/暂停按钮（暗色主题白色圆钮）
class _PlayPauseButton extends StatelessWidget {
  const _PlayPauseButton({
    required this.playing,
    required this.loading,
    required this.onTap,
    this.large = false,
    this.compact = false,
    this.useAccent = false,
  });

  final bool playing;
  final bool loading;
  final VoidCallback onTap;
  final bool large;
  final bool compact;
  final bool useAccent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bare = large && PlatformMotion.isAndroid(context);
    final foreground = bare
        ? scheme.onSurface
        : useAccent
            ? scheme.onPrimary
            : scheme.surface;
    final size = large && PlatformMotion.isAndroid(context)
        ? 72.6
        : compact
            ? large
                ? 68.0
                : 56.0
            : large
                ? 76.0
                : 56.0;
    final label = loading
        ? '取消加载'
        : playing
            ? '暂停'
            : '播放';
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        button: true,
        onTap: onTap,
        excludeSemantics: true,
        child: GPressScale(
          onTap: onTap,
          scale: 0.94,
          borderRadius: BorderRadius.circular(RadiusToken.pill),
          feedbackColor: scheme.surface.withValues(alpha: 0.08),
          child: Container(
            width: size,
            height: size,
            decoration: bare
                ? null
                : BoxDecoration(
                    shape: BoxShape.circle,
                    color: useAccent ? scheme.primary : scheme.onSurface,
                  ),
            child: AnimatedSwitcher(
              duration: PlatformMotion.duration(context, Motion.normal),
              reverseDuration: PlatformMotion.duration(context, Motion.fast),
              switchInCurve: Motion.responsive,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.72, end: 1).animate(animation),
                  child: child,
                ),
              ),
              child: loading
                  ? Stack(
                      key: const ValueKey('playback-loading'),
                      alignment: Alignment.center,
                      children: [
                        SizedBox.square(
                          dimension: size * .56,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: foreground,
                          ),
                        ),
                        Icon(Icons.stop_rounded,
                            size: size * .29, color: foreground),
                      ],
                    )
                  : Icon(
                      playing
                          ? CupertinoIcons.pause_fill
                          : CupertinoIcons.play_fill,
                      key: ValueKey(playing ? 'pause' : 'play'),
                      size: size * (bare ? .65 : .46),
                      color: foreground,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 收藏按钮：登录后红心状态 + 点击收藏/取消，未登录提示先登录
class _FavoriteBtn extends StatefulWidget {
  const _FavoriteBtn({required this.song});

  final Song song;

  @override
  State<_FavoriteBtn> createState() => _FavoriteBtnState();
}

class _FavoriteBtnState extends State<_FavoriteBtn> {
  bool _fav = false;
  bool _busy = false;
  bool _loaded = false;
  String? _token;
  int _requestVersion = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final token = context.watch<AuthController>().token;
    if (!_loaded || _token != token) {
      _loaded = true;
      _token = token;
      _refresh();
    }
  }

  @override
  void didUpdateWidget(covariant _FavoriteBtn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.id != widget.song.id ||
        oldWidget.song.source != widget.song.source) {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final request = ++_requestVersion;
    final song = widget.song;
    final token = context.read<AuthController>().token;
    _fav = false;
    _busy = false;
    if (token == null || song.source == 'local') return;
    try {
      final items = await UserApi().getFavorites(token);
      if (!mounted || !_isCurrentRequest(request, song, token)) return;
      setState(() {
        _fav = items.any(
          (e) {
            final id = e['songId'] ?? e['id'];
            final source = e['source'] ?? 'netease';
            return id?.toString() == song.id &&
                source.toString() == song.source;
          },
        );
      });
      final player = context.read<PlayerController>();
      if (player.current?.id == song.id &&
          player.current?.source == song.source) {
        player.setLiked(_fav);
      }
    } catch (_) {}
  }

  Future<void> _toggle() async {
    if (_busy) return;
    final auth = context.read<AuthController>();
    final token = auth.token;
    if (token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录后再收藏')),
      );
      return;
    }
    final request = ++_requestVersion;
    final song = widget.song;
    final wasFavorite = _fav;
    setState(() => _busy = true);
    try {
      if (wasFavorite) {
        await UserApi().removeFavorite(song.id, song.source, token);
      } else {
        await UserApi().addFavorite(song, token);
      }
      if (mounted && _isCurrentRequest(request, song, token)) {
        setState(() => _fav = !wasFavorite);
        final player = context.read<PlayerController>();
        if (player.current?.id == song.id &&
            player.current?.source == song.source) {
          player.setLiked(_fav);
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_fav ? '已收藏' : '已取消收藏')),
        );
      }
    } catch (_) {
      if (mounted && _isCurrentRequest(request, song, token)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('操作失败，请稍后重试')),
        );
      }
    } finally {
      if (_isCurrentRequest(request, song, token)) {
        setState(() => _busy = false);
      }
    }
  }

  bool _isCurrentRequest(int request, Song song, String token) =>
      mounted &&
      request == _requestVersion &&
      widget.song.id == song.id &&
      widget.song.source == song.source &&
      context.read<AuthController>().token == token;

  @override
  Widget build(BuildContext context) {
    if (widget.song.source == 'local') return const SizedBox(width: 48);
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: _fav ? '取消收藏' : '收藏歌曲',
      child: Semantics(
        button: true,
        enabled: !_busy,
        toggled: _fav,
        label: _fav ? '取消收藏' : '收藏歌曲',
        onTap: _busy ? null : _toggle,
        excludeSemantics: true,
        child: GPressScale(
          onTap: _busy ? null : _toggle,
          disabled: _busy,
          scale: 0.92,
          borderRadius: BorderRadius.circular(RadiusToken.pill),
          feedbackColor: scheme.onSurface.withValues(alpha: 0.08),
          child: Container(
            width: GToolbarButton.extent,
            height: GToolbarButton.extent,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.onSurface.withValues(alpha: 0.04),
            ),
            child: _busy
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : GPopIcon(
                    icon: _fav
                        ? Icons.favorite_rounded
                        : Icons.favorite_outline_rounded,
                    active: _fav,
                    size: 22,
                    activeColor: AppBrand.favoriteRed,
                    color: scheme.onSurface,
                  ),
          ),
        ),
      ),
    );
  }
}

/// 进度条 + 时间（高频刷新，独立订阅 position/duration）
class _ProgressRow extends StatefulWidget {
  const _ProgressRow({super.key});

  @override
  State<_ProgressRow> createState() => _ProgressRowState();

  static String _fmt(Duration d) {
    return formatPlaybackDuration(d);
  }
}

class _ProgressRowState extends State<_ProgressRow> {
  Duration? _previewPosition;

  @override
  Widget build(BuildContext context) {
    final duration =
        context.select<PlayerController, Duration?>((p) => p.duration);
    final player = context.read<PlayerController>();
    final scheme = Theme.of(context).colorScheme;
    final timeStyle = TextStyle(
      fontSize: 11,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return StreamBuilder<Duration>(
      stream: player.positionStream,
      initialData: player.position,
      builder: (context, snapshot) {
        final position = _previewPosition ?? snapshot.data ?? player.position;
        final time = PlaybackTime(position: position, duration: duration);
        return Row(
          children: [
            Text(time.elapsed, style: timeStyle),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Theme(
                  data: Theme.of(context),
                  child: GProgressBar(
                    position: snapshot.data ?? player.position,
                    duration: duration ?? Duration.zero,
                    bufferedPosition: player.bufferedPosition,
                    onSeek: player.seek,
                    onPreviewChanged: (value) =>
                        setState(() => _previewPosition = value),
                    height: 4,
                  ),
                ),
              ),
            ),
            Text(time.remaining, style: timeStyle),
          ],
        );
      },
    );
  }
}

/// 歌词视图：当前句清晰聚焦，周围歌词随距离淡出并虚化。
/// The sidebar uses the same lyric edits, scrolling and word timing as the
/// expanded player, with a smaller type scale and tighter line spacing.
class DesktopSidebarLyrics extends StatelessWidget {
  const DesktopSidebarLyrics({super.key, required this.song});
  final Song song;

  @override
  Widget build(BuildContext context) {
    final lyric =
        context.select<PlayerController, String>((player) => player.lyric);
    return ChangeNotifierProvider.value(
      key: ValueKey((song.source, song.id)),
      value: PlayerLyrics.forSong(song),
      child: Builder(
          builder: (context) => _LyricView(
                lrc: context.watch<PlayerLyrics>().candidate ?? lyric,
                immersive: true,
                desktop: true,
                compact: true,
              )),
    );
  }
}

class _LyricView extends StatefulWidget {
  const _LyricView({
    super.key,
    required this.lrc,
    this.immersive = false,
    this.compact = false,
    this.desktop = false,
  });

  final String lrc;
  final bool immersive;
  final bool compact;
  final bool desktop;

  @override
  State<_LyricView> createState() => _LyricViewState();
}

const _desktopLyricScale = 1.03;

class _LyricViewState extends State<_LyricView> {
  // Leave space for focus scaling without changing a line's wrapping as
  // the current lyric advances.
  double _focusInset(double width) => widget.desktop && !widget.compact
      ? width - width / _desktopLyricScale
      : 0;

  final ScrollController _controller = ScrollController();
  List<LrcLine> _lines = const [];
  int _lastCurrentLine = -1;
  bool _userScrolling = false;
  Timer? _scrollResumeTimer;
  Object? _layoutSignature;
  final List<double> _lineHeights = [];
  final List<double> _lineOffsets = [];
  double _topPadding = 0;
  double _viewportHeight = 0;

  @override
  void initState() {
    super.initState();
    if (widget.desktop && widget.lrc.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(context.read<PlayerController>().loadRestoredLyrics());
        }
      });
    }
  }

  Future<void> _seekToLine(int index) async {
    _scrollResumeTimer?.cancel();
    final target = _lines[index].time;
    await context
        .read<PlayerController>()
        .seek(target.isNegative ? Duration.zero : target);
    if (mounted) _resumeFollowing();
  }

  void _measureLines(
      BuildContext context, BoxConstraints constraints, TextStyle activeStyle) {
    final textScaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final signature =
        (constraints.maxWidth, textScaler, direction, locale, activeStyle);
    if (_layoutSignature != signature) {
      _layoutSignature = signature;
      _lastCurrentLine = -1;
      _lineHeights.clear();
      _lineOffsets.clear();
      final painter = TextPainter(
          textDirection: direction, textScaler: textScaler, locale: locale);
      final width = math.max(
          1.0,
          constraints.maxWidth -
              (widget.desktop
                  ? _focusInset(constraints.maxWidth)
                  : widget.immersive
                      ? 68
                      : 60));
      var offset = 0.0;
      for (final line in _lines) {
        painter.text = TextSpan(
            text: line.text.isEmpty ? '· · ·' : line.text, style: activeStyle);
        painter.layout(maxWidth: width);
        // All focus states use the same typography, preserving both wrapping
        // and scroll geometry. Long lyrics and large text can wrap freely.
        final minHeight = widget.desktop
            ? (widget.compact ? 42.0 : 72.0)
            : widget.immersive
                ? 140.0
                : 58.0;
        final height = math.max(
            minHeight,
            painter.height.ceilToDouble() +
                (widget.desktop
                    ? (widget.compact ? 19 : 31)
                    : widget.immersive
                        ? 28
                        : 24));
        _lineOffsets.add(offset);
        _lineHeights.add(height);
        offset += height;
      }
      painter.dispose();
    }
    if (_viewportHeight != constraints.maxHeight) {
      _viewportHeight = constraints.maxHeight;
      _lastCurrentLine = -1;
    }
    _topPadding = math.max(0.0, (_viewportHeight - _lineHeights.first) / 2);
  }

  void _resumeFollowing() {
    _scrollResumeTimer?.cancel();
    if (!mounted) return;
    setState(() => _userScrolling = false);
    final position = context.read<PlayerController>().position;
    _scheduleScroll(_currentLineFor(position), force: true);
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    final startedDragging = notification is ScrollStartNotification &&
        notification.dragDetails != null;
    final userMoved = notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle;
    if (startedDragging || userMoved) {
      _scrollResumeTimer?.cancel();
      if (!_userScrolling) setState(() => _userScrolling = true);
    } else if (notification is ScrollEndNotification && _userScrolling) {
      _scrollResumeTimer?.cancel();
      _scrollResumeTimer = Timer(const Duration(seconds: 5), _resumeFollowing);
    }
    return false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final edits = Provider.of<PlayerLyrics?>(context);
    _lines = edits?.adjust(parseLrc(widget.lrc)) ?? parseLrc(widget.lrc);
    _layoutSignature = null;
    _lastCurrentLine = -1;
  }

  @override
  void didUpdateWidget(covariant _LyricView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lrc != widget.lrc) {
      _lines = context.read<PlayerLyrics?>()?.adjust(parseLrc(widget.lrc)) ??
          parseLrc(widget.lrc);
      _layoutSignature = null;
      _lastCurrentLine = -1;
      _userScrolling = false;
      _scrollResumeTimer?.cancel();
    }
  }

  @override
  void dispose() {
    _scrollResumeTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_lines.isEmpty) {
      final loading = context
          .select<PlayerController, bool>((p) => p.loading || p.lyricLoading);
      if (widget.desktop && loading && widget.lrc.isEmpty) {
        return Center(
          child: Semantics(
              label: '歌词加载中',
              child: const CupertinoActivityIndicator(color: Colors.white54)),
        );
      }
      if (widget.desktop && widget.lrc.trim().isNotEmpty) {
        final settings = context.watch<SettingsController>();
        final rows = widget.lrc
            .split('\n')
            .map((row) => row.trim())
            .where((row) => row.isNotEmpty)
            .toList();
        final style = lyricTextStyle(
                DefaultTextStyle.of(context)
                    .style
                    .copyWith(color: scheme.onSurface),
                fontSize: settings.lyricFontSize,
                fontStyle: settings.lyricFontStyle,
                scale: (widget.compact ? 18 : 38) / 28)
            .copyWith(height: 1.22);
        return LayoutBuilder(builder: (context, box) {
          final height = widget.compact ? 42.0 : 72.0;
          return ListView.builder(
              padding: EdgeInsets.symmetric(
                  vertical: math.max(0, (box.maxHeight - height) / 2)),
              itemCount: rows.length,
              itemBuilder: (_, i) => Container(
                  constraints: BoxConstraints(minHeight: height),
                  alignment: Alignment.centerLeft,
                  padding: EdgeInsets.only(
                      right: _focusInset(box.maxWidth), top: 8, bottom: 8),
                  child: Text(rows[i],
                      style: style.copyWith(
                          color: scheme.onSurface
                              .withValues(alpha: i == 0 ? 1 : .58)))));
        });
      }
      final empty = Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (loading && widget.lrc.isEmpty) ...[
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              Text(
                loading && widget.lrc.isEmpty
                    ? '歌词加载中'
                    : widget.lrc.isEmpty
                        ? '暂无歌词'
                        : widget.lrc,
                textAlign: TextAlign.center,
                style: widget.lrc.isNotEmpty
                    ? lyricTextStyle(
                        DefaultTextStyle.of(context)
                            .style
                            .copyWith(color: scheme.onSurface),
                        fontSize:
                            context.watch<SettingsController>().lyricFontSize,
                        fontStyle:
                            context.watch<SettingsController>().lyricFontStyle,
                      )
                    : TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: widget.immersive ? 16 : null,
                      ),
              ),
            ],
          ),
        ),
      );
      return empty;
    }
    final player = context.read<PlayerController>();
    final appearance =
        context.select<SettingsController, (int, LyricFontStyle)>(
            (s) => (s.lyricFontSize, s.lyricFontStyle));
    return StreamBuilder<int>(
      stream: player.positionStream.map(_currentLineFor).distinct(),
      initialData: _currentLineFor(player.position),
      builder: (context, snapshot) {
        // Changing the lyric offset while paused does not emit a position.
        // A replacement stream retains its predecessor's last snapshot.
        final current = snapshot.connectionState == ConnectionState.waiting
            ? _currentLineFor(player.position)
            : (snapshot.data ?? _currentLineFor(player.position))
                .clamp(0, _lines.length - 1);
        final activeStyle = lyricTextStyle(
          DefaultTextStyle.of(context).style.copyWith(color: scheme.onSurface),
          fontSize: appearance.$1,
          fontStyle: appearance.$2,
          scale: widget.desktop
              ? (widget.compact ? 18 : 38) / 28
              : (widget.immersive ? (widget.compact ? 24 : 28) : 26) / 28,
        ).copyWith(
          height: widget.desktop ? 1.22 : null,
          letterSpacing: widget.desktop && !widget.compact
              ? appearance.$2.spacing + .55
              : null,
        );
        return LayoutBuilder(
          builder: (context, constraints) {
            _measureLines(context, constraints, activeStyle);
            _scheduleScroll(current);
            Widget list = NotificationListener<ScrollNotification>(
              onNotification: _handleScrollNotification,
              child: ListView.builder(
                controller: _controller,
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  widget.desktop
                      ? 0
                      : widget.immersive
                          ? 34
                          : 30,
                  _topPadding,
                  widget.desktop
                      ? _focusInset(constraints.maxWidth)
                      : widget.immersive
                          ? 34
                          : 30,
                  math.max(0.0, (_viewportHeight - _lineHeights.last) / 2),
                ),
                itemCount: _lines.length,
                itemExtentBuilder: (index, _) => _lineHeights[index],
                itemBuilder: (context, i) {
                  final isCurrent = i == current;
                  return Semantics(
                    button: true,
                    selected: isCurrent,
                    label: '跳转到 ${_formatLyricTime(_lines[i].time)}',
                    child: GPressScale(
                      onTap: () => _seekToLine(i),
                      scale: 1,
                      feedbackColor: widget.immersive
                          ? scheme.onSurface.withValues(alpha: 0.08)
                          : null,
                      child: SizedBox(
                        height: _lineHeights[i],
                        child: Align(
                          alignment: widget.immersive &&
                                  !widget.desktop &&
                                  !PlatformMotion.isAndroid(context)
                              ? Alignment.center
                              : Alignment.centerLeft,
                          child: _LyricFocusLine(
                            line: _lines[i],
                            style: activeStyle,
                            distance: (i - current).abs(),
                            desktop: widget.desktop,
                            fullDesktop: widget.desktop && !widget.compact,
                            browsing: _userScrolling,
                            centered: widget.immersive &&
                                !widget.desktop &&
                                !PlatformMotion.isAndroid(context),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
            if (widget.immersive) {
              list = RepaintBoundary(
                child: ShaderMask(
                  shaderCallback: (bounds) => LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: const [
                      Colors.transparent,
                      Colors.white,
                      Colors.white,
                      Colors.transparent,
                    ],
                    stops: widget.desktop && !widget.compact
                        ? const [0, .19, .81, 1]
                        : const [0, .10, .90, 1],
                  ).createShader(bounds),
                  blendMode: BlendMode.dstIn,
                  child: list,
                ),
              );
            }
            final androidImmersive =
                widget.immersive && PlatformMotion.isAndroid(context);
            final bottomInset =
                math.max(12.0, MediaQuery.paddingOf(context).bottom + 6);
            return Stack(
              fit: StackFit.expand,
              children: [
                list,
                if (_userScrolling)
                  Positioned(
                    right: 16,
                    bottom: androidImmersive ? bottomInset + 48 : 16,
                    child: GButton(
                      label: '回到当前',
                      filled: false,
                      small: true,
                      onTap: _resumeFollowing,
                    ),
                  ),
                if (androidImmersive)
                  Positioned(
                    right: 18,
                    bottom: bottomInset,
                    child: const _LyricFloatingActionPill(),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  int _currentLineFor(Duration position) {
    var low = 0;
    var high = _lines.length - 1;
    var current = 0;
    while (low <= high) {
      final middle = low + ((high - low) >> 1);
      if (_lines[middle].time <= position) {
        current = middle;
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    return current;
  }

  void _scheduleScroll(int current, {bool force = false}) {
    if (!force && current == _lastCurrentLine) return;
    if (_userScrolling) return; // Don't auto-scroll when user is scrolling
    final initialAlignment = _lastCurrentLine == -1;
    _lastCurrentLine = current;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || current != _lastCurrentLine) return;
      if (_userScrolling) return;
      if (!_controller.hasClients) {
        _lastCurrentLine = -1;
        _scheduleScroll(current);
        return;
      }
      if (current >= _lineHeights.length) return;
      final target = _topPadding +
          _lineOffsets[current] +
          _lineHeights[current] / 2 -
          _controller.position.viewportDimension / 2;
      if ((_controller.offset - target).abs() > 12) {
        final clampedTarget =
            target.clamp(0.0, _controller.position.maxScrollExtent);
        final duration = PlatformMotion.duration(context, Motion.slow);
        if (initialAlignment || duration == Duration.zero) {
          _controller.jumpTo(clampedTarget);
        } else {
          _controller.animateTo(
            clampedTarget,
            duration: duration,
            curve: Motion.emphasized,
          );
        }
      }
    });
  }

  String _formatLyricTime(Duration value) {
    final minutes = value.inMinutes.toString().padLeft(2, '0');
    final seconds = (value.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

/// Animate focus without changing font metrics or rebuilding on every tick of
/// playback. Browsing and accessibility modes keep every visible line legible.
class _LyricFocusLine extends StatelessWidget {
  const _LyricFocusLine({
    required this.line,
    required this.style,
    required this.distance,
    required this.browsing,
    this.desktop = false,
    this.fullDesktop = false,
    this.centered = false,
  });

  final LrcLine line;
  final TextStyle style;
  final int distance;
  final bool browsing;
  final bool desktop;
  final bool fullDesktop;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final clear = browsing ||
        MediaQuery.highContrastOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final highlightWords = distance == 0 &&
        line.words.isNotEmpty &&
        !clear &&
        context.select<SettingsController, bool>((s) => s.preferWordLyrics);
    final opacity = centered && !clear && distance > 1
        ? 0.0
        : distance == 0
            ? 1.0
            : clear
                ? 0.78
                : switch (distance) {
                    1 => desktop ? 0.23 : 0.56,
                    2 => desktop ? 0.14 : 0.38,
                    _ => desktop ? 0.09 : 0.26,
                  };
    final blur = centered || clear
        ? 0.0
        : switch (distance) {
            0 => 0.0,
            1 => desktop ? 1.55 : 0.45,
            2 => desktop ? 2.4 : 1.1,
            3 => desktop ? 2.6 : 1.9,
            _ => 2.6,
          };
    final duration = PlatformMotion.duration(context, Motion.normal);
    final text = TweenAnimationBuilder<double>(
      tween: Tween(end: blur),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, sigma, child) => ImageFiltered(
        enabled: sigma > 0.01,
        imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: child,
      ),
      child: AnimatedDefaultTextStyle(
        duration: duration,
        curve: Curves.easeOutCubic,
        style: style.copyWith(color: style.color!.withValues(alpha: opacity)),
        child: highlightWords
            ? _CurrentKaraokeLine(line: line, style: style, centered: centered)
            : Text(line.text.isEmpty ? '· · ·' : line.text,
                textAlign: centered ? TextAlign.center : TextAlign.left),
      ),
    );
    if (!fullDesktop) return text;
    return AnimatedScale(
      alignment: Alignment.centerLeft,
      scale: distance == 0 && !browsing ? _desktopLyricScale : 1,
      duration: duration,
      curve: Curves.easeOutCubic,
      child: text,
    );
  }
}

class _CurrentKaraokeLine extends StatelessWidget {
  const _CurrentKaraokeLine(
      {required this.line, required this.style, this.centered = false});

  final bool centered;

  final LrcLine line;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final playing = context.select<PlayerController, bool>((p) => p.playing);
    final player = context.read<PlayerController>();
    return KaraokeLyricText(
      line: line,
      style: style,
      position: player.position,
      positionStream: player.positionStream,
      playing: playing,
      textAlign: centered ? TextAlign.center : TextAlign.left,
    );
  }
}

/// Floating bottom-right action pill on the Android lyrics screen matching
/// the reference AA (lyric appearance) + artwork/skin switcher pill.
class _LyricFloatingActionPill extends StatelessWidget {
  const _LyricFloatingActionPill();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: const ValueKey('lyric-floating-actions'),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.44),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 0.7,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: '歌词设置',
            child: Semantics(
              button: true,
              label: '歌词设置',
              excludeSemantics: true,
              child: GPressScale(
                onTap: () => showPlayerLyricSettings(context),
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(18),
                ),
                child: SizedBox(
                  width: 38,
                  height: 34,
                  child: Center(
                    child: Text(
                      'AA',
                      style: TextStyle(
                        color: scheme.onSurface.withValues(alpha: 0.92),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(
            width: 0.8,
            height: 15,
            color: Colors.white.withValues(alpha: 0.18),
          ),
          Tooltip(
            message: '播放页皮肤',
            child: Semantics(
              button: true,
              label: '播放页皮肤',
              excludeSemantics: true,
              child: GPressScale(
                onTap: () => showPlayerSkins(context),
                borderRadius: const BorderRadius.horizontal(
                  right: Radius.circular(18),
                ),
                child: SizedBox(
                  width: 38,
                  height: 34,
                  child: Center(
                    child: Icon(
                      Icons.photo_outlined,
                      size: 17,
                      color: scheme.onSurface.withValues(alpha: 0.92),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
