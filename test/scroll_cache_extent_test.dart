import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// How far past the viewport the resting grid keeps rows built
/// ([CupertinoGrid.scrollCacheExtentFor]). A dense stop builds several
/// hundred tiles for one viewport of cache, each asking for its thumbnail,
/// so the host can give that stop a smaller extent.
void main() {
  const viewport = Size(400, 800);

  Widget grid({required int columns, ScrollCacheExtent Function(int columns)? scrollCacheExtentFor}) => MaterialApp(
    home: Scaffold(
      body: CupertinoGrid(
        itemCount: 20000,
        columnCounts: const [5, 16],
        columns: columns,
        tileAspect: (_) => 1.0,
        scrollCacheExtentFor: scrollCacheExtentFor,
        itemBuilder: (context, index, targetSize) => SizedBox.expand(key: ValueKey<int>(index)),
      ),
    ),
  );

  /// Tiles the grid has built, the ones past the viewport included.
  int built(WidgetTester tester) =>
      find.byWidgetPredicate((widget) => widget.key is ValueKey<int>, skipOffstage: false).evaluate().length;

  /// Tiles inside the viewport.
  int onScreen(WidgetTester tester) =>
      find.byWidgetPredicate((widget) => widget.key is ValueKey<int>).evaluate().length;

  Future<void> pump(WidgetTester tester, Widget widget) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(widget);
    await tester.pumpAndSettle();
  }

  testWidgets('without the option the grid keeps one viewport of rows built past the edge', (tester) async {
    await pump(tester, grid(columns: 16));
    final byDefault = built(tester);

    // At the top there is cache on one side only: as many rows again as the
    // viewport shows, give or take the row that straddles an edge.
    expect(byDefault - onScreen(tester), closeTo(onScreen(tester), 16));

    await pump(tester, grid(columns: 16, scrollCacheExtentFor: (_) => const ScrollCacheExtent.viewport(1.0)));
    expect(built(tester), byDefault);
  });

  testWidgets('the option sets how many rows past the viewport are built', (tester) async {
    await pump(tester, grid(columns: 16, scrollCacheExtentFor: (_) => const ScrollCacheExtent.pixels(0)));
    expect(built(tester), onScreen(tester));
    final shown = onScreen(tester);

    await pump(tester, grid(columns: 16, scrollCacheExtentFor: (_) => const ScrollCacheExtent.viewport(0.25)));
    // A quarter of a viewport: a quarter of the rows it shows, to a row.
    expect(built(tester) - shown, closeTo(shown / 4, 16));
  });

  testWidgets('each stop is asked for its own extent', (tester) async {
    final asked = <int>{};
    ScrollCacheExtent extentFor(int columns) {
      asked.add(columns);
      return columns >= 16 ? const ScrollCacheExtent.pixels(0) : const ScrollCacheExtent.viewport(1.0);
    }

    await pump(tester, grid(columns: 5, scrollCacheExtentFor: extentFor));
    expect(asked, {5});
    // The sparse stop keeps its viewport of cache.
    expect(built(tester) - onScreen(tester), closeTo(onScreen(tester), 5));

    await pump(tester, grid(columns: 16, scrollCacheExtentFor: extentFor));
    expect(asked, {5, 16});
    // The dense stop builds what it shows and no more.
    expect(built(tester), onScreen(tester));
  });
}
