// Explicit opt-in, real-device benchmark. Not imported by the normal app.
// flutter build apk --debug -t tool/benchmark_music_load.dart --dart-define=MUSIC_BENCHMARK=true
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:provider/provider.dart';
import 'package:duck_music/core/api/api_client.dart';
import 'package:duck_music/core/api/music_api.dart';
import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/models/playlist.dart';
import 'package:duck_music/core/models/song.dart';
import 'package:duck_music/core/player/last_playback_store.dart';
import 'package:duck_music/core/player/player_controller.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/playlists/playlist_detail_view.dart';

void main() {
  if (!const bool.fromEnvironment('MUSIC_BENCHMARK')) {
    throw StateError('This target requires MUSIC_BENCHMARK=true');
  }
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const _BenchmarkApp());
}

void emit(Map<String, Object?> value) =>
    debugPrint('MUSIC_BENCH ${jsonEncode(value)}');
double ms(Stopwatch watch) => watch.elapsedMicroseconds / 1000;

class _Transport extends http.BaseClient {
  _Transport({this.backendOnly = false});
  final bool backendOnly;
  final http.Client inner = http.Client();
  final List<String> hosts = [];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final backend = request.url.host == 'api.751152.xyz';
    if (backendOnly && !backend) {
      throw http.ClientException('Benchmark backend-only policy');
    }
    if (!backend &&
        (request.headers.containsKey('Authorization') ||
            request.headers.containsKey('Cookie'))) {
      throw StateError('Public request inherited credentials');
    }
    hosts.add(request.url.host);
    return inner.send(request);
  }

  @override
  void close() {
    inner.close();
    super.close();
  }
}

class _Settings extends SettingsController {
  @override
  bool get automaticAudioCache => false;
}

class _MemoryPlayback implements LastPlaybackStore {
  @override
  Future<Song?> load() async => null;
  @override
  Future<void> save(Song song) async {}
  @override
  Future<void> clear() async {}
}

class _BenchmarkApp extends StatefulWidget {
  const _BenchmarkApp();
  @override
  State<_BenchmarkApp> createState() => _BenchmarkAppState();
}

class _BenchmarkAppState extends State<_BenchmarkApp> {
  final navigator = GlobalKey<NavigatorState>();
  final settings = _Settings();
  final auth = AuthController();
  late final player = PlayerController(
      settings: settings,
      enablePrefetch: false,
      enableAutoSkip: false,
      enableSourceFallback: false,
      enableAutoMix: false,
      localAudioFor: (_) async => null,
      maintainAudioCache: (_) async {},
      lastPlaybackStore: _MemoryPlayback());
  String status = '准备测速';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(run()));
  }

  @override
  void dispose() {
    player.dispose();
    settings.dispose();
    auth.dispose();
    super.dispose();
  }

  static const useSession = bool.fromEnvironment('MUSIC_BENCHMARK_USE_SESSION');
  MusicApi apiFor(_Transport transport) => MusicApi(
      client: ApiClient.forTesting(transport)
        ..bearerToken = useSession ? auth.token : null);

  Future<void> run() async {
    if (useSession) {
      try {
        await auth.load();
      } catch (_) {/* Report the actual session state. */}
    }
    emit({
      'event': 'start',
      'build': 'debug',
      'rounds': 3,
      'authenticated': useSession && auth.isLoggedIn,
      'screen': 'PlaylistDetailView',
      'frame': 'data completion plus next frame; no cover or transition wait'
    });
    for (final source in ['qq', 'kuwo']) {
      final id = source == 'qq' ? 7729596131 : 3701313176;
      for (var round = 1; round <= 3; round++) {
        final baseline = _Transport(backendOnly: true);
        await sample(source, id, 'backend', round, baseline, apiFor(baseline));
        baseline.close();
        final direct = _Transport();
        final api = apiFor(direct);
        await sample(source, id, 'cold', round, direct, api);
        await sample(source, id, 'warm', round, direct, api);
        direct.close();
      }
    }
    // Native playback is a separate measurement, not credited to catalog speed.
    for (final source in ['qq', 'kuwo']) {
      await playback(source, source == 'qq' ? 7729596131 : 3701313176);
    }
    if (mounted) setState(() => status = '测速完成，请查看 MUSIC_BENCH 日志');
    emit({'event': 'done'});
  }

  Future<void> sample(String source, int id, String mode, int round,
      _Transport transport, MusicApi api) async {
    if (mounted) setState(() => status = '$source $mode 第 $round 轮');
    var start = transport.hosts.length;
    final listWatch = Stopwatch()..start();
    try {
      final lists = await api.getTopPlaylists(source: source, limit: 20);
      emit({
        'event': 'list',
        'source': source,
        'mode': mode,
        'round': round,
        'ms': ms(listWatch),
        'count': lists.length,
        'hosts': transport.hosts.sublist(start),
        'ok': true
      });
    } catch (_) {
      emit({
        'event': 'list',
        'source': source,
        'mode': mode,
        'round': round,
        'ms': ms(listWatch),
        'hosts': transport.hosts.sublist(start),
        'ok': false
      });
    }
    start = transport.hosts.length;
    final watch = Stopwatch()..start();
    final ready = Completer<List<Song>>();
    Future<List<Song>>? pending;
    double? dataMs;
    final popped = navigator.currentState!.push<void>(PageRouteBuilder(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, __, ___) => PlaylistDetailView(
        playlist:
            Playlist(id: id, name: '$source · $mode · $round', source: source),
        musicApi: api,
        loader: () => pending ??= () async {
          try {
            final songs = await api.getPlaylistDetail(id, source: source);
            dataMs = ms(watch);
            ready.complete(songs);
            return songs;
          } catch (e, st) {
            ready.completeError(e, st);
            rethrow;
          }
        }(),
      ),
    ));
    try {
      final songs = await ready.future;
      await Future<void>.delayed(Duration.zero);
      await WidgetsBinding.instance.endOfFrame;
      emit({
        'event': 'detail',
        'source': source,
        'mode': mode,
        'round': round,
        'dataMs': dataMs,
        'frameMs': ms(watch),
        'count': songs.length,
        'hosts': transport.hosts.sublist(start),
        'ok': songs.isNotEmpty
      });
      await Future<void>.delayed(const Duration(milliseconds: 400));
    } catch (_) {
      emit({
        'event': 'detail',
        'source': source,
        'mode': mode,
        'round': round,
        'dataMs': ms(watch),
        'hosts': transport.hosts.sublist(start),
        'ok': false
      });
    } finally {
      navigator.currentState!.pop();
      await popped;
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  Future<void> playback(String source, int id) async {
    final transport = _Transport();
    final api = apiFor(transport);
    final audio = AudioPlayer();
    final controller = PlayerController(
        settings: settings,
        audioPlayer: audio,
        musicApi: api,
        enablePrefetch: false,
        enableAutoSkip: false,
        enableSourceFallback: false,
        enableAutoMix: false,
        localAudioFor: (_) async => null,
        maintainAudioCache: (_) async {},
        lastPlaybackStore: _MemoryPlayback());
    final watch = Stopwatch();
    StreamSubscription<Duration>? subscription;
    final progressed = Completer<void>();
    try {
      final songs = await api.getPlaylistDetail(id, source: source);
      if (songs.isEmpty) throw StateError('Empty catalog');
      await audio.setVolume(.15);
      subscription = controller.positionStream.listen((position) {
        if (position > const Duration(milliseconds: 100) &&
            !progressed.isCompleted) {
          progressed.complete();
        }
      });
      watch.start();
      await controller
          .playQueue([songs.first]).timeout(const Duration(seconds: 40));
      if (controller.error != null) {
        emit({
          'event': 'playback',
          'source': source,
          'ok': false,
          'ms': ms(watch),
          'errorKind': controller.errorKind.name
        });
      } else {
        await progressed.future.timeout(const Duration(seconds: 15));
        emit({
          'event': 'playback',
          'source': source,
          'ok': true,
          'ms': ms(watch),
          'criterion':
              'native audio position > 100ms; not microphone measurement'
        });
      }
    } catch (_) {
      emit({
        'event': 'playback',
        'source': source,
        'ok': false,
        'ms': ms(watch),
        'errorKind': 'exception_or_timeout'
      });
    } finally {
      await subscription?.cancel();
      await controller.pause();
      controller.dispose();
      transport.close();
    }
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
          providers: [
            ChangeNotifierProvider<PlayerController>.value(value: player),
            ChangeNotifierProvider<SettingsController>.value(value: settings),
            ChangeNotifierProvider<AuthController>.value(value: auth),
          ],
          child: MaterialApp(
              navigatorKey: navigator,
              theme: AppTheme.byId('light').data,
              home: Scaffold(body: Center(child: Text(status)))));
}
