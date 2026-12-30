import 'package:duck_music/core/services/shorebird_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

class _FakeGateway implements ShorebirdGateway {
  _FakeGateway({
    this.available = true,
    this.status = UpdateStatus.upToDate,
    this.current,
    this.next,
    this.throwOnCheck = false,
    this.throwOnUpdate = false,
  });

  bool available;
  UpdateStatus status;
  Patch? current;
  Patch? next;
  bool throwOnCheck;
  bool throwOnUpdate;
  int updateCalls = 0;

  @override
  bool get isAvailable => available;

  @override
  Future<UpdateStatus> checkForUpdate() async {
    if (throwOnCheck) {
      throw StateError('offline');
    }
    return status;
  }

  @override
  Future<void> update() async {
    updateCalls++;
    if (throwOnUpdate) {
      throw const UpdateException(
          message: 'boom', reason: UpdateFailureReason.unknown);
    }
    next = const Patch(number: 3);
  }

  @override
  Future<Patch?> readCurrentPatch() async => current;

  @override
  Future<Patch?> readNextPatch() async => next;
}

void main() {
  test('无 app_id / 非 Shorebird 构建：优雅降级不崩', () async {
    final service = ShorebirdService(gateway: _FakeGateway(available: false));
    expect(service.isAvailable, isFalse);
    expect(service.patchLabel, '未启用');
    expect(await service.checkAndDownload(), ShorebirdCheckOutcome.unavailable);
    await service.refreshPatchInfo();
    expect(service.currentPatchNumber, isNull);
  });

  test('真实 updater 在测试环境不可用且不抛', () async {
    final service = ShorebirdService();
    expect(service.isAvailable, isFalse);
    expect(await service.checkAndDownload(), ShorebirdCheckOutcome.unavailable);
  });

  test('已是最新：不下载，补丁号可读', () async {
    final gateway = _FakeGateway(
      status: UpdateStatus.upToDate,
      current: const Patch(number: 2),
      next: const Patch(number: 2),
    );
    final service = ShorebirdService(gateway: gateway);
    expect(await service.checkAndDownload(), ShorebirdCheckOutcome.upToDate);
    expect(gateway.updateCalls, 0);
    expect(service.currentPatchNumber, 2);
    expect(service.patchLabel, '补丁 2');
  });

  test('有新补丁：下载后提示重启', () async {
    final gateway = _FakeGateway(status: UpdateStatus.outdated);
    final service = ShorebirdService(gateway: gateway);
    expect(await service.checkAndDownload(),
        ShorebirdCheckOutcome.downloadedRestartRequired);
    expect(gateway.updateCalls, 1);
    expect(service.nextPatchNumber, 3);
  });

  test('已有补丁待重启 / 检查失败 / 下载失败都收敛不抛', () async {
    expect(
      await ShorebirdService(
              gateway: _FakeGateway(status: UpdateStatus.restartRequired))
          .checkAndDownload(),
      ShorebirdCheckOutcome.restartRequired,
    );
    expect(
      await ShorebirdService(gateway: _FakeGateway(throwOnCheck: true))
          .checkAndDownload(),
      ShorebirdCheckOutcome.failed,
    );
    expect(
      await ShorebirdService(
              gateway: _FakeGateway(
                  status: UpdateStatus.outdated, throwOnUpdate: true))
          .checkAndDownload(),
      ShorebirdCheckOutcome.failed,
    );
    expect(
      await ShorebirdService(
              gateway: _FakeGateway(status: UpdateStatus.unavailable))
          .checkAndDownload(),
      ShorebirdCheckOutcome.unavailable,
    );
  });
}
