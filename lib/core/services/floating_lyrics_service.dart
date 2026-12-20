import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../player/lrc_parser.dart';
import '../player/player_controller.dart';

class FloatingLyricsService extends ChangeNotifier with WidgetsBindingObserver {
  FloatingLyricsService._();
  static final instance = FloatingLyricsService._();
  static const _channel = MethodChannel('com.music.player/floating_lyrics');
  static const _key = 'floatingLyrics.v1';
  static const defaults = <String, Object>{
    'translation': true,
    'align': 1,
    'theme': 0,
    'size': 18,
    'strength': 24
  };
  final _values = <String, Object>{
    ...defaults,
    'enabled': false,
    'locked': false
  };
  bool flag(String key) => _values[key] == true;
  int number(String key) => _values[key] as int;
  bool granted = false;
  bool _pending = false;
  String? error;
  PlayerController? _player;
  StreamSubscription<Duration>? _positions;
  SharedPreferences? _prefs;
  String _raw = '';
  List<LrcLine> _lines = [];
  bool get active => granted && flag('enabled');

  void attach(PlayerController player) {
    if (_player != null) detach(_player!);
    _player = player;
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'lock':
          change('locked', true);
        case 'hide':
          change('enabled', false);
        case 'previous':
          await player.previous();
        case 'next':
          await player.next();
        case 'toggle':
          await player.togglePlay();
        case 'ready':
          await refresh();
      }
    });
    unawaited(refresh());
  }

  void detach(PlayerController player) {
    if (_player != player) return;
    WidgetsBinding.instance.removeObserver(this);
    player.removeListener(_sync);
    _player = null;
    unawaited(_positions?.cancel());
    _positions = null;
    _channel.setMethodCallHandler(null);
    unawaited(_send('hide'));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refresh());
  }

  Future<void> refresh() async {
    if (!Platform.isAndroid) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_prefs == null) {
        _prefs = prefs;
        final saved = jsonDecode(prefs.getString(_key) ?? '{}');
        if (saved is Map) {
          for (final key in _values.keys.toList()) {
            if (saved[key].runtimeType == _values[key].runtimeType) {
              _values[key] = saved[key];
            }
          }
        }
      }
      granted = await _channel.invokeMethod<bool>('granted') ?? false;
      error = null;
      if (_pending && granted) change('enabled', true);
      _pending = false;
    } catch (_) {
      granted = false;
      error = '暂时无法读取悬浮窗权限';
    }
    _apply();
  }

  // Only called from an explicit user gesture.
  Future<void> authorize({bool enable = false}) async {
    if (!Platform.isAndroid) return;
    _pending = enable;
    try {
      await _channel.invokeMethod<void>('authorize');
    } catch (_) {
      _pending = false;
      error = '请在系统设置中手动开启悬浮窗权限';
      notifyListeners();
    }
  }

  void change(String key, Object value) {
    _values[key] = value;
    _save();
  }

  void reset() {
    _values.addAll(defaults);
    unawaited(_send('reset'));
    _save();
  }

  void _save() {
    _prefs?.setString(_key, jsonEncode(_values));
    _apply();
  }

  void _apply() {
    notifyListeners();
    final player = _player;
    if (player == null) return;
    if (active) {
      if (_positions == null) {
        player.addListener(_sync);
        _positions = player.positionStream.listen(_sync);
      }
      _sync();
    } else {
      player.removeListener(_sync);
      unawaited(_positions?.cancel());
      _positions = null;
      unawaited(_send('hide'));
    }
  }

  Future<void> _send(String method, [Object? data]) async {
    try {
      await _channel.invokeMethod<void>(method, data);
    } on MissingPluginException {
      // The audio engine can start before MainActivity registers the plugin.
    } on PlatformException {
      if (method == 'render' && active) {
        error = '无法显示悬浮歌词，请检查系统悬浮窗权限';
        change('enabled', false);
      }
    }
  }

  void _sync([Duration? position]) {
    final player = _player;
    if (!active || player == null) return;
    final song = player.current;
    if (song == null) {
      unawaited(_send('hide'));
      return;
    }
    if (_raw != player.lyric) {
      _raw = player.lyric;
      _lines = parseLrc(_raw);
    }
    final now = position ?? player.position;
    var low = 0, end = _lines.length;
    while (low < end) {
      final mid = (low + end) ~/ 2;
      if (_lines[mid].time <= now) {
        low = mid + 1;
      } else {
        end = mid;
      }
    }
    var first = low - 1;
    while (first > 0 && _lines[first - 1].time == _lines[first].time) {
      first--;
    }
    final row = first < 0 ? null : _lines[first];
    final next = low < _lines.length ? _lines[low].time : player.duration;
    final span =
        row == null || next == null ? 0 : (next - row.time).inMilliseconds;
    final progress = row == null || span <= 0
        ? 0.0
        : ((now - row.time).inMilliseconds / span).clamp(0.0, 1.0);
    unawaited(_send('render', {
      ..._values,
      'text': row == null || row.text.isEmpty ? song.name : row.text,
      'second': flag('translation') && first >= 0 && first + 1 < low
          ? _lines[first + 1].text
          : '',
      'playing': player.playing,
      'progress': progress,
    }));
  }
}
