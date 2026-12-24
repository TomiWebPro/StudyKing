#version 460 core

// The room of the 2077 interface and the city under its window, for an eye that
// may be anywhere before the picture and for any hour.
//
// The plates (`tool/r99_plates/bin/neon_room.dart` and `neon_city.dart`) hold no
// colours but how much of each light falls where. The colours come from here,
// so the light can change without another plate. Floor and wall are planes, so
// what a moved eye sees is worked out and not guessed; the numbers are those of
// `lib/neon/frame.dart` and `lib/neon/city.dart` there.

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
// The way of the eye in metres, to the right and up.
uniform vec2 uEye;
// Seconds, for what moves.
uniform float uTime;
// 1 by day.
uniform float uDay;
// The hour, as linear light: the sky over the roofs and at the top, what the
// sky gives the city, and what the sun or the moon does.
uniform vec3 uLow;
uniform vec3 uTop;
uniform vec3 uShade;
uniform vec3 uBeam;
// How bright the lamps of the city are, and how thick its air is.
uniform vec2 uCity;
// In the room: the light of the window, the projector, the lamps and the sun.
uniform vec3 uWindow;
uniform vec3 uHolo;
uniform vec3 uLamp;
uniform vec3 uSun;
uniform vec3 uEven;
// What the tower shows: hours and minutes, digit by digit.
uniform vec4 uClock;
// How much of the city is built, from the far towers to the near ones.
uniform vec4 uGrow;
// How far the viewer has gone, in metres: to the right, up, and towards the
// window. The picture goes with them, as it does not with an eye that moves.
uniform vec3 uGone;
// The board on the tower: whether it has the dots of a clock, and its light.
uniform vec2 uBoard;
// Where the sun stands, or what throws light into the room by night: a way of
// the length one, out of the window.
uniform vec3 uFrom;
// How much of it comes over the city from the right and from the left.
uniform vec2 uSide;
// How many of the lamps outside are on.
uniform float uWake;
// How far round the projector the viewer has gone, in metres to the left and
// down. It moves the city, and the room so little that it is left where it is.
uniform vec2 uAside;

uniform sampler2D uRoomLight;
uniform sampler2D uRoomMore;
uniform sampler2D uRoomEven;
uniform sampler2D uCityLight;
uniform sampler2D uCityLamps;
uniform sampler2D uGlow;
uniform sampler2D uCityMore;
uniform sampler2D uTower;

out vec4 fragColor;

const vec3 EYE = vec3(-0.28, 3.0, 7.5);
const float HIGH = 3.9, WIDE = 6.9333333, MIDDLE = 1.25;
const float HORIZON = 1.72, STREET = 70.0;
// What the atlas of the city covers of the wall.
const vec4 CITY = vec4(-2.1, 0.2, 6.5, 3.25);
const vec2 ATLAS = vec2(1560.0, 3120.0);
const vec4 TOWER = vec4(1.44, 2.0, 1.0, 1.45);
// Where the projector stands on the floor.
const vec2 THING = vec2(-0.34, 0.8);
// The part of the picture the projector is in, which lies below the room.
const vec4 PART = vec4(0.375, 0.585, 0.22, 0.31);
const float TALL = 1.31;
// The plate goes on to the right of the picture, so many pictures wide.
const float ROOM = 1.3333333;
// The boulevard runs so to the right: sine and cosine.
const vec2 WAY = vec2(0.19611614, 0.98058068);
const vec3 WARM = vec3(1.0, 0.60, 0.27), COOL = vec3(0.10, 0.80, 1.0);

float hash(vec2 p) {
  p = fract(p * vec2(0.1031, 0.1030));
  p += dot(p, p.yx + 33.33);
  return fract((p.x + p.y) * p.x);
}

vec3 lamps(vec2 k) {
  return k.x * WARM + k.y * COOL;
}

// Where the eye sees the boulevard when it looks through [q] of the wall down
// to something [high] over the street: along it, beside it, and how far away.
vec3 down(vec2 q, float high) {
  vec2 way = (q - vec2(EYE.x, HORIZON)) / EYE.z;
  float t = (high - STREET) / min(way.y, -1e-4);
  return vec3(t * (way.x * WAY.x + WAY.y), t * (way.x * WAY.y - WAY.x), t);
}

// Cars on the high road, from [from] to [to]: white towards us, red away.
vec3 cars(vec2 q, float from, float to) {
  vec3 at = down(q, 41.0);
  float b = at.y - 4.0;
  if (at.x < from || at.x > to || abs(b) > 7.2) {
    return vec3(0.0);
  }
  float lane = floor((b + 7.2) / 3.6);
  float away = step(2.0, lane);
  float speed = (away > 0.5 ? 1.0 : -1.0) * (17.0 + 5.0 * hash(vec2(lane, 3.0)));
  float gap = 46.0;
  float s = (at.x - uTime * speed) / gap + hash(vec2(lane, 9.0));
  float car = floor(s);
  float here = step(0.42, hash(vec2(car, lane + 11.0)));
  float x = (fract(s) - 0.5) * gap;
  float y = fract((b + 7.2) / 3.6) * 3.6 - 1.8;
  // Two lamps, and what they throw on the road before them.
  float wide = 0.24 + at.x * 0.0007, longer = 1.0 + at.x * 0.009;
  float pair = abs(abs(y) - 0.75) / wide;
  float lamp = exp(-pair * pair) * exp(-(x * x) / (longer * longer));
  float before = x * (away > 0.5 ? 1.0 : -1.0);
  float pool = exp(-y * y * 0.9) * smoothstep(0.0, 3.0, before) * exp(-max(before, 0.0) / 9.0);
  vec3 tail = vec3(1.0, 0.12, 0.05), head = vec3(1.0, 0.92, 0.78);
  return here * (away > 0.5 ? tail * lamp * 2.6 : head * (lamp * 3.0 + pool * 0.20));
}

// Machines that fly along a line, small and slow.
vec3 flyers(vec2 q, float high, float lean, float speed, float gap, float seed) {
  float y = q.y - high - lean * (q.x - 1.0);
  if (abs(y) > 0.03) {
    return vec3(0.0);
  }
  float s = (q.x - uTime * speed) / gap + seed;
  float one = floor(s);
  float here = step(0.45, hash(vec2(one, seed)));
  vec2 d = vec2((fract(s) - 0.5) * gap, y + (hash(vec2(one, seed + 4.0)) - 0.5) * 0.022);
  float body = exp(-dot(d, d) * 90000.0);
  vec2 e = d + vec2(sign(speed) * 0.016, 0.0);
  float tail = exp(-dot(e, e) * vec2(1.0).x * 120000.0);
  float beat = step(0.86, fract(uTime * 0.7 + hash(vec2(one, seed + 7.0))));
  return here * (body * mix(WARM, vec3(1.0), 0.5) * 1.6 + tail * (0.5 + beat) * COOL);
}

// A bar of a digit: its ends are cut to a point.
float bar(vec2 p, vec2 at, vec2 half_, float soft) {
  vec2 d = abs(p - at);
  float box = max(d.x - half_.x, d.y - half_.y);
  float cut = (d.x + d.y) - (max(half_.x, half_.y) + min(half_.x, half_.y) * 0.1);
  return 1.0 - smoothstep(-soft, soft, max(box, cut));
}

float lit(float n, vec4 low, vec4 high, float last) {
  // Which digits have this bar: a flag for each of 0 to 9.
  if (n < 4.0) {
    return n < 1.0 ? low.x : n < 2.0 ? low.y : n < 3.0 ? low.z : low.w;
  }
  if (n < 8.0) {
    return n < 5.0 ? high.x : n < 6.0 ? high.y : n < 7.0 ? high.z : high.w;
  }
  return n < 9.0 ? 1.0 : last;
}

// The digit [n] in a field from (-1, -2) to (1, 2).
float digit(vec2 p, float n, float soft) {
  n = floor(n + 0.5);
  float w = 0.17;
  vec2 across = vec2(0.72, w), up = vec2(w, 0.78);
  float k = 0.0;
  k += bar(p, vec2(0.0, 1.62), across, soft) * lit(n, vec4(1, 0, 1, 1), vec4(0, 1, 1, 1), 1.0);
  k += bar(p, vec2(0.80, 0.82), up, soft) * lit(n, vec4(1, 1, 1, 1), vec4(1, 0, 0, 1), 1.0);
  k += bar(p, vec2(0.80, -0.82), up, soft) * lit(n, vec4(1, 1, 0, 1), vec4(1, 1, 1, 1), 1.0);
  k += bar(p, vec2(0.0, -1.62), across, soft) * lit(n, vec4(1, 0, 1, 1), vec4(0, 1, 1, 0), 1.0);
  k += bar(p, vec2(-0.80, -0.82), up, soft) * lit(n, vec4(1, 0, 1, 0), vec4(0, 0, 1, 0), 0.0);
  k += bar(p, vec2(-0.80, 0.82), up, soft) * lit(n, vec4(1, 0, 0, 0), vec4(1, 1, 1, 0), 1.0);
  k += bar(p, vec2(0.0, 0.0), across, soft) * lit(n, vec4(0, 0, 1, 1), vec4(1, 1, 1, 0), 1.0);
  return min(k, 1.0);
}

// The board on the tower: a dark panel with lit bars. The last number says how
// much of what is behind it the panel hides.
vec4 clock(vec2 q) {
  vec2 way = (q - vec2(EYE.x, HORIZON)) / EYE.z;
  float t = 540.0 / (way.x * WAY.x + WAY.y);
  vec2 p = vec2(t * (way.x * WAY.y - WAY.x) - 50.0, STREET + way.y * t - 125.0);
  if (abs(p.x) > 21.0 || abs(p.y) > 8.6) {
    return vec4(0.0);
  }
  p /= 3.5;
  float soft = 0.09;
  // A year has no gap in the middle.
  float out_ = mix(3.9, 4.45, uBoard.x), in_ = mix(1.3, 1.85, uBoard.x);
  float k = digit(p - vec2(-out_, 0.0), uClock.x, soft) + digit(p - vec2(-in_, 0.0), uClock.y, soft) +
      digit(p - vec2(in_, 0.0), uClock.z, soft) + digit(p - vec2(out_, 0.0), uClock.w, soft);
  vec2 dots = vec2(p.x, abs(p.y) - 0.7);
  k += uBoard.x * (1.0 - smoothstep(0.2, 0.2 + soft * 2.0, abs(dots.x) + abs(dots.y)));
  // The bars that are off can just be seen.
  vec2 one = vec2(abs(abs(p.x) - (out_ + in_) * 0.5) - (out_ - in_) * 0.5, p.y);
  float all_ = digit(one, 8.0, soft);
  float edge = smoothstep(21.0, 20.4, abs(p.x * 3.5)) * smoothstep(8.6, 8.0, abs(p.y * 3.5));
  vec3 tint = mix(WARM, vec3(1.0), mix(0.35, 0.8, uDay));
  vec3 light = (k * mix(1.7, 4.2, uDay) + all_ * mix(0.018, 0.03, uDay)) * uBoard.y * tint;
  return vec4(light + mix(vec3(0.010, 0.007, 0.004), vec3(0.006, 0.008, 0.012), uDay), edge * 0.97);
}

// One depth of the city, seen through [s] of the wall. Of a city that is being
// built it is only what comes in this [turn], as far up as it is by now.
// What is half built has pieces that hang in the air. The dust of the work
// hides them down there, and settles when the first lamps show the streets.
float dust(vec2 s) {
  float roll = 0.05 * sin(s.x * 5.0 + uTime * 0.21) * sin(s.x * 11.0 - uTime * 0.13);
  return smoothstep(0.02, 0.4, uGrow.w) * (1.0 - smoothstep(0.35, 0.8, uWake)) *
      (1.0 - smoothstep(1.95, 2.5, s.y + roll));
}

vec3 part(vec3 under, vec2 s, float row, float turn, float left, float thick) {
  vec2 uv = (s - CITY.xy) / CITY.zw;
  uv.y = 1.0 - uv.y;
  if (uv.y < 0.0 && left > 0.0) {
    return under;
  }
  vec2 rim = vec2(0.0005, 0.001);
  uv = clamp(uv, rim, 1.0 - rim);
  vec2 atlas = vec2(uv.x, (uv.y + row) * 0.25);
  vec3 a, b, m;
  vec2 near = (s - TOWER.xy) / TOWER.zw;
  if (row == 1.0 && all(greaterThan(near, vec2(0.004))) && all(lessThan(near, vec2(0.996)))) {
    // The tower with the time has a picture of its own.
    near = vec2(near.x, (1.0 - near.y) / 3.0);
    a = texture(uTower, near).rgb;
    b = texture(uTower, near + vec2(0.0, 1.0 / 3.0)).rgb;
    m = texture(uTower, near + vec2(0.0, 2.0 / 3.0)).rgb;
  } else {
    a = texture(uCityLight, atlas).rgb;
    b = texture(uCityLamps, atlas).rgb;
    m = texture(uCityMore, atlas).rgb;
  }
  float there = smoothstep(0.06, 0.94, a.b);
  float work = 0.0;
  if (turn >= 0.0) {
    // Its number is not to be mixed with that of a neighbour.
    vec2 one = (floor(atlas * ATLAS) + 0.5) / ATLAS;
    there *= step(abs(texture(uCityMore, one).g * 3.0 - turn), 0.5);
    // Where it still grows there is a lamp to work by.
    float over = texture(uCityLight, atlas - vec2(0.0, 0.0022)).b;
    work = there * (1.0 - smoothstep(0.2, 0.6, over)) * min(left * 4.0, 1.0);
    if (work > 0.0) {
      // Between two towers the numbers of all turns lie on one pixel.
      vec2 aside = vec2(0.0016, 0.0);
      work *= 1.0 - smoothstep(0.1, 0.6, dust(s - vec2(0.0, left * CITY.w)));
      work *= step(abs(texture(uCityMore, atlas - aside).g * 3.0 - turn), 0.5) *
          step(abs(texture(uCityMore, atlas + aside).g * 3.0 - turn), 0.5);
    }
  }
  if (there <= 0.0) {
    return under;
  }
  // Lower than this nobody has drawn anything: it ends in the air.
  float deep = smoothstep(0.86, 0.985, uv.y) * step(1.5, row);
  float full = there / max(a.b, 0.06);
  float air = clamp(b.b / max(a.b, 0.08), 0.0, 1.0);
  air = 1.0 - pow(1.0 - air, uCity.y * thick);
  a = max(a - 0.012, 0.0) / 0.988;
  b = max(b - 0.024, 0.0) / 0.976;
  m = max(m - 0.012, 0.0) / 0.988;
  vec3 own = a.r * a.r * 2.0 * uShade + (a.g * a.g * uSide.x + m.r * m.r * uSide.y) * 2.0 * uBeam;
  own = own * full * (1.0 - air) + uLow * 0.94 * air * there;
  // The lamps come on from the street up.
  float on = smoothstep(0.0, 0.14, uWake * 1.16 - 1.0 + uv.y);
  vec3 lamp = lamps(b.rg * b.rg * 2.0) * full * uCity.x * on * (1.0 - air * 0.6);
  vec3 all_ = own + lamp + work * WARM * 2.4;
  return under * (1.0 - there) + mix(all_, uLow * mix(0.8, 0.3, clamp(uCity.x, 0.0, 1.0)) * there, deep);
}

vec3 lay(vec3 under, vec2 q, float row, float grown, float thick) {
  if (grown >= 1.0) {
    return part(under, q, row, -1.0, 0.0, thick);
  }
  for (int i = 0; i < 4; i++) {
    float left = 1.0 - clamp(grown * 1.5 - float(i) * 0.1666667, 0.0, 1.0);
    // No tower goes up in one piece: one side of it is always ahead.
    float side = hash(vec2(floor(q.x * (9.0 - 2.0 * row)), row + float(i) * 7.0));
    left = clamp(left + left * (1.0 - left) * 0.55 * (side - 0.5), 0.0, 1.0);
    under = part(under, q + vec2(0.0, left * CITY.w), row, float(i), left, thick);
  }
  return under;
}

// Where the eye that stands still sees on the wall what the moved one sees
// through [p] of it, [away] metres behind it.
vec2 beyond(vec2 p, float away) {
  vec2 gone = uEye + uGone.xy - uAside;
  float z = EYE.z - uGone.z;
  return EYE.xy + (gone + (p - EYE.xy - gone) * (away + z) / z) * EYE.z / (away + EYE.z);
}

vec3 sky(vec2 p) {
  float up = clamp((p.y - HORIZON) / 1.5, -0.2, 1.0);
  vec3 c = mix(uLow, uTop, smoothstep(0.0, 0.95, up));
  // Bands of haze go by over the roofs, too slowly to be seen to move.
  float gone = uTime * 0.05;
  float band = sin(p.x * 1.7 + 1.0 + gone + sin(p.y * 9.0 + gone * 0.3)) *
      sin(p.y * 23.0 + p.x * 0.8 - gone * 0.4);
  c *= 1.0 + 0.075 * band * (1.0 - up);
  // It is brighter on the side where the sun is, which itself is too high for
  // the window.
  float aside = p.x - EYE.x - 1.0 + uFrom.x / uFrom.z * 3.0;
  return c + uDay * uBeam * 0.26 * exp(-aside * aside * 0.16) * (1.0 - 0.6 * up);
}

// What is seen through the point [wall] of the wall.
vec3 city(vec2 wall) {
  vec2 p = EYE.xy + uEye + (wall - EYE.xy - uEye - uGone.xy) * EYE.z / (EYE.z - uGone.z);
  vec3 c = sky(p + uAside);
  vec2 q = beyond(wall, 170.0);
  c = lay(c, q, 0.0, uGrow.x, 1.0);
  // Nobody drives or flies before the city is there.
  float open = uCity.x * smoothstep(0.96, 1.0, uGrow.w);
  c += flyers(q, 2.32, 0.05, 0.020, 0.5, 2.0) * open;
  q = beyond(wall, 72.0);
  c = lay(c, q, 1.0, uGrow.y, mix(1.0, 0.8, uDay));
  c += cars(q, 470.0, 1100.0) * open;
  float tower = 1.0 - clamp(uGrow.y * 1.5 - 0.1666667, 0.0, 1.0);
  vec4 board = clock(q + vec2(0.0, tower * CITY.w)) * step(tower, 0.999);
  c = c * (1.0 - board.a) + board.rgb * board.a;
  c += flyers(q, 2.02, -0.04, -0.034, 0.62, 5.0) * open;
  q = beyond(wall, 34.0);
  c = lay(c, q, 2.0, uGrow.z, mix(0.9, 0.5, uDay));
  c += cars(q, 215.0, 470.0) * open;
  c += flyers(q, 2.62, 0.09, 0.055, 0.9, 8.0) * open;
  // The brightest of it is that of the signs on the near towers.
  vec2 g = (beyond(wall, 14.0) - CITY.xy) / CITY.zw;
  vec2 glow = texture(uGlow, clamp(vec2(g.x, 1.0 - g.y), 0.002, 0.998)).rg;
  q = beyond(wall, 14.0);
  c = lay(c, q, 3.0, uGrow.w, mix(0.3, 0.16, uDay));
  c += cars(q, 120.0, 215.0) * open;
  q = beyond(wall, 34.0);
  float grime = dust(q);
  if (grime > 0.0) {
    // It lies in banks, thinner here and there.
    float bank = sin(q.y * 8.0 + q.x * 1.4 + uTime * 0.09) * sin(q.x * 2.3 - q.y * 3.1 + 0.8);
    vec3 grey = uLow * (1.0 + 0.09 * bank - 0.2 * smoothstep(2.1, 0.7, q.y));
    c = mix(c, grey, grime * (0.92 + 0.05 * bank));
  }
  float all_ = smoothstep(0.34, 1.0, uWake);
  return c + lamps(glow * glow) * uCity.x * all_ * uGrow.w * 0.42;
}

// The same as wet ground shows it: no small things, and no fine lines.
vec3 mirror(vec2 p, float wide) {
  vec3 sum = vec3(0.0);
  for (int i = 0; i < 4; i++) {
    float k = float(i);
    vec2 q = p + vec2((k - 1.5) * 0.012, (k - 1.4) * wide);
    vec3 c = sky(q);
    for (int j = 0; j < 4; j++) {
      vec2 s = q;
      s = (s - CITY.xy) / CITY.zw;
      s = vec2(clamp(s.x, 0.0005, 0.9995), (clamp(1.0 - s.y, 0.001, 0.999) + float(j)) * 0.25);
      vec3 a = texture(uCityLight, s).rgb, b = texture(uCityLamps, s).rgb;
      float there = smoothstep(0.06, 0.94, a.b);
      float air = 1.0 - pow(1.0 - clamp(b.b, 0.0, 1.0), uCity.y * mix(1.0, 0.25, float(j) / 3.0));
      b = max(b - 0.03, 0.0);
      c = c * (1.0 - there) + there * uLow * air +
          (a.r * a.r * uShade + a.g * a.g * uBeam) * 2.0 * (1.0 - air) +
          lamps(b.rg * b.rg * 2.0) * uCity.x * uWake;
    }
    sum += c + cars(q, 120.0, 470.0) * uCity.x * 1.4;
  }
  return sum * 0.25 * smoothstep(0.5, 1.0, uGrow.w);
}

// How much of the sun gets through the point [w] of the window.
float hole(vec2 w, float soft) {
  float d = min(min(w.x + 1.455, 4.355 - w.x), min(w.y - 0.545, 2.975 - w.y));
  d = min(d, min(w.x + w.y + 0.58, w.x - w.y + 4.10) * 0.7071 - 0.045);
  d = min(d, min(abs(w.x - 0.7075), abs(w.x - 2.9475)) - 0.0275);
  d = min(d, max(abs(w.y - 2.1825) - 0.0125, max(0.7075 - w.x, w.x - 2.9475)));
  return smoothstep(-soft, soft, d);
}

// How much of it gets to the point [p] of the room: the window has the shape it
// has, and the projector stands in the way.
float reach(vec3 p) {
  if (p.z <= 0.001) {
    return 0.0;
  }
  float way = p.z / -uFrom.z;
  float soft = 0.004 + 0.011 * way;
  float k = hole(p.xy + uFrom.xy * way, soft) * hole(p.xy + uFrom.xy * (way + 0.24 / -uFrom.z), soft);
  if (k <= 0.0 || p.y > 0.7) {
    return k;
  }
  vec2 from = p.xz - THING;
  float high = (0.79 - p.y) / uFrom.y;
  vec2 d = abs(from + uFrom.xz * high);
  k *= smoothstep(-0.02, 0.02, max(max(d.x - 0.57, d.y - 0.44), (d.x + d.y - 0.87) * 0.7071));
  float t = clamp(-dot(from, uFrom.xz) / dot(uFrom.xz, uFrom.xz), 0.0, (0.72 - p.y) / uFrom.y);
  d = abs(from + uFrom.xz * t);
  return k * smoothstep(-0.012, 0.012, max(d.x - 0.45, d.y - 0.35));
}

vec3 develop(vec3 c, vec2 at) {
  vec2 d = (at - vec2(0.56, 0.46)) * vec2(1.5, 1.3);
  float rim = smoothstep(0.2, 1.1, dot(d, d));
  c *= mix(2.1 * (1.0 - 0.5 * rim), 1.42 * (1.0 - 0.18 * rim), uDay);
  c = pow(1.0 - exp(-c), vec3(1.0 / 2.2));
  // Steel in the shadows by night, bleached by day.
  float l = dot(c, vec3(0.3, 0.59, 0.11));
  c = mix(vec3(l), c, mix(1.06, 1.12, uDay));
  float bend = mix(0.3, 0.55, uDay);
  c = c * (1.0 - bend) + c * c * (3.0 - 2.0 * c) * bend;
  vec3 low = mix(vec3(0.030, 0.038, 0.055), vec3(0.070, 0.082, 0.098), uDay);
  return low + (vec3(0.985) - low) * c;
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  // The picture lies one metre before the wall.
  vec3 seen = vec3((uv.x - 0.5) * WIDE + EYE.x, MIDDLE + (0.5 - uv.y) * HIGH, 1.0);
  vec3 eye = EYE + vec3(uEye, 0.0);
  vec3 way = seen - eye;
  eye += vec3(uGone.xy, -uGone.z);
  vec3 at = eye + way * (eye.z / (EYE.z - 1.0));
  bool ground = at.y < 0.0;
  if (ground) {
    at = eye - way * (eye.y / way.y);
  }
  // Where the plate has it, which was made for an eye that stands still.
  vec3 q = EYE + (at - EYE) * ((EYE.z - 1.0) / (EYE.z - at.z));
  vec2 from = vec2((q.x - EYE.x) / WIDE + 0.5, 0.5 - (q.y - MIDDLE) / HIGH);
  from = clamp(from / vec2(ROOM, 1.0), vec2(0.0005), vec2(0.9995, 0.999));
  vec3 light = texture(uRoomLight, vec2(from.x, from.y / TALL)).rgb;
  vec3 more = texture(uRoomMore, vec2(from.x, from.y / TALL)).rgb;
  light = light * light * 2.0;
  more.r = more.r * more.r * 2.0;
  more.g = more.g * more.g;
  float even = texture(uRoomEven, vec2(from.x, from.y / TALL)).r;
  vec3 c = light.r * uWindow + light.g * uHolo + light.b * uLamp + even * even * uEven;
  // The thing over the projector is a lamp too. Its light gets to the floor
  // where the top of the plinth is not in the way.
  vec3 to = vec3(THING.x, 1.4, THING.y) - at;
  float far = dot(to, to);
  float glow = (ground ? to.y : to.z) / (far * sqrt(far));
  glow *= ground ? smoothstep(0.42, 1.5, length(at.xz - THING)) : 1.0;
  c += even * even * glow * uHolo * (ground ? 1.5 : 0.5);
  float sun = max(uSun.r, uSun.b);
  if (sun > 0.001) {
    vec3 p = at;
    float hit = ground ? uFrom.y : 0.0;
    if (!ground && at.y < 0.512) {
      // The sill, which is not on the wall but before it.
      float k = (eye.y - 0.512) / (eye.y - at.y);
      p = eye + (at - eye) * k;
      hit = p.z < 0.30 && p.x > -1.08 && p.x < 4.4 ? uFrom.y : 0.0;
    }
    c += hit > 0.0 ? even * even * 1.15 * hit * reach(p) * uSun : vec3(0.0);
    // The frame of the window, where the plate has the sun on it.
    c += ground ? vec3(0.0) : more.r * uSun * 0.35 * uSide.x;
  }
  more.b = clamp((more.b - 0.03) / 0.95, 0.0, 1.0);
  more.g = max(more.g - 0.004, 0.0);
  if (more.b > 0.0) {
    c += city(at.xy) * more.b;
  } else if (more.g > 0.0) {
    // The window lies in the floor, drawn out as in anything that is not quite
    // a mirror.
    vec3 back = vec3(way.x, -way.y, way.z);
    vec2 p = ground ? (at + back * (at.z / -back.z)).xy : vec2(at.x + 0.3, 1.6);
    // On the wall it is light, and no second sign.
    c += mirror(p + uAside * 0.9, ground ? 0.05 + 0.05 * at.z : 0.25) *
        more.g * (ground ? 1.0 : 0.4);
  }

  // The projector stands nearer, and goes the other way.
  vec2 part = uv + vec2(uEye.x / WIDE, -uEye.y / HIGH) * 0.0236;
  // It is 6.35 metres away from an eye that is 6.5 from the picture.
  vec2 middle = vec2(0.5, 0.5 - (EYE.y - MIDDLE) / HIGH);
  part = middle + ((part - middle) * (6.35 - uGone.z) +
      vec2(uGone.x / WIDE, -uGone.y / HIGH) * 6.5) / 6.35;
  part = (part - PART.xy) / PART.zw;
  if (all(greaterThan(part, vec2(0.0))) && all(lessThan(part, vec2(1.0)))) {
    vec2 cell = vec2(part.x * PART.z / ROOM, (1.0 + clamp(part.y, 0.004, 0.996) * PART.w) / TALL);
    vec3 a = texture(uRoomLight, cell).rgb, b = texture(uRoomMore, cell).rgb;
    even = texture(uRoomEven, cell).r;
    a = a * a * 2.0;
    b.r = b.r * b.r * 2.0;
    b.g = b.g * b.g;
    if (sun > 0.001) {
      // It has two sides that are alike, so the light of the evening is that
      // of the morning turned round.
      vec2 other = vec2((0.4916 - PART.x) * 2.0 / ROOM - cell.x, cell.y);
      float r = texture(uRoomMore, clamp(other, vec2(0.001, 0.0), vec2(PART.z / ROOM - 0.001, 1.0))).r;
      b.r = b.r * uSide.x + r * r * 2.0 * uSide.y;
      b.r *= reach(vec3(THING.x + 0.2 * sign(uFrom.x), 0.86, THING.y));
    }
    // The floor before it gives some of that light back.
    vec3 lit = even * even * (0.07 + 0.13 * part.y) * uHolo;
    vec3 own = lit + a.r * uWindow + a.g * uHolo + a.b * uLamp + b.r * uSun + even * even * uEven +
        b.g * mix(uLow, uTop, 0.4);
    c = c * (1.0 - b.b) + own;
  }

  fragColor = vec4(develop(c, uv), 1.0);
}
