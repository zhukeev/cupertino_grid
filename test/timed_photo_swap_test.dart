import 'dart:ui' show Offset, Size;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter/rendering.dart' show OpacityLayer;
import 'package:flutter/widgets.dart' show Color, ColoredBox, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

/// [PinchMorphStyle.photoSwapDuration]: the photo swap runs on time, the
/// geometry stays on the fingers.
void main() {
  group('PinchMorph.timedSwap', () {
    const size = Size(402, 778);
    const count = 4000;
    const ladder = [1, 3, 5, 16];

    PinchMorph begin(int start) {
      final stops = [for (final c in ladder) MorphGridStop(c, size.width, spacing: 2, aspect: 1)];
      const focal = 2000;
      final morph = PinchMorph()
        ..begin(
          stops: stops,
          startStop: start,
          focalIndex: focal,
          focalFraction: const Offset(0.5, 0.5),
          focalPoint: Offset(size.width / 2, size.height / 2),
          startScroll: stops[start].tileTop(focal, 0) + stops[start].tileHeight / 2 - size.height / 2,
          minScroll: 0,
          trailing: 0,
          itemCount: count,
          origin: 0,
          headerOrigin: 0,
          viewport: size,
        );
      addTearDown(morph.dispose);
      return morph;
    }

    /// The photos a frame shows, by slot, with what covers them left out.
    Map<(int, int), int> shown(PinchMorph morph) => {
      for (final tile in morph.frame((_) => false).tiles)
        if (tile.opacity > 0.999) (tile.columnOffset, tile.rowOffset): tile.index,
    };

    test('a stop shows its own photos whatever the swap says', () {
      for (final (start, end) in [(1, 2), (2, 1), (2, 3), (3, 2)]) {
        for (final stop in [start, end]) {
          final morph = begin(start)..set(level: stop.toDouble());
          final expected = shown(morph);
          for (final swap in [0.0, 0.5, 1.0]) {
            morph.timedSwap = swap;
            expect(shown(morph), expected, reason: '$start -> $end at $stop, swap $swap');
          }
        }
      }
    });

    test('the swap sets the blend and leaves the cells where they are', () {
      for (final (start, level) in [(1, 1.5), (2, 1.5)]) {
        final morph = begin(start)..set(level: level);
        final rects = {for (final t in morph.frame((_) => false).tiles) (t.columnOffset, t.rowOffset): t.rect};
        morph.timedSwap = 0.25;
        final tiles = morph.frame((_) => false).tiles;
        for (final tile in tiles) {
          expect(tile.rect, rects[(tile.columnOffset, tile.rowOffset)]);
        }
        final blended = tiles.where((t) => t.opacity > 0.001 && t.opacity < 0.999).map((t) => t.opacity).toSet();
        expect(blended, {start == 1 ? 0.25 : 0.75});
      }
    });
  });

  group('CupertinoGrid', () {
    /// Holds a pinch just past the middle between 3 and 5 columns and
    /// returns how many tiles are half transparent.
    Future<int> heldBlends(WidgetTester tester, Duration swap) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CupertinoGrid(
              itemCount: 200,
              columnCounts: const [1, 3, 5],
              initialColumns: 3,
              style: PinchMorphStyle(photoSwapDuration: swap),
              itemBuilder: (context, index, targetSize) => const ColoredBox(color: Color(0xFF2266AA)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final f1 = await tester.createGesture();
      final f2 = await tester.createGesture();
      await f1.down(const Offset(140, 400));
      await f2.down(const Offset(260, 400));
      await tester.pump();
      await f1.moveTo(const Offset(154.6, 400));
      await f2.moveTo(const Offset(245.4, 400));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final blends = tester.layers.whereType<OpacityLayer>().where((l) => l.alpha! > 0 && l.alpha! < 255).length;
      await f1.up();
      await f2.up();
      await tester.pumpAndSettle();
      return blends;
    }

    testWidgets('fingers held at the middle hold a blend by default', (tester) async {
      expect(await heldBlends(tester, Duration.zero), greaterThan(0));
    });

    testWidgets('a timed swap finishes under held fingers', (tester) async {
      expect(await heldBlends(tester, const Duration(milliseconds: 200)), 0);
    });

    /// Blended tiles in the frame on screen.
    int blends(WidgetTester tester) =>
        tester.layers.whereType<OpacityLayer>().where((l) => l.alpha! > 0 && l.alpha! < 255).length;

    /// Starts a pinch on 5 columns and returns what moves both fingers to a
    /// share of their first spread and lets 16 ms frames pass, reporting the
    /// most blended tiles seen on the way, and what lifts them.
    Future<(Future<int> Function(double scale, int frames), Future<void> Function())> pinchFrom5(
      WidgetTester tester,
      PinchMorphStyle style,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CupertinoGrid(
              itemCount: 3000,
              columnCounts: const [3, 5, 16],
              initialColumns: 5,
              style: style,
              itemBuilder: (context, index, targetSize) => const ColoredBox(color: Color(0xFF2266AA)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final f1 = await tester.startGesture(const Offset(300, 300));
      final f2 = await tester.startGesture(const Offset(500, 300));
      await tester.pump();
      var from = 1.0;
      Future<int> to(double scale, int frames) async {
        var most = 0;
        for (var i = 1; i <= frames; i++) {
          final x = 100 * (from + (scale - from) * (i / 5).clamp(0, 1));
          await f1.moveTo(Offset(400 - x, 300));
          await f2.moveTo(Offset(400 + x, 300));
          await tester.pump(const Duration(milliseconds: 16));
          final now = blends(tester);
          if (now > most) most = now;
        }
        from = scale;
        return most;
      }

      return (
        to,
        () async {
          await f1.up();
          await f2.up();
        },
      );
    }

    const early = PinchMorphStyle(
      photoSwapDuration: Duration(milliseconds: 300),
      photoSwapStart: 0.1,
      photoSwapStartIn: 0.3,
    );

    // From 5 columns to 16 a stop is ln(3.3) of spread: 0.8 is about a fifth
    // of the way, where the cells have not begun to slide.
    testWidgets('the photos wait for the slide without a start of their own', (tester) async {
      final (to, lift) = await pinchFrom5(
        tester,
        const PinchMorphStyle(photoSwapDuration: Duration(milliseconds: 300)),
      );
      expect(await to(0.8, 40), 0);
      await lift();
      await tester.pumpAndSettle();
    });

    testWidgets('photoSwapStart changes them early, and they finish under held fingers', (tester) async {
      final (to, lift) = await pinchFrom5(tester, early);
      expect(await to(0.8, 40), greaterThan(0));
      expect(blends(tester), 0);
      await lift();
      await tester.pumpAndSettle();
    });

    testWidgets('fingers that turn back take the photos back before the start is reached again', (tester) async {
      // Back from 0.7 to 0.75 is still well past the start, at about 0.89.
      for (final (release, returns) in [(PinchRelease.nearest, false), (PinchRelease.heading, true)]) {
        final (to, lift) = await pinchFrom5(
          tester,
          PinchMorphStyle(
            photoSwapDuration: early.photoSwapDuration,
            photoSwapStart: early.photoSwapStart,
            release: release,
          ),
        );
        expect(await to(0.7, 40), greaterThan(0), reason: '$release');
        expect(blends(tester), 0, reason: '$release');
        expect(await to(0.75, 40) > 0, returns, reason: '$release');
        await lift();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a long swap speeds up once the fingers lift', (tester) async {
      final (to, lift) = await pinchFrom5(
        tester,
        const PinchMorphStyle(
          photoSwapDuration: Duration(seconds: 4),
          photoSwapStart: 0.1,
          release: PinchRelease.heading,
        ),
      );
      expect(await to(0.8, 20), greaterThan(0));
      await lift();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(blends(tester), greaterThan(0));
      // No tile is left blended when the landed grid takes over.
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(blends(tester), 0);
      await tester.pumpAndSettle();
    });
  });
}
