import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../config/audio_quality_policy.dart';
import '../theme/app_theme.dart';
import 'lyric_appearance.dart';
import 'player_appearance.dart';

/// DuckMusic的统一设置模型。
///
/// 所有会影响播放、外观、缓存和桌面行为的选项都在这里持久化，页面不再
/// 保存只在当前生命周期有效的临时状态。
class SettingsController extends ChangeNotifier {
  static const _sourceKey = 'music_source';
  static const _searchSourceKey = 'search_music_source';
  static const _themeKey = 'theme';
  static const _themeModeKey = 'theme_mode';
  static const _accentKey = 'accent_color';
  static const _qualityKey = 'quality';
  static const _glassQualityKey = 'glass_quality';
  static const _reduceMotionKey = 'reduce_motion';
  static const _lyricFontSizeKey = 'lyric_font_size';
  static const _lyricFontStyleKey = 'lyric_font_style';
  static const _automaticAudioCacheKey = 'automatic_audio_cache';
  static const _audioCacheLimitKey = 'audio_cache_limit';
  static const _audioCacheValidityKey = 'audio_cache_validity';
  static const _downloadQualityKey = 'download_quality';
  static const _statusBarLyricsKey = 'status_bar_lyrics';
  static const _globalShortcutsKey = 'global_shortcuts_enabled';
  static const _shortcutBindingsKey = 'desktop_shortcut_bindings';
  static const _carModeKey = 'car_mode_enabled';
  static const _originIslandKey = 'origin_island_enabled';
  static const _alertSliderPauseKey = 'alert_slider_pause_enabled';
  static const _autoSkipUnplayableKey = 'auto_skip_unplayable';
  static const _autoSourceFallbackKey = 'auto_source_fallback';
  static const _autoMixKey = 'auto_mix_enabled';
  static const _crossfadeArtworkKey = 'crossfade_artwork';
  static const _skinFrameRateKey = 'player_skin_frame_rate';

  String _source = 'netease';
  String _searchSource = 'netease';
  String _themeModeId = 'system';
  String _accentId = 'rhythmRed';
  final Map<String, String> _qualityBySource = {};
  String _glassQuality = 'auto';
  bool _reduceMotion = false;
  int _lyricFontSize = defaultLyricFontSize;
  LyricFontStyle _lyricFontStyle = LyricFontStyle.bold;
  bool _automaticAudioCache = true;
  int _audioCacheLimitBytes = 0;
  int _audioCacheValidityDays = 30;
  String _downloadQuality = 'follow';
  bool _statusBarLyrics = false;
  bool _globalShortcutsEnabled = true;
  Map<String, String> _shortcutBindings = const {};
  bool _loaded = false;
  bool _carModeEnabled = false;
  bool _originIslandEnabled = true;
  bool _alertSliderPauseEnabled = false;
  bool _autoSkipUnplayable = true;
  // 解析/播放失败时跨音源打分匹配同一首歌再试（对标 TuneFreeNext 自动换源）。
  bool _autoSourceFallback = true;
  // 无缝混音：切歌前提前激活下一首，消除静音断层（对标 TuneFreeNext AutoMix）。
  bool _autoMix = false;
  // 封面预取 + 主色过渡：预热下一首封面并用主色做切歌渐变。
  bool _crossfadeArtwork = true;
  SkinFrameRate _skinFrameRate = SkinFrameRate.balanced;
  PlayerSkin _playerSkin = PlayerSkin.classic;
  bool _fluidBackground = true;
  bool _animatedArtwork = true;
  bool _liquidNavigation = true;

  static const playbackSpeeds = <double>[0.5, 0.75, 1, 1.25, 1.5, 2];
  double _playbackSpeed = 1;
  double get playbackSpeed => _playbackSpeed;
  Future<void> rememberPlaybackSpeed(double value) async {
    if (!playbackSpeeds.contains(value)) throw ArgumentError.value(value);
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setDouble('playback_speed', value)) {
      throw StateError('播放速度未保存');
    }
    _playbackSpeed = value;
    notifyListeners();
  }

  PlayerSkin get playerSkin => _playerSkin;
  bool get fluidBackground => _fluidBackground;
  bool get animatedArtwork => _animatedArtwork;
  bool get liquidNavigation => _liquidNavigation;

  String get source => _source;

  /// Search remembers its own provider without changing browsing content.
  String get searchSource => _searchSource;
  String get themeModeId => _themeModeId;
  ThemeMode get themeMode => switch (_themeModeId) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
  String get accentId => _accentId;
  AppTheme get lightTheme => AppTheme.forAccent(_accentId, dark: false);
  AppTheme get darkTheme => AppTheme.forAccent(_accentId, dark: true);

  /// 兼容旧调用方；需要精确当前明暗时应使用 [lightTheme]/[darkTheme]。
  AppTheme get theme => _themeModeId == 'light' ? lightTheme : darkTheme;
  String get quality => qualityForSource(_source);
  String get glassQuality => _glassQuality;
  bool get reduceMotion => _reduceMotion;
  int get lyricFontSize => _lyricFontSize;
  LyricFontStyle get lyricFontStyle => _lyricFontStyle;
  bool get automaticAudioCache => _automaticAudioCache;
  int get audioCacheLimitBytes => _audioCacheLimitBytes;
  int get audioCacheValidityDays => _audioCacheValidityDays;
  String get downloadQuality => _downloadQuality;
  bool get statusBarLyrics => _statusBarLyrics;
  bool get globalShortcutsEnabled => _globalShortcutsEnabled;
  Map<String, String> get shortcutBindings =>
      Map.unmodifiable(_shortcutBindings);
  bool get loaded => _loaded;
  bool get carModeEnabled => _carModeEnabled;
  bool get originIslandEnabled => _originIslandEnabled;
  bool get alertSliderPauseEnabled => _alertSliderPauseEnabled;

  /// 播放/解析失败时自动跳过不可播的曲目（对标 TuneFreeNext 的无感换源）。
  bool get autoSkipUnplayable => _autoSkipUnplayable;

  /// 解析失败时跨音源打分匹配同一首歌重试。
  bool get autoSourceFallback => _autoSourceFallback;

  /// 无缝混音：切歌前提前激活下一首，消除静音断层。
  bool get autoMix => _autoMix;

  /// 封面预取 + 主色过渡。
  bool get crossfadeArtwork => _crossfadeArtwork;
  SkinFrameRate get skinFrameRate => _skinFrameRate;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedSpeed = prefs.get('playback_speed');
      _playbackSpeed = savedSpeed is num && playbackSpeeds.contains(savedSpeed)
          ? savedSpeed.toDouble()
          : 1;
      final savedSource = prefs.getString(_sourceKey);
      _source = AppConfig.browsingMusicSources.containsKey(savedSource)
          ? savedSource!
          : 'netease';
      final savedSearchSource = prefs.getString(_searchSourceKey);
      _searchSource = AppConfig.musicSources.containsKey(savedSearchSource)
          ? savedSearchSource!
          : _source;
      if (savedSearchSource != _searchSource) {
        // Seed existing installations once; later browsing changes stay local.
        await prefs.setString(_searchSourceKey, _searchSource);
      }
      final legacyQuality = prefs.getString(_qualityKey);
      for (final source in AppConfig.musicSources.keys) {
        _qualityBySource[source] = normalizeQualityForSource(
          source,
          prefs.getString(_qualityKeyForSource(source)) ??
              legacyQuality ??
              defaultQualityForSource(source),
        );
      }
      _themeModeId = prefs.getString(_themeModeKey) ?? 'system';
      _accentId = prefs.getString(_accentKey) ?? 'rhythmRed';
      _glassQuality = prefs.getString(_glassQualityKey) ?? 'auto';
      _reduceMotion = prefs.getBool(_reduceMotionKey) ?? false;
      _carModeEnabled = prefs.getBool(_carModeKey) ?? false;
      _originIslandEnabled = prefs.getBool(_originIslandKey) ?? true;
      _alertSliderPauseEnabled = prefs.getBool(_alertSliderPauseKey) ?? false;
      _autoSkipUnplayable = prefs.getBool(_autoSkipUnplayableKey) ?? true;
      _autoSourceFallback = prefs.getBool(_autoSourceFallbackKey) ?? true;
      _autoMix = prefs.getBool(_autoMixKey) ?? false;
      _crossfadeArtwork = prefs.getBool(_crossfadeArtworkKey) ?? true;
      _playerSkin = PlayerSkin.fromStored(prefs.getString('player_skin'));
      _skinFrameRate =
          SkinFrameRate.fromStored(prefs.getString(_skinFrameRateKey));
      _fluidBackground = prefs.getBool('fluid_background') ?? true;
      _animatedArtwork = prefs.getBool('animated_artwork') ?? true;
      _liquidNavigation = prefs.getBool('liquid_navigation') ?? true;
      _lyricFontSize = normalizeLyricFontSize(prefs.get(_lyricFontSizeKey));
      _lyricFontStyle =
          LyricFontStyle.fromStored(prefs.get(_lyricFontStyleKey));
      _automaticAudioCache = prefs.getBool(_automaticAudioCacheKey) ?? true;
      _audioCacheLimitBytes = prefs.getInt(_audioCacheLimitKey) ?? 0;
      _audioCacheValidityDays = prefs.getInt(_audioCacheValidityKey) ?? 30;
      _downloadQuality = prefs.getString(_downloadQualityKey) ?? 'follow';
      _statusBarLyrics = prefs.getBool(_statusBarLyricsKey) ?? false;
      _globalShortcutsEnabled = prefs.getBool(_globalShortcutsKey) ?? true;
      _shortcutBindings = _decodeBindings(
        prefs.getString(_shortcutBindingsKey),
      );
      _migrateLegacyTheme(prefs.getString(_themeKey));
    } catch (_) {
      // 使用默认值启动，避免损坏的偏好设置阻塞应用。
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  Future<void> setSource(String value) => _setString(
      _sourceKey,
      AppConfig.browsingMusicSources.containsKey(value) ? value : _source,
      () => _source,
      (v) => _source = v);

  Future<void> setCarModeEnabled(bool value) => _setBool(
      _carModeKey, value, () => _carModeEnabled, (v) => _carModeEnabled = v);

  Future<void> setOriginIslandEnabled(bool value) => _setBool(_originIslandKey,
      value, () => _originIslandEnabled, (v) => _originIslandEnabled = v);

  Future<void> setAlertSliderPauseEnabled(bool value) => _setBool(
      _alertSliderPauseKey,
      value,
      () => _alertSliderPauseEnabled,
      (v) => _alertSliderPauseEnabled = v);

  Future<void> setAutoSkipUnplayable(bool value) => _setBool(
      _autoSkipUnplayableKey,
      value,
      () => _autoSkipUnplayable,
      (v) => _autoSkipUnplayable = v);

  Future<void> setAutoSourceFallback(bool value) => _setBool(
      _autoSourceFallbackKey,
      value,
      () => _autoSourceFallback,
      (v) => _autoSourceFallback = v);

  Future<void> setAutoMix(bool value) =>
      _setBool(_autoMixKey, value, () => _autoMix, (v) => _autoMix = v);

  Future<void> setCrossfadeArtwork(bool value) => _setBool(_crossfadeArtworkKey,
      value, () => _crossfadeArtwork, (v) => _crossfadeArtwork = v);

  Future<void> setPlayerSkin(PlayerSkin value) async {
    if (_playerSkin == value) return;
    _playerSkin = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('player_skin', value.name);
  }

  Future<void> setSkinFrameRate(SkinFrameRate value) async {
    if (_skinFrameRate == value) return;
    _skinFrameRate = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_skinFrameRateKey, value.name);
  }

  Future<void> setFluidBackground(bool value) => _setBool('fluid_background',
      value, () => _fluidBackground, (v) => _fluidBackground = v);
  Future<void> setAnimatedArtwork(bool value) => _setBool('animated_artwork',
      value, () => _animatedArtwork, (v) => _animatedArtwork = v);
  Future<void> setLiquidNavigation(bool value) => _setBool('liquid_navigation',
      value, () => _liquidNavigation, (v) => _liquidNavigation = v);

  Future<void> setSearchSource(String value) => _setString(
        _searchSourceKey,
        value,
        () => _searchSource,
        (v) => _searchSource = v,
      );

  /// 兼容旧主题 id，同时保留现有调用方。
  Future<void> setTheme(String id) async {
    if (id == 'light' || id == 'dark') {
      await setThemeMode(id);
      return;
    }
    const legacyAccents = {
      'sunset': 'sunsetOrange',
      'ocean': 'skyBlue',
      'graphite': 'forestGreen',
    };
    await setAccentColor(legacyAccents[id] ?? id);
  }

  Future<void> setThemeMode(String value) => _setString(
        _themeModeKey,
        value,
        () => _themeModeId,
        (v) => _themeModeId = v,
      );

  Future<void> setAccentColor(String value) => _setString(
        _accentKey,
        value,
        () => _accentId,
        (v) => _accentId = v,
      );

  String qualityForSource(String source) {
    final normalizedSource = source.trim().toLowerCase();
    return _qualityBySource[normalizedSource] ??
        defaultQualityForSource(normalizedSource);
  }

  Future<void> setQuality(String value) => setQualityForSource(_source, value);

  Future<void> setQualityForSource(String source, String value) async {
    final normalizedSource = source.trim().toLowerCase();
    final normalizedQuality = normalizeQualityForSource(
      normalizedSource,
      value,
    );
    if (qualityForSource(normalizedSource) == normalizedQuality &&
        _qualityBySource.containsKey(normalizedSource)) {
      return;
    }
    _qualityBySource[normalizedSource] = normalizedQuality;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _qualityKeyForSource(normalizedSource),
      normalizedQuality,
    );
    if (normalizedSource == _source) {
      await prefs.setString(_qualityKey, normalizedQuality);
    }
  }

  Future<void> setGlassQuality(String value) => _setString(
        _glassQualityKey,
        value,
        () => _glassQuality,
        (v) => _glassQuality = v,
      );

  Future<void> setReduceMotion(bool value) => _setBool(
        _reduceMotionKey,
        value,
        () => _reduceMotion,
        (v) => _reduceMotion = v,
      );

  Future<void> setAutomaticAudioCache(bool value) => _setBool(
        _automaticAudioCacheKey,
        value,
        () => _automaticAudioCache,
        (v) => _automaticAudioCache = v,
      );

  Future<void> setLyricFontSize(int value) => _setInt(
        _lyricFontSizeKey,
        normalizeLyricFontSize(value),
        () => _lyricFontSize,
        (v) => _lyricFontSize = v,
      );

  Future<void> setLyricFontStyle(LyricFontStyle value) async {
    if (_lyricFontStyle == value) return;
    _lyricFontStyle = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lyricFontStyleKey, value.name);
  }

  Future<void> resetLyricAppearance() async {
    _lyricFontSize = defaultLyricFontSize;
    _lyricFontStyle = LyricFontStyle.bold;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setInt(_lyricFontSizeKey, defaultLyricFontSize),
      prefs.setString(_lyricFontStyleKey, LyricFontStyle.bold.name),
    ]);
  }

  Future<void> setAudioCacheLimitBytes(int value) => _setInt(
        _audioCacheLimitKey,
        value,
        () => _audioCacheLimitBytes,
        (v) => _audioCacheLimitBytes = v,
      );

  Future<void> setAudioCacheValidityDays(int value) => _setInt(
        _audioCacheValidityKey,
        value,
        () => _audioCacheValidityDays,
        (v) => _audioCacheValidityDays = v,
      );

  Future<void> setDownloadQuality(String value) => _setString(
        _downloadQualityKey,
        value,
        () => _downloadQuality,
        (v) => _downloadQuality = v,
      );

  Future<void> setStatusBarLyrics(bool value) => _setBool(
        _statusBarLyricsKey,
        value,
        () => _statusBarLyrics,
        (v) => _statusBarLyrics = v,
      );

  Future<void> setGlobalShortcutsEnabled(bool value) => _setBool(
        _globalShortcutsKey,
        value,
        () => _globalShortcutsEnabled,
        (v) => _globalShortcutsEnabled = v,
      );

  Future<void> setShortcutBinding(String action, String? json) async {
    final next = Map<String, String>.from(_shortcutBindings);
    if (json == null) {
      next.remove(action);
    } else {
      next[action] = json;
    }
    _shortcutBindings = next;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_shortcutBindingsKey, jsonEncode(next));
  }

  Future<void> _setString(
    String key,
    String value,
    String Function() read,
    void Function(String) write,
  ) async {
    if (read() == value) return;
    write(value);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
  }

  Future<void> _setBool(
    String key,
    bool value,
    bool Function() read,
    void Function(bool) write,
  ) async {
    if (read() == value) return;
    write(value);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }

  Future<void> _setInt(
    String key,
    int value,
    int Function() read,
    void Function(int) write,
  ) async {
    if (read() == value) return;
    write(value);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(key, value);
  }

  void _migrateLegacyTheme(String? legacy) {
    if (legacy == null) return;
    if (legacy == 'light') _themeModeId = 'light';
    if (legacy == 'dark') _themeModeId = 'dark';
    if (legacy == 'sunset') _accentId = 'sunsetOrange';
    if (legacy == 'ocean') _accentId = 'skyBlue';
    if (legacy == 'graphite') _accentId = 'forestGreen';
  }

  Map<String, String> _decodeBindings(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      return decoded.map(
        (key, value) => MapEntry(key.toString(), value.toString()),
      );
    } catch (_) {
      return const {};
    }
  }

  static String _qualityKeyForSource(String source) => 'quality_$source';
}
