import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/settings/settings_controller.dart';
import '../../widgets/glass.dart';
import '../../widgets/music_page_background.dart';
import '../player/player_skin_stage.dart';
import 'settings_components.dart';

class AppearanceSettingsView extends StatelessWidget {
  const AppearanceSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    return Scaffold(
      appBar: GAppBar(
        title: '外观与显示',
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: MusicPageBackground(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
              18, 4, 18, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            const SettingsSection('常规'),
            SettingsGroup(children: [
              SettingsRow(
                icon: Icons.brightness_6_outlined,
                title: '深浅模式',
                value: const {
                  'system': '跟随系统',
                  'dark': '深色',
                  'light': '浅色',
                }[settings.themeModeId],
                onTap: () => _pickThemeMode(context, settings),
              ),
              SettingsRow(
                icon: Icons.motion_photos_off_outlined,
                title: '减弱动态效果',
                trailing: SettingsSwitch(
                  value: settings.reduceMotion,
                  onChanged: settings.setReduceMotion,
                ),
                onToggle: settings.setReduceMotion,
                toggleValue: settings.reduceMotion,
              ),
            ]),
            const SettingsSection('实验性功能'),
            SettingsGroup(children: [
              SettingsRow(
                icon: Icons.blur_on_rounded,
                title: '动态流体背景',
                subtitle: '背景随歌曲封面色彩流动',
                trailing: SettingsSwitch(
                  value: settings.fluidBackground,
                  onChanged: settings.setFluidBackground,
                ),
                onToggle: settings.setFluidBackground,
                toggleValue: settings.fluidBackground,
              ),
              SettingsRow(
                icon: Icons.album_outlined,
                title: '动态歌曲封面',
                subtitle: '播放时轻柔移动封面',
                trailing: SettingsSwitch(
                  value: settings.animatedArtwork,
                  onChanged: settings.setAnimatedArtwork,
                ),
                onToggle: settings.setAnimatedArtwork,
                toggleValue: settings.animatedArtwork,
              ),
              const SettingsRow(
                icon: Icons.graphic_eq_rounded,
                title: '音乐节奏响应',
                value: '暂不可用',
              ),
              SettingsRow(
                icon: Icons.water_drop_outlined,
                title: '液态玻璃导航',
                subtitle: '导航与播放条呈现玻璃质感',
                trailing: SettingsSwitch(
                  value: settings.liquidNavigation,
                  onChanged: settings.setLiquidNavigation,
                ),
                onToggle: settings.setLiquidNavigation,
                toggleValue: settings.liquidNavigation,
              ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Text(
                '动态视觉效果可能会增加设备耗电与发热。',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SettingsSection('播放页'),
            SettingsGroup(children: [
              SettingsRow(
                icon: Icons.palette_outlined,
                title: '播放页皮肤',
                value: settings.playerSkin.label,
                onTap: () => showPlayerSkins(context),
              ),
              SettingsRow(
                icon: Icons.gradient_rounded,
                title: '封面氛围渐变',
                subtitle: '预取下一首封面，让播放页背景平滑过渡',
                trailing: SettingsSwitch(
                  value: settings.crossfadeArtwork,
                  onChanged: settings.setCrossfadeArtwork,
                ),
                onToggle: settings.setCrossfadeArtwork,
                toggleValue: settings.crossfadeArtwork,
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Future<void> _pickThemeMode(
      BuildContext context, SettingsController settings) async {
    final value = await showSettingsPicker<String>(
      context,
      title: '深浅模式',
      current: settings.themeModeId,
      options: const [
        (value: 'system', label: '跟随系统', detail: null),
        (value: 'dark', label: '深色', detail: null),
        (value: 'light', label: '浅色', detail: null),
      ],
    );
    if (value != null) await settings.setThemeMode(value);
  }
}
