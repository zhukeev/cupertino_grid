import 'dart:math' as math;
import 'dart:ui';

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a pinch shows past the first and the last row of the list. At the
/// next stop there is nothing there, so the rows of the stop left behind go
/// with the photos that change. They used to stand to the end of the pinch
/// and vanish in one frame, in a list shorter than the screen and in the
/// inset after the last row of any list.
void main() {
  const view = Size(402, 874);
  const origin = 100.0;
  const trailing = 170.0;
  final stops = [
    for (final c in [1, 3, 5, 16]) MorphGridStop(c, view.width, spacing: 2, aspect: 1, mirrorRows: true),
  ];

  /// A pinch on the photo at [part] of a list of [count] from stop [from], as
  /// near to the middle of the screen as the list lets it scroll.
  PinchMorph pinch({required int count, required double part, required int from}) {
    final start = stops[from];
    final focal = (count * part).floor();
    final maxScroll = math.max(0.0, origin + start.rowCount(count) * start.rowStride + 2 + trailing - view.height);
    final scroll = (start.tileTop(focal, origin) + start.tileWidth / 2 - 420).clamp(0.0, maxScroll);
    final rect = start.tileRect(focal, origin, count);
    final morph =
        PinchMorph(
          style: const PinchMorphStyle(
            photoSwapDuration: Duration(milliseconds: 250),
            bandAnchor: PinchBandAnchor.focalColumn,
          ),
        )..begin(
          stops: stops,
          startStop: from,
          focalIndex: focal,
          focalFraction: const Offset(0.5, 0.5),
          focalPoint: Offset(rect.center.dx, rect.center.dy - scroll),
          startScroll: scroll,
          minScroll: 0,
          trailing: trailing,
          itemCount: count,
          origin: origin,
          headerOrigin: 0,
          viewport: view,
          reversed: true,
          centerFocal: true,
        );
    addTearDown(morph.dispose);
    return morph;
  }

  /// The most solid tile of every slot on screen, with the area it paints.
  Map<(int, int), (MorphTile, double)> painted(PinchMorph morph) {
    final frame = morph.frame((_) => false);
    final clip = Rect.fromLTRB(0, frame.clipTop, view.width, frame.clipBottom);
    final slots = <(int, int), (MorphTile, double)>{};
    for (final tile in frame.tiles) {
      final area = tile.rect.intersect(clip);
      if (area.width <= 0.5 || area.height <= 0.5) continue;
      final slot = (tile.columnOffset, tile.rowOffset);
      if (tile.opacity < (slots[slot]?.$1.opacity ?? 0)) continue;
      slots[slot] = (tile, area.width * area.height / (view.width * view.height));
    }
    return slots;
  }

  for (final (from, to) in [(2, 3), (3, 2), (1, 2), (2, 1)]) {
    final name = '${stops[from].columns}->${stops[to].columns}';
    test('$name: no rows come or go in one frame at the ends of the list', () {
      for (final count in [60, 150, 383, 500, 900, 3000]) {
        for (final part in [0.02, 0.3, 0.44, 0.7, 0.98]) {
          final morph = pinch(count: count, part: part, from: from);
          double? last;
          for (var i = 1; i <= 200; i++) {
            final travel = i / 200;
            final swap = ((travel - 0.4) / 0.25).clamp(0.0, 1.0);
            morph
              ..set(level: from + (to - from) * travel)
              ..timedSwap = to > from ? swap : 1 - swap;
            final covered = painted(morph).values.fold(0.0, (sum, slot) => sum + slot.$1.opacity * slot.$2);
            if (last != null) {
              expect((covered - last).abs(), lessThan(0.04), reason: '$count photos, pinched at $part, travel $travel');
            }
            last = covered;
          }
        }
      }
    });
  }

  test('a list shorter than the screen at 16 columns has nothing past its ends once the photos have changed', () {
    for (final part in [0.02, 0.3, 0.44, 0.7, 0.98]) {
      final morph = pinch(count: 383, part: part, from: 2);
      final dense = morph.stops[3];
      final focal = (383 * part).floor();
      for (final travel in [0.7, 0.85, 0.99]) {
        morph
          ..set(level: 2 + travel)
          ..timedSwap = 1;
        for (final MapEntry(key: (_, row), value: (tile, _)) in painted(morph).entries) {
          if (tile.opacity < 0.01) continue;
          final inList = dense.rowOf(focal) + row;
          expect(inList, inInclusiveRange(0, dense.rowOf(382)), reason: 'pinched at $part, travel $travel');
        }
      }
    }
  });
}
