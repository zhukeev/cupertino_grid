import 'dart:ui' as ui;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Records how far the swap is on each frame, and the fields asked for.
final class _Recorder implements TonedTileMorphEffect {
  final painted = <double>[];
  int flows = 0;

  /// The fields asked for before the first pair was painted.
  int? flowsBeforeSwap;

  @override
  void paintTonedPair(
    ui.Canvas canvas, {
    required ui.Image from,
    required ui.Image to,
    required TileTone? fromTone,
    required TileTone? toTone,
    required ui.Image? flow,
    required double flowShare,
    required ui.Rect rect,
    required double t,
  }) {
    flowsBeforeSwap ??= flows;
    painted.add(t);
  }

  @override
  Future<ui.Image?> flowImage(ui.Image from, ui.Image to) async {
    flows++;
    return null;
  }

  @override
  void paint(
    ui.Canvas canvas, {
    required ui.Image image,
    required ui.Rect rect,
    required double progress,
    ui.Offset focal = Offset.zero,
    double opacity = 1.0,
  }) {}

  @override
  void paintPair(
    ui.Canvas canvas, {
    required ui.Image from,
    required ui.Image to,
    required ui.Image? flow,
    required ui.Rect rect,
    required double t,
    required double progress,
    ui.Offset focal = Offset.zero,
  }) {}

  @override
  void dispose() {}
}

/// A quick pinch is over long before the swap. It used to be cut short there,
/// so the photos changed in a frame or two and no morph was seen.
void main() {
  const frame = Duration(microseconds: 8333);

  /// Pinches from [start] columns, [from] to [to] pixels between the fingers,
  /// and returns the swap's progress frame by frame.
  Future<(List<double>, _Recorder, int)> pinch(
    WidgetTester tester, {
    required int start,
    required double from,
    required double to,
    required int milliseconds,
  }) async {
    tester.view
      ..physicalSize = const Size(402, 874)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final photos = (await tester.runAsync(() async {
      return [
        for (var i = 0; i < 40; i++)
          await () {
            final recorder = ui.PictureRecorder();
            ui.Canvas(
              recorder,
            ).drawRect(const Rect.fromLTWH(0, 0, 4, 4), ui.Paint()..color = Color.fromARGB(255, i * 6, 0, 0));
            return recorder.endRecording().toImage(4, 4);
          }(),
      ];
    }))!;
    addTearDown(() {
      for (final photo in photos) {
        photo.dispose();
      }
    });
    final effect = _Recorder();
    var columns = start;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setOuter) => CupertinoGrid(
              itemCount: 1200,
              columnCountsForWidth: (w) => const [16, 5, 3, 1],
              columns: columns,
              onColumnsChanged: (c) => setOuter(() => columns = c),
              overlayImageFor: (index, targetSize) => photos[index % photos.length],
              overlayTileEffect: effect,
              tileAspect: (_) => 1,
              style: const PinchMorphStyle(photoSwapDuration: Duration(milliseconds: 250)),
              itemBuilder: (context, index, targetSize) => const ColoredBox(color: Color(0xFF888888)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    var now = Duration.zero;
    final one = await tester.createGesture(), two = await tester.createGesture();
    await one.down(Offset(201 - from / 2, 437), timeStamp: now);
    await two.down(Offset(201 + from / 2, 437), timeStamp: now);
    await tester.pump();
    final swap = <double>[];
    Future<void> step() async {
      effect.painted.clear();
      await tester.pump(frame);
      if (effect.painted.isNotEmpty) swap.add(effect.painted.first);
    }

    final moves = (milliseconds * 1000 / frame.inMicroseconds).round();
    for (var i = 1; i <= moves; i++) {
      now += frame;
      final apart = from + (to - from) * i / moves;
      await one.moveTo(Offset(201 - apart / 2, 437), timeStamp: now);
      await two.moveTo(Offset(201 + apart / 2, 437), timeStamp: now);
      await step();
    }
    await one.up(timeStamp: now);
    await two.up(timeStamp: now);
    for (var i = 0; i < 60; i++) {
      await step();
    }
    await tester.pumpAndSettle();
    return (swap, effect, columns);
  }

  // The fingers of 3 -> 5 and 5 -> 3 go a little past the stop; those of the
  // others run into the end of the ladder.
  for (final (start, end, from, to) in [
    (3, 5, 260.0, 150.0),
    (5, 3, 150.0, 260.0),
    (3, 1, 90.0, 300.0),
    (16, 5, 90.0, 316.0),
    (5, 16, 300.0, 90.0),
  ]) {
    testWidgets('a quick pinch $start -> $end shows the whole swap', (tester) async {
      for (final milliseconds in [150, 300]) {
        final (swap, _, landed) = await pinch(tester, start: start, from: from, to: to, milliseconds: milliseconds);
        expect(landed, end);
        expect(swap.where((t) => t > 0.05 && t < 0.95).length, greaterThan(20), reason: '$milliseconds ms: $swap');
        for (var i = 1; i < swap.length; i++) {
          expect(swap[i] - swap[i - 1], inInclusiveRange(0, 0.07), reason: 'no jump, $milliseconds ms: $swap');
        }
      }
    });
  }

  testWidgets('tiles that shrink too small to show movement get no field', (tester) async {
    final (swap, small, _) = await pinch(tester, start: 5, from: 300, to: 90, milliseconds: 300);
    expect(swap, isNotEmpty);
    expect(small.flows, 0);
    final (_, large, _) = await pinch(tester, start: 5, from: 150, to: 260, milliseconds: 300);
    expect(large.flows, greaterThan(0));
  });

  testWidgets('from 16 columns to 5 the fields are asked for before the photos change', (tester) async {
    final (swap, effect, landed) = await pinch(tester, start: 16, from: 90, to: 316, milliseconds: 300);
    expect(landed, 5);
    expect(swap, isNotEmpty);
    expect(effect.flowsBeforeSwap, greaterThan(20));
  });
}
