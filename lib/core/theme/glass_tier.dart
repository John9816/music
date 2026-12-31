import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// 液态玻璃的渲染档位。
///
/// - [full]：fragment shader 真折射（边缘掰弯背景，见
///   widgets/glass_refraction.dart）+ 半透明 + 高光描边 + 透镜选中态；
///   非 Impeller 平台或 shader 加载失败时自动回退毛玻璃。
///   iOS 底栏仍走 liquid_glass_widgets 的 premium 档。
/// - [reduced]：小半径模糊 + 更高不透明度，低端机/省电/帧率不稳时降级。
/// - [opaque]：半透明纯色、无模糊（关液态玻璃、高对比度、无障碍导航）。
enum GlassTier { full, reduced, opaque }

/// 由用户设置 + 无障碍 + 性能档位算出最终档位（纯函数，可单测）。
///
/// [qualitySetting] 是设置里的 glass_quality：`detailed` 强制全效、
/// `smooth` 强制降级、`auto`（默认）跟随 [performanceTier]。
/// 关液态玻璃 / 高对比度 / 无障碍导航永远优先，强制 [GlassTier.opaque]。
GlassTier resolveGlassTier({
  required bool liquidEnabled,
  required String qualitySetting,
  required bool highContrast,
  required bool accessibleNavigation,
  required GlassTier performanceTier,
}) {
  if (!liquidEnabled || highContrast || accessibleNavigation) {
    return GlassTier.opaque;
  }
  return switch (qualitySetting) {
    'detailed' => GlassTier.full,
    'smooth' => GlassTier.reduced,
    _ => performanceTier,
  };
}

/// 帧率驱动的档位调节器（纯状态机，可单测）。
///
/// 用帧总时长 EMA 判断：持续慢（EMA > 26ms 约 90 帧）降一档，
/// 持续快（EMA < 15ms 约 600 帧）升一档，迟滞避免来回跳。
/// 单帧超过 200ms 多半是加载/切页卡顿，截断后计入，不误判整机性能。
class GlassPerformanceGovernor {
  GlassTier _tier = GlassTier.full;
  double _emaMs = 16;
  int _slowStreak = 0;
  int _fastStreak = 0;

  GlassTier get tier => _tier;
  double get emaMs => _emaMs;

  static const slowThresholdMs = 26.0;
  static const fastThresholdMs = 15.0;
  static const slowFramesToDowngrade = 90;
  static const fastFramesToUpgrade = 600;

  /// 喂一帧，返回档位是否变化。
  bool addFrame(Duration totalSpan) {
    final ms = totalSpan.inMicroseconds / 1000;
    final sample = ms > 200 ? 200.0 : ms;
    _emaMs = _emaMs * 0.95 + sample * 0.05;
    if (_emaMs > slowThresholdMs) {
      _slowStreak++;
      _fastStreak = 0;
    } else if (_emaMs < fastThresholdMs) {
      _fastStreak++;
      _slowStreak = 0;
    } else {
      _slowStreak = 0;
      _fastStreak = 0;
    }
    if (_slowStreak >= slowFramesToDowngrade && _tier != GlassTier.reduced) {
      // 性能降级只降到 reduced；opaque 由用户/无障碍决定，不自动全关。
      _tier = GlassTier.reduced;
      _slowStreak = 0;
      return true;
    }
    if (_fastStreak >= fastFramesToUpgrade && _tier == GlassTier.reduced) {
      _tier = GlassTier.full;
      _fastStreak = 0;
      return true;
    }
    return false;
  }

  void reset() {
    _tier = GlassTier.full;
    _emaMs = 16;
    _slowStreak = 0;
    _fastStreak = 0;
  }
}

/// 全局性能档位监听：挂 SchedulerBinding 帧回调（只做 EMA 运算，
/// 不打日志），档位变化时通知玻璃组件重建。复用与 PerformanceMonitor
/// 相同的帧数据来源，但常驻且零日志。
class GlassPerformanceMonitor extends ChangeNotifier {
  GlassPerformanceMonitor({GlassPerformanceGovernor? governor})
      : _governor = governor ?? GlassPerformanceGovernor();

  final GlassPerformanceGovernor _governor;
  bool _started = false;

  GlassTier get tier => _governor.tier;

  void start() {
    if (_started) return;
    _started = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void _onTimings(List<FrameTiming> timings) {
    var changed = false;
    for (final timing in timings) {
      changed = _governor.addFrame(timing.totalSpan) || changed;
    }
    if (changed) notifyListeners();
  }

  @override
  void dispose() {
    if (_started) {
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
      _started = false;
    }
    super.dispose();
  }
}
