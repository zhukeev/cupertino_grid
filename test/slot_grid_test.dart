import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The committed grid's own sliver (it replaced `SliverAnimatedGrid`):
/// removed items animate out at the place they had while the tiles around
/// glide over it, inserted items fade in, one controller drives a whole batch,
/// and keyed tiles relocate without remounting.
void main() {
  const viewport = Size(390, 780);
  const duration = Duration(milliseconds: 200);

  Widget grid(
    List<String> items, {
    int columns = 5,
    bool reversed = false,
    TextDirection textDirection = TextDirection.ltr,
    ScrollController? scrollController,
    ValueChanged<String>? onTap,
    Widget Function(BuildContext context, int index, Animation<double> animation)? removedItemBuilder,
  }) => MaterialApp(
    home: Directionality(
      textDirection: textDirection,
      child: Scaffold(
        body: CupertinoGrid(
          itemCount: items.length,
          columnCounts: const [3, 5],
          columns: columns,
          reverse: reversed,
          mirrorRows: reversed,
          scrollController: scrollController,
          itemKey: (index) => items[index],
          itemsVersion: items,
          changeAnimationDuration: duration,
          itemBuilder: (context, index, targetSize) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap?.call(items[index]),
            child: _Tile(items[index]),
          ),
          removedItemBuilder: removedItemBuilder,
        ),
      ),
    ),
  );

  Future<void> setUp(WidgetTester tester) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    _Tile.inits.clear();
    _Tile.builds.clear();
  }

  final sixty = [for (var i = 0; i < 60; i++) 'i$i'];

  /// Where every tile on the screen is painted, by its item.
  Map<String, Rect> places(WidgetTester tester) => {
    for (final tile in tester.widgetList<_Tile>(find.byType(_Tile)))
      if (tester.getRect(find.byWidget(tile)) case final rect when rect.overlaps(Offset.zero & viewport)) tile.id: rect,
  };

  void expectSamePlaces(Map<String, Rect> actual, Map<String, Rect> expected, {double within = 0.01}) {
    for (final MapEntry(:key, :value) in expected.entries) {
      final place = actual[key];
      expect(place, isNotNull, reason: '$key is gone');
      expect((place!.topLeft - value.topLeft).distance, lessThan(within), reason: '$key: $place, not $value');
    }
  }

  testWidgets('a removed tile shrinks where it was, and the ones after it close the gap', (tester) async {
    await setUp(tester);
    await tester.pumpWidget(grid(sixty));
    final before = places(tester);

    final items = [...sixty]..remove('i7');
    _Tile.inits.clear();
    await tester.pumpWidget(grid(items));
    // The first frame looks like the last one of the full list.
    expectSamePlaces(places(tester), before);

    await tester.pump(duration ~/ 4);
    final removed = tester.getRect(find.byTile('i7'));
    expect(removed.width, inExclusiveRange(0, before['i7']!.width));
    expect((removed.center - before['i7']!.center).distance, lessThan(0.01));
    // A neighbour is on its way, and so is the first tile of the next row.
    final next = tester.getRect(find.byTile('i8'));
    expect(next.left, inExclusiveRange(before['i7']!.left, before['i8']!.left));
    expect(next.top, moreOrLessEquals(before['i8']!.top));
    final wrapped = tester.getRect(find.byTile('i10'));
    expect(wrapped.top, inExclusiveRange(before['i9']!.top, before['i10']!.top));
    expect(wrapped.left, inExclusiveRange(before['i10']!.left, before['i9']!.left));
    // What was in front of it stays.
    expect(tester.getRect(find.byTile('i6')), before['i6']);
    // It is the tile that was there, not a new one without its picture.
    expect(_Tile.inits, isNot(contains('i7')));

    await tester.pumpAndSettle();
    expect(find.byTile('i7'), findsNothing);
    expectSamePlaces(places(tester), {
      'i6': before['i6']!,
      'i8': before['i7']!,
      'i9': before['i8']!,
      'i10': before['i9']!,
      'i11': before['i10']!,
    });
  });

  testWidgets('removedItemBuilder draws what leaves', (tester) async {
    await setUp(tester);
    Widget build(List<String> items) => grid(
      items,
      removedItemBuilder: (context, index, animation) => FadeTransition(
        opacity: animation,
        child: ColoredBox(color: const Color(0xFFFF0000), child: Text('ghost of $index')),
      ),
    );
    await tester.pumpWidget(build(sixty));
    final place = tester.getRect(find.byTile('i7'));

    await tester.pumpWidget(build([...sixty]..remove('i7')));
    await tester.pump(duration ~/ 2);
    final ghost = find.text('ghost of 7');
    expect(tester.getRect(ghost), place);
    expect(
      tester
          .widget<FadeTransition>(find.ancestor(of: ghost, matching: find.byType(FadeTransition)).first)
          .opacity
          .value,
      inExclusiveRange(0.0, 1.0),
    );
    expect(find.byTile('i7'), findsNothing);

    await tester.pumpAndSettle();
    expect(ghost, findsNothing);
  });

  testWidgets('a batch of removals runs as one animation and keeps order', (tester) async {
    await setUp(tester);
    await tester.pumpWidget(grid(sixty));
    final before = places(tester);

    final items = [...sixty]..removeWhere((k) => k == 'i6' || k == 'i9' || k == 'i12');
    await tester.pumpWidget(grid(items));
    await tester.pump(duration ~/ 2);
    for (final id in ['i6', 'i9', 'i12']) {
      expect((tester.getRect(find.byTile(id)).center - before[id]!.center).distance, lessThan(0.01));
    }

    await tester.pumpAndSettle();
    for (final id in ['i6', 'i9', 'i12']) {
      expect(find.byTile(id), findsNothing);
    }
    // Three slots closed ahead of i13: it lands where i10 was.
    expectSamePlaces(places(tester), {'i13': before['i10']!});
  });

  for (final reversed in [false, true]) {
    testWidgets('a tile leaves in the middle of a scrolled ${reversed ? 'reversed and mirrored ' : ''}grid', (
      tester,
    ) async {
      await setUp(tester);
      final scroll = ScrollController(initialScrollOffset: 1000);
      addTearDown(scroll.dispose);
      var items = [for (var i = 0; i < 300; i++) 'i$i'];
      await tester.pumpWidget(grid(items, reversed: reversed, scrollController: scroll));
      // Also the first tile of the row at the edge, which the grid holds on to.
      for (final pick in [0, 12, 21]) {
        final before = places(tester);
        final onScreen = items.where(before.containsKey).toList();
        final gone = onScreen[pick];
        items = [...items]..remove(gone);
        await tester.pumpWidget(grid(items, reversed: reversed, scrollController: scroll));
        expectSamePlaces(places(tester), before);

        await tester.pumpAndSettle();
        expect(find.byTile(gone), findsNothing);
        final after = places(tester);
        // The tiles before it have not moved, and each of the others took the
        // place of the one before it. The end of a mirrored list has an order
        // of its own, far from here.
        expectSamePlaces(after, {
          for (final id in onScreen.take(pick)) id: before[id]!,
          for (var i = pick + 1; i < onScreen.length; i++) onScreen[i]: before[onScreen[i - 1]]!,
        });
      }
    });
  }

  testWidgets('tiles close the gap from the other side where the text runs from right to left', (tester) async {
    await setUp(tester);
    await tester.pumpWidget(grid(sixty, textDirection: TextDirection.rtl));
    final before = places(tester);
    expect(before['i7']!.left, greaterThan(before['i8']!.left));

    await tester.pumpWidget(grid([...sixty]..remove('i7'), textDirection: TextDirection.rtl));
    expectSamePlaces(places(tester), before);
    await tester.pumpAndSettle();
    expectSamePlaces(places(tester), {'i8': before['i7']!});
  });

  testWidgets('the tiles around are painted elsewhere and not built again', (tester) async {
    await setUp(tester);
    await tester.pumpWidget(grid(sixty));
    await tester.pumpWidget(grid([...sixty]..remove('i7')));
    _Tile.builds.clear();
    for (var i = 0; i < 5; i++) {
      await tester.pump(duration ~/ 10);
    }
    expect(_Tile.builds, isEmpty);
    await tester.pumpAndSettle();
  });

  testWidgets('the next row is there from the start and comes up from below', (tester) async {
    await setUp(tester);
    await tester.pumpWidget(grid(sixty, columns: 3));
    final before = places(tester);
    final onScreen = sixty.where(before.containsKey).toList();
    final firstBelow = sixty[onScreen.length];

    await tester.pumpWidget(grid([...sixty]..removeRange(0, 3), columns: 3));
    await tester.pump(duration ~/ 2);
    final coming = tester.getRect(find.byTile(firstBelow));
    await tester.pumpAndSettle();
    final landed = tester.getRect(find.byTile(firstBelow));
    expect(landed.overlaps(Offset.zero & viewport), isTrue);
    expect(coming.top, greaterThan(landed.top));
  });

  testWidgets('a tile on its way out takes no tap and is not read out', (tester) async {
    await setUp(tester);
    final semantics = tester.ensureSemantics();
    final taps = <String>[];
    final thirty = sixty.sublist(0, 30);
    await tester.pumpWidget(grid(thirty, onTap: taps.add));
    final place = tester.getRect(find.byTile('i29'));
    expect(find.bySemanticsLabel('i29'), findsOneWidget);

    await tester.pumpWidget(grid([...thirty]..remove('i29'), onTap: taps.add));
    await tester.pump(duration ~/ 10);
    expect(find.byTile('i29'), findsOneWidget);
    await tester.tapAt(place.center);
    expect(taps, isEmpty);
    expect(find.bySemanticsLabel('i29'), findsNothing);
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('a page does not fly from a tile that is on its way out', (tester) async {
    await setUp(tester);
    final flown = <String>[];
    Widget heroes(List<String> items) => MaterialApp(
      home: Scaffold(
        body: CupertinoGrid(
          itemCount: items.length,
          columnCounts: const [3, 5],
          columns: 5,
          itemKey: (index) => items[index],
          itemsVersion: items,
          changeAnimationDuration: const Duration(seconds: 2),
          itemBuilder: (context, index, targetSize) => Hero(tag: items[index], child: _Tile(items[index])),
        ),
      ),
    );
    await tester.pumpWidget(heroes(sixty));
    await tester.pumpWidget(heroes([...sixty]..remove('i7')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byTile('i7'), findsOneWidget);

    for (final tag in ['i7', 'i8']) {
      final navigator = tester.state<NavigatorState>(find.byType(Navigator))
        ..push(
          PageRouteBuilder<void>(
            opaque: false,
            pageBuilder: (_, _, _) => Center(
              child: Hero(
                tag: tag,
                flightShuttleBuilder: (_, _, _, _, _) {
                  flown.add(tag);
                  return const SizedBox();
                },
                child: const SizedBox.square(dimension: 300),
              ),
            ),
          ),
        ).ignore();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      navigator.pop();
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(flown.toSet(), {'i8'});
    await tester.pumpAndSettle();
  });

  testWidgets('an item that comes back while it leaves turns around', (tester) async {
    await setUp(tester);
    await tester.pumpWidget(grid(sixty));
    final before = places(tester);
    _Tile.inits.clear();

    await tester.pumpWidget(grid([...sixty]..remove('i7')));
    await tester.pump(duration ~/ 4);
    final leaving = tester.getRect(find.byTile('i7'));
    final neighbour = tester.getRect(find.byTile('i8'));

    await tester.pumpWidget(grid([...sixty]));
    // No jump: it goes on from the size it had, and so do the others.
    expect(tester.getRect(find.byTile('i7')).width, moreOrLessEquals(leaving.width, epsilon: 0.5));
    expect((tester.getRect(find.byTile('i8')).topLeft - neighbour.topLeft).distance, lessThan(0.5));

    await tester.pumpAndSettle();
    expectSamePlaces(places(tester), before);
    expect(_Tile.inits, isNot(contains('i7')));
  });

  testWidgets('a second removal goes on from where the tiles are', (tester) async {
    await setUp(tester);
    await tester.pumpWidget(grid(sixty));
    await tester.pumpWidget(grid([...sixty]..remove('i7')));
    await tester.pump(duration ~/ 4);
    final midway = places(tester);

    final items = [...sixty]
      ..remove('i7')
      ..remove('i3');
    await tester.pumpWidget(grid(items));
    expectSamePlaces(places(tester), midway, within: 0.5);

    await tester.pumpAndSettle();
    final settled = places(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(grid(items));
    expectSamePlaces(settled, places(tester));
  });

  testWidgets('another density ends the change at once', (tester) async {
    await setUp(tester);
    final items = [...sixty]..remove('i7');
    await tester.pumpWidget(grid(sixty));
    await tester.pumpWidget(grid(items));
    await tester.pump(duration ~/ 4);
    await tester.pumpWidget(grid(items, columns: 3));
    final switched = places(tester);
    expect(find.byTile('i7'), findsNothing);

    await tester.pumpAndSettle();
    expectSamePlaces(places(tester), switched);
  });

  testWidgets('what nobody sees changes without an animation', (tester) async {
    await setUp(tester);
    final scroll = ScrollController(initialScrollOffset: 1500);
    addTearDown(scroll.dispose);
    final items = [for (var i = 0; i < 300; i++) 'i$i'];
    await tester.pumpWidget(grid(items, scrollController: scroll));
    await tester.pumpWidget(grid([...items]..remove('i2'), scrollController: scroll));
    final changed = places(tester);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpAndSettle();
    expectSamePlaces(places(tester), changed);
  });

  testWidgets('items that arrive past the edge move the tiles at once', (tester) async {
    await setUp(tester);
    // The row at the edge shows a line of its last pixels.
    final scroll = ScrollController(initialScrollOffset: 77.6 * 5 - 2);
    addTearDown(scroll.dispose);
    final items = [for (var i = 0; i < 300; i++) 'i$i'];
    await tester.pumpWidget(grid(items, scrollController: scroll));
    await tester.pumpWidget(grid([...items]..insertAll(20, ['new1', 'new2']), scrollController: scroll));
    final changed = places(tester);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpAndSettle();
    expectSamePlaces(places(tester), changed);
  });

  testWidgets('an animated insertion fades in', (tester) async {
    await setUp(tester);
    var items = sixty;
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
    var items = sixty;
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
    var items = sixty;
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

extension on CommonFinders {
  Finder byTile(String id) => byWidgetPredicate((widget) => widget is _Tile && widget.id == id);
}

final class _Tile extends StatefulWidget {
  const _Tile(this.id);

  final String id;

  static final inits = <String>{};
  static final builds = <String>[];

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
  Widget build(BuildContext context) {
    _Tile.builds.add(widget.id);
    return ColoredBox(
      color: const Color(0xFF808080),
      child: SizedBox.expand(child: Text(widget.id)),
    );
  }
}
