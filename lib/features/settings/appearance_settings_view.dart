import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/app_icon_service.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/glass.dart';
import '../../widgets/music_page_background.dart';
import '../player/player_skin_stage.dart';
import 'settings_components.dart';
import 'desktop_appearance.dart';
import 'library_order_view.dart';

class AppearanceSettingsView extends StatelessWidget {
  const AppearanceSettingsView({super.key, this.embedded = false});
  final bool embedded;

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
        if (const {
          TargetPlatform.macOS,
          TargetPlatform.windows,
          TargetPlatform.linux
        }.contains(Theme.of(context).platform))
          SettingsRow(
            icon: Icons.zoom_in,
            title: '界面缩放',
            value: '${settings.desktopScale}%',
            onTap: () => showDesktopScalePicker(context, settings),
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
      ..._appIconSection(context),
      const SettingsSection('资料库'),
      SettingsGroup(children: [
        SettingsRow(
            icon: Icons.library_music_outlined,
            title: '资料库分类顺序',
            subtitle: '${settings.libraryOrder.first.label}优先',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const LibraryOrderView(),
                )))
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
        SettingsRow(
          icon: Icons.blur_on_rounded,
          iconColor: const Color(0xFF5AC8FA),
          title: '玻璃质量',
          subtitle: '自动会按帧率降级模糊，低端机更流畅省电',
          value: const {
            'auto': '自动',
            'detailed': '全效',
            'smooth': '流畅',
          }[settings.glassQuality],
          onTap: () => _pickGlassQuality(context, settings),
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
        backgroundColor: embedded ? Colors.transparent : null,
        appBar: embedded
            ? null
            : GAppBar(
                title: '外观与显示', onBack: () => Navigator.of(context).maybePop()),
        body: MusicPageBackground(
            child: ListView(
                padding: EdgeInsets.fromLTRB(
                    18, 4, 18, 32 + MediaQuery.paddingOf(context).bottom),
                children: children)));
  }

  /// 节日图标：自动模式按日期切换（春节/中秋/圣诞/元旦），
  /// 手动点选任意图标即关闭自动，不再被覆盖。
  List<Widget> _appIconSection(BuildContext context) {
    final controller = context.watch<AppIconController?>();
    if (controller == null) return const [];
    return [
      const SettingsSection('应用图标'),
      SettingsGroup(children: [
        SettingsRow(
          icon: Icons.celebration_outlined,
          iconColor: const Color(0xFFFF9500),
          title: '节日自动切换',
          subtitle: controller.auto
              ? '当前：${controller.applied.label}图标 · 手动选择后自动关闭'
              : '手动选择后不再自动切换',
          trailing: SettingsSwitch(
            value: controller.auto,
            onChanged: controller.setAuto,
          ),
          onToggle: controller.setAuto,
          toggleValue: controller.auto,
        ),
        _AppIconPicker(controller: controller),
      ]),
      if (!controller.supported)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Text(
            '当前平台不支持更换桌面图标，选择会保存并在手机上生效。',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
    ];
  }

  Future<void> _pickGlassQuality(
      BuildContext context, SettingsController settings) async {
    final value = await showSettingsPicker<String>(
      context,
      title: '玻璃质量',
      current: settings.glassQuality,
      options: const [
        (value: 'auto', label: '自动', detail: '按帧率自动降级模糊'),
        (value: 'detailed', label: '全效', detail: '始终全模糊 + 光泽'),
        (value: 'smooth', label: '流畅', detail: '小半径模糊，更省电'),
      ],
    );
    if (value != null) await settings.setGlassQuality(value);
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

/// 六款图标预览网格：点选即手动切换（同时关闭自动模式）。
class _AppIconPicker extends StatelessWidget {
  const _AppIconPicker({required this.controller});

  final AppIconController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final choice in AppIconChoice.values)
            _AppIconOption(
              choice: choice,
              selected: controller.highlighted == choice,
              accent: scheme.primary,
              labelColor: scheme.onSurfaceVariant,
              onTap: () => controller.selectManually(choice),
            ),
        ],
      ),
    );
  }
}

class _AppIconOption extends StatelessWidget {
  const _AppIconOption({
    required this.choice,
    required this.selected,
    required this.accent,
    required this.labelColor,
    required this.onTap,
  });

  final AppIconChoice choice;
  final bool selected;
  final Color accent;
  final Color labelColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${choice.label}图标',
      child: GPressScale(
        scale: .94,
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: PlatformMotion.duration(context, Motion.fast),
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(17),
                border: Border.all(
                  color: selected ? accent : Colors.transparent,
                  width: 2,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: Image.asset(
                  choice.previewAsset,
                  width: 54,
                  height: 54,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              choice.label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                color: selected ? accent : labelColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
