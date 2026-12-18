import 'dart:async';
import 'package:uuid/uuid.dart';
import '../api/api_client.dart';
import '../models/song.dart';

import '../api/music_social_api.dart';
import '../auth/auth_controller.dart';
import '../player/player_controller.dart';

/// 听歌时长心跳上报。
///
/// 只统计「真正在播放」的墙钟秒数：监听 [PlayerController] 的状态变化，
/// 当 [PlayerController.playbackAdvancing] 为真（已就绪且正在推进）时每秒累加；
/// 每满一个心跳周期（默认 30 秒）上报一次真实播放秒数。
/// 暂停时停止累计但不丢弃不足一个周期的余数；切歌不重置（后端按 user+day 聚合）。
/// 登录态变化 / 应用切后台时结算，避免串号或进程被杀导致丢数据。
class ListenTimeReporter {
  ListenTimeReporter({
    required PlayerController player,
    required AuthController auth,
    MusicSocialApi? api,
    this.interval = const Duration(seconds: 30),
  })  : _player = player,
        _auth = auth,
        _api = api ?? MusicSocialApi() {
    _repeats = _player.automaticRepeats.listen((_) => _finishTrack());
    _player.addListener(_syncPlaying);
    _syncPlaying();
  }

  final PlayerController _player;
  final AuthController _auth;
  final MusicSocialApi _api;
  final Duration interval;

  late final StreamSubscription<void> _repeats;
  Song? _song;
  int? _sequence;
  int _elapsed = 0;
  bool _started = false;
  bool _unsupported = false;
  void _finishTrack() {
    _sendSegment();
    _song = null;
    _started = false;
  }

  void _sendSegment() {
    final song = _song;
    final token = _auth.token;
    final seconds = _elapsed;
    _elapsed = 0;
    if (song == null ||
        seconds <= 0 ||
        token == null ||
        _unsupported ||
        song.source == 'local' ||
        song.id.isEmpty ||
        song.name.isEmpty) {
      return;
    }
    final body = {
      'eventId': const Uuid().v4(),
      'source': song.source,
      'songId': song.id,
      'name': song.name,
      'artist': song.artistNames.isEmpty ? '未知歌手' : song.artistNames,
      'seconds': seconds,
      'started': !_started
    };
    _started = true;
    unawaited(_deliver(body, token, _auth.sessionGeneration));
  }

  Future<void> _deliver(
      Map<String, Object> body, String token, int session) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      if (_auth.sessionGeneration != session || _auth.token != token) return;
      try {
        await ApiClient.instance.postJson('api/user/music/listening/event',
            body: body,
            headers: {'Authorization': 'Bearer $token'},
            retryUnauthorized: false);
        return;
      } on ApiException catch (error) {
        if (error.statusCode == 404 || error.statusCode == 405) {
          _unsupported = true;
        }
        if (error.statusCode != null && error.statusCode! < 500) return;
      } on Exception {/* Retry once with the same idempotency key. */}
      if (attempt == 0) await Future<void>.delayed(const Duration(seconds: 2));
    }
  }

  Timer? _tick;
  int _pendingSeconds = 0;
  bool _reporting = false;
  bool _wasAdvancing = false;

  /// [PlayerController] 是 ChangeNotifier；状态变化时据此启停计时器。
  /// 只有 advancing 由 false → true 才启动，避免频繁通知导致重复建 Timer。
  void _syncPlaying() {
    if (_sequence != _player.playbackSequence) {
      _finishTrack();
      _sequence = _player.playbackSequence;
    }
    final advancing = _player.playbackAdvancing;
    if (advancing == _wasAdvancing) return;
    _wasAdvancing = advancing;
    if (advancing) {
      _startTicking();
    } else {
      _stopTicking();
      _sendSegment();
    }
  }

  void _startTicking() {
    if (_tick != null) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_player.playbackAdvancing || _auth.token == null) return;
      _song ??= _player.current;
      if (_song != null) {
        _elapsed++;
        if (_elapsed >= interval.inSeconds) _sendSegment();
      }
      _pendingSeconds++;
      if (_pendingSeconds >= interval.inSeconds) unawaited(flush());
    });
  }

  void _stopTicking() {
    _tick?.cancel();
    _tick = null;
  }

  /// 立即上报当前累计的秒数（若已登录且有余数）。
  /// 上报失败时保留余数，下次再试；上报期间的新增秒数不会丢失。
  Future<void> flush() async {
    if (_reporting) return;
    final seconds = _pendingSeconds;
    if (seconds <= 0) return;
    final token = _auth.token;
    if (token == null) {
      // 未登录：丢弃未上报的秒数，避免登录后被算到新账号头上。
      _pendingSeconds = 0;
      return;
    }
    final session = _auth.sessionGeneration;
    _pendingSeconds -= seconds;
    _reporting = true;
    try {
      await _api.reportHeartbeat(seconds, token);
    } catch (_) {
      // 上报失败：把秒数放回，等待下一次心跳或前台结算重试。
      if (_auth.sessionGeneration == session) _pendingSeconds += seconds;
    } finally {
      _reporting = false;
    }
  }

  /// 登录态变化（登出/切换账号）时调用：先结算旧会话，再清空余数。
  void onSessionChanged() {
    _elapsed = 0;
    _song = null;
    _started = false;
    _pendingSeconds = 0;
  }

  void dispose() {
    unawaited(_repeats.cancel());
    _finishTrack();
    _player.removeListener(_syncPlaying);
    unawaited(flush());
    _stopTicking();
  }
}
