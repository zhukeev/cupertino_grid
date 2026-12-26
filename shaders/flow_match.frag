#include <flutter/runtime_effect.glsl>

// Coarse A→B motion field for the content-aware tile morph — the GPU
// twin of _matchFlow in flow_match.dart. One fragment per flow cell:
// search a ±9-cell neighborhood of the destination grid for the best
// 3×3 patch by *normalized cross-correlation* — mean removal makes the
// match structure-aware rather than brightness-aware, so an edge maps
// to an edge even across different exposures. A mild distance prior
// keeps the field coherent. R/G encode displacement remapped from
// ±kUvMax (9/24) into 0..1 — tile_morph.frag decodes it identically —
// and B stores the winning patch's correlation (0..1), which the
// consumer uses to gate the warp per pixel: confident matches morph,
// unconfident ones fall back to a plain blend.

uniform vec2 uSize;          // (flowGridSize, flowGridSize)
uniform sampler2D uFrom;     // departing image, full resolution
uniform sampler2D uTo;       // arriving image, full resolution

out vec4 fragColor;

const float kSearch = 9.0;
const float kUvMax = kSearch / 24.0;
// Distance prior on a correlation scale — a candidate one max-range
// away needs ~0.12 better correlation than a zero-offset match to win.
const float kDistPrior = 0.12;

void main() {
  vec2 cell = FlutterFragCoord().xy;   // 0.5 .. 23.5 grid coordinates
  float bestScore = -2.0;              // ncc ∈ [-1,1] minus prior
  float bestNcc = 0.0;
  vec2 bestOff = vec2(0.0);

  // Patch mean for the source cell — constant across all candidates.
  float ma = 0.0;
  for (int py = -1; py <= 1; ++py) {
    for (int px = -1; px <= 1; ++px) {
      ma += dot(texture(uFrom, (cell + vec2(float(px), float(py))) / uSize).rgb,
                vec3(0.2126, 0.7152, 0.0722));
    }
  }
  ma /= 9.0;

  for (int dy = -9; dy <= 9; ++dy) {
    for (int dx = -9; dx <= 9; ++dx) {
      vec2 cand = cell + vec2(float(dx), float(dy));
      if (cand.x < 0.5 || cand.y < 0.5 || cand.x > 23.5 || cand.y > 23.5) {
        continue;
      }
      float mb = 0.0;
      for (int py = -1; py <= 1; ++py) {
        for (int px = -1; px <= 1; ++px) {
          mb += dot(texture(uTo, (cand + vec2(float(px), float(py))) / uSize).rgb,
                    vec3(0.2126, 0.7152, 0.0722));
        }
      }
      mb /= 9.0;
      float num = 0.0;
      float da = 0.0;
      float db = 0.0;
      for (int py = -1; py <= 1; ++py) {
        for (int px = -1; px <= 1; ++px) {
          vec2 o = vec2(float(px), float(py));
          float a = dot(texture(uFrom, (cell + o) / uSize).rgb,
                        vec3(0.2126, 0.7152, 0.0722)) - ma;
          float b = dot(texture(uTo, (cand + o) / uSize).rgb,
                        vec3(0.2126, 0.7152, 0.0722)) - mb;
          num += a * b;
          da += a * a;
          db += b * b;
        }
      }
      float denom = sqrt(da * db);
      // Flat patches (denom ~ 0) carry no structure — treat as uncorrelated.
      float ncc = denom > 1e-6 ? num / denom : 0.0;
      float dist = length(vec2(float(dx), float(dy)));
      float score = ncc - kDistPrior * (dist / kSearch);
      if (score > bestScore) {
        bestScore = score;
        bestNcc = ncc;
        bestOff = vec2(float(dx), float(dy));
      }
    }
  }

  vec2 flow = bestOff / uSize;                    // cell offsets → UV units
  vec2 enc = clamp(flow / kUvMax, -1.0, 1.0) * 0.5 + 0.5;
  fragColor = vec4(enc, clamp(bestNcc, 0.0, 1.0), 1.0);
}
