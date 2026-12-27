#include <flutter/runtime_effect.glsl>

// One photo turning into another. Both are recoloured toward one palette on
// the way, so the content changes over between two pictures of the same
// brightness and tint. Nothing moves: two texture reads per pixel.

uniform vec2 uSize;
uniform vec4 uSrcFrom;
uniform vec4 uSrcTo;
uniform float uMix;      // 0 shows only the departing photo, 1 only the arriving one
uniform vec3 uGainFrom;  // colour * gain + shift, both neutral at the end where the photo stands alone
uniform vec3 uShiftFrom;
uniform vec3 uGainTo;
uniform vec3 uShiftTo;
uniform sampler2D uFrom;
uniform sampler2D uTo;

out vec4 fragColor;

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 a = texture(uFrom, uSrcFrom.xy + uv * uSrcFrom.zw);
  vec4 b = texture(uTo, uSrcTo.xy + uv * uSrcTo.zw);
  // Texels are premultiplied: the shift scales with alpha and no channel may
  // exceed it.
  a.rgb = clamp(a.rgb * uGainFrom + uShiftFrom * a.a, 0.0, a.a);
  b.rgb = clamp(b.rgb * uGainTo + uShiftTo * b.a, 0.0, b.a);
  fragColor = mix(a, b, uMix);
}
