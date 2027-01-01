import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import '../../core/player/lrc_parser.dart';
import '../home/desktop_navigation.dart';
import 'package:provider/provider.dart';

import '../../core/config/audio_quality_policy.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/glass.dart';
import '../../widgets/music_page_background.dart';
import '../../widgets/async_cover.dart';
import '../../core/models/song.dart';
import '../../core/player/player_controller.dart';
import '../player/equalizer_view.dart';
import 'lyric_settings_view.dart';
import 'settings_components.dart';
import 'desktop_settings_controls.dart';

part 'desktop_playback_settings.dart';

class PlaybackSettingsView extends StatelessWidget {
  const PlaybackSettingsView({super.key, this.embedded = false});
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    if (embedded) return _DesktopPlaybackSettings(settings);
    final children = <Widget>[
      SettingsGroup(children: [
        _AutoMixPreview(settings: settings),
      ]),
      Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
          child: Text('仅标准与高品质参与，衔接播放时不使用均衡器。',
              style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant))),
      const SettingsSection('播放'),
      SettingsGroup(children: [
        SettingsRow(
          icon: Icons.graphic_eq_rounded,
          title: '播放音质',
          value: qualityLabelForSource(
              settings.source, settings.qualityForSource(settings.source)),
          onTap: () => _pickQuality(context, settings),
        ),
        const SettingsRow(
          icon: Icons.speaker_group_outlined,
          title: '与其他应用同时播放',
          value: '暂不可用',
        ),
        SettingsRow(
          icon: Icons.skip_next_rounded,
          title: '跳过无法播放的歌曲',
          trailing: SettingsSwitch(
            value: settings.autoSkipUnplayable,
            onChanged: settings.setAutoSkipUnplayable,
          ),
          onToggle: settings.setAutoSkipUnplayable,
          toggleValue: settings.autoSkipUnplayable,
        ),
        SettingsRow(
          icon: Icons.light_mode_outlined,
          title: '播放页常亮',
          trailing: SettingsSwitch(
              value: settings.keepPlayerAwake,
              onChanged: settings.setKeepPlayerAwake),
          onToggle: settings.setKeepPlayerAwake,
          toggleValue: settings.keepPlayerAwake,
        ),
      ]),
      const SettingsSection('歌词'),
      SettingsGroup(children: [
        SettingsRow(
          icon: Icons.lyrics_outlined,
          title: '优先逐字歌词',
          trailing: SettingsSwitch(
              value: settings.preferWordLyrics,
              onChanged: settings.setPreferWordLyrics),
          onToggle: settings.setPreferWordLyrics,
          toggleValue: settings.preferWordLyrics,
        ),
        const SettingsRow(
          icon: Icons.bluetooth_rounded,
          title: '蓝牙歌词',
          value: '暂不可用',
        ),
        SettingsRow(
          icon: Icons.text_fields_rounded,
          title: '歌词显示',
          subtitle: '字体大小、字形样式与实时预览',
          value: '${settings.lyricFontSize} · ${settings.lyricFontStyle.label}',
          onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const LyricSettingsView())),
        ),
      ]),
      const SettingsSection('更多播放选项'),
      SettingsGroup(children: [
        SettingsRow(
          icon: Icons.shuffle_on_rounded,
          title: '自动换源',
          subtitle: '解析失败时，在其他音源匹配同名歌曲继续播放',
          trailing: SettingsSwitch(
            value: settings.autoSourceFallback,
            onChanged: settings.setAutoSourceFallback,
          ),
          onToggle: settings.setAutoSourceFallback,
          toggleValue: settings.autoSourceFallback,
        ),
        SettingsRow(
          icon: Icons.equalizer_rounded,
          title: '均衡器',
          subtitle: '预设、频段与输出保护',
          onTap: () => showEqualizer(context),
        ),
      ]),
    ];
    if (PlatformMotion.isAndroid(context) &&
        MediaQuery.sizeOf(context).width < 840) {
      return PhoneSettingsPage(title: '播放设置', children: children);
    }
    return Scaffold(
        appBar: GAppBar(
            title: '播放设置', onBack: () => Navigator.of(context).maybePop()),
        body: MusicPageBackground(
            child: ListView(
                padding: EdgeInsets.fromLTRB(
                    18, 4, 18, 32 + MediaQuery.paddingOf(context).bottom),
                children: children)));
  }

  Future<void> _pickQuality(
      BuildContext context, SettingsController settings) async {
    final source = settings.source;
    final value = await showSettingsPicker<String>(
      context,
      title: '${sourceDisplayName(source)}播放音质',
      current: settings.qualityForSource(source),
      options: qualityOptionsForSource(source)
          .map((option) =>
              (value: option.id, label: option.label, detail: option.detail))
          .toList(),
    );
    if (value != null) await settings.setQualityForSource(source, value);
  }
}

class _AutoMixPreview extends StatelessWidget {
  const _AutoMixPreview({required this.settings});
  final SettingsController settings;
  @override
  Widget build(BuildContext context) {
    final songs = context
        .select<PlayerController?, List<Song>>((p) => p?.queue ?? const []);
    return Column(children: [
      SettingsRow(
          icon: Icons.blur_on_rounded,
          title: '智能衔接',
          trailing: SettingsSwitch(
              value: settings.autoMix, onChanged: settings.setAutoMix),
          onToggle: settings.setAutoMix,
          toggleValue: settings.autoMix),
      LayoutBuilder(builder: (context, box) {
        final width = box.maxWidth - 28;
        Widget track(int index, Color color) => Container(
            width: width * .71,
            height: 40,
            decoration: BoxDecoration(
                color: color.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(9)),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(children: [
              AsyncCover(
                  url: songs.length > index ? songs[index].album.picUrl : null,
                  size: 25.4,
                  radius: 5),
              const SizedBox(width: 12),
              Expanded(
                  child: CustomPaint(
                      painter: _MixWave(color),
                      size: const Size(double.infinity, 26))),
            ]));
        return SizedBox(
            height: 113,
            child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                child: Stack(children: [
                  Positioned(
                      left: 0,
                      top: 0,
                      child: track(0, const Color(0xFFEC356F))),
                  Positioned(
                      right: 0,
                      bottom: 0,
                      child: track(1, const Color(0xFF168DFF))),
                  Positioned(
                      left: width * .84,
                      top: 0,
                      bottom: 0,
                      child: Container(
                          width: 1.2,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
                ])));
      }),
    ]);
  }
}

class _MixWave extends CustomPainter {
  const _MixWave(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 38; i++) {
      final x = i * size.width / 38;
      final height = size.height * (.2 + ((i * 7 + i ~/ 3) % 13) / 18);
      canvas.drawLine(Offset(x, (size.height - height) / 2),
          Offset(x, (size.height + height) / 2), paint);
    }
  }

  @override
  bool shouldRepaint(_MixWave oldDelegate) => oldDelegate.color != color;
}
