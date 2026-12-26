import 'dart:ui' show Offset, Size;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter/rendering.dart' show OpacityLayer;
import 'package:flutter/widgets.dart' show Color, ColoredBox;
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
  });
}
