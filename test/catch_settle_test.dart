import 'dart:ui' show Offset, Rect, Size;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter/widgets.dart' show ColoredBox, Color, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

/// A pinch landing while the release glide runs takes the grid over in the
/// pose it is in (AGENTS.md, "Catching the release glide").
void main() {
  group('PinchMorph.catchSettle', () {
    const size = Size(402, 778);
    const count = 4000;
    const fingerY = 389.0;
    const ladder = [1, 3, 5, 16];

    /// A 3-column pinch on [focal], released at level 1.6 towards 5 columns
    /// and glided part of the way there.
    PinchMorph midGlide({required int focal, required double origin, required bool reversed}) {
      final stops = [for (final c in ladder) MorphGridStop(c, size.width, spacing: 2, aspect: 1)];
      final centred = stops[1].tileTop(focal, origin) + stops[1].tileHeight / 2 - fingerY;
      final scroll = centred < 0 ? 0.0 : centred;
      final top = stops[1].tileTop(focal, origin) - scroll;
      final finger = top + stops[1].tileHeight / 2;
      final morph = PinchMorph()
        ..begin(
          stops: stops,
          startStop: 1,
          focalIndex: focal,
          focalFraction: const Offset(0.5, 0.5),
          focalPoint: Offset(size.width / 2, reversed ? size.height - finger : finger),
          startScroll: scroll,
          minScroll: 0,
          trailing: 0,
          itemCount: count,
          origin: origin,
          headerOrigin: 0,
          viewport: size,
          reversed: reversed,
          centerFocal: true,
        );
      addTearDown(morph.dispose);
      morph.set(level: 1.6);
      morph.frame((_) => false);
      morph.settleStop = 2;
      for (final p in [0.2, 0.4, 0.6]) {
        morph.set(level: 1.6 + 0.4 * p, pin: 1 - p);
        morph.frame((_) => false);
      }
      return morph;
    }

    Rect focalRect(PinchMorph morph) =>
        morph.frame((_) => false).tiles.firstWhere((t) => t.columnOffset == 0 && t.rowOffset == 0).rect;

    void expectRect(Rect actual, Rect expected, String where) {
      expect(actual.left, closeTo(expected.left, 1e-6), reason: '$where: left');
      expect(actual.top, closeTo(expected.top, 1e-6), reason: '$where: top');
      expect(actual.width, closeTo(expected.width, 1e-6), reason: '$where: width');
      expect(actual.height, closeTo(expected.height, 1e-6), reason: '$where: height');
    }

    final cases = [
      for (final reversed in [false, true])
        for (final (focal, origin) in [(1999, 0.0), (2000, 0.0), (2001, 0.0), (4, 120.0)])
          (focal: focal, origin: origin, reversed: reversed),
    ];

    for (final c in cases) {
      test('the frame does not move at the catch: $c', () {
        final morph = midGlide(focal: c.focal, origin: c.origin, reversed: c.reversed);
        final before = morph.frame((_) => false);
        morph.catchSettle();
        final after = morph.frame((_) => false);

        expect(morph.pin, 1);
        expect(after.clipTop, closeTo(before.clipTop, 1e-6));
        expect(after.clipBottom, closeTo(before.clipBottom, 1e-6));
        expect(after.headerTop, closeTo(before.headerTop, 1e-6));
        expect(after.tiles.length, before.tiles.length);
        for (var i = 0; i < before.tiles.length; i++) {
          expect(after.tiles[i].index, before.tiles[i].index);
          expect(after.tiles[i].opacity, closeTo(before.tiles[i].opacity, 1e-9));
          expectRect(after.tiles[i].rect, before.tiles[i].rect, 'tile $i');
        }
      });

      test('a caught pinch lands exactly on either stop: $c', () {
        for (final stop in [1, 2]) {
          final morph = midGlide(focal: c.focal, origin: c.origin, reversed: c.reversed)
            ..catchSettle()
            ..set(level: 1.7);
          morph.frame((_) => false);
          morph.settleStop = stop;
          for (final p in [0.5, 1.0]) {
            morph.set(level: 1.7 + (stop - 1.7) * p, pin: 1 - p);
            morph.frame((_) => false);
          }
          final rest = morph.stops[stop].tileRect(c.focal, c.origin, count).translate(0, -morph.restScrolls[stop]);
          final expected = c.reversed
              ? Rect.fromLTRB(rest.left, size.height - rest.bottom, rest.right, size.height - rest.top)
              : rest;
          expectRect(focalRect(morph), expected, 'stop $stop');
        }
      });
    }

    test('the band follows the fingers without a jump after the catch', () {
      final morph = midGlide(focal: 2000, origin: 0, reversed: false)..catchSettle();
      var last = focalRect(morph);
      for (var level = morph.level; level > 1; level -= 0.002) {
        morph.set(level: level);
        final rect = focalRect(morph);
        expect((rect.topLeft - last.topLeft).distance, lessThan(4), reason: 'level $level');
        last = rect;
      }
    });
  });

  group('CupertinoGrid', () {
    /// Pinches 3 columns part of the way to 5, lets go, and waits until the
    /// glide is under way. Returns the photo under the fingers.
    Future<int> releaseTowardsFive(WidgetTester tester, List<int> commits) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CupertinoGrid(
              itemCount: 60,
              columnCounts: const [1, 3, 5],
              initialColumns: 3,
              onColumnsChanged: commits.add,
              itemKey: (index) => 'item-$index',
              itemBuilder: (context, index, targetSize) => const ColoredBox(color: Color(0xFF2266AA)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      const focal = Offset(200, 400);
      final photo = [for (var i = 0; i < 60; i++) i].firstWhere((i) {
        final finder = find.byKey(ValueKey<Object?>('item-$i'));
        return finder.evaluate().isNotEmpty && tester.getRect(finder).contains(focal);
      });
      final f1 = await tester.createGesture();
      final f2 = await tester.createGesture();
      await f1.down(const Offset(140, 400));
      await f2.down(const Offset(260, 400));
      await tester.pump();
      await f1.moveTo(const Offset(157, 400));
      await f2.moveTo(const Offset(243, 400));
      await tester.pump();
      await f1.up();
      await f2.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(commits, [5]);
      return photo;
    }

    Rect overlayRect(WidgetTester tester, int photo) => tester.getRect(find.byKey(ValueKey('tile|item-$photo')));

    testWidgets('new fingers stop the glide where it is and can pull it back', (tester) async {
      final commits = <int>[];
      final photo = await releaseTowardsFive(tester, commits);
      final gliding = overlayRect(tester, photo);

      final g1 = await tester.createGesture();
      final g2 = await tester.createGesture();
      await g1.down(const Offset(160, 400));
      await g2.down(const Offset(240, 400));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final held = overlayRect(tester, photo);
      expect((held.topLeft - gliding.topLeft).distance, lessThan(0.01));
      expect(held.width, closeTo(gliding.width, 0.01));

      await g1.moveTo(const Offset(135, 400));
      await g2.moveTo(const Offset(265, 400));
      await tester.pump();
      expect(overlayRect(tester, photo).width, greaterThan(held.width));
      await g1.up();
      await g2.up();
      await tester.pumpAndSettle();
      expect(commits, [5, 3]);
    });

    testWidgets('a catch released without moving lands where it was heading', (tester) async {
      final commits = <int>[];
      final photo = await releaseTowardsFive(tester, commits);
      final g1 = await tester.createGesture();
      final g2 = await tester.createGesture();
      await g1.down(const Offset(160, 400));
      await g2.down(const Offset(240, 400));
      await tester.pump();
      await g1.up();
      await g2.up();
      await tester.pumpAndSettle();
      expect(commits, [5]);
      expect(find.byKey(ValueKey('tile|item-$photo')), findsNothing);
      expect(tester.getRect(find.byKey(ValueKey<Object?>('item-$photo'))).width, closeTo((800 - 12) / 5, 0.01));
    });
  });
}
