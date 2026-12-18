import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/player/player_controller.dart';
import '../../core/services/local_music_service.dart';
import '../../widgets/glass.dart';
import '../../widgets/song_row.dart';
import 'collection_header.dart';
import 'library_status_panel.dart';

class LocalMusicView extends StatefulWidget {
  const LocalMusicView({super.key});
  @override
  State<LocalMusicView> createState() => _LocalMusicViewState();
}

class _LocalMusicViewState extends State<LocalMusicView> {
  final _service = LocalMusicService.instance;
  bool _busy = false, _loaded = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await _service.initialize();
      await _service.startAutomaticScan();
      if (mounted) setState(() => _loaded = true);
    } catch (_) {
      if (mounted) setState(() => _error = '本地音乐读取失败');
    }
  }

  Future<void> _scan() async {
    await _service.scanDevice(requestPermission: true);
    if (mounted) setState(() {});
  }

  Future<void> _import() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final files = await openFiles(acceptedTypeGroups: [
        const XTypeGroup(
            label: '音频',
            extensions: ['mp3', 'flac', 'm4a', 'aac', 'ogg', 'wav', 'opus'],
            mimeTypes: ['audio/*'],
            uniformTypeIdentifiers: ['public.audio'])
      ]);
      if (files.isNotEmpty) await _service.importFiles(files);
    } catch (_) {
      _error = '导入失败，请选择可读取的音频文件';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMoreActions() {
    showMenu<String>(
      context: context,
      position:
          const RelativeRect.fromLTRB(150, kToolbarHeight, 0, double.infinity),
      items: [
        if (_service.supportsDeviceScan)
          const PopupMenuItem(value: 'scan', child: Text('重新扫描')),
        const PopupMenuItem(value: 'import', child: Text('导入音频')),
      ],
    ).then((value) {
      if (value == 'scan') _scan();
      if (value == 'import') _import();
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: _service,
      builder: (context, _) {
        final songs = _service.songs;
        return DeviceSongCollection(
          controls: [
            IconButton(
                tooltip: '导入音频',
                icon: const Icon(Icons.add_rounded),
                onPressed: _busy ? null : _import),
            IconButton(
                tooltip: '更多',
                icon: const Icon(Icons.more_horiz_rounded),
                onPressed: _showMoreActions)
          ],
          emptyHint: _service.scanError ??
              (_service.supportsDeviceScan
                  ? '扫描设备媒体库或导入音乐文件，扫描的文件保留在原位置。'
                  : '选择设备上的音乐文件导入本地音乐。'),
          title: '本地音乐',
          icon: Icons.library_music_outlined,
          songs: songs,
          loading: !_loaded && _error == null,
          detail: !_loaded
              ? (_error ?? '正在读取本地音乐')
              : [
                  '${songs.length} 首本地音乐',
                  if (_service.scanError != null)
                    _service.scanError!
                  else if (_service.supportsDeviceScan)
                    _service.devicePermissionGranted
                        ? '已开启自动扫描'
                        : '允许访问音乐后，自动发现设备上的歌曲',
                ].join(' · '),
          action: _loaded &&
                  _service.supportsDeviceScan &&
                  !_service.devicePermissionGranted
              ? TextButton(
                  onPressed: _service.scanning ? null : _scan,
                  child: const Text('开启扫描'))
              : null,
          notice: (_busy || _service.scanning)
              ? const LinearProgressIndicator()
              : (_loaded && _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(16), child: Text(_error!))
                  : null),
          empty: !_loaded
              ? (_error == null
                  ? const Center(child: CircularProgressIndicator())
                  : GEmptyState(
                      icon: Icons.error_outline,
                      text: '无法读取本地歌曲',
                      actionLabel: '重试',
                      onRetry: () {
                        setState(() => _error = null);
                        _load();
                      }))
              : CollectionEmpty(
                  icon: Icons.queue_music_rounded,
                  text: '导入设备上的音乐文件',
                  onTap: _busy ? null : _import),
          row: (context, songs, index) => SongRow(
              song: songs[index],
              onTap: () => context
                  .read<PlayerController>()
                  .playQueue(songs, index: index),
              trailing: IconButton(
                  tooltip: '从本地音乐移除',
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () async {
                    final song = songs[index];
                    final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (dialog) => AlertDialog(
                                title: const Text('移除这首歌？'),
                                content: Text(song.id.startsWith('device:')
                                    ? '从列表隐藏这首歌，设备上的原始文件会保留。'
                                    : '仅移除应用内的副本，原始文件会保留。'),
                                actions: [
                                  TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dialog, false),
                                      child: const Text('取消')),
                                  TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dialog, true),
                                      child: const Text('移除'))
                                ]));
                    if (confirmed == true) {
                      await _service.remove(song);
                    }
                  })),
        );
      });
}
