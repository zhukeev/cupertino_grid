import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../tile_tone.dart';
import 'gpu_tile_morph_effect.dart';

/// A calm photo swap: colour first, content after.
///
/// Both photos of a swap are recoloured toward one shared palette, then one
/// dissolves into the other. No part of a photo moves, so nothing tears, and
/// it needs no work per pair ahead of the swap. Lone tiles paint like
/// [GpuTileMorphEffect]'s.
///
/// It reads best with `PinchMorphStyle.photoSwapDuration` above zero, around
/// 250 ms: held fingers then never hold two photos half blended. The caller
/// owns the instance and calls [dispose] when the grid is gone.
final class GpuToneSwapEffect implements TonedTileMorphEffect {
  GpuToneSwapEffect._(this._shader, this._lone);

  /// Package asset key for [ui.FragmentProgram.fromAsset].
  static const asset = 'packages/cupertino_grid/shaders/tone_swap.frag';

  final ui.FragmentShader _shader;
  final GpuTileMorphEffect _lone;

  /// Loads the package's shaders. Throws when one is unavailable — pass no
  /// effect then, and the grid keeps its plain draw.
  static Future<GpuToneSwapEffect> load() async {
    final program = await ui.FragmentProgram.fromAsset(asset);
    return GpuToneSwapEffect._(program.fragmentShader(), await GpuTileMorphEffect.load());
  }

  /// The palette is done changing here, while the arriving photo is still
  /// coming in.
  static const _colourEnd = 0.75;

  /// The content changes over between these two.
  static const _contentStart = 0.25;
  static const _contentEnd = 0.95;

  /// How far contrast may bend: a flat photo next to a stark one would
  /// otherwise show its noise.
  static const _maxGain = 1.4;

  /// Below this a channel is flat and its contrast means nothing.
  static const _minSpread = 0.02;

  static double _smoothstep(double from, double to, double x) {
    final t = ((x - from) / (to - from)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  /// Recolours one channel of a photo with [mean] and [spread] to the palette
  /// [c] of the way from A to B, as `value * gain + shift`.
  @visibleForTesting
  static (double gain, double shift) recolour(
    double mean,
    double spread, {
    required (double mean, double spread) a,
    required (double mean, double spread) b,
    required double c,
  }) {
    final targetMean = a.$1 + (b.$1 - a.$1) * c;
    final spreadA = math.max(a.$2, _minSpread), spreadB = math.max(b.$2, _minSpread);
    final target = spreadA * math.pow(spreadB / spreadA, c);
    final gain = (target / math.max(spread, _minSpread)).clamp(1 / _maxGain, _maxGain).toDouble();
    return (gain, targetMean - mean * gain);
  }

  @override
  void paintTonedPair(
    ui.Canvas canvas, {
    required ui.Image from,
    required ui.Image to,
    required TileTone? fromTone,
    required TileTone? toTone,
    required ui.Rect rect,
    required double t,
  }) {
    if (rect.isEmpty || !rect.isFinite) return;
    final (ax, ay, aw, ah) = _source(from, rect.size);
    final (bx, by, bw, bh) = _source(to, rect.size);
    var i = 0;
    void put(double value) => _shader.setFloat(i++, value);
    put(rect.width);
    put(rect.height);
    put(ax);
    put(ay);
    put(aw);
    put(ah);
    put(bx);
    put(by);
    put(bw);
    put(bh);
    put(_smoothstep(_contentStart, _contentEnd, t));
    if (fromTone == null || toTone == null) {
      for (var photo = 0; photo < 2; photo++) {
        for (final value in const [1.0, 1.0, 1.0, 0.0, 0.0, 0.0]) {
          put(value);
        }
      }
    } else {
      final c = _smoothstep(0, _colourEnd, t);
      final a = _channels(fromTone), b = _channels(toTone);
      for (final photo in [a, b]) {
        final bent = [for (var k = 0; k < 3; k++) recolour(photo[k].$1, photo[k].$2, a: a[k], b: b[k], c: c)];
        for (final (gain, _) in bent) {
          put(gain);
        }
        for (final (_, shift) in bent) {
          put(shift);
        }
      }
    }
    _shader
      ..setImageSampler(0, from, filterQuality: ui.FilterQuality.medium)
      ..setImageSampler(1, to, filterQuality: ui.FilterQuality.medium);
    canvas
      ..save()
      ..translate(rect.left, rect.top)
      ..drawRect(ui.Offset.zero & rect.size, ui.Paint()..shader = _shader)
      ..restore();
  }

  static List<(double, double)> _channels(TileTone tone) => [
    (tone.mean.$1, tone.spread.$1),
    (tone.mean.$2, tone.spread.$2),
    (tone.mean.$3, tone.spread.$3),
  ];

  /// The centre crop that covers [size], in texture coordinates.
  static (double, double, double, double) _source(ui.Image image, ui.Size size) {
    final wanted = size.width / size.height, has = image.width / image.height;
    final w = has > wanted ? wanted / has : 1.0, h = has > wanted ? 1.0 : has / wanted;
    return ((1 - w) / 2, (1 - h) / 2, w, h);
  }

  @override
  void paint(
    ui.Canvas canvas, {
    required ui.Image image,
    required ui.Rect rect,
    required double progress,
    ui.Offset focal = const ui.Offset(0.5, 0.5),
    double opacity = 1.0,
  }) => _lone.paint(canvas, image: image, rect: rect, progress: progress, focal: focal, opacity: opacity);

  @override
  void paintPair(
    ui.Canvas canvas, {
    required ui.Image from,
    required ui.Image to,
    required ui.Image? flow,
    required ui.Rect rect,
    required double t,
    required double progress,
    ui.Offset focal = const ui.Offset(0.5, 0.5),
  }) => paintTonedPair(canvas, from: from, to: to, fromTone: null, toTone: null, rect: rect, t: t);

  @override
  Future<ui.Image?> flowImage(ui.Image from, ui.Image to) async => null;

  @override
  void dispose() {
    _shader.dispose();
    _lone.dispose();
  }
}
