import 'dart:math' as math;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Release behaviour of the widget: which stop a slow release lands on,
/// and when the grid under the overlay takes touches again.
void main() {
  Future<({ScrollController scroll, CupertinoGridController grid, List<int> columns, List<int?> tapped})> pump(
    WidgetTester tester, {
    PinchMorphStyle style = const PinchMorphStyle(),
  }) async {
    tester.view.physicalSize = const Size(402, 778);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scroll = ScrollController();
    final grid = CupertinoGridController();
    final columns = [5];
    final tapped = <int?>[null];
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
              controller: grid,
              scrollController: scroll,
              onColumnsChanged: (c) => setState(() => columns.first = c),
              itemBuilder: (context, index, targetSize) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => tapped.first = index,
                child: ColoredBox(
                  color: Colors.blueGrey,
                  child: Center(child: Text('$index')),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    scroll.jumpTo(6000);
    await tester.pumpAndSettle();
    return (scroll: scroll, grid: grid, columns: columns, tapped: tapped);
  }

  /// Spreads two fingers about [focal] at a constant rate of
  /// [logRatePerSecond] (log of the span per second) for [steps] frames,
  /// then lifts them without pausing.
  Future<void> spread(WidgetTester tester, Offset focal, double logRatePerSecond, int steps) async {
    const half = 40.0;
    final a = await tester.startGesture(focal - const Offset(half, 0), pointer: 7);
    final b = await tester.startGesture(focal + const Offset(half, 0), pointer: 8);
    for (var i = 1; i <= steps; i++) {
      final h = half * math.exp(logRatePerSecond * 0.016 * i);
      final stamp = Duration(milliseconds: 16 * i);
      await a.moveTo(focal - Offset(h, 0), timeStamp: stamp);
      await b.moveTo(focal + Offset(h, 0), timeStamp: stamp);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
  }

  // 5 → 3 on a 402-wide screen: one stop is ln(131.33 / 78) = 0.521 of
  // log span. 28 frames at 0.521/s is ~0.45 of the interval, still moving
  // at ~1 stop/s — slower than a flick, past the commit threshold, short
  // of the midpoint.
  testWidgets('a slow release still moving on lands where the fingers were heading', (tester) async {
    final h = await pump(tester);
    await spread(tester, const Offset(300, 420), 0.521, 28);
    await tester.pumpAndSettle();
    expect(h.columns.first, 3);
  });

  testWidgets('without a release projection the same release lands on the nearer stop', (tester) async {
    final h = await pump(tester, style: const PinchMorphStyle(releaseProjection: Duration.zero));
    await spread(tester, const Offset(300, 420), 0.521, 28);
    await tester.pumpAndSettle();
    expect(h.columns.first, 5);
  });

  testWidgets('the grid ignores touches while the overlay glides and takes them once it has landed', (tester) async {
    final h = await pump(tester);
    await spread(tester, const Offset(300, 420), 1.0, 20);
    expect(h.grid.morphActive, isTrue);
    const probe = Offset(60, 200);

    // Mid-glide: the grid under the overlay already has the new density
    // but not its scroll — a tap there would open a photo that is not the
    // one painted at that point.
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tapAt(probe, pointer: 9);
    expect(h.tapped.first, isNull);
    final before = h.scroll.offset;
    await tester.dragFrom(const Offset(200, 500), const Offset(0, -120), pointer: 10);
    expect(h.scroll.offset, before);

    // Landed, overlay still fading: the tap reaches the photo on screen.
    var ms = 150;
    while (ms < 1000) {
      await tester.pump(const Duration(milliseconds: 16));
      ms += 16;
      if (h.scroll.offset != before) break;
    }
    expect(h.grid.morphActive, isTrue, reason: 'still fading at ${ms}ms');
    // ~416 ms on its own; the tap and drag probes above add their own
    // pumped time. Flutter's default spring tolerance held it past 620 ms.
    expect(ms, lessThan(600), reason: 'the glide should land well before the old ~620 ms');
    // The jump lands in a post-frame callback; the unlocked grid is built
    // on the next frame.
    await tester.pump();
    await tester.tapAt(probe, pointer: 11);
    final duringFade = h.tapped.first;
    expect(duringFade, isNotNull);
    await tester.pumpAndSettle();
    h.tapped.first = null;
    await tester.tapAt(probe, pointer: 12);
    expect(h.tapped.first, duringFade);
  });
}
