import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart' as launcher;

import '../config/app_config.dart';
import '../network/network_connectivity.dart';

enum UpdateTarget { android, ios, macos, windows, unsupported }

enum UpdateCheckStatus { updateAvailable, upToDate, failed }

/// 更新包下载阶段。[waitingForNetwork] 表示网络中断、正在等待恢复后自动续传。
enum UpdateDownloadPhase { connecting, downloading, waitingForNetwork }

/// 读流空闲超过该时长仍无新字节，判定为挂起并触发断点续传重试。
/// 设 15s：远大于正常 chunk 间隔（实测健康流每块 <2s），又能在"卡 1%"时较快恢复。
const Duration _streamIdleTimeout = Duration(seconds: 15);

/// 内部信号：读流空闲超时。由 _downloadOnce 的 catch 统一转成可重试的 null。
class _StreamIdleException implements Exception {
  const _StreamIdleException();
}

class AppInstallIdentity {
  const AppInstallIdentity(
      {required this.packageName,
      required this.version,
      required this.buildNumber,
      required this.production});
  final String packageName;
  final String version;
  final int buildNumber;
  final bool production;
  String get description =>
      '$version ($buildNumber) · ${production ? '正式版' : '开发版'}';
}

class UpdateRelease {
  const UpdateRelease({
    required this.version,
    required this.releasePageUrl,
    this.assetUrl,
    this.notes,
  });

  final String version;
  final String releasePageUrl;
  final String? assetUrl;

  /// 更新说明（manifest 的 releaseNotes/notes/changelog/description，
  /// 或 GitHub Release 的 body）。没有时为 null。
  final String? notes;
}

class UpdateCheckResult {
  const UpdateCheckResult._({
    required this.status,
    this.release,
    this.message,
  });

  const UpdateCheckResult.available(UpdateRelease release)
      : this._(
          status: UpdateCheckStatus.updateAvailable,
          release: release,
        );

  const UpdateCheckResult.upToDate(UpdateRelease release)
      : this._(
          status: UpdateCheckStatus.upToDate,
          release: release,
        );

  const UpdateCheckResult.failed(String message)
      : this._(
          status: UpdateCheckStatus.failed,
          message: message,
        );

  final UpdateCheckStatus status;
  final UpdateRelease? release;
  final String? message;
}

/// Checks GitHub Releases and hands installation off to the operating system.
///
/// Android opens the downloaded APK in the package installer. macOS opens a
/// DMG/PKG and Windows opens an EXE/MSI. iOS is required to update through the
/// App Store, so it never downloads an installer inside the app.
class AppUpdateService {
  AppUpdateService(
      {http.Client? client,
      Future<Directory> Function()? temporaryDirectory,
      Future<AppInstallIdentity?> Function()? androidIdentityLoader})
      : _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
        _client = client ?? http.Client(),
        _androidIdentityLoader = androidIdentityLoader ?? androidIdentity;

  static const _androidUpdateChannel = MethodChannel('duckmusic/update');
  final http.Client _client;
  final Future<Directory> Function() _temporaryDirectory;
  final Future<AppInstallIdentity?> Function() _androidIdentityLoader;
  String? installError;

  static Future<AppInstallIdentity?> androidIdentity() async {
    if (!Platform.isAndroid) return null;
    try {
      final data = await _androidUpdateChannel
          .invokeMapMethod<String, dynamic>('getAppIdentity');
      if (data == null) return null;
      return AppInstallIdentity(
        packageName: data['packageName'] as String,
        version: data['version'] as String,
        buildNumber: (data['buildNumber'] as num).toInt(),
        production: data['production'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  Future<UpdateCheckResult> checkLatest({
    String currentVersion = AppConfig.appVersion,
    UpdateTarget? target,
    String iosAppStoreId = AppConfig.iosAppStoreId,
  }) async {
    final resolvedTarget = target ?? currentTarget;
    if (resolvedTarget == UpdateTarget.ios) {
      return _checkAppStore(currentVersion, iosAppStoreId);
    }
    if (resolvedTarget == UpdateTarget.unsupported) {
      return const UpdateCheckResult.failed('当前平台暂不支持在线更新');
    }

    if (resolvedTarget == UpdateTarget.android) {
      final identity = await _androidIdentityLoader();
      if (identity != null && !identity.production) {
        return const UpdateCheckResult.failed(
            '当前是开发版，不能通过正式通道覆盖更新。请打开名称不带「开发版」的正式应用。');
      }
      currentVersion = identity?.version ?? currentVersion;
      final ecsResult = await _checkAndroidManifest(currentVersion);
      if (ecsResult != null) return ecsResult;
    }

    try {
      final response = await _client.get(
        Uri.parse(
          'https://api.github.com/repos/${AppConfig.updateRepository}/releases?per_page=20',
        ),
        headers: const {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'DuckMusic-Flutter',
          'X-GitHub-Api-Version': '2022-11-28',
        },
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        return UpdateCheckResult.failed(
          '更新服务返回 ${response.statusCode}',
        );
      }

      final decoded = jsonDecode(response.body);
      final json = _selectRelease(decoded);
      if (json == null) {
        return const UpdateCheckResult.failed('未找到适用于当前应用的更新版本');
      }
      final tag = json['tag_name']?.toString().trim();
      final version = tag?.substring(AppConfig.updateReleaseTagPrefix.length);
      final releasePageUrl = json['html_url']?.toString().trim();
      if (version == null ||
          version.isEmpty ||
          releasePageUrl == null ||
          releasePageUrl.isEmpty) {
        return const UpdateCheckResult.failed('更新信息格式不正确');
      }

      final release = UpdateRelease(
        version: version,
        releasePageUrl: releasePageUrl,
        assetUrl: selectAssetUrl(
          json['assets'],
          resolvedTarget,
          requiredNamePrefix: AppConfig.updateAssetPrefix,
          architecture: currentArchitecture,
        ),
        notes: _cleanNotes(json['body']),
      );
      return isNewer(version, currentVersion)
          ? UpdateCheckResult.available(release)
          : UpdateCheckResult.upToDate(release);
    } on FormatException {
      return const UpdateCheckResult.failed('更新信息无法解析');
    } catch (_) {
      return const UpdateCheckResult.failed('无法连接更新服务');
    }
  }

  Future<UpdateCheckResult?> _checkAndroidManifest(
      String currentVersion) async {
    try {
      final response = await _client.get(
        Uri.parse('https://api.751152.xyz/updates/latest.json'),
        headers: const {
          'Accept': 'application/json',
          'User-Agent': 'DuckMusic-Flutter',
        },
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;

      final json = jsonDecode(response.body);
      if (json is! Map) return null;
      final manifest = Map<String, dynamic>.from(json);
      final version = manifest['version']?.toString().trim();
      if (version == null || version.isEmpty) return null;

      final downloads = manifest['downloads'];
      String? assetUrl;
      if (downloads is Map) {
        assetUrl = downloads[androidAbiName(Abi.current())]?.toString().trim();
      }
      assetUrl ??= manifest['downloadUrl']?.toString().trim();
      if (assetUrl?.isEmpty == true) assetUrl = null;

      final release = UpdateRelease(
        version: version,
        releasePageUrl: 'https://api.751152.xyz/updates/latest.json',
        assetUrl: assetUrl,
        notes: _cleanNotes(manifest['releaseNotes'] ??
            manifest['notes'] ??
            manifest['changelog'] ??
            manifest['description']),
      );
      return isNewer(version, currentVersion)
          ? UpdateCheckResult.available(release)
          : UpdateCheckResult.upToDate(release);
    } on FormatException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<UpdateCheckResult> _checkAppStore(
    String currentVersion,
    String appStoreId,
  ) async {
    if (appStoreId.isEmpty) {
      return const UpdateCheckResult.failed('iOS App Store ID 尚未配置');
    }
    try {
      final response = await _client.get(
        Uri.https(
          'itunes.apple.com',
          '/lookup',
          {'id': appStoreId, 'country': 'cn'},
        ),
        headers: const {'User-Agent': 'DuckMusic-Flutter'},
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        return UpdateCheckResult.failed(
          'App Store 返回 ${response.statusCode}',
        );
      }
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final results = json['results'];
      if (results is! List || results.isEmpty || results.first is! Map) {
        return const UpdateCheckResult.failed('App Store 中未找到此应用');
      }
      final app = Map<String, dynamic>.from(results.first as Map);
      final version = app['version']?.toString().trim();
      final storeUrl = app['trackViewUrl']?.toString().trim();
      if (version == null ||
          version.isEmpty ||
          storeUrl == null ||
          storeUrl.isEmpty) {
        return const UpdateCheckResult.failed('App Store 更新信息格式不正确');
      }
      final release = UpdateRelease(
        version: version,
        releasePageUrl: storeUrl,
      );
      return isNewer(version, currentVersion)
          ? UpdateCheckResult.available(release)
          : UpdateCheckResult.upToDate(release);
    } on FormatException {
      return const UpdateCheckResult.failed('App Store 更新信息无法解析');
    } catch (_) {
      return const UpdateCheckResult.failed('无法连接 App Store');
    }
  }

  // Manual and automatic checks can see the same release concurrently.
  static final _downloads = <String, Future<String?>>{};
  bool _cancelDownload = false;

  Future<File> _package(String url, String version, UpdateTarget target) async {
    final directory = await _temporaryDirectory();
    final extension = _extensionForUrl(url, target);
    final id = sha256
        .convert(utf8.encode('$version|$url'))
        .toString()
        .substring(0, 20);
    return File('${directory.path}/duck_music_update_$id$extension');
  }

  Future<String?> cachedApk(String url, String version) async {
    final file = await _package(url, version, UpdateTarget.android);
    return await file.exists() && await file.length() > 0 ? file.path : null;
  }

  void cancelDownload() => _cancelDownload = true;

  /// 下载更新包，支持断点续传、断流自动重试、断网等待恢复。
  ///
  /// 中间结果保存在 `<file>.part`，中断后再次进入会从已下载字节处继续，
  /// 而不是从头开始。若服务端忽略 Range（返回 200）则自动回退为整包重下；
  /// 若服务端声明了不同的起始偏移，同样丢弃本地片段重来，避免拼出坏包。
  /// 文件名带 URL 指纹，换版本后不会错误复用上个版本的残留片段。
  ///
  /// 网络感知：一次尝试失败后，先探测真实网络连通性。若判定离线，则通过
  /// [onPhase] 通知 UI「等待网络」，挂起等待直到网络恢复，再自动从 .part 续传
  /// （不消耗重试次数、不打断用户）；仅当网络正常但仍失败时才计入重试次数并
  /// 有限退避。这样手机切飞行模式/进隧道再联网后能无感继续下载。
  Future<String?> downloadUpdate(
    String url, {
    ValueChanged<double>? onProgress,
    ValueChanged<UpdateDownloadPhase>? onPhase,
    UpdateTarget? target,
    String version = '',
    Future<bool> Function()? canDownload,
  }) async {
    final resolvedTarget = target ?? currentTarget;
    if (resolvedTarget == UpdateTarget.ios ||
        resolvedTarget == UpdateTarget.unsupported) {
      return null;
    }

    _cancelDownload = false;
    final targetFile = await _package(url, version, resolvedTarget);
    final key = targetFile.path;
    final active = _downloads[key];
    if (active != null) return active;
    final task = _download(url, targetFile, onProgress, onPhase, canDownload);
    _downloads[key] = task;
    try {
      return await task;
    } finally {
      _downloads.remove(key);
    }
  }

  Future<String?> _download(
      String url,
      File targetFile,
      ValueChanged<double>? onProgress,
      ValueChanged<UpdateDownloadPhase>? onPhase,
      Future<bool> Function()? canDownload) async {
    if (await targetFile.exists() && await targetFile.length() > 0) {
      return targetFile.path;
    }
    final partFile = File('${targetFile.path}.part');
    const maxAttempts = 5;
    var attempt = 0;
    while (!_cancelDownload) {
      if (canDownload != null && !await canDownload()) return null;
      onPhase?.call(UpdateDownloadPhase.connecting);
      final completed = await _downloadOnce(
        url: url,
        partFile: partFile,
        targetFile: targetFile,
        canDownload: canDownload,
        onProgress: onProgress,
      );
      if (_cancelDownload) return null;
      if (completed != null) return completed;

      // 关键改动：失败后先判断是否网络断开。离线则等待恢复再续传，
      // 且不计入重试次数——断网多久都不该让用户手动重来。
      final online = await NetworkConnectivity.instance.probeNow();
      if (_cancelDownload) return null;
      if (!online) {
        onPhase?.call(UpdateDownloadPhase.waitingForNetwork);
        final recovered = await NetworkConnectivity.instance.waitForOnline(
          shouldAbort: () => _cancelDownload,
        );
        onPhase?.call(UpdateDownloadPhase.connecting);
        if (_cancelDownload || !recovered) return null;
        // 网络已恢复，回到循环顶部从 .part 续传。
        continue;
      }

      // 网络正常但仍失败：有限退避后重试，耗尽则放弃。
      attempt++;
      if (attempt >= maxAttempts) return null;
      await Future<void>.delayed(Duration(seconds: 1 << (attempt - 1)));
    }
    return null;
  }

  /// 单次下载尝试。成功返回最终路径，失败返回 null 并保留 `.part` 供续传。
  Future<String?> _downloadOnce({
    required String url,
    required File partFile,
    required File targetFile,
    Future<bool> Function()? canDownload,
    ValueChanged<double>? onProgress,
  }) async {
    var existing = 0;
    try {
      if (await partFile.exists()) existing = await partFile.length();
    } catch (_) {
      existing = 0;
    }

    IOSink? sink;
    try {
      final request = http.Request('GET', Uri.parse(url));
      request.headers['User-Agent'] = 'DuckMusic-Flutter';
      // 禁止透明压缩：否则 contentLength 是压缩后长度、流是解压后数据，
      // 长度校验和断点偏移都会错位
      request.headers['Accept-Encoding'] = 'identity';
      if (existing > 0) request.headers['Range'] = 'bytes=$existing-';

      final response = await _client.send(request).timeout(
            const Duration(seconds: 20),
          );

      var start = existing;
      int? total = response.contentLength == null
          ? null
          : response.contentLength! + existing;

      if (response.statusCode == 200) {
        // 服务端忽略了 Range，只能整包重下
        start = 0;
        total = response.contentLength;
        if (await partFile.exists()) await partFile.delete();
      } else if (response.statusCode == 206) {
        final declaredStart = _rangeStart(response.headers['content-range']);
        if (declaredStart != existing) {
          // Never publish a suffix as a complete installer.
          await response.stream.listen(null).cancel();
          if (await partFile.exists()) await partFile.delete();
          return null;
        }
      } else if (response.statusCode == 416) {
        // 本地残留超出远端长度，丢弃后由上层重试
        if (await partFile.exists()) await partFile.delete();
        return null;
      } else {
        return null;
      }

      sink = partFile.openWrite(
        mode: start > 0 ? FileMode.append : FileMode.write,
      );
      var received = start;
      if (total != null && total > 0) {
        onProgress?.call((received / total).clamp(0, 1));
      }
      // 读流空闲超时：CF 冷回源（3Mbps ECS）常出现"首屏几 KB 后长时间不出字节"，
      // 纯 await for 无超时会永久挂起，UI 表现为卡在 1%。这里对每个数据块间隔计时，
      // 超过 _streamIdleTimeout 即抛错中断本次尝试，保留 .part 交给上层断点续传重试。
      // 阈值设得足够长，避免把"慢但健康"的流误杀。
      final timedStream = response.stream.timeout(
        _streamIdleTimeout,
        // 必须用 sink.addError 而非 throw：onTimeout 里直接 throw 会逃逸成
        // 未捕获异常直接崩溃 App；addError 才会作为流错误被 await for 的 catch 接住。
        onTimeout: (sink) => sink.addError(const _StreamIdleException()),
      );
      final lastCheck = Stopwatch()..start();
      await for (final chunk in timedStream) {
        if (_cancelDownload) return null;
        if (canDownload != null && lastCheck.elapsedMilliseconds >= 500) {
          if (!await canDownload()) {
            cancelDownload();
            return null;
          }
          lastCheck.reset();
        }
        sink.add(chunk);
        received += chunk.length;
        if (total != null && total > 0) {
          onProgress?.call((received / total).clamp(0, 1));
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;

      // 长度对不上说明连接被截断，保留片段等待续传。
      // 若服务端无视 identity 仍返回压缩内容，长度基准不可靠，跳过校验。
      final encoding = response.headers['content-encoding'];
      final compressed = encoding != null && encoding != 'identity';
      if (!compressed && total != null && total > 0 && received != total) {
        return null;
      }

      if (received == 0 || _cancelDownload) return null;
      if (await targetFile.exists()) await targetFile.delete();
      await partFile.rename(targetFile.path);
      onProgress?.call(1);
      return targetFile.path;
    } catch (_) {
      return null;
    } finally {
      try {
        await sink?.close();
      } catch (_) {
        // 关闭失败不影响续传：已落盘的字节仍然有效
      }
    }
  }

  /// 从 `Content-Range: bytes 100-999/1000` 中取出起始偏移。
  int? _rangeStart(String? contentRange) {
    if (contentRange == null) return null;
    final match = RegExp(r'bytes\s+(\d+)').firstMatch(contentRange);
    if (match == null) return null;
    return int.tryParse(match.group(1) ?? '');
  }

  Future<bool> installUpdate(String filePath, {UpdateTarget? target}) async {
    installError = null;
    final resolvedTarget = target ?? currentTarget;
    if (resolvedTarget == UpdateTarget.ios ||
        resolvedTarget == UpdateTarget.unsupported) {
      return false;
    }
    try {
      if (resolvedTarget == UpdateTarget.android) {
        return await _androidUpdateChannel.invokeMethod<bool>(
              'installApk',
              {'path': filePath},
            ) ??
            false;
      }
      return launcher.launchUrl(
        Uri.file(filePath),
        mode: launcher.LaunchMode.externalApplication,
      );
    } on PlatformException catch (error) {
      if (const {'INVALID_APK', 'WRONG_SIGNATURE', 'WRONG_PACKAGE', 'NOT_NEWER'}
          .contains(error.code)) {
        try {
          final file = File(filePath);
          if (file.parent.path == (await _temporaryDirectory()).path &&
              file.uri.pathSegments.last.startsWith('duck_music_update_')) {
            await file.delete();
          }
        } catch (_) {
          // Keep the original installer error.
        }
      }
      installError = error.message ?? '安装包校验失败';
      return false;
    } catch (_) {
      installError = '无法打开系统安装器，请重试';
      return false;
    }
  }

  Future<bool> openReleaseDestination(UpdateRelease release) async {
    final uri = Uri.tryParse(release.releasePageUrl);
    if (uri == null || !await launcher.canLaunchUrl(uri)) return false;
    return launcher.launchUrl(
      uri,
      mode: launcher.LaunchMode.externalApplication,
    );
  }

  static UpdateTarget get currentTarget {
    if (Platform.isAndroid) return UpdateTarget.android;
    if (Platform.isIOS) return UpdateTarget.ios;
    if (Platform.isMacOS) return UpdateTarget.macos;
    if (Platform.isWindows) return UpdateTarget.windows;
    return UpdateTarget.unsupported;
  }

  static String get currentArchitecture =>
      Abi.current().toString().toLowerCase();

  @visibleForTesting
  static String androidAbiName(Abi abi) {
    return switch (abi) {
      Abi.androidArm64 => 'arm64-v8a',
      Abi.androidArm => 'armeabi-v7a',
      Abi.androidX64 => 'x86_64',
      _ => abi.toString().toLowerCase(),
    };
  }

  static Map<String, dynamic>? _selectRelease(Object? rawReleases) {
    if (rawReleases is! List) return null;
    for (final rawRelease in rawReleases.whereType<Map>()) {
      final release = Map<String, dynamic>.from(rawRelease);
      final tag = release['tag_name']?.toString() ?? '';
      if (tag.startsWith(AppConfig.updateReleaseTagPrefix) &&
          release['draft'] != true &&
          release['prerelease'] != true) {
        return release;
      }
    }
    return null;
  }

  @visibleForTesting
  static String? selectAssetUrl(
    Object? rawAssets,
    UpdateTarget target, {
    String requiredNamePrefix = '',
    String architecture = '',
  }) {
    if (target == UpdateTarget.ios || target == UpdateTarget.unsupported) {
      return null;
    }
    final assets = rawAssets is List
        ? rawAssets.whereType<Map>().map(Map<String, dynamic>.from).toList()
        : const <Map<String, dynamic>>[];
    final requiredPrefix = requiredNamePrefix.toLowerCase();
    final extensions = _preferredExtensions(target);
    for (final extension in extensions) {
      final candidates = <({Map<String, dynamic> asset, int score})>[];
      for (final asset in assets) {
        final name = asset['name']?.toString().toLowerCase() ?? '';
        final url = asset['browser_download_url']?.toString();
        if (name.endsWith(extension) &&
            (extension != '.zip' || _nameMatchesTarget(name, target)) &&
            (requiredPrefix.isEmpty || name.startsWith(requiredPrefix)) &&
            !name.contains('debug') &&
            url != null &&
            url.isNotEmpty) {
          final score = _assetScore(name, target, architecture.toLowerCase());
          if (score < 0) continue;
          candidates.add((
            asset: asset,
            score: score,
          ));
        }
      }
      if (candidates.isNotEmpty) {
        candidates.sort((a, b) => b.score.compareTo(a.score));
        return candidates.first.asset['browser_download_url']?.toString();
      }
    }
    return null;
  }

  static int _assetScore(
    String name,
    UpdateTarget target,
    String architecture,
  ) {
    if (target == UpdateTarget.android) {
      final assetAbi = _androidAbi(name);
      if (assetAbi != null) {
        return assetAbi == _androidAbi(architecture) ? 110 : -1;
      }
      return name.contains('universal') ? 100 : 0;
    }
    if (name.contains('universal')) return 100;
    final isArm64 = architecture.contains('arm64');
    final isX64 = architecture.contains('x64');
    if (isArm64 && (name.contains('arm64') || name.contains('aarch64'))) {
      return 90;
    }
    if (isX64 && (name.contains('x64') || name.contains('x86_64'))) {
      return 90;
    }
    return 0;
  }

  static String? _androidAbi(String value) {
    final match = RegExp(
      r'(?:^|[-_.])(arm64-v8a|arm64|aarch64|armeabi-v7a|armv7|arm|x86_64|x64|x86|ia32)(?:[-_.]|$)',
    ).firstMatch(value.replaceFirst(RegExp(r'^android_?'), ''));
    return switch (match?.group(1)) {
      'arm64-v8a' || 'arm64' || 'aarch64' => 'arm64-v8a',
      'armeabi-v7a' || 'armv7' || 'arm' => 'armeabi-v7a',
      'x86_64' || 'x64' => 'x86_64',
      'x86' || 'ia32' => 'x86',
      _ => null,
    };
  }

  static List<String> _preferredExtensions(UpdateTarget target) {
    return switch (target) {
      UpdateTarget.android => const ['.apk'],
      UpdateTarget.macos => const ['.dmg', '.pkg', '.zip'],
      UpdateTarget.windows => const ['.exe', '.msi', '.zip'],
      UpdateTarget.ios || UpdateTarget.unsupported => const [],
    };
  }

  static String _extensionForUrl(String url, UpdateTarget target) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    return _preferredExtensions(target).firstWhere(
      path.endsWith,
      orElse: () => _preferredExtensions(target).first,
    );
  }

  static bool _nameMatchesTarget(String name, UpdateTarget target) {
    return switch (target) {
      UpdateTarget.macos => name.contains('mac') || name.contains('darwin'),
      UpdateTarget.windows => name.contains('win'),
      UpdateTarget.android => name.contains('android') || name.contains('apk'),
      UpdateTarget.ios || UpdateTarget.unsupported => false,
    };
  }

  /// 清洗更新说明：非字符串/空白视为没有，过长截断避免对话框被撑爆。
  static String? _cleanNotes(Object? raw) {
    final text = raw?.toString().trim();
    if (text == null || text.isEmpty) return null;
    return text.length > 2000 ? '${text.substring(0, 2000)}…' : text;
  }

  static bool isNewer(String latest, String current) {
    List<int> parts(String value) => RegExp(r'\d+')
        .allMatches(value)
        .take(4)
        .map((match) => int.parse(match.group(0)!))
        .toList();

    final latestParts = parts(latest);
    final currentParts = parts(current);
    final length = latestParts.length > currentParts.length
        ? latestParts.length
        : currentParts.length;
    for (var index = 0; index < length; index++) {
      final latestPart = index < latestParts.length ? latestParts[index] : 0;
      final currentPart = index < currentParts.length ? currentParts[index] : 0;
      if (latestPart != currentPart) return latestPart > currentPart;
    }
    return false;
  }
}
