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
    final children = <Widget>[
      const SettingsSection('常规', first: true),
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
      const SettingsSection('资料库'),
      const SettingsGroup(children: [
        SettingsRow(
            icon: Icons.library_music_outlined, title: '资料库分类顺序', value: '暂不可用')
      ]),
      const SettingsSection('实验性功能', beta: true),
      SettingsGroup(children: [
        SettingsRow(
          icon: Icons.water_drop_rounded,
          iconColor: const Color(0xFF786BFF),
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
          icon: Icons.image_outlined,
          iconColor: const Color(0xFFFF376D),
          title: '动态歌曲封面',
          subtitle: '为支持的歌曲播放动态封面',
          trailing: SettingsSwitch(
            value: settings.animatedArtwork,
            onChanged: settings.setAnimatedArtwork,
          ),
          onToggle: settings.setAnimatedArtwork,
          toggleValue: settings.animatedArtwork,
        ),
        const SettingsRow(
          icon: Icons.graphic_eq_rounded,
          iconColor: Color(0xFF34C759),
          title: '音乐节奏响应',
          subtitle: '流体随低频节奏改变速度',
          value: '暂不可用',
        ),
        SettingsRow(
          icon: Icons.layers_outlined,
          iconColor: const Color(0xFF24A9DA),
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
          '实验性视觉效果可能会增加设备耗电与发热。',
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
    ];
    if (PlatformMotion.isAndroid(context) &&
        MediaQuery.sizeOf(context).width < 840) {
      return PhoneSettingsPage(title: '外观与显示', children: children);
    }
    return Scaffold(
        appBar: GAppBar(
            title: '外观与显示', onBack: () => Navigator.of(context).maybePop()),
        body: MusicPageBackground(
            child: ListView(
                padding: EdgeInsets.fromLTRB(
                    18, 4, 18, 32 + MediaQuery.paddingOf(context).bottom),
                children: children)));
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
