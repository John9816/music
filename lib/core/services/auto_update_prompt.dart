import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_update_service.dart';

class BackgroundUpdateSettings {
  static const _key = 'background_apk_download';
  static const _channel = MethodChannel('duckmusic/downloads');

  static Future<bool> enabled() async =>
      (await SharedPreferences.getInstance()).getBool(_key) ?? true;

  static Future<void> setEnabled(bool value) async {
    await (await SharedPreferences.getInstance()).setBool(_key, value);
  }

  static Future<bool> isWifi() async =>
      await _channel.invokeMethod<bool>('isWifi') == true;
}

/// 「稍后再说」记录版本+时间，同一版本 24 小时内不再弹。
/// 无新版或检查失败完全静默。手动检查不受 24 小时限制。

/// 同一版本点过「稍后再说」后的静默期。
const Duration autoUpdateDismissCooldown = Duration(hours: 24);

/// 是否应该为这次检查结果弹自动更新提示（纯逻辑，便于单测）。
bool shouldShowAutoUpdatePrompt({
  required UpdateCheckResult result,
  required String? dismissedVersion,
  required DateTime? dismissedAt,
  required DateTime now,
}) {
  if (result.status != UpdateCheckStatus.updateAvailable) return false;
  final release = result.release;
  if (release == null) return false;
  if (dismissedVersion == release.version && dismissedAt != null) {
    if (now.difference(dismissedAt) < autoUpdateDismissCooldown) {
      return false;
    }
  }
  return true;
}

/// 「稍后再说」记录的存储抽象，便于单测注入内存实现。
abstract class AutoUpdateDismissalStore {
  Future<({String version, DateTime at})?> read();
  Future<void> save(String version, DateTime at);
}

class SharedPreferencesAutoUpdateDismissalStore
    implements AutoUpdateDismissalStore {
  static const _versionKey = 'auto_update_dismissed_version';
  static const _atKey = 'auto_update_dismissed_at_ms';

  @override
  Future<({String version, DateTime at})?> read() async {
    final prefs = await SharedPreferences.getInstance();
    final version = prefs.getString(_versionKey);
    final atMs = prefs.getInt(_atKey);
    if (version == null || version.isEmpty || atMs == null) return null;
    return (
      version: version,
      at: DateTime.fromMillisecondsSinceEpoch(atMs),
    );
  }

  @override
  Future<void> save(String version, DateTime at) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_versionKey, version);
    await prefs.setInt(_atKey, at.millisecondsSinceEpoch);
  }
}

/// 自动检查的决策层：平台范围、静默失败、24 小时冷却都在这里，
/// UI 只负责把返回的 release 弹出来。
class AutoUpdateChecker {
  AutoUpdateChecker({
    AppUpdateService? service,
    Future<UpdateCheckResult> Function()? checkLatest,
    AutoUpdateDismissalStore? store,
    DateTime Function()? clock,
    bool Function()? isAndroid,
    Future<bool> Function()? isWifi,
  })  : _isWifi = isWifi ?? BackgroundUpdateSettings.isWifi,
        _service = service ?? AppUpdateService(),
        _checkLatest = checkLatest,
        _store = store ?? SharedPreferencesAutoUpdateDismissalStore(),
        _clock = clock ?? DateTime.now,
        _isAndroid = isAndroid ?? (() => Platform.isAndroid);

  final AppUpdateService _service;
  final Future<UpdateCheckResult> Function()? _checkLatest;
  final AutoUpdateDismissalStore _store;
  final DateTime Function() _clock;
  final bool Function() _isAndroid;
  final Future<bool> Function() _isWifi;

  Future<bool> _canDownload() async {
    try {
      return await BackgroundUpdateSettings.enabled() && await _isWifi();
    } catch (_) {
      return false;
    }
  }

  Future<String?> prepareApk(UpdateRelease release) async {
    final url = release.assetUrl;
    if (!_isAndroid() || url == null || Uri.tryParse(url)?.scheme != 'https') {
      return null;
    }
    try {
      final cached = await _service.cachedApk(url, release.version);
      if (cached != null) return cached;
      if (!await _canDownload()) return null;
      return await _service.downloadUpdate(url,
          target: UpdateTarget.android,
          version: release.version,
          canDownload: _canDownload);
    } catch (_) {
      // Fall back to the explicit manual download prompt.
      return null;
    }
  }

  /// 下载/安装复用同一个服务实例（取消下载要作用于同一实例）。
  AppUpdateService get service => _service;

  /// 需要弹窗提示的新版本；无新版、失败、冷却期内、非 Android 均返回 null。
  Future<UpdateRelease?> releaseToPrompt() async {
    if (!_isAndroid()) return null;
    try {
      final result = await (_checkLatest?.call() ?? _service.checkLatest());
      final dismissed = await _store.read();
      final show = shouldShowAutoUpdatePrompt(
        result: result,
        dismissedVersion: dismissed?.version,
        dismissedAt: dismissed?.at,
        now: _clock(),
      );
      return show ? result.release : null;
    } catch (_) {
      // 自动检查失败静默，绝不打扰启动。
      return null;
    }
  }

  Future<void> dismiss(String version) async {
    try {
      await _store.save(version, _clock());
    } catch (_) {
      // 记录失败最多下次再弹一次，不影响使用。
    }
  }
}

bool _autoUpdatePromptStarted = false;

@visibleForTesting
void resetAutoUpdatePromptGuard() => _autoUpdatePromptStarted = false;

/// 进入主界面后调用：延迟 [delay] 静默检查一次（每次 App 运行最多一次），
/// 有新版才弹对话框。挂载点应在登录后的主界面，避免在登录页打扰。
Future<void> maybeShowAutoUpdatePrompt(
  BuildContext context, {
  AutoUpdateChecker? checker,
  Duration delay = const Duration(seconds: 3),
}) async {
  if (_autoUpdatePromptStarted) return;
  // 非 Android 直接返回，不启动延迟计时（桌面/iOS 保持现状，
  // 也避免在非 Android 环境留 pending timer）。
  if (checker == null && !Platform.isAndroid) return;
  _autoUpdatePromptStarted = true;
  final resolvedChecker = checker ?? AutoUpdateChecker();
  if (delay > Duration.zero) {
    await Future<void>.delayed(delay);
  }
  if (!context.mounted) return;
  final release = await resolvedChecker.releaseToPrompt();
  if (release == null || !context.mounted) return;

  final apk = await resolvedChecker.prepareApk(release);
  if (!context.mounted) return;
  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      title: Text(apk == null
          ? '发现新版本 ${release.version}'
          : '新版本 ${release.version} 已下载'),
      content: SingleChildScrollView(
        child: Text(
          release.notes ??
              (release.assetUrl == null
                  ? '当前平台将打开官方发布页面继续更新。'
                  : apk == null
                      ? '是否立即下载更新？可能使用移动数据。'
                      : '安装包已准备好，是否立即安装？'),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('稍后再说'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(apk == null ? '立即更新' : '立即安装'),
        ),
      ],
    ),
  );
  if (!context.mounted) return;
  if (confirmed != true) {
    // 点「稍后再说」或按返回键关闭：同一版本 24 小时内不再弹。
    await resolvedChecker.dismiss(release.version);
    return;
  }
  if (apk != null) {
    final service = resolvedChecker.service;
    if (!await service.installUpdate(apk) && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(service.installError ?? '无法打开系统安装器')));
    }
    return;
  }
  await _downloadAndInstall(context, resolvedChecker.service, release);
}

Future<void> _downloadAndInstall(
  BuildContext context,
  AppUpdateService service,
  UpdateRelease release,
) async {
  void message(String text) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  if (release.assetUrl == null) {
    final opened = await service.openReleaseDestination(release);
    if (!opened) message('无法打开更新地址');
    return;
  }

  final progress = ValueNotifier<double?>(0);
  final phase = ValueNotifier<UpdateDownloadPhase>(
    UpdateDownloadPhase.connecting,
  );
  var dialogOpen = true;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text('正在下载 ${release.version}'),
        content: ValueListenableBuilder<UpdateDownloadPhase>(
          valueListenable: phase,
          builder: (_, currentPhase, __) => ValueListenableBuilder<double?>(
            valueListenable: progress,
            builder: (_, value, __) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LinearProgressIndicator(value: value),
                const SizedBox(height: 12),
                Text(
                  currentPhase == UpdateDownloadPhase.waitingForNetwork
                      ? '网络已断开，等待联网后自动继续…'
                      : '已下载 ${((value ?? 0) * 100).round()}%',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => service.cancelDownload(),
            child: const Text('取消'),
          ),
        ],
      ),
    ).whenComplete(() => dialogOpen = false),
  );

  final path = await service.downloadUpdate(
    release.assetUrl!,
    version: release.version,
    onProgress: (value) => progress.value = value,
    onPhase: (value) => phase.value = value,
  );
  if (dialogOpen && context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
  }
  progress.dispose();
  phase.dispose();
  if (!context.mounted) return;
  if (path == null) {
    message('更新包下载失败，可稍后在「关于」里手动检查更新');
    return;
  }
  if (!await service.installUpdate(path)) {
    message(service.installError ?? '无法打开系统安装器');
  }
}
