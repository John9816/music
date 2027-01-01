import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../config/app_config.dart';

class ApiException implements Exception {
  ApiException(
    this.message, {
    this.unauthorized = false,
    this.refreshRejected = false,
    this.transportFailure = false,
    this.statusCode,
  });

  final String message;
  final bool unauthorized;
  final bool refreshRejected;
  final bool transportFailure;

  static bool rejectsRefresh(int? status, String? message, [Object? code]) {
    if (status != 200 && status != 400 && status != 401 && status != 403) {
      return false;
    }
    return const {
          'INVALID_REFRESH_TOKEN',
          'REFRESH_TOKEN_EXPIRED',
          'REFRESH_TOKEN_REVOKED',
        }.contains(code?.toString().toUpperCase()) ||
        RegExp(r'^(invalid refresh token|refresh token (is )?(forbidden|expired|revoked|invalid)|刷新(令牌|凭据)(已)?(过期|失效|无效|被拒绝)|刷新被拒绝)[.!。！]?$',
                caseSensitive: false)
            .hasMatch(message?.trim() ?? '');
  }

  final int? statusCode;

  @override
  String toString() => message;
}

/// 统一 HTTP 客户端，对应 macOS 版 RetrofitClient：
/// 带浏览器 UA/Referer，解析 {code, message, data} 响应外壳。
/// 所有请求带超时 + 中文错误提示，避免网络异常时界面无限转圈。
class ApiClient {
  ApiClient._()
      : _client = http.Client(),
        _now = DateTime.now;

  ApiClient.forTesting(this._client, {DateTime Function()? now})
      : _now = now ?? DateTime.now;

  static final ApiClient instance = ApiClient._();

  static const Duration timeout = Duration(seconds: 10);

  final http.Client _client;
  final DateTime Function() _now;
  static const _catalogTtl = Duration(minutes: 2);
  static const _catalogCapacity = 64;
  final Map<Uri, ({DateTime expires, Map<String, dynamic> data})>
      _catalogCache = {};
  final Map<Uri, Future<Map<String, dynamic>>> _catalogPending = {};
  final Map<String, DateTime> _catalogCooldowns = {};
  String? bearerToken;
  Future<void> Function()? onUnauthorized;
  Future<void> Function()? beforeAuthorizedRequest;
  int _session = 0;

  // Rotation keeps outstanding requests in the same session.
  void replaceSession(String? token) {
    _session++;
    bearerToken = token;
  }

  Map<String, String> get _headers => {
        'User-Agent':
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36',
        'Referer': 'https://y.qq.com',
        'Accept-Language': 'zh-CN',
        'Content-Type': 'application/json',
      };

  Map<String, String> _requestHeaders(Map<String, String>? headers,
      {bool useSession = true}) {
    final merged = {..._headers, ...?headers};
    final token = bearerToken;
    if (useSession && token != null && token.isNotEmpty) {
      merged['Authorization'] = 'Bearer $token';
    }
    return merged;
  }

  /// First-party public catalogs must never inherit application credentials
  /// or trigger session renewal on an upstream 401.
  Future<Map<String, dynamic>> getPublicCatalog(Uri uri) async {
    _validateCatalogUri(uri);
    final now = _now();
    final cached = _catalogCache.remove(uri);
    if (cached != null && now.isBefore(cached.expires)) {
      _catalogCache[uri] = cached;
      return cached.data;
    }
    final pending = _catalogPending[uri];
    if (pending != null) return pending;
    final endpoint = '${uri.host}${uri.path}';
    final cooldown = _catalogCooldowns[endpoint];
    if (cooldown != null && now.isBefore(cooldown)) {
      throw ApiException('官方曲库暂时不可用，请稍后重试');
    }
    final future = _loadCatalog(uri, endpoint);
    _catalogPending[uri] = future;
    return future;
  }

  Future<Map<String, dynamic>> _loadCatalog(Uri uri, String endpoint) async {
    try {
      final data = await _fetchCatalog(uri);
      // A private/deleted QQ playlist is a content error, not an endpoint
      // outage. Do not cache it or suppress unrelated public playlists.
      if (uri.host == 'c.y.qq.com' &&
          (uri.path == '/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg' ||
              uri.path == '/splcloud/fcgi-bin/fcg_get_diss_by_tag.fcg') &&
          (data['code'] != 0 || data['subcode'] != 0)) {
        return data;
      }
      if (data['code'] == 0 ||
          data['code'] == 200 ||
          (uri.host == 'nplserver.kuwo.cn' &&
              uri.path == '/pl.svc' &&
              data['result'] == 'ok')) {
        _catalogCooldowns.remove(endpoint);
        _catalogCache
            .removeWhere((_, entry) => !_now().isBefore(entry.expires));
        if (_catalogCache.length >= _catalogCapacity) {
          _catalogCache.remove(_catalogCache.keys.first);
        }
        final frozen = _freezeCatalog(data) as Map<String, dynamic>;
        _catalogCache[uri] = (expires: _now().add(_catalogTtl), data: frozen);
        return frozen;
      }
      _cooldownCatalog(uri, endpoint);
      return data;
    } on Exception {
      _cooldownCatalog(uri, endpoint);
      rethrow;
    } finally {
      _catalogPending.remove(uri);
    }
  }

  void _cooldownCatalog(Uri uri, String endpoint) {
    _catalogCooldowns.removeWhere((_, until) => !_now().isBefore(until));
    if (_catalogCooldowns.length >= _catalogCapacity) {
      _catalogCooldowns.remove(_catalogCooldowns.keys.first);
    }
    final qqSearch = uri.host == 'c.y.qq.com' &&
        uri.path == '/soso/fcgi-bin/search_for_qq_cp';
    _catalogCooldowns[endpoint] =
        _now().add(Duration(seconds: qqSearch ? 60 : 15));
  }

  static Object? _freezeCatalog(Object? value) {
    if (value is Map<String, dynamic>) {
      return Map<String, dynamic>.unmodifiable(
          value.map((key, item) => MapEntry(key, _freezeCatalog(item))));
    }
    if (value is List) {
      return List<dynamic>.unmodifiable(value.map(_freezeCatalog));
    }
    return value;
  }

  void _validateCatalogUri(Uri uri) {
    if (uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443 ||
        (uri.host == 'www.kuwo.cn' &&
            uri.path != '/openapi/v1/www/lyric/getlyric') ||
        !const {
          'music.163.com',
          'c.y.qq.com',
          'u.y.qq.com',
          'search.kuwo.cn',
          'www.kuwo.cn',
          'wapi.kuwo.cn',
          'nplserver.kuwo.cn'
        }.contains(uri.host)) {
      throw ArgumentError.value(uri.host, 'catalog host');
    }
  }

  Future<Map<String, dynamic>> _fetchCatalog(Uri uri) async {
    final request = http.Request('GET', uri)..followRedirects = false;
    request.headers['Accept'] = 'application/json';
    if (uri.host == 'c.y.qq.com' || uri.host == 'u.y.qq.com') {
      request.headers['Referer'] = 'https://y.qq.com/';
    }
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(uri.host == 'c.y.qq.com' &&
                uri.path == '/soso/fcgi-bin/search_for_qq_cp'
            ? const Duration(milliseconds: 800)
            : uri.path == '/api/song/lyric/v1' ||
                    uri.path == '/cgi-bin/musicu.fcg'
                ? const Duration(milliseconds: 1500)
                : const Duration(seconds: 4));
    if (response.statusCode != 200) {
      throw ApiException('官方曲库暂时不可用', statusCode: response.statusCode);
    }
    final body = utf8.decode(response.bodyBytes);
    final value = uri.host == 'search.kuwo.cn' && uri.path == '/r.s'
        ? _decodeKuwoSearch(body)
        : jsonDecode(body);
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Invalid catalog response');
    }
    return value;
  }

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, String>? params,
    Map<String, String>? headers,
    bool retry = true,
    bool retryUnauthorized = true,
  }) {
    return _request(
      () {
        final uri = Uri.parse('${AppConfig.apiBaseUrl}$path')
            .replace(queryParameters: params);
        return _client.get(uri, headers: _requestHeaders(headers));
      },
      retry: retry,
      retryUnauthorized: retryUnauthorized,
    );
  }

  Future<Map<String, dynamic>> postJson(
    String path, {
    Object? body,
    Map<String, String>? headers,
    bool retryUnauthorized = true,
  }) {
    // Authentication endpoints supply their own credentials (including
    // the captured logout bearer) and must never renew the active session.
    final useSession = !path.startsWith('api/auth/');
    return _request(
      () {
        final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
        return _client.post(
          uri,
          headers: _requestHeaders(headers, useSession: useSession),
          body: jsonEncode(body ?? const {}),
        );
      },
      retryUnauthorized: useSession && retryUnauthorized,
      useSession: useSession,
    );
  }

  Future<Map<String, dynamic>> putJson(
    String path, {
    Object? body,
    Map<String, String>? headers,
  }) {
    return _request(() {
      final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
      return _client.put(
        uri,
        headers: _requestHeaders(headers),
        body: jsonEncode(body ?? const {}),
      );
    });
  }

  Future<Map<String, dynamic>> patchJson(
    String path, {
    Object? body,
    Map<String, String>? headers,
  }) {
    return _request(() {
      final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
      return _client.patch(
        uri,
        headers: _requestHeaders(headers),
        body: jsonEncode(body ?? const {}),
      );
    });
  }

  /// Uploads one file using multipart/form-data. The multipart request owns
  /// its Content-Type header so the boundary is generated correctly.
  Future<Map<String, dynamic>> postMultipart(
    String path, {
    required String fieldName,
    required List<int> bytes,
    required String filename,
    String? contentType,
    Map<String, String>? fields,
    List<http.MultipartFile> additionalFiles = const [],
    Map<String, String>? headers,
  }) {
    return _request(() async {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${AppConfig.apiBaseUrl}$path'),
      );
      final requestHeaders = _requestHeaders(headers)..remove('Content-Type');
      request.headers.addAll(requestHeaders);
      request.fields.addAll(fields ?? const {});
      request.files.add(
        http.MultipartFile.fromBytes(
          fieldName,
          bytes,
          filename: filename,
          contentType:
              contentType == null ? null : MediaType.parse(contentType),
        ),
      );
      request.files.addAll(additionalFiles);
      final response = await _client.send(request);
      return http.Response.fromStream(response);
    });
  }

  Future<Map<String, dynamic>> deleteJson(
    String path, {
    Map<String, String>? params,
    Map<String, String>? headers,
    bool retryUnauthorized = true,
  }) {
    return _request(() {
      final uri = Uri.parse('${AppConfig.apiBaseUrl}$path')
          .replace(queryParameters: params);
      return _client.delete(uri, headers: _requestHeaders(headers));
    }, retryUnauthorized: retryUnauthorized);
  }

  /// 统一执行：超时 + 网络错误转中文 + GET 幂等请求自动重试一次。
  Future<Map<String, dynamic>> _request(
    Future<http.Response> Function() send, {
    bool retry = false,
    bool retryUnauthorized = true,
    bool useSession = true,
  }) async {
    final session = _session;
    final prepare = beforeAuthorizedRequest;
    if (useSession && bearerToken != null && prepare != null) {
      await prepare();
      if (session != _session || bearerToken == null) {
        throw ApiException('登录状态已变更，请重试');
      }
    }
    var sentToken = bearerToken;
    http.Response? res;
    try {
      res = await send().timeout(timeout);
    } catch (e) {
      if (retry && session == _session) {
        sentToken = bearerToken;
        try {
          res = await send().timeout(timeout);
        } catch (_) {}
      }
      if (res == null) {
        throw ApiException(_friendlyError(e),
            transportFailure: e is TimeoutException ||
                e is SocketException ||
                e is http.ClientException);
      }
    }
    try {
      return _unwrap(res);
    } on ApiException catch (error) {
      if (!retryUnauthorized ||
          !error.unauthorized ||
          sentToken == null ||
          session != _session ||
          bearerToken == null) {
        rethrow;
      }
      if (sentToken == bearerToken) {
        await onUnauthorized?.call();
      }
      if (session != _session ||
          bearerToken == null ||
          bearerToken == sentToken) {
        rethrow;
      }
      return _request(send, retryUnauthorized: false, useSession: false);
    }
  }

  String _friendlyError(Object e) {
    if (e is TimeoutException) return '请求超时，请检查网络后重试';
    if (e is SocketException) return '网络连接失败（SocketException）';
    if (e is http.ClientException) return '网络请求失败，请检查网络';
    if (e is ApiException) return e.message;
    return '请求失败，请稍后重试';
  }

  /// 解包 V1 响应：{code: 0, data: ...}，非 0 抛 ApiException。
  Map<String, dynamic> _unwrap(http.Response res) {
    Map<String, dynamic> json;
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map) throw const FormatException();
      json = Map<String, dynamic>.from(decoded);
    } catch (_) {
      throw ApiException('服务响应异常（HTTP ${res.statusCode}）');
    }
    final code = json['code'];
    final message = json['message']?.toString();
    final unauthorized = _isUnauthorized(res.statusCode, code);
    if (unauthorized) {
      throw ApiException(
        '登录已失效，请重新登录',
        unauthorized: true,
        refreshRejected:
            ApiException.rejectsRefresh(res.statusCode, message, code),
        statusCode: res.statusCode,
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(
        message ?? '请求失败（HTTP ${res.statusCode}）',
        statusCode: res.statusCode,
      );
    }
    if (code != null && code != 0) {
      throw ApiException(message ?? '请求失败 (code=$code)');
    }
    final data = json['data'];
    if (data == null) return const {};
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is List) return {'list': data};
    return {'value': data};
  }

  bool _isUnauthorized(int statusCode, Object? code) {
    if (statusCode == 401) return true;
    if (statusCode >= 500 || statusCode == 429) return false;
    return const {
      '401',
      '40101',
      'UNAUTHORIZED',
      'AUTH_REQUIRED',
      'TOKEN_EXPIRED',
      'INVALID_REFRESH_TOKEN',
      'REFRESH_TOKEN_EXPIRED',
      'REFRESH_TOKEN_REVOKED',
    }.contains(code?.toString().toUpperCase());
  }
}

// Kuwo r.s also emits single-quoted strings. Convert only string delimiters
// and escapes, leaving JSON structure and validation to jsonDecode.
Object? _decodeKuwoSearch(String body) {
  try {
    return jsonDecode(body);
  } on FormatException {
    final out = StringBuffer();
    String? quote;
    for (var i = 0; i < body.length; i++) {
      final c = body[i];
      if (quote == null && (c == "'" || c == '"')) {
        quote = c;
        out.write('"');
      } else if (c == quote) {
        quote = null;
        out.write('"');
      } else if (quote != null && c == '\\' && i + 1 < body.length) {
        final next = body[++i];
        if (next != "'") out.write('\\');
        out.write(next);
      } else {
        if (quote == "'" && c == '"') out.write('\\');
        out.write(c);
      }
    }
    return jsonDecode(out.toString());
  }
}
