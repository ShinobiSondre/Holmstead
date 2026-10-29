#version 460 core
#include <flutter/runtime_effect.glsl>

// Light rippling on a shallow sea floor: bright, thin, wobbling lines where
// three moving wave patterns meet. Used under the board's lagoon water.
uniform float uTime;
uniform float uScale;

out vec4 fragColor;

void main() {
  vec2 p = FlutterFragCoord().xy / uScale;
  float t = uTime;
  float v = sin(p.x * 2.1 + t * 0.9)
          + sin(p.y * 2.6 - t * 1.1 + sin(p.x * 1.3 + t * 0.4))
          + sin((p.x + p.y) * 1.7 + t * 0.6);
  float k = max(0.0, 1.0 - abs(v) * 2.2);
  float a = k * k * 0.32;
  fragColor = vec4(a, a, a, a);
}
