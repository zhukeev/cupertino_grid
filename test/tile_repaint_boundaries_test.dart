import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Whether a tile of the resting grid paints into a layer of its own
/// ([CupertinoGrid.tileRepaintBoundariesFor]). A dense stop shows several
/// hundred tiles, and a layer for each is several hundred layers for the
/// compositor to carry on every frame, so the host can turn them off there.
void main() {
  const viewport = Size(400, 800);

  Widget grid({required int columns, bool Function(int columns)? tileRepaintBoundariesFor}) => MaterialApp(
    home: Scaffold(
      body: CupertinoGrid(
        itemCount: 20000,
        columnCounts: const [5, 16],
        columns: columns,
        tileAspect: (_) => 1.0,
        tileRepaintBoundariesFor: tileRepaintBoundariesFor,
        itemBuilder: (context, index, targetSize) => SizedBox.expand(key: ValueKey<int>(index)),
      ),
    ),
  );

  /// Layers of its own the tile paints into: the repaint boundaries
  /// between it and the sliver that lays it out.
  int ownLayers(WidgetTester tester, int index) {
    var layers = 0;
    RenderObject? node = tester.renderObject(find.byKey(ValueKey<int>(index)));
    while (node != null && node is! RenderSliver) {
      if (node.isRepaintBoundary) layers++;
      node = node.parent;
    }
    return layers;
  }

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

  testWidgets('without the option every tile paints into one layer of its own', (tester) async {
    await pump(tester, grid(columns: 5));
    expect(ownLayers(tester, 0), 1);
    expect(ownLayers(tester, 7), 1);

    await pump(tester, grid(columns: 16));
    expect(ownLayers(tester, 0), 1);
    expect(ownLayers(tester, 40), 1);
  });

  testWidgets('the option takes the layers of the tiles away', (tester) async {
    await pump(tester, grid(columns: 16, tileRepaintBoundariesFor: (_) => false));
    expect(ownLayers(tester, 0), 0);
    expect(ownLayers(tester, 40), 0);

    await pump(tester, grid(columns: 16, tileRepaintBoundariesFor: (_) => true));
    expect(ownLayers(tester, 0), 1);
    expect(ownLayers(tester, 40), 1);
  });

  testWidgets('each stop is asked for its own answer, and the tiles survive the switch', (tester) async {
    final asked = <int>{};
    bool boundariesFor(int columns) {
      asked.add(columns);
      return columns < 16;
    }

    await pump(tester, grid(columns: 5, tileRepaintBoundariesFor: boundariesFor));
    expect(asked, {5});
    expect(ownLayers(tester, 0), 1);
    final sparse = onScreen(tester);

    // The same grid moves to the dense stop: tiles it already shows lose
    // their layers, the rest are built without one.
    await pump(tester, grid(columns: 16, tileRepaintBoundariesFor: boundariesFor));
    expect(asked, {5, 16});
    expect(ownLayers(tester, 0), 0);
    expect(ownLayers(tester, 40), 0);
    expect(onScreen(tester), greaterThan(sparse));

    // And back: the layers return.
    await pump(tester, grid(columns: 5, tileRepaintBoundariesFor: boundariesFor));
    expect(ownLayers(tester, 0), 1);
    expect(onScreen(tester), sparse);
    expect(tester.takeException(), isNull);
  });
}
