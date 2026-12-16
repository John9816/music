import 'package:duck_music/core/auth/auth_controller.dart';
import 'package:duck_music/core/player/player_controller.dart';
import 'package:duck_music/core/settings/settings_controller.dart';
import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/features/library/library_view.dart';
import 'package:duck_music/features/profile/profile_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Android profile opens the library through one music gateway',
      (tester) async {
    SharedPreferences.setMockInitialValues(const {});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    final settings = SettingsController();
    final player = PlayerController(settings: settings);
    final auth = AuthController();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      player.dispose();
      auth.dispose();
      settings.dispose();
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsController>.value(value: settings),
        ChangeNotifierProvider<PlayerController>.value(value: player),
        ChangeNotifierProvider<AuthController>.value(value: auth),
      ],
      child: MaterialApp(
        theme: AppTheme.byId('dark')
            .data
            .copyWith(platform: TargetPlatform.android),
        home: const ProfileView(embedded: true),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('打开资料库'), 240);
    await Scrollable.ensureVisible(tester.element(find.text('打开资料库')),
        alignment: .5);
    await tester.pumpAndSettle();
    expect(find.text('打开资料库'), findsOneWidget);
    expect(find.text('喜欢的音乐'), findsNothing);
    expect(find.text('打开资料库').hitTestable(), findsOneWidget);
    await tester.tap(find.text('打开资料库').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(LibraryView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
