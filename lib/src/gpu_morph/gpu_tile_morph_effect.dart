import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../tile_morph_effect.dart';
import 'flow_match.dart';

/// Runtime-shader [TileMorphEffect] for decoded grid tiles.
///
/// Single tiles sample through a focal-relative warp plus a pixel-granular
/// dissolve (every fragment is fully one photo, never a 50% wash). Tiles
/// that swap photos paint through [paintPair]: a block-matched flow field
/// bends the departing image toward the arriving image's structure while
/// the arriving image unbends out of it — a real content transform, not a
/// crossfade.
///
/// Strictly opt-in: geometry, tile identity, and swap timing stay with the
/// grid — this only changes how an emitted tile's pixels resolve. The
/// caller owns the instance and calls [dispose] when the grid is gone.
final class GpuTileMorphEffect implements TileMorphEffect {
  GpuTileMorphEffect._(this._shader, this._flowProgram);

  /// Package asset key for [ui.FragmentProgram.fromAsset].
  static const asset = 'packages/cupertino_grid/shaders/tile_morph.frag';

  /// Package asset key for the flow-match shader — a separate asset so a
  /// missing/uncompilable matcher can degrade to the CPU path without
  /// taking the morph shader with it.
  static const flowAsset = 'packages/cupertino_grid/shaders/flow_match.frag';

  final ui.FragmentShader _shader;

  /// The block-match program used by [flowImage] — null when the asset
  /// failed to load (CPU matcher stays the fallback).
  final ui.FragmentProgram? _flowProgram;

  /// Loads the package fragment shaders. Throws when the morph shader is
  /// unavailable — pass no effect then, and the grid keeps its plain draw.
  static Future<GpuTileMorphEffect> load() async {
    final program = await ui.FragmentProgram.fromAsset(asset);
    ui.FragmentProgram? flow;
    try {
      flow = await ui.FragmentProgram.fromAsset(flowAsset);
    } catch (_) {
      flow = null;
    }
    return GpuTileMorphEffect._(program.fragmentShader(), flow);
  }

  /// Computes the 24×24 block-match field [paintPair] warps along —
  /// through the GPU matcher when [flowAsset] loaded, otherwise the CPU
  /// isolate fallback in `flow_match.dart`.
  @override
  Future<ui.Image?> flowImage(ui.Image from, ui.Image to) => computeFlowImage(from, to, program: _flowProgram);

  static ui.Rect _coverSource(ui.Image image, ui.Size size) {
    final srcSize = ui.Size(image.width.toDouble(), image.height.toDouble());
    return Alignment.center.inscribe(applyBoxFit(BoxFit.cover, srcSize, size).source, ui.Offset.zero & srcSize);
  }

  /// Paints [image] into [rect] through the warp + dissolve path.
  ///
  /// [progress] drives the melt envelope (neutral at both endpoints).
  /// [focal] is normalized tile-local UV (0..1). [opacity] is consumed as
  /// the dissolve threshold rather than an alpha multiplier.
  @override
  void paint(
    ui.Canvas canvas, {
    required ui.Image image,
    required ui.Rect rect,
    required double progress,
    ui.Offset focal = const ui.Offset(0.5, 0.5),
    double opacity = 1.0,
  }) {
    if (rect.isEmpty || !rect.isFinite || image.width <= 0 || image.height <= 0) {
      return;
    }

    final src = _coverSource(image, rect.size);
    final srcSize = ui.Size(image.width.toDouble(), image.height.toDouble());
    _shader
      ..setFloat(0, rect.width)
      ..setFloat(1, rect.height)
      ..setFloat(2, progress.clamp(0.0, 1.0).toDouble())
      ..setFloat(3, focal.dx.clamp(0.0, 1.0).toDouble())
      ..setFloat(4, focal.dy.clamp(0.0, 1.0).toDouble())
      ..setFloat(5, src.left / srcSize.width)
      ..setFloat(6, src.top / srcSize.height)
      ..setFloat(7, src.width / srcSize.width)
      ..setFloat(8, src.height / srcSize.height)
      ..setFloat(9, opacity.clamp(0.0, 1.0).toDouble())
      ..setFloat(10, 0.0)
      ..setFloat(11, 0.0)
      ..setFloat(12, 0.0)
      ..setFloat(13, 0.0)
      ..setFloat(14, 0.0)
      ..setFloat(15, 0.0)
      ..setFloat(16, 0.0)
      ..setImageSampler(0, image, filterQuality: ui.FilterQuality.medium)
      ..setImageSampler(1, image, filterQuality: ui.FilterQuality.medium)
      ..setImageSampler(2, image, filterQuality: ui.FilterQuality.medium);

    _draw(canvas, rect);
  }

  /// Paints a swap pair: [from] morphs into [to] across [t] (0..1).
  ///
  /// [flow] is the precomputed 24×24 field from [flowImage]; while it is absent the pair degrades
  /// to a luminance-gated two-texture blend.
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
  }) {
    if (rect.isEmpty || !rect.isFinite || t <= 0.001) {
      return;
    }

    final fromSize = ui.Size(from.width.toDouble(), from.height.toDouble());
    final toSize = ui.Size(to.width.toDouble(), to.height.toDouble());
    final srcFrom = _coverSource(from, rect.size);
    final srcTo = _coverSource(to, rect.size);
    _shader
      ..setFloat(0, rect.width)
      ..setFloat(1, rect.height)
      ..setFloat(2, progress.clamp(0.0, 1.0).toDouble())
      ..setFloat(3, focal.dx.clamp(0.0, 1.0).toDouble())
      ..setFloat(4, focal.dy.clamp(0.0, 1.0).toDouble())
      ..setFloat(5, srcFrom.left / fromSize.width)
      ..setFloat(6, srcFrom.top / fromSize.height)
      ..setFloat(7, srcFrom.width / fromSize.width)
      ..setFloat(8, srcFrom.height / fromSize.height)
      ..setFloat(9, 0.0)
      ..setFloat(10, 1.0)
      ..setFloat(11, srcTo.left / toSize.width)
      ..setFloat(12, srcTo.top / toSize.height)
      ..setFloat(13, srcTo.width / toSize.width)
      ..setFloat(14, srcTo.height / toSize.height)
      ..setFloat(15, t.clamp(0.0, 1.0).toDouble())
      ..setFloat(16, flow == null ? 0.0 : 1.0)
      ..setImageSampler(0, from, filterQuality: ui.FilterQuality.medium)
      ..setImageSampler(1, to, filterQuality: ui.FilterQuality.medium)
      ..setImageSampler(2, flow ?? from, filterQuality: ui.FilterQuality.low);

    _draw(canvas, rect);
  }

  void _draw(ui.Canvas canvas, ui.Rect rect) {
    final paint = ui.Paint()..shader = _shader;
    canvas
      ..save()
      ..translate(rect.left, rect.top)
      ..drawRect(ui.Rect.fromLTWH(0, 0, rect.width, rect.height), paint)
      ..restore();
  }

  /// Releases the native shader resources.
  @override
  void dispose() => _shader.dispose();
}
