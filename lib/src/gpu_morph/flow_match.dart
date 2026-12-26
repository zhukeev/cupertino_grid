import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Coarse A→B motion field for the content-aware tile morph.
///
/// Both images are downsampled to a small luminance grid; every source
/// cell then searches a neighborhood of the destination grid for the
/// closest-matching patch ("white pixels go toward white pixels"). The
/// raw vectors are blurred so neighboring content travels coherently —
/// the result reads as a melt toward matching structure rather than
/// scattered teleportation.
const int flowGridSize = 24;

const int _search = 9;

/// Spatial prior — weak preference for nearby matches so the field reads
/// as coherent regional warps instead of scattered teleportation, while a
/// genuinely better distant match can still win.
const double _prior = 150.0;

/// Encode/decode scale — |flow| maxes at _search/flowGridSize UV units.
const double _flowUvMax = _search / flowGridSize;

typedef _FlowInput = ({Uint8List px});

/// Block-matches [from]→[to] and returns the field as a
/// [flowGridSize]×[flowGridSize] texture. R/G encode displacement in
/// normalized UV units, remapped from ±[_flowUvMax] into 0..1.
///
/// When [program] (the flow_match shader) is supplied the whole match
/// runs as a single 24×24 offscreen fragment pass — no readback, no
/// isolate — which lands in about a frame. Without it we fall back to
/// a GPU downscale plus an isolate matcher: a 48×24 readback (~18KB,
/// still ~70× cheaper than two full-res ones) and CPU block-match.
Future<ui.Image?> computeFlowImage(ui.Image from, ui.Image to, {ui.FragmentProgram? program}) async {
  if (program != null) {
    final shader = program.fragmentShader()
      ..setFloat(0, flowGridSize.toDouble())
      ..setFloat(1, flowGridSize.toDouble())
      ..setImageSampler(0, from, filterQuality: ui.FilterQuality.medium)
      ..setImageSampler(1, to, filterQuality: ui.FilterQuality.medium);
    try {
      final recorder = ui.PictureRecorder();
      ui.Canvas(
        recorder,
      ).drawRect(const ui.Rect.fromLTWH(0, 0, flowGridSize * 1.0, flowGridSize * 1.0), ui.Paint()..shader = shader);
      return await recorder.endRecording().toImage(flowGridSize, flowGridSize);
    } finally {
      shader.dispose();
    }
  }
  return _computeFlowImageCpu(from, to);
}

Future<ui.Image?> _computeFlowImageCpu(ui.Image from, ui.Image to) async {
  const g = flowGridSize;
  const gd = g + 0.0;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;
  canvas.drawImageRect(
    from,
    ui.Offset.zero & ui.Size(from.width.toDouble(), from.height.toDouble()),
    const ui.Rect.fromLTWH(0, 0, gd, gd),
    paint,
  );
  canvas.drawImageRect(
    to,
    ui.Offset.zero & ui.Size(to.width.toDouble(), to.height.toDouble()),
    const ui.Rect.fromLTWH(gd, 0, gd, gd),
    paint,
  );
  final small = await recorder.endRecording().toImage(g * 2, g);
  final data = await small.toByteData();
  small.dispose();
  if (data == null) return null;

  final bytes = await compute(_matchFlow, (px: data.buffer.asUint8List()));

  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(bytes, flowGridSize, flowGridSize, ui.PixelFormat.rgba8888, completer.complete);
  return completer.future;
}

Uint8List _matchFlow(_FlowInput input) {
  const g = flowGridSize;

  // The readback is a 48×24 strip — A in the left half, B in the right —
  // so each 24-wide grid steps across the full 48-wide row.
  List<double> lumaGrid(int x0) {
    final px = input.px;
    final grid = List<double>.filled(g * g, 0.0);
    for (var y = 0; y < g; y++) {
      for (var x = 0; x < g; x++) {
        final p = (y * g * 2 + x0 + x) * 4;
        grid[y * g + x] = px[p] * 0.2126 + px[p + 1] * 0.7152 + px[p + 2] * 0.0722;
      }
    }
    return grid;
  }

  final ga = lumaGrid(0);
  final gb = lumaGrid(g);
  final fx = List<double>.filled(g * g, 0.0);
  final fy = List<double>.filled(g * g, 0.0);

  double patch(List<double> grid, int cx, int cy, int dx, int dy) {
    final px = (cx + dx).clamp(0, g - 1);
    final py = (cy + dy).clamp(0, g - 1);
    return grid[py * g + px];
  }

  for (var y = 0; y < g; y++) {
    for (var x = 0; x < g; x++) {
      var bestX = x;
      var bestY = y;
      var bestSsd = double.infinity;
      final y0 = (y - _search).clamp(0, g - 1);
      final y1 = (y + _search).clamp(0, g - 1);
      final x0 = (x - _search).clamp(0, g - 1);
      final x1 = (x + _search).clamp(0, g - 1);
      for (var cy = y0; cy <= y1; cy++) {
        for (var cx = x0; cx <= x1; cx++) {
          var ssd = 0.0;
          for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -1; dx <= 1; dx++) {
              final d = patch(ga, x, y, dx, dy) - patch(gb, cx, cy, dx, dy);
              ssd += d * d;
            }
          }
          ssd += _prior * ((cx - x) * (cx - x) + (cy - y) * (cy - y));
          if (ssd < bestSsd) {
            bestSsd = ssd;
            bestX = cx;
            bestY = cy;
          }
        }
      }
      fx[y * g + x] = (bestX - x) / g;
      fy[y * g + x] = (bestY - y) / g;
    }
  }

  // One 3x3 blur keeps neighbouring blocks travelling together without
  // collapsing the field toward zero.
  for (var pass = 0; pass < 1; pass++) {
    final sx = List<double>.of(fx);
    final sy = List<double>.of(fy);
    for (var y = 0; y < g; y++) {
      for (var x = 0; x < g; x++) {
        var ax = 0.0;
        var ay = 0.0;
        var n = 0;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            final px = x + dx;
            final py = y + dy;
            if (px < 0 || px >= g || py < 0 || py >= g) continue;
            ax += sx[py * g + px];
            ay += sy[py * g + px];
            n++;
          }
        }
        fx[y * g + x] = ax / n;
        fy[y * g + x] = ay / n;
      }
    }
  }

  final out = Uint8List(g * g * 4);
  for (var i = 0; i < g * g; i++) {
    out[i * 4] = ((fx[i] / _flowUvMax).clamp(-1.0, 1.0) * 0.5 + 0.5) * 255.0 ~/ 1;
    out[i * 4 + 1] = ((fy[i] / _flowUvMax).clamp(-1.0, 1.0) * 0.5 + 0.5) * 255.0 ~/ 1;
    // B is the match-confidence channel consumed as a warp gate — this
    // matcher predates it, so it reports full confidence to keep its
    // historical behaviour rather than silently degrading to blends.
    out[i * 4 + 2] = 255;
    out[i * 4 + 3] = 255;
  }
  return out;
}
