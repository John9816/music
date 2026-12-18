import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../core/api/music_recognition_api.dart';

enum _Input { microphone, device, file }

class MusicRecognitionPage extends StatefulWidget {
  const MusicRecognitionPage({super.key, this.api, this.pickClip});
  final MusicRecognitionApi? api;
  final Future<XFile?> Function()? pickClip;
  @override
  State<MusicRecognitionPage> createState() => _MusicRecognitionPageState();
}

class _MusicRecognitionPageState extends State<MusicRecognitionPage>
    with WidgetsBindingObserver {
  final _token = TextEditingController();
  Completer<void>? _cancel;
  http.Client? _client;
  bool _microphone = false;
  bool _deviceCapture = false;
  static const _device = MethodChannel('duckmusic/recognition');
  String _message = '';
  IdentifiedTrack? _track;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _stop() {
    final cancel = _cancel;
    if (cancel != null && !cancel.isCompleted) cancel.complete();
    if (_deviceCapture) {
      unawaited(_device.invokeMethod<void>('cancel').catchError((Object _) {}));
    }
    _client?.close();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_microphone &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached)) {
      _stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    _token.dispose();
    super.dispose();
  }

  Future<Uint8List?> _capture(Completer<void> cancel) async {
    final recorder = AudioRecorder();
    Directory? directory;
    bool recording = false;
    try {
      if (!await recorder.hasPermission()) {
        throw const RecognitionFailure('未获得麦克风权限，请在系统设置中允许录音或选择音频片段');
      }
      if (cancel.isCompleted) return null;
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle == AppLifecycleState.paused ||
          lifecycle == AppLifecycleState.hidden ||
          lifecycle == AppLifecycleState.detached) {
        throw const RecognitionFailure('请回到识曲页面后再开始录音');
      }
      _microphone = true;
      directory =
          await (await getTemporaryDirectory()).createTemp('duck-recognition-');
      if (cancel.isCompleted) return null;
      await recorder.start(
          const RecordConfig(
              encoder: AudioEncoder.aacLc,
              sampleRate: 44100,
              numChannels: 1,
              bitRate: 96000),
          path: '${directory.path}/clip.m4a');
      recording = true;
      if (cancel.isCompleted) return null;
      setState(() => _message = '正在聆听，约 9 秒…');
      final elapsed = Completer<void>();
      final timer = Timer(const Duration(seconds: 9), elapsed.complete);
      try {
        await Future.any([elapsed.future, cancel.future]);
      } finally {
        timer.cancel();
      }
      if (cancel.isCompleted) return null;
      final path = await recorder.stop();
      recording = false;
      if (path == null) throw const RecognitionFailure('没有录到音频，请重试');
      return await File(path).readAsBytes();
    } finally {
      try {
        if (recording) await recorder.cancel();
      } finally {
        try {
          await recorder.dispose();
        } finally {
          if (directory != null && await directory.exists()) {
            await directory.delete(recursive: true);
          }
        }
      }
    }
  }

  Future<void> _identify(_Input input) async {
    if (_cancel != null) return;
    final cancel = Completer<void>();
    setState(() {
      _cancel = cancel;
      _track = null;
      _message = switch (input) {
        _Input.microphone => '准备麦克风…',
        _Input.device => '授权后请播放待识别的音乐，采集约 9 秒…',
        _Input.file => '选择短音频片段',
      };
    });
    try {
      Uint8List? bytes;
      String extension = 'm4a';
      if (input == _Input.microphone) {
        bytes = await _capture(cancel);
      } else if (input == _Input.device) {
        _deviceCapture = true;
        try {
          bytes = await _device.invokeMethod<Uint8List>('capture');
          extension = 'wav';
          if (bytes == null) throw const RecognitionFailure('没有录到设备音频');
        } on PlatformException catch (e) {
          throw RecognitionFailure(e.message ?? '无法采集设备音频');
        } finally {
          _deviceCapture = false;
        }
      } else {
        final file = await (widget.pickClip?.call() ??
            openFile(acceptedTypeGroups: const [
              XTypeGroup(
                  label: '短音频',
                  extensions: ['mp3', 'm4a', 'wav', 'aac', 'flac', 'ogg'],
                  mimeTypes: ['audio/*'],
                  uniformTypeIdentifiers: ['public.audio']),
            ]));
        if (file == null || cancel.isCompleted) return;
        if (await file.length() > MusicRecognitionApi.maxBytes) {
          throw const RecognitionFailure('请选择不超过 2 MB 的短音频片段');
        }
        extension = file.name.split('.').last.toLowerCase();
        if (!const {'mp3', 'm4a', 'wav', 'aac', 'flac', 'ogg'}
            .contains(extension)) {
          extension = switch (file.mimeType?.split(';').first.toLowerCase()) {
            'audio/mpeg' => 'mp3',
            'audio/mp4' || 'audio/x-m4a' => 'm4a',
            'audio/wav' || 'audio/x-wav' => 'wav',
            'audio/ogg' => 'ogg',
            'audio/aac' => 'aac',
            'audio/flac' => 'flac',
            _ => extension,
          };
        }
        bytes = await file.readAsBytes();
      }
      if (bytes == null || cancel.isCompleted || !mounted) return;
      setState(() => _message = '正在匹配歌曲…');
      final client = _client = http.Client();
      final result = await (widget.api ?? MusicRecognitionApi())
          .identify(client, bytes, extension: extension, token: _token.text);
      if (!cancel.isCompleted && mounted) {
        setState(() {
          _track = result;
          _message = result == null ? '未找到匹配，请换一段清晰的音乐重试' : '';
        });
      }
    } catch (e) {
      if (mounted && !cancel.isCompleted) {
        setState(() => _message = switch (e) {
              RecognitionFailure() => e.message,
              TimeoutException() => '识曲请求超时，请重试',
              _ => '音频读取或网络请求失败，请检查后重试',
            });
      }
    } finally {
      _client?.close();
      _client = null;
      if (mounted) {
        setState(() {
          if (cancel.isCompleted || _message == '选择短音频片段') _message = '';
          _cancel = null;
          _microphone = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = _track;
    final idle = _cancel == null;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
        appBar: AppBar(title: const Text('听歌识曲')),
        body: SafeArea(
            top: false,
            child: ListView(padding: const EdgeInsets.all(22), children: [
              Icon(Icons.graphic_eq_rounded, size: 72, color: scheme.primary),
              const SizedBox(height: 16),
              const Text(
                  '识别一段约 9 秒的音乐，或选择不超过 2 MB 的短音频。开始识别后，这段音频会发送至 AudD 匹配。'),
              const SizedBox(height: 18),
              FilledButton.icon(
                  onPressed: idle ? () => _identify(_Input.microphone) : null,
                  icon: const Icon(Icons.mic_rounded),
                  label: const Text('开始听歌识曲')),
              if (Platform.isAndroid)
                OutlinedButton.icon(
                    onPressed: idle ? () => _identify(_Input.device) : null,
                    icon: const Icon(Icons.phone_android_rounded),
                    label: const Text('识别设备内播放的音乐')),
              OutlinedButton.icon(
                  onPressed: idle ? () => _identify(_Input.file) : null,
                  icon: const Icon(Icons.audio_file_outlined),
                  label: const Text('选择音频片段识别')),
              if (!idle)
                TextButton(onPressed: _stop, child: const Text('取消识别')),
              if (_message.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Semantics(liveRegion: true, child: Text(_message))),
              if (track != null)
                Card(
                    child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(track.title,
                                  style:
                                      Theme.of(context).textTheme.titleLarge),
                              if (track.artist.isNotEmpty) Text(track.artist),
                              if (track.album.isNotEmpty) Text(track.album),
                              TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, track.query),
                                  child: const Text('在曲库中搜索')),
                            ]))),
              ExpansionTile(title: const Text('个人识曲令牌（可选）'), children: [
                TextField(
                    controller: _token,
                    enabled: idle,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                        labelText: 'AudD API 令牌', helperText: '仅用于本页，本机不保存')),
              ]),
            ])));
  }
}
