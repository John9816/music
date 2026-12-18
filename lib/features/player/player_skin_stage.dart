import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/models/song.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/player_appearance.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/async_cover.dart';
import 'folia_player_stage.dart';
import 'poster_lyric_stage.dart';
import 'tfn_skin_stage.dart';

export 'player_skin_picker.dart' show showPlayerSkins;

/// Shares one slow clock per effect and stops it whenever it cannot be seen.
class ArtworkMotion extends StatefulWidget {
  const ArtworkMotion(
      {super.key, required this.enabled, required this.builder, this.child});
  final bool enabled;
  final Widget Function(BuildContext, double, Widget?) builder;
  final Widget? child;
  @override
  State<ArtworkMotion> createState() => _ArtworkMotionState();
}

class _ArtworkMotionState extends State<ArtworkMotion>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _clock =
      AnimationController(vsync: this, duration: const Duration(seconds: 24));
  bool _foreground = true;
  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant ArtworkMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    final active = widget.enabled &&
        _foreground &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (active && !_clock.isAnimating) {
      _clock.repeat();
    }
    if (!active && _clock.isAnimating) {
      _clock.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: _clock,
      child: widget.child,
      builder: (context, child) =>
          widget.builder(context, _clock.value * math.pi * 2, child));
}

class AnimatedSongArtwork extends StatelessWidget {
  const AnimatedSongArtwork(
      {super.key, required this.song, required this.size});
  final Song song;
  final double size;
  @override
  Widget build(BuildContext context) {
    final playing =
        context.select<PlayerController, bool>((p) => p.playbackAdvancing);
    final enabled =
        context.select<SettingsController, bool>((s) => s.animatedArtwork);
    final motion = enabled && !MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(
        scale: playing || !motion ? 1 : .91,
        duration: !motion
            ? Duration.zero
            : Duration(milliseconds: playing ? 420 : 300),
        curve: Curves.easeInOutCubic,
        child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: ArtworkMotion(
                enabled: motion && playing,
                child: AsyncCover(
                    key: const ValueKey('mobile-player-artwork'),
                    url: song.album.picUrl,
                    size: size,
                    radius: 0),
                builder: (context, t, child) => !motion
                    ? child!
                    : Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..scaleByDouble(1.035 + .015 * math.sin(t),
                              1.035 + .015 * math.sin(t), 1, 1)
                          ..rotateZ(.006 * math.sin(t)),
                        child: child))));
  }
}

class PlayerSkinStage extends StatelessWidget {
  const PlayerSkinStage(
      {super.key,
      required this.song,
      required this.skin,
      required this.lrc,
      required this.onLyrics,
      this.visible = true,
      this.topInset = 0,
      this.bottomInset = 0});
  final Song song;
  final PlayerSkin skin;
  final String lrc;
  final VoidCallback onLyrics;
  final bool visible;
  final double topInset;
  final double bottomInset;
  @override
  Widget build(BuildContext context) {
    final tfn = skin.tfnSkin;
    if (tfn != null) {
      return TfnSkinStage(
        key: ValueKey(skin),
        song: song,
        skin: tfn,
        lrc: lrc,
        visible: visible,
        onLyrics: onLyrics,
        topInset: topInset,
        bottomInset: bottomInset,
      );
    }
    return skin == PlayerSkin.poster
        ? TickerMode(
            enabled: visible,
            child: PosterLyricStage(song: song, lrc: lrc, onLyrics: onLyrics))
        : FoliaPlayerStage(
            key: ValueKey(skin),
            song: song,
            skin: skin,
            lrc: lrc,
            visible: visible,
            topInset: topInset,
            bottomInset: bottomInset,
            onLyrics: onLyrics);
  }
}
