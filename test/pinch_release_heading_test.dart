import 'dart:math' as math;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// [PinchRelease.heading]: a release lands on the next stop the way the
/// fingers last moved, and the photos change early and go the same way.
void main() {
  const style = PinchMorphStyle(
    release: PinchRelease.heading,
    photoSwapDuration: Duration(milliseconds: 600),
    photoSwapStart: 0.1,
    photoSwapStartIn: 0.3,
  );
  const focal = Offset(201, 420);

  Future<List<int>> pump(WidgetTester tester, {int from = 5, PinchMorphStyle style = style}) async {
    tester.view.physicalSize = const Size(402, 778);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scroll = ScrollController();
    final columns = [from];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => CupertinoGrid(
              itemCount: 2000,
              columns: columns.first,
              columnCounts: const [1, 3, 5, 16],
              centerFocalOnCommit: true,
              style: style,
              scrollController: scroll,
              onColumnsChanged: (c) => setState(() => columns.first = c),
              itemBuilder: (context, index, targetSize) => ColoredBox(color: Colors.primaries[index % 17]),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    scroll.jumpTo(2000);
    await tester.pumpAndSettle();
    return columns;
  }

  /// Two fingers that go through [scales] of their first spread in even steps
  /// of [stepFrames] frames each, rest for [hold] and lift.
  Future<void> pinch(WidgetTester tester, List<double> scales, {int stepFrames = 20, int hold = 0}) async {
    const half = 90.0;
    final a = await tester.startGesture(focal - const Offset(half, 0), pointer: 7);
    final b = await tester.startGesture(focal + const Offset(half, 0), pointer: 8);
    var from = 1.0;
    var ms = 0;
    for (final scale in scales) {
      for (var i = 1; i <= stepFrames; i++) {
        final h = half * math.exp(math.log(from) + (math.log(scale) - math.log(from)) * i / stepFrames);
        ms += 16;
        await a.moveTo(focal - Offset(h, 0), timeStamp: Duration(milliseconds: ms));
        await b.moveTo(focal + Offset(h, 0), timeStamp: Duration(milliseconds: ms));
        await tester.pump(const Duration(milliseconds: 16));
      }
      from = scale;
    }
    for (var i = 0; i < hold; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
  }

  // Every row is a gesture made on iOS Photos with known finger paths, with
  // the stop it landed on there (15 columns in Photos, 16 here).
  for (final (from, scales, to) in const [
    (5, [0.88], 16),
    (5, [0.94], 16),
    (5, [1.1], 3),
    (16, [1.1], 5),
    (16, [1.5], 5),
    (3, [0.9], 5),
    // Turned back before lifting.
    (5, [0.7, 0.76], 5),
    (5, [0.6, 0.7], 5),
    (16, [1.6, 1.45], 16),
    (3, [0.8, 0.86], 3),
    // A little past a stop, and well past it.
    (3, [0.56], 5),
    (3, [0.42], 16),
  ]) {
    testWidgets('from $from columns, fingers at ${scales.join(', then ')}: held still and lifted, lands on $to', (
      tester,
    ) async {
      final columns = await pump(tester, from: from);
      await pinch(tester, scales, hold: 20);
      await tester.pumpAndSettle();
      expect(columns.first, to);
    });
  }

  testWidgets('fingers that only settled on the glass change nothing', (tester) async {
    final columns = await pump(tester);
    await pinch(tester, [0.98], hold: 5);
    await tester.pumpAndSettle();
    expect(columns.first, 5);
  });

  testWidgets('the spread giving a little as the fingers come off does not turn the grid back', (tester) async {
    final columns = await pump(tester);
    await pinch(tester, [0.8, 0.81], hold: 5);
    await tester.pumpAndSettle();
    expect(columns.first, 16);
  });

  testWidgets('the default still lands on the nearer stop', (tester) async {
    final columns = await pump(tester, style: const PinchMorphStyle());
    await pinch(tester, [0.88], hold: 20);
    await tester.pumpAndSettle();
    expect(columns.first, 5);
  });

  test('a start outside the interval is refused', () {
    for (final bad in [0.0, 1.0, -0.1]) {
      expect(() => PinchMorphStyle(photoSwapStart: bad), throwsAssertionError);
      expect(() => PinchMorphStyle(photoSwapStartIn: bad), throwsAssertionError);
    }
  });
}
