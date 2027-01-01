// ignore_for_file: experimental_member_use
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_audio/just_audio.dart';

/// AVPlayer can decode a FLAC with no sample count, but reports a zero
/// duration and restarts from the beginning after a seek. Supply a duration
/// hint only to the decoder. The cache and the encoded frames stay untouched.
class MacOSCachingAudioSource extends LockCachingAudioSource {
  MacOSCachingAudioSource(
    super.uri, {
    required super.cacheFile,
    super.headers,
    super.tag,
    required this.durationMs,
  });

  final int durationMs;

  // The first 26 bytes cover the FLAC marker and STREAMINFO through the
  // sample count. AVPlayer may request just two bytes to probe the stream.
  final _prefix = Uint8List(26);
  int _received = 0;

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final response = await super.request(start, end);
    final offset = response.offset ?? 0;
    if (durationMs <= 0 || offset >= _prefix.length || offset > _received) {
      return response;
    }
    return StreamAudioResponse(
      rangeRequestsSupported: response.rangeRequestsSupported,
      sourceLength: response.sourceLength,
      contentLength: response.contentLength,
      offset: response.offset,
      contentType: response.contentType,
      stream: _withDuration(response.stream, offset),
    );
  }

  Stream<List<int>> _withDuration(Stream<List<int>> stream, int start) async* {
    var offset = start;
    await for (final chunk in stream) {
      if (offset >= _prefix.length) {
        yield chunk;
        continue;
      }
      final count = math.min(chunk.length, _prefix.length - offset);
      final end = offset + count;
      if (end > _received) {
        _prefix.setRange(_received, end, chunk, _received - offset);
        _received = end;
        if (end == _prefix.length) _fillSampleCount();
      }
      offset = end;
      if (offset == _prefix.length) {
        yield _prefix.sublist(start);
        if (count < chunk.length) yield chunk.sublist(count);
      }
    }
    if (offset < _prefix.length && offset > start) {
      yield _prefix.sublist(start, offset);
    }
  }

  void _fillSampleCount() {
    final bytes = ByteData.sublistView(_prefix);
    if (bytes.getUint32(0) != 0x664c6143 || // fLaC
        bytes.getUint32(4) & 0x7fffffff != 34) {
      return;
    }
    // The low nibble of byte 21 and bytes 22–25 form a 36-bit sample count.
    if (_prefix[21] & 0xf != 0 || bytes.getUint32(22) != 0) return;
    final rate = bytes.getUint32(18) >> 12;
    if (rate == 0 || rate > 655350) return;
    final samples = (durationMs * rate / 1000).round();
    if (samples <= 0 || samples >= 1 << 36) return;
    _prefix[21] |= samples >> 32;
    bytes.setUint32(22, samples & 0xffffffff);
  }
}
