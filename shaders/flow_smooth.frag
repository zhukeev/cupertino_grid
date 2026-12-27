#include <flutter/runtime_effect.glsl>

// Averages a match field so widely that whole parts of a photo travel
// together: matches that disagree inside one face would pull it apart.
// Runs once per pair over the field's few cells, not per screen pixel.

uniform vec2 uSize;
uniform float uSigma;  // width of the average, in photo widths
uniform float uGain;   // averaging shortens the paths; this lengthens them again
uniform sampler2D uFlow;

out vec4 fragColor;

const float FROM_RANGE = 0.375;  // what the match field's 0..1 range stands for
const float TO_RANGE = 0.1875;   // the same for the result: shorter and so finer
const float MOST = 0.16;         // no part travels further than this
const int TAPS = 10;  // about one sample per cell of the field; fewer leave ripples

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec3 sum = vec3(0.0);
  float all = 0.0;
  for (int y = -TAPS; y <= TAPS; y++) {
    for (int x = -TAPS; x <= TAPS; x++) {
      vec2 step = vec2(float(x), float(y)) * (2.0 / float(TAPS));
      vec2 at = uv + step * uSigma;
      if (at.x < 0.0 || at.y < 0.0 || at.x > 1.0 || at.y > 1.0) continue;
      float near = exp(-0.5 * dot(step, step));
      vec3 match = texture(uFlow, at).rgb;
      float weight = near * smoothstep(0.3, 0.8, match.b);
      sum += vec3((match.rg * 2.0 - 1.0) * weight, weight);
      all += near;
    }
  }
  // Where little around matches well the photo stays put.
  vec2 flow = sum.xy / max(sum.z, 0.25 * all) * FROM_RANGE * uGain;
  flow *= MOST / max(MOST, length(flow));
  fragColor = vec4(flow / TO_RANGE * 0.5 + 0.5, 0.0, 1.0);
}
