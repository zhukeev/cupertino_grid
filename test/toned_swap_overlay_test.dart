import 'dart:ui' as ui;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Records what the grid hands to a toned effect.
final class _Recorder implements TonedTileMorphEffect {
  final pairs = <({ui.Image from, ui.Image to, TileTone? fromTone, TileTone? toTone})>[];
  int flows = 0;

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
  }) => pairs.add((from: from, to: to, fromTone: fromTone, toTone: toTone));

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
  }) => fail('a toned effect paints its pairs through paintTonedPair');

  @override
  void dispose() {}
}

void main() {
  /// Drawing and reading back both finish on the engine, outside the test's
  /// fake time, one after the other. No time passes for the swap.
  Future<void> letMeasuringLand(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
  }

  /// Every photo is a flat grey of its own, so a tone names its photo.
  Future<(TestGesture, TestGesture, _Recorder, List<ui.Image>)> pinchToTheMiddle(WidgetTester tester) async {
    final photos = (await tester.runAsync(() async {
      return [
        for (var i = 0; i < 120; i++)
          await () {
            final recorder = ui.PictureRecorder();
            ui.Canvas(
              recorder,
            ).drawRect(const Rect.fromLTWH(0, 0, 16, 16), ui.Paint()..color = Color.fromARGB(255, i * 2, i * 2, i * 2));
            return recorder.endRecording().toImage(16, 16);
          }(),
      ];
    }))!;
    addTearDown(() {
      for (final photo in photos) {
        photo.dispose();
      }
    });
    final effect = _Recorder();
    var columns = 3;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setOuter) => CupertinoGrid(
              itemCount: photos.length,
              columnCountsForWidth: (w) => const [5, 3, 1],
              columns: columns,
              onColumnsChanged: (c) => setOuter(() => columns = c),
              overlayImageFor: (index, targetSize) => photos[index],
              overlayTileEffect: effect,
              style: const PinchMorphStyle(photoSwapDuration: Duration(milliseconds: 250)),
              itemBuilder: (context, index, targetSize) => const ColoredBox(color: Color(0xFF888888)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final one = await tester.createGesture(), two = await tester.createGesture();
    await one.down(const Offset(140, 400));
    await two.down(const Offset(260, 400));
    await tester.pump();
    // Stops well short of the next density, where no swap is left to paint.
    for (var i = 1; i <= 5; i++) {
      await one.moveTo(Offset(140 + 4.0 * i, 400));
      await two.moveTo(Offset(260 - 4.0 * i, 400));
      await tester.pump(const Duration(milliseconds: 16));
    }
    return (one, two, effect, photos);
  }

  testWidgets('a swap paints with the tones of its own two photos', (tester) async {
    final (one, two, effect, photos) = await pinchToTheMiddle(tester);
    expect(effect.pairs, isNotEmpty, reason: 'the pinch must pass the middle');
    expect(effect.pairs.first.fromTone, isNull, reason: 'nothing is measured on the first frame');

    effect.pairs.clear();
    await letMeasuringLand(tester);

    expect(effect.pairs, isNotEmpty, reason: 'landed tones repaint a held pinch');
    effect.pairs.removeWhere((pair) => pair.fromTone == null || pair.toTone == null);
    expect(effect.pairs, isNotEmpty);
    double grey(ui.Image image) => photos.indexWhere(image.isCloneOf) * 2 / 255;
    for (final pair in effect.pairs) {
      expect(pair.fromTone!.mean.$1, closeTo(grey(pair.from), .01));
      expect(pair.toTone!.mean.$1, closeTo(grey(pair.to), .01));
    }
    expect(effect.flows, greaterThan(0), reason: 'these tiles are large enough to show movement');

    await one.up();
    await two.up();
    await tester.pumpAndSettle();
  });

  testWidgets('tones that land after the grid is gone are dropped', (tester) async {
    final (_, _, effect, _) = await pinchToTheMiddle(tester);
    expect(effect.pairs, isNotEmpty);
    await tester.pumpWidget(const SizedBox());
    effect.pairs.clear();
    await letMeasuringLand(tester);
    expect(effect.pairs, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
