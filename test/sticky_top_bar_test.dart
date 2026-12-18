import 'dart:ui' as ui;

import 'package:duck_music/widgets/sticky_top_bar.dart';
import 'package:duck_music/widgets/glass.dart';
import 'package:duck_music/widgets/system_chrome.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// 顶部从「滚动内容里的大标题」过渡到「固定的居中标题」，靠的是同一个滚动
/// 进度驱动三条曲线。这里锁定三件事：进度为 0 时完全透明且不吃手势、进度到顶
/// 时标题完全显形、底色 alpha 单调递增。
void main() {
  testWidgets('hidden sticky actions cannot receive focus or duplicate labels',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          ListView.builder(
            controller: controller,
            itemCount: 40,
            itemBuilder: (_, i) => SizedBox(height: 60, child: Text('$i')),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: GStickyTopBar(
              controller: controller,
              title: '探索',
              actions: [
                GToolbarButton(
                  icon: Icons.search,
                  tooltip: '搜索',
                  onTap: () => taps++,
                )
              ],
            ),
          ),
        ]),
      ),
    ));
    expect(find.byTooltip('搜索'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(taps, 0);
    controller.jumpTo(160);
    await tester.pumpAndSettle();
    expect(find.byTooltip('搜索'), findsOneWidget);
    await tester.tap(find.byTooltip('搜索'));
    expect(taps, 1);
    controller.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.byTooltip('搜索'), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets(
        'Android status bar and header share the scroll backdrop dark=$dark',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      const capture = ValueKey('status-band-capture');
      final background = dark ? DarkPalette.background : Colors.white;
      final headerBackground = dark ? DarkPalette.surface : background;
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(
          platform: TargetPlatform.android,
          brightness: dark ? Brightness.dark : Brightness.light,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: dark ? Brightness.dark : Brightness.light,
          ).copyWith(
            surface: headerBackground,
            surfaceContainerLowest: background,
          ),
        ),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            padding: EdgeInsets.only(top: 44),
            viewPadding: EdgeInsets.only(top: 44),
          ),
          child: RepaintBoundary(
            key: capture,
            child: Stack(children: [
              ListView.builder(
                controller: controller,
                padding: EdgeInsets.zero,
                itemCount: 50,
                itemBuilder: (_, i) => const SizedBox(
                  height: 60,
                  child: ColoredBox(color: Colors.red),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: GStickyTopBar(controller: controller, title: '探索'),
              ),
            ]),
          ),
        ),
      ));
      for (final offset in [0.0, 12.0, 60.0, 160.0]) {
        controller.jumpTo(offset);
        await tester.pump();
        final boundary =
            tester.renderObject<RenderRepaintBoundary>(find.byKey(capture));
        final pixels = await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes =
              (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          Color pixelAt(int y) {
            final index = (y * image.width + 100) * 4;
            return Color.fromARGB(
              bytes.getUint8(index + 3),
              bytes.getUint8(index),
              bytes.getUint8(index + 1),
              bytes.getUint8(index + 2),
            );
          }

          final pixels = (pixelAt(20), pixelAt(52));
          image.dispose();
          return pixels;
        });
        final (status, toolbar) = pixels!;
        final luminance = status.computeLuminance();
        final contrast =
            dark ? 1.05 / (luminance + .05) : (luminance + .05) / .05;
        expect(contrast, greaterThanOrEqualTo(4.5));
        if (offset <= 12) expect(status, headerBackground);
        if (offset == 160) {
          for (final pixel in [status, toolbar]) {
            expect(pixel.r, greaterThan(pixel.b),
                reason: 'Scrolling red artwork tints both parts of the header.');
            final luminance = pixel.computeLuminance();
            expect(dark ? 1.05 / (luminance + .05) : (luminance + .05) / .05,
                greaterThanOrEqualTo(4.5));
          }
        }
      }
      expect(tester.getTopLeft(find.text('探索')).dy, greaterThanOrEqualTo(44));
      expect(tester.takeException(), isNull);
    });
  }

  Widget harness(ScrollController controller) {
    return MaterialApp(
      theme: ThemeData(platform: TargetPlatform.iOS),
      home: Scaffold(
        body: Stack(
          children: [
            ListView.builder(
              controller: controller,
              itemCount: 60,
              itemBuilder: (_, i) => SizedBox(height: 60, child: Text('row$i')),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: GStickyTopBar(
                controller: controller,
                title: '探索',
                fadeStart: 20,
                fadeEnd: 100,
              ),
            ),
          ],
        ),
      ),
    );
  }

  double titleOpacity(WidgetTester tester) =>
      tester.widget<Opacity>(find.byKey(gStickyTopBarTitleKey)).opacity;

  double fillAlpha(WidgetTester tester) {
    final bar = tester.widget<Container>(find.byKey(gStickyTopBarFillKey));
    return (bar.decoration! as BoxDecoration).color!.a;
  }

  testWidgets('滚动进度驱动标题淡入与底色 alpha', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(harness(controller));
    await tester.pump();
    // 首帧布局可能带着非零的滚动位置，先归零再测起点。
    controller.jumpTo(0);
    await tester.pump();

    // fadeStart 之前：底色全透，标题还没有进入树里。
    expect(controller.offset, 0);
    expect(find.byKey(gStickyTopBarTitleKey), findsNothing);
    expect(fillAlpha(tester), 0);

    // 走到 fadeStart 与 fadeEnd 之间：底色已经起来，但还没到标题的淡入阈值。
    controller.jumpTo(30);
    await tester.pump();
    final midFill = fillAlpha(tester);
    expect(midFill, greaterThan(0));
    expect(midFill, lessThan(1));
    expect(find.byKey(gStickyTopBarTitleKey), findsNothing);

    // fadeEnd 之后：完全变实，标题显形。
    controller.jumpTo(100);
    await tester.pump();
    expect(fillAlpha(tester), greaterThan(midFill));
    expect(titleOpacity(tester), closeTo(1, 1e-6));

    // 继续往下滚不再变化，避免 overscroll 把 alpha 推出区间。
    controller.jumpTo(240);
    await tester.pump();
    expect(fillAlpha(tester), lessThanOrEqualTo(1));
    expect(titleOpacity(tester), closeTo(1, 1e-6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('进度为 0 时不参与命中测试，顶部手势照常落到列表', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(harness(controller));

    await tester.drag(find.text('row0'), const Offset(0, -120));
    await tester.pump();

    expect(controller.offset, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('控制器未挂载时不抛异常', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Stack(
        children: [
          const SizedBox.expand(),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: GStickyTopBar(controller: controller, title: '探索'),
          ),
        ],
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.byKey(gStickyTopBarTitleKey), findsNothing);
  });

  testWidgets('状态栏图标跟随底色明暗', (tester) async {
    SystemUiOverlayStyle? onDark;
    SystemUiOverlayStyle? onLight;

    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        // 明确给出底色，不依赖各版本 ThemeData 的默认 surface 取值。
        onDark =
            systemOverlayStyleFor(context, background: const Color(0xFF0A0A0B));
        onLight =
            systemOverlayStyleFor(context, background: const Color(0xFFF7F8FA));
        return const SizedBox.shrink();
      }),
    ));

    // 深色底配白图标，浅色底配黑图标；iOS 的语义相反。
    expect(onDark!.statusBarIconBrightness, Brightness.light);
    expect(onDark!.statusBarBrightness, Brightness.dark);
    expect(onLight!.statusBarIconBrightness, Brightness.dark);
    expect(onLight!.statusBarBrightness, Brightness.light);
    expect(onDark!.statusBarColor, Colors.transparent);
    expect(onDark!.systemNavigationBarContrastEnforced, false);
  });
}
