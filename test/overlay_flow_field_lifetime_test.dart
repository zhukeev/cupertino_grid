import 'dart:async';
import 'dart:ui' as ui;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  /// A flow field whose compute lands after the overlay is gone has no
  /// owner left to dispose it: the overlay must dispose it on arrival and
  /// must not relayout a dead render object.
  testWidgets('flow field landing after the overlay unmounts is disposed', (tester) async {
    final picture = ui.PictureRecorder();
    ui.Canvas(picture).drawRect(const Rect.fromLTWH(0, 0, 1, 1), ui.Paint()..color = const Color(0xFF336699));
    final source = await picture.endRecording().toImage(1, 1);
    addTearDown(source.dispose);

    final pending = <Completer<ui.Image?>>[];
    final effect = TileMorphEffect.callbacks(
      paint: (canvas, {required image, required rect, required progress, focal = Offset.zero, opacity = 1.0}) {},
      paintPair:
          (
            canvas, {
            required from,
            required to,
            required flow,
            required rect,
            required t,
            required progress,
            focal = Offset.zero,
          }) {},
      flowImage: (from, to) {
        final completer = Completer<ui.Image?>();
        pending.add(completer);
        return completer.future;
      },
    );

    final assets = [for (var i = 0; i < 120; i++) 'item-$i'];
    var columns = 3;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setOuter) => CupertinoGrid(
              itemCount: assets.length,
              columnCountsForWidth: (w) => const [16, 5, 3, 1],
              columns: columns,
              onColumnsChanged: (c) => setOuter(() => columns = c),
              itemKey: (index) => assets[index],
              itemsVersion: assets,
              overlayImageFor: (index, targetSize) => source,
              overlayTileEffect: effect,
              itemBuilder: (context, index, targetSize) => const ColoredBox(color: Color(0xFF888888)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final finger1 = await tester.createGesture();
    final finger2 = await tester.createGesture();
    await finger1.down(const Offset(140, 400));
    await finger2.down(const Offset(260, 400));
    await tester.pump();
    for (var i = 1; i <= 10; i++) {
      await finger1.moveTo(Offset(140 + 7.0 * i, 400));
      await finger2.moveTo(Offset(260 - 7.0 * i, 400));
      await tester.pump();
    }
    expect(pending, isNotEmpty, reason: 'the sweep must start flow computes');

    // Tear the overlay down mid-gesture, then let every compute land.
    await tester.pumpWidget(const SizedBox());
    final fields = <ui.Image>[];
    for (final completer in pending) {
      final field = source.clone();
      fields.add(field);
      completer.complete(field);
    }
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(fields.where((f) => !f.debugDisposed), isEmpty);
  });
}
