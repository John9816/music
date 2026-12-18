import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/player/player_controller.dart';
import '../../core/services/cache_service.dart';
import '../../core/services/song_download_service.dart';
import '../../widgets/glass.dart';
import '../../widgets/song_row.dart';
import 'collection_header.dart';
import 'library_status_panel.dart';

class DownloadsView extends StatelessWidget {
  const DownloadsView({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.watch<SongDownloadService>();
    final downloads = service.downloads;
    final taskCount = service.progress.length;
    final totalBytes = downloads.fold<int>(
      0,
      (total, entry) => total + entry.sizeBytes,
    );
    final entries = {for (final item in downloads) item.song: item};
    return DeviceSongCollection(
      controls: [
        IconButton(
            icon: const Icon(Icons.more_horiz_rounded),
            tooltip: '更多',
            onPressed: () => _showActions(context, service))
      ],
      emptyHint: taskCount > 0 ? '$taskCount 个任务下载中' : '保存在当前设备，可在没有网络时继续播放。',
      title: '下载的音乐',
      icon: Icons.download_done_rounded,
      detail:
          '已下载 ${downloads.length} 首 · ${CacheService.formatBytes(totalBytes)}'
          '${taskCount > 0 ? ' · $taskCount 个任务下载中' : ''}',
      songs: downloads.map((entry) => entry.song).toList(),
      notice:
          taskCount > 0 ? const LinearProgressIndicator(minHeight: 2) : null,
      empty: const CollectionEmpty(
          icon: Icons.arrow_circle_down_outlined, text: '还没有下载音乐'),
      row: (context, songs, index) {
        final entry = entries[songs[index]]!;
        return SongRow(
          song: entry.song,
          onTap: () =>
              context.read<PlayerController>().playQueue(songs, index: index),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                CacheService.formatBytes(entry.sizeBytes),
                style: TextStyle(
                  fontSize: 11.5,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
              GIconButton(
                icon: Icons.delete_outline_rounded,
                tooltip: '删除 ${entry.song.name}',
                size: 19,
                padding: 9,
                tint: Theme.of(context).colorScheme.outline,
                backgroundColor: Colors.transparent,
                onTap: () => service.delete(entry),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showActions(BuildContext context, SongDownloadService service) {
    showMenu<String>(
      context: context,
      position:
          const RelativeRect.fromLTRB(150, kToolbarHeight, 0, double.infinity),
      items: [
        if (service.downloads.isNotEmpty)
          const PopupMenuItem(value: 'clear', child: Text('清空下载')),
        if (service.downloads.isEmpty)
          const PopupMenuItem(value: 'empty', child: Text('暂无下载')),
      ],
    ).then((value) {
      if (value == 'clear' && context.mounted) _clearAll(context, service);
    });
  }

  Future<void> _clearAll(
    BuildContext context,
    SongDownloadService service,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空全部下载？'),
        content: const Text('已下载的音乐文件会被永久删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed == true) await service.clear();
  }
}
