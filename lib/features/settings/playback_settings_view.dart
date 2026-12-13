import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/config/audio_quality_policy.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/glass.dart';
import '../../widgets/music_page_background.dart';
import '../player/equalizer_view.dart';
import 'lyric_settings_view.dart';
import 'settings_components.dart';

class PlaybackSettingsView extends StatelessWidget {
  const PlaybackSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    return Scaffold(
      appBar: GAppBar(
        title: '播放设置',
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: MusicPageBackground(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
              18, 4, 18, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            const SettingsSection('智能衔接'),
            SettingsGroup(children: [
              SettingsRow(
                icon: Icons.blur_on_rounded,
                title: '智能衔接',
                subtitle: '歌曲自然播完时使用 AutoMix 平滑淡出淡入',
                trailing: SettingsSwitch(
                  value: settings.autoMix,
                  onChanged: settings.setAutoMix,
                ),
                onToggle: settings.setAutoMix,
                toggleValue: settings.autoMix,
              ),
            ]),
            const SettingsSection('播放'),
            SettingsGroup(children: [
              SettingsRow(
                icon: Icons.graphic_eq_rounded,
                title: '播放音质',
                value: qualityLabelForSource(settings.source,
                    settings.qualityForSource(settings.source)),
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
                subtitle: '播放失败时跳到下一首；登录与会员错误仍会提示',
                trailing: SettingsSwitch(
                  value: settings.autoSkipUnplayable,
                  onChanged: settings.setAutoSkipUnplayable,
                ),
                onToggle: settings.setAutoSkipUnplayable,
                toggleValue: settings.autoSkipUnplayable,
              ),
              const SettingsRow(
                icon: Icons.light_mode_outlined,
                title: '播放页常亮',
                value: '暂不可用',
              ),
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
            const SettingsSection('歌词'),
            SettingsGroup(children: [
              const SettingsRow(
                icon: Icons.lyrics_outlined,
                title: '优先逐字歌词',
                value: '暂不可用',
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
                value:
                    '${settings.lyricFontSize} · ${settings.lyricFontStyle.label}',
                onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(
                    builder: (_) => const LyricSettingsView())),
              ),
            ]),
          ],
        ),
      ),
    );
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
