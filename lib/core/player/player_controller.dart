import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:just_audio/just_audio.dart';

import '../api/api_client.dart';
import '../api/music_api.dart';
import '../config/audio_quality_policy.dart';
import '../models/song.dart';
import '../models/playback_info.dart';
import '../network/image_request_policy.dart';
import '../network/network_connectivity.dart';
import '../services/cache_service.dart';
import '../services/artwork_color_service.dart';
import '../services/song_download_service.dart';
import '../services/local_music_service.dart';
import '../settings/settings_controller.dart';
import 'lrc_parser.dart';
import 'audio_source_policy.dart';
import 'last_playback_store.dart';
import 'macos_caching_audio_source.dart';
import 'playback_coordinator.dart';
import 'equalizer_controller.dart';
import 'source_fallback_resolver.dart';

enum PlaybackErrorKind { none, generic, loginRequired, membershipRequired }

enum AudioLoadingMode { local, downloaded, cached, streaming }

enum PlaybackMode { listLoop, singleLoop, shuffle, sequential }

/// 播放控制，对应 macOS 版 PlaybackCoordinator。
/// 底层使用 just_audio：Android → ExoPlayer、iOS/macOS → AVPlayer、
/// Windows → Media Foundation，一套 API 四平台通用。
class PlayerController extends ChangeNotifier with WidgetsBindingObserver {
  PlayerController({
    required SettingsController settings,
    AudioPlayer? audioPlayer,
    MusicApi? musicApi,
    Future<File?> Function(Song song)? localFileFor,
    Future<LocalAudio?> Function(Song song)? localAudioFor,
    CacheService? cacheService,
    Future<void> Function(SettingsController settings)? maintainAudioCache,
    LastPlaybackStore? lastPlaybackStore,
    Future<void> Function()? beforePlayback,
    bool enablePrefetch = true,
    bool enableAutoSkip = true,
    bool enableSourceFallback = true,
    bool enableAutoMix = true,
    Future<void> Function(Uri artworkUri)? warmArtwork,
    ArtworkColorService? artworkColorService,
  })  : _settings = settings,
        _enablePrefetch = enablePrefetch,
        _enableAutoSkip = enableAutoSkip,
        _enableSourceFallback = enableSourceFallback,
        _enableAutoMix = enableAutoMix,
        _warmArtwork = warmArtwork,
        _artworkColorService = artworkColorService,
        _api = musicApi ?? MusicApi(),
        _localFileFor = localFileFor,
        _localAudioFor =
            localAudioFor ?? SongDownloadService.instance.localAudioFor,
        _cacheService = cacheService ?? CacheService.instance,
        _maintainAudioCache = maintainAudioCache ??
            ((settings) => (cacheService ?? CacheService.instance)
                .maintainAudioCache(settings)),
        _lastPlaybackStore =
            lastPlaybackStore ?? SharedPreferencesLastPlaybackStore(),
        _beforePlayback = beforePlayback {
    _player = audioPlayer ??
        AudioPlayer(
          useProxyForRequestHeaders:
              !usesNativeAudioHeaders(defaultTargetPlatform),
        );
    // Plugin pipeline effects activate before ExoPlayer has a session on some
    // devices, leaving the first load hanging. Bind our effect after load.
    equalizer = EqualizerController(
      target:
          audioPlayer == null && defaultTargetPlatform == TargetPlatform.android
              ? SessionEqualizerTarget(() => _player.androidAudioSessionId)
              : null,
    );
    PlaybackCoordinator.instance.register(this, pause);
    _positionController = StreamController<Duration>.broadcast(
      sync: true,
    );
    _positionStream = _positionController.stream;
    WidgetsBinding.instance.addObserver(this);
    _playbackSub = _player.playbackEventStream.listen(
      _onPlaybackEvent,
      onError: _onPlaybackError,
    );
    // Forward just_audio's source-aware clock. The sampler below is retained
    // as a watchdog because mobile platforms may temporarily pause Dart stream
    // delivery around background/foreground transitions.
    _nativePositionSub = _player.positionStream.listen(
      _onNativePosition,
      onError: (Object error, StackTrace stackTrace) {},
    );
    _playingSub = _player.playingStream.distinct().listen((playing) {
      if (playing) {
        _pauseGuard?.cancel();
        // 只有在真正出声后才清零连续跳过计数。若仅 setAudioSource/play 成功
        // 但随后播放流报错，计数得以保留，避免坏歌被反复跳过形成死循环。
        _autoSkipStreak = 0;
        _resumeGuardUntil = _lastEmittedPosition == null
            ? null
            : DateTime.now().add(const Duration(milliseconds: 250));
        _startPositionSampling();
      } else {
        _resumeGuardUntil = null;
        _stopPositionSampling();
        _emitNativePosition(force: true);
        _checkpointPlayback();
      }
      notifyListeners();
    });
    // Some streams expose their duration after playback has already started.
    // Notify consumers so progress bars recalculate their denominator.
    _durationSub = _player.durationStream.distinct().listen((duration) {
      notifyListeners();
    });
  }

  final SettingsController _settings;
  late final AudioPlayer _player;
  late final EqualizerController equalizer;
  final MusicApi _api;
  final Future<File?> Function(Song song)? _localFileFor;
  final Future<LocalAudio?> Function(Song song) _localAudioFor;
  final CacheService _cacheService;
  final Future<void> Function(SettingsController settings) _maintainAudioCache;
  final LastPlaybackStore _lastPlaybackStore;
  final Future<void> Function()? _beforePlayback;
  final bool _enablePrefetch;
  final bool _enableAutoSkip;
  final bool _enableSourceFallback;
  final bool _enableAutoMix;
  final Future<void> Function(Uri artworkUri)? _warmArtwork;
  final ArtworkColorService? _artworkColorService;

  /// 当前封面主色。播放页用它做切歌背景渐变过渡（对标 TuneFreeNext 的
  /// DynamicArtworkController）。未注入着色服务时保持初始中性色。
  static const Color fallbackArtworkColor = Color(0xff243746);
  final ValueNotifier<Color> artworkColor =
      ValueNotifier<Color>(fallbackArtworkColor);
  int _artworkColorSeq = 0;

  // --- AutoMix 平滑切歌（单 player 近似，对标 TuneFreeNext 的 AutoMix）---
  // 真原生 AutoMix 走 native_auto_mix_port 做双音轨交叉淡化 + ReplayGain；
  // 单 AudioPlayer 无法同时持有两条音轨，这里在“自然播放结束”切歌时做
  // 淡出→命中预取切歌→淡入，消除突兀静音断层。手动切歌不引入淡入延迟。
  int _autoMixFadeSeq = 0;
  double _autoMixTargetVolume = 1.0;

  late final StreamController<Duration> _positionController;
  late final Stream<Duration> _positionStream;

  StreamSubscription<PlaybackEvent>? _playbackSub;
  StreamSubscription<Duration>? _nativePositionSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<Duration?>? _durationSub;
  Timer? _positionSampler;
  Duration? _lastEmittedPosition;
  DateTime? _resumeGuardUntil;
  Timer? _pauseGuard;
  Timer? _seekTimer;
  Duration? _pendingSeek;
  Duration? _deferredSeek;
  Completer<void>? _seekCompleter;
  bool _seekInFlight = false;
  Future<void>? _activeSeek;
  Timer? _volumeTimer;
  double? _pendingVolume;
  Completer<void>? _volumeCompleter;
  bool _volumeInFlight = false;
  bool _positionSourceReady = false;
  Future<void>? _restoreLastPlaybackFuture;

  int _queueGeneration = 0;
  int get queueGeneration => _queueGeneration;
  Future<bool> Function()? loadMoreQueue;
  List<Song> _queue = [];

  // --- 下一首预加载（对标 TuneFreeNext 的 _ensureNextPrepared /
  //     _prepareNextPlayable / _activatePreparedNext）---
  // 当前歌起播后提前解析下一首；切歌复用已完成或正在进行的解析，
  // 避免快速切歌时重复请求同一个播放地址。
  final Map<String, _PrefetchedPlayback> _prefetched = {};
  final Map<String, Future<ResolvedPlaybackInfo?>> _prefetchPending = {};
  int _prefetchGeneration = 0;
  static const Duration _prefetchTtl = Duration(minutes: 5);

  /// 自动跳过计数器：连续跳过达到队列长度后停止，避免整队列不可播时死循环。
  int _autoSkipStreak = 0;
  Timer? _autoSkipTimer;

  // --- 断网恢复：网络中断时记录进度并等待恢复，联网后自动续播 ---
  /// 正在等待网络恢复（供 UI 显示"等待联网后自动继续"）。
  bool _awaitingNetwork = false;

  /// 断网瞬间的播放进度，联网后从该位置续播。
  Duration? _networkResumePosition;

  /// 一次性续播位置：由网络恢复流程设置，下一次 playAt 消费后清空。
  Duration? _pendingResumePosition;

  /// 网络等待的订阅，手动切歌/暂停/dispose 时取消，避免串台。
  StreamSubscription<bool>? _networkSub;

  bool get awaitingNetwork => _awaitingNetwork;

  void _invalidatePrefetch() {
    _prefetchGeneration++;
    _prefetched.clear();
    _prefetchPending.clear();
  }

  String _songKey(Song song) => '${song.source}:${song.id}';

  String _prefetchKey(Song song) => '${_songKey(song)}:'
      '${normalizeQualityForSource(song.source, _settings.qualityForSource(song.source))}';

  void appendQueue(List<Song> songs, {required int generation}) {
    if (generation != _queueGeneration || songs.isEmpty) return;
    final seen = _queue.map((s) => '${s.source}:${s.id}').toSet();
    _invalidatePrefetch();
    _queue.addAll(songs.where((s) => seen.add('${s.source}:${s.id}')));
    if (_queue.length > 200 && _index > 20) {
      final remove = min(_index - 20, _queue.length - 200);
      _queue.removeRange(0, remove);
      _index -= remove;
    }
    _queueSnapshot = null;
    notifyListeners();
  }

  List<Song>? _queueSnapshot;
  int _index = -1;
  Song? _current;
  String _lyric = '';
  bool _lyricLoading = false;
  bool _restoredLyricsPending = false;
  // A restored song can be scrubbed without loading or starting its audio.
  Duration? _restoredPosition;
  Duration _savedPosition = Duration.zero;
  String? _effectiveQuality;
  AudioIdentity? _audioIdentity;
  AudioLoadingMode? _audioLoadingMode;
  AudioLoadingMode? get audioLoadingMode => _audioLoadingMode;
  String? get effectiveSource => _audioIdentity?.source;
  bool _loading = false;
  bool _liked = false;
  bool _shuffle = false;
  LoopMode _loopMode = LoopMode.all;
  VoidCallback? _onSleepTrackEnd;
  int? _sleepCompletedPlaySeq;

  Future<void> setStopAtTrackEnd(VoidCallback? onEnd) async {
    _onSleepTrackEnd = onEnd;
    await _player.setLoopMode(onEnd == null && _loopMode == LoopMode.one
        ? LoopMode.one
        : LoopMode.off);
  }

  String? _error;
  PlaybackErrorKind _errorKind = PlaybackErrorKind.none;

  bool get liked => _liked;

  /// Desktop controls stop at the final track unless another is available.
  bool get canAdvance =>
      queue.isNotEmpty &&
      (queueIndex < queue.length - 1 ||
          loopMode != LoopMode.off ||
          (shuffle && queue.length > 1) ||
          loadMoreQueue != null);

  bool get shuffle => _shuffle;
  LoopMode get loopMode => _loopMode;
  PlaybackMode get playbackMode => _shuffle
      ? PlaybackMode.shuffle
      : _loopMode == LoopMode.one
          ? PlaybackMode.singleLoop
          : _loopMode == LoopMode.off
              ? PlaybackMode.sequential
              : PlaybackMode.listLoop;

  void toggleLike() {
    _liked = !_liked;
    notifyListeners();
  }

  void setLiked(bool value) {
    if (_liked == value) return;
    _liked = value;
    notifyListeners();
  }

  /// 播放请求序号：快速连点时只有最后一次操作生效，
  /// 旧请求即使晚返回也不会覆盖当前状态（彻底消除点歌竞态卡死）。
  int _playSeq = 0;

  /// 播放成功后的回调（用于记录播放历史等副作用）。
  void Function(Song song)? onSongPlayed;

  /// 当前歌曲变化时的回调（用于同步收藏等账号状态）。
  void Function(Song song)? onSongChanged;

  /// 播放接口要求有效会员时通知主界面打开兑换入口。
  VoidCallback? onMembershipRequired;

  // --- getters ---
  List<Song> get queue => _queueSnapshot ??= List.unmodifiable(_queue);
  Song? get current => _current;
  int get playbackSequence => _playSeq;
  Stream<void> get automaticRepeats => _player.positionDiscontinuityStream
      .where((event) =>
          _loopMode == LoopMode.one &&
          !_loading &&
          event.reason == PositionDiscontinuityReason.autoAdvance)
      .map<void>((_) {});
  bool get playing => _player.playing;
  bool get playbackAdvancing =>
      _player.playing &&
      !_loading &&
      _player.processingState == ProcessingState.ready;

  /// Native session for Android playback visualization; null until available.
  int? get audioSessionId => _player.androidAudioSessionId;
  Stream<int?> get audioSessionIdStream => _player.androidAudioSessionIdStream;
  Duration get position {
    if (!_positionSourceReady) return _restoredPosition ?? Duration.zero;
    return _guardPosition(_player.position);
  }

  /// Shared for the controller lifetime so widget rebuilds cannot restart the
  /// progress clock before it emits its next value.
  Stream<Duration> get positionStream => _positionStream;

  /// 已缓冲进度，供系统媒体控件绘制缓冲条。与 [position] 一样在音源就绪前返回零。
  Duration get bufferedPosition {
    if (!_positionSourceReady) return Duration.zero;
    return _player.bufferedPosition;
  }

  Duration? get duration =>
      _effectiveDuration(_positionSourceReady ? _player.duration : null);

  Duration? _effectiveDuration(Duration? loaded) {
    if (loaded != null && loaded > Duration.zero) return loaded;
    final actualMs = _audioIdentity?.durationMs ?? 0;
    final fallbackMs = actualMs > 0 ? actualMs : _current?.durationMs ?? 0;
    return fallbackMs > 0 ? Duration(milliseconds: fallbackMs) : null;
  }

  void _emitNativePosition({bool force = false}) {
    if (_positionController.isClosed) return;
    final nativePosition = position;
    _emitPosition(nativePosition, force: force);
  }

  void _onNativePosition(Duration nativePosition) {
    if (!_positionSourceReady) return;
    _emitPosition(_guardPosition(nativePosition));
  }

  Duration _guardPosition(Duration nativePosition) {
    final total = duration;
    final previous = _lastEmittedPosition;
    if (_pauseGuard?.isActive == true && !_player.playing) {
      if (nativePosition == Duration.zero && previous != null) return previous;
      _pauseGuard?.cancel();
    }
    // just_audio caps its playing position at the event duration. A zero
    // seekable range can therefore pin position to zero until pause, even
    // though we have a valid recording duration. Use the same event anchor
    // and playback rate, with the controller's duration as the cap.
    if (nativePosition == Duration.zero &&
        _player.duration == Duration.zero &&
        playbackAdvancing) {
      final event = _player.playbackEvent;
      if (event.processingState == ProcessingState.ready) {
        final elapsed = DateTime.now().difference(event.updateTime);
        nativePosition = event.updatePosition +
            (elapsed.isNegative ? Duration.zero : elapsed * _player.speed);
      }
    }
    final clamped = nativePosition < Duration.zero
        ? Duration.zero
        : total != null && nativePosition > total
            ? total
            : nativePosition;
    final guardUntil = _resumeGuardUntil;
    // A resume can briefly report the old zero anchor. Hold the last observed
    // position for at most 250ms; never invent progress. Buffering, paused seeks
    // and persistent native resets must immediately use the actual timeline.
    if (previous != null &&
        clamped < previous &&
        _player.playing &&
        _player.processingState == ProcessingState.ready &&
        !_seekInFlight &&
        guardUntil != null &&
        DateTime.now().isBefore(guardUntil)) {
      return total != null && previous > total ? total : previous;
    }
    return clamped;
  }

  void _emitPosition(Duration nativePosition, {bool force = false}) {
    if (_positionController.isClosed) return;
    if (!force && nativePosition == _lastEmittedPosition) return;
    _lastEmittedPosition = nativePosition;
    // Bound writes during long sessions. Pauses and completed seeks save
    // immediately, even if they fall between these checkpoints.
    if ((nativePosition - _savedPosition).abs().inSeconds >= 10 &&
        !_seekInFlight &&
        playbackAdvancing) {
      _checkpointPlayback();
    }
    _positionController.add(nativePosition);
  }

  Future<void> _savePlayback(Song song, Duration value) async {
    _savedPosition = value;
    final store = _lastPlaybackStore;
    try {
      if (store is ResumablePlaybackStore) {
        await store.saveAt(song, value);
      } else {
        await store.save(song);
      }
    } catch (_) {
      // Local history is optional and must never interrupt playback.
    }
  }

  void _checkpointPlayback() {
    final song = _current;
    if (song == null ||
        _loading ||
        !_positionSourceReady ||
        _lastPlaybackStore is! ResumablePlaybackStore) {
      return;
    }
    final value = _player.processingState == ProcessingState.completed
        ? Duration.zero
        : _lastEmittedPosition;
    if (value == null || value == _savedPosition) return;
    unawaited(_savePlayback(song, value));
  }

  void _startPositionSampling() {
    _emitNativePosition(force: true);
    _positionSampler ??= Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => _emitNativePosition(),
    );
  }

  void _stopPositionSampling() {
    _positionSampler?.cancel();
    _positionSampler = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _checkpointPlayback();
      return;
    }
    _stopPositionSampling();
    if (_player.playing) _startPositionSampling();
    _emitNativePosition(force: true);
  }

  Future<void>? _resetSeekSession() {
    _pauseGuard?.cancel();
    final activeSeek = _activeSeek;
    _seekTimer?.cancel();
    _seekTimer = null;
    _pendingSeek = null;
    _deferredSeek = null;
    _completeSeek();
    return activeSeek;
  }

  String get lyric => _lyric;
  bool get lyricLoading => _lyricLoading;
  String? get effectiveQuality => _effectiveQuality;
  bool get loading => _loading;
  String? get error => _error;
  PlaybackErrorKind get errorKind => _errorKind;
  bool get requiresLogin => _errorKind == PlaybackErrorKind.loginRequired;
  bool get requiresMembership =>
      _errorKind == PlaybackErrorKind.membershipRequired;
  double get volume => _player.volume;
  double get playbackSpeed => _player.speed;
  Future<void> _speedWrites = Future<void>.value();
  Future<void> setPlaybackSpeed(double speed) {
    if (!SettingsController.playbackSpeeds.contains(speed)) {
      return Future<void>.error(ArgumentError.value(speed));
    }
    final write = _speedWrites.then((_) async {
      await _player.setSpeed(speed);
      if (hasListeners) notifyListeners();
      await _settings.rememberPlaybackSpeed(speed);
    });
    _speedWrites =
        write.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return write;
  }

  Future<void> setVolume(double v) {
    _pendingVolume = v.clamp(0.0, 1.0).toDouble();
    final completer = _volumeCompleter ??= Completer<void>();
    _scheduleVolumeFlush();
    return completer.future;
  }

  int get queueIndex => _index;

  // --- actions ---

  Future<void> restoreLastPlayback({
    Future<Song?> Function()? preferredLoader,
  }) {
    return _restoreLastPlaybackFuture ??=
        _restoreLastPlayback(preferredLoader: preferredLoader);
  }

  Future<void> _restoreLastPlayback({
    Future<Song?> Function()? preferredLoader,
  }) async {
    final restoreSeq = _playSeq;
    Song? song;
    var loadedFromHistory = false;
    if (preferredLoader != null) {
      try {
        song = await preferredLoader();
        loadedFromHistory = true;
      } catch (_) {
        song = await _lastPlaybackStore.load();
      }
    } else {
      song = await _lastPlaybackStore.load();
    }
    if (song == null) {
      if (loadedFromHistory && _current == null && restoreSeq == _playSeq) {
        try {
          await _lastPlaybackStore.clear();
        } catch (_) {}
      }
      return;
    }
    if (_current != null || restoreSeq != _playSeq) return;
    if (song.source == 'qq' &&
        (song.name == song.id || song.name.trim().isEmpty)) {
      try {
        final repaired = await _api
            .qqTrack(song.id)
            .timeout(const Duration(milliseconds: 1500));
        if (_current != null || restoreSeq != _playSeq) return;
        if (repaired != null && repaired.id == song.id) {
          song = repaired;
          loadedFromHistory = true;
        }
      } on Exception {/* Keep offline playback available. */}
    }
    if (song == null || _current != null || restoreSeq != _playSeq) return;
    var saved = Duration.zero;
    final store = _lastPlaybackStore;
    if (store is ResumablePlaybackStore) {
      try {
        saved = await store.loadPosition(song);
      } catch (_) {/* A corrupt checkpoint should not discard the song. */}
      if (_current != null || restoreSeq != _playSeq) return;
    }
    _queue = [song];
    _queueSnapshot = null;
    _index = 0;
    _current = song;
    _clearResolvedAudio();
    _restoredPosition = saved;
    _savedPosition = saved;
    _restoredLyricsPending = song.source != 'local' && song.id.isNotEmpty;
    _loading = false;
    _positionSourceReady = false;
    _lastEmittedPosition = null;
    _resumeGuardUntil = null;
    _emitNativePosition(force: true);
    notifyListeners();
    onSongChanged?.call(song);
    if (loadedFromHistory &&
        restoreSeq == _playSeq &&
        identical(_current, song)) {
      unawaited(_savePlayback(song, position));
    }
  }

  Future<void> playQueue(List<Song> songs, {int index = 0}) async {
    if (songs.isEmpty) return;
    _queueGeneration++;
    _invalidatePrefetch();
    loadMoreQueue = null;
    _queue = List.of(songs);
    _queueSnapshot = null;
    await playAt(index);
  }

  /// Both indices are final list positions. Keep playback attached to the same
  /// occurrence even when a playlist contains duplicate recordings.
  void reorderQueue(int from, int to) {
    if (from == to ||
        from < 0 ||
        to < 0 ||
        from >= _queue.length ||
        to >= _queue.length) {
      return;
    }
    _queue.insert(to, _queue.removeAt(from));
    if (_index == from) {
      _index = to;
    } else if (from < _index && to >= _index) {
      _index--;
    } else if (from > _index && to <= _index) {
      _index++;
    }
    _queueSnapshot = null;
    _invalidatePrefetch();
    notifyListeners();
  }

  /// 将队列中的指定歌曲移到当前歌曲之后，不中断当前播放。
  void moveToNext(int index) {
    if (index < 0 || index >= _queue.length || index == _index) return;
    reorderQueue(index, index < _index ? _index : _index + 1);
  }

  /// 将任意歌曲插入当前歌曲之后，用于各端统一的“下一首播放”。
  void playNext(Song song, {int? queueIndex}) {
    if (_current == null || _queue.isEmpty) {
      unawaited(playQueue([song]));
      return;
    }
    if (song.id == _current!.id && song.source == _current!.source) return;
    if (queueIndex != null &&
        queueIndex >= 0 &&
        queueIndex < _queue.length &&
        _queue[queueIndex].id == song.id &&
        _queue[queueIndex].source == song.source) {
      moveToNext(queueIndex);
      return;
    }

    final existing = _queue.indexWhere(
      (item) => item.id == song.id && item.source == song.source,
    );
    if (existing >= 0) {
      _queue.removeAt(existing);
      if (existing < _index) _index--;
    }
    _queue.insert((_index + 1).clamp(0, _queue.length), song);
    _queueSnapshot = null;
    _invalidatePrefetch();
    notifyListeners();
  }

  Future<void> playAt(int index) async {
    if (index < 0 || index >= _queue.length) return;
    // 用户主动切歌即视为干预，取消任何后台网络等待。
    // 但断网恢复自己触发的 playAt 前已清空 _awaitingNetwork 并设置了一次性
    // 续播位置，此处不会误伤（见 _pendingResumePosition）。
    _cancelNetworkWait();
    // 断网恢复续播：取出一次性续播位置并在音源就绪后应用，随后清空。
    final resumePosition = _pendingResumePosition;
    _pendingResumePosition = null;
    final seq = ++_playSeq;
    final timingSong = _queue[index];
    final timing = Stopwatch()..start();
    var lastTimingMs = 0;
    void trace(String stage) {
      if (!kDebugMode) return;
      final elapsed = timing.elapsedMilliseconds;
      debugPrint('PLAY_TIMING seq=$seq source=${timingSong.source} '
          'id=${timingSong.id} stage=$stage '
          'delta_ms=${elapsed - lastTimingMs} total_ms=$elapsed');
      lastTimingMs = elapsed;
    }

    // 新的播放请求取消上一轮待执行的自动跳过，避免手动干预后被旧定时器切走。
    _autoSkipTimer?.cancel();
    final restored =
        identical(_current, _queue[index]) ? _restoredPosition : null;
    final previousSeek = _resetSeekSession();
    if (restored != null && restored > Duration.zero) _deferredSeek = restored;
    _index = index;
    _current = _queue[index];
    _liked = false;
    _loading = true;
    _error = null;
    _errorKind = PlaybackErrorKind.none;
    _clearResolvedAudio();
    _positionSourceReady = false;
    _lastEmittedPosition = null;
    _resumeGuardUntil = null;
    _emitNativePosition(force: true);
    notifyListeners();
    onSongChanged?.call(_current!);
    trace('selected');
    try {
      await PlaybackCoordinator.instance.activate(this);
      if (seq != _playSeq) return;
      // Do not let a seek issued for the previous source overlap stop/load for
      // this source. A late native seek can otherwise target the new song.
      if (previousSeek != null) {
        try {
          await previousSeek;
        } catch (_) {}
        if (seq != _playSeq) return;
      }
      await _player.stop();
      if (seq != _playSeq) return;
      trace('stopped');
      final song = _current!;
      final localUri = song.source == 'local'
          ? await LocalMusicService.instance.playbackUriFor(song)
          : null;
      final LocalAudio? downloaded;
      if (song.source == 'local') {
        downloaded = null;
        if (localUri == null) throw StateError('本地音乐不可读取，请重新扫描或检查音乐权限');
      } else if (_localFileFor != null) {
        final file = await _localFileFor(song);
        downloaded = file == null
            ? null
            : LocalAudio(
                file: file,
                identity: AudioIdentity(source: song.source),
                quality: _settings.qualityForSource(song.source),
              );
      } else {
        downloaded = await _localAudioFor(song);
      }
      if (seq != _playSeq) return; // 已被更新的操作取代
      trace('local_checked');
      final artworkUrl = normalizeRemoteImageUrl(song.album.picUrl);
      _updateArtworkColor(seq, artworkUrl);
      final fromNetwork = localUri == null && downloaded == null;
      var prefetched =
          fromNetwork ? _prefetched.remove(_prefetchKey(song)) : null;
      if (fromNetwork && prefetched == null) {
        final pending = _prefetchPending[_prefetchKey(song)];
        if (pending != null) {
          try {
            final info = await pending;
            if (info != null) {
              prefetched = _PrefetchedPlayback(info, DateTime.now());
            }
          } on ApiException catch (error) {
            if (_isPlaybackAccessError(error)) rethrow;
          } catch (_) {
            // 后台预解析失败时仍走正常解析（含音质回退/自动换源）。
          }
          if (seq != _playSeq) return;
        }
      }
      final fresh = prefetched != null &&
          DateTime.now().difference(prefetched.resolvedAt) < _prefetchTtl;
      var resolved = fromNetwork
          ? (fresh ? prefetched.resolved : await _resolveAudioUrl(song))
          : null;
      if (seq != _playSeq) return;
      trace(fresh ? 'prefetch_ready' : 'url_resolved');

      late AudioLoadingMode loadingMode;
      Future<AudioIdentity> load({required bool useCache}) async {
        loadingMode = localUri != null
            ? AudioLoadingMode.local
            : downloaded != null
                ? AudioLoadingMode.downloaded
                : AudioLoadingMode.streaming;
        final remote = resolved;
        var identity = remote?.info.audioIdentity ??
            downloaded?.identity ??
            const AudioIdentity(source: 'local');
        final audioUri = remote == null
            ? localUri ?? downloaded!.file.uri
            : Uri.parse(remote.url);
        File? cacheFile;
        if (remote != null &&
            useCache &&
            _settings.automaticAudioCache &&
            CacheService.supportsAutomaticAudioCache(identity.source)) {
          final file = await _cacheService.audioFileFor(song, remote.quality,
              identity: identity);
          if (await file.exists() && await file.length() > 0) {
            loadingMode = AudioLoadingMode.cached;
            // Cached bytes may have a different recording identity.
            identity = await _cacheService.audioIdentityFor(file) ??
                AudioIdentity(source: identity.source);
            cacheFile = file;
          } else {
            try {
              await _cacheService.saveAudioIdentity(file, identity);
              cacheFile = file;
            } catch (_) {
              // Playback can proceed without caching.
            }
          }
        }
        if (seq != _playSeq) return identity;
        final artworkHeaders = imageRequestHeaders(artworkUrl);
        final durationMs =
            identity.durationMs > 0 ? identity.durationMs : song.durationMs;
        final mediaItem = MediaItem(
          id: song.id,
          title: song.name,
          artist: song.artistNames,
          album: song.album.name,
          artUri: artworkUrl == null ? null : Uri.tryParse(artworkUrl),
          artHeaders: artworkHeaders.isEmpty ? null : artworkHeaders,
          duration: durationMs > 0 ? Duration(milliseconds: durationMs) : null,
        );
        final headers = audioHeadersFor(identity.source);
        final AudioSource source;
        if (cacheFile == null) {
          source = AudioSource.uri(audioUri,
              headers: audioUri.scheme == 'http' || audioUri.scheme == 'https'
                  ? headers
                  : null,
              tag: mediaItem);
        } else if (defaultTargetPlatform == TargetPlatform.macOS &&
            durationMs > 0 &&
            (identity.durationMs > 0 ||
                (identity.id == song.id && identity.source == song.source))) {
          source = MacOSCachingAudioSource(audioUri,
              durationMs: durationMs,
              cacheFile: cacheFile,
              headers: headers,
              tag: mediaItem);
        } else {
          // ignore: experimental_member_use
          source = LockCachingAudioSource(audioUri,
              cacheFile: cacheFile, headers: headers, tag: mediaItem);
        }
        trace('audio_load_start cache=${cacheFile != null} '
            'host=${audioUri.host} upstream=${identity.source}');
        await _player.setAudioSource(source).timeout(Duration(
            seconds: identity.source == 'qishui' && audioUri.scheme != 'file'
                ? 90
                : 20));
        trace('audio_load_ready');
        await _speedWrites;
        if (seq == _playSeq && _player.speed != _settings.playbackSpeed) {
          // A device/decoder that rejects a saved rate can still play the song.
          try {
            await _player.setSpeed(_settings.playbackSpeed);
          } on Exception catch (_) {}
        }
        return identity;
      }

      AudioIdentity? identity;
      try {
        identity = await load(useCache: true);
      } on PlayerException catch (initialError) {
        if (seq != _playSeq) return;
        if (!fromNetwork) rethrow;
        // Resolve a fresh ticket after rejecting prefetched audio. For other
        // failed remote loads, try standard quality and bypass automatic cache.
        final previousQuality = resolved!.quality;
        var loadError = initialError;
        if (fresh ||
            previousQuality != 'standard' ||
            _settings.automaticAudioCache) {
          final recovery = await _resolvePreferredAudio(
              song, fresh ? previousQuality : 'standard');
          if (seq != _playSeq) return;
          if (recovery != null) {
            resolved = recovery;
            try {
              identity = await load(useCache: false);
            } on PlayerException catch (error) {
              loadError = error;
            }
          }
        }
        if (seq != _playSeq) return;
        if (identity == null) {
          final upstreamSource = resolved.info.audioIdentity.source;
          final sourceError =
              loadError.message?.trim().toLowerCase() == 'source error';
          if (!_canUseSourceFallback ||
              !sourceError ||
              upstreamSource != song.source.toLowerCase()) {
            throw loadError;
          }
          var searchExpired = false;
          final alternative = await _tryFallbackSource(
            song,
            minimumMatch: .9,
            stillCurrent: () => seq == _playSeq && !searchExpired,
          ).timeout(const Duration(seconds: 8), onTimeout: () {
            searchExpired = true;
            return null;
          });
          if (seq != _playSeq) return;
          if (alternative == null) throw loadError;
          resolved = alternative;
          identity = await load(useCache: false);
        }
      }
      if (seq != _playSeq) return;
      _audioIdentity = identity;
      _audioLoadingMode = loadingMode;
      _effectiveQuality = resolved?.quality ?? downloaded?.quality ?? 'local';
      _positionSourceReady = true;
      unawaited(equalizer.refresh());
      while (seq == _playSeq && _deferredSeek != null) {
        final deferredSeek = _deferredSeek!;
        _deferredSeek = null;
        await _seekNative(deferredSeek, seq);
      }
      if (seq != _playSeq) return;
      // 断网恢复续播：音源就绪后回到中断前的进度。
      if (resumePosition != null && resumePosition > Duration.zero) {
        await _seekNative(resumePosition, seq);
      }
      if (seq != _playSeq) return;
      if (song.source != 'local' && identity.canLoadLyrics) {
        unawaited(_loadLyric(seq, identity.source, identity.id!));
      }
      _loading = false;
      _emitNativePosition(force: true);
      notifyListeners();

      await _prepareForPlayback();
      if (seq != _playSeq) return;
      trace('playback_prepared');
      // just_audio 的 play Future 在暂停或播放结束后才完成，不能在这里
      // await，否则整首歌期间都会被误判为“正在加载”。
      final playback = _player.play();
      trace('play_requested');
      notifyListeners();
      unawaited(_savePlayback(song, _lastEmittedPosition ?? Duration.zero));
      unawaited(_maintainAudioCache(_settings));
      if (seq == _playSeq) {
        onSongPlayed?.call(song);
        // 当前歌已起播，后台预解析下一首；不阻塞播放。
        // 连续跳过计数只在 playingStream 确认真正出声后清零。
        _triggerPrefetchNext(seq);
      }
      unawaited(playback.catchError((Object error, StackTrace stackTrace) {
        _setPlaybackError(seq, error);
      }));
    } catch (e) {
      trace('failed type=${e.runtimeType}');
      _setPlaybackError(seq, e);
    } finally {
      if (seq == _playSeq) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// 计算“下一首”索引，与 [next] 的顺序/shuffle 语义保持一致，
  /// 但不触发 loadMoreQueue 副作用（预取不能改变队列）。
  int? _peekNextIndex() {
    if (_queue.isEmpty || _index < 0) return null;
    if (_shuffle && _queue.length > 1) {
      // shuffle 的下一首由 next() 用 Random 决定，无法预测，故不预取。
      return null;
    }
    final next = _index + 1;
    if (next < _queue.length) return next;
    // 队尾：单曲循环/顺序模式不会自动前进；列表循环会回到开头。
    if (_loopMode == LoopMode.all && _queue.length > 1) return 0;
    return null;
  }

  /// 后台预解析下一首。只在确实需要网络解析的曲目上做，且用
  /// playSeq + prefetchGeneration 双重保护：切歌或队列变化后旧结果作废。
  void _triggerPrefetchNext(int seq) {
    if (!_enablePrefetch) return;
    if (seq != _playSeq) return;
    final nextIndex = _peekNextIndex();
    if (nextIndex == null) return;
    final song = _queue[nextIndex];
    if (song.source == 'local') return;
    final key = _prefetchKey(song);
    final cached = _prefetched[key];
    if (cached != null &&
        DateTime.now().difference(cached.resolvedAt) < _prefetchTtl) {
      return;
    }
    if (_prefetchPending.containsKey(key)) return;
    final generation = _prefetchGeneration;
    late final Future<ResolvedPlaybackInfo?> pending;
    pending = () async {
      try {
        // 下一首可能已有下载文件或本地缓存，此时无需网络预解析。
        final hasLocal = await _hasLocalAudio(song);
        if (hasLocal) return null;
        if (seq != _playSeq || generation != _prefetchGeneration) return null;
        final resolved = await _resolveAudioUrl(song, prefetch: true);
        // 切歌后前台仍可消费这个 Future；只禁止旧请求写入后台缓存。
        if (seq != _playSeq || generation != _prefetchGeneration) {
          return resolved;
        }
        if (_peekNextIndex() != nextIndex || _prefetchKey(song) != key) {
          return resolved;
        }
        _prefetched[key] = _PrefetchedPlayback(resolved, DateTime.now());
        // 音源就绪的同时预热下一首封面：切歌瞬间封面与主色已就位，
        // 消除模糊背景二次加载造成的视觉卡顿。
        if (_settings.crossfadeArtwork) {
          final nextArt = normalizeRemoteImageUrl(song.album.picUrl);
          final nextUri = nextArt == null ? null : Uri.tryParse(nextArt);
          final warm = _warmArtwork;
          if (nextUri != null && warm != null) {
            unawaited(warm(nextUri).catchError((_) {}));
          }
        }
        return resolved;
      } finally {
        if (identical(_prefetchPending[key], pending)) {
          _prefetchPending.remove(key);
        }
      }
    }();
    _prefetchPending[key] = pending;
    // 未被前台消费的预解析失败也必须有人处理，避免未捕获异常。
    unawaited(
        pending.then<void>((_) {}, onError: (Object _, StackTrace __) {}));
  }

  /// 后台预热当前封面并提取主色。切歌时旧主色保留，新主色就绪后由 UI
  /// 的 AnimatedContainer 平滑过渡过去。seq 保证乱序结果不会串色。
  void _updateArtworkColor(int seq, String? artworkUrl) {
    if (!_settings.crossfadeArtwork) return;
    final generation = ++_artworkColorSeq;
    if (artworkUrl == null || artworkUrl.isEmpty) return;
    final uri = Uri.tryParse(artworkUrl);
    if (uri == null) return;
    final warm = _warmArtwork;
    if (warm != null) unawaited(warm(uri).catchError((_) {}));
    final service = _artworkColorService;
    if (service == null) return;
    unawaited(service.colorFor(uri).then((color) {
      if (seq != _playSeq || generation != _artworkColorSeq) return;
      if (color != null) artworkColor.value = color;
    }).catchError((_) {}));
  }

  /// 判断一首歌是否已有可直接播放的本地来源（本地音乐 / 已下载）。
  Future<bool> _hasLocalAudio(Song song) async {
    if (song.source == 'local') return true;
    try {
      final localFileFor = _localFileFor;
      if (localFileFor != null && await localFileFor(song) != null) {
        return true;
      }
      final local = await _localAudioFor(song);
      return local != null;
    } catch (_) {
      return false;
    }
  }

  Future<ResolvedPlaybackInfo> _resolveAudioUrl(
    Song song, {
    bool prefetch = false,
    bool allowFallback = true,
  }) async {
    ApiException? lastError;
    final requestedQuality = _settings.qualityForSource(song.source);
    try {
      final resolved = await _resolvePreferredAudio(song, requestedQuality,
          prefetch: prefetch);
      if (resolved != null) return resolved;
    } on ApiException catch (error) {
      if (_isPlaybackAccessError(error)) rethrow;
      lastError = error;
    } catch (_) {
      // Try the existing source recovery policy for other resolver failures.
    }

    // 自动换源（对标 TuneFreeNext 的 AutomaticSourceFallbackResolver）：
    // 普通“拿不到地址”失败时，跨备用音源搜索同一首歌，按歌名+歌手+时长打分
    // 选最佳候选重解析。会员/登录错误在上方已 rethrow，不会走到这里。
    // 预热预取不触发换源，避免后台放大请求。
    if (allowFallback && !prefetch && _canUseSourceFallback) {
      final fallback = await _tryFallbackSource(song);
      if (fallback != null) return fallback;
    }

    if (lastError != null) throw lastError;
    if (song.source.trim().toLowerCase() == 'qq') {
      throw Exception('当前 QQ 音乐播放地址不可用，请稍后重试');
    }
    throw Exception('未获取到播放地址，请切换音乐源后重试');
  }

  bool _isPlaybackAccessError(ApiException error) =>
      error.unauthorized ||
      error.statusCode == 401 ||
      error.statusCode == 403 ||
      _looksLikeMembership(error.message);

  Future<ResolvedPlaybackInfo?> _resolvePreferredAudio(
    Song song,
    String requestedQuality, {
    bool prefetch = false,
  }) async {
    final requested = normalizeQualityForSource(song.source, requestedQuality);
    final qualities = [
      requested,
      if (!prefetch && requested != 'standard') 'standard'
    ];
    ApiException? unavailable;
    for (final quality in qualities) {
      try {
        final info = await _api
            .getPlaybackInfo(song.id,
                source: song.source, quality: quality, prefetch: prefetch)
            .timeout(const Duration(seconds: 12));
        final uri = Uri.tryParse(info.playUrl ?? '');
        if (uri != null &&
            (uri.scheme == 'https' || uri.scheme == 'http') &&
            uri.host.isNotEmpty) {
          return ResolvedPlaybackInfo(info: info, quality: quality);
        }
      } on ApiException catch (error) {
        if (_isPlaybackAccessError(error) ||
            (error.statusCode != 404 && error.statusCode != 422)) {
          rethrow;
        }
        unavailable = error;
      }
    }
    if (unavailable != null) throw unavailable;
    return null;
  }

  /// 跨备用音源打分匹配同一首歌，返回最佳候选的可播放信息。
  /// 顺序遍历备用源，每个源搜索一次并取打分最高的候选；全失败返回 null。
  static const List<String> _fallbackSources = [
    'netease',
    'qq',
    'kuwo',
    'qishui'
  ];
  static const SourceFallbackResolver _sourceResolver =
      SourceFallbackResolver();

  bool get _canUseSourceFallback =>
      _enableSourceFallback && _settings.autoSourceFallback;

  Future<ResolvedPlaybackInfo?> _tryFallbackSource(
    Song song, {
    double minimumMatch = SourceFallbackResolver.acceptThreshold,
    bool Function()? stillCurrent,
  }) async {
    final originalSource = song.source.trim().toLowerCase();
    final leadArtist = song.artists.isEmpty ? '' : song.artists.first.name;
    final keyword = leadArtist.isEmpty ? song.name : '${song.name} $leadArtist';
    for (final source in _fallbackSources) {
      if (stillCurrent?.call() == false) return null;
      if (source == originalSource) continue;
      List<Song> candidates;
      try {
        candidates = await _api
            .searchSongs(keyword, source: source, limit: 8)
            .timeout(const Duration(seconds: 8));
      } catch (_) {
        continue;
      }
      if (stillCurrent?.call() == false) return null;
      final best = _sourceResolver.bestCandidateOrNull(song, candidates);
      if (best == null ||
          _sourceResolver.matchScore(song, best) < minimumMatch) {
        continue;
      }
      try {
        // allowFallback:false 防止候选再次失败时递归换源。
        return await _resolveAudioUrl(best, allowFallback: false);
      } catch (_) {
        // 该候选不可用，继续下一个音源。
      }
    }
    return null;
  }

  /// A restored library entry has no loaded audio. Fetch its own lyrics only
  /// when displayed. Starting playback invalidates this request and selects
  /// the actual recording, including when the resolver changes sources.
  Future<void> loadRestoredLyrics() async {
    final song = _current;
    if (!_restoredLyricsPending || song == null) return;
    _restoredLyricsPending = false;
    final request = _loadLyric(_playSeq, song.source, song.id);
    notifyListeners();
    await request;
  }

  Future<void> _loadLyric(int seq, String source, String id) async {
    final song = _current;
    final identity = _audioIdentity;
    _lyricLoading = true;
    String? result;
    try {
      result = await _api
          .getLyric(id, source: source, requireVerified: true)
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      // A missing lyric must not interrupt audio playback.
    }
    if (!_lyricLoading ||
        seq != _playSeq ||
        !identical(_current, song) ||
        !identical(_audioIdentity, identity)) {
      return;
    }
    if (song != null &&
        source == song.source &&
        id == song.id &&
        _canUseSourceFallback &&
        result != null &&
        parseLrc(result).isEmpty) {
      _lyric = result.trim();
      notifyListeners();
      try {
        result = await _api
                .findTimedLyrics(song, result)
                .timeout(const Duration(seconds: 12)) ??
            result;
      } on Exception {/* Keep the original untimed text. */}
      if (!_lyricLoading ||
          seq != _playSeq ||
          !identical(_current, song) ||
          !identical(_audioIdentity, identity)) {
        return;
      }
    }
    _lyricLoading = false;
    _lyric = result?.trim() ?? '';
    notifyListeners();
  }

  void _onPlaybackEvent(PlaybackEvent event) {
    if (_positionSourceReady) _emitNativePosition();
    if (_positionSourceReady &&
        !_loading &&
        event.processingState != ProcessingState.loading &&
        _deferredSeek != null &&
        !_seekInFlight) {
      final deferredSeek = _deferredSeek!;
      _deferredSeek = null;
      _enqueueSeek(deferredSeek);
    }
    // 播放完毕自动切下一首（除非循环模式为 off 且当前为队列最后一首）
    if (_positionSourceReady &&
        !_loading &&
        event.processingState == ProcessingState.completed &&
        _queue.isNotEmpty) {
      if (_sleepCompletedPlaySeq == _playSeq) return;
      _checkpointPlayback();
      final sleepCallback = _onSleepTrackEnd;
      if (sleepCallback != null) {
        final completedSeq = _playSeq;
        _sleepCompletedPlaySeq = completedSeq;
        _onSleepTrackEnd = null;
        unawaited(Future<void>.microtask(() async {
          if (completedSeq != _playSeq) return;
          await _player.pause();
          if (completedSeq != _playSeq) return;
          await _player.setLoopMode(
              _loopMode == LoopMode.one && _onSleepTrackEnd == null
                  ? LoopMode.one
                  : LoopMode.off);
        }));
        sleepCallback();
        notifyListeners();
        return;
      }
      // 如果是"不循环"模式且播完最后一首，停在末尾不再自动播放
      if (_loopMode == LoopMode.off &&
          loadMoreQueue == null &&
          _index == _queue.length - 1 &&
          !_shuffle) {
        final completedSeq = _playSeq;
        _sleepCompletedPlaySeq = completedSeq;
        unawaited(Future<void>.microtask(() async {
          if (completedSeq != _playSeq) return;
          await _player.pause();
        }));
        notifyListeners();
        return;
      }
      // 自然播放结束：AutoMix 开启时走平滑淡出淡入切歌。
      unawaited(next(smooth: true));
      return;
    }
    notifyListeners();
  }

  void _onPlaybackError(Object error, StackTrace stackTrace) {
    // setAudioSource/play futures report errors with their own play sequence.
    // A shared stream error arriving during replacement may belong to the old
    // source and must not poison the newly selected song.
    if (_loading || !_positionSourceReady) return;
    _setPlaybackError(_playSeq, error);
  }

  void _setPlaybackError(int seq, Object error) {
    if (seq != _playSeq) return;
    _clearResolvedAudio();
    _loading = false;
    final apiError = error is ApiException ? error : null;
    final rawMessage = apiError?.message ?? error.toString();
    final message = rawMessage.replaceFirst(RegExp(r'^Exception: '), '');
    if (apiError?.unauthorized == true || apiError?.statusCode == 401) {
      _errorKind = PlaybackErrorKind.loginRequired;
      _error = '登录已失效，请重新登录';
    } else if (apiError?.statusCode == 403 || _looksLikeMembership(message)) {
      _errorKind = PlaybackErrorKind.membershipRequired;
      _error = '需要有效会员才能播放，请先兑换会员卡';
    } else {
      _errorKind = PlaybackErrorKind.generic;
      _error = message.isEmpty ? '播放失败，请重试' : message;
    }
    notifyListeners();
    if (_errorKind == PlaybackErrorKind.membershipRequired) {
      onMembershipRequired?.call();
      return;
    }
    // 解析/播放失败：先判断是否由断网引起。
    // 登录/会员错误必须让用户看到，不走网络等待。本地/已下载歌曲也不依赖网络。
    if (_errorKind == PlaybackErrorKind.generic) {
      final song = _current;
      final needsNetwork = song != null && song.source != 'local';
      if (needsNetwork) {
        unawaited(_handlePossibleNetworkFailure(seq));
      } else {
        _scheduleAutoSkip(seq);
      }
    }
  }

  /// 播放失败后探测真实网络连通性，区分「断网」与「坏源/服务错误」。
  ///
  /// 断网：不跳过、不弹失败，进入等待态记录进度；网络恢复后自动重新解析地址
  /// 并从原进度续播（重新走 playAt 会触发正常的换源逻辑）。用户在等待期间
  /// 切歌/暂停会取消等待，避免把新操作拉回旧歌。网络正常则沿用自动跳过。
  Future<void> _handlePossibleNetworkFailure(int seq) async {
    // 用真实端点探测，能识别"连着 WiFi 但无外网"，比网卡状态更准。
    final online = await NetworkConnectivity.instance.probeNow();
    if (seq != _playSeq) return; // 期间用户已切歌，交给新序列处理
    if (online) {
      // 网络正常 → 确实是坏源/解析失败，沿用原来的自动跳过。
      _scheduleAutoSkip(seq);
      return;
    }

    // 离线 → 进入等待态，保存进度并订阅恢复。
    _awaitingNetwork = true;
    _networkResumePosition = _lastEmittedPosition;
    _error = null;
    _errorKind = PlaybackErrorKind.none;
    notifyListeners();

    final completer = Completer<void>();
    await _networkSub?.cancel();
    _networkSub = NetworkConnectivity.instance.onConnectivityChanged.listen((
      restored,
    ) {
      if (restored && !completer.isCompleted) completer.complete();
    });
    // 双重保障：超时兜底 + 用户主动干预（切歌/暂停）也结束等待。
    final deadline = Timer(const Duration(minutes: 10), () {
      if (!completer.isCompleted) completer.complete();
    });
    try {
      await completer.future;
    } finally {
      deadline.cancel();
      await _networkSub?.cancel();
      _networkSub = null;
    }
    if (seq != _playSeq || !_awaitingNetwork) return;

    // 网络恢复：清掉等待态，重新播放当前歌并从断点续播。
    final resume = _networkResumePosition;
    _networkResumePosition = null;
    _awaitingNetwork = false;
    // 失效旧的地址解析/预取缓存，强制重新解析（播放地址常带时效签名）。
    _clearResolvedAudio();
    _invalidatePrefetch();
    // playAt 内部全程按 seq 保护；用一次性字段传递断点位置，避免改方法签名
    // 破坏测试里的子类 override，也避免 await 后 seq 已变导致的漏 seek。
    _pendingResumePosition = resume;
    await playAt(_index);
  }

  /// 用户主动干预时取消网络等待态，避免后台恢复把用户拉回旧歌。
  void _cancelNetworkWait() {
    if (!_awaitingNetwork) return;
    _awaitingNetwork = false;
    _networkResumePosition = null;
    _networkSub?.cancel();
    _networkSub = null;
  }

  /// 失败后短暂延时自动切到下一首（对标 TuneFreeNext 的 auto_skip_unplayable）。
  /// 延时给用户一个看到错误的瞬间，也避免与本轮错误流抢占状态。
  void _scheduleAutoSkip(int seq) {
    if (!_enableAutoSkip || !_settings.autoSkipUnplayable) return;
    if (seq != _playSeq) return;
    if (_queue.length <= 1) return; // 无处可跳，保留错误可见
    if (_autoSkipStreak >= _queue.length) return; // 已跳过一整轮，停止

    _autoSkipTimer?.cancel();
    _autoSkipStreak++;
    _autoSkipTimer = Timer(const Duration(milliseconds: 350), () {
      if (seq != _playSeq) return;
      final nextIndex = _peekNextIndex();
      if (nextIndex == null || nextIndex == _index) return;
      _error = null;
      _errorKind = PlaybackErrorKind.none;
      unawaited(next());
    });
  }

  bool _looksLikeMembership(String message) {
    final normalized = message.toLowerCase();
    return normalized.contains('vip') ||
        normalized.contains('会员') ||
        normalized.contains('订阅') ||
        normalized.contains('权限') ||
        normalized.contains('开通');
  }

  Future<void> pause() async {
    _cancelNetworkWait();
    if (_player.playing) {
      // just_audio echoes its capped zero before the platform acknowledges
      // pause. Hold the last tick briefly, without advancing a paused clock.
      if (playbackAdvancing && _player.duration == Duration.zero) {
        _pauseGuard?.cancel();
        _pauseGuard =
            Timer(const Duration(milliseconds: 250), _emitNativePosition);
      }
      await _player.pause();
      notifyListeners();
    }
  }

  Future<void> togglePlay() async {
    if (_current == null) return;
    if (_loading) {
      ++_playSeq;
      _positionSourceReady = false;
      _loading = false;
      _resetSeekSession();
      _clearResolvedAudio();
      notifyListeners();
      // just_audio interrupts a pending native load when stopped. Sequence
      // checks also discard a remote lookup that finishes after cancellation.
      await _player.stop();
      return;
    }
    if (_awaitingNetwork ||
        _error != null ||
        !_positionSourceReady ||
        _player.processingState == ProcessingState.completed ||
        _player.processingState == ProcessingState.idle ||
        _sleepCompletedPlaySeq == _playSeq) {
      await playAt(_index);
      return;
    }
    if (_player.playing) return pause();
    await PlaybackCoordinator.instance.activate(this);
    final seq = _playSeq;
    await _prepareForPlayback();
    if (seq != _playSeq) return;
    unawaited(_player.play().catchError((Object error, StackTrace stackTrace) {
      _setPlaybackError(seq, error);
    }));
    notifyListeners();
  }

  Future<void> _prepareForPlayback() async {
    try {
      await _beforePlayback?.call();
    } catch (_) {
      // A notification permission failure must never prevent audio playback.
    }
  }

  Future<void> retry() async {
    if (_index >= 0) await playAt(_index);
  }

  Future<void> stopAndClear({bool clearSavedPlayback = false}) async {
    ++_playSeq;
    _restoreLastPlaybackFuture = null;
    final previousSeek = _resetSeekSession();
    _clearResolvedAudio();
    _invalidatePrefetch();
    _positionSourceReady = false;
    _lastEmittedPosition = null;
    _resumeGuardUntil = null;
    _emitNativePosition(force: true);
    if (previousSeek != null) {
      try {
        await previousSeek;
      } catch (_) {}
    }
    await _player.stop();
    _queueGeneration++;
    loadMoreQueue = null;
    _queue = [];
    _queueSnapshot = null;
    _index = -1;
    _current = null;
    _loading = false;
    _liked = false;
    _error = null;
    _errorKind = PlaybackErrorKind.none;
    notifyListeners();
    if (clearSavedPlayback) {
      try {
        await _lastPlaybackStore.clear();
      } catch (_) {}
    }
  }

  void _clearResolvedAudio() {
    _audioIdentity = null;
    _audioLoadingMode = null;
    _effectiveQuality = null;
    _lyric = '';
    _lyricLoading = false;
    _restoredPosition = null;
    _restoredLyricsPending = false;
  }

  Future<void> next({bool smooth = false}) async {
    // AutoMix 平滑切歌：仅在自然播放结束时由调用方传 smooth=true。
    // 手动点“下一首”不引入淡出延迟，保持即时响应。
    const mixable = {'auto', 'standard', 'exhigh'};
    final doSmooth = smooth &&
        _enableAutoMix &&
        _settings.autoMix &&
        _queue.length > 1 &&
        mixable.contains(_effectiveQuality) &&
        mixable.contains(_settings
            .qualityForSource(_queue[(_index + 1) % _queue.length].source));
    if (!doSmooth) {
      await _nextCore();
      return;
    }
    final fadeSeq = ++_autoMixFadeSeq;
    _autoMixTargetVolume = _player.volume;
    await equalizer.setMixing(true);
    await _autoMixFadeTo(0.0, const Duration(milliseconds: 110), fadeSeq);
    try {
      await _nextCore();
    } finally {
      // 即使切歌失败也恢复音量，避免卡在静音。
      if (fadeSeq == _autoMixFadeSeq) {
        await _autoMixFadeTo(
            _autoMixTargetVolume, const Duration(milliseconds: 180), fadeSeq);
        await equalizer.setMixing(false);
      }
    }
  }

  /// 把播放器音量在 [duration] 内平滑过渡到 [target]。
  /// 使用 just_audio 的 setVolume（底层 ExoPlayer/AVPlayer 支持运行时调音量），
  /// fadeSeq 变化（新一轮切歌/用户干预）时立即中止旧的渐变。
  Future<void> _autoMixFadeTo(
      double target, Duration duration, int fadeSeq) async {
    final from = _player.volume;
    const steps = 4;
    for (var i = 1; i <= steps; i++) {
      if (fadeSeq != _autoMixFadeSeq) return;
      final value = from + (target - from) * (i / steps);
      try {
        await _player.setVolume(value.clamp(0.0, 1.0));
      } catch (_) {
        return;
      }
      if (i < steps) {
        await Future<void>.delayed(duration ~/ steps);
      }
    }
  }

  Future<void> _nextCore() async {
    if (_queue.isEmpty) return;
    final continuation = loadMoreQueue;
    if (continuation != null && _index == _queue.length - 1) {
      final generation = _queueGeneration;
      final playSequence = _playSeq;
      final hasMore = await continuation();
      if (generation != _queueGeneration || playSequence != _playSeq) return;
      if (!hasMore && _index == _queue.length - 1) {
        await pause();
        return;
      }
    }
    if (_shuffle && _queue.length > 1) {
      var nextIndex = _index;
      while (nextIndex == _index) {
        nextIndex = Random().nextInt(_queue.length);
      }
      await playAt(nextIndex);
      return;
    }
    await playAt((_index + 1) % _queue.length);
  }

  Future<void> previous() async {
    if (_queue.isEmpty) return;
    await playAt((_index - 1 + _queue.length) % _queue.length);
  }

  Future<void> toggleShuffle() =>
      setPlaybackMode(_shuffle ? PlaybackMode.listLoop : PlaybackMode.shuffle);

  Future<void> cycleLoopMode() => cyclePlaybackMode();

  Future<void> cyclePlaybackMode() => setPlaybackMode(switch (playbackMode) {
        PlaybackMode.listLoop => PlaybackMode.singleLoop,
        PlaybackMode.singleLoop => PlaybackMode.shuffle,
        PlaybackMode.shuffle ||
        PlaybackMode.sequential =>
          PlaybackMode.listLoop,
      });

  Future<void> setDesktopShuffle(bool enabled) =>
      _setPlaybackRules(shuffle: enabled, loop: _loopMode);

  Future<void> toggleDesktopShuffle() => setDesktopShuffle(!_shuffle);

  Future<void> setDesktopLoop(LoopMode mode) =>
      _setPlaybackRules(shuffle: _shuffle, loop: mode);

  Future<void> cycleDesktopLoop() => setDesktopLoop(switch (_loopMode) {
        LoopMode.off => LoopMode.all,
        LoopMode.all => LoopMode.one,
        LoopMode.one => LoopMode.off,
      });

  Future<void> setPlaybackMode(PlaybackMode mode) => _setPlaybackRules(
        shuffle: mode == PlaybackMode.shuffle,
        loop: switch (mode) {
          PlaybackMode.singleLoop => LoopMode.one,
          PlaybackMode.sequential => LoopMode.off,
          _ => LoopMode.all,
        },
      );

  Future<void> _setPlaybackRules(
      {required bool shuffle, required LoopMode loop}) async {
    _shuffle = shuffle;
    _loopMode = loop;
    _invalidatePrefetch();
    await _player.setLoopMode(
      _loopMode == LoopMode.one && _onSleepTrackEnd == null
          ? LoopMode.one
          : LoopMode.off,
    );
    notifyListeners();
  }

  Future<void> seek(Duration position) {
    if (_current == null) return Future.value();
    _pauseGuard?.cancel();
    final total = duration;
    final target = position < Duration.zero
        ? Duration.zero
        : total != null && position > total
            ? total
            : position;
    if (_restoredPosition != null) {
      _restoredPosition = target;
      final saved = _savePlayback(_current!, target);
      _emitPosition(target, force: true);
      return saved;
    }
    if (_loading ||
        !_positionSourceReady ||
        _player.processingState == ProcessingState.loading) {
      _deferredSeek = target;
      return Future.value();
    }
    return _enqueueSeek(target);
  }

  Future<void> _enqueueSeek(Duration target) {
    _pendingSeek = target;
    final completer = _seekCompleter ??= Completer<void>();
    _scheduleSeekFlush();
    return completer.future;
  }

  void _scheduleSeekFlush() {
    if (_seekTimer != null || _seekInFlight || _pendingSeek == null) return;
    _seekTimer = Timer(const Duration(milliseconds: 16), () {
      _seekTimer = null;
      unawaited(_flushSeek());
    });
  }

  Future<void> _flushSeek() async {
    if (_seekInFlight) return;
    final seq = _playSeq;
    final target = _pendingSeek;
    _pendingSeek = null;
    if (target == null) {
      _completeSeek();
      return;
    }
    try {
      await _seekNative(target, seq);
      if (seq != _playSeq) return;
      if (_pendingSeek != null) {
        _scheduleSeekFlush();
      } else {
        _completeSeek();
      }
    } catch (error, stackTrace) {
      if (seq != _playSeq) return;
      _pendingSeek = null;
      _seekCompleter?.completeError(error, stackTrace);
      _seekCompleter = null;
    }
  }

  Future<void> _seekNative(Duration target, int seq) async {
    if (seq != _playSeq || !_positionSourceReady) return;
    _seekInFlight = true;
    final operation = _player.seek(target);
    _activeSeek = operation;
    try {
      await operation;
      if (seq == _playSeq) {
        if (_sleepCompletedPlaySeq == seq &&
            target < (duration ?? Duration.zero)) {
          _sleepCompletedPlaySeq = null;
        }
        _emitNativePosition(force: true);
        _checkpointPlayback();
      }
    } finally {
      if (identical(_activeSeek, operation)) _activeSeek = null;
      _seekInFlight = false;
    }
  }

  void _completeSeek() {
    final completer = _seekCompleter;
    _seekCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete();
  }

  void _scheduleVolumeFlush() {
    if (_volumeTimer != null || _volumeInFlight || _pendingVolume == null) {
      return;
    }
    _volumeTimer = Timer(const Duration(milliseconds: 16), () {
      _volumeTimer = null;
      unawaited(_flushVolume());
    });
  }

  Future<void> _flushVolume() async {
    if (_volumeInFlight) return;
    final value = _pendingVolume;
    _pendingVolume = null;
    if (value == null) {
      _completeVolume();
      return;
    }
    _volumeInFlight = true;
    try {
      await _player.setVolume(value);
      notifyListeners();
      _volumeInFlight = false;
      if (_pendingVolume != null) {
        _scheduleVolumeFlush();
      } else {
        _completeVolume();
      }
    } catch (error, stackTrace) {
      _volumeInFlight = false;
      _pendingVolume = null;
      _volumeCompleter?.completeError(error, stackTrace);
      _volumeCompleter = null;
    }
  }

  void _completeVolume() {
    final completer = _volumeCompleter;
    _volumeCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete();
  }

  @override
  void dispose() {
    equalizer.dispose();
    _awaitingNetwork = false;
    _networkSub?.cancel();
    _networkSub = null;
    _clearResolvedAudio();
    WidgetsBinding.instance.removeObserver(this);
    PlaybackCoordinator.instance.unregister(this);
    _playbackSub?.cancel();
    _nativePositionSub?.cancel();
    _playingSub?.cancel();
    _durationSub?.cancel();
    _positionSampler?.cancel();
    _pauseGuard?.cancel();
    _seekTimer?.cancel();
    _volumeTimer?.cancel();
    _seekCompleter?.complete();
    _volumeCompleter?.complete();
    _autoSkipTimer?.cancel();
    _invalidatePrefetch();
    artworkColor.dispose();
    _positionController.close();
    _player.dispose();
    super.dispose();
  }
}

/// 预解析好的下一首播放信息。[resolvedAt] 用于过期判断——播放地址通常
/// 带时效签名，过旧的预取结果不能再用。
class _PrefetchedPlayback {
  const _PrefetchedPlayback(this.resolved, this.resolvedAt);

  final ResolvedPlaybackInfo resolved;
  final DateTime resolvedAt;
}
