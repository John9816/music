import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'download_settings_view.dart';
import '../../core/services/cache_service.dart';
import '../../core/services/song_download_service.dart';
import '../../core/settings/settings_controller.dart';
import '../../widgets/glass.dart';
import '../../widgets/music_page_background.dart';
import 'settings_components.dart';

class StorageSettingsView extends StatefulWidget {
  const StorageSettingsView({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<StorageSettingsView> createState() => _StorageSettingsViewState();
}

class _StorageSettingsViewState extends State<StorageSettingsView> {
  CacheSnapshot? _snapshot;
  int _downloadBytes = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final results = await Future.wait<Object>([
      CacheService.instance.snapshot(),
      CacheService.instance.downloadsSizeBytes(),
    ]);
    if (!mounted) return;
    setState(() {
      _snapshot = results[0] as CacheSnapshot;
      _downloadBytes = results[1] as int;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final snapshot = _snapshot;
    final children = <Widget>[
      _overview(settings),
      const SettingsSection('缓存策略'),
      SettingsGroup(
        children: [
          SettingsRow(
            icon: Icons.music_note_rounded,
            title: '自动缓存歌曲',
            trailing: SettingsSwitch(
              value: settings.automaticAudioCache,
              onChanged: settings.setAutomaticAudioCache,
            ),
            onToggle: settings.setAutomaticAudioCache,
          ),
          SettingsRow(
            icon: Icons.inventory_rounded,
            title: '歌曲缓存上限',
            value: _cacheLimitLabel(settings.audioCacheLimitBytes),
            onTap: () => _pickCacheLimit(settings),
          ),
          SettingsRow(
            icon: Icons.schedule_rounded,
            title: '歌曲缓存有效期',
            value: '${settings.audioCacheValidityDays} 天',
            onTap: () => _pickValidity(settings),
          ),
        ],
      ),
      _note('超出上限或过期的歌曲缓存会自动清理。'),
      const SettingsSection('清理空间'),
      SettingsGroup(
        children: [
          _categoryRow(CacheCategory.songs, '歌曲缓存', Icons.audio_file),
          _categoryRow(CacheCategory.images, '图片缓存', Icons.image_outlined),
          _categoryRow(CacheCategory.lyrics, '歌词缓存', Icons.lyrics_outlined),
          _categoryRow(CacheCategory.pageData, '页面数据', Icons.storage_outlined),
          SettingsRow(
            icon: Icons.delete_sweep_outlined,
            title: '清除全部缓存',
            destructive: true,
            onTap: snapshot != null && snapshot.totalBytes > 0
                ? _clearAllCache
                : null,
          ),
        ],
      ),
      _note('不影响下载、收藏与歌单。'),
      const SettingsSection('下载'),
      SettingsGroup(children: [
        SettingsRow(
            icon: Icons.download,
            title: '下载设置',
            subtitle: '音质、文件与歌词',
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const DownloadSettingsView()));
              if (mounted) await _reload();
            })
      ]),
      const SettingsSection('下载占用'),
      SettingsGroup(children: [
        SettingsRow(
            icon: Icons.storage,
            title: '已下载占用',
            value: _loading ? '计算中' : CacheService.formatBytes(_downloadBytes)),
        SettingsRow(
            icon: Icons.delete_outline,
            title: '清空全部下载',
            destructive: true,
            onTap: _downloadBytes > 0 ? _clearDownloads : null)
      ]),
    ];
    if (PlatformMotion.isAndroid(context) &&
        MediaQuery.sizeOf(context).width < 840) {
      return PhoneSettingsPage(title: '存储与缓存', children: children);
    }
    return Scaffold(
      backgroundColor: widget.embedded ? Colors.transparent : null,
      appBar: widget.embedded
          ? null
          : GAppBar(
              title: '存储与缓存', onBack: () => Navigator.of(context).maybePop()),
      body: MusicPageBackground(
          child: ListView(
        padding: EdgeInsets.fromLTRB(
            18, 4, 18, 32 + MediaQuery.paddingOf(context).bottom),
        children: children,
      )),
    );
  }

  Widget _categoryRow(CacheCategory category, String title, IconData icon) {
    final bytes = _snapshot?.bytesFor(category) ?? 0;
    return SettingsRow(
      icon: icon,
      title: title,
      value: CacheService.formatBytes(bytes),
      trailing: GIconButton(
        icon: Icons.delete_outline_rounded,
        tooltip: '清理$title',
        size: 18,
        padding: 7,
        tint: Theme.of(context).colorScheme.onSurfaceVariant,
        onTap: () {
          if (bytes > 0) {
            _clearCategory(category, title);
          } else {
            _message('暂无可清理的$title');
          }
        },
      ),
    );
  }

  Future<void> _pickCacheLimit(SettingsController settings) async {
    const mb = 1024 * 1024;
    final value = await showSettingsPicker<int>(
      context,
      title: '歌曲缓存上限',
      current: settings.audioCacheLimitBytes,
      options: const [
        (value: 0, label: '自动管理', detail: null),
        (value: 512 * mb, label: '512 MB', detail: null),
        (value: 1024 * mb, label: '1 GB', detail: null),
        (value: 2 * 1024 * mb, label: '2 GB', detail: null),
        (value: 5 * 1024 * mb, label: '5 GB', detail: null),
        (value: 10 * 1024 * mb, label: '10 GB', detail: null),
        (value: 20 * 1024 * mb, label: '20 GB', detail: null),
      ],
    );
    if (value == null) return;
    await settings.setAudioCacheLimitBytes(value);
    await CacheService.instance.maintainAudioCache(settings);
    await _reload();
  }

  Future<void> _pickValidity(SettingsController settings) async {
    final value = await showSettingsPicker<int>(
      context,
      title: '歌曲缓存有效期',
      current: settings.audioCacheValidityDays,
      options: const [
        (value: 7, label: '7 天', detail: null),
        (value: 30, label: '30 天', detail: null),
        (value: 90, label: '90 天', detail: null),
      ],
    );
    if (value == null) return;
    await settings.setAudioCacheValidityDays(value);
    await CacheService.instance.maintainAudioCache(settings);
    await _reload();
  }

  Widget _note(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(14, 7, 14, 0),
      child: Text(text,
          style: TextStyle(
              fontSize: 12,
              height: 1.3,
              color: Theme.of(context).colorScheme.onSurfaceVariant)));

  Widget _overview(SettingsController settings) {
    final snap = _snapshot;
    int bytes(CacheCategory c) => snap?.bytesFor(c) ?? 0;
    final sizes = [
      bytes(CacheCategory.songs),
      bytes(CacheCategory.images),
      bytes(CacheCategory.lyrics) + bytes(CacheCategory.pageData)
    ];
    final total = snap?.totalBytes ?? 0;
    const colors = [Color(0xffff375f), Color(0xff5e5ce6), Color(0xff30d158)];
    const labels = ['歌曲', '图片', '歌词与数据'];
    final secondary = TextStyle(
        fontSize: 11,
        height: 1.3,
        color: Theme.of(context).colorScheme.onSurfaceVariant);
    return SettingsGroup(children: [
      Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('缓存占用', style: TextStyle(fontSize: 14, height: 1.2)),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                  child: Text(
                      _loading ? '计算中' : CacheService.formatBytes(total),
                      style: const TextStyle(
                          fontSize: 21,
                          height: 1.2,
                          fontWeight: FontWeight.w600))),
              Text('上限 ${_cacheLimitLabel(settings.audioCacheLimitBytes)}',
                  style: secondary)
            ]),
            const SizedBox(height: 10),
            ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                    height: 7,
                    child: total == 0
                        ? ColoredBox(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            child: const SizedBox.expand())
                        : Row(children: [
                            for (int i = 0; i < 3; i++)
                              if (sizes[i] > 0)
                                Expanded(
                                    flex: ((sizes[i] / total) * 10000)
                                        .round()
                                        .clamp(150, 10000),
                                    child: ColoredBox(
                                        color: colors[i],
                                        child: const SizedBox.expand()))
                          ]))),
            const SizedBox(height: 10),
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(children: [
                  for (int i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Icon(Icons.circle, size: 7, color: colors[i]),
                    const SizedBox(width: 4),
                    Text('${labels[i]} ${CacheService.formatBytes(sizes[i])}',
                        style: secondary)
                  ]
                ])),
          ]))
    ]);
  }

  Future<void> _clearCategory(CacheCategory category, String title) async {
    if (!await _confirm('清理$title？', '该分类的缓存文件会被永久删除。')) return;
    await CacheService.instance.clearCategory(category);
    await _reload();
    _message('$title已清理');
  }

  Future<void> _clearAllCache() async {
    if (!await _confirm('清除全部缓存？', '下载、收藏、歌单和账号数据不会受到影响。')) return;
    await CacheService.instance.clearAll();
    await _reload();
    _message('全部缓存已清理');
  }

  Future<void> _clearDownloads() async {
    final downloads = context.read<SongDownloadService>();
    if (!await _confirm('清空全部下载？', '已下载歌曲和歌词会被永久删除。')) return;
    if (downloads.progress.isNotEmpty) {
      _message('请等待下载完成后再清空');
      return;
    }
    await downloads.clear();
    await CacheService.instance.clearDownloads();
    await _reload();
    _message('下载内容已清空');
  }

  Future<bool> _confirm(String title, String content) async {
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(title),
            content: Text(content),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('确认'),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String _cacheLimitLabel(int bytes) => bytes == 0
      ? '自动管理'
      : CacheService.formatBytes(bytes).replaceAll('.0 ', ' ');
}
