import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cupertino_grid/cupertino_grid.dart';

/// Landing phases: [PinchMorph.begin] stamps each non-start stop's leading
/// empty slots so the pinched photo lands on the column that moves the point
/// under the fingers the least. Under [MorphGridStop.mirrorRows] a partial row flips inside its
/// OCCUPIED slots — the displayed column is row-relative and moves with the
/// phase, so no closed form maps target → phase. A 5-photo gallery pinching
/// 5→16 is the concrete regression: the leftmost-displayed photo departed
/// column 0 and must land column 1, not column 11.
void main() {
  const size = Size(390, 800);

  PinchMorph begin({required int focalIndex, int itemCount = 5}) {
    final morph = PinchMorph()
      ..begin(
        stops: [
          for (final c in [3, 5, 16]) MorphGridStop(c, size.width, spacing: 2, aspect: 1.0, mirrorRows: true),
        ],
        startStop: 1,
        focalIndex: focalIndex,
        focalFraction: const Offset(0.5, 0.5),
        focalPoint: const Offset(195, 400),
        startScroll: 0,
        minScroll: 0,
        trailing: 0,
        itemCount: itemCount,
        origin: 0,
        headerOrigin: 0,
        viewport: size,
        reversed: true,
        phase: 0,
        centerFocal: true,
      );
    addTearDown(morph.dispose);
    return morph;
  }

  test('mirrored partial row keeps the leftmost photo on the left', () {
    // Item 4 displays leftmost at 5 columns (mirrored order) — pinching it
    // to 16 columns must land it on column 1, the column nearest its start
    // column, which a mirrored partial row reaches with phase 1. The old
    // closed form clamped the target by items-after-focal (0) and derived
    // phase 11 — the photo materialised at column 11, mid-screen.
    final morph = begin(focalIndex: 4);
    expect(morph.stops[2].columnOf(4, 5), 1);
  });

  test('mirrored partial row keeps the rightmost photo on the right', () {
    // Item 0 displays rightmost at 5 columns (column 4) — its nearest
    // landing column at 16 is 14, reachable at phase 10. The old form
    // clamped to column 4 and emitted phase 11, landing it on column 15.
    final morph = begin(focalIndex: 0);
    expect(morph.stops[2].columnOf(0, 5), 14);
  });

  test('mirrored partial row keeps a middle photo middle', () {
    // Item 2 sits at column 2 — the nearest landing column at 16 is 8
    // (phase 6), matching the keep-position rule every interior cell obeys.
    final morph = begin(focalIndex: 2);
    expect(morph.stops[2].columnOf(2, 5), 8);
  });

  group('the column a photo lands on depends on where in it the fingers are', () {
    const width = 402.0;
    const count = 4000;
    const ladder = [1, 3, 5, 16];

    /// Pinches [from] columns with the fingers [x] from the left and returns
    /// the column of the photo there, the one it lands on at [to] columns and
    /// how far the pinched point is from the fingers then, in landing cells.
    (int, int, double) pinch(int from, int to, double x) {
      final stops = [for (final c in ladder) MorphGridStop(c, width, spacing: 0, aspect: 1)];
      final start = stops[ladder.indexOf(from)];
      final column = (x / start.tileWidth).floor();
      final photo = 2000 - 2000 % from + column;
      final fraction = x / start.tileWidth - column;
      final morph = PinchMorph()
        ..begin(
          stops: stops,
          startStop: ladder.indexOf(from),
          focalIndex: photo,
          focalFraction: Offset(fraction, 0.5),
          focalPoint: Offset(x, 400),
          startScroll: start.tileTop(photo, 0) - 400,
          minScroll: 0,
          trailing: 0,
          itemCount: count,
          origin: 0,
          headerOrigin: 0,
          viewport: size,
          centerFocal: true,
        );
      addTearDown(morph.dispose);
      final landed = morph.stops[ladder.indexOf(to)];
      final target = landed.columnOf(photo, count);
      return (column, target, (target + fraction) - x / landed.tileWidth);
    }

    // Filmed on iOS Photos on 2027-01-01 with fingers sent from a UI test.
    for (final (from, to, x, column, lands) in [
      (5, 3, 40.0, 0, 0),
      (5, 3, 94.0, 1, 1),
      (5, 3, 147.0, 1, 0),
      (5, 3, 308.0, 3, 1),
      (3, 5, 121.0, 0, 1),
      (3, 5, 201.0, 1, 2),
      (1, 3, 67.0, 0, 0),
      (1, 3, 201.0, 0, 1),
    ]) {
      test('$from to $to columns at $x: column $column lands on $lands, as in iOS Photos', () {
        final (start, landed, _) = pinch(from, to, x);
        expect((start, landed), (column, lands));
      });
    }

    test('the pinched point never ends up more than half a cell from the fingers', () {
      for (final from in ladder) {
        for (final to in ladder.where((columns) => columns != from && columns != 1)) {
          for (var x = 1.0; x < width; x += 2.5) {
            final (_, landed, away) = pinch(from, to, x);
            // The outermost column is the end of the way for a photo at a side.
            final atSide = landed == 0 || landed == to - 1;
            expect(away.abs(), lessThanOrEqualTo(atSide ? 1 : 0.5 + 1e-9), reason: '$from to $to columns at $x');
          }
        }
      }
    });
  });
}
