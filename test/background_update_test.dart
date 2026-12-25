import 'dart:async';
import 'dart:io';

import 'package:duck_music/core/services/app_update_service.dart';
import 'package:duck_music/core/services/auto_update_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const release = UpdateRelease(
    version: '2',
    releasePageUrl: 'https://example.org',
    assetUrl: 'https://example.org/update.apk');

class _Installer extends AppUpdateService {
  final download = Completer<String?>();
  String? installed;
  @override
  Future<String?> cachedApk(String url, String version) async => null;
  @override
  Future<String?> downloadUpdate(String url,
          {ValueChanged<double>? onProgress,
          ValueChanged<UpdateDownloadPhase>? onPhase,
          UpdateTarget? target,
          String version = '',
          Future<bool> Function()? canDownload}) =>
      download.future;
  @override
  Future<bool> installUpdate(String filePath, {UpdateTarget? target}) async {
    installed = filePath;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('Wi-Fi only by default, opt out persists, same release reuses APK',
      () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    var wifi = false;
    var calls = 0;
    final service = AppUpdateService(
        temporaryDirectory: () async => dir,
        client: MockClient((req) async {
          calls++;
          return http.Response.bytes([1, 2, 3], 200);
        }));
    final checker = AutoUpdateChecker(
        service: service, isAndroid: () => true, isWifi: () async => wifi);
    expect(await BackgroundUpdateSettings.enabled(), isTrue);
    expect(await checker.prepareApk(release), isNull);
    wifi = true;
    await BackgroundUpdateSettings.setEnabled(false);
    expect(await checker.prepareApk(release), isNull);
    expect(calls, 0);
    await BackgroundUpdateSettings.setEnabled(true);
    final path = await checker.prepareApk(release);
    expect(await File(path!).readAsBytes(), [1, 2, 3]);
    wifi = false;
    expect(await checker.prepareApk(release), path);
    expect(await service.cachedApk(release.assetUrl!, '3'), isNull);
    expect(calls, 1);
  });
  test('Wi-Fi loss interrupts automatic transfer and preserves resumable bytes',
      () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    var wifi = true;
    final ranges = <String?>[];
    Stream<List<int>> chunks() async* {
      yield [1, 2];
      await Future<void>.delayed(const Duration(milliseconds: 600));
      wifi = false;
      yield [3];
    }

    final client = MockClient.streaming((req, body) async {
      ranges.add(req.headers['range']);
      if (ranges.length == 1) {
        return http.StreamedResponse(chunks(), 200, contentLength: 3);
      }
      return http.StreamedResponse(Stream.value([3]), 206,
          contentLength: 1, headers: {'content-range': 'bytes 2-2/3'});
    });
    final checker = AutoUpdateChecker(
        service: AppUpdateService(
            client: client, temporaryDirectory: () async => dir),
        isAndroid: () => true,
        isWifi: () async => wifi);
    expect(await checker.prepareApk(release), isNull);
    expect(await checker.prepareApk(release), isNull);
    expect(ranges, [null]);
    wifi = true;
    final path = await checker.prepareApk(release);
    expect(ranges, [null, 'bytes=2-']);
    expect(await File(path!).readAsBytes(), [1, 2, 3]);
  });
  testWidgets(
      'silent download prompts once complete and waits for installation consent',
      (tester) async {
    resetAutoUpdatePromptGuard();
    final service = _Installer();
    final checker = AutoUpdateChecker(
        service: service,
        isAndroid: () => true,
        isWifi: () async => true,
        checkLatest: () async => const UpdateCheckResult.available(release));
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final task = maybeShowAutoUpdatePrompt(
        tester.element(find.byType(Scaffold)),
        checker: checker,
        delay: Duration.zero);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    service.download.complete('ready.apk');
    await tester.pumpAndSettle();
    expect(service.installed, isNull);
    await tester.tap(find.text('立即安装'));
    await tester.pumpAndSettle();
    await task;
    expect(service.installed, 'ready.apk');
  });
}
