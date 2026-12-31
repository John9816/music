import 'package:duck_music/core/services/app_icon_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FestivalCalendar.festivalForDate', () {
    test('春节窗口为正月初一 ±7 天（2026-2028）', () {
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 2, 17)),
          AppIconChoice.spring);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 2, 10)),
          AppIconChoice.spring);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 2, 24)),
          AppIconChoice.spring);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 2, 9)), isNull);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 2, 25)), isNull);
      expect(FestivalCalendar.festivalForDate(DateTime(2027, 2, 6)),
          AppIconChoice.spring);
      expect(FestivalCalendar.festivalForDate(DateTime(2028, 1, 26)),
          AppIconChoice.spring);
      expect(FestivalCalendar.festivalForDate(DateTime(2028, 1, 19)),
          AppIconChoice.spring);
    });

    test('中秋窗口为八月十五 ±3 天（2026-2028）', () {
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 9, 25)),
          AppIconChoice.midautumn);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 9, 22)),
          AppIconChoice.midautumn);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 9, 28)),
          AppIconChoice.midautumn);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 9, 21)), isNull);
      expect(FestivalCalendar.festivalForDate(DateTime(2027, 9, 15)),
          AppIconChoice.midautumn);
      expect(FestivalCalendar.festivalForDate(DateTime(2028, 10, 3)),
          AppIconChoice.midautumn);
    });

    test('圣诞 12/20-12/26、元旦 12/31-1/3，跨年不串', () {
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 12, 20)),
          AppIconChoice.christmas);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 12, 26)),
          AppIconChoice.christmas);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 12, 19)), isNull);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 12, 27)), isNull);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 12, 31)),
          AppIconChoice.year2027);
      expect(FestivalCalendar.festivalForDate(DateTime(2027, 1, 3)),
          AppIconChoice.year2027);
      expect(FestivalCalendar.festivalForDate(DateTime(2027, 12, 31)),
          AppIconChoice.newyear);
      expect(FestivalCalendar.festivalForDate(DateTime(2027, 1, 4)), isNull);
    });

    test('新增 8 个节日窗口（元宵/端午/七夕农历 + 公历节日）', () {
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 3, 3)),
          AppIconChoice.lantern);
      expect(FestivalCalendar.festivalForDate(DateTime(2027, 2, 20)),
          AppIconChoice.lantern);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 6, 19)),
          AppIconChoice.dragon);
      expect(FestivalCalendar.festivalForDate(DateTime(2028, 5, 28)),
          AppIconChoice.dragon);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 8, 19)),
          AppIconChoice.qixi);
      expect(FestivalCalendar.festivalForDate(DateTime(2027, 8, 8)),
          AppIconChoice.qixi);
      expect(FestivalCalendar.festivalForDate(DateTime(2027, 2, 14)),
          AppIconChoice.valentine);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 4, 1)),
          AppIconChoice.april);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 6, 1)),
          AppIconChoice.children);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 10, 1)),
          AppIconChoice.national);
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 10, 31)),
          AppIconChoice.halloween);
      expect(AppIconChoice.values.length, 15);
    });

    test('平日无节日，生日永不自动', () {
      expect(FestivalCalendar.festivalForDate(DateTime(2026, 6, 15)), isNull);
      for (var month = 1; month <= 12; month++) {
        for (var day = 1; day <= 28; day++) {
          expect(
            FestivalCalendar.festivalForDate(DateTime(2026, month, day)),
            isNot(AppIconChoice.birthday),
          );
        }
      }
    });
  });

  group('AppIconController', () {
    const channel = MethodChannel('duckmusic/app_icon_test');
    final calls = <String>[];
    String nativeIcon = 'default';

    AppIconController buildController({DateTime? today}) {
      return AppIconController(
        platform: AppIconPlatform(channel: channel, supported: true),
        now: () => today ?? DateTime(2026, 6, 15),
      );
    }

    setUp(() {
      calls.clear();
      nativeIcon = 'default';
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add('${call.method}:${call.arguments}');
        switch (call.method) {
          case 'setIcon':
            nativeIcon = call.arguments as String;
            return true;
          case 'getIcon':
            return nativeIcon;
        }
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('默认自动开：节日当天启动自动切到节日图标', () async {
      final controller = buildController(today: DateTime(2026, 12, 25));
      await controller.applyOnLaunch();
      expect(controller.auto, isTrue);
      expect(controller.applied, AppIconChoice.christmas);
      expect(calls, contains('setIcon:christmas'));
    });

    test('默认自动开：平日启动恢复默认图标', () async {
      SharedPreferences.setMockInitialValues({'app_icon_applied': 'spring'});
      nativeIcon = 'spring';
      final controller = buildController();
      await controller.applyOnLaunch();
      expect(controller.applied, AppIconChoice.standard);
      expect(calls, contains('setIcon:default'));
    });

    test('手动选择关闭自动，之后启动不再被自动覆盖', () async {
      final controller = buildController(today: DateTime(2026, 12, 25));
      await controller.applyOnLaunch();
      await controller.selectManually(AppIconChoice.birthday);
      expect(controller.auto, isFalse);
      expect(controller.applied, AppIconChoice.birthday);
      expect(controller.highlighted, AppIconChoice.birthday);

      // 同一天（圣诞）重启：手动选择保持。
      calls.clear();
      final restarted = buildController(today: DateTime(2026, 12, 25));
      await restarted.applyOnLaunch();
      expect(restarted.auto, isFalse);
      expect(restarted.applied, AppIconChoice.birthday);
      expect(calls.where((c) => c.startsWith('setIcon')), isEmpty);
    });

    test('重新打开自动立即按日期切换；关闭自动固定当前图标', () async {
      final controller = buildController(today: DateTime(2026, 9, 25));
      await controller.selectManually(AppIconChoice.birthday);
      await controller.setAuto(true);
      expect(controller.auto, isTrue);
      expect(controller.applied, AppIconChoice.midautumn);
      await controller.setAuto(false);
      expect(controller.auto, isFalse);
      expect(controller.manualChoice, AppIconChoice.midautumn);
      expect(controller.highlighted, AppIconChoice.midautumn);
    });

    test('不支持的平台不调用原生且不崩', () async {
      final controller = AppIconController(
        platform: AppIconPlatform(channel: channel, supported: false),
        now: () => DateTime(2026, 12, 25),
      );
      await controller.applyOnLaunch();
      await controller.selectManually(AppIconChoice.spring);
      expect(controller.supported, isFalse);
      expect(calls, isEmpty);
    });
  });
}
