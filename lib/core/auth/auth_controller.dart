import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/auth_api.dart';
import '../api/api_client.dart';
import '../config/app_config.dart';
import 'legacy_auth_session.dart';

/// 登录状态管理 + token 持久化（对应 macOS 版 AuthService + ViewModel）。
class AuthController extends ChangeNotifier {
  static const _tokenKey = 'auth_token';
  static const _refreshKey = 'auth_refresh_token';
  static const _usernameKey = 'auth_username';
  static const _emailKey = 'auth_email';
  static const _avatarUrlKey = 'auth_avatar_url';
  static const _expiresAtMsKey = 'auth_expires_at_ms';
  static const _userIdKey = 'auth_user_id';
  static const _expirySafetyWindowMs = 60000;

  AuthController({
    AuthApi? api,
    LegacyAuthSessionSource? legacySessionSource,
    DateTime Function()? now,
    this.onSessionCleared,
  })  : _api = api ?? AuthApi(),
        _legacySessionSource =
            legacySessionSource ?? const MethodChannelLegacyAuthSessionSource(),
        _now = now ?? DateTime.now {
    _api.client.onUnauthorized = _handleUnauthorized;
    _api.client.beforeAuthorizedRequest = _prepareRequest;
  }

  final AuthApi _api;
  final LegacyAuthSessionSource _legacySessionSource;
  final DateTime Function() _now;
  final Future<void> Function()? onSessionCleared;

  String? _token;
  String? _refresh;
  String? _username;
  String? _email;
  String? _avatarUrl;
  int? _expiresAtMs;
  String? _userId;
  bool _loading = false;
  bool _initialized = false;
  String? _error;
  Future<bool>? _refreshFuture;
  Future<void>? _loadFuture;
  int _epoch = 0;
  DateTime? _nextPreparation;

  void _replaceSession() {
    _epoch++;
    _refreshFuture = null;
    _nextPreparation = null;
    _api.client.replaceSession(_token);
  }

  @override
  void dispose() {
    _epoch++;
    if (_api.client.onUnauthorized == _handleUnauthorized) {
      _api.client.onUnauthorized = null;
      _api.client.beforeAuthorizedRequest = null;
    }
    super.dispose();
  }

  bool _restoring = false;
  int _sessionGeneration = 0;
  bool _sessionEstablished = false;

  String? get token => _token;
  String? get userId => _userId;
  String? get username => _username;
  String? get email => _email;
  String? get avatarUrl => _avatarUrl;
  bool get isLoggedIn => _token != null;
  bool get loading => _loading;
  bool get initialized => _initialized;
  String? get error => _error;

  /// Changes when a session is established or cleared, but not when its
  /// credentials rotate or its profile changes. This value is process-local.
  int get sessionGeneration => _sessionGeneration;

  Future<void> load() =>
      _loadFuture ??= _load().whenComplete(() => _loadFuture = null);

  Future<void> _load() async {
    final initial = _epoch;
    _loading = true;
    _restoring = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (initial != _epoch) return;
      _token = _normalizedString(prefs.getString(_tokenKey));
      _refresh = _normalizedString(prefs.getString(_refreshKey));
      _expiresAtMs =
          prefs.getInt(_expiresAtMsKey) ?? _jwtExpiresAtMs(_token ?? '');
      _userId = prefs.getString(_userIdKey);
      _username = prefs.getString(_usernameKey);
      _email = prefs.getString(_emailKey);
      final storedAvatarUrl = prefs.getString(_avatarUrlKey);
      _avatarUrl = _normalizeAvatarUrl(storedAvatarUrl);
      if (_avatarUrl != storedAvatarUrl) {
        await _writeOrRemove(prefs, _avatarUrlKey, _avatarUrl);
      }
      if (initial != _epoch) return;
      if (_token == null && _refresh == null) {
        await _migrateLegacySession(prefs);
      }
      if (initial != _epoch) return;
      _api.client.bearerToken = _token;
      final preflight =
          _hasRefreshToken && (_token == null || _accessTokenNearExpiry);
      if (preflight) await _refreshSession();
      if (initial == _epoch && _token != null) {
        await _restoreProfile(allowRefresh: !preflight);
      }
    } finally {
      _restoring = false;
      _loading = false;
      _initialized = true;
      _syncSessionGeneration();
      notifyListeners();
    }
  }

  Future<bool> login(String account, String password) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final normalizedAccount = account.trim();
      final d = await _api.login(normalizedAccount, password);
      final accessToken = _pickAny(
        d,
        const ['accessToken', 'access_token', 'token'],
      );
      if (accessToken == null) throw Exception('登录响应缺少 accessToken');
      _token = accessToken;
      _replaceSession();
      final session = _epoch;
      _refresh = _pickRefreshToken(d);
      _expiresAtMs = _resolveExpiresAtMs(d, accessToken);
      _applyProfile(d, clearMissing: true);
      if (normalizedAccount.contains('@')) {
        _email ??= normalizedAccount;
      } else {
        _username ??= normalizedAccount;
      }
      await _persist();
      if (session != _epoch) return false;
      if (_email == null || _avatarUrl == null) await _restoreProfile();
      if (session != _epoch || _token == null) return false;
      _syncSessionGeneration(newSession: true);
      return true;
    } catch (e) {
      _error = e.toString();
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<RegistrationCodeInfo> requestRegistrationCode(String email) {
    return _api.requestRegistrationCode(email);
  }

  Future<bool> register(
    String username,
    String email,
    String password,
    String verificationCode,
  ) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final d = await _api.register(
        username,
        email,
        password,
        verificationCode,
      );
      final accessToken = _pickAny(
        d,
        const ['accessToken', 'access_token', 'token'],
      );
      if (accessToken == null) throw Exception('注册响应缺少 accessToken');
      _token = accessToken;
      _replaceSession();
      final session = _epoch;
      _refresh = _pickRefreshToken(d);
      _expiresAtMs = _resolveExpiresAtMs(d, accessToken);
      _applyProfile(d, clearMissing: true);
      _username ??= username;
      _email ??= email;
      await _persist();
      if (session != _epoch) return false;
      if (_avatarUrl == null) await _restoreProfile();
      if (session != _epoch || _token == null) return false;
      _syncSessionGeneration(newSession: true);
      return true;
    } catch (e) {
      _error = e.toString();
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    final session = _epoch;
    final accessToken = _token;
    final refreshToken = _refresh;
    try {
      if (refreshToken != null && refreshToken.isNotEmpty) {
        await _api.logout(refreshToken, accessToken: accessToken);
      }
    } catch (_) {
    } finally {
      if (_epoch == session) await _clearSession();
    }
  }

  /// 密码重置后服务端会使所有令牌失效，此处只清理本地会话。
  Future<void> clearSessionAfterPasswordReset({String? email}) async {
    if (email != null &&
        _email != null &&
        email.trim().toLowerCase() != _email!.trim().toLowerCase()) {
      return;
    }
    await _clearSession();
  }

  Future<bool> updateProfile({
    required String username,
    required String email,
  }) async {
    final session = _epoch;
    final token = _token;
    if (token == null) {
      _error = '请先登录';
      notifyListeners();
      return false;
    }
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final data = await _api.updateProfile(username, email, token);
      if (session != _epoch) return false;
      _applyProfile(data);
      await _persist();
      return true;
    } catch (error) {
      _error = error is ApiException ? error.message : error.toString();
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<bool> uploadAvatar({
    required List<int> bytes,
    required String filename,
  }) async {
    final session = _epoch;
    final token = _token;
    if (token == null) {
      _error = '请先登录';
      notifyListeners();
      return false;
    }
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final data = await _api.uploadAvatar(bytes, filename, token);
      if (session != _epoch) return false;
      _applyProfile(data);
      await _persist();
      return true;
    } catch (error) {
      _error = error is ApiException ? error.message : error.toString();
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> _prepareRequest() async {
    if (_restoring || !_hasRefreshToken || !_accessTokenNearExpiry) return;
    if (_nextPreparation?.isAfter(_now()) ?? false) return;
    await _refreshSession();
  }

  Future<void> _handleUnauthorized() async {
    // Only the account endpoint can invalidate an access-only session.
    if (_restoring || _token == null || !_hasRefreshToken) return;
    await _refreshSession();
  }

  Future<void> _restoreProfile({bool allowRefresh = true}) async {
    final session = _epoch;
    final token = _token!;
    try {
      final me = await _api.getMe(token);
      if (session != _epoch) return;
      _applyProfile(me);
      _error = null;
      await _persist();
    } on ApiException catch (error) {
      if (session != _epoch) return;
      if (!error.unauthorized) {
        _error = error.message;
      } else if (!_hasRefreshToken) {
        await _clearSession(error: '登录已失效，请重新登录');
      } else if (allowRefresh && (token != _token || await _refreshSession())) {
        if (session == _epoch) await _restoreProfile(allowRefresh: false);
      } else if (session == _epoch) {
        _error = '登录凭据暂时无法验证，已保留本机登录状态';
      }
    } catch (_) {
      if (session == _epoch) _error = '账号信息暂时无法同步，已保留本机登录状态';
    }
  }

  Future<bool> _refreshSession() {
    final activeRefresh = _refreshFuture;
    if (activeRefresh != null) return activeRefresh;
    final refresh = _refresh;
    if (refresh == null || refresh.isEmpty) {
      return Future.value(false);
    }
    late final Future<bool> future;
    future = _performRefresh(refresh).whenComplete(() {
      if (identical(_refreshFuture, future)) _refreshFuture = null;
    });
    _refreshFuture = future;
    return future;
  }

  Future<bool> _performRefresh(String refresh) async {
    final session = _epoch;
    try {
      final started = _now();
      Map<String, dynamic> data;
      try {
        data = await _api.refreshToken(refresh);
      } on ApiException catch (error) {
        // The server may have committed rotation before the connection broke.
        // Recover once inside grace, never after a long background suspension.
        if (!error.transportFailure ||
            session != _epoch ||
            _now().difference(started).abs() >= const Duration(minutes: 1)) {
          rethrow;
        }
        data = await _api.refreshToken(refresh);
      }
      if (session != _epoch) return false;
      final nextToken = _pickAny(
        data,
        const ['accessToken', 'access_token', 'token'],
      );
      if (nextToken == null) return false;
      _token = nextToken;
      _refresh = _pickRefreshToken(data) ?? refresh;
      _expiresAtMs = _resolveExpiresAtMs(data, nextToken);
      _applyProfile(data);
      _error = null;
      _api.client.bearerToken = nextToken;
      await _persist();
      if (session != _epoch) return false;
      notifyListeners();
      return true;
    } on ApiException catch (error) {
      if (session != _epoch) return false;
      // A proxy 401 or an access-token error says nothing about the refresh token.
      final rejected = error.refreshRejected ||
          ApiException.rejectsRefresh(
              error.statusCode ?? (error.unauthorized ? 401 : null),
              error.message);
      if (rejected) await _clearSession(error: '登录已失效，请重新登录');
      return false;
    } catch (_) {
      return false;
    } finally {
      if (session == _epoch) {
        _nextPreparation = _now().add(const Duration(seconds: 15));
      }
    }
  }

  bool get _hasRefreshToken => _refresh != null && _refresh!.isNotEmpty;

  bool get _accessTokenNearExpiry {
    final expiresAtMs = _expiresAtMs;
    if (expiresAtMs == null || expiresAtMs <= 0) return false;
    return _now().millisecondsSinceEpoch >= expiresAtMs - _expirySafetyWindowMs;
  }

  void _syncSessionGeneration({bool newSession = false}) {
    final established = _token != null;
    if (_sessionEstablished == established && !(newSession && established)) {
      return;
    }
    _sessionEstablished = established;
    _sessionGeneration++;
  }

  Future<void> _clearSession({String? error}) async {
    _token = null;
    _refresh = null;
    _username = null;
    _email = null;
    _avatarUrl = null;
    _expiresAtMs = null;
    _userId = null;
    _error = error;
    _syncSessionGeneration();
    _replaceSession();
    await _persist();
    try {
      await onSessionCleared?.call();
    } catch (_) {}
    try {
      await _legacySessionSource.clear();
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    // Do not advance the saved access token/expiry if the replacement
    // refresh token failed to write. The preferences cache is optimistic.
    final session = _epoch;
    final refresh = _refresh;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final saved = refresh == null
            ? await prefs.remove(_refreshKey)
            : await prefs.setString(_refreshKey, refresh);
        if (saved) break;
        if (attempt == 1) throw StateError('登录凭据保存失败');
      } catch (_) {
        if (attempt == 1) rethrow;
      }
      if (session != _epoch || refresh != _refresh) return;
    }
    if (session != _epoch || refresh != _refresh) return;
    await _writeOrRemove(prefs, _tokenKey, _token);
    await _writeIntOrRemove(prefs, _expiresAtMsKey, _expiresAtMs);
    await _writeOrRemove(prefs, _usernameKey, _username);
    await _writeOrRemove(prefs, _emailKey, _email);
    await _writeOrRemove(prefs, _avatarUrlKey, _avatarUrl);
    await _writeOrRemove(prefs, _userIdKey, _userId);
  }

  Future<void> _migrateLegacySession(SharedPreferences prefs) async {
    final session = _epoch;
    LegacyAuthSession? legacySession;
    try {
      legacySession = await _legacySessionSource.read();
    } catch (_) {
      return;
    }
    if (session != _epoch || legacySession == null) return;

    final accessWritten =
        await prefs.setString(_tokenKey, legacySession.accessToken);
    final refreshWritten =
        await prefs.setString(_refreshKey, legacySession.refreshToken);
    final expiryWritten = legacySession.expiresAtMs == null
        ? await prefs.remove(_expiresAtMsKey)
        : await prefs.setInt(_expiresAtMsKey, legacySession.expiresAtMs!);
    final userIdWritten = legacySession.userId == null
        ? await prefs.remove(_userIdKey)
        : await prefs.setString(_userIdKey, legacySession.userId!);
    final verified = accessWritten &&
        refreshWritten &&
        expiryWritten &&
        userIdWritten &&
        prefs.getString(_tokenKey) == legacySession.accessToken &&
        prefs.getString(_refreshKey) == legacySession.refreshToken &&
        prefs.getInt(_expiresAtMsKey) == legacySession.expiresAtMs &&
        prefs.getString(_userIdKey) == legacySession.userId;

    if (session != _epoch) return;
    if (!verified) {
      await prefs.remove(_tokenKey);
      await prefs.remove(_refreshKey);
      await prefs.remove(_expiresAtMsKey);
      await prefs.remove(_userIdKey);
      return;
    }

    _token = legacySession.accessToken;
    _refresh = legacySession.refreshToken;
    _expiresAtMs = legacySession.expiresAtMs;
    _userId = legacySession.userId;
    try {
      await _legacySessionSource.clear();
    } catch (_) {}
  }

  Future<void> _writeOrRemove(
    SharedPreferences prefs,
    String key,
    String? value,
  ) async {
    if (value == null || value.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, value);
    }
  }

  Future<void> _writeIntOrRemove(
    SharedPreferences prefs,
    String key,
    int? value,
  ) async {
    if (value == null || value <= 0) {
      await prefs.remove(key);
    } else {
      await prefs.setInt(key, value);
    }
  }

  String? _pick(Map<String, dynamic> data, String first,
      [String b = '', String c = '']) {
    return _pickAny(
      data,
      [first, b, c].where((key) => key.isNotEmpty),
    );
  }

  String? _pickAny(Map<String, dynamic> data, Iterable<String> keys) {
    for (final key in keys) {
      final value = _normalizedString(data[key]);
      if (value != null) return value;
    }
    return null;
  }

  String? _pickRefreshToken(Map<String, dynamic> data) {
    return _pickAny(
      data,
      const [
        'refreshToken',
        'refresh_token',
        'refresh',
        'refresh_token_value',
      ],
    );
  }

  int? _resolveExpiresAtMs(
    Map<String, dynamic> data,
    String accessToken,
  ) {
    final absolute = _readPositiveInt(
      data,
      const ['expiresAtMs', 'expires_at_ms'],
    );
    if (absolute != null) return absolute;

    final seconds = _readPositiveInt(
      data,
      const ['expiresInSeconds', 'expires_in', 'expiresIn'],
    );
    if (seconds != null) {
      return _now().millisecondsSinceEpoch + seconds * 1000;
    }

    final minutes = _readPositiveInt(
      data,
      const ['expiresInMinutes', 'expires_in_minutes'],
    );
    if (minutes != null) {
      return _now().millisecondsSinceEpoch + minutes * 60000;
    }

    return _jwtExpiresAtMs(accessToken);
  }

  int? _readPositiveInt(
    Map<String, dynamic> data,
    Iterable<String> keys,
  ) {
    for (final key in keys) {
      final value = data[key];
      final parsed =
          value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');
      if (parsed != null && parsed > 0) return parsed;
    }
    return null;
  }

  int? _jwtExpiresAtMs(String accessToken) {
    try {
      final parts = accessToken.split('.');
      if (parts.length < 2) return null;
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      if (payload is! Map) return null;
      final value = payload['exp'];
      final seconds =
          value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');
      return seconds != null && seconds > 0 ? seconds * 1000 : null;
    } catch (_) {
      return null;
    }
  }

  String? _normalizedString(Object? value) {
    final normalized = value?.toString().trim();
    return normalized == null || normalized.isEmpty ? null : normalized;
  }

  void _applyProfile(
    Map<String, dynamic> data, {
    bool clearMissing = false,
  }) {
    final nested = data['user'];
    final profile =
        nested is Map ? {...data, ...Map<String, dynamic>.from(nested)} : data;
    _userId = _pick(profile, 'userId', 'user_id', 'id') ??
        (clearMissing ? null : _userId);
    _username = _pick(profile, 'username', 'userName', 'name') ??
        (clearMissing ? null : _username);
    _email = _pick(profile, 'email') ?? (clearMissing ? null : _email);
    if (_containsAny(profile, const ['avatarUrl', 'avatar_url', 'avatar'])) {
      _avatarUrl = _normalizeAvatarUrl(
        _pick(profile, 'avatarUrl', 'avatar_url', 'avatar'),
      );
    } else if (clearMissing) {
      _avatarUrl = null;
    }
  }

  bool _containsAny(Map<String, dynamic> data, List<String> keys) {
    return keys.any(data.containsKey);
  }

  String? _normalizeAvatarUrl(String? value) {
    final raw = value?.trim();
    if (raw == null || raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri != null && uri.hasScheme) {
      final apiHost = Uri.parse(AppConfig.apiBaseUrl).host;
      if (uri.host == apiHost && uri.path.startsWith('/api/v1/user/avatar/')) {
        return Uri.parse(AppConfig.userContentBaseUrl)
            .resolveUri(Uri(path: uri.path, query: uri.query))
            .toString();
      }
      return raw;
    }
    return Uri.parse(AppConfig.userContentBaseUrl).resolve(raw).toString();
  }
}
