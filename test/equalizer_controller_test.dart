import 'package:flutter/services.dart';
import 'package:duck_music/core/player/equalizer_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Target implements EqualizerTarget {
  bool enabled = false;
  List<double> gains = [];
  @override
  Future<EqualizerBands> parameters() async => const EqualizerBands(
      frequencies: [60, 230, 910, 3600, 14000], minDb: -15, maxDb: 15);
  @override
  Future<void> apply(bool value, List<double> db) async {
    enabled = value;
    gains = List.of(db);
  }
}

void main() {
  test('Android millibel transport maps to real decibels', () {
    expect(AndroidEqualizerTarget.fromNativeGain(1.5), 15);
    expect(AndroidEqualizerTarget.fromNativeGain(-1.5), -15);
    expect(AndroidEqualizerTarget.toNativeGain(-6), -.6);
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('presets reach real effect adapter with headroom and restore on restart',
      () async {
    final target = _Target();
    final eq = EqualizerController(target: target);
    await eq.initialize();
    await eq.selectPreset('bass');
    await eq.setEnabled(true);
    expect(target.enabled, isTrue);
    expect(target.gains.first, greaterThan(target.gains.last));
    expect(target.gains.every((v) => v <= 0 && v >= -15), isTrue);
    final next = EqualizerController(target: _Target());
    await next.initialize();
    expect(next.enabled, isTrue);
    expect(next.preset, 'bass');
    await eq.setEnabled(false);
    expect(target.enabled, isFalse);
    expect(eq.gains, isNot(everyElement(0)));
  });
  test('manual gain clamps, reset flattens and unsupported has no live sliders',
      () async {
    final target = _Target();
    final eq = EqualizerController(target: target);
    await eq.initialize();
    await eq.setGain(0, 999);
    expect(eq.gains.first, 15);
    await eq.selectPreset('flat');
    expect(target.gains, everyElement(0));
    final unsupported = EqualizerController();
    await unsupported.initialize();
    expect(unsupported.available, isFalse);
  });
  test('session equalizer rejects unready sessions and restores on replacement',
      () async {
    int? session;
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SessionEqualizerTarget.channel, (call) async {
      calls.add(call);
      if (call.method == 'parameters') {
        return {
          'frequencies': [60.0, 230.0],
          'minDb': -15.0,
          'maxDb': 15.0
        };
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SessionEqualizerTarget.channel, null));
    final target = SessionEqualizerTarget(() => session);
    await expectLater(target.parameters(), throwsStateError);
    session = 0;
    await expectLater(target.apply(true, [0, 0]), throwsStateError);
    expect(calls, isEmpty);
    session = 123;
    final eq = EqualizerController(target: target);
    await eq.refresh();
    await eq.setGain(0, 6);
    await eq.setEnabled(true);
    calls.clear();
    session = 456;
    await eq.refresh();
    expect(calls.single.method, 'apply');
    expect(calls.single.arguments, {
      'sessionId': 456,
      'enabled': true,
      'gains': [0.0, -6.0],
    });
    expect(eq.error, isNull);
    eq.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(calls.last.method, 'release');
  });

  test('refresh keeps playback independent of unavailable effects', () async {
    final eq = EqualizerController(target: SessionEqualizerTarget(() => null));
    await eq.refresh();
    expect(eq.available, isFalse);
    expect(eq.error, isNotNull);
    eq.dispose();
    await Future<void>.delayed(Duration.zero);
  });
}
