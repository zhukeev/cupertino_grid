import 'dart:ui' as ui;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:cupertino_grid/gpu_morph.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ui.Image> _image(int width, int height, void Function(ui.Canvas canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(ui.Canvas(recorder));
  final image = await recorder.endRecording().toImage(width, height);
  addTearDown(image.dispose);
  return image;
}

Future<ui.Image> _solid(ui.Color color) =>
    _image(32, 32, (canvas) => canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 32, 32), ui.Paint()..color = color));

void main() {
  test('a flat photo has its colour as the mean and no spread', () async {
    final tone = (await TileTone.measure([await _solid(const ui.Color(0xFFFF8000))])).single;
    expect(tone.mean.$1, closeTo(1, .01));
    expect(tone.mean.$2, closeTo(.5, .01));
    expect(tone.mean.$3, closeTo(0, .01));
    expect(tone.spread.$1, closeTo(0, .01));
  });

  test('a half black, half white photo spreads as far as it can', () async {
    final image = await _image(64, 64, (canvas) {
      canvas
        ..drawRect(const ui.Rect.fromLTWH(0, 0, 64, 64), ui.Paint()..color = const ui.Color(0xFF000000))
        ..drawRect(const ui.Rect.fromLTWH(0, 0, 32, 64), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
    });
    final tone = (await TileTone.measure([image])).single;
    expect(tone.mean.$1, closeTo(.5, .03));
    expect(tone.spread.$1, closeTo(.5, .03));
  });

  test('only the square centre of a photo counts, as in its tile', () async {
    final image = await _image(96, 32, (canvas) {
      canvas
        ..drawRect(const ui.Rect.fromLTWH(0, 0, 96, 32), ui.Paint()..color = const ui.Color(0xFF000000))
        ..drawRect(const ui.Rect.fromLTWH(32, 0, 32, 32), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
    });
    expect((await TileTone.measure([image])).single.mean.$1, greaterThan(.9));
  });

  test('photos measured together keep their order past one row', () async {
    final images = [for (var i = 0; i < 70; i++) await _solid(ui.Color.fromARGB(255, i * 3, 0, 255 - i * 3))];
    final tones = await TileTone.measure(images);
    expect(tones, hasLength(70));
    for (var i = 0; i < 70; i++) {
      expect(tones[i].mean.$1, closeTo(i * 3 / 255, .01), reason: 'photo $i');
    }
    expect(await TileTone.measure(const []), isEmpty);
  });

  group('recolour', () {
    const dark = (0.2, 0.10), light = (0.7, 0.13);
    (double, double) seen((double, double) photo, double c) {
      final (gain, shift) = GpuToneSwapEffect.recolour(photo.$1, photo.$2, a: dark, b: light, c: c);
      return (photo.$1 * gain + shift, photo.$2 * gain);
    }

    test('leaves a photo alone at its own end', () {
      for (final (photo, c) in const [(dark, 0.0), (light, 1.0)]) {
        final (gain, shift) = GpuToneSwapEffect.recolour(photo.$1, photo.$2, a: dark, b: light, c: c);
        expect(gain, closeTo(1, 1e-9));
        expect(shift, closeTo(0, 1e-9));
      }
    });

    test('gives both photos one brightness and contrast on the way', () {
      for (final c in const [0.0, 0.3, 0.5, 0.8, 1.0]) {
        final a = seen(dark, c), b = seen(light, c);
        expect(a.$1, closeTo(b.$1, 1e-9), reason: 'mean at $c');
        expect(a.$2, closeTo(b.$2, 1e-9), reason: 'spread at $c');
      }
    });

    test('bends contrast only so far, and survives a flat photo', () {
      final (gain, shift) = GpuToneSwapEffect.recolour(0.5, 0, a: (0.5, 0), b: (0.5, 0.4), c: 1);
      expect(gain, lessThanOrEqualTo(1.4));
      expect(shift.isFinite, isTrue);
    });
  });
}
