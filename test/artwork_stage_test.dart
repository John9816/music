import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:duck_music/core/theme/glass_tier.dart';
import 'package:duck_music/widgets/artwork_stage.dart';

void main() {
  group('resolveArtworkStageParams', () {
    test('full tier returns progressive blur params', () {
      final p = resolveArtworkStageParams(
        tier: GlassTier.full,
        size: const Size(390, 844),
      );
      expect(p, isNotNull);
      expect(p!.blurStart, lessThan(p.blurEnd));
      expect(p.maxRadius, greaterThan(0));
      expect(p.darken, inInclusiveRange(0, 1));
    });

    test('reduced and opaque tiers disable the stage shader', () {
      for (final tier in [GlassTier.reduced, GlassTier.opaque]) {
        expect(
          resolveArtworkStageParams(tier: tier, size: const Size(390, 844)),
          isNull,
        );
      }
    });

    test('tiny size disables the stage shader', () {
      expect(
        resolveArtworkStageParams(tier: GlassTier.full, size: const Size(4, 4)),
        isNull,
      );
    });
  });

  testWidgets('ArtworkStageBlur renders empty on reduced tier', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ArtworkStageBlur(tier: GlassTier.reduced)),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
