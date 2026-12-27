import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show immutable;

import 'tile_morph_effect.dart';

/// The overall colour of a photo: per channel (red, green, blue, each 0..1)
/// the average and how far the photo spreads around it.
@immutable
final class TileTone {
  /// Creates a tone from per-channel values in red, green, blue order.
  const TileTone({required this.mean, required this.spread});

  /// Average per channel.
  final (double, double, double) mean;

  /// Standard deviation per channel.
  final (double, double, double) spread;

  /// Pixels a side a photo is shrunk to before it is measured.
  static const _cell = 8;

  /// Photos in one row of the shared picture.
  static const _perRow = 32;

  /// Measures [images] together: one small offscreen picture holds all of
  /// them, so any number costs one pass and one readback. The result is in
  /// the order of [images].
  static Future<List<TileTone>> measure(List<ui.Image> images) async {
    if (images.isEmpty) return const [];
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;
    for (var i = 0; i < images.length; i++) {
      final image = images[i];
      final side = math.min(image.width, image.height).toDouble();
      canvas.drawImageRect(
        image,
        ui.Rect.fromLTWH((image.width - side) / 2, (image.height - side) / 2, side, side),
        ui.Rect.fromLTWH((i % _perRow) * _cell * 1.0, (i ~/ _perRow) * _cell * 1.0, _cell * 1.0, _cell * 1.0),
        paint,
      );
    }
    final width = math.min(images.length, _perRow) * _cell;
    final height = ((images.length - 1) ~/ _perRow + 1) * _cell;
    final picture = recorder.endRecording();
    final ui.Image shrunk;
    try {
      shrunk = await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
    final ByteData? data;
    try {
      data = await shrunk.toByteData();
    } finally {
      shrunk.dispose();
    }
    if (data == null) throw StateError('could not read the measured photos back');
    final pixels = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    return [
      for (var i = 0; i < images.length; i++)
        _read(pixels, width, left: (i % _perRow) * _cell, top: (i ~/ _perRow) * _cell),
    ];
  }

  static TileTone _read(Uint8List pixels, int width, {required int left, required int top}) {
    (double, double) channel(int offset) {
      var sum = 0.0, squares = 0.0;
      for (var y = top; y < top + _cell; y++) {
        for (var x = left; x < left + _cell; x++) {
          final value = pixels[(y * width + x) * 4 + offset] / 255;
          sum += value;
          squares += value * value;
        }
      }
      const count = _cell * _cell;
      final mean = sum / count;
      return (mean, math.sqrt(math.max(0, squares / count - mean * mean)));
    }

    final (r, dr) = channel(0);
    final (g, dg) = channel(1);
    final (b, db) = channel(2);
    return TileTone(mean: (r, g, b), spread: (dr, dg, db));
  }
}

/// A [TileMorphEffect] whose swap pairs also use the tone of both photos.
///
/// The grid measures the photos of a swap when it begins and calls
/// [paintTonedPair] in place of [paintPair]. [flowImage] is asked only for
/// tiles large enough to show movement.
abstract interface class TonedTileMorphEffect implements TileMorphEffect {
  /// Paints [from] turning into [to] in [rect]; [t] is the swap's progress
  /// (0..1). A tone is null until its photo is measured, for the first few
  /// frames of a swap: paint the photo as it is then. [flow] is null until
  /// [flowImage] has answered; [flowShare] then rises from 0 to 1, so a field
  /// that arrives halfway through a swap does not make the photo jump.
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
  });
}
