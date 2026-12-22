// Halo visibility while customizing (Kiro ruling, Dec 22, 2026 —
// option A): the Halo is always visible above the customize sheet,
// the node banner never occludes it, and the sheet height is capped.
// These tests pin the layout contract lib/main.dart builds from:
// customizeHaloRect + the capped fraction + the compact stage.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lpe/halo_stage.dart';

void main() {
  group('customize layout contract', () {
    // A typical phone in portrait.
    const screen = Size(390, 844);
    const safeTop = 24.0;

    test('sheet is capped below half the screen', () {
      expect(kCustomizeSheetHeightFraction, lessThanOrEqualTo(0.5));
      expect(kCustomizeSheetHeightFraction, greaterThan(0.35),
          reason: 'the sheet still needs room to work in');
    });

    test('Halo rect sits above the sheet and below the banner', () {
      final rect = customizeHaloRect(screen, safeTop);
      final sheetTop = screen.height * (1 - kCustomizeSheetHeightFraction);
      expect(rect.bottom, lessThanOrEqualTo(sheetTop),
          reason: 'sheet can never cover the Halo');
      expect(rect.top, greaterThanOrEqualTo(safeTop + kNodeBannerClearance),
          reason: 'node banner can never sit over the ring');
      expect(rect.left, 0);
      expect(rect.right, screen.width,
          reason: 'front and centre, full width');
    });

    test('Halo rect is large on a typical phone', () {
      final rect = customizeHaloRect(screen, safeTop);
      // The rigged stage is square, so the hero is bounded by the
      // smaller of rect width/height; it must stay big, not a peek.
      final hero = rect.width < rect.height ? rect.width : rect.height;
      expect(hero, greaterThan(300));
    });

    test('contract holds on a short screen', () {
      const short = Size(360, 640);
      final rect = customizeHaloRect(short, 20);
      expect(rect.bottom,
          lessThanOrEqualTo(short.height * (1 - kCustomizeSheetHeightFraction)));
      expect(rect.height, greaterThan(200));
    });
  });

  group('compact stage', () {
    Widget compactStage() => MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 390,
              height: 359,
              child: HaloStage(
                seed: const Color(0xFF6C4DF6),
                handle: '@test',
                signName: 'Aries',
                signGlyph: '♈',
                onColorPicked: (_) {},
                compact: true,
              ),
            ),
          ),
        );

    testWidgets('hero renders centred, chrome hidden', (tester) async {
      await tester.pumpWidget(compactStage());
      await tester.pump(const Duration(milliseconds: 100));
      final hero = find.byKey(const Key('halo_stage_hero'));
      expect(hero, findsOneWidget);
      // No handle / swatch chrome competing for the above-sheet height.
      expect(find.text('@test'), findsNothing);
      expect(find.text('YOUR COLOR'), findsNothing);
      // Centred in its rect.
      final rect = tester.getRect(hero);
      expect(rect.center.dx, closeTo(195, 1));
      expect(rect.center.dy, closeTo(359 / 2, 1));
      expect(rect.bottom, lessThanOrEqualTo(359));
    });

    testWidgets('full stage still shows handle and swatches',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 390,
            height: 700,
            child: HaloStage(
              seed: const Color(0xFF6C4DF6),
              handle: '@test',
              signName: 'Aries',
              signGlyph: '♈',
              onColorPicked: (_) {},
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('halo_stage_hero')), findsOneWidget);
      expect(find.text('@test'), findsOneWidget);
      expect(find.text('YOUR COLOR'), findsOneWidget);
    });
  });
}
