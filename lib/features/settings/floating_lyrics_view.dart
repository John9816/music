import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/services/floating_lyrics_service.dart';
import 'settings_components.dart';

class FloatingLyricsView extends StatelessWidget {
  const FloatingLyricsView({super.key});

  @override
  Widget build(BuildContext context) {
    final service = FloatingLyricsService.instance;
    final scheme = Theme.of(context).colorScheme;
    Widget note(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
        child: Text(text,
            style: TextStyle(
                color: scheme.onSurfaceVariant, fontSize: 12, height: 1.4)));
    Widget toggle(String title, String key) {
      final value = key == 'enabled' ? service.active : service.flag(key);
      void update(bool next) {
        if (key == 'enabled' && next && !service.granted) {
          service.authorize(enable: true);
        } else {
          service.change(key, next);
        }
      }

      return SettingsRow(
          icon: Icons.lyrics_outlined,
          title: title,
          onToggle: update,
          trailing: SettingsSwitch(value: value, onChanged: update));
    }

    Widget choice(String title, String key, List<String> options) {
      final current = service.number(key);
      return SettingsRow(
          icon: Icons.tune,
          title: title,
          value: options[current],
          onTap: () async {
            final picked = await showSettingsPicker<int>(context,
                title: title,
                current: current,
                options: [
                  for (var i = 0; i < options.length; i++)
                    (value: i, label: options[i], detail: null)
                ]);
            if (picked != null) service.change(key, picked);
          });
    }

    Widget slider(String title, String key, int min, int max,
        {String unit = ''}) {
      final value = service.number(key);
      return Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 14, 5),
          child: Column(children: [
            Row(children: [
              Expanded(
                  child: Text(title, style: const TextStyle(fontSize: 14))),
              Text('$value$unit',
                  style:
                      TextStyle(fontSize: 13, color: scheme.onSurfaceVariant))
            ]),
            Semantics(
                label: title,
                child: Slider(
                    value: value.toDouble(),
                    min: min.toDouble(),
                    max: max.toDouble(),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    onChanged: (v) {
                      if (v.round() != value) service.change(key, v.round());
                    }))
          ]));
    }

    return ListenableBuilder(
        listenable: service,
        builder: (_, __) => PhoneSettingsPage(title: '悬浮歌词', children: [
              const SettingsSection('悬浮歌词', first: true),
              if (!Platform.isAndroid)
                note('悬浮歌词仅支持 Android。')
              else ...[
                SettingsGroup(children: [
                  toggle('显示悬浮歌词', 'enabled'),
                  if (!service.granted)
                    SettingsRow(
                        icon: Icons.settings_outlined,
                        title: '前往系统授权',
                        onTap: () => service.authorize())
                ]),
                if (service.error != null)
                  note(service.error!)
                else if (!service.granted)
                  note('需要允许 TuneFreeNext 显示在其他应用上层。'),
                const SettingsSection('操作'),
                SettingsGroup(children: [toggle('锁定歌词', 'locked')]),
                note(service.flag('locked')
                    ? '歌词已锁定，触摸会穿透浮窗。关闭锁定后可拖动或操作歌词。'
                    : '点按歌词展开控制条，可以切歌、暂停、锁定或隐藏；上下拖动调整位置。'),
                const SettingsSection('样式'),
                SettingsGroup(children: [
                  toggle('显示翻译', 'translation'),
                  choice('文字对齐', 'align', ['左对齐', '居中', '右对齐']),
                  choice('歌词主题', 'theme', ['自动', '白色', '黑色']),
                  slider('歌词字号', 'size', 12, 36),
                  slider('背景强度', 'strength', 0, 100, unit: '%'),
                  SettingsRow(
                      icon: Icons.restore,
                      title: '重置位置与样式',
                      trailing: const SizedBox.shrink(),
                      onTap: service.reset)
                ]),
                note('较长的歌词会先缩小字号，仍放不下时随演唱进度横向滚动。'),
              ]
            ]));
  }
}
