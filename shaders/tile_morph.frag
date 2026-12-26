#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uProgress;
uniform vec2 uFocal;
uniform vec4 uSrcFrom;
uniform float uOpacity;
uniform float uHasPair;
uniform vec4 uSrcTo;
uniform float uT;
uniform float uHasFlow;
uniform sampler2D uFrom;
uniform sampler2D uTo;
uniform sampler2D uFlow;

out vec4 fragColor;

const float MAX_FLOW = 0.375;
const float FLOW_CAP = 0.6;   // ceiling on |flow| in fractions of MAX_FLOW
const float CELL = 0.04;      // ~flow-texture cell size in UV units
const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

float hash(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x),
             f.y);
}

vec2 flowAt(vec2 p) {
  return texture(uFlow, clamp(p, 0.0, 1.0)).rg * 2.0 - 1.0;
}

// xy = displacement, z = confidence (match peak * field coherence * edge)
vec3 sampleFlow(vec2 p) {
  p = clamp(p, 0.0, 1.0);
  vec4 ft = texture(uFlow, p);
  vec2 f = ft.rg * 2.0 - 1.0;

  // Coherence: how little the neighbours disagree with the centre.
  float dev = 0.0;
  dev = max(dev, length(flowAt(p + vec2( CELL, 0.0)) - f));
  dev = max(dev, length(flowAt(p + vec2(-CELL, 0.0)) - f));
  dev = max(dev, length(flowAt(p + vec2(0.0,  CELL)) - f));
  dev = max(dev, length(flowAt(p + vec2(0.0, -CELL)) - f));
  float coherence = 1.0 - smoothstep(0.15, 0.5, dev);

  float conf = smoothstep(0.35, 0.75, ft.b) * coherence;
  vec2 e = min(p, 1.0 - p);
  conf *= smoothstep(0.0, 0.08, min(e.x, e.y));

  f /= max(1.0, length(f) / FLOW_CAP);   // soft cap on displacement
  return vec3(f * (MAX_FLOW * conf), conf);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 sourceUv = uSrcFrom.xy + uv * uSrcFrom.zw;
  vec4 texel = texture(uFrom, sourceUv);

  if (uHasPair > 0.5) {
    float t = clamp(uT, 0.0, 1.0);

    vec3 f = vec3(0.0);
    if (uHasFlow > 0.5) {
      f = sampleFlow(uv);
      f = sampleFlow(uv - t * f.xy);
    }

    vec2 uvA = clamp(uv - t * f.xy, 0.0, 1.0);
    vec2 uvB = clamp(uv + (1.0 - t) * f.xy, 0.0, 1.0);
    vec4 a = texture(uFrom, uSrcFrom.xy + uvA * uSrcFrom.zw);
    vec4 b = texture(uTo, uSrcTo.xy + uvB * uSrcTo.zw);

    float tb = smoothstep(0.1, 0.9, t);

    // Luminance melt: A's dark regions yield first, its bright regions
    // hold — the pair dissolves through content, not a wash. A tight
    // band keeps the melt front crisp instead of fade-soft.
    const float W = 0.14;
    float lumA = dot(a.rgb, LUMA);
    float gate = smoothstep(lumA - W, lumA + W, t * (1.0 + 2.0 * W) - W);

    // The melt is the baseline everywhere — flow confidence only buys
    // extra warp, so an unmatched pair still morphs rather than
    // crossfading. Junk matches can't smear: a bad field only costs
    // the warp term, never the dissolve.
    fragColor = mix(mix(a, b, tb), mix(a, b, gate), max(f.z, 0.6));
  } else if (uOpacity >= 0.999) {
    fragColor = texel;
  } else {
    // Pixel-granular dissolve for unpaired tiles: every fragment is
    // fully the photo or fully absent, never a 50% wash. Two noise
    // octaves plus a focal-distance term sweep the reveal out of the
    // pinch point with a ragged granular edge.
    float radius = length(uv - uFocal);
    float field = vnoise(uv * 9.0) * 0.62 +
                  vnoise(uv * 31.0) * 0.18 +
                  min(radius * 1.4, 1.0) * 0.20 +
                  // Keeps uProgress live in the layout — an unused
                  // uniform may be stripped and shift the positional
                  // setFloat indices the Dart side writes by.
                  uProgress * 1e-5;
    // Map opacity across the field range PLUS both softness margins:
    // at uOpacity == 0 the band's upper edge sits below the field's
    // minimum so a held-arriving photo bleeds nothing through.
    float threshold = mix(-0.03, 1.03, uOpacity);
    float a = 1.0 - smoothstep(threshold - 0.03, threshold + 0.03, field);
    fragColor = texel * a;
  }
}
