import 'dart:math' as math;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A pinch builds the tiles of the density it lands on once, at the end of the
/// glide and a few a frame. Built on the release, they cost the glide its first
/// frames; built all at once on the landing, they held up the next touch.
void main() {
  const view = Size(402, 874);
  const middle = Offset(201, 437);

  /// The tiles built since it was last cleared.
  final built = <int>[];
  late CupertinoGridController controller;
  late ScrollController scroll;

  Future<void> pump(WidgetTester tester, {int columns = 5}) async {
    tester.view.physicalSize = view;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    controller = CupertinoGridController();
    scroll = ScrollController(initialScrollOffset: 6000);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CupertinoGrid(
            itemCount: 4000,
            initialColumns: columns,
            columnCounts: const [1, 3, 5, 16],
            controller: controller,
            scrollController: scroll,
            tileAspect: (_) => 1,
            itemKey: (index) => 'photo $index',
            itemBuilder: (context, index, targetSize) {
              built.add(index);
              return Text('$index', key: ValueKey(index));
            },
            overlayItemBuilder: (context, index, targetSize) => const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    built.clear();
  }

  Future<void> pinch(WidgetTester tester, double scale, {int steps = 8}) async {
    final half = scale > 1 ? 60.0 : 160.0;
    final a = await tester.startGesture(middle - Offset(half, 0), pointer: 7);
    final b = await tester.startGesture(middle + Offset(half, 0), pointer: 8);
    for (var i = 1; i <= steps; i++) {
      final h = half * math.pow(scale, i / steps);
      await a.moveTo(middle - Offset(h, 0), timeStamp: Duration(milliseconds: 16 * i));
      await b.moveTo(middle + Offset(h, 0), timeStamp: Duration(milliseconds: 16 * i));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
  }

  /// Tiles built in each frame from now on.
  Future<List<int>> perFrame(WidgetTester tester, {int frames = 120}) async {
    final counts = <int>[];
    for (var i = 0; i < frames; i++) {
      built.clear();
      await tester.pump(const Duration(milliseconds: 8));
      counts.add(built.length);
    }
    return counts;
  }

  Iterable<int> onScreen(WidgetTester tester) => [
    for (final element in find.byType(Text).evaluate())
      if ((element.renderObject! as RenderBox) case final box
          when ((box.localToGlobal(Offset.zero) & box.size).overlaps(Offset.zero & view)))
        (element.widget.key! as ValueKey<int>).value,
  ];

  for (final (from, scale, to, most) in [(5, 1.7, 3, 8), (3, 0.6, 5, 8), (5, 0.3, 16, 72)]) {
    testWidgets('from $from columns to $to the glide builds no tile and the landing $most a frame', (tester) async {
      await pump(tester, columns: from);
      await pinch(tester, scale);
      expect(built, isEmpty, reason: 'under the fingers');
      final counts = await perFrame(tester);
      expect(controller.stop!.columns, to);
      expect(counts.take(20), everyElement(0), reason: 'the glide');
      expect(counts.reduce(math.max), inInclusiveRange(1, most));
      await tester.pumpAndSettle();
      final shown = onScreen(tester);
      expect(shown.length, greaterThanOrEqualTo(to * (view.height * to ~/ view.width)));
      // Nothing waits any more: every tile on screen has its photo.
      for (final index in shown) {
        final box = tester.getRect(find.byKey(ValueKey(index)));
        expect(controller.indexAtGlobalPoint(box.center), index);
      }
    });
  }

  testWidgets('the tiles on screen are there before the overlay starts to fade', (tester) async {
    await pump(tester);
    await pinch(tester, 1.7);
    final overlay = find.byWidgetPredicate((widget) => widget.runtimeType.toString() == '_MorphOverlay');
    var opacity = 1.0;
    while (opacity == 1) {
      await tester.pump(const Duration(milliseconds: 8));
      opacity = tester
          .widget<FadeTransition>(find.ancestor(of: overlay, matching: find.byType(FadeTransition)).first)
          .opacity
          .value;
    }
    expect(onScreen(tester).length, greaterThanOrEqualTo(3 * 6));
    await tester.pumpAndSettle();
  });

  for (final (way, scale) in [('goes on', 1.7), ('goes back', 0.5)]) {
    testWidgets('a pinch that catches the grid half built and $way lands on a whole one', (tester) async {
      await pump(tester);
      await pinch(tester, 1.7);
      while (built.isEmpty) {
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(onScreen(tester).length, lessThan(3 * 6), reason: 'the first portion only');
      await pinch(tester, scale);
      await tester.pumpAndSettle();
      final columns = controller.stop!.columns;
      expect(columns, scale > 1 ? 1 : 5);
      expect(onScreen(tester).length, greaterThanOrEqualTo(columns * (view.height * columns ~/ view.width)));
    });
  }

  testWidgets('a screen that is turned in a caught glide leaves no tile around it empty', (tester) async {
    await pump(tester);
    await pinch(tester, 1.7);
    while (built.isEmpty) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    await pinch(tester, 0.3, steps: 2);
    await tester.pump(const Duration(milliseconds: 8));
    tester.view.physicalSize = view.flipped;
    await tester.pumpAndSettle();
    final cells = find.byWidgetPredicate((widget) => widget.runtimeType.toString() == '_TileTurn', skipOffstage: false);
    expect(cells.evaluate().length, greaterThan(controller.stop!.columns * 3));
    expect(find.byType(Text, skipOffstage: false).evaluate().length, cells.evaluate().length);
  });

  testWidgets('a jump while the tiles are being built brings in whole rows', (tester) async {
    await pump(tester);
    await pinch(tester, 1.7);
    while (built.isEmpty) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    scroll.jumpTo(scroll.offset + 5000);
    await tester.pump();
    expect(onScreen(tester).length, greaterThanOrEqualTo(3 * 6));
    await tester.pumpAndSettle();
  });
}
