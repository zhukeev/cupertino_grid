import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../tile_tone.dart';
import 'gpu_tile_morph_effect.dart';

/// A photo swap that flows and changes colour on the way.
///
/// The content of the departing photo moves toward where the arriving one has
/// something alike, along a smoothed field, so it bends and does not tear.
/// Both photos are recoloured toward one shared palette meanwhile. Until the
/// field of a pair is ready, and on tiles too small to show movement, the pair
/// only changes colour and dissolves. Lone tiles paint like
/// [GpuTileMorphEffect]'s.
///
/// It reads best with `PinchMorphStyle.photoSwapDuration` above zero, around
/// 250 ms: a quick pinch then still shows the swap, and held fingers never
/// hold two photos half blended. The caller owns the instance and calls
/// [dispose] when the grid is gone.
final class GpuToneSwapEffect implements TonedTileMorphEffect {
  GpuToneSwapEffect._(this._shader, this._smooth, this._lone);

  /// Package asset key for [ui.FragmentProgram.fromAsset].
  static const asset = 'packages/cupertino_grid/shaders/tone_swap.frag';

  /// Package asset key of the pass that smooths a pair's field.
  static const smoothAsset = 'packages/cupertino_grid/shaders/flow_smooth.frag';

  final ui.FragmentShader _shader;
  final ui.FragmentProgram _smooth;
  final GpuTileMorphEffect _lone;

  /// Loads the package's shaders. Throws when one is unavailable — pass no
  /// effect then, and the grid keeps its plain draw.
  static Future<GpuToneSwapEffect> load() async {
    final program = await ui.FragmentProgram.fromAsset(asset);
    final smooth = await ui.FragmentProgram.fromAsset(smoothAsset);
    return GpuToneSwapEffect._(program.fragmentShader(), smooth, await GpuTileMorphEffect.load());
  }

  /// The palette is done changing here, while the arriving photo is still
  /// coming in.
  static const _colourEnd = 0.7;

  /// The content changes over between these two.
  static const _contentStart = 0.05;
  static const _contentEnd = 0.95;

  /// How far contrast may bend: a flat photo next to a stark one would
  /// otherwise show its noise.
  static const _maxGain = 1.4;

  /// Below this a channel is flat and its contrast means nothing.
  static const _minSpread = 0.02;

  /// How widely a pair's field is averaged, in photo widths: about a face.
  static const _flowSigma = 0.22;

  /// Makes up for how much the averaging shortens the paths.
  static const _flowGain = 1.8;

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
    final target = spreadA + (spreadB - spreadA) * c;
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
    required ui.Image? flow,
    required double flowShare,
    required ui.Rect rect,
    required double t,
  }) {
    if (rect.isEmpty || !rect.isFinite) return;
    _shader
      ..setFloat(0, rect.width)
      ..setFloat(1, rect.height)
      ..setFloat(10, _smoothstep(0, 1, t))
      ..setFloat(11, _smoothstep(_contentStart, _contentEnd, t))
      ..setFloat(12, flow == null ? 0 : flowShare);
    _putSource(2, from, rect.size);
    _putSource(6, to, rect.size);
    if (fromTone == null || toTone == null) {
      for (var channel = 0; channel < 3; channel++) {
        _shader
          ..setFloat(13 + channel, 1)
          ..setFloat(16 + channel, 0)
          ..setFloat(19 + channel, 1)
          ..setFloat(22 + channel, 0);
      }
    } else {
      final c = _smoothstep(0, _colourEnd, t);
      _putChannel(0, (fromTone.mean.$1, fromTone.spread.$1), (toTone.mean.$1, toTone.spread.$1), c);
      _putChannel(1, (fromTone.mean.$2, fromTone.spread.$2), (toTone.mean.$2, toTone.spread.$2), c);
      _putChannel(2, (fromTone.mean.$3, fromTone.spread.$3), (toTone.mean.$3, toTone.spread.$3), c);
    }
    _shader
      ..setImageSampler(0, from, filterQuality: ui.FilterQuality.medium)
      ..setImageSampler(1, to, filterQuality: ui.FilterQuality.medium)
      ..setImageSampler(2, flow ?? from, filterQuality: ui.FilterQuality.low);
    canvas
      ..save()
      ..translate(rect.left, rect.top)
      ..drawRect(ui.Offset.zero & rect.size, ui.Paint()..shader = _shader)
      ..restore();
  }

  void _putChannel(int channel, (double, double) a, (double, double) b, double c) {
    final (gainFrom, shiftFrom) = recolour(a.$1, a.$2, a: a, b: b, c: c);
    final (gainTo, shiftTo) = recolour(b.$1, b.$2, a: a, b: b, c: c);
    _shader
      ..setFloat(13 + channel, gainFrom)
      ..setFloat(16 + channel, shiftFrom)
      ..setFloat(19 + channel, gainTo)
      ..setFloat(22 + channel, shiftTo);
  }

  /// Puts the centre crop that covers [size], in texture coordinates.
  void _putSource(int at, ui.Image image, ui.Size size) {
    final wanted = size.width / size.height, has = image.width / image.height;
    final w = has > wanted ? wanted / has : 1.0, h = has > wanted ? 1.0 : has / wanted;
    _shader
      ..setFloat(at, (1 - w) / 2)
      ..setFloat(at + 1, (1 - h) / 2)
      ..setFloat(at + 2, w)
      ..setFloat(at + 3, h);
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
  }) => paintTonedPair(
    canvas,
    from: from,
    to: to,
    fromTone: null,
    toTone: null,
    flow: flow,
    flowShare: 1,
    rect: rect,
    t: t,
  );

  @override
  Future<ui.Image?> flowImage(ui.Image from, ui.Image to) async {
    final matches = await _lone.flowImage(from, to);
    if (matches == null) return null;
    final size = ui.Size(matches.width.toDouble(), matches.height.toDouble());
    final shader = _smooth.fragmentShader()
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, _flowSigma)
      ..setFloat(3, _flowGain)
      ..setImageSampler(0, matches, filterQuality: ui.FilterQuality.low);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(ui.Offset.zero & size, ui.Paint()..shader = shader);
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(matches.width, matches.height);
    } finally {
      picture.dispose();
      shader.dispose();
      matches.dispose();
    }
  }

  @override
  void dispose() {
    _shader.dispose();
    _lone.dispose();
  }
}
