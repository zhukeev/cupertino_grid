import 'dart:math' as math;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// [PinchMorphStyle.zoomInReach]: one pinch zooms in by a limited number of
/// stops, and pulling the photo open past the last stop counts as one.
void main() {
  const limited = PinchMorphStyle(release: PinchRelease.heading, zoomInReach: 2);
  const focal = Offset(201, 420);
  const half = 30.0;

  late int columns;
  late List<OverscaleCommit> opened;

  Future<void> pump(WidgetTester tester, {required int from, PinchMorphStyle style = limited}) async {
    tester.view.physicalSize = const Size(402, 778);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    columns = from;
    opened = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => CupertinoGrid(
              itemCount: 4000,
              columns: columns,
              columnCounts: const [1, 3, 5, 16],
              centerFocalOnCommit: true,
              style: style,
              scrollController: scroll,
              onColumnsChanged: (c) => setState(() => columns = c),
              onOverscaleCommit: opened.add,
              itemBuilder: (context, index, targetSize) => ColoredBox(color: Colors.primaries[index % 17]),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    scroll.jumpTo(2000);
    await tester.pumpAndSettle();
  }

  /// The morph while its overlay is up, null on the resting grid.
  PinchMorph? morphOf(WidgetTester tester) {
    final overlay = find.byWidgetPredicate((widget) => widget.runtimeType.toString() == '_MorphOverlay');
    return overlay.evaluate().isEmpty ? null : (tester.widget(overlay) as dynamic).morph as PinchMorph;
  }

  /// The width the pinched cell is painted at, as a natural log.
  double? cellWidth(WidgetTester tester) {
    final tiles = morphOf(tester)?.lastFrame?.tiles;
    if (tiles == null) return null;
    return math.log(tiles.firstWhere((tile) => tile.columnOffset == 0 && tile.rowOffset == 0).rect.width);
  }

  /// Two fingers that go through [scales] of their first spread, 30 frames
  /// each, and lift.
  Future<void> pinch(WidgetTester tester, List<double> scales, {VoidCallback? onFrame}) async {
    final a = await tester.startGesture(focal - const Offset(half, 0), pointer: 7);
    final b = await tester.startGesture(focal + const Offset(half, 0), pointer: 8);
    var from = 1.0;
    var ms = 0;
    for (final scale in scales) {
      for (var i = 1; i <= 30; i++) {
        final h = half * math.exp(math.log(from) + (math.log(scale) - math.log(from)) * i / 30);
        ms += 16;
        await a.moveTo(focal - Offset(h, 0), timeStamp: Duration(milliseconds: ms));
        // A moment later, as a real finger: two moves of one moment count as
        // one sample, and the grid then follows without any smoothing.
        await b.moveTo(focal + Offset(h, 0), timeStamp: Duration(milliseconds: ms + 4));
        await tester.pump(const Duration(milliseconds: 16));
        onFrame?.call();
      }
      from = scale;
    }
    await a.up();
    await b.up();
  }

  testWidgets('from 16 columns the widest spread stops at 3', (tester) async {
    await pump(tester, from: 16);
    await pinch(tester, [15]);
    await tester.pumpAndSettle();
    expect(columns, 3);
  });

  testWidgets('it stops there with the release on the nearest stop too', (tester) async {
    await pump(tester, from: 16, style: const PinchMorphStyle(zoomInReach: 2));
    await pinch(tester, [15]);
    await tester.pumpAndSettle();
    expect(columns, 3);
  });

  testWidgets('from 5 columns the widest spread stops at 1 and opens no photo', (tester) async {
    await pump(tester, from: 5);
    await pinch(tester, [10]);
    await tester.pumpAndSettle();
    expect(columns, 1);
    expect(opened, isEmpty);
  });

  testWidgets('from 3 columns the photo is the second step and opens', (tester) async {
    await pump(tester, from: 3);
    await pinch(tester, [6]);
    await tester.pumpAndSettle();
    expect(columns, 1);
    expect(opened, hasLength(1));
  });

  for (final (from, scale) in [(16, 15.0), (5, 10.0), (3, 8.0)]) {
    testWidgets('from $from columns no frame outruns the fingers, also where the grid begins to resist', (
      tester,
    ) async {
      await pump(tester, from: from);
      final widths = <double>[];
      await pinch(tester, [scale, scale * 1.001], onFrame: () => widths.addAll([?cellWidth(tester)]));
      final step = math.log(scale) / 30;
      // Above 1, because the smoothing runs on the ladder, whose intervals are
      // not equally wide.
      expect(widths.length, greaterThan(25));
      for (var i = 1; i < widths.length; i++) {
        expect(widths[i] - widths[i - 1], inInclusiveRange(-1e-6, step * 1.6), reason: 'frame $i');
      }
      await tester.pumpAndSettle();
    });
  }

  testWidgets('past its last stop the grid gives a little, keeps its photos and glides back', (tester) async {
    await pump(tester, from: 16);
    await pinch(tester, [15, 15.1]);
    final three = math.log((402 - 2 * 2) / 3);
    final one = math.log(402);
    final held = cellWidth(tester)!;
    expect(held, greaterThan(three + 0.1));
    expect(held, lessThan(three + (one - three) * 0.4));
    expect(morphOf(tester)!.level, closeTo(1, 0.01));

    var last = held;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final now = cellWidth(tester);
      if (now == null) break;
      expect(now, lessThan(last + 0.005), reason: 'frame $i');
      last = now;
    }
    expect(last, closeTo(three, 0.02));
    await tester.pumpAndSettle();
  });

  testWidgets('a pinch that catches the grid on its way back does not change its size', (tester) async {
    await pump(tester, from: 16);
    await pinch(tester, [15, 15.1]);
    await tester.pump(const Duration(milliseconds: 16));
    final before = cellWidth(tester)!;
    final a = await tester.startGesture(focal - const Offset(half, 0), pointer: 9);
    final b = await tester.startGesture(focal + const Offset(half, 0), pointer: 10);
    await a.moveTo(focal - const Offset(half * 1.02, 0), timeStamp: const Duration(milliseconds: 16));
    await b.moveTo(focal + const Offset(half * 1.02, 0), timeStamp: const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(cellWidth(tester), closeTo(before, 0.04));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(columns, 3);
  });

  testWidgets('a zoom out is not limited', (tester) async {
    await pump(tester, from: 1);
    await pinch(tester, [0.05]);
    await tester.pumpAndSettle();
    expect(columns, 16);
  });

  testWidgets('a pinch that lands during the release glide has its own two stops', (tester) async {
    await pump(tester, from: 16);
    await pinch(tester, [15]);
    await tester.pump(const Duration(milliseconds: 48));
    await pinch(tester, [4]);
    await tester.pumpAndSettle();
    expect(columns, 1);
  });

  testWidgets('without a limit one pinch goes the whole way', (tester) async {
    await pump(tester, from: 16, style: const PinchMorphStyle(release: PinchRelease.heading));
    await pinch(tester, [20]);
    await tester.pumpAndSettle();
    expect(columns, 1);
  });

  test('a reach of less than one stop is refused', () {
    for (final bad in [0, -1]) {
      expect(() => PinchMorphStyle(zoomInReach: bad), throwsAssertionError);
    }
  });
}
