import 'dart:ui' as ui;

import 'package:duck_music/core/theme/app_theme.dart';
import 'package:duck_music/widgets/glass.dart';
import 'package:duck_music/widgets/music_page_background.dart';
import 'package:duck_music/widgets/sticky_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final dark in [false, true]) {
    for (final size in [const Size(390, 844), const Size(844, 390)]) {
      testWidgets('Android status band joins page background dark=$dark $size',
          (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final controller = ScrollController();
        addTearDown(controller.dispose);
        const capture = ValueKey('page-status-continuity');
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.forAccent('inkBlue', dark: dark).data.copyWith(
                platform: TargetPlatform.android,
              ),
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              padding: const EdgeInsets.only(top: 44),
              viewPadding: const EdgeInsets.only(top: 44),
            ),
            child: RepaintBoundary(
              key: capture,
              child: MusicPageBackground(
                child: Stack(children: [
                  ListView(
                    controller: controller,
                    padding: EdgeInsets.zero,
                    children: [
                      const GPageHeader(title: '探索'),
                      for (var i = 0; i < 30; i++)
                        const SizedBox(
                            height: 60, child: ColoredBox(color: Colors.red)),
                    ],
                  ),
                  Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child:
                          GStickyTopBar(controller: controller, title: '探索')),
                ]),
              ),
            ),
          ),
        ));
        for (final offset in [0.0, 160.0]) {
          controller.jumpTo(offset);
          await tester.pumpAndSettle();
          final boundary =
              tester.renderObject<RenderRepaintBoundary>(find.byKey(capture));
          final pixels = await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 1);
            final bytes =
                (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
            Color at(int x, int y) {
              final index = (y * image.width + x) * 4;
              return Color.fromARGB(
                  bytes.getUint8(index + 3),
                  bytes.getUint8(index),
                  bytes.getUint8(index + 1),
                  bytes.getUint8(index + 2));
            }

            final result = [
              at(4, 20),
              at(4, 43),
              at(4, 44),
              at(4, 54),
              at(image.width - 5, 43),
              at(image.width - 5, 44)
            ];
            image.dispose();
            return result;
          });
          final samples = pixels!;
          void expectContinuous(Color a, Color b) {
            for (final channels in [(a.r, b.r), (a.g, b.g), (a.b, b.b)]) {
              final delta =
                  ((channels.$1 * 255).round() - (channels.$2 * 255).round())
                      .abs();
              expect(delta, lessThanOrEqualTo(2));
            }
          }

          if (offset == 0) {
            for (final pixel in samples.skip(1)) {
              expectContinuous(pixel, samples.first);
            }
          } else {
            // The tint changes vertically, but has no seam at the system inset.
            expectContinuous(samples[1], samples[2]);
            expectContinuous(samples[4], samples[5]);
            expectContinuous(samples[1], samples[4]);
            for (final pixel in [samples.first, samples[3]]) {
              expect(pixel.r, greaterThan(pixel.b));
            }
          }
          expect(tester.getTopLeft(find.text('探索').last).dy,
              greaterThanOrEqualTo(44));
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
