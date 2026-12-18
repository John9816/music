import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/settings/player_appearance.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/music_glass_surface.dart';
import 'player_sheet.dart';

Future<void> showPlayerSkins(BuildContext context) =>
    MediaQuery.sizeOf(context).width < 600 &&
            MediaQuery.textScalerOf(context).scale(16) <= 21
        ? showPlayerSheet<void>(context,
            fraction: .67,
            title: '播放页皮肤',
            closeLabel: '关闭皮肤选择', builder: (sheet) {
            final settings = sheet.watch<SettingsController>();
            return SizedBox(
                key: const ValueKey('player-skin-picker'),
                child: Column(children: [
                  Expanded(
                      child: ListView(
                          key: const ValueKey('player-skin-gallery'),
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                          children: [
                        for (final group in _skinGroups)
                          for (final skin in group.skins)
                            ListTile(
                                key: ValueKey('player-skin-card-${skin.name}'),
                                contentPadding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                minTileHeight: 80,
                                leading: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: CustomPaint(
                                        size: const Size(56, 56),
                                        painter: _SkinPreviewPainter(skin))),
                                title: Text(skin.label,
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600)),
                                subtitle: Text(skin.description,
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.white60)),
                                selected: settings.playerSkin == skin,
                                selectedColor: Colors.white,
                                trailing: settings.playerSkin == skin
                                    ? const Icon(Icons.check_rounded,
                                        color: playerAccent,
                                        semanticLabel: '使用中')
                                    : null,
                                onTap: () =>
                                    unawaited(settings.setPlayerSkin(skin))),
                      ])),
                  if (settings.playerSkin.isTfn) ...[
                    const Text('动态流畅度'),
                    Wrap(spacing: 8, children: [
                      for (final rate in SkinFrameRate.values)
                        ChoiceChip(
                            key: ValueKey('player-skin-rate-${rate.name}'),
                            label: Text(rate.label),
                            selected: settings.skinFrameRate == rate,
                            onSelected: (_) =>
                                unawaited(settings.setSkinFrameRate(rate)))
                    ])
                  ],
                  TextButton(
                      key: const ValueKey('player-skin-done'),
                      onPressed: () => Navigator.pop(sheet),
                      child: const Text('完成')),
                ]));
          })
        : showModalBottomSheet<void>(
            context: context,
            useRootNavigator: true,
            useSafeArea: true,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            constraints: const BoxConstraints(maxWidth: 720),
            builder: (context) => const _PlayerSkinPicker(),
          );

const _skinGroups = <({String title, List<PlayerSkin> skins})>[
  (
    title: '封面与排版',
    skins: [PlayerSkin.classic, PlayerSkin.poster],
  ),
  (
    title: '动态歌词',
    skins: [PlayerSkin.mist, PlayerSkin.light, PlayerSkin.fireworks],
  ),
  (
    title: '沉浸舞台',
    skins: [PlayerSkin.lumiere, PlayerSkin.hanabi, PlayerSkin.nebbia],
  ),
];

class _PlayerSkinPicker extends StatelessWidget {
  const _PlayerSkinPicker();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, bounds) {
      return SizedBox(
        key: const ValueKey('player-skin-picker'),
        height: bounds.maxHeight * .94,
        child: MusicGlassSurface(
          radius: const BorderRadius.vertical(top: Radius.circular(30)),
          child: Material(
            color: Colors.transparent,
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 12, 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '播放页皮肤',
                                style: TextStyle(
                                  fontSize: 26,
                                  height: 1.15,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '选择后立即应用，自动保存',
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: '关闭皮肤选择',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(builder: (context, layout) {
                      final singleColumn = layout.maxWidth < 360 ||
                          MediaQuery.textScalerOf(context).scale(1) > 1.3;
                      final columns = singleColumn ? 1 : 2;
                      final cardWidth =
                          (layout.maxWidth - 40 - (columns - 1) * 12) / columns;
                      return SingleChildScrollView(
                        key: const ValueKey('player-skin-gallery'),
                        padding: const EdgeInsets.fromLTRB(20, 2, 20, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '构图预览，动态效果请在播放页查看',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.45,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            for (final group in _skinGroups) ...[
                              Padding(
                                padding:
                                    const EdgeInsets.only(top: 24, bottom: 12),
                                child: Text(
                                  group.title,
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ),
                              for (var i = 0;
                                  i < group.skins.length;
                                  i += columns) ...[
                                if (i > 0) const SizedBox(height: 12),
                                IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (var column = 0;
                                          column < columns;
                                          column++) ...[
                                        if (column > 0)
                                          const SizedBox(width: 12),
                                        Expanded(
                                          child: i + column < group.skins.length
                                              ? _SkinCard(
                                                  skin: group.skins[i + column],
                                                  selected: settings
                                                          .playerSkin ==
                                                      group.skins[i + column],
                                                  previewHeight:
                                                      cardWidth * .72,
                                                  onTap: () => unawaited(
                                                    settings.setPlayerSkin(group
                                                        .skins[i + column]),
                                                  ),
                                                )
                                              : const SizedBox.shrink(),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      );
                    }),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      border: Border(
                        top: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: .35),
                          width: .6,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (settings.playerSkin.isTfn) ...[
                            Text(
                              '动态流畅度',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '省电更持久，流畅更细腻',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.35,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                for (final rate in SkinFrameRate.values)
                                  ChoiceChip(
                                    key: ValueKey(
                                        'player-skin-rate-${rate.name}'),
                                    label: Text(rate.label),
                                    showCheckmark: false,
                                    selected: settings.skinFrameRate == rate,
                                    onSelected: (_) => unawaited(
                                        settings.setSkinFrameRate(rate)),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                          ],
                          FilledButton(
                            key: const ValueKey('player-skin-done'),
                            onPressed: () => Navigator.of(context).pop(),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 20, vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            child: const Text('完成'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _SkinCard extends StatelessWidget {
  const _SkinCard({
    required this.skin,
    required this.selected,
    required this.previewHeight,
    required this.onTap,
  });

  final PlayerSkin skin;
  final bool selected;
  final double previewHeight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      key: ValueKey('player-skin-card-${skin.name}'),
      label: '${skin.label}，${skin.description}',
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      onTap: onTap,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary
              : scheme.outlineVariant.withValues(alpha: .25),
          borderRadius: BorderRadius.circular(24),
        ),
        child: MusicGlassSurface(
          radius: BorderRadius.circular(22),
          child: Material(
            color: selected
                ? scheme.primary.withValues(alpha: .08)
                : Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: onTap,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox(
                        height: previewHeight,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ExcludeSemantics(
                              child: CustomPaint(
                                painter: _SkinPreviewPainter(skin),
                              ),
                            ),
                            if (selected)
                              Positioned(
                                right: 7,
                                top: 7,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: scheme.primary,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    '使用中',
                                    style: TextStyle(
                                      color: scheme.onPrimary,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 15),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          skin.label,
                          style: TextStyle(
                            fontSize: 16,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          skin.description,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.45,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet snapshot of each stage's composition. It never starts a renderer.
class _SkinPreviewPainter extends CustomPainter {
  const _SkinPreviewPainter(this.skin);

  final PlayerSkin skin;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 320, size.height / 224);
    switch (skin) {
      case PlayerSkin.classic:
        _background(canvas, const [Color(0xFF60716B), Color(0xFF17232A)]);
        _album(canvas);
        _text(canvas, '此刻的旋律', const Offset(112, 166), 13,
            color: const Color(0xFFF1F3F2), weight: FontWeight.w600);
        _line(canvas, const Offset(113, 190), const Offset(207, 190),
            const Color(0x88FFFFFF), 2);
        _playback(canvas, 209);
      case PlayerSkin.poster:
        _background(canvas, const [Color(0xFF375B75), Color(0xFF152D42)]);
        _text(canvas, '07 / 24', const Offset(22, 20), 10,
            color: const Color(0xB3FFFFFF));
        _marker(canvas, const Rect.fromLTWH(23, 98, 178, 16),
            const Color(0xC9C58D57));
        _marker(canvas, const Rect.fromLTWH(23, 148, 218, 16),
            const Color(0xC9C58D57));
        _text(canvas, '让此刻', const Offset(24, 60), 43, weight: FontWeight.w900);
        _text(canvas, '慢慢回响', const Offset(24, 110), 43,
            weight: FontWeight.w900);
        canvas.save();
        canvas.translate(298, 30);
        canvas.rotate(math.pi / 2);
        _text(canvas, '此刻的旋律  /  DUCK MUSIC', Offset.zero, 10,
            color: const Color(0xB3FFFFFF));
        canvas.restore();
      case PlayerSkin.mist:
        _background(canvas, const [Color(0xFF385052), Color(0xFF142D31)]);
        _mist(canvas, const Color(0xFF8CA8A2));
        _text(canvas, '风从耳边经过', const Offset(36, 78), 29,
            color: const Color(0xFFF1F2DA), serif: true);
        _text(canvas, '把旋律留在这里', const Offset(80, 124), 22,
            color: const Color(0xB3DBE5D4), serif: true);
        _line(canvas, const Offset(29, 126), const Offset(202, 120),
            const Color(0x66C6D6C3), 1);
      case PlayerSkin.light:
        _background(canvas, const [Color(0xFF262344), Color(0xFF10141D)]);
        _beams(canvas, const Color(0xFFC0BAED), .48);
        _text(canvas, '听见', const Offset(46, 71), 42,
            color: const Color(0xFFF8EDD9), weight: FontWeight.w600);
        _text(canvas, '光的方向', const Offset(116, 125), 29,
            color: const Color(0xD9E7DCFD), weight: FontWeight.w500);
        _particles(canvas, const Color(0xFFD7C9F0), 12);
      case PlayerSkin.fireworks:
        _background(canvas, const [Color(0xFF37283C), Color(0xFF191A2B)]);
        _particles(canvas, const Color(0xFFFFD985), 22);
        _tiltedWords(canvas, '每一拍', const Offset(43, 66), -.09,
            const Color(0xFFF1B44F), const Color(0xFF32273D), 34);
        _tiltedWords(canvas, '都闪闪发亮', const Offset(69, 126), .06,
            const Color(0xFFD09CBA), const Color(0xFF35273F), 29);
      case PlayerSkin.lumiere:
        _background(canvas, const [Color(0xFF191D37), Color(0xFF0B111D)]);
        _beams(canvas, const Color(0xFFA8BCD8), .6);
        _particles(canvas, const Color(0xFFD8D9F5), 18);
        _text(canvas, '在  光  里', const Offset(62, 82), 34,
            color: const Color(0xFFF4EDDF), weight: FontWeight.w500);
        _text(canvas, '与  你  相  遇', const Offset(104, 131), 23,
            color: const Color(0xB3DBDAE9));
      case PlayerSkin.hanabi:
        _background(canvas, const [Color(0xFF39283A), Color(0xFF1A182C)]);
        _particles(canvas, const Color(0xFFF7A6C1), 22);
        _tiltedWords(canvas, '让快乐', const Offset(33, 68), -.08,
            const Color(0xFFF5AFCB), const Color(0xFF3A2941), 34);
        _tiltedWords(canvas, '盛大绽放', const Offset(99, 126), .08,
            const Color(0xFFF4DA8E), const Color(0xFF3A2941), 32);
        _burst(canvas, const Offset(268, 51), const Color(0xFFF3D9A1));
      case PlayerSkin.nebbia:
        _background(canvas, const [Color(0xFF284047), Color(0xFF101D29)]);
        _mist(canvas, const Color(0xFF7FA6AF));
        final rain = Paint()
          ..color = const Color(0x559BB9C4)
          ..strokeWidth = 1.1
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < 17; i++) {
          final x = (i * 59 + 17) % 320;
          final y = (i * 37 + 11) % 200;
          canvas.drawLine(Offset(x.toDouble(), y.toDouble()),
              Offset(x - 3.0, y + 17.0), rain);
        }
        _text(canvas, '雨落在窗前', const Offset(33, 82), 32,
            color: const Color(0xFFF2F1E0), serif: true);
        _text(canvas, '旋律仍在心间', const Offset(100, 131), 22,
            color: const Color(0xADDDDECD), serif: true);
    }
    canvas.restore();
  }

  void _background(Canvas canvas, List<Color> colors) {
    const rect = Rect.fromLTWH(0, 0, 320, 224);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(rect),
    );
  }

  void _album(Canvas canvas) {
    const rect = Rect.fromLTWH(106, 29, 108, 124);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(12)));
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF9EA98C), Color(0xFF3D6263), Color(0xFF243B47)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(rect),
    );
    canvas.drawCircle(
        const Offset(181, 61), 30, Paint()..color = const Color(0xFFD4D8AB));
    final hill = Path()
      ..moveTo(106, 114)
      ..quadraticBezierTo(147, 63, 177, 106)
      ..quadraticBezierTo(200, 123, 214, 97)
      ..lineTo(214, 154)
      ..lineTo(106, 154)
      ..close();
    canvas.drawPath(hill, Paint()..color = const Color(0xFF274D50));
    canvas.restore();
  }

  void _playback(Canvas canvas, double y) {
    canvas.drawCircle(
        Offset(160, y), 6, Paint()..color = const Color(0xE6FFFFFF));
    for (final x in [134.0, 186.0]) {
      _line(canvas, Offset(x - 3, y), Offset(x + 3, y), const Color(0xB3FFFFFF),
          3);
    }
  }

  void _mist(Canvas canvas, Color color) {
    for (var i = 0; i < 4; i++) {
      final rect = Rect.fromCircle(
          center: Offset(45 + i * 82.0, 70 + (i % 2) * 100.0), radius: 110);
      canvas.drawOval(
        rect,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withValues(alpha: .22), color.withValues(alpha: 0)],
          ).createShader(rect),
      );
    }
  }

  void _beams(Canvas canvas, Color color, double alpha) {
    for (var i = 0; i < 3; i++) {
      final x = 70 + i * 85.0;
      final path = Path()
        ..moveTo(x, -30)
        ..lineTo(x + 10, -30)
        ..lineTo(x - 30, 224)
        ..lineTo(x - 120, 224)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: .01),
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ).createShader(const Rect.fromLTWH(0, 0, 320, 224)),
      );
    }
  }

  void _particles(Canvas canvas, Color color, int count) {
    for (var i = 0; i < count; i++) {
      final x = (i * 67 + 13) % 320;
      final y = (i * 43 + 19) % 224;
      canvas.drawCircle(
        Offset(x.toDouble(), y.toDouble()),
        i % 3 == 0 ? 2 : 1,
        Paint()..color = color.withValues(alpha: i % 2 == 0 ? .65 : .3),
      );
    }
  }

  void _tiltedWords(Canvas canvas, String text, Offset offset, double angle,
      Color background, Color foreground, double fontSize) {
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.rotate(angle);
    final width = text.length * fontSize + 17;
    _marker(canvas, Rect.fromLTWH(-7, -3, width, fontSize * 1.25), background);
    _text(canvas, text, Offset.zero, fontSize,
        color: foreground, weight: FontWeight.w800);
    canvas.restore();
  }

  void _burst(Canvas canvas, Offset center, Color color) {
    for (var i = 0; i < 8; i++) {
      final angle = i * math.pi / 4;
      final vector = Offset(math.cos(angle), math.sin(angle));
      _line(canvas, center + vector * 10, center + vector * 20, color, 2);
    }
  }

  void _marker(Canvas canvas, Rect rect, Color color) {
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()..color = color);
  }

  void _line(Canvas canvas, Offset from, Offset to, Color color, double width) {
    canvas.drawLine(
      from,
      to,
      Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
  }

  void _text(Canvas canvas, String text, Offset offset, double fontSize,
      {Color color = Colors.white,
      FontWeight weight = FontWeight.w400,
      bool serif = false}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          height: 1.1,
          fontWeight: weight,
          fontFamily: serif ? 'serif' : null,
          fontStyle: serif ? FontStyle.italic : FontStyle.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
    painter.dispose();
  }

  @override
  bool shouldRepaint(covariant _SkinPreviewPainter oldDelegate) =>
      oldDelegate.skin != skin;
}
