import 'dart:ui' as ui;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The emitter keeps zero-opacity "carrier" tiles in the frame (they hold
/// item identity for keyed children across the swap) — ~40% of a 16 → 1
/// zoom's tiles. They must cost nothing at paint time: no draw call may be
/// issued for a tile whose alpha rounds to zero.
void main() {
  testWidgets('mid-pinch overlay issues no zero-alpha image draws', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 8, 8), ui.Paint()..color = const Color(0xFF336699));
    final image = await recorder.endRecording().toImage(8, 8);
    addTearDown(image.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CupertinoGrid(
            itemCount: 2000,
            columnCounts: const [1, 3, 5, 16],
            initialColumns: 16,
            itemBuilder: (context, index, targetSize) => const ColoredBox(color: Color(0xFF808080)),
            overlayImageFor: (index, targetSize) => image,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Spread (zoom in, 16 → 5) and hold inside the interval.
    final a = await tester.createGesture();
    final b = await tester.createGesture();
    await a.down(const Offset(175, 420));
    await b.down(const Offset(215, 420));
    await tester.pump();
    var zeroAlphaDraws = 0;
    var draws = 0;
    for (final half in [24.0, 30.0, 36.0, 44.0, 52.0, 60.0]) {
      await a.moveTo(Offset(195 - half, 420));
      await b.moveTo(Offset(195 + half, 420));
      await tester.pump(const Duration(milliseconds: 16));
      final overlay = tester.allRenderObjects.firstWhere((r) => r.runtimeType.toString() == '_RenderMorphOverlay');
      expect(
        overlay,
        paints..everything((method, args) {
          if (method == #drawImageRect) {
            draws++;
            if ((args[3] as Paint).color.a * 255 < 0.5) zeroAlphaDraws++;
          }
          return true;
        }),
      );
    }
    expect(draws, greaterThan(0), reason: 'the overlay must paint image tiles mid-pinch');
    expect(zeroAlphaDraws, 0, reason: 'invisible tiles were drawn');

    await a.up();
    await b.up();
    await tester.pumpAndSettle();
  });
}
