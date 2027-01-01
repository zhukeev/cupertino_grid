import 'dart:math' as math;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The list changes while a pinch is on screen. A library can do that at any
/// moment, and a host whose piles of look-alikes open at three columns does it
/// on every release between three columns and five. What is on screen stays
/// where it is, and the grid lands on the new list.
void main() {
  const view = Size(402, 874);
  const fingers = Offset(201, 480);

  /// Photos 0, 10, 20, ...; the pile behind photo [pile] holds two more.
  List<int> photos({int first = 0, int? pile}) => [
    for (var i = first; i < 3000; i++) ...[
      i * 10,
      if (i == pile) ...[i * 10 + 1, i * 10 + 2],
    ],
  ];

  late ScrollController scroll;
  late CupertinoGridController controller;
  late int columns;
  late List<int> list;

  /// [listFor] is the host's list at a density, as for piles that open.
  Future<StateSetter> pump(
    WidgetTester tester, {
    required int from,
    required List<int> Function(int columns) listFor,
    required double offset,
    bool coversEnds = false,
  }) async {
    tester.view.physicalSize = view;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    scroll = ScrollController();
    addTearDown(scroll.dispose);
    controller = CupertinoGridController();
    columns = from;
    list = listFor(from);
    late StateSetter rebuild;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              final shown = list;
              return CupertinoGrid(
                itemCount: shown.length,
                columns: columns,
                columnCounts: const [1, 3, 5, 16],
                centerFocalOnCommit: true,
                reverse: true,
                mirrorRows: true,
                leadingSlivers: (_) => const [SliverToBoxAdapter(child: SizedBox(height: 100))],
                style: PinchMorphStyle(
                  release: PinchRelease.heading,
                  photoSwapDuration: const Duration(milliseconds: 600),
                  photoSwapStart: 0.1,
                  photoSwapStartIn: 0.3,
                  coversEnds: coversEnds,
                  bandAnchor: PinchBandAnchor.focalColumn,
                ),
                controller: controller,
                scrollController: scroll,
                tileAspect: (_) => 1,
                itemKey: (index) => shown[index],
                itemAnchorKey: (index) => 'pile of ${shown[index] ~/ 10}',
                itemsVersion: shown,
                onColumnsChanged: (next) => setState(() {
                  columns = next;
                  list = listFor(next);
                }),
                itemBuilder: (context, index, targetSize) => SizedBox.expand(key: ValueKey(shown[index])),
                overlayItemBuilder: (context, index, targetSize) => const SizedBox.expand(),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    scroll.jumpTo(offset);
    await tester.pump();
    return rebuild;
  }

  /// What the pinch paints: the pinched cell, and the pile every cell on
  /// screen shows at its most solid.
  ({Rect pinched, Map<(int, int), int> piles})? painted(WidgetTester tester) {
    final overlay = find.byWidgetPredicate((widget) => widget.runtimeType.toString() == '_MorphOverlay');
    if (overlay.evaluate().isEmpty) return null;
    final frame = ((tester.widget(overlay) as dynamic).morph as PinchMorph).lastFrame!;
    final solid = <(int, int), MorphTile>{};
    for (final tile in frame.tiles) {
      if (!tile.rect.overlaps(Offset.zero & view)) continue;
      solid.update(
        (tile.columnOffset, tile.rowOffset),
        (other) => tile.opacity >= 0.5 ? tile : other,
        ifAbsent: () => tile,
      );
    }
    return (
      pinched: frame.tiles.firstWhere((tile) => tile.columnOffset == 0 && tile.rowOffset == 0).rect,
      piles: {for (final MapEntry(key: slot, value: tile) in solid.entries) slot: list[tile.index] ~/ 10},
    );
  }

  Future<(TestGesture, TestGesture)> spread(
    WidgetTester tester,
    double scale, {
    void Function(int frame)? onFrame,
  }) async {
    final half = scale > 1 ? 60.0 : 140.0;
    final a = await tester.startGesture(fingers - Offset(half, 0), pointer: 7);
    final b = await tester.startGesture(fingers + Offset(half, 0), pointer: 8);
    for (var i = 1; i <= 10; i++) {
      final h = half * math.pow(scale, i / 10);
      await a.moveTo(fingers - Offset(h, 0), timeStamp: Duration(milliseconds: 16 * i));
      await b.moveTo(fingers + Offset(h, 0), timeStamp: Duration(milliseconds: 16 * i));
      await tester.pump(const Duration(milliseconds: 16));
      onFrame?.call(i);
    }
    return (a, b);
  }

  /// Follows the release to its end: no step of the pinched cell stands out,
  /// and the grid comes up under the last painted frame.
  Future<void> expectSmoothLanding(WidgetTester tester, {required int pinched, required int on}) async {
    Rect? was;
    for (var i = 0; i < 200 && controller.morphActive; i++) {
      final now = painted(tester)?.pinched;
      if (now != null && was != null) {
        expect((now.left - was.left).abs(), lessThan(4), reason: 'frame $i');
        expect((now.top - was.top).abs(), lessThan(25), reason: 'frame $i');
      }
      was = now ?? was;
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(columns, on);
    final landed = tester.getRect(find.byKey(ValueKey(pinched)));
    expect(landed.top, closeTo(was!.top, 0.5));
    expect(landed.left, closeTo(was.left, 0.5));
  }

  for (final (from, scale, to) in [(5, 1.45, 3), (3, 0.62, 5)]) {
    // The open pile holds photos newer than the pinched one, so each photo
    // from there on gets another index when it opens or closes.
    for (final (where, offset, pile) in [('at the newest end', 0.0, 3), ('further up', 3000.0, 20)]) {
      testWidgets('a pile opening on the release from $from columns to $to moves nothing, $where', (tester) async {
        await pump(
          tester,
          from: from,
          listFor: (columns) => photos(pile: columns <= 3 ? pile : null),
          offset: offset,
        );
        final pinched = list[controller.indexAtGlobalPoint(fingers)];
        final (a, b) = await spread(tester, scale);
        final before = painted(tester)!;
        await a.up();
        await b.up();
        await tester.pump();
        expect(columns, to, reason: 'the list has changed by now');
        final after = painted(tester)!;
        expect(after.pinched, rectMoreOrLessEquals(before.pinched, epsilon: 0.5));
        for (final MapEntry(key: slot, value: shown) in after.piles.entries) {
          expect(shown, before.piles[slot] ?? shown, reason: 'cell $slot');
        }
        await expectSmoothLanding(tester, pinched: pinched, on: to);
      });
    }

    testWidgets('photos that arrive with the fingers down from $from columns move nothing', (tester) async {
      var library = photos(first: 50);
      final rebuild = await pump(tester, from: from, listFor: (_) => library, offset: 3000);
      final pinched = list[controller.indexAtGlobalPoint(fingers)];
      final (a, b) = await spread(tester, scale);
      final before = painted(tester)!;
      rebuild(() => list = library = photos(first: 19));
      await tester.pump();
      final after = painted(tester)!;
      expect(after.pinched, rectMoreOrLessEquals(before.pinched, epsilon: 1e-6));
      expect(after.piles, before.piles);
      await a.up();
      await b.up();
      await expectSmoothLanding(tester, pinched: pinched, on: to);
    });
  }

  testWidgets('a glide caught and sent back to the old density moves nothing either', (tester) async {
    await pump(tester, from: 5, listFor: (columns) => photos(pile: columns <= 3 ? 20 : null), offset: 3000);
    final pinched = list[controller.indexAtGlobalPoint(fingers)];
    final (a, b) = await spread(tester, 1.45);
    await a.up();
    await b.up();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 48));
    expect(columns, 3);
    final (c, d) = await spread(tester, 0.7);
    final before = painted(tester)!;
    await c.up();
    await d.up();
    await tester.pump();
    expect(columns, 5);
    final after = painted(tester)!;
    expect(after.pinched, rectMoreOrLessEquals(before.pinched, epsilon: 0.5));
    for (final MapEntry(key: slot, value: shown) in after.piles.entries) {
      expect(shown, before.piles[slot] ?? shown, reason: 'cell $slot');
    }
    await expectSmoothLanding(tester, pinched: pinched, on: 5);
  });

  testWidgets('at the end of the list the pinched photo stays under the fingers', (tester) async {
    for (final coversEnds in [false, true]) {
      await pump(tester, from: 3, listFor: (_) => photos(), offset: 0, coversEnds: coversEnds);
      final tops = <double>[];
      final (a, b) = await spread(tester, 0.62, onFrame: (_) => tops.add(painted(tester)!.pinched.top));
      final steps = [for (var i = 1; i < tops.length; i++) (tops[i] - tops[i - 1]).abs()];
      // By default the grid moves to hide the end, a row in a frame or two.
      expect(steps.reduce(math.max), coversEnds ? greaterThan(50) : lessThan(6));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(scroll.position.minScrollExtent, 0.5));
      await tester.pumpWidget(const SizedBox());
    }
  });
}
