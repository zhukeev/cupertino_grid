import 'dart:ui' show Offset, Rect, Size;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/zoom_theory/zoom_predictor.dart';

/// The engine (`PinchMorph.frame()`) against the pure-Dart predictor of
/// `doc/zoom_theory.md`, in the opt-in [PinchBandAnchor.focalColumn] mode
/// with the keep-position landing — the configuration whose horizontal law
/// is the theory's section 5.
///
/// Grid: ladder [1, 3, 5, 16], 402×778, spacing 2, square cells, no
/// mirrorRows, 4000 items, the pinch mid-list with the fingers on the
/// photo's centre at mid-screen.
///
/// The predictor is configured to the engine's landing policy: keep-position
/// in BOTH directions (the theory's default remembers the zoom-out layout;
/// the engine under `centerFocalOnCommit` always lands on the nearest
/// column), and no edge stickiness on zoom-out (`edgeKeepsEdge: false` —
/// the engine lands an edge photo on the column whose centre is nearest,
/// e.g. the left edge of 5 on column 1 of 16). A centre tie breaks to the
/// right (`side: 1`), as the engine's `round` does.
///
/// Left out on purpose:
/// * Which photo a slot shows MID-interval and the slot classes (swap,
///   entering, fade…). The engine's reflow window adapts to each interval's
///   density jump (`_reflowWindowFor`) and its image gating runs on
///   destination-screen flags; the predictor uses one fixed window and its
///   own six classes. Only the stops, where both have no window left, are
///   compared item by item.
/// * Overscale past the sparsest stop: the predictor has no stretch.
/// * The release: the predictor has no settle (theory section 10 — on a
///   stop there is nothing left to glide).
void main() {
  const size = Size(402, 778);
  const count = 4000;
  const spacing = 2.0;
  const ladder = [1, 3, 5, 16];
  const fingerY = 389.0;
  const spec = GridSpec(itemCount: count, width: 402, height: 778, gap: 2, ladder: ladder);
  const policy = ZoomPolicy(zoomIn: Landing.keep, zoomOut: Landing.keep, edgeKeepsEdge: false);

  // A mid-list photo resting in [column] of the start stop (phase 0).
  int photoIn(int columns, int column) => 2000 - 2000 % columns + column;

  PinchMorph engine(int start, int column, {PinchBandAnchor anchor = PinchBandAnchor.focalColumn}) {
    final stops = [for (final c in ladder) MorphGridStop(c, size.width, spacing: spacing, aspect: 1)];
    final focal = photoIn(ladder[start], column);
    final scroll = stops[start].tileTop(focal, 0) + stops[start].tileHeight / 2 - fingerY;
    final morph = PinchMorph(style: PinchMorphStyle(bandAnchor: anchor))
      ..begin(
        stops: stops,
        startStop: start,
        focalIndex: focal,
        focalFraction: const Offset(0.5, 0.5),
        focalPoint: Offset(size.width / 2, fingerY),
        startScroll: scroll,
        minScroll: 0,
        trailing: 0,
        itemCount: count,
        origin: 0,
        headerOrigin: 0,
        viewport: size,
        centerFocal: true,
      );
    addTearDown(morph.dispose);
    return morph;
  }

  PinchGesture predictor(int start, int column) {
    final session = ZoomSession(spec, columns: ladder[start], policy: policy);
    final focal = photoIn(ladder[start], column);
    session.show(focal, y: fingerY);
    return session.pinch(item: focal, side: 1);
  }

  Rect focalRect(PinchMorph morph) =>
      morph.frame((_) => false).tiles.firstWhere((tile) => tile.columnOffset == 0 && tile.rowOffset == 0).rect;

  // The engine culls slivers of half a pixel or less (float-noise slack in
  // its tile emitter). A cell is required on both sides only when more than
  // that shows; one resting on the half-pixel line itself may go either way.
  bool clearlyOnScreen(double left, double top, double width) {
    const slack = 0.5 + 1e-6;
    return left + width > slack && left < size.width - slack && top + width > slack && top < size.height - slack;
  }

  void forEveryPinch(void Function(int start, int column, String where) body) {
    for (var start = 0; start < ladder.length; start++) {
      for (var column = 0; column < ladder[start]; column++) {
        body(start, column, 'from ${ladder[start]} col $column');
      }
    }
  }

  test('the landing column at every stop is the one the theory picks', () {
    forEveryPinch((start, column, where) {
      final morph = engine(start, column);
      final gesture = predictor(start, column);
      for (var k = 0; k < ladder.length; k++) {
        final plan = gesture.plans[ladder[k]]!;
        expect(plan.tracked, isTrue, reason: '$where: keep-position keeps the photo under the fingers on ${ladder[k]}');
        expect(
          morph.stops[k].columnOf(morph.focalIndex, count),
          plan.anchorCol,
          reason: '$where: lands on ${ladder[k]}',
        );
      }
    });
  });

  test('the focal slot left, width and mid-list top follow the theory at every level', () {
    forEveryPinch((start, column, where) {
      final morph = engine(start, column);
      final gesture = predictor(start, column);
      for (var i = 0; i <= 48; i++) {
        final level = i / 16;
        morph.set(level: level);
        final rect = focalRect(morph);
        final anchor = gesture.frame(level).anchor;
        expect(rect.width, closeTo(anchor.size, 1e-6), reason: '$where level $level: width');
        expect(rect.left, closeTo(anchor.left, 1e-6), reason: '$where level $level: left');
        expect(rect.top, closeTo(anchor.top, 1e-6), reason: '$where level $level: top');
      }
    });
  });

  test('at every stop the same photos sit in the same cells', () {
    forEveryPinch((start, column, where) {
      final morph = engine(start, column);
      final gesture = predictor(start, column);
      for (var k = 0; k < ladder.length; k++) {
        morph.set(level: k.toDouble());
        final painted = <int, Rect>{
          for (final tile in morph.frame((_) => false).tiles)
            if (tile.opacity > 1e-9) tile.index: tile.rect,
        };
        final predicted = gesture.frame(k.toDouble()).painted;
        final missing = [
          for (final MapEntry(key: item, value: box) in predicted.entries)
            if (!painted.containsKey(item) && clearlyOnScreen(box.left, box.top, box.size)) '$item $box',
        ];
        final extra = [
          for (final MapEntry(key: item, value: rect) in painted.entries)
            if (!predicted.containsKey(item) && clearlyOnScreen(rect.left, rect.top, rect.width)) '$item $rect',
        ];
        expect(missing, isEmpty, reason: '$where at ${ladder[k]}: predicted, not painted');
        expect(extra, isEmpty, reason: '$where at ${ladder[k]}: painted, not predicted');
        for (final MapEntry(key: item, value: box) in predicted.entries) {
          final rect = painted[item];
          if (rect == null) continue;
          expect(
            [rect.left, rect.top, rect.width],
            [closeTo(box.left, 1e-6), closeTo(box.top, 1e-6), closeTo(box.size, 1e-6)],
            reason: '$where at ${ladder[k]}: photo $item',
          );
        }
      }
    });
  });

  test('the default centerScale anchor lets the photo drift: 5 → 16 from column 3', () {
    // Recorded behaviour of the contract mode, not a goal: at level 3 the
    // pinched photo of column 3 sits ~64 pt left of the column it lands on,
    // and the release glides the grid sideways to close that gap.
    final morph = engine(2, 3, anchor: PinchBandAnchor.centerScale);
    final rest = morph.stops[3].tileRect(morph.focalIndex, 0, count).left;
    morph.set(level: 3);
    expect(focalRect(morph).left, closeTo(213.1, 0.05));
    expect(rest, closeTo(277.0, 0.05));
    // The opt-in anchor emits the rest column itself.
    final opted = engine(2, 3)..set(level: 3);
    expect(focalRect(opted).left, closeTo(rest, 1e-9));
  });
}
