import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 可切换的应用图标。`id` 同时是 Android activity-alias 后缀与
/// iOS alternate icon 名的来源，两端原生代码按同一套 id 映射。
enum AppIconChoice {
  standard('default', '默认'),
  spring('spring', '春节'),
  midautumn('midautumn', '中秋'),
  christmas('christmas', '圣诞'),
  newyear('newyear', '新年'),
  birthday('birthday', '生日'),
  valentine('valentine', '情人节'),
  lantern('lantern', '元宵'),
  april('april', '愚人节'),
  dragon('dragon', '端午'),
  children('children', '儿童节'),
  qixi('qixi', '七夕'),
  national('national', '国庆'),
  halloween('halloween', '万圣'),
  year2027('year2027', '2027');

  const AppIconChoice(this.id, this.label);

  final String id;
  final String label;

  String get previewAsset => 'assets/icons/festival/$id.png';

  static AppIconChoice fromId(String? id) => values.firstWhere(
        (choice) => choice.id == id,
        orElse: () => AppIconChoice.standard,
      );
}

/// 节日日期判断（纯函数，可单测）。
///
/// 春节 / 元宵 / 端午 / 七夕 / 中秋是农历节日，硬编码 2026–2028 年公历日期：
/// - 春节：正月初一 ±7 天；元宵：正月十五 ±2 天
/// - 端午：五月初五 ±2 天；七夕：七月初七 ±2 天；中秋：八月十五 ±3 天
/// - 情人节 2/12–2/14；愚人节 4/1；儿童节 5/31–6/1
/// - 国庆 10/1–10/3；万圣 10/30–10/31；圣诞 12/20–12/26
/// - 元旦：12/31–次年 1/3（2027 年元旦窗口用 2027 款）
/// 2029 年起需补新日期（届时自动模式只剩圣诞/元旦生效，不会误切）。
/// 生日图标只手动选，不参与自动切换。
abstract final class FestivalCalendar {
  static final _springFestival = <DateTime>[
    // 2026-02-17、2027-02-06、2028-01-26（正月初一）
    DateTime(2026, 2, 17),
    DateTime(2027, 2, 6),
    DateTime(2028, 1, 26),
  ];
  static final _midAutumn = <DateTime>[
    // 2026-09-25、2027-09-15、2028-10-03（八月十五）
    DateTime(2026, 9, 25),
    DateTime(2027, 9, 15),
    DateTime(2028, 10, 3),
  ];

  static final _lantern = <DateTime>[
    // 2026-03-03、2027-02-20、2028-02-09（正月十五）
    DateTime(2026, 3, 3),
    DateTime(2027, 2, 20),
    DateTime(2028, 2, 9),
  ];
  static final _dragonBoat = <DateTime>[
    // 2026-06-19、2027-06-09、2028-05-28（五月初五）
    DateTime(2026, 6, 19),
    DateTime(2027, 6, 9),
    DateTime(2028, 5, 28),
  ];
  static final _qixi = <DateTime>[
    // 2026-08-19、2027-08-08、2028-08-26（七月初七）
    DateTime(2026, 8, 19),
    DateTime(2027, 8, 8),
    DateTime(2028, 8, 26),
  ];

  /// [date] 当天应自动使用的节日图标；不在任何节日窗口内返回 null。
  /// 窗口重叠时农历大节优先：春节 > 中秋 > 元宵 > 端午 > 七夕 > 公历节日。
  static AppIconChoice? festivalForDate(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    for (final festival in _springFestival) {
      if (_withinDays(day, festival, 7)) return AppIconChoice.spring;
    }
    for (final festival in _midAutumn) {
      if (_withinDays(day, festival, 3)) return AppIconChoice.midautumn;
    }
    for (final festival in _lantern) {
      if (_withinDays(day, festival, 2)) return AppIconChoice.lantern;
    }
    for (final festival in _dragonBoat) {
      if (_withinDays(day, festival, 2)) return AppIconChoice.dragon;
    }
    for (final festival in _qixi) {
      if (_withinDays(day, festival, 2)) return AppIconChoice.qixi;
    }
    final m = day.month, d = day.day;
    if (m == 2 && d >= 12 && d <= 14) return AppIconChoice.valentine;
    if (m == 4 && d == 1) return AppIconChoice.april;
    if ((m == 5 && d == 31) || (m == 6 && d == 1)) {
      return AppIconChoice.children;
    }
    if (m == 10 && d <= 3) return AppIconChoice.national;
    if (m == 10 && d >= 30) return AppIconChoice.halloween;
    if (m == 12 && d >= 20 && d <= 26) return AppIconChoice.christmas;
    if ((m == 12 && d == 31) || (m == 1 && d <= 3)) {
      // 2026-12-31–2027-01-03 用 2027 款，其余年份用通用新年款。
      final in2027Window = (day.year == 2026 && m == 12) ||
          (day.year == 2027 && m == 1);
      return in2027Window ? AppIconChoice.year2027 : AppIconChoice.newyear;
    }
    return null;
  }

  static bool _withinDays(DateTime day, DateTime center, int radius) {
    final diff = day.difference(center).inDays.abs();
    return diff <= radius;
  }
}

/// 原生图标切换通道。Android 走 activity-alias 启停，iOS 走
/// `setAlternateIconName`；桌面端不支持，调用直接返回 false。
class AppIconPlatform {
  AppIconPlatform({MethodChannel? channel, bool? supported})
      : _channel = channel ?? const MethodChannel('duckmusic/app_icon'),
        _supported = supported ?? (Platform.isAndroid || Platform.isIOS);

  final MethodChannel _channel;
  final bool _supported;

  bool get supported => _supported;

  /// 切换到 [choice]。成功（或已是该图标）返回 true；
  /// 不支持的平台 / 原生失败返回 false，绝不抛异常打断启动。
  Future<bool> setIcon(AppIconChoice choice) async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>('setIcon', choice.id) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 当前实际生效的图标；读不到返回 null。
  Future<AppIconChoice?> currentIcon() async {
    if (!_supported) return null;
    try {
      final id = await _channel.invokeMethod<String>('getIcon');
      return id == null ? null : AppIconChoice.fromId(id);
    } catch (_) {
      return null;
    }
  }
}

/// 图标选择状态：自动模式（默认开）按节日日期切换；手动选任意图标
/// 即关闭自动模式，之后自动逻辑不再覆盖，直到用户重新打开自动开关。
class AppIconController extends ChangeNotifier {
  AppIconController({
    AppIconPlatform? platform,
    DateTime Function()? now,
    Future<SharedPreferences> Function()? preferences,
  })  : _platform = platform ?? AppIconPlatform(),
        _now = now ?? DateTime.now,
        _preferences = preferences ?? SharedPreferences.getInstance;

  static const _choiceKey = 'app_icon_choice';
  static const _autoKey = 'app_icon_auto';
  static const _appliedKey = 'app_icon_applied';

  final AppIconPlatform _platform;
  final DateTime Function() _now;
  final Future<SharedPreferences> Function() _preferences;

  bool _auto = true;
  AppIconChoice _manualChoice = AppIconChoice.standard;
  AppIconChoice _applied = AppIconChoice.standard;
  bool _loaded = false;

  bool get auto => _auto;
  bool get loaded => _loaded;
  bool get supported => _platform.supported;

  /// 手动模式下用户选的图标（自动模式下仅作记录）。
  AppIconChoice get manualChoice => _manualChoice;

  /// 最近一次成功应用到桌面的图标。
  AppIconChoice get applied => _applied;

  /// 界面上应高亮的图标：自动模式看实际生效，手动模式看所选。
  AppIconChoice get highlighted => _auto ? _applied : _manualChoice;

  /// 今天自动模式会选的图标（不在节日窗口则为默认）。
  AppIconChoice get autoChoiceToday =>
      FestivalCalendar.festivalForDate(_now()) ?? AppIconChoice.standard;

  /// 启动时调用：读偏好并把应生效的图标应用到桌面。
  /// 自动模式按日期，手动模式恢复用户选择（覆盖升级/重装后的漂移）。
  Future<void> applyOnLaunch() async {
    await _load();
    await _apply(_auto ? autoChoiceToday : _manualChoice);
  }

  /// 手动选图标 = 关闭自动模式并立即切换。
  Future<void> selectManually(AppIconChoice choice) async {
    await _load();
    _auto = false;
    _manualChoice = choice;
    notifyListeners();
    await _persist();
    await _apply(choice);
  }

  /// 打开自动模式立即按今天日期切换；关闭则把当前图标固定为手动选择。
  Future<void> setAuto(bool value) async {
    await _load();
    if (_auto == value) return;
    _auto = value;
    if (!value) _manualChoice = _applied;
    notifyListeners();
    await _persist();
    if (value) await _apply(autoChoiceToday);
  }

  Future<void> _load() async {
    if (_loaded) return;
    try {
      final prefs = await _preferences();
      _auto = prefs.getBool(_autoKey) ?? true;
      _manualChoice = AppIconChoice.fromId(prefs.getString(_choiceKey));
      _applied = AppIconChoice.fromId(prefs.getString(_appliedKey));
    } catch (_) {
      // 偏好损坏时用默认值（自动开），不阻塞启动。
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final prefs = await _preferences();
      await prefs.setBool(_autoKey, _auto);
      await prefs.setString(_choiceKey, _manualChoice.id);
      await prefs.setString(_appliedKey, _applied.id);
    } catch (_) {}
  }

  Future<void> _apply(AppIconChoice choice) async {
    if (choice == _applied && _loaded) {
      // 仍校验一次原生实际状态：升级/系统还原可能让桌面图标漂移。
      final actual = await _platform.currentIcon();
      if (actual == null || actual == choice) return;
    }
    final ok = await _platform.setIcon(choice);
    if (ok) {
      _applied = choice;
      notifyListeners();
      await _persist();
    }
  }
}
