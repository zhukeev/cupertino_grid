import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';

/// [PinchBandAnchor.focalColumn] — the opt-in horizontal anchor.
///
/// While the fingers are down the pinched photo's left edge is linear in
/// the cell width between its REST lefts on the two stops around the
/// current cell size. The default ([PinchBandAnchor.centerScale], the
/// AGENTS.md contract) is untouched: every test here either switches the
/// mode on or proves a case where both modes emit the same frame.
void main() {
  const size = Size(402, 778);
  const count = 4000;
  const spacing = 2.0;
  const ladder = [1, 3, 5, 16];
  const fingerY = 389.0;

  List<MorphGridStop> stops({bool mirrored = false}) => [
    for (final c in ladder) MorphGridStop(c, size.width, spacing: spacing, aspect: 1, mirrorRows: mirrored),
  ];

  // A mid-list photo resting in [column] of the start stop (phase 0).
  int photoIn(int columns, int column) => 2000 - 2000 % columns + column;

  PinchMorph begin(
    int start,
    int column, {
    PinchBandAnchor anchor = PinchBandAnchor.focalColumn,
    bool centerFocal = true,
    bool reversed = false,
    bool mirrored = false,
    List<MorphGridStop>? ladderStops,
  }) {
    final s = ladderStops ?? stops(mirrored: mirrored);
    final focal = photoIn(s[start].columns, column);
    // The finger rests on the photo's centre, mid-screen: mirrored space
    // and real space then share one scroll offset.
    final scroll = s[start].tileTop(focal, 0) + s[start].tileHeight / 2 - fingerY;
    final morph = PinchMorph(style: PinchMorphStyle(bandAnchor: anchor))
      ..begin(
        stops: s,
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
        reversed: reversed,
        centerFocal: centerFocal,
      );
    addTearDown(morph.dispose);
    return morph;
  }

  MorphFrame frameOf(PinchMorph morph) => morph.frame((_) => false);

  Rect focalRect(PinchMorph morph) =>
      frameOf(morph).tiles.firstWhere((tile) => tile.columnOffset == 0 && tile.rowOffset == 0).rect;

  double restLeft(PinchMorph morph, int stop) => morph.stops[stop].tileRect(morph.focalIndex, 0, count).left;

  void expectSameFrame(MorphFrame actual, MorphFrame expected, String where) {
    expect(actual.tiles.length, expected.tiles.length, reason: '$where: tile count');
    for (var i = 0; i < expected.tiles.length; i++) {
      final a = actual.tiles[i];
      final e = expected.tiles[i];
      expect(
        (a.index, a.columnOffset, a.rowOffset, a.arriving, a.onNextScreen, a.targetSize),
        (e.index, e.columnOffset, e.rowOffset, e.arriving, e.onNextScreen, e.targetSize),
        reason: '$where: tile $i identity',
      );
      expect(a.opacity, closeTo(e.opacity, 1e-9), reason: '$where: tile $i opacity');
      for (final (got, want) in [
        (a.rect.left, e.rect.left),
        (a.rect.top, e.rect.top),
        (a.rect.width, e.rect.width),
        (a.rect.height, e.rect.height),
      ]) {
        expect(got, closeTo(want, 1e-9), reason: '$where: tile $i rect ${a.rect} vs ${e.rect}');
      }
    }
  }

  test('the default style keeps the contract anchor', () {
    expect(const PinchMorphStyle().bandAnchor, PinchBandAnchor.centerScale);
  });

  test('at every stop the photo sits on its rest column and the release has no glide left', () {
    for (final mirrored in [false, true]) {
      for (final reversed in [false, true]) {
        for (var start = 0; start < ladder.length; start++) {
          for (var column = 0; column < ladder[start]; column++) {
            for (var stop = 0; stop < ladder.length; stop++) {
              final morph = begin(start, column, reversed: reversed, mirrored: mirrored);
              final where = 'mirrored=$mirrored reversed=$reversed ${ladder[start]} col $column at ${ladder[stop]}';
              final rest = restLeft(morph, stop);
              morph.set(level: stop.toDouble());
              expect(focalRect(morph).left, closeTo(rest, 1e-9), reason: '$where: fingers down');
              // The release from exactly this stop: the pin runs 1 → 0 and
              // the band must not move sideways at all.
              morph.settleStop = stop;
              for (final pin in [0.75, 0.5, 0.25, 0.0]) {
                morph.set(pin: pin);
                expect(focalRect(morph).left, closeTo(rest, 1e-9), reason: '$where: pin $pin');
              }
            }
          }
        }
      }
    }
  });

  test('photos that land on their bezel or on the centre column move exactly as under centerScale', () {
    // (start stop, start column, first level, last level). A bezel photo
    // keeps its bezel on every zoom-in and on 3 → 5; zooming out to 16 the
    // landing rule itself moves it one or two columns inboard (nearest
    // column centre), so those levels are not the same motion and are
    // left out. A centre photo stays on a centre column while the stop
    // has one — the odd stops 1, 3 and 5.
    const cases = [
      (1, 0, 0.0, 2.0),
      (1, 2, 0.0, 2.0),
      (2, 0, 0.0, 2.0),
      (2, 4, 0.0, 2.0),
      (3, 0, 0.0, 3.0),
      (3, 15, 0.0, 3.0),
      (0, 0, 0.0, 2.0),
      (1, 1, 0.0, 2.0),
      (2, 2, 0.0, 2.0),
    ];
    for (final (start, column, first, last) in cases) {
      final opted = begin(start, column);
      final contract = begin(start, column, anchor: PinchBandAnchor.centerScale);
      for (var level = first; level <= last + 1e-9; level += 0.0625) {
        opted.set(level: level);
        contract.set(level: level);
        expectSameFrame(frameOf(opted), frameOf(contract), '${ladder[start]} col $column level $level');
      }
      // Stretched past the sparsest stop.
      for (final overscale in [1.2, 1.6]) {
        opted.set(level: 0, overscale: overscale);
        contract.set(level: 0, overscale: overscale);
        expectSameFrame(frameOf(opted), frameOf(contract), '${ladder[start]} col $column overscale $overscale');
      }
    }
  });

  test('the band stays one rigid lattice and covers the screen from bezel to bezel', () {
    for (var start = 0; start < ladder.length; start++) {
      for (var column = 0; column < ladder[start]; column++) {
        final morph = begin(start, column);
        final samples = [for (var i = 0; i <= 60; i++) (i / 20, 1.0), (0.0, 1.3)];
        for (final (level, overscale) in samples) {
          morph.set(level: level, overscale: overscale);
          final tiles = frameOf(morph).tiles;
          final where = '${ladder[start]} col $column level $level overscale $overscale';
          final width = tiles.first.rect.width;
          final origin = tiles.first.rect.left - tiles.first.columnOffset * (width + spacing);
          final painted = <int, double>{};
          for (final tile in tiles) {
            expect(tile.rect.width, closeTo(width, 1e-9), reason: '$where: one cell size');
            expect(
              tile.rect.left - tile.columnOffset * (width + spacing),
              closeTo(origin, 1e-6),
              reason: '$where: tile ${tile.index} rides its own column shift',
            );
            if (tile.rowOffset == 0) {
              painted[tile.columnOffset] = math.max(painted[tile.columnOffset] ?? 0, tile.opacity);
            }
          }
          // The pinched row: solid cells in an unbroken run that reaches
          // both bezels (the rest grid's own margin is `spacing`).
          final offsets = painted.keys.toList()..sort();
          final left = origin + offsets.first * (width + spacing);
          final right = origin + offsets.last * (width + spacing) + width;
          expect(left, lessThanOrEqualTo(spacing + 1e-6), reason: '$where: bare strip at the left bezel');
          expect(right, greaterThanOrEqualTo(size.width - spacing - 1e-6), reason: '$where: bare strip at the right');
          expect(offsets.last - offsets.first + 1, offsets.length, reason: '$where: a cell is missing in the row');
          for (final offset in offsets) {
            final onScreen =
                origin + offset * (width + spacing) + width > 0.5 &&
                origin + offset * (width + spacing) < size.width - 0.5;
            if (onScreen) expect(painted[offset], closeTo(1, 1e-9), reason: '$where: cell $offset is not solid');
          }
        }
      }
    }
  });

  test('the anchor is continuous across every stop and into the stretch past the sparsest one', () {
    // Keep-position landings overlap the cell they came from, so the left
    // edge can never travel faster than `w / (w − w′)` per point of cell
    // growth on an interval — a jump at a stop would break that bound by
    // orders of magnitude.
    final s = stops();
    var bound = 0.0;
    for (var k = 0; k < s.length - 1; k++) {
      bound = math.max(bound, s[k].tileWidth / (s[k].tileWidth - s[k + 1].tileWidth));
    }
    for (var start = 0; start < ladder.length; start++) {
      for (var column = 0; column < ladder[start]; column++) {
        final morph = begin(start, column);
        Rect? previous;
        for (var i = 0; i <= 600; i++) {
          morph.set(level: i / 200);
          final rect = focalRect(morph);
          if (previous != null) {
            expect(
              (rect.left - previous.left).abs(),
              lessThanOrEqualTo(bound * (rect.width - previous.width).abs() + 1e-9),
              reason: '${ladder[start]} col $column: jump at level ${i / 200}',
            );
          }
          previous = rect;
        }
        // Past the sparsest stop the first interval's line simply
        // continues — same fixed point, no kink at overscale 1.
        final wide = s[0].tileWidth;
        final slope = (restLeft(morph, 0) - restLeft(morph, 1)) / (wide - s[1].tileWidth);
        for (final overscale in [1.0, 1.001, 1.25, 1.6]) {
          morph.set(level: 0, overscale: overscale);
          expect(
            focalRect(morph).left,
            closeTo(restLeft(morph, 0) + slope * wide * (overscale - 1), 1e-9),
            reason: '${ladder[start]} col $column: overscale $overscale',
          );
        }
      }
    }
  });

  test('the pinched photo stays over the cell the fingers landed on', () {
    for (var start = 0; start < ladder.length; start++) {
      for (var column = 0; column < ladder[start]; column++) {
        final morph = begin(start, column);
        final landed = morph.stops[start].tileRect(morph.focalIndex, 0, count);
        for (var i = 0; i <= 300; i++) {
          morph.set(level: i / 100);
          final rect = focalRect(morph);
          expect(
            rect.left < landed.right - 1e-6 && rect.right > landed.left + 1e-6,
            isTrue,
            reason:
                '${ladder[start]} col $column level ${i / 100}: photo at ${rect.left}..${rect.right} '
                'left the fingers at ${landed.left}..${landed.right}',
          );
        }
      }
    }
  });

  test('without the keep-position landing the mode is centerScale', () {
    for (final (start, column) in [(2, 1), (2, 3), (3, 11), (1, 0)]) {
      final opted = begin(start, column, centerFocal: false);
      final contract = begin(start, column, anchor: PinchBandAnchor.centerScale, centerFocal: false);
      for (var level = 0.0; level <= 3.0; level += 0.125) {
        opted.set(level: level);
        contract.set(level: level);
        expectSameFrame(frameOf(opted), frameOf(contract), '${ladder[start]} col $column level $level');
      }
    }
  });

  test('a one-stop ladder has no interval to ride and keeps the contract anchor', () {
    final single = [MorphGridStop(3, size.width, spacing: spacing, aspect: 1)];
    for (final column in [0, 1, 2]) {
      final opted = begin(0, column, ladderStops: single);
      final contract = begin(0, column, anchor: PinchBandAnchor.centerScale, ladderStops: single);
      for (final overscale in [1.0, 1.2, 1.6]) {
        opted.set(overscale: overscale);
        contract.set(overscale: overscale);
        expectSameFrame(frameOf(opted), frameOf(contract), 'col $column overscale $overscale');
      }
    }
  });
}
