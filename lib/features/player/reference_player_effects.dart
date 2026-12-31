import 'dart:ui';
import 'package:flutter/material.dart';
import '../../widgets/async_cover.dart';
import '../../widgets/artwork_stage.dart';
import '../../widgets/music_glass_surface.dart' show glassTierOf;
import 'package:provider/provider.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/settings_controller.dart';
import 'player_skin_stage.dart';
import 'dart:math' as math;

/// A bounded artwork decode supplies the entire palette without per-frame work.
class ReferenceArtworkBackground extends StatelessWidget {
  const ReferenceArtworkBackground(
      {super.key,
      required this.coverUrl,
      this.poster = false,
      this.androidPoster = false,
      this.showingLyrics = false});
  final String? coverUrl;
  final bool poster;
  final bool androidPoster;
  final bool showingLyrics;
  @override
  Widget build(BuildContext context) {
    if (androidPoster) {
      return RepaintBoundary(
          child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Colors.black),
        AsyncCover(
            url: coverUrl,
            size: double.infinity,
            radius: 0,
            memCacheWidth: 1536,
            memCacheHeight: 1536),
        ArtworkStageBlur(tier: glassTierOf(context)),
        const DecoratedBox(
            decoration: BoxDecoration(
                gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, .1, .42, .65, .88, 1],
          colors: [
            Color(0x69000000),
            Color(0x24000000),
            Color(0x19000000),
            Color(0x81000000),
            Color(0xcc000000),
            Colors.black
          ],
        ))),
        AnimatedOpacity(
          opacity: showingLyrics ? 1 : 0,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          child: const ColoredBox(color: Color(0x88000000)),
        ),
      ]));
    }
    final active =
        context.select<PlayerController?, bool>((p) => p?.playing ?? false) &&
            context.select<SettingsController?, bool>(
                (s) => s?.fluidBackground ?? false);
    if (poster) {
      return RepaintBoundary(
          child: Stack(fit: StackFit.expand, children: [
        AsyncCover(
            url: coverUrl,
            size: double.infinity,
            radius: 0,
            memCacheWidth: 768,
            memCacheHeight: 1200),
        ArtworkStageBlur(tier: glassTierOf(context)),
        const ColoredBox(color: Color(0x79000000)),
        const DecoratedBox(
            decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
              Color(0x6e0c121a),
              Color(0x220c121a),
              Color(0xD9000000)
            ],
                    stops: [
              0,
              .55,
              1
            ]))),
      ]));
    }
    return RepaintBoundary(
      child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Color(0xff243746)),
        ClipRect(
            child: ArtworkMotion(
                enabled: active,
                builder: (context, phase, child) => Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..translateByDouble(
                          math.sin(phase) * 30, math.cos(phase) * 20, 0, 1)
                      ..rotateZ(.16 * math.sin(phase))
                      ..scaleByDouble(1.45, 1.45, 1, 1),
                    child: child),
                child: RepaintBoundary(
                    child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 55, sigmaY: 55),
                  child: AsyncCover(
                      url: coverUrl,
                      size: double.infinity,
                      radius: 0,
                      memCacheWidth: 256,
                      memCacheHeight: 256),
                )))),
        // 主色渐变过渡（对标 TuneFreeNext 的 DynamicArtworkController）：
        // 从当前封面提取的主色随切歌平滑变化，让背景氛围与歌曲一致。
        const _ArtworkTintGradient(),
        // Keep white content readable even when the cover is almost white.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, .25, .78, 1],
              colors: [
                Color(0xb30c121a),
                Color(0x9e0c121a),
                Color(0xb30c121a),
                Color(0xcc0c121a),
              ],
            ),
          ),
        ),
      ]),
    );
  }
}

/// 用封面主色绘制一层柔和渐变，切歌时平滑过渡。
/// 无可用主色时回退到中性色，视觉与改造前一致。
class _ArtworkTintGradient extends StatelessWidget {
  const _ArtworkTintGradient();

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final crossfade =
        context.select<SettingsController, bool>((s) => s.crossfadeArtwork);
    if (!crossfade) {
      return const DecoratedBox(
          decoration: BoxDecoration(
              gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0x38202a40), Color(0x20000000), Color(0x99050a16)],
        stops: [0, .5, 1],
      )));
    }
    return ValueListenableBuilder<Color>(
      valueListenable: player.artworkColor,
      builder: (context, tint, _) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 650),
          curve: Curves.easeInOutCubic,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                tint.withValues(alpha: 0.34),
                const Color(0x20000000),
                Color.lerp(tint, const Color(0xff050a16), 0.8)!
                    .withValues(alpha: 0.55),
              ],
              stops: const [0, .5, 1],
            ),
          ),
        );
      },
    );
  }
}
