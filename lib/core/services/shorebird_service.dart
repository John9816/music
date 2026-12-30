import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// Shorebird 热更新的薄封装。
///
/// 优雅降级是硬要求：没有 app_id（shorebird.yaml 未填真实值）、
/// 非 Shorebird 构建（flutter build / debug / 桌面端）时
/// [ShorebirdUpdater.isAvailable] 为 false，所有调用直接返回
/// 不可用状态，绝不抛异常、绝不阻塞启动。
///
/// shorebird.yaml 里 `auto_update: false`，更新完全由这里驱动：
/// 启动后检查 -> 有补丁则下载 -> 提示重启（下次启动生效）。
abstract interface class ShorebirdGateway {
  bool get isAvailable;
  Future<UpdateStatus> checkForUpdate();
  Future<void> update();
  Future<Patch?> readCurrentPatch();
  Future<Patch?> readNextPatch();
}

class _RealShorebirdGateway implements ShorebirdGateway {
  _RealShorebirdGateway([ShorebirdUpdater? updater])
      : _updater = updater ?? ShorebirdUpdater();

  final ShorebirdUpdater _updater;

  @override
  bool get isAvailable => _updater.isAvailable;

  @override
  Future<UpdateStatus> checkForUpdate() => _updater.checkForUpdate();

  @override
  Future<void> update() => _updater.update();

  @override
  Future<Patch?> readCurrentPatch() => _updater.readCurrentPatch();

  @override
  Future<Patch?> readNextPatch() => _updater.readNextPatch();
}

/// 一次启动检查的结果。
enum ShorebirdCheckOutcome {
  /// 当前构建没有 Shorebird 更新器（未接 app_id / 非 Shorebird 构建）。
  unavailable,

  /// 已是最新。
  upToDate,

  /// 新补丁已下载，下次启动生效（应提示用户重启）。
  downloadedRestartRequired,

  /// 已有补丁在等待重启生效（上次下载的）。
  restartRequired,

  /// 检查/下载失败（离线等），下次启动再试。
  failed,
}

class ShorebirdService extends ChangeNotifier {
  ShorebirdService({ShorebirdGateway? gateway})
      : _gateway = gateway ?? _RealShorebirdGateway();

  final ShorebirdGateway _gateway;

  bool _checking = false;
  Patch? _currentPatch;
  Patch? _nextPatch;
  ShorebirdCheckOutcome? _lastOutcome;

  /// 当前构建是否带 Shorebird 更新器。
  bool get isAvailable {
    try {
      return _gateway.isAvailable;
    } catch (_) {
      return false;
    }
  }

  bool get checking => _checking;

  /// 本次启动正在运行的补丁号；null 表示跑的是 release 原始代码。
  int? get currentPatchNumber => _currentPatch?.number;

  /// 下次启动将运行的补丁号。
  int? get nextPatchNumber => _nextPatch?.number;

  ShorebirdCheckOutcome? get lastOutcome => _lastOutcome;

  /// 设置页展示文案：补丁版本 / 未启用。
  String get patchLabel {
    if (!isAvailable) return '未启用';
    final current = currentPatchNumber;
    if (current == null) return '原始版本（无补丁）';
    return '补丁 $current';
  }

  /// 读取当前/下次补丁号（设置页显示用）。不可用时静默返回。
  Future<void> refreshPatchInfo() async {
    if (!isAvailable) return;
    try {
      _currentPatch = await _gateway.readCurrentPatch();
      _nextPatch = await _gateway.readNextPatch();
      notifyListeners();
    } catch (_) {
      // 读不到就当无补丁，不打扰用户。
    }
  }

  /// 启动时检查并下载补丁。返回结果供上层决定是否提示重启；
  /// 任何失败都收敛为 [ShorebirdCheckOutcome.failed]，不抛异常。
  Future<ShorebirdCheckOutcome> checkAndDownload() async {
    if (!isAvailable) {
      return _record(ShorebirdCheckOutcome.unavailable);
    }
    if (_checking) return _lastOutcome ?? ShorebirdCheckOutcome.failed;
    _checking = true;
    notifyListeners();
    try {
      final status = await _gateway.checkForUpdate();
      switch (status) {
        case UpdateStatus.unavailable:
          return _record(ShorebirdCheckOutcome.unavailable);
        case UpdateStatus.upToDate:
          await refreshPatchInfo();
          return _record(ShorebirdCheckOutcome.upToDate);
        case UpdateStatus.restartRequired:
          await refreshPatchInfo();
          return _record(ShorebirdCheckOutcome.restartRequired);
        case UpdateStatus.outdated:
          await _gateway.update();
          await refreshPatchInfo();
          return _record(ShorebirdCheckOutcome.downloadedRestartRequired);
      }
    } catch (_) {
      return _record(ShorebirdCheckOutcome.failed);
    } finally {
      _checking = false;
      notifyListeners();
    }
  }

  ShorebirdCheckOutcome _record(ShorebirdCheckOutcome outcome) {
    _lastOutcome = outcome;
    return outcome;
  }
}
