#version 460 core

// The town in the window, for an eye that may be anywhere in the room.
//
// It lies in five depths, traced one by one (`tool/r99_plates/bin/town.dart`).
// Each depth goes along with the eye, the more so the farther away it is. With
// the eye in the middle this gives what is painted on the plate; the steps are
// those of `lib/outside.dart` and `lib/film.dart` there.

#include <flutter/runtime_effect.glsl>

precision highp float;

// Where the window lies on the wall, in metres: its left upper corner and its
// size, as the canvas has it.
uniform vec2 uSize;
uniform vec4 uWall;
// The way of the eye in metres, to the right and up.
uniform vec2 uEye;
// 1 by day.
uniform float uDay;
// The hour, as linear light: the sky over the roofs, half way up and at the
// top; what the sky, the moon and the lamps give the town.
uniform vec3 uLow;
uniform vec3 uMid;
uniform vec3 uTop;
uniform vec3 uShade;
uniform vec3 uBeam;
uniform vec3 uWarm;
uniform vec2 uSky; // stars and clouds
// The hands of the clock, in radians from the top, clockwise.
uniform vec2 uHands;
// 1 for the town alone, without the bars and the wall around the glass.
uniform float uBare;

uniform sampler2D uTown;
uniform sampler2D uGlow;

out vec4 fragColor;

const float EYE = 7.5;
const vec2 CAMERA = vec2(-0.28, 3.0);
const float WX = 1.25, SILL = 1.05, SPRING = 2.2, R = 0.72;
// What a cell of the atlas covers, in half widths of the window.
const float SIDE = 1.5, BELOW = 0.3, ABOVE = 2.9;
const vec2 CELL = vec2(720.0, 768.0);
const float MOST = 1.6;
const vec3 DIAL = vec3(1.57611, 1.90783, 0.086460);

vec2 inCell(vec2 at, vec2 cell, vec2 pixels) {
  vec2 uv = vec2(at.x / SIDE * 0.5 + 0.5, (ABOVE - at.y) / (ABOVE + BELOW));
  vec2 rim = 0.5 / pixels;
  return (clamp(uv, rim, 1.0 - rim) + cell) / vec2(3.0, 2.0);
}

// Where the wall point [p] shows something that is [away] metres behind it.
vec2 through(vec2 p, float away) {
  vec2 q = p - uEye * (away / (EYE + away));
  return (q - vec2(WX, SILL)) / R;
}

float side(float x, float at, float soft) {
  return clamp((x - at) / soft + 0.5, 0.0, 1.0);
}

vec3 lay(vec3 under, vec2 p, vec2 cell, float away, float haze) {
  vec2 at = through(p, away);
  // The colours of the atlas come multiplied by their alpha.
  vec4 c = texture(uTown, inCell(at, cell, CELL));
  vec3 k = c.a > 0.0 ? c.rgb / c.a : vec3(0.0);
  k = k * k * MOST;
  vec2 g = texture(uGlow, inCell(at, cell, CELL / 4.0)).rg;
  g = g * g * MOST;
  float foot = 1.0 - smoothstep(-0.1, 0.75, at.y);
  float fog = haze + (1.0 - haze) * foot * (0.12 + haze * 0.7);
  vec3 lit = k.r * uShade + k.b * uBeam + k.g * uWarm;
  vec3 own = mix(lit, uLow * 0.8, fog * (1.0 - 0.6 * min(1.0, k.g)));
  return mix(under, own, c.a) + (g.r * 0.1 + g.g * (0.2 + haze * 0.5)) * uWarm;
}

float hand(vec2 at, float angle, float length, float wide, float soft) {
  vec2 way = vec2(sin(angle), cos(angle));
  float along = dot(at, way), across = abs(dot(at, vec2(way.y, -way.x)));
  float taper = wide * (1.0 - 0.45 * clamp(along / length, 0.0, 1.0));
  return side(taper, across, soft) *
      side(along, -0.16 * length, soft) * side(length, along, soft);
}

// Where the lines at [low] and [high] of a bar behind the wall are seen: its
// front shows its lower and right edge, its back the other two.
float bar(vec2 p, float low, float high, bool lies, float soft) {
  float at = lies ? p.y : p.x, from = lies ? CAMERA.y : CAMERA.x;
  float front = EYE / (EYE + 0.112), back = EYE / (EYE + 0.148);
  float a = from + (low - from) * (lies ? front : back);
  float b = from + (high - from) * (lies ? back : front);
  return side(at, a, soft) * side(b, at, soft);
}

float glass(vec2 p, float soft) {
  vec2 q = CAMERA + (p - CAMERA) * (EYE + 0.13) / EYE;
  float inside = q.y > SPRING
      ? side(R - 0.034, length(q - vec2(WX, SPRING)), soft)
      : side(R - 0.038, abs(q.x - WX), soft);
  inside *= side(q.y, SILL + 0.04, soft);
  inside *= 1.0 - bar(p, WX - 0.019, WX + 0.019, false, soft);
  inside *= 1.0 - bar(p, SILL + 0.347, SILL + 0.373, true, soft);
  inside *= 1.0 - bar(p, SILL + 0.747, SILL + 0.773, true, soft);
  inside *= 1.0 - bar(p, SPRING - 0.017, SPRING + 0.017, true, soft);
  return inside;
}

float tone(float q) {
  return pow(1.0 - exp(-q * 1.25), 1.0 / 2.2);
}

vec3 develop(vec3 c, vec2 plate) {
  vec2 d = (plate - vec2(0.55, 0.48)) * vec2(1.55, 1.35);
  float rim = smoothstep(0.18, 1.05, dot(d, d));
  c *= mix(1.65 * (1.0 - 0.52 * rim), 1.24 * (1.0 - 0.24 * rim), uDay);
  c = vec3(tone(c.r), tone(c.g), tone(c.b));
  float l = dot(c, vec3(0.3, 0.59, 0.11));
  c = mix(vec3(l), c, mix(0.94, 0.86, uDay));
  c = c * 0.62 + c * c * (3.0 - 2.0 * c) * 0.38;
  vec3 low = mix(vec3(0.047, 0.045, 0.040), vec3(0.052, 0.047, 0.042), uDay);
  vec3 high = mix(vec3(0.90, 0.875, 0.835), vec3(0.975, 0.95, 0.90), uDay);
  return low + (high - low) * c;
}

vec4 look(vec2 uv) {
  vec2 p = uWall.xy + uv * uWall.zw * vec2(1.0, -1.0);
  float soft = uWall.z / uSize.x * 1.1;
  float seen = uBare > 0.5 ? 1.0 : glass(p, soft);
  if (seen <= 0.0) {
    return vec4(0.0);
  }

  // The sky is so far away that it goes along with the eye.
  vec2 at = (p - uEye - vec2(WX, SILL)) / R;
  float b = at.y / 2.6;
  vec3 cloud = texture(uTown, inCell(at, vec2(2.0, 1.0), CELL)).rgb;
  float m = smoothstep(0.1, 0.52, b), t = smoothstep(0.45, 1.02, b);
  float low = smoothstep(0.36, 0.66, cloud.r) * uSky.y;
  float high = smoothstep(0.4, 0.72, cloud.g) * uSky.y;
  vec3 c = mix(mix(uLow, uMid, m), uTop, t);
  c += (uLow * 0.86 - c) * high * 0.5 * (1.0 - 0.4 * t);
  c += (uTop * 1.15 - c) * low * 0.42 * (1.0 - m * 0.3);
  c += uSky.x * cloud.b * t * (1.0 - low) * (1.0 - high);

  c = lay(c, p, vec2(0.0, 0.0), 120.0, 0.74);
  c = lay(c, p, vec2(1.0, 0.0), 40.0, 0.5);
  c = lay(c, p, vec2(2.0, 0.0), 19.0, 0.27);
  // The clock tells the time.
  vec2 dial = (p - uEye * (19.0 / (EYE + 19.0)) - DIAL.xy) / DIAL.z;
  if (dot(dial, dial) < 1.21) {
    float s = soft / DIAL.z, r = length(dial);
    // By day no lamp is behind it, and the mist would take it away.
    c *= 1.0 + 0.36 * uDay * side(1.0, r, s);
    c *= 1.0 - 0.34 * uDay * side(0.05, abs(r - 1.0), s);
    float ink = max(hand(dial, uHands.x, 0.52, 0.085, s),
                    hand(dial, uHands.y, 0.84, 0.055, s));
    c *= 1.0 - 0.94 * ink;
  }
  c = lay(c, p, vec2(0.0, 1.0), 9.5, 0.13);
  c = lay(c, p, vec2(1.0, 1.0), 4.2, 0.03);

  // The panes are damp in their lower corners.
  vec2 pane = vec2(abs(p.x - WX), p.y - SILL);
  float rowLow = pane.y < 0.36 ? 0.04 : pane.y < 0.76 ? 0.373 : pane.y < 1.15 ? 0.773 : 1.167;
  float up = pane.y - rowLow;
  float in_ = min(abs(pane.x - 0.019), abs(0.682 - pane.x));
  vec2 stain = texture(uTown, inCell((p - vec2(WX, SILL)) / R * vec2(0.9, 0.5), vec2(2.0, 1.0), CELL)).rg;
  float damp = exp(-up * 16.0) * 0.55 + exp(-(up * up + in_ * in_) * 150.0);
  // Behind the bar begins the next pane, and it is dry at the top.
  damp *= smoothstep(0.30, 0.62, stain.r) * 0.34 * step(0.0, up);
  c = mix(c, mix(uLow, uMid, 0.35) * 0.62, clamp(damp, 0.0, 0.5));

  // From the wall to the picture.
  vec2 plate = vec2((p.x - CAMERA.x) * (EYE - 1.0) / EYE / (3.9 * 16.0 / 9.0) + 0.5,
                    0.5 - (CAMERA.y + (p.y - CAMERA.y) * (EYE - 1.0) / EYE - 1.25) / 3.9);
  return vec4(develop(c, plate) * seen, seen);
}

void main() {
  fragColor = look(FlutterFragCoord().xy / uSize);
}
