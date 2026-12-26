import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A trackpad pinch (macOS, iPadOS with a trackpad) arrives as one
/// pointer with pan/zoom events, not as two touches. It must drive the
/// same morph as a two-finger pinch, and a two-finger trackpad scroll —
/// the same events at scale 1 — must keep scrolling.
void main() {
  Future<({ScrollController scroll, List<int> columns})> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(402, 778);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scroll = ScrollController();
    final columns = [5];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => CupertinoGrid(
              itemCount: 2000,
              columns: columns.first,
              columnCounts: const [1, 3, 5, 16],
              scrollController: scroll,
              onColumnsChanged: (c) => setState(() => columns.first = c),
              itemBuilder: (context, index, targetSize) => ColoredBox(
                color: Colors.blueGrey,
                child: Center(child: Text('$index')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    scroll.jumpTo(6000);
    await tester.pumpAndSettle();
    return (scroll: scroll, columns: columns);
  }

  /// Drives a trackpad gesture at [at] for [steps] frames, scaling to
  /// [scale] and panning by [pan] at a constant rate, then ends it.
  Future<void> trackpad(
    WidgetTester tester,
    Offset at, {
    double scale = 1,
    Offset pan = Offset.zero,
    int steps = 20,
  }) async {
    final g = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await g.panZoomStart(at);
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      await g.panZoomUpdate(
        at,
        pan: pan * t,
        scale: 1 + (scale - 1) * t,
        timeStamp: Duration(milliseconds: 16 * i),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.panZoomEnd();
    await tester.pumpAndSettle();
  }

  testWidgets('a trackpad spread zooms in to fewer columns', (tester) async {
    final h = await pump(tester);
    await trackpad(tester, const Offset(200, 400), scale: 3);
    expect(h.columns.first, lessThan(5));
  });

  testWidgets('a trackpad squeeze zooms out to more columns', (tester) async {
    final h = await pump(tester);
    await trackpad(tester, const Offset(200, 400), scale: 0.3);
    expect(h.columns.first, greaterThan(5));
  });

  testWidgets('a two-finger trackpad scroll still scrolls and leaves the columns alone', (tester) async {
    final h = await pump(tester);
    final before = h.scroll.offset;
    await trackpad(tester, const Offset(200, 400), pan: const Offset(0, -200));
    expect(h.columns.first, 5);
    expect(h.scroll.offset, greaterThan(before));
  });
}
