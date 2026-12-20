import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/config/app_config.dart';
import '../../core/config/audio_quality_policy.dart';
import '../../core/services/cache_service.dart';
import '../../core/settings/download_preferences.dart';
import '../../core/settings/settings_controller.dart';
import 'settings_components.dart';

class DownloadSettingsView extends StatefulWidget {
  const DownloadSettingsView({super.key});
  @override
  State<DownloadSettingsView> createState() => _DownloadSettingsViewState();
}

class _DownloadSettingsViewState extends State<DownloadSettingsView> {
  late final _loading = DownloadPreferences.load();
  Future<void> _save(Future<bool> change) async {
    try {
      if (!await change) throw StateError('save');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('下载设置保存失败')));
      }
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    return FutureBuilder(
        future: _loading,
        builder: (context, snapshot) {
          final prefs = snapshot.data;
          if (prefs == null) {
            return PhoneSettingsPage(title: '下载设置', children: [
              Center(
                  child: snapshot.hasError
                      ? const Text('读取下载设置失败')
                      : const CircularProgressIndicator())
            ]);
          }
          Widget flag(DownloadFlag f) {
            void toggle(bool v) => _save(prefs.toggle(f, v));
            return SettingsRow(
                icon: Icons.download,
                title: f.label,
                trailing:
                    SettingsSwitch(value: prefs.enabled(f), onChanged: toggle),
                onToggle: toggle);
          }

          final example = prefs.naming.format('周杰伦', '青花瓷');
          return PhoneSettingsPage(title: '下载设置', children: [
            const SettingsSection('下载', first: true),
            SettingsGroup(children: [
              SettingsRow(
                  icon: Icons.music_note,
                  title: '下载音质',
                  value: settings.downloadQuality == 'follow'
                      ? '跟随播放音质'
                      : AppConfig.qualityLabels[settings.downloadQuality] ??
                          settings.downloadQuality,
                  onTap: () async {
                    final value = await showSettingsPicker<String>(context,
                        title: '下载音质',
                        current: settings.downloadQuality,
                        options: [
                          const (
                            value: 'follow',
                            label: '跟随播放音质',
                            detail: null
                          ),
                          for (final option
                              in qualityOptionsForSource(settings.source))
                            (
                              value: option.id,
                              label: option.label,
                              detail: option.detail
                            )
                        ]);
                    if (value != null) await settings.setDownloadQuality(value);
                  }),
              flag(DownloadFlag.wifi)
            ]),
            const SettingsSection('保存文件'),
            SettingsGroup(children: [
              SettingsRow(
                  icon: Icons.folder,
                  title: '保存位置',
                  subtitle: '应用文档/DuckMusic Downloads',
                  onTap: _location),
              SettingsRow(
                  icon: Icons.edit,
                  title: '文件命名',
                  value: prefs.naming.label,
                  onTap: () async {
                    final name = await showSettingsPicker<DownloadNaming>(
                        context,
                        title: '文件命名',
                        current: prefs.naming,
                        options: [
                          for (final n in DownloadNaming.values)
                            (
                              value: n,
                              label: n.label,
                              detail: n.format('周杰伦', '青花瓷')
                            )
                        ]);
                    if (name != null) await _save(prefs.rename(name));
                  })
            ]),
            const SettingsSection('封面与歌词'),
            SettingsGroup(children: [
              flag(DownloadFlag.cover),
              flag(DownloadFlag.lyrics),
              flag(DownloadFlag.sidecar)
            ]),
            const SettingsSection('保存示例'),
            SettingsGroup(children: [
              SettingsRow(icon: Icons.music_note, title: '$example.flac'),
              if (prefs.enabled(DownloadFlag.sidecar))
                SettingsRow(icon: Icons.lyrics, title: '$example.lrc')
            ])
          ]);
        });
  }

  Future<void> _location() async {
    try {
      final path = (await CacheService.instance.downloadsDirectory).path;
      if (!mounted) return;
      final open = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                  title: const Text('保存位置'),
                  content: SelectableText(path),
                  actions: [
                    TextButton(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: path));
                          Navigator.pop(c);
                        },
                        child: const Text('复制路径')),
                    if (!Platform.isAndroid && !Platform.isIOS)
                      TextButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('打开目录')),
                    TextButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('关闭'))
                  ]));
      if (open == true && !await launchUrl(Uri.directory(path))) {
        throw StateError('open');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法打开下载目录')));
      }
    }
  }
}
