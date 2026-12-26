import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The committed grid's own sliver (it replaced `SliverAnimatedGrid`):
/// removed items keep their place as ghosts until the batch fades out,
/// inserted items fade in, one controller drives a whole batch, and keyed
/// tiles relocate without remounting.
void main() {
  const viewport = Size(390, 780);
  const duration = Duration(milliseconds: 200);

  Widget grid(List<String> items) => MaterialApp(
    home: Scaffold(
      body: CupertinoGrid(
        itemCount: items.length,
        columnCounts: const [5],
        columns: 5,
        itemKey: (index) => items[index],
        itemsVersion: items,
        changeAnimationDuration: duration,
        itemBuilder: (context, index, targetSize) => _Tile(items[index]),
        removedItemBuilder: (context, index, animation) => FadeTransition(
          opacity: animation,
          child: const ColoredBox(color: Color(0xFFFF0000), child: Text('ghost')),
        ),
      ),
    ),
  );

  Future<void> setUp(WidgetTester tester) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    _Tile.inits.clear();
  }

  testWidgets('an animated removal leaves a ghost in place, then collapses', (tester) async {
    await setUp(tester);
    var items = [for (var i = 0; i < 60; i++) 'i$i'];
    await tester.pumpWidget(grid(items));
    await tester.pumpAndSettle();
    final removedRect = tester.getRect(find.text('i7'));
    final nextRect = tester.getRect(find.text('i8'));

    items = [...items]..remove('i7');
    await tester.pumpWidget(grid(items));
    await tester.pump(duration ~/ 2);
    // Mid-animation: the ghost holds i7's cell, i8 hasn't moved.
    expect(find.text('ghost'), findsOneWidget);
    expect(tester.getRect(find.text('ghost')), removedRect);
    expect(tester.getRect(find.text('i8')), nextRect);
    final opacity = tester.widget<FadeTransition>(
      find.ancestor(of: find.text('ghost'), matching: find.byType(FadeTransition)).first,
    );
    expect(opacity.opacity.value, inExclusiveRange(0.0, 1.0));

    await tester.pumpAndSettle();
    // Collapsed: no ghost, i8 slid into i7's cell.
    expect(find.text('ghost'), findsNothing);
    expect(tester.getRect(find.text('i8')), removedRect);
  });

  testWidgets('a batch of removals runs as one animation and keeps order', (tester) async {
    await setUp(tester);
    var items = [for (var i = 0; i < 60; i++) 'i$i'];
    await tester.pumpWidget(grid(items));
    await tester.pumpAndSettle();
    final rects = {
      for (final k in ['i6', 'i9', 'i10', 'i12', 'i13']) k: tester.getRect(find.text(k)),
    };

    items = [...items]..removeWhere((k) => k == 'i6' || k == 'i9' || k == 'i12');
    await tester.pumpWidget(grid(items));
    await tester.pump(duration ~/ 2);
    final ghosts = find.text('ghost');
    expect(ghosts, findsNWidgets(3));
    expect({for (var i = 0; i < 3; i++) tester.getRect(ghosts.at(i))}, {rects['i6'], rects['i9'], rects['i12']});
    // A survivor between ghosts stays put while they animate.
    expect(tester.getRect(find.text('i13')), rects['i13']);

    await tester.pumpAndSettle();
    expect(find.text('ghost'), findsNothing);
    // Three slots collapsed ahead of i13: it lands where i10 was.
    expect(tester.getRect(find.text('i13')), rects['i10']);
  });

  testWidgets('an animated insertion fades in', (tester) async {
    await setUp(tester);
    var items = [for (var i = 0; i < 60; i++) 'i$i'];
    await tester.pumpWidget(grid(items));
    await tester.pumpAndSettle();
    final slot = tester.getRect(find.text('i7'));

    items = [...items]..insert(7, 'new');
    await tester.pumpWidget(grid(items));
    await tester.pump(duration ~/ 2);
    // The opacity layer a tile sits in, between it and the sliver.
    OpacityLayer? opacityLayerOf(String tile) {
      RenderObject? node = tester.renderObject(find.text(tile));
      while (node != null && node is! RenderSliver) {
        final layer = node.debugLayer;
        if (layer is OpacityLayer) return layer;
        node = node.parent;
      }
      return null;
    }

    // Half way in: partly transparent, and smaller than its slot, about
    // the slot's centre. A tile that was already there has no such layer.
    expect(opacityLayerOf('new')?.alpha, inExclusiveRange(0, 255));
    expect(opacityLayerOf('i8'), isNull);
    final arriving = tester.getRect(find.text('new'));
    expect(arriving.center.dx, closeTo(slot.center.dx, 1e-6));
    expect(arriving.center.dy, closeTo(slot.center.dy, 1e-6));

    await tester.pumpAndSettle();
    // Landed: full size, and no opacity layer left behind.
    expect(opacityLayerOf('new'), isNull);
    final landed = tester.getRect(find.text('new'));
    expect(landed.center.dx, closeTo(slot.center.dx, 1e-6));
    expect(landed.center.dy, closeTo(slot.center.dy, 1e-6));
    expect(arriving.width, lessThan(landed.width));
  });

  testWidgets('a tile that is arriving takes taps where it is painted', (tester) async {
    await setUp(tester);
    var items = [for (var i = 0; i < 60; i++) 'i$i'];
    await tester.pumpWidget(grid(items));
    await tester.pumpAndSettle();
    final slot = tester.getRect(find.text('i7'));

    items = [...items]..insert(7, 'new');
    await tester.pumpWidget(grid(items));
    await tester.pump(duration ~/ 2);
    // The centre of the slot is inside the scaled tile.
    final hit = tester.hitTestOnBinding(slot.center);
    final text = tester.renderObject(find.text('new'));
    expect(hit.path.any((entry) => entry.target == text), isTrue);
    // A corner of the slot is outside it: the tile is half its size.
    final corner = tester.hitTestOnBinding(slot.topLeft + const Offset(1, 1));
    expect(corner.path.any((entry) => entry.target == text), isFalse);
  });

  testWidgets('keyed tiles relocate without remounting', (tester) async {
    await setUp(tester);
    var items = [for (var i = 0; i < 60; i++) 'i$i'];
    await tester.pumpWidget(grid(items));
    await tester.pumpAndSettle();
    final mounted = {..._Tile.inits};
    _Tile.inits.clear();

    // Prepend two items: every visible survivor shifts two slots.
    items = ['p0', 'p1', ...items];
    await tester.pumpWidget(grid(items));
    await tester.pumpAndSettle();
    // Only the new tiles (and any row newly scrolled into the cache
    // extent) mount — no survivor is rebuilt from scratch.
    expect(_Tile.inits.intersection(mounted), isEmpty);
    expect(_Tile.inits, containsAll(['p0', 'p1']));
  });
}

final class _Tile extends StatefulWidget {
  const _Tile(this.id);

  final String id;

  static final inits = <String>{};

  @override
  State<_Tile> createState() => _TileState();
}

final class _TileState extends State<_Tile> {
  @override
  void initState() {
    super.initState();
    _Tile.inits.add(widget.id);
  }

  @override
  Widget build(BuildContext context) => ColoredBox(color: const Color(0xFF808080), child: Text(widget.id));
}
