#include <flutter/runtime_effect.glsl>

// One photo turning into another. The content of the first flows toward where
// the second has something alike, and both are recoloured toward one palette
// on the way, so they change over between two pictures of the same brightness
// and tint.

uniform vec2 uSize;
uniform vec4 uSrcFrom;
uniform vec4 uSrcTo;
uniform float uT;        // 0 leaves the departing photo in place, 1 the arriving one
uniform float uMix;      // 0 shows only the departing photo, 1 only the arriving one
uniform float uFlowOn;   // how much of the field applies; 0 also means there is none
uniform vec3 uGainFrom;  // colour * gain + shift, both neutral at the end where the photo stands alone
uniform vec3 uShiftFrom;
uniform vec3 uGainTo;
uniform vec3 uShiftTo;
uniform sampler2D uFrom;
uniform sampler2D uTo;
uniform sampler2D uFlow;

out vec4 fragColor;

const float FLOW_RANGE = 0.1875;  // what the field's 0..1 range stands for, see flow_smooth.frag

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 flow = vec2(0.0);
  if (uFlowOn > 0.0) {
    // Nothing is pulled in from beyond the edges.
    vec2 edge = min(uv, 1.0 - uv);
    flow = (texture(uFlow, uv).rg * 2.0 - 1.0) * FLOW_RANGE * uFlowOn * smoothstep(0.0, 0.25, min(edge.x, edge.y));
  }
  vec4 a = texture(uFrom, uSrcFrom.xy + clamp(uv - uT * flow, 0.0, 1.0) * uSrcFrom.zw);
  vec4 b = texture(uTo, uSrcTo.xy + clamp(uv + (1.0 - uT) * flow, 0.0, 1.0) * uSrcTo.zw);
  // Texels are premultiplied: the shift scales with alpha and no channel may
  // exceed it.
  a.rgb = clamp(a.rgb * uGainFrom + uShiftFrom * a.a, 0.0, a.a);
  b.rgb = clamp(b.rgb * uGainTo + uShiftTo * b.a, 0.0, b.a);
  fragColor = mix(a, b, uMix);
}
