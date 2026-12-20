import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:http/http.dart' as http;

import '../api/music_api.dart';
import '../models/song.dart';
import '../models/playback_info.dart';
import '../player/audio_source_policy.dart';
import '../settings/download_preferences.dart';
import 'cache_service.dart';

class SongDownloadResult {
  const SongDownloadResult({required this.file, required this.alreadyExists});

  final File file;
  final bool alreadyExists;
}

class LocalAudio {
  const LocalAudio({
    required this.file,
    required this.identity,
    required this.quality,
  });

  final File file;
  final AudioIdentity identity;
  final String quality;
}

class DownloadedSong {
  const DownloadedSong({
    required this.song,
    required this.path,
    required this.quality,
    required this.sizeBytes,
    required this.downloadedAt,
    this.audioIdentity,
  });

  final Song song;
  final String path;
  final String quality;
  final int sizeBytes;
  final DateTime downloadedAt;
  final AudioIdentity? audioIdentity;

  Map<String, dynamic> toJson() => {
        'song': {
          'id': song.id,
          'name': song.name,
          'source': song.source,
          'artists': [
            for (final artist in song.artists)
              {'id': artist.id, 'name': artist.name, 'picUrl': artist.picUrl},
          ],
          'album': {
            'id': song.album.id,
            'name': song.album.name,
            'picUrl': song.album.picUrl,
          },
          'durationMs': song.durationMs,
        },
        'path': path,
        'quality': quality,
        'sizeBytes': sizeBytes,
        'downloadedAt': downloadedAt.toIso8601String(),
        if (audioIdentity != null) 'audioIdentity': audioIdentity!.toJson(),
      };

  factory DownloadedSong.fromJson(Map<String, dynamic> json) {
    final songJson = Map<String, dynamic>.from(json['song'] as Map);
    final albumJson = Map<String, dynamic>.from(songJson['album'] as Map);
    final artistsJson = (songJson['artists'] as List? ?? const []);
    return DownloadedSong(
      song: Song(
        id: songJson['id'].toString(),
        name: songJson['name'].toString(),
        source: songJson['source'].toString(),
        artists: artistsJson
            .map((value) => Map<String, dynamic>.from(value as Map))
            .map(
              (artist) => Artist(
                id: (artist['id'] as num?)?.toInt() ?? 0,
                name: artist['name']?.toString() ?? '未知歌手',
                picUrl: artist['picUrl']?.toString(),
              ),
            )
            .toList(),
        album: Album(
          id: (albumJson['id'] as num?)?.toInt() ?? 0,
          name: albumJson['name']?.toString() ?? '',
          picUrl: albumJson['picUrl']?.toString(),
        ),
        durationMs: (songJson['durationMs'] as num?)?.toInt() ?? 0,
      ),
      path: json['path'].toString(),
      quality: json['quality']?.toString() ?? 'exhigh',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      downloadedAt: DateTime.tryParse(json['downloadedAt']?.toString() ?? '') ??
          DateTime.now(),
      audioIdentity: json['audioIdentity'] is Map
          ? AudioIdentity.fromJson(
              Map<String, dynamic>.from(json['audioIdentity'] as Map),
            )
          : null,
    );
  }
}

class SongDownloadService extends ChangeNotifier {
  SongDownloadService._({
    required MusicApi musicApi,
    required http.Client client,
    required Future<Directory> Function() downloadsDirectory,
    Future<DownloadPreferences> Function()? preferences,
  })  : _musicApi = musicApi,
        _client = client,
        _preferences = preferences,
        _downloadsDirectory = downloadsDirectory;

  static final SongDownloadService instance = SongDownloadService._(
    musicApi: MusicApi(),
    client: http.Client(),
    downloadsDirectory: () => CacheService.instance.downloadsDirectory,
    preferences: DownloadPreferences.load,
  );

  @visibleForTesting
  factory SongDownloadService.forTesting({
    required MusicApi musicApi,
    required http.Client client,
    required Future<Directory> Function() downloadsDirectory,
    Future<DownloadPreferences> Function()? preferences,
  }) = SongDownloadService._;

  static const _manifestName = '.downloads.json';
  final MusicApi _musicApi;
  final http.Client _client;
  final Future<Directory> Function() _downloadsDirectory;
  final Future<DownloadPreferences> Function()? _preferences;
  final _reserved = <String>{};
  Future<void> _writes = Future.value();
  final Map<String, DownloadedSong> _downloads = {};
  final Map<String, double> _progress = {};
  Future<void>? _initializing;

  List<DownloadedSong> get downloads {
    final values = _downloads.values.toList()
      ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
    return List.unmodifiable(values);
  }

  Map<String, double> get progress => Map.unmodifiable(_progress);
  bool get initialized => _initializing != null;
  String keyFor(Song song) => '${song.source}:${song.id}';
  bool isDownloading(Song song) => _progress.containsKey(keyFor(song));
  bool isDownloaded(Song song) => _downloads.containsKey(keyFor(song));

  Future<void> initialize() => _initializing ??= _loadManifest();

  Future<File?> localFileFor(Song song) async {
    return (await localAudioFor(song))?.file;
  }

  Future<LocalAudio?> localAudioFor(Song song) async {
    await initialize();
    final entry = _downloads[keyFor(song)];
    if (entry == null) return null;
    final file = File(entry.path);
    if (await file.exists() && await file.length() > 0) {
      return LocalAudio(
        file: file,
        // Old manifests may contain audio from a fallback source.
        identity: entry.audioIdentity ?? AudioIdentity(source: song.source),
        quality: entry.quality,
      );
    }
    _downloads.remove(keyFor(song));
    await _saveManifest();
    notifyListeners();
    return null;
  }

  Future<SongDownloadResult> download(
    Song song, {
    required String quality,
    ValueChanged<double>? onProgress,
  }) async {
    await initialize();
    final existing = await localFileFor(song);
    if (existing != null) {
      return SongDownloadResult(file: existing, alreadyExists: true);
    }
    final key = keyFor(song);
    if (_progress.containsKey(key)) throw Exception('歌曲正在下载中');
    _progress[key] = 0;
    notifyListeners();

    File? partial;
    IOSink? sink;
    String? stem;
    File? sidecar;
    try {
      final prefs = await _preferences?.call();
      final wifi = prefs?.enabled(DownloadFlag.wifi) ?? false;
      if (wifi) await _checkWifi();
      final info = await _musicApi.getPlaybackInfo(
        song.id,
        source: song.source,
        quality: quality,
        prefetch: true,
      );
      final url = info.playUrl;
      if (url == null || url.isEmpty) throw Exception('未获取到下载地址');
      final request = http.Request('GET', Uri.parse(url));
      request.headers.addAll(audioHeadersFor(info.audioIdentity.source));
      final response = await _client.send(request).timeout(
            const Duration(seconds: 25),
          );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('下载失败（HTTP ${response.statusCode}）');
      }

      final directory = await _downloadsDirectory();
      if (!await directory.exists()) await directory.create(recursive: true);
      final extension = _extensionFor(
        response.headers['content-type'],
        Uri.parse(url).path,
        quality,
      );
      final title = prefs == null
          ? '${song.source}_${song.id}_${song.name} - ${song.artistNames}'
          : prefs.naming.format(song.artistNames, song.name);
      final base = '${directory.path}/${_safeFileName(title)}';
      var candidate = base;
      for (var i = 2;
          _reserved.contains(candidate.toLowerCase()) ||
              ['mp3', 'flac', 'aac', 'wav', 'm4a', 'lrc']
                  .any((ext) => File('$candidate.$ext').existsSync());
          i++) {
        candidate = '$base ($i)';
      }
      stem = candidate;
      _reserved.add(stem.toLowerCase());
      final target = File('$stem.$extension');
      final timer = Stopwatch()..start();
      partial = File('${target.path}.part');
      sink = partial.openWrite();
      final total = response.contentLength ?? 0;
      var received = 0;
      await for (final chunk in response.stream) {
        if (wifi && timer.elapsedMilliseconds >= 2000) {
          await _checkWifi();
          timer.reset();
        }
        sink.add(chunk);
        received += chunk.length;
        final value = total > 0 ? received / total : 0.0;
        _progress[key] = value;
        onProgress?.call(value);
        notifyListeners();
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (received == 0) throw Exception('下载内容为空');
      if (prefs != null) {
        if (wifi) await _checkWifi();
        final id = info.audioIdentity;
        String? lyric;
        if (id.canLoadLyrics &&
            (prefs.enabled(DownloadFlag.lyrics) ||
                prefs.enabled(DownloadFlag.sidecar))) {
          try {
            lyric = await _musicApi
                .getLyric(id.id!, source: id.source, requireVerified: true)
                .timeout(const Duration(seconds: 8));
          } catch (_) {/* Lyrics are optional. */}
        }
        if (extension == 'mp3' || extension == 'flac') {
          if (wifi) await _checkWifi();
          final art = prefs.enabled(DownloadFlag.cover)
              ? await _art(song.album.picUrl)
              : null;
          await _tag(partial, extension, art,
              prefs.enabled(DownloadFlag.lyrics) ? lyric : null);
        }
        if (lyric != null &&
            lyric.trim().isNotEmpty &&
            prefs.enabled(DownloadFlag.sidecar)) {
          sidecar = File('$stem.lrc');
          await sidecar.writeAsString(lyric, flush: true);
        }
      }
      final file = await partial.rename(target.path);
      partial = file;
      _downloads[key] = DownloadedSong(
        song: song,
        path: file.path,
        quality: quality,
        sizeBytes: await file.length(),
        downloadedAt: DateTime.now(),
        audioIdentity: info.audioIdentity,
      );
      await _saveManifest();
      partial = null;
      sidecar = null;
      onProgress?.call(1);
      return SongDownloadResult(file: file, alreadyExists: false);
    } catch (_) {
      if (partial != null && _downloads[key]?.path == partial.path) {
        _downloads.remove(key);
      }
      if (sidecar != null && await sidecar.exists()) await sidecar.delete();
      await sink?.close();
      if (partial != null && await partial.exists()) await partial.delete();
      rethrow;
    } finally {
      if (stem != null) _reserved.remove(stem.toLowerCase());
      _progress.remove(key);
      notifyListeners();
    }
  }

  Future<void> delete(DownloadedSong entry) async {
    final file = File(entry.path);
    if (await file.exists()) await file.delete();
    await _deleteLyrics(entry);
    _downloads.remove(keyFor(entry.song));
    await _saveManifest();
    notifyListeners();
  }

  Future<void> clear() async {
    await initialize();
    for (final entry in _downloads.values) {
      final file = File(entry.path);
      if (await file.exists()) await file.delete();
      await _deleteLyrics(entry);
    }
    _downloads.clear();
    await _saveManifest();
    notifyListeners();
  }

  Future<void> _loadManifest() async {
    final directory = await _downloadsDirectory();
    if (!await directory.exists()) await directory.create(recursive: true);
    final manifest = File('${directory.path}/$_manifestName');
    if (!await manifest.exists()) {
      notifyListeners();
      return;
    }
    try {
      final values = jsonDecode(await manifest.readAsString()) as List;
      for (final value in values) {
        final entry = DownloadedSong.fromJson(
          Map<String, dynamic>.from(value as Map),
        );
        if (await File(entry.path).exists()) {
          _downloads[keyFor(entry.song)] = entry;
        }
      }
    } catch (_) {
      _downloads.clear();
    }
    notifyListeners();
  }

  Future<void> _saveManifest() {
    final next = _writes.then((_) => _writeManifest());
    _writes = next.catchError((Object _) {});
    return next;
  }

  Future<void> _writeManifest() async {
    final directory = await _downloadsDirectory();
    if (!await directory.exists()) await directory.create(recursive: true);
    final manifest = File('${directory.path}/$_manifestName');
    final temporary = File('${manifest.path}.tmp');
    await temporary.writeAsString(
      jsonEncode(_downloads.values.map((entry) => entry.toJson()).toList()),
      flush: true,
    );
    await temporary.rename(manifest.path);
  }

  String _extensionFor(String? contentType, String path, String quality) {
    final normalizedType = contentType?.toLowerCase() ?? '';
    if (normalizedType.contains('flac')) return 'flac';
    if (normalizedType.contains('mp4') || normalizedType.contains('m4a')) {
      return 'm4a';
    }
    if (normalizedType.contains('aac')) return 'aac';
    if (normalizedType.contains('mpeg')) return 'mp3';
    final pathExtension = RegExp(r'\.([A-Za-z0-9]{2,5})$')
        .firstMatch(path)
        ?.group(1)
        ?.toLowerCase();
    if (const {'mp3', 'flac', 'm4a', 'aac', 'wav'}.contains(pathExtension)) {
      return pathExtension!;
    }
    return quality == 'lossless' || quality == 'hires' ? 'flac' : 'mp3';
  }

  String _safeFileName(String value) {
    final cleaned = value
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return 'song';
    return String.fromCharCodes(cleaned.runes.take(56)).trim();
  }

  Future<void> _deleteLyrics(DownloadedSong entry) async {
    final path =
        entry.path.replaceFirst(RegExp(r'\.(mp3|flac|wav|aac|m4a)$'), '.lrc');
    if (path != entry.path && await File(path).exists()) {
      await File(path).delete();
    }
  }

  Future<void> _checkWifi() async {
    if (Platform.isAndroid) {
      if (await const MethodChannel('duckmusic/downloads')
              .invokeMethod<bool>('isWifi') !=
          true) {
        throw Exception('请连接 Wi-Fi 或关闭「仅 Wi-Fi 下载」');
      }
      return;
    }
    final interfaces = await NetworkInterface.list();
    if (!interfaces.any((i) =>
        RegExp(r'^(wlan\d+|wl[pso]\w+|wi-fi|wifi|无线局域网)$', caseSensitive: false)
            .hasMatch(i.name) ||
        ((Platform.isIOS || Platform.isMacOS) && i.name == 'en0'))) {
      throw Exception('未检测到 Wi-Fi，请连接 Wi-Fi 或关闭「仅 Wi-Fi 下载」');
    }
  }

  Future<Uint8List?> _art(String? url) async {
    if (url == null || url.isEmpty) return null;
    try {
      final response = await _client
          .send(http.Request('GET', Uri.parse(url)))
          .timeout(const Duration(seconds: 6));
      final bytes = BytesBuilder(copy: false);
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 6))) {
        if (response.statusCode != 200 ||
            bytes.length + chunk.length > 4194304) {
          return null;
        }
        bytes.add(chunk);
      }
      final data = bytes.takeBytes();
      if (data.length > 8 &&
          ((data[0] == 255 && data[1] == 216) ||
              (data[0] == 137 && data[1] == 80))) {
        return data;
      }
    } catch (_) {/* Keep the audio when artwork is unavailable. */}
    return null;
  }
}

// Stream the audio unchanged after rebuilding only the metadata prefix.
Future<void> _tag(
    File audio, String format, Uint8List? art, String? lyric) async {
  if (art == null && lyric == null) return;
  final output = File('${audio.path}.tag');
  final input = await audio.open();
  try {
    final header = await input.read(10);
    if (header.length < 10) return;
    final mime = ascii.encode(art?.first == 137 ? 'image/png' : 'image/jpeg');
    final prefix = BytesBuilder(copy: false);
    List<int> size(int n, {int bits = 8}) =>
        [for (int i = 3; i >= 0; i--) (n >> (bits * i)) & ((1 << bits) - 1)];
    int offset = 0;
    if (format == 'mp3') {
      int version = 4;
      if (ascii.decode(header.take(3).toList(), allowInvalid: true) == 'ID3') {
        version = header[3];
        if ((version != 3 && version != 4) || header[5] != 0) return;
        offset = 10 + header.skip(6).fold<int>(0, (n, b) => (n << 7) | b);
        if (offset >= await input.length()) return;
      } else if (header.first != 255 || header[1] & 224 != 224) {
        return;
      }
      final frames = BytesBuilder(copy: false);
      void frame(String name, List<int> data) {
        frames.add([
          ...ascii.encode(name),
          ...size(data.length, bits: version == 4 ? 7 : 8),
          0,
          0
        ]);
        frames.add(data);
      }

      if (art != null) frame('APIC', [0, ...mime, 0, 3, 0, ...art]);
      if (lyric != null) {
        frame('USLT', [
          1,
          ...ascii.encode('und'),
          255,
          254,
          0,
          0,
          255,
          254,
          for (final unit in lyric.codeUnits) ...[unit & 255, unit >> 8]
        ]);
      }
      final length = frames.length + (offset == 0 ? 0 : offset - 10);
      if (length >= 1 << 28) return;
      prefix.add(
          [...ascii.encode('ID3'), version, 0, 0, ...size(length, bits: 7)]);
      prefix.add(frames.takeBytes());
      offset = offset == 0 ? 0 : 10;
    } else {
      if (String.fromCharCodes(header.take(4)) != 'fLaC') return;
      prefix.add(ascii.encode('fLaC'));
      await input.setPosition(4);
      var last = false, comment = false;
      while (!last) {
        final block = await input.read(4);
        if (block.length != 4) return;
        last = block[0] & 128 != 0;
        final type = block.first & 127;
        final length = block[1] << 16 | block[2] << 8 | block[3];
        if (prefix.length + length > 16777216) return;
        final data = await input.read(length);
        if (data.length != length) return;
        if (type == 4 && lyric != null) {
          if (length < 8) return;
          final view = ByteData.sublistView(data);
          final pos = 4 + view.getUint32(0, Endian.little);
          if (pos + 4 > length) return;
          view.setUint32(
              pos, view.getUint32(pos, Endian.little) + 1, Endian.little);
          final text = utf8.encode('LYRICS=$lyric');
          if (length + 4 + text.length >= 1 << 24) return;
          prefix.add([4, ...size(length + 4 + text.length).skip(1)]);
          prefix.add(data);
          prefix.add(size(text.length).reversed.toList());
          prefix.add(text);
          comment = true;
        } else if (type != 6 || art == null) {
          prefix.add([type, ...block.skip(1)]);
          prefix.add(data);
        }
      }
      offset = await input.position();
      if (!comment && lyric != null) {
        final text = utf8.encode('LYRICS=$lyric');
        if (text.length + 12 >= 1 << 24) return;
        prefix.add([
          4,
          ...size(12 + text.length).skip(1),
          0,
          0,
          0,
          0,
          1,
          0,
          0,
          0,
          ...size(text.length).reversed,
          ...text
        ]);
      }
      if (art != null) {
        prefix.add([
          6,
          ...size(32 + mime.length + art.length).skip(1),
          ...size(3),
          ...size(mime.length),
          ...mime,
          ...List.filled(20, 0),
          ...size(art.length)
        ]);
        prefix.add(art);
      }
      prefix.add([129, 0, 0, 0]); // Final zero-length FLAC padding block.
    }
    await input.close();
    final sink = output.openWrite();
    try {
      sink.add(prefix.takeBytes());
      await sink.addStream(audio.openRead(offset));
    } finally {
      await sink.close();
    }
    await output.rename(audio.path);
  } catch (_) {
    /* Preserve the original audio on optional metadata failure. */
  } finally {
    try {
      await input.close();
    } on FileSystemException {/* Already closed before rename. */}
    if (await output.exists()) await output.delete();
  }
}
