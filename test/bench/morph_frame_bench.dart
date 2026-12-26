// Per-frame cost benchmark — not part of the default suite (no `_test`
// suffix). Run explicitly:
//
//   flutter test test/bench/morph_frame_bench.dart
//
// `flutter test` runs JIT/debug, so absolute numbers are pessimistic; use
// it to compare before/after a change on the same machine. Real frame
// budgets need `flutter run --profile` on a device.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _size = Size(390, 844);
const _ladder = [1, 3, 5, 16];
const _itemCount = 50000;

void main() {
  test('engine: PinchMorph.frame() sweep 3→0 (16→1 columns)', () {
    final stops = [for (final c in _ladder) MorphGridStop(c, _size.width, spacing: 2, aspect: c == 1 ? 4 / 3 : 1)];
    final morph = PinchMorph()
      ..begin(
        stops: stops,
        startStop: 3,
        focalIndex: 20000,
        focalFraction: const Offset(0.5, 0.5),
        focalPoint: const Offset(195, 420),
        startScroll: stops[3].tileTop(20000, 0) - 400,
        minScroll: 0,
        trailing: 0,
        itemCount: _itemCount,
        origin: 0,
        headerOrigin: 0,
        viewport: _size,
      );
    addTearDown(morph.dispose);

    const steps = 600;
    bool isStart(int i) => i % 40 == 0;
    // Warm-up (JIT).
    for (var i = 0; i < steps; i++) {
      morph.set(level: 3 - 3 * i / steps);
      morph.frame(isStart);
    }
    final sw = Stopwatch()..start();
    var tiles = 0;
    const rounds = 5;
    for (var r = 0; r < rounds; r++) {
      for (var i = 0; i < steps; i++) {
        morph.set(level: 3 - 3 * i / steps);
        tiles += morph.frame(isStart).tiles.length;
        // The overlay reads the painted set every layout.
        morph.visibleIndices.length;
      }
    }
    sw.stop();
    final frames = rounds * steps;
    // ignore: avoid_print
    print(
      'BENCH engine: ${(sw.elapsedMicroseconds / frames).toStringAsFixed(1)} µs/frame, '
      '${(tiles / frames).toStringAsFixed(0)} tiles/frame avg',
    );
  });

  testWidgets('overlay: decoded-image pinch 16→1 columns', (tester) async {
    tester.view.physicalSize = _size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    // One 512² image (1 MB) served for every index: the overlay's sticky
    // cache accounts bytes per index, so the 48 MB budget overflows after
    // ~48 tiles and the eviction path runs every frame — the regime a
    // real gallery hits at the 1–3 column stops.
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 512, 512), ui.Paint()..color = const Color(0xFF336699));
    final image = await recorder.endRecording().toImage(512, 512);
    addTearDown(image.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CupertinoGrid(
            itemCount: _itemCount,
            columnCounts: _ladder,
            initialColumns: 16,
            itemBuilder: (context, index, targetSize) => const ColoredBox(color: Color(0xFF888888)),
            overlayImageFor: (index, targetSize) => image,
            sectionLabelFor: (index) => index % 40 == 0 ? 'S${index ~/ 40}' : null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final samples = <int>[];
    Future<void> pinch({bool record = true}) async {
      final a = await tester.createGesture();
      final b = await tester.createGesture();
      await a.down(const Offset(185, 420));
      await b.down(const Offset(205, 420));
      await tester.pump();
      const steps = 240;
      for (var i = 1; i <= steps; i++) {
        // Spread 20 → 380 px: geometric sweep across the whole ladder.
        final half = 10 * math.pow(19, i / steps).toDouble();
        await a.moveTo(Offset(195 - half, 420));
        await b.moveTo(Offset(195 + half, 420));
        final sw = Stopwatch()..start();
        await tester.pump(const Duration(milliseconds: 8));
        if (record) samples.add(sw.elapsedMicroseconds);
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
    }

    Future<void> remount(int r) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CupertinoGrid(
              key: ValueKey(r),
              itemCount: _itemCount,
              columnCounts: _ladder,
              initialColumns: 16,
              itemBuilder: (context, index, targetSize) => const ColoredBox(color: Color(0xFF888888)),
              overlayImageFor: (index, targetSize) => image,
              sectionLabelFor: (index) => index % 40 == 0 ? 'S${index ~/ 40}' : null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pinch(record: false); // warm-up
    for (var r = 0; r < 5; r++) {
      await remount(r);
      await pinch();
    }
    samples.sort();
    // ignore: avoid_print
    print(
      'BENCH overlay: median ${samples[samples.length ~/ 2]} µs, '
      'p90 ${samples[samples.length * 9 ~/ 10]} µs per pinch frame (pump incl. layout+paint)',
    );
  });

  testWidgets('pagination: append 500-item pages to a 50k library', (tester) async {
    Widget grid(List<int> items) => MaterialApp(
      home: Scaffold(
        body: CupertinoGrid(
          itemCount: items.length,
          columnCounts: _ladder,
          initialColumns: 16,
          minLabelColumns: 1,
          itemKey: (index) => items[index],
          itemsVersion: items,
          itemBuilder: (context, index, targetSize) => const ColoredBox(color: Color(0xFF888888)),
          sectionLabelFor: (index) => items[index] % 40 == 0 ? 'S${items[index] ~/ 40}' : null,
        ),
      ),
    );
    var items = [for (var i = 0; i < _itemCount; i++) i];
    await tester.pumpWidget(grid(items));
    await tester.pumpAndSettle();
    final samples = <int>[];
    for (var page = 0; page < 20; page++) {
      final from = items.length;
      items = [...items, for (var i = from; i < from + 500; i++) i];
      final sw = Stopwatch()..start();
      await tester.pumpWidget(grid(items));
      samples.add(sw.elapsedMicroseconds);
    }
    samples.sort();
    // ignore: avoid_print
    print('BENCH pagination: median ${samples[samples.length ~/ 2]} µs per page build');
  });
}
