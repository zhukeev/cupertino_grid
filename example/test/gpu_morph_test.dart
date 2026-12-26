import 'dart:ui' as ui;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:cupertino_grid/gpu_morph.dart';
import 'package:flutter_test/flutter_test.dart';

const _red = ui.Color(0xFFFF0000);
const _blue = ui.Color(0xFF0000FF);

Future<ui.Image> _solid(ui.Color color) => _record((canvas) => canvas.drawPaint(ui.Paint()..color = color));

Future<ui.Image> _record(void Function(ui.Canvas canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(ui.Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(32, 32);
  picture.dispose();
  return image;
}

Future<ui.Color> _centre(ui.Image image) async {
  final data = (await image.toByteData())!;
  final i = (16 * 32 + 16) * 4;
  return ui.Color.fromARGB(data.getUint8(i + 3), data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
}

void main() {
  // Runs here, not in the package: only a dependent app bundles the shaders
  // under the `packages/cupertino_grid/…` keys that load() asks for.
  test('GpuTileMorphEffect loads from an app and swaps one photo for the other', () async {
    final TileMorphEffect effect = await GpuTileMorphEffect.load();
    addTearDown(effect.dispose);
    final from = await _solid(_red);
    final to = await _solid(_blue);
    final flow = await effect.flowImage(from, to);
    expect(flow, isNotNull);

    const rect = ui.Rect.fromLTWH(0, 0, 32, 32);
    final lone = await _record((canvas) => effect.paint(canvas, image: from, rect: rect, progress: 0));
    final landed = await _record(
      (canvas) => effect.paintPair(canvas, from: from, to: to, flow: flow, rect: rect, t: 1, progress: 1),
    );

    expect(await _centre(lone), _red);
    expect(await _centre(landed), _blue);
  });
}
