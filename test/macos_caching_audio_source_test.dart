import 'dart:io';

import 'package:duck_music/core/player/macos_caching_audio_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  late File cache;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('duck-flac-');
    cache = File('${temp.path}/track.audio');
  });
  tearDown(() => temp.delete(recursive: true));

  // A minimal STREAMINFO block, 44100 Hz, stereo, 16 bits, unknown length.
  final original = [
    ...'fLaC'.codeUnits,
    0x80,
    0,
    0,
    34,
    ...List.filled(10, 0),
    0x0a,
    0xc4,
    0x42,
    0xf0,
    0,
    0,
    0,
    0,
    ...List.generate(30, (i) => i),
  ];

  MacOSCachingAudioSource source({int durationMs = 20000}) =>
      MacOSCachingAudioSource(Uri.parse('https://example.invalid/track.flac'),
          cacheFile: cache, durationMs: durationMs);

  test('macOS can read missing FLAC length without changing cached bytes',
      () async {
    await cache.writeAsBytes(original);
    final audio = source();
    final expected = [...original]..setRange(22, 26, [0, 0x0d, 0x75, 0x50]);
    final response = await audio.request();
    expect(await response.stream.expand((bytes) => bytes).toList(), expected);
    expect(response.contentLength, original.length);
    for (final start in [0, 2, 21, 23, 26, 40]) {
      final range = await audio.request(start, 45);
      expect(range.offset, start);
      expect(range.contentLength, 45 - start);
      expect(range.sourceLength, original.length);
      expect(await range.stream.expand((bytes) => bytes).toList(),
          expected.sublist(start, 45));
    }
    expect(await cache.readAsBytes(), original);
  });

  test('a two-byte probe and a subsequent range share the same header',
      () async {
    await cache.writeAsBytes(original);
    final audio = source();
    final probe = await audio.request(0, 2);
    expect(await probe.stream.expand((b) => b).toList(), [0x66, 0x4c]);
    final rest = await audio.request(2);
    final bytes = await rest.stream.expand((b) => b).toList();
    expect(bytes.sublist(20, 24), [0, 0x0d, 0x75, 0x50]);
    expect(bytes.sublist(24), original.sublist(26));
  });

  test('known lengths, short headers and other formats pass through', () async {
    for (final bytes in [
      [...original]..[25] = 1,
      [...original]..[0] = 0,
      [...original]..[7] = 30,
      original.sublist(0, 24),
      [...original]..setRange(18, 21, [0, 0, 0]),
    ]) {
      await cache.writeAsBytes(bytes);
      final response = await source().request();
      expect(await response.stream.expand((b) => b).toList(), bytes);
    }
    await cache.writeAsBytes(original);
    final response = await source(durationMs: 0).request();
    expect(await response.stream.expand((b) => b).toList(), original);
  });
}
