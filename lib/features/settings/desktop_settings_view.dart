import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:provider/provider.dart';

import '../../core/services/desktop_integration_service.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/glass.dart';
import 'settings_components.dart';
import 'desktop_appearance.dart';
import 'desktop_settings_controls.dart';
import '../home/desktop_navigation.dart';

class DesktopSettingsView extends StatelessWidget {
  const DesktopSettingsView({super.key, this.embedded = false});
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final integration = context.watch<DesktopIntegrationService?>();
    final desktop = Platform.isMacOS || Platform.isWindows;
    return Scaffold(
      backgroundColor: embedded ? Colors.transparent : null,
      appBar: embedded
          ? null
          : GAppBar(
              title: '桌面与快捷键',
              onBack: () => Navigator.of(context).maybePop(),
            ),
      body: ListView(
        padding: embedded
            ? const EdgeInsets.only(bottom: 40)
            : const EdgeInsets.fromLTRB(20, 6, 20, 40),
        children: [
          if (Theme.of(context).platform == TargetPlatform.macOS)
            _MacWindowOptions(settings),
          if (integration != null) ...[
            const SettingsSection('全局快捷键'),
            SettingsGroup(
              children: [
                SettingsRow(
                  icon: Icons.keyboard_outlined,
                  title: '启用全局快捷键',
                  subtitle: desktop ? '系统媒体键仍由系统媒体会话处理' : '当前平台不支持系统级快捷键',
                  trailing: SettingsSwitch(
                    value: settings.globalShortcutsEnabled,
                    onChanged: desktop
                        ? settings.setGlobalShortcutsEnabled
                        : (_) => _message(context, '当前平台不支持全局快捷键'),
                  ),
                  onToggle: desktop
                      ? settings.setGlobalShortcutsEnabled
                      : (_) => _message(context, '当前平台不支持全局快捷键'),
                ),
                for (final spec in playbackShortcutSpecs)
                  _shortcutRow(context, spec, settings, integration),
              ],
            ),
            const SettingsSection('窗口与歌词'),
            SettingsGroup(
              children: [
                for (final spec in windowShortcutSpecs)
                  _shortcutRow(context, spec, settings, integration),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _shortcutRow(
    BuildContext context,
    DesktopShortcutSpec spec,
    SettingsController settings,
    DesktopIntegrationService integration,
  ) {
    final raw = settings.shortcutBindings[spec.id];
    final error = integration.errorFor(spec.id);
    return SettingsRow(
      icon: _iconFor(spec.id),
      title: spec.title,
      subtitle: error ?? spec.subtitle,
      value: raw == null ? '未设置' : _bindingLabel(raw),
      onTap: integration.supported
          ? () => _record(context, spec, settings, raw, integration)
          : null,
    );
  }

  Future<void> _record(
    BuildContext context,
    DesktopShortcutSpec spec,
    SettingsController settings,
    String? raw,
    DesktopIntegrationService integration,
  ) async {
    HotKey? initial;
    if (raw != null) {
      try {
        initial = HotKey.fromJson(
          Map<String, dynamic>.from(jsonDecode(raw) as Map),
        );
      } catch (_) {}
    }
    HotKey? recorded = initial;
    final result = await showDialog<Object?>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('设置${spec.title}'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(spec.subtitle),
                const SizedBox(height: 18),
                Container(
                  height: 64,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: glassHairline(context)),
                  ),
                  child: HotKeyRecorder(
                    initalHotKey: initial,
                    onHotKeyRecorded: (hotKey) {
                      recorded = HotKey(
                        key: hotKey.key,
                        modifiers: hotKey.modifiers,
                        scope: HotKeyScope.system,
                      );
                      setDialogState(() {});
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '请按下至少包含一个修饰键的组合键',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            if (initial != null)
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop('clear'),
                child: const Text('清除'),
              ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed:
                  recorded == null || (recorded!.modifiers?.isEmpty ?? true)
                      ? null
                      : () => Navigator.of(dialogContext).pop(recorded),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (result == 'clear') {
      await settings.setShortcutBinding(spec.id, null);
      return;
    }
    if (result is! HotKey) return;
    await settings.setShortcutBinding(
      spec.id,
      jsonEncode(result.toJson()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!context.mounted) return;
    final error = integration.errorFor(spec.id);
    _message(context, error ?? '${spec.title}快捷键已生效');
  }

  String _bindingLabel(String raw) {
    try {
      final hotKey = HotKey.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
      return hotKey.debugName
          .replaceAll('Meta', Platform.isMacOS ? '⌘' : 'Win')
          .replaceAll('Control', Platform.isMacOS ? '⌃' : 'Ctrl')
          .replaceAll('Alt', Platform.isMacOS ? '⌥' : 'Alt')
          .replaceAll('Shift', Platform.isMacOS ? '⇧' : 'Shift');
    } catch (_) {
      return '未设置';
    }
  }

  IconData _iconFor(String id) => switch (id) {
        'playPause' => Icons.play_arrow_rounded,
        'previous' => Icons.skip_previous_rounded,
        'next' => Icons.skip_next_rounded,
        'volumeUp' => Icons.volume_up_rounded,
        'volumeDown' => Icons.volume_down_rounded,
        'mute' => Icons.volume_off_rounded,
        'favorite' => Icons.favorite_border_rounded,
        'loop' => Icons.repeat_rounded,
        'shuffle' => Icons.shuffle_rounded,
        'window' => Icons.web_asset_rounded,
        'search' => Icons.search_rounded,
        _ => Icons.lyrics_outlined,
      };

  static void _message(BuildContext context, String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}

class _MacWindowOptions extends StatelessWidget {
  const _MacWindowOptions(this.settings);
  final SettingsController settings;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final controls = DesktopSettingsControls(context);

    Widget note(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 7, 14, 0),
        child: Text(text,
            style: controls.caption.copyWith(fontWeight: FontWeight.w400)));

    Widget
        picker<T extends Object>(String title, Map<T, String> values, T current,
                ValueChanged<T> change) =>
            Padding(
                padding: const EdgeInsets.fromLTRB(10, 12, 10, 11),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Text(title,
                              style: const TextStyle(
                                  fontSize: 15,
                                  height: 1.4,
                                  fontWeight: FontWeight.w700))),
                      const SizedBox(height: 10),
                      Row(children: [
                        for (final e in values.entries) ...[
                          if (e.key != values.keys.first)
                            const SizedBox(width: 4),
                          Expanded(
                              child: Semantics(
                                  selected: current == e.key,
                                  child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 44),
                                          visualDensity: VisualDensity.standard,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 3),
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(11)),
                                          side: BorderSide(
                                              color: current == e.key
                                                  ? desktopAccent
                                                  : Colors.transparent),
                                          foregroundColor: current == e.key
                                              ? desktopAccent
                                              : scheme.onSurface,
                                          backgroundColor: current == e.key
                                              ? desktopAccent.withValues(
                                                  alpha: .12)
                                              : scheme.onSurface
                                                  .withValues(alpha: .04)),
                                      onPressed: () => change(e.key),
                                      child:
                                          Text(e.value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600), textAlign: TextAlign.center))))
                        ]
                      ])
                    ]));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      controls.section('窗口', first: true),
      controls.group([
        _WindowScale(settings),
        controls.row(
            '关闭窗口时',
            controls.menu('关闭窗口时', const {true: '隐藏窗口，保留菜单栏图标', false: '退出应用'},
                settings.hideOnClose, settings.setHideOnClose,
                plain: true)),
      ]),
      note('缩放仅在本机横向宽窗生效，紧凑窗口使用 100%。'),
      controls.section('状态栏歌词'),
      controls.group([
        controls.toggle(
            '状态栏歌词', settings.statusBarLyrics, settings.setStatusBarLyrics),
        picker('显示形态', {false: '单行精排', true: '紧凑双行'}, settings.statusDouble,
            settings.setStatusDouble),
        Tooltip(
            message: '双行模式下优先显示译文，无译文时显示下一句',
            child: controls.toggle('显示翻译', settings.statusTranslation,
                settings.setStatusTranslation)),
        picker('歌词配色', SettingsController.statusColors, settings.statusColor,
            settings.setStatusColor),
        picker('最大宽度', SettingsController.statusWidths, settings.statusWidth,
            settings.setStatusWidth),
        controls.row(
            '暂停时显示',
            controls.menu('暂停时显示', SettingsController.statusPauses,
                settings.statusPaused, settings.setStatusPaused)),
      ]),
      note('刘海屏会自动避让摄像头区域，空间不足时会缩短歌词显示宽度。'),
      controls.section('应用内快捷键'),
      controls.group([
        for (final entry in const {
          '播放 / 暂停': 'Space',
          '上一首 / 下一首': '⌘← ⌘→',
          '快退 / 快进 10 秒': '⌥⌘← ⌥⌘→',
          '音量 + / −': '⌘↑ ⌘↓',
          '静音 / 恢复': '⌥⌘↓',
          '喜欢 / 取消喜欢': '⌘L',
          '随机播放': '⌘S',
          '切换循环模式': '⌘R',
          '歌词面板': '⌃⌘U',
          '播放队列': '⌥⌘U',
          '全屏播放页': '⇧⌘F',
          '切换窗口全屏': '⌃⌘F',
          '桌面 / 状态栏歌词': '⌘D',
          '搜索': '⌘F',
          '首页 / 媒体库 / 设置': '⌘1 ⌘2 ⌘3',
          '桌面与快捷键设置': '⌘,',
          '关闭面板 / 返回': 'Esc'
        }.entries)
          LayoutBuilder(
              builder: (context, box) => controls.row(
                  entry.key,
                  ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .50),
                      child: Wrap(
                          spacing: 5,
                          runSpacing: 4,
                          alignment: WrapAlignment.end,
                          children: [
                            for (final key in entry.value.split(' '))
                              Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                      color: scheme.onSurface
                                          .withValues(alpha: .045),
                                      borderRadius: BorderRadius.circular(6)),
                                  child: Text(key,
                                      style: const TextStyle(
                                          fontSize: 12,
                                          height: 1.25,
                                          fontWeight: FontWeight.w600)))
                          ])),
                  height: 51))
      ]),
      note('窗口在前台且没有输入框聚焦时生效。')
    ]);
  }
}

class _WindowScale extends StatefulWidget {
  const _WindowScale(this.settings);
  final SettingsController settings;
  @override
  State<_WindowScale> createState() => _WindowScaleState();
}

class _WindowScaleState extends State<_WindowScale> {
  int? _preview;
  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final percent = _preview ?? settings.desktopScale;
    return Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
              onTap: () => showDesktopScalePicker(context, settings),
              child: Row(children: [
                const Expanded(
                    child: Text('界面缩放',
                        style: TextStyle(
                            fontSize: 14,
                            height: 1.3,
                            fontWeight: FontWeight.w600))),
                Text('$percent%',
                    style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant))
              ])),
          const SizedBox(height: 7),
          SizedBox(
              height: 32,
              child: Semantics(
                  label: '界面缩放',
                  child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2,
                        activeTrackColor: desktopAccent,
                        inactiveTrackColor: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: .1),
                        thumbColor: Colors.white,
                        thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 14, elevation: 3),
                      ),
                      child: Slider(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          value: percent.toDouble(),
                          min: SettingsController.minDesktopScale.toDouble(),
                          max: SettingsController.maxDesktopScale.toDouble(),
                          semanticFormatterCallback: (value) =>
                              '${value.round()}%',
                          // Keep the slider stationary until the pointer is released.
                          onChanged: (v) =>
                              setState(() => _preview = v.round()),
                          onChangeEnd: (v) {
                            settings.setDesktopScale(v.round());
                            setState(() => _preview = null);
                          }))))
        ]));
  }
}
