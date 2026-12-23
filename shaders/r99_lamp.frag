#version 460 core

// A plate of the night with its lamp in another place.
//
// Nothing here is painted: `tool/r99_plates/bin/lamp.dart` has measured which
// share of the light on every spot is the lamp's when it hangs in the middle
// and at the four ends of its way, and where the shadow falls. The plate is
// developed backwards into light, that light is changed, and developed again.
// Where light goes, the plate is divided by it, and where it comes, it is added:
// the other way round one would see the edges of the old shadow and the grain in
// it. With the lamp in the middle the plate stays what it is.

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
// The part of the plate that the canvas shows: left, top, width and height.
uniform vec4 uPart;
// Where the lamp is, from -1 to 1: to the right and up.
uniform vec2 uLamp;
// The same in metres, and which way it shines; the way it shines in the middle;
// where it hung when its light was measured at the ends that are nearest now.
uniform vec3 uHere;
uniform vec3 uWay;
uniform vec3 uFirstWay;
uniform vec3 uAcross;
uniform vec3 uAlong;
// The way to the moon.
uniform vec3 uToMoon;
// How much more of each colour the lamp has than the light without it, on the
// object and on the wall, and the moon on the floor.
uniform vec3 uOnIt;
uniform vec3 uOnWall;
uniform vec3 uMoon;
// The colours of their light itself.
uniform vec3 uLampLight;
uniform vec3 uMoonLight;

uniform sampler2D uPlate;
uniform sampler2D uCells;

out vec4 fragColor;

const vec2 CELL = vec2(320.0, 366.0);
const vec4 STAGE = vec4(0.33, 0.05, 0.33, 0.67);
const vec4 FLOOR = vec4(0.45, 0.72, 0.33, 0.26);
const vec3 HANGS = vec3(-1.9, 1.35, 4.6);
const float CONE = 0.9775, SOFT = 0.0078, LAMP = 0.0635;
const vec3 MOON = vec3(0.62, 1.0, -0.6);
const float EYE = 7.5, WIDE = 3.9 * 16.0 / 9.0;
// How far before the wall the middle of the object is.
const float BODY = 0.8;

float cell(float index, vec2 st) {
  vec2 rim = 0.5 / CELL;
  vec2 at = vec2(mod(index, 4.0), floor(index / 4.0));
  return texture(uCells, (clamp(st, rim, 1.0 - rim) + at) / vec2(4.0, 5.0)).r;
}

// A light as a multiple of all others, from the grey that stands for it.
float times(float code) {
  return exp(code * 4.0) - 1.0;
}

// The lamp is not a point, and so its pool has a soft edge: four points of it
// are enough to tell.
float cone(vec2 wall, vec3 from, vec3 way) {
  vec3 to = vec3(wall, 0.0) - from;
  vec4 a = vec4(dot(normalize(to + vec3(LAMP, LAMP, 0.0)), way),
                dot(normalize(to + vec3(LAMP, -LAMP, 0.0)), way),
                dot(normalize(to + vec3(-LAMP, LAMP, 0.0)), way),
                dot(normalize(to + vec3(-LAMP, -LAMP, 0.0)), way));
  return dot(smoothstep(0.0, 1.0, (a - CONE) / SOFT), vec4(0.25));
}

// The point of the plate that shows [wall], and back.
vec2 plateOf(vec2 wall) {
  vec2 p = vec2(-0.28, 3.0) + (wall - vec2(-0.28, 3.0)) * (EYE - 1.0) / EYE;
  return vec2((p.x + 0.28) / WIDE + 0.5, 0.5 - (p.y - 1.25) / 3.9);
}

vec2 wallOf(vec2 plate) {
  vec2 p = vec2(-0.28 + (plate.x - 0.5) * WIDE, 1.25 + (0.5 - plate.y) * 3.9);
  return vec2(-0.28, 3.0) + (p - vec2(-0.28, 3.0)) * EYE / (EYE - 1.0);
}

// The shadow that was measured with the lamp in [there], moved to where the
// lamp in [here] throws it.
float shadow(float index, vec2 wall, vec3 here, vec3 there) {
  vec2 body = mix(wall, here.xy, BODY / here.z);
  float s = BODY / there.z;
  vec2 at = (body - there.xy * s) / (1.0 - s);
  return cell(index, (plateOf(at) - STAGE.xy) / STAGE.zw);
}

float inBox(vec3 from, vec3 way) {
  vec3 a = (vec3(-0.86, 0.0, 0.4) - from) / way, b = (vec3(0.18, 1.45, 1.2) - from) / way;
  vec3 near = min(a, b), far = max(a, b);
  float enter = max(max(near.x, near.y), max(near.z, 0.0));
  return smoothstep(0.0, 0.07, min(far.x, min(far.y, far.z)) - enter);
}

vec3 back(vec3 c) {
  vec3 low = vec3(0.047, 0.045, 0.040), high = vec3(0.90, 0.875, 0.835);
  vec3 m = clamp((c - low) / (high - low), 0.0, 0.999), q = m;
  // Undoes m = 0.62 q + 0.38 (3 q^2 - 2 q^3).
  for (int i = 0; i < 3; i++) {
    vec3 f = 0.62 * q + 0.38 * q * q * (3.0 - 2.0 * q) - m;
    q -= f / (0.62 + 2.28 * q * (1.0 - q));
  }
  // The film takes a little colour away.
  float l = dot(q, vec3(0.3, 0.59, 0.11));
  q = l + (q - l) / 0.94;
  return -log(1.0 - pow(clamp(q, 0.0, 0.999), vec3(2.2))) / 1.25;
}

vec3 develop(vec3 x) {
  vec3 low = vec3(0.047, 0.045, 0.040), high = vec3(0.90, 0.875, 0.835);
  vec3 q = pow(1.0 - exp(-x * 1.25), vec3(1.0 / 2.2));
  float l = dot(q, vec3(0.3, 0.59, 0.11));
  q = l + (q - l) * 0.94;
  return low + (high - low) * (0.62 * q + 0.38 * q * q * (3.0 - 2.0 * q));
}

// [from] with a light whose share goes from [was] to [now]. It is [full] times
// the rest, or [light] where there was none.
vec3 lit(vec3 from, float was, float now, vec3 full, vec3 light) {
  return now > was ? from + light * (now - was)
                   : from * (1.0 + full * now) / (1.0 + full * was);
}

vec3 look(vec2 uv) {
  vec3 plate = texture(uPlate, uv).rgb, light = back(plate);
  vec2 away = abs(uLamp);
  vec2 st = (uv - STAGE.xy) / STAGE.zw;

  // On the left the pool goes further than it was measured. There is only wall.
  if (uv.y < STAGE.y + STAGE.w && st.x > -0.2 && st.x < 1.0 && st.y > 0.0) {
    float across = uLamp.x < 0.0 ? 1.0 : 2.0, along = uLamp.y > 0.0 ? 3.0 : 4.0;
    float body = smoothstep(0.3, 0.7, cell(11.0, st));
    vec3 it = light, on = light;
    if (body > 0.0) {
      float g0 = times(cell(0.0, st));
      float g = max(0.0, g0 + away.x * (times(cell(across, st)) - g0) +
                             away.y * (times(cell(along, st)) - g0));
      it *= (1.0 + uOnIt * g) / (1.0 + uOnIt * g0);
    }
    if (body < 1.0) {
      vec2 wall = wallOf(uv);
      float was = cone(wall, HANGS, uFirstWay), now = cone(wall, uHere, uWay);
      // Most of the wall is in neither pool.
      if (body == 0.0 && was == 0.0 && now == 0.0) {
        return plate;
      }
      if (now > 0.0) {
        float w = max(0.0, 1.0 - away.x - away.y);
        now *= (w * shadow(5.0, wall, uHere, HANGS) +
            away.x * shadow(5.0 + across, wall, uHere, uAcross) +
            away.y * shadow(5.0 + along, wall, uHere, uAlong)) / (w + away.x + away.y);
      }
      float own = cell(15.0, st);
      on = lit(light, was * cell(5.0, st), now, uOnWall * times(cell(10.0, st)),
               uLampLight * own * own);
    }
    light = mix(on, it, body);
  } else if (uv.y > STAGE.y + STAGE.w) {
    vec2 at = (uv - FLOOR.xy) / FLOOR.zw;
    float onPlinth = step(uv.x, 1091.0 / 1920.0) * step(uv.y, 912.0 / 1080.0);
    if (at.x > 0.0 && at.x < 1.0 && at.y > 0.0 && at.y < 1.0 && onPlinth < 0.5) {
      // Where the floor is, and where the same light fell before.
      vec2 p = vec2(-0.28 + (uv.x - 0.5) * WIDE, 1.25 + (0.5 - uv.y) * 3.9);
      float s = 3.0 / (3.0 - p.y);
      vec3 spot = vec3(-0.28 + (p.x + 0.28) * s, 0.0, EYE - (EYE - 1.0) * s);
      float t = -spot.z / uToMoon.z;
      vec2 hole = spot.xy + uToMoon.xy * t;
      float u = hole.y / MOON.y;
      vec3 old = vec3(hole.x - MOON.x * u, 0.0, -MOON.z * u);
      float k = (EYE - 1.0) / (EYE - old.z);
      vec2 seen = vec2((-0.28 + (old.x + 0.28) * k + 0.28) / WIDE + 0.5,
                       0.5 - (3.0 - 3.0 * k - 1.25) / 3.9);
      vec2 from = (seen - FLOOR.xy) / FLOOR.zw;
      vec2 edge = smoothstep(vec2(0.0), vec2(0.03), from) *
          smoothstep(vec2(0.0), vec2(0.03), 1.0 - from);
      float free = cell(13.0, from) * edge.x * edge.y;
      float was = cell(12.0, at);
      float left = was - cell(13.0, at) * (1.0 - inBox(spot, MOON));
      if (was == 0.0 && free == 0.0) {
        return plate;
      }
      float now = free * (1.0 - inBox(spot, uToMoon)) +
          left * (1.0 - smoothstep(0.0, 0.3, length(uLamp)));
      float own = cell(16.0, at);
      vec3 on = lit(light, was, max(now, 0.0), uMoon * times(cell(14.0, at)),
                    uMoonLight * own * own);
      vec2 rim = smoothstep(vec2(0.0), vec2(0.04), at) *
          smoothstep(vec2(0.0), vec2(0.04), 1.0 - at);
      light = mix(light, on, rim.x * rim.y);
    }
  }
  return develop(light);
}

void main() {
  vec2 uv = uPart.xy + FlutterFragCoord().xy / uSize * uPart.zw;
  fragColor = vec4(look(uv), 1.0);
}
