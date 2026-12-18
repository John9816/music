import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

class RecognitionFailure implements Exception {
  const RecognitionFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class IdentifiedTrack {
  const IdentifiedTrack(this.title, this.artist, this.album);
  final String title, artist, album;
  String get query => [title, if (artist.isNotEmpty) artist].join(' ');
}

class MusicRecognitionApi {
  static const maxBytes = 2 * 1024 * 1024;

  Future<IdentifiedTrack?> identify(http.Client client, Uint8List bytes,
      {required String extension, String token = ''}) async {
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw const RecognitionFailure('请选择不超过 2 MB 的短音频片段');
    }
    final type = switch (extension.toLowerCase()) {
      'mp3' => 'mpeg',
      'm4a' => 'mp4',
      'wav' => 'wav',
      'aac' => 'aac',
      'ogg' => 'ogg',
      'flac' => 'flac',
      _ => throw const RecognitionFailure('不支持这个音频格式'),
    };
    final request = http.MultipartRequest('POST', Uri.https('api.audd.io', '/'))
      ..followRedirects = false
      ..files.add(http.MultipartFile.fromBytes('file', bytes,
          filename: 'sample.$extension',
          contentType: MediaType('audio', type)));
    if (token.trim().isNotEmpty) request.fields['api_token'] = token.trim();
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 22));
    if (response.statusCode == 429) {
      throw const RecognitionFailure('识曲服务限额已到，请稍后重试或使用个人 AudD 令牌');
    }
    if (response.statusCode != 200) {
      throw RecognitionFailure('识曲服务暂不可用（HTTP ${response.statusCode}）');
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map) throw const RecognitionFailure('识曲服务返回了无效结果');
    if (data['status'] != 'success') {
      final error = data['error'];
      final code = error is Map ? error['error_code']?.toString() : null;
      if (code == '900' || code == '901') {
        throw const RecognitionFailure('当前识曲额度或令牌不可用，请检查个人 AudD 令牌');
      }
      throw RecognitionFailure('识曲服务未接受这段音频${code == null ? '' : '（$code）'}');
    }
    final result = data['result'];
    if (result == null) return null;
    if (result is! Map ||
        result['title'] is! String ||
        (result['title'] as String).trim().isEmpty) {
      throw const RecognitionFailure('识曲服务返回了无效歌曲信息');
    }
    return IdentifiedTrack(
        (result['title'] as String).trim(),
        result['artist']?.toString().trim() ?? '',
        result['album']?.toString().trim() ?? '');
  }
}
