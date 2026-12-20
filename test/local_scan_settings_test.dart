import 'dart:io';
import 'package:duck_music/core/services/device_music_library.dart';
import 'package:duck_music/core/services/local_music_service.dart';
import 'package:duck_music/core/services/local_scan_settings.dart';
import 'package:flutter_test/flutter_test.dart';

class _Library implements DeviceMusicLibrary {
  @override
  bool get supported => true;
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<DeviceMusicSnapshot> scan({bool requestPermission = false}) async =>
      DeviceMusicSnapshot(granted: true, tracks: [
        for (final id in [1, 2, 3, 4, 5])
          {
            'uri': 'content://media/external/audio/media/$id',
            'durationMs': id == 2 ? 29999 : 30000,
            'sizeBytes': id == 3 ? 102399 : 102400,
            'title': id == 4 ? 'ALARM' : 'Song $id',
            if (id == 5) 'path': '/Music/.private/song.mp3',
          }
      ]);
}

void main() {
  test('路径过滤和关键词去重', () {
    final s = LocalScanSettings(keywords: [' Demo ', 'demo', '']);
    expect(s.keywords, ['Demo']);
    expect(s.accepts({'relativePath': 'Audio/DEMO/'}), isFalse);
    expect(s.accepts({'displayName': '.hidden.mp3'}), isFalse);
    expect(s.accepts({'isHidden': true}), isFalse);
  });

  test('扫描保留阈值边界，关闭规则并删除全部关键词后下次扫描生效', () async {
    final root = await Directory.systemTemp.createTemp('local-scan-');
    addTearDown(() => root.delete(recursive: true));
    LocalMusicService create() =>
        LocalMusicService(directory: root, deviceLibrary: _Library());
    final service = create();
    addTearDown(service.dispose);
    await service.scanDevice();
    expect(service.songs.single.name, 'Song 1');
    await service.saveScanSettings(LocalScanSettings(
        seconds: 0, kilobytes: 0, skipHidden: false, keywords: []));
    expect(service.songs, hasLength(1));
    final restarted = create();
    addTearDown(restarted.dispose);
    await restarted.scanDevice();
    expect(restarted.songs, hasLength(5));
  });
}
