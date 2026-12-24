import 'dart:math' as math;

import 'baked.dart';
import 'outside.dart';
import 'tracer.dart';

double _mix(double a, double b, double t) => a + (b - a) * t;
double _clamp01(double x) => x < 0 ? 0 : (x > 1 ? 1 : x);
double _smooth(double a, double b, double x) {
  final t = _clamp01((x - a) / (b - a));
  return t * t * (3 - 2 * t);
}

/// Cloth, paper and plaster are never one flat value.
Tex matte(
  int hex, {
  double grain = 0.16,
  double scale = 60,
  double rough = 0.8,
  double metal = 0,
}) {
  final c = Lin(hex);
  return (x, y, z, f, o) {
    final n = fbm(x * scale, y * scale, z * scale);
    // It has faded here and got dirty there.
    final age = fbm(x * 6 + 4, y * 6, z * 6 + 9) - 0.5;
    final k = 1 - grain + 2 * grain * n + 0.34 * age;
    o
      ..rgb(c.r * k, c.g * k, c.b * k)
      ..shine((rough + 0.3 * (0.5 - n)).clamp(0.12, 1), metal: metal);
  };
}

/// Old brass: bright where it is touched, brown and dull where it is not.
Tex tarnish(int hex) {
  final c = Lin(hex);
  return (x, y, z, f, o) {
    final age = fbm(x * 24 + 5, y * 24, z * 24);
    final brown = 0.62 * _smooth(0.36, 0.82, age);
    final speck = noise(x * 110, y * 110, z * 110) > 0.86 ? 0.75 : 1.0;
    o
      ..rgb(
        c.r * (1 - 0.55 * brown) * speck,
        c.g * (1 - 0.64 * brown) * speck,
        c.b * (1 - 0.70 * brown) * speck,
      )
      ..shine(0.21 + 0.26 * brown, metal: 0.95);
  };
}

/// A red ribbon that is [half] as wide on each side: ribs across, a firmer
/// edge, and a sheen where it bends towards the light.
Tex satin(double half) {
  final c = Lin(0xA8431F);
  return (x, y, z, f, o) {
    final along = y.abs() > z.abs() ? y : z;
    final rib = 0.5 + 0.5 * math.sin(along * 1700);
    final edge = _smooth(half - 0.0034, half - 0.0022, x.abs());
    final wave = noise(along * 26, x * 30, 3.5);
    final k = (0.74 + 0.2 * rib + 0.38 * (wave - 0.5)) * (1 - 0.42 * edge);
    o
      ..rgb(c.r * k, c.g * k, c.b * k)
      ..shine(0.42 + 0.2 * edge, spec: 0.06);
  };
}

Tex glowing(int hex, double power) {
  final c = Lin(hex);
  return (x, y, z, f, o) {
    o.rgb(0, 0, 0);
    o.glow(c.r * power, c.g * power, c.b * power);
  };
}

// ---------------------------------------------------------------------------
// The room

/// Old plaster: spread with a trowel, yellow with smoke, and cracked where the
/// house has settled.
void _wallTex(double x, double y, double z, int face, Surf o) {
  final big = fbm(x * 0.9 + 3, y * 0.9, 1.7);
  final fine = fbm(x * 9, y * 9, 4.2);
  // Strokes of an arm's length, each patch in a way of its own.
  double strokes(double turn, double seed) {
    final c = math.cos(turn), s = math.sin(turn);
    final u = x * c + y * s, v = y * c - x * s;
    return fbm(u * 3.4 + seed, v * 15 + 1.6 * noise(u * 3, v * 3, seed), seed);
  }

  final way = _smooth(0.42, 0.58, fbm(x * 1.7 + 11, y * 1.7, 6.5));
  final other = _smooth(0.45, 0.6, fbm(x * 1.9 + 4, y * 1.9, 16.5));
  // Most places show one of them only, and the others need not be known.
  var trowel = 0.0;
  if (other < 1) {
    if (way < 1) trowel += strokes(0.5, 8) * (1 - way);
    if (way > 0) trowel += strokes(-0.75, 21) * way;
    trowel *= 1 - other;
  }
  if (other > 0) trowel += strokes(1.45, 33) * other;
  final speck = noise(x * 88, y * 88, 2.5);
  var k =
      0.72 +
      0.34 * big +
      0.18 * (fine - 0.5) +
      0.12 * (trowel - 0.5) +
      0.07 * (speck - 0.5);
  // Water has come in over the window once, and run down.
  final wet = _smooth(0.52, 0.68, fbm(x * 0.7 + 9, y * 0.35, 3.3));
  final stain = wet <= 0 ? 0.0 : wet * (0.5 + fbm(x * 7, y * 0.9, 5.5));
  k *= 1 - 0.13 * stain;
  // Cracks go from where the wall gives way to where it still holds: wide at
  // one end, a hair at the other.
  for (final (cx, from, to, lean, seed) in const [
    (-2.55, 3.2, 1.75, 0.16, 2.5),
    (-2.36, 2.42, 1.95, -0.55, 6.5),
    (0.52, 1.02, 0.35, 0.22, 4.5),
    (2.62, 3.2, 2.35, -0.2, 8.5),
  ]) {
    // It strays no further than this from its line.
    if (y > from || y < to || (x - cx - lean * (from - y)).abs() > 0.24) {
      continue;
    }
    final t = (from - y) / (from - to);
    final path =
        cx +
        lean * (from - y) +
        0.34 * (fbm(seed, y * 2.1, 3) - 0.5) +
        0.05 * (noise(seed, y * 23, 5) - 0.5);
    final wide = 0.0046 * (1 - t) * (0.4 + 0.9 * noise(seed, y * 9, 7));
    final off = (x - path).abs();
    k *= 1 - 0.6 * (1 - _smooth(wide * 0.4, wide + 0.0016, off));
  }
  final smoke = 0.05 * stain;
  o
    ..rgb(0.52 * k * (1 + smoke), 0.49 * k, 0.44 * k * (1 - 2 * smoke))
    ..shine(0.85, spec: 0.03);
}

void _floorTex(double x, double y, double z, int face, Surf o) {
  const board = 0.34;
  final row = (z / board).floor();
  final edge = (z / board) - row;
  final shift = noise(row * 3.7, 0.5, 0.5) * 2.1;
  final along = (x + shift) / 1.9;
  final cut = along - along.floor();
  final seed = row * 5.1 + along.floor() * 3.3;
  final tone = noise(row * 5.1, along.floor() * 3.3, 2.5);
  // Rings that were cut lengthwise, bent around a knot here and there.
  final knot = noise(x * 1.3 + seed, z * 5, 7.5);
  final rings = fbm(x * 1.1 + seed * 7, z * 21 + 3.2 * knot, seed);
  final grain = fbm(x * 2.2 + row * 7, z * 62, row * 1.3);
  final pore = noise(x * 9, z * 190, 3.5);
  var k =
      0.50 +
      0.46 * tone +
      0.34 * (grain - 0.5) +
      0.42 * (rings - 0.5) -
      0.10 * _smooth(0.6, 0.95, pore);
  // Walked on: the varnish is thin where people come from.
  final trod = fbm(x * 1.6 + 2, z * 2.4, 4.4);
  k *= 1 + 0.22 * (trod - 0.5);
  final ends = math.min(cut, 1 - cut) * 1.9,
      sides = math.min(edge, 1 - edge) * board;
  final gap = math.min(ends, sides);
  // Two nails hold each end.
  final nx = ends - 0.05, nz = ((edge - 0.5).abs() - 0.3) * board;
  if (nx * nx + nz * nz < 0.00006) k *= 0.4;
  k *= 1 + 0.18 * (1 - _smooth(0.004, 0.014, gap));
  // Boards shrink, and not all by the same.
  final open = 0.0022 + 0.0044 * noise(row * 2.3 + 0.5, x * 0.8, 9.5);
  if (gap < open) k *= 0.2;
  // Some boards are of a redder tree.
  final red = 0.05 * (noise(row * 9.1, along.floor() * 5.7, 4.5) - 0.5);
  o
    ..rgb(0.30 * k * (1 + red), 0.225 * k, 0.165 * k * (1 - red))
    ..shine(0.21 + 0.36 * trod - 0.10 * (tone - 0.5) + (gap < open ? 0.4 : 0));
}

List<Shape> room() {
  final frame = matte(0x2A2621, grain: 0.1, rough: 0.42);
  final wood = matte(0x37302A, grain: 0.12, scale: 24, rough: 0.45);
  // Paint on wood that has stood in the sun, with the marks of wet cups.
  final paint = matte(0x9C9384, grain: 0.16, scale: 22, rough: 0.6);
  void plaster(double x, double y, double z, int f, Surf o) {
    paint(x, y, z, f, o);
    final peel = fbm(x * 13 + 5, z * 30, y * 13);
    if (peel > 0.64) o.scale(0.55);
    if (peel > 0.62 && peel <= 0.64) o.scale(1.15);
  }

  const w = RoomSpec.wx,
      r = RoomSpec.r,
      s = RoomSpec.sill,
      sp = RoomSpec.spring;
  final top = sp + r;
  Box bar(double x, double y, double hx, double hy) =>
      Box(frame, x, y, -0.13, hx, hy, 0.018);
  final window = <Shape>[
    // Sill, mullions, and the hoop that follows the arch.
    Box(plaster, w, s - 0.03, 0.05, r + 0.13, 0.028, 0.075),
    bar(w, (s + top) / 2, 0.019, (top - s) / 2),
    bar(w, s + 0.36, r, 0.013),
    bar(w, s + 0.76, r, 0.013),
    bar(w, sp, r, 0.017),
    bar(w - r + 0.018, (s + sp) / 2, 0.02, (sp - s) / 2),
    bar(w + r - 0.018, (s + sp) / 2, 0.02, (sp - s) / 2),
    bar(w, s + 0.018, r, 0.02),
    for (var i = 0; i < 28; i++)
      Box(
        frame,
        w + math.cos((i + 0.5) / 28 * math.pi) * (r - 0.016),
        sp + math.sin((i + 0.5) / 28 * math.pi) * (r - 0.016),
        -0.13,
        0.018,
        0.045,
        0.018,
        rot: Rot(roll: (i + 0.5) / 28 * math.pi),
        wear: 0,
        sharp: true,
      ),
  ];
  return [
    WindowWall(Baked.wall(_wallTex))..relief = 0.0035,
    Floor(_floorTex)..relief = 0.0016,
    Box(wood, 0, 0.075, 0.012, 9, 0.075, 0.014),
    Box(wood, 0, 0.158, 0.008, 9, 0.008, 0.012),
    Group(window, w, (s + top) / 2, -0.05, 1.22),
  ];
}

const double plinthX = -0.34, plinthZ = 0.8, plinthTop = 0.86;

/// Works out in advance what does not move, for [Baked.use].
Future<int> bakeRoom() => Baked.bake(_wallTex, _stone.tex);

List<Shape> plinth() => [
  Box(
    Baked.plinth(_stone.tex),
    plinthX,
    plinthTop / 2,
    plinthZ,
    0.52,
    plinthTop / 2,
    0.40,
    wear: 0,
  ),
];

final Box _stone = Box(
  (x, y, z, f, o) {
    // Cast stone: sand, some gravel, bubbles that have opened, and water
    // that has run down from the top.
    final n = fbm(x * 7 + 2, y * 7, z * 7 + 5);
    final sand = noise(x * 130, y * 130, z * 130);
    final (deep, kind) = stones(x * 17 + 3, y * 17, z * 17);
    final (deep2, kind2) = stones(x * 52, y * 52 + 9, z * 52);
    final (hole, which) = stones(x * 30 + 11, y * 30, z * 30 + 5);
    final run =
        fbm(x * 15 + 1, y * 1.3, z * 15) *
        _smooth(-0.45, plinthTop / 2, y) *
        (f == 2 ? 0 : 1);
    var k = 0.80 + 0.30 * n + 0.12 * (sand - 0.5) - 0.18 * run;
    // Few large stones and many small ones, some darker, some paler.
    if (kind > 0.80) {
      k += (kind > 0.9 ? 0.13 : -0.15) * _smooth(0.10, 0.17, deep);
    }
    if (kind2 > 0.62) {
      k += (kind2 > 0.82 ? 0.09 : -0.10) * _smooth(0.12, 0.2, deep2);
    }
    if (which > 0.93) k -= 0.36 * _smooth(0.34, 0.46, hole);
    o
      ..rgb(0.62 * k, 0.585 * k, 0.53 * k)
      ..shine(0.72, spec: 0.03);
  },
  0,
  0,
  0,
  0.52,
  plinthTop / 2,
  0.40,
);

// ---------------------------------------------------------------------------
// The hour outside

/// The sky of a scene, as sRGB colours over the roofs, half way up and at the
/// top, and how strong that is.
Hour _hour(int low, int mid, int top, {double gain = 1, bool day = false}) {
  final l = Lin(low), m = Lin(mid), t = Lin(top);
  List<double> of(Lin c, double k) => [
    c.r * k * gain,
    c.g * k * gain,
    c.b * k * gain,
  ];
  List<double> mix(double a, double b, double c) => [
    for (final (p, q, r) in [(l.r, m.r, t.r), (l.g, m.g, t.g), (l.b, m.b, t.b)])
      (p * a + q * b + r * c) * gain,
  ];
  return Hour(
    low: of(l, 1),
    mid: of(m, 1),
    top: of(t, 1),
    shade: day ? mix(0.30, 0.16, 0) : mix(0.20, 0.34, 0.2),
    beam: day ? const [0.86, 0.74, 0.56] : mix(0.16, 0.42, 0.1),
    warm: day ? const [0.16, 0.13, 0.09] : const [0.86, 0.50, 0.19],
    stars: day ? 0 : 0.42,
    clouds: day ? 0.75 : 0.85,
  );
}

/// What the window shows, for each scene by night and for all of them by day.
Hour hourOf(String name, bool day) => day
    ? _hour(0xF1E7D3, 0xD9DED8, 0xA9BEC4, gain: 1.45, day: true)
    : switch (name) {
        'subjects' => _hour(0x9DB4A2, 0x55796F, 0x22403C),
        'practice' => _hour(0x6787B4, 0x2F4C80, 0x121F40),
        'mentor' => _hour(0xB59A83, 0x66687A, 0x2A3348),
        'focus' => _hour(0xC58E7C, 0x7A566C, 0x2F2744),
        _ => _hour(0x7F9DB0, 0x48688A, 0x22364F),
      };

// ---------------------------------------------------------------------------
// Objects

class Prop {
  Prop(this.shapes, [this.rects = const [], this.marks = const []]);
  final List<Shape> shapes;
  final List<RectLight> rects;

  /// What is drawn on them, for a picture that is made of plain faces.
  final List<Mark> marks;
}

/// Something on the front of a shape: where its middle is there, how far before
/// the middle of the shape, and half its width and height. An arch stands on
/// top of that.
enum MarkKind { dark, lit, label }

typedef Mark = ({
  Shape on,
  MarkKind kind,
  double x,
  double y,
  double z,
  double w,
  double h,
});

typedef Label = ({double x, double w, double h, bool lit});

/// A closed book lying flat, spine to the viewer.
List<Shape> book({
  required double x,
  required double y,
  required double z,
  required double w,
  required double th,
  required double d,
  required double yaw,
  required int cloth,
  int foil = 0xC9AA68,
  List<Label> labels = const [],
  List<double> bands = const [],
  double lamp = 3.2,
}) {
  final rot = Rot(yaw: yaw);
  final cover = matte(cloth, grain: 0.2, scale: 150);
  final c = Lin(cloth),
      gold = Lin(foil),
      card = Lin(0xCFC2A8),
      dark = Lin(0x1B1613);
  final glow = Lin(0xFFB45C);
  Shape at(
    Tex t,
    double lx,
    double ly,
    double lz,
    double hx,
    double hy,
    double hz,
  ) {
    final p = rot.toWorld(lx, ly, lz);
    return Box(t, x + p[0], y + th / 2 + p[1], z + p[2], hx, hy, hz, rot: rot);
  }

  void spine(double lx, double ly, double lz, int f, Surf o) {
    // Threads one way and the other, some thicker than others.
    final thick = 0.6 + 0.8 * noise(lx * 40, ly * 160, 2.5);
    final weave =
        0.5 * 0.2 +
        0.16 * thick * math.sin(lx * 900) * math.sin(ly * 900) +
        0.10 * (noise(lx * 30, ly * 420, 1.5) - 0.5) +
        fbm(lx * 9, ly * 30, 7) * 0.4;
    // The backs of books fade, and the cloth gets shiny from hands.
    final faded = fbm(lx * 5 + 2, ly * 4, yaw * 9);
    final k = (0.68 + weave) * (0.82 + 0.4 * faded);
    final l = (0.3 * c.r + 0.59 * c.g + 0.11 * c.b) * 0.22 * faded;
    o
      ..rgb(c.r * k + l, c.g * k + l, c.b * k + l * 0.8)
      ..shine(0.44 + 0.3 * faded);
    // Gold leaf: rubbed off here and there down to the brown size under it.
    void leaf(double left, Surf o) {
      final t = _smooth(0.34, 0.56, left);
      o
        ..rgb(
          _mix(0.15, gold.r * 0.92, t),
          _mix(0.098, gold.g * 0.9, t),
          _mix(0.05, gold.b * 0.84, t),
        )
        ..shine(_mix(0.6, 0.36, t), metal: 0.9 * t);
    }

    if (f != 4) return;
    for (final b in bands) {
      final e = (lx - b).abs();
      if (e < 0.0032 || (e > 0.0085 && e < 0.0105)) {
        // Gold leaf, gone in places.
        leaf(fbm(lx * 9 + 3, ly * 13, b * 30), o);
      }
    }
    for (final l in labels) {
      final ex = (lx - l.x).abs() / l.w, ey = ly.abs() / l.h;
      if (ex > 1.16 || ey > 1.14) continue;
      if (ex > 1 || ey > 1) {
        leaf(fbm(lx * 12, ly * 12, l.x * 30), o);
        continue;
      }
      // A printed label, or a sash window: the same two crossing rules.
      final cross =
          (lx - l.x).abs() < 0.0032 || (ly - l.h * 0.12).abs() < 0.0028;
      if (cross) {
        o.rgb(dark.r, dark.g, dark.b);
      } else if (l.lit) {
        o.rgb(0.05, 0.04, 0.03);
        // The lamp stands behind the lower half, and the corners are amber.
        final dx = ex * 0.8, dy = ey * 0.8 * (ly > 0 ? 1.15 : 0.7);
        final fall = math.exp(-(dx * dx + dy * dy) * 1.5);
        o.glow(
          glow.r * lamp * (0.42 + 0.78 * fall),
          glow.g * lamp * (0.26 + 1.05 * fall),
          glow.b * lamp * (0.12 + 2.3 * fall * fall),
        );
      } else {
        o.rgb(card.r * 0.34, card.g * 0.34, card.b * 0.36);
      }
    }
  }

  void pages(double lx, double ly, double lz, int f, Surf o) {
    final n = noise(ly * 900 + lx * 3, lz * 4, lx * 4);
    // Gatherings lie one on the other, some a little further in.
    final bound = noise(ly * 190, lx * 2, lz * 2);
    final foxed = _smooth(0.55, 0.8, fbm(lx * 12, ly * 12, lz * 12));
    final k = 0.60 + 0.34 * n + 0.26 * bound - 0.12 * foxed;
    o.rgb(0.80 * k, 0.72 * k, 0.58 * k * (1 - 0.12 * foxed));
  }

  const board = 0.0075;
  return [
    at(cover, 0, th / 2 - board, 0, w / 2, board, d / 2),
    at(cover, 0, -th / 2 + board, 0, w / 2, board, d / 2),
    at(spine, 0, 0, d / 2 - 0.004, w / 2, th / 2, 0.009),
    at(pages, 0, 0, -0.004, w / 2 - 0.013, th / 2 - board, d / 2 - 0.013),
  ];
}

/// Home: a stack of books that is also a house with someone still up.
Prop booksHouse(bool day) {
  const x = plinthX, z = plinthZ, k = 1.17;
  final lamp = day ? 0.0 : 1.0;
  var y = plinthTop;
  final shapes = <Shape>[];
  void add(
    double dx,
    double w,
    double th,
    double d,
    double yaw,
    int cloth, {
    List<Label> labels = const [],
    List<double> bands = const [],
  }) {
    shapes.addAll(
      book(
        x: x + dx,
        y: y,
        z: z,
        w: w * k,
        th: th * k,
        d: d * k,
        yaw: yaw,
        cloth: cloth, //
        labels: [
          for (final l in labels)
            (x: l.x * k, w: l.w * k, h: l.h * k, lit: l.lit && !day),
        ],
        bands: [for (final b in bands) b * k],
      ),
    );
    y += th * k;
  }

  const turn = -0.42;
  add(
    0.0,
    0.84,
    0.135,
    0.60,
    turn + 0.03,
    0x2B3A40,
    bands: const [-0.36, -0.3, 0.3, 0.36],
    labels: const [(x: 0.0, w: 0.036, h: 0.046, lit: false)],
  );
  add(
    -0.01,
    0.76,
    0.085,
    0.55,
    turn - 0.09,
    0x8A7A62,
    bands: const [-0.3, 0.3],
  );
  add(
    0.005,
    0.74,
    0.18,
    0.53,
    turn + 0.045,
    0x4A2F24,
    bands: const [-0.335, 0.335],
    labels: const [
      (x: -0.215, w: 0.043, h: 0.056, lit: false),
      (x: 0.0, w: 0.043, h: 0.056, lit: false),
      (x: 0.215, w: 0.043, h: 0.056, lit: true),
    ],
  );
  add(
    -0.005,
    0.69,
    0.07,
    0.50,
    turn - 0.05,
    0x39443C,
    bands: const [-0.28, 0.28],
  );

  // The last one is laid face down, open: a gable roof.
  const half = 0.47 * k, pitch = 0.60, dz = 0.55 * k, face = turn + 0.02;
  final yaw = Rot(yaw: face);
  final cloth = matte(0x7E3F25, grain: 0.18, scale: 140, rough: 0.55);
  void leaf(double sx, double off, double hx, double hy, double hz, Tex t) {
    final roll = -sx * pitch;
    final cx = math.cos(roll), sn = math.sin(roll);
    final lx = sx * half / 2, ly = -off;
    final p = yaw.toWorld(cx * lx - sn * ly, sn * lx + cx * ly, 0);
    shapes.add(
      Box(
        t,
        x + 0.005 + p[0],
        y + math.sin(pitch) * half - 0.004 + p[1],
        z + p[2],
        hx,
        hy,
        hz,
        rot: Rot(yaw: face, roll: roll),
      ),
    );
  }

  void leaves(double lx, double ly, double lz, int f, Surf o) {
    final n = noise(ly * 1100, lz * 3, lx * 5);
    final bound = noise(ly * 210, lz * 2, lx * 2);
    final k = 0.58 + 0.34 * n + 0.26 * bound;
    o.rgb(0.82 * k, 0.745 * k, 0.61 * k);
  }

  for (final s in const [-1.0, 1.0]) {
    leaf(s, 0, half / 2, 0.0075, dz / 2, cloth);
    leaf(s, 0.027, half / 2 - 0.016, 0.019, dz / 2 - 0.013, leaves);
  }
  final ridge = y + math.sin(pitch) * half;
  shapes.add(
    Frustum(
      cloth,
      x + 0.005,
      ridge,
      z,
      dz / 2,
      0.013,
      0.013,
      rot: Rot(yaw: face, pitch: math.pi / 2),
    ),
  );

  // Attic light, seen through the gap under the pages.
  final back = yaw.toWorld(0, 0.085 * k, -0.14),
      out = yaw.toWorld(0, 0, 1),
      wide = yaw.toWorld(0.09, 0, 0);
  final attic = RectLight(
    [x + back[0] + out[0] * 0.01, y + back[1], z + back[2] + out[2] * 0.01],
    wide,
    const [0, 0.055, 0],
    out,
    Lin(0xFFAE58),
  );
  shapes.add(
    Box(
      (lx, ly, lz, f, o) {
        // Somebody's lamp stands on the floor of the attic.
        // By day its milky glass is only pale.
        day ? o.rgb(0.56, 0.52, 0.44) : o.rgb(0.10, 0.075, 0.055);
        final u = lx / 0.1, v = (ly + 0.045) / 0.075;
        final near = math.exp(-(u * u + v * v) * 1.7) * 2.1 * lamp;
        o.glow(near, 0.46 * near, 0.12 * near);
      },
      x + back[0],
      y + back[1],
      z + back[2],
      0.1,
      0.06,
      0.004,
      rot: yaw,
    )..castsShadow = false,
  );

  // A stub of pencil: the chimney.
  final stub = matte(0x7E4A33, grain: 0.34, scale: 50);
  final at = yaw.toWorld(0.235 * k, 0, -0.06);
  final cx = x + at[0], cz = z + at[2], top = ridge - 0.02;
  shapes
    ..add(
      Frustum(
        (lx, ly, lz, f, o) {
          stub(lx, ly, lz, f, o);
          // Soot from the top down, and lacquer that has gone dull.
          final soot = _smooth(
            -0.02,
            0.085,
            ly + 0.05 * fbm(lx * 60, ly * 20, lz * 60) - 0.02,
          );
          o.scale(1 - 0.62 * soot);
          o.shine(0.72 + 0.2 * soot);
        },
        cx,
        top - 0.05,
        cz,
        0.085,
        0.024,
        0.024,
      ),
    )
    ..add(
      Frustum(
        matte(0xC2B59B, grain: 0.1),
        cx,
        top + 0.045,
        cz,
        0.012,
        0.0255,
        0.0255,
      ),
    );

  // Ribbon marker over the edge of the plinth, like a front step.
  final ribbon = satin(0.019);
  final front = z + 0.402;
  shapes
    ..add(
      Box(
        ribbon,
        x - 0.1,
        plinthTop + 0.004,
        front - 0.04,
        0.019,
        0.0018,
        0.05,
        rot: Rot(yaw: 0.05),
      ),
    )
    ..add(
      Box(
        ribbon,
        x - 0.098,
        plinthTop - 0.1,
        front + 0.006,
        0.019,
        0.105,
        0.002,
        rot: Rot(roll: 0.02),
      ),
    );

  // One more leans against the stack, waiting its turn.
  const lean = 0.30;
  final side = Rot(yaw: turn - 0.16, roll: lean);
  final volume = matte(0x5B6A66, grain: 0.18, scale: 150, rough: 0.58),
      sheet = matte(0xC9B994, grain: 0.22, scale: 260);
  for (final (tex, off, hx, hy, hz) in [
    (volume, -0.029, 0.007, 0.335, 0.225),
    (volume, 0.029, 0.007, 0.335, 0.225),
    (sheet, 0.0, 0.023, 0.323, 0.213),
  ]) {
    final p = side.toWorld(off, 0, 0);
    shapes.add(
      Box(
        tex,
        x - 0.585 + p[0],
        plinthTop + 0.337 + p[1],
        z + 0.13 + p[2],
        hx,
        hy,
        hz,
        rot: side,
      ),
    );
  }

  final third = Rot(yaw: turn + 0.045);
  final pane = third.toWorld(0.215 * k, 0, 0.278 * k);
  final lit = RectLight(
    [x + pane[0], plinthTop + (0.135 + 0.085 + 0.09) * k, z + pane[2]],
    third.toWorld(0.04, 0, 0),
    const [0, 0.05, 0],
    third.toWorld(0, 0, 1),
    Lin(0xFFB45C),
  );
  return Prop([
    Group(shapes, x, plinthTop + 0.42, z, 1.0),
  ], day ? const [] : [attic, lit]);
}

Lin _lightOf(double k) => Lin.raw(1.0 * k, 0.50 * k, 0.14 * k);

/// Places parts in the local space of a turned object, [k] times their size.
class _Set {
  _Set(this.x, this.y, this.z, double yaw, [this.k = 1])
    : rot = Rot(yaw: yaw),
      _yaw = yaw;
  final double x, y, z, k, _yaw;
  final Rot rot;
  final shapes = <Shape>[];

  List<double> at(double lx, double ly, double lz) {
    final p = rot.toWorld(lx * k, ly * k, lz * k);
    return [x + p[0], y + p[1], z + p[2]];
  }

  Tex _t(Tex t) =>
      (x, y, z, f, o) => t(x / k, y / k, z / k, f, o);

  Box box(
    Tex t,
    double lx,
    double ly,
    double lz,
    double hx,
    double hy,
    double hz, {
    double yaw = 0,
    double roll = 0,
    double pitch = 0,
  }) {
    final p = at(lx, ly, lz);
    final b = Box(
      _t(t),
      p[0],
      p[1],
      p[2],
      hx * k,
      hy * k,
      hz * k,
      rot: Rot(yaw: _yaw + yaw, roll: roll, pitch: pitch),
    );
    shapes.add(b);
    return b;
  }

  Frustum turned(
    Tex t,
    double lx,
    double ly,
    double lz,
    double h2,
    double r0,
    double r1, {
    double yaw = 0,
    double roll = 0,
    double pitch = 0,
  }) {
    final p = at(lx, ly, lz);
    final s = Frustum(
      _t(t),
      p[0],
      p[1],
      p[2],
      h2 * k,
      r0 * k,
      r1 * k,
      rot: Rot(yaw: _yaw + yaw, roll: roll, pitch: pitch),
    );
    shapes.add(s);
    return s;
  }

  void ball(Tex t, double lx, double ly, double lz, double r) {
    final p = at(lx, ly, lz);
    shapes.add(Ball(_t(t), p[0], p[1], p[2], r * k));
  }

  void solid(
    Tex t,
    double lx,
    double ly,
    double lz,
    double radius,
    List<List<double>> planes,
  ) {
    final p = at(lx, ly, lz);
    shapes.add(
      Convex(_t(t), p[0], p[1], p[2], radius * k, [
        for (final q in planes) [q[0], q[1], q[2], q[3] * k],
      ], rot: rot),
    );
  }

  void field(
    Tex t,
    double lx,
    double ly,
    double lz,
    double radius,
    double Function(double, double, double) sdf,
  ) {
    final p = at(lx, ly, lz);
    shapes.add(
      Field(
        _t(t),
        p[0],
        p[1],
        p[2],
        radius * k,
        (x, y, z) => sdf(x / k, y / k, z / k) * k,
      ),
    );
  }

  void glass(
    double lx,
    double ly,
    double lz,
    double radius,
    double Function(double, double, double) sdf,
  ) {
    final p = at(lx, ly, lz);
    shapes.add(
      Glass(
        p[0],
        p[1],
        p[2],
        radius * k,
        (x, y, z) => sdf(x / k, y / k, z / k) * k,
      ),
    );
  }

  List<double> way(double lx, double ly, double lz) =>
      rot.toWorld(lx * k, ly * k, lz * k);
}

/// How far the drawers are pulled out, from the lowest up.
const List<double> _pull = [0.40, 0.27, 0.14, 0.0];

/// The way a part of [drawerStairs] has come out of the case, or null for a
/// part that does not slide. Each drawer has eight parts, after the case.
List<double>? drawerPull(int part) {
  final row = part == 36 ? 0 : (part - 10) ~/ 8;
  if (part < 10 || row > 2) return null;
  return Rot(yaw: _catalogueYaw).toWorld(0, 0, _pull[row] * _catalogueSize);
}

const double _catalogueYaw = -0.40, _catalogueSize = 1.2;

/// Subjects: a card catalogue. Pulled out one further than the next, its
/// drawers are a flight of stairs to a small lit door.
///
/// With [cut] the lid is two leaves, the second one last in the list, for the
/// two leaves of a roof. When it is [plain], the door and the labels are not
/// painted on but told apart.
Prop drawerStairs(bool day, {bool cut = false, bool plain = false}) {
  final marks = <Mark>[];
  const w = 0.86, d = 0.50, row = 0.205;
  final s = _Set(
    plinthX,
    plinthTop,
    plinthZ - 0.09,
    _catalogueYaw,
    _catalogueSize,
  );
  final wood = Lin(0x6C6D4C), edge = Lin(0x8C7A52), brass = Lin(0xC9A45A);
  final card = Lin(0xEADFC4), ink = Lin(0x2B2723), glow = Lin(0xFFB45C);
  void grain(double x, double y, double z, int f, Surf o) {
    // Dark pores, short and thin, along the grain.
    final pore = _smooth(0.66, 0.9, noise(x * 16, y * 330, z * 16));
    final n =
        fbm(x * 5, y * 62, z * 5 + 2) * 0.5 +
        noise(x * 2, y * 160, z * 2) * 0.14 -
        0.13 * pore +
        0.03;
    // Long rings in the veneer, and wax that has gathered here and there.
    final rings = fbm(
      x * 1.7 + 3,
      y * 15 + 2.4 * fbm(x * 2, y * 2, z * 2),
      z * 1.7,
    );
    final k = (0.66 + n) * (0.87 + 0.27 * rings);
    o
      ..rgb(wood.r * k, wood.g * k, wood.b * k)
      ..shine(0.30 + 0.24 * fbm(x * 7, y * 7, z * 7));
  }

  // The case: sides, back, top, and shelves between the drawers.
  const rows = 4, h = row * rows + 0.03;
  for (final sx in const [-1.0, 1.0]) {
    s.box(
      // Here the grain stands.
      (x, y, z, f, o) =>
          grain(y + sx * 2.7, z + 5 + 0.02 * fbm(y * 2, z * 4, 1), x, f, o),
      sx * (w / 2 - 0.012),
      h / 2,
      0,
      0.012,
      h / 2,
      d / 2,
    );
  }
  s.box(grain, 0, h / 2, -d / 2 + 0.008, w / 2, h / 2, 0.008);
  Shape lid(double from, double to) {
    final middle = (from + to) / 2;
    return s.box(
      (x, y, z, f, o) => grain(x + middle, y, z, f, o),
      middle,
      h + 0.012,
      0,
      (to - from) / 2,
      0.014,
      d / 2 + 0.018,
    );
  }

  const over = w / 2 + 0.018;
  lid(-over, cut ? 0 : over);
  for (var i = 0; i <= rows; i++) {
    s.box(grain, 0, 0.012 + i * row, 0, w / 2 - 0.02, 0.008, d / 2 - 0.004);
  }
  s.box(
    (x, y, z, f, o) => o.rgb(edge.r * 0.5, edge.g * 0.5, edge.b * 0.5),
    0,
    h + 0.03,
    0,
    w / 2 - 0.05,
    0.004,
    d / 2 - 0.05,
  );

  const pull = _pull;
  const fw = w / 2 - 0.028, fh = row / 2 - 0.012;
  for (var i = 0; i < rows; i++) {
    final cy = 0.02 + row * (i + 0.5);
    final out = pull[i], front = d / 2 + out;
    void face(double x, double y, double z, int f, Surf o) {
      grain(x * (i.isOdd ? -1 : 1) + i * 7.3, y + i * 1.37, z + i, f, o);
      if (f != 4 || plain) return;
      final rim = math.min(fw - x.abs(), fh - y.abs());
      if (rim < 0.016) {
        // A cock bead all around, with dirt in the corner behind it.
        if (rim > 0.0115) o.scale(0.42);
        return;
      }
      if (i == rows - 1) {
        // The door at the head of the stairs.
        final dx = x.abs(),
            top = 0.018 + math.sqrt(math.max(0, 0.034 * 0.034 - dx * dx));
        final inside = dx < 0.034 && y < top && y > -fh + 0.004;
        final rim =
            dx < 0.043 &&
            y < 0.018 + math.sqrt(math.max(0, 0.043 * 0.043 - dx * dx));
        if (inside) {
          final k = day ? 0.0 : 3.4;
          final bars = (x.abs() < 0.0022) || ((y - 0.018).abs() < 0.002);
          o.rgb(0.16, 0.12, 0.08);
          if (!bars) {
            final u = dx / 0.034, v = (y + 0.03) / 0.07;
            final fall = math.exp(-(u * u + v * v) * 0.95);
            o.glow(
              glow.r * k * (0.42 + 0.72 * fall),
              glow.g * k * (0.26 + 0.98 * fall),
              glow.b * k * (0.12 + 2.1 * fall * fall),
            );
          }
          return;
        }
        if (rim) {
          o
            ..rgb(brass.r * 0.7, brass.g * 0.7, brass.b * 0.7)
            ..shine(0.28, metal: 0.8);
          return;
        }
      }
      for (final c in const [-0.24, 0.24]) {
        final ex = (x - c).abs(), ey = (y - 0.018).abs();
        if (ex < 0.068 && ey < 0.03) {
          if (ex > 0.058 || ey > 0.021) {
            // Bright where fingers go, brown towards the paper.
            final worn = noise(x * 60, y * 60, i * 3.0);
            final dim =
                (0.35 + 0.65 * worn) * (ex < 0.0615 && ey < 0.0245 ? 0.6 : 1);
            o
              ..rgb(brass.r * dim, brass.g * dim * 0.96, brass.b * dim * 0.85)
              ..shine(0.40 - 0.18 * worn, metal: 0.95);
          } else {
            final line = (y - 0.018 + 0.03) * 110;
            final written =
                line - line.floor() < 0.32 &&
                ex < 0.044 - 0.018 * noise(line.floor() * 3.1, c * 9, i * 2.0);
            final k = written ? 0.0 : 1.0;
            o.rgb(
              _mix(ink.r, card.r * 0.8, k),
              _mix(ink.g, card.g * 0.8, k),
              _mix(ink.b, card.b * 0.8, k),
            );
          }
        }
      }
    }

    final front_ = s.box(face, 0, cy, front, fw, fh, 0.011);
    if (plain) {
      void mark(MarkKind kind, double x, double y, double w, double h) =>
          marks.add((
            on: front_,
            kind: kind,
            x: x * s.k,
            y: y * s.k,
            z: 0.011 * s.k,
            w: w * s.k,
            h: h * s.k,
          ));
      if (i == rows - 1) {
        const foot = -fh + 0.004;
        mark(MarkKind.lit, 0, (0.018 + foot) / 2, 0.034, (0.018 - foot) / 2);
      }
      mark(MarkKind.label, -0.24, 0.018, 0.068, 0.03);
      mark(MarkKind.label, 0.24, 0.018, 0.068, 0.03);
    }
    if (i < rows - 1) {
      for (final c in const [-0.24, 0.24]) {
        s.turned(
          (x, y, z, f, o) {
            final rim = math.sqrt(x * x + z * z) / 0.015;
            final k = f == 0 ? 0.5 : 0.95 - 0.35 * rim * rim;
            o
              ..rgb(brass.r * k, brass.g * k, brass.b * k * 0.95)
              ..shine(0.24 + 0.1 * rim, metal: 0.95);
          },
          c,
          cy - 0.045,
          front + 0.02,
          0.012,
          0.011,
          0.015,
          pitch: math.pi / 2,
        );
      }
    }
    if (out == 0) continue;
    // The body of the drawer and the cards standing in it.
    final mid = d / 2 + out / 2 - 0.05, len = out / 2 + 0.05;
    for (final sx in const [-1.0, 1.0]) {
      s.box(grain, sx * (fw - 0.02), cy - 0.012, mid, 0.008, fh - 0.018, len);
    }
    void cards(double x, double y, double z, int f, Surf o) {
      final n = noise(z * 420, x * 3, i * 5.0),
          tab = noise((z * 30).floor() * 1.7, i * 3.0, 2.5);
      var k = 0.62 + 0.5 * n;
      if (f == 2 && (x - (tab - 0.5) * 0.6).abs() < 0.045) k *= 1.22;
      o.rgb(card.r * k, card.g * k, card.b * k * 0.98);
    }

    for (final c in const [-0.195, 0.195]) {
      s.box(cards, c, cy - 0.022, mid - 0.004, 0.178, fh - 0.026, len - 0.006);
    }
    s.box(grain, 0, cy - 0.012, mid, 0.006, fh - 0.018, len);
  }

  // One card has been left out on the top, and a ribbon hangs from a drawer.
  s.box(
    matte(0xD9CDB2, grain: 0.1),
    -0.16,
    h + 0.031,
    0.05,
    0.1,
    0.0015,
    0.065,
    yaw: 0.3,
  );
  s.box(
    matte(0xA8431F, grain: 0.12),
    0.16,
    0.02 + row * 0.5 - 0.10,
    d / 2 + pull[0] + 0.016,
    0.017,
    0.10,
    0.0016,
  );

  if (cut) lid(0, over);
  // It has been waxed so often that the grain is felt no more.
  for (final shape in s.shapes) {
    shape.relief = 0.0004;
  }

  final door = s.at(0, 0.02 + row * 3.5 - 0.02, d / 2 + 0.02);
  final lit = RectLight(
    door,
    s.way(0.032, 0, 0),
    const [0, 0.05, 0],
    s.rot.toWorld(0, 0, 1),
    _lightOf(5),
  );
  return Prop([
    Group(s.shapes, plinthX, plinthTop + 0.45, plinthZ, 1.15),
  ], day ? const [] : [lit], marks);
}

/// Practice: a pencil set upright is a lighthouse; its shavings are the sea.
///
/// With [cut] the tower is a stack of its bands, which the frames between two
/// plates move one by one. When it is [plain], the paint is as good as new, and
/// the door and the windows are told apart.
Prop pencilLight(bool day, {bool cut = false, bool plain = false}) {
  final marks = <Mark>[];
  final s = _Set(plinthX, plinthTop, plinthZ, 0.22, 1.24);
  const r = 0.135;
  final rust = Lin(0x9C4524),
      cream = Lin(0xD8CBB0),
      gold = Lin(0xC9AA68),
      glow = Lin(0xFFB860);
  const base = 0.10, body = 0.66, top = base + body;
  void paint(double x, double y, double z, int f, Surf o) {
    // Bands of paint, a door and two windows on the side that faces us.
    final v = (y + body / 2) / body;
    final band = (v * 4.999).floor();
    final c = band.isEven ? rust : cream;
    if (plain) {
      o
        ..rgb(c.r * 0.9, c.g * 0.9, c.b * 0.9)
        ..shine(0.3);
      return;
    }
    final k = 0.74 + 0.34 * fbm(x * 8, y * 22, z * 8);
    o
      ..rgb(c.r * k, c.g * k, c.b * k)
      ..shine(0.26 + 0.16 * fbm(x * 14, y * 14, z * 14));
    // Lacquer chips off along the edges, and the wood is under it.
    final turn = math.atan2(x, z) / (math.pi / 3) + 0.5;
    final corner = 0.5 - (turn - turn.floor() - 0.5).abs();
    final chip =
        0.62 * fbm(x * 17 + 3, y * 17, z * 17) +
        0.38 * fbm(x * 58, y * 58, z * 58);
    final holds = 0.655 - 0.17 * (1 - _smooth(0.0, 0.10, corner));
    if (chip > holds) {
      final deep = _smooth(holds + 0.004, holds + 0.018, chip);
      // The lip of the paint throws a shadow on the wood.
      final wood =
          k * (0.45 + 0.55 * deep) * (0.8 + 0.3 * noise(x * 30, y * 9, z * 30));
      o
        ..rgb(0.60 * wood, 0.45 * wood, 0.29 * wood)
        ..shine(0.7);
    }
    final near = (v * 4.999 - band);
    if (near < 0.03) {
      o
        ..rgb(gold.r * 0.65, gold.g * 0.65, gold.b * 0.65)
        ..shine(0.28, metal: 0.8);
    }
    if (z > 0) {
      void hole(double cx, double cy, double w, double h, bool lit) {
        final ex = (x - cx).abs(), ey = y - cy;
        final arch =
            ey < h || (ex * ex + (ey - h) * (ey - h) < w * w && ey >= h);
        if (ex > w || ey < -h || !arch) return;
        o.rgb(0.07, 0.055, 0.05);
        if (lit && !day && ex > 0.0025)
          o.glow(glow.r * 3.2, glow.g * 3.2, glow.b * 3.2);
      }

      hole(0.0, -body / 2 + 0.055, 0.026, 0.045, false);
      hole(0.0, -body / 2 + 0.28, 0.014, 0.018, false);
      hole(0.0, body / 2 - 0.17, 0.014, 0.018, true);
    }
  }

  final hex = [
    for (var i = 0; i < 6; i++)
      [
        math.sin(i * math.pi / 3),
        0.0,
        math.cos(i * math.pi / 3),
        r * math.cos(math.pi / 6),
      ],
  ];
  final bands = cut ? 5 : 1;
  for (var i = 0; i < bands; i++) {
    final middle = body * ((i + 0.5) / bands - 0.5);
    s.solid(
      (x, y, z, f, o) => paint(x, y + middle, z, f, o),
      0,
      base + body / 2 + middle,
      0,
      0.5,
      [
        ...hex,
        [0, 1, 0, body / bands / 2],
        [0, -1, 0, body / bands / 2],
      ],
    );
  }
  if (plain) {
    void hole(MarkKind kind, double y, double w, double h) => marks.add((
      on: s.shapes.last,
      kind: kind,
      x: 0,
      y: y * s.k,
      z: r * math.cos(math.pi / 6) * s.k,
      w: w * s.k,
      h: h * s.k,
    ));
    hole(MarkKind.dark, -body / 2 + 0.055, 0.026, 0.045);
    hole(MarkKind.dark, -body / 2 + 0.28, 0.014, 0.018);
    hole(MarkKind.lit, body / 2 - 0.17, 0.014, 0.018);
  }
  // An eraser for a rock.
  s.box(
    (x, y, z, f, o) {
      final sleeve = x > 0.02;
      // Rubbed round and smudged with graphite.
      final smudge = sleeve
          ? 0.0
          : _smooth(0.5, 0.75, fbm(x * 9, y * 14, z * 9));
      final k = 0.75 + 0.35 * fbm(x * 12, y * 12, z * 12) - 0.24 * smudge;
      o.rgb(
        (sleeve ? 0.20 : 0.70) * k,
        (sleeve ? 0.28 : 0.60) * k,
        (sleeve ? 0.36 : 0.52) * k,
      );
    },
    0.02,
    base / 2,
    0,
    0.30,
    base / 2,
    0.19,
    yaw: -0.34,
  );
  // Gallery, lantern, and the sharpened cone for a roof.
  final dark = matte(0x231F1B, grain: 0.1, rough: 0.3);
  s
    ..turned(dark, 0, top + 0.010, 0, 0.011, r + 0.022, r + 0.026)
    ..turned(
      (x, y, z, f, o) {
        final a = math.atan2(x, z) / (math.pi / 6);
        final post = (a - a.roundToDouble()).abs() < 0.07;
        o.rgb(0.10, 0.08, 0.06);
        if (!post && !day) {
          final v = (y / 0.048).abs(), u = (a - a.roundToDouble()).abs() * 2;
          final fall = math.exp(-(v * v * 1.1 + u * u * 0.8));
          o.glow(
            glow.r * 2.9 * (0.42 + 0.7 * fall),
            glow.g * 2.9 * (0.28 + 0.92 * fall),
            glow.b * 2.9 * (0.14 + 1.6 * fall * fall),
          );
        }
        if (!post && day) o.rgb(0.62, 0.60, 0.52);
      },
      0,
      top + 0.068,
      0,
      0.048,
      0.088,
      0.088,
    )
    ..turned(dark, 0, top + 0.122, 0, 0.008, 0.118, 0.118);
  void wood(double x, double y, double z, int f, Surf o) {
    final a = math.atan2(x, z);
    final k =
        0.74 +
        0.34 * fbm(math.cos(a) * 3, y * 9, math.sin(a) * 3) +
        0.12 * noise(a * 26, y * 5, 2);
    o
      ..rgb(0.66 * k, 0.49 * k, 0.31 * k)
      ..shine(0.6);
  }

  s
    ..turned(wood, 0, top + 0.250, 0, 0.122, 0.114, 0.036)
    ..turned(
      matte(0x3A3D44, grain: 0.14, scale: 120, rough: 0.34, metal: 0.5),
      0,
      top + 0.424,
      0,
      0.052,
      0.036,
      0.004,
    );
  // Shavings: shallow ruffled fans with a painted rim.
  void shaving(
    double lx,
    double ly,
    double lz,
    double size,
    double roll,
    double pitch,
    double yaw,
  ) {
    s.turned(
      (x, y, z, f, o) {
        final a = math.atan2(x, z);
        final q = math.sqrt(x * x + z * z) / size;
        final k =
            0.62 +
            0.34 * math.sin(a * 23).abs() +
            0.12 * noise(a * 9, q * 5, 3);
        if (q > 0.88) {
          o.rgb(rust.r * k, rust.g * k, rust.b * k);
        } else {
          o.rgb(0.68 * k, 0.51 * k, 0.33 * k);
        }
      },
      lx,
      ly,
      lz,
      size * 0.2,
      size,
      size * 0.14,
      roll: roll,
      pitch: pitch,
      yaw: yaw,
    );
  }

  shaving(-0.33, 0.05, 0.17, 0.115, 0.5, 0.2, 0.3);
  shaving(-0.20, 0.04, 0.29, 0.092, -0.35, 0.35, 1.1);
  shaving(0.30, 0.045, 0.27, 0.105, -0.45, 0.25, 0.4);
  shaving(0.40, 0.035, 0.08, 0.082, 0.3, -0.1, 2.0);
  shaving(0.07, 0.035, 0.31, 0.075, 0.25, 0.4, 0.7);
  shaving(-0.42, 0.03, -0.02, 0.075, 0.2, 0.1, 2.6);

  final lamp = s.at(0, top + 0.068, 0);
  RectLight side(double nx, double nz) => RectLight(
    [lamp[0] + nx * 0.12, lamp[1], lamp[2] + nz * 0.12],
    [nz * 0.1, 0, -nx * 0.1],
    const [0, 0.045, 0],
    [nx, 0, nz],
    _lightOf(4),
  );
  return Prop([
    Group(s.shapes, plinthX, plinthTop + 0.7, plinthZ, 1.1),
  ], day ? const [] : [side(-0.6, -0.8), side(0.6, 0.8)], marks);
}

/// Mentor: a desk lamp bent over an open book, like somebody explaining it.
Prop lampTeacher(bool day) {
  final s = _Set(plinthX, plinthTop, plinthZ, -0.12, 1.2);
  // Enamel over steel, and brass that somebody polishes on Sundays.
  final coat = matte(0x55695E, grain: 0.10, scale: 40, rough: 0.16),
      brass = tarnish(0xC49B55);
  void green(double x, double y, double z, int f, Surf o) {
    coat(x, y, z, f, o);
    // Knocked off here and there: black iron with a little rust.
    final chip =
        0.6 * fbm(x * 22 + 3, y * 22, z * 22) +
        0.4 * fbm(x * 70, y * 70, z * 70);
    if (chip > 0.685) {
      o
        ..rgb(0.055, 0.036, 0.026)
        ..shine(0.7);
    }
  }

  // Foot, two arms and a joint between them.
  s
    ..turned(green, 0.30, 0.018, -0.12, 0.018, 0.135, 0.122)
    ..turned(brass, 0.30, 0.044, -0.12, 0.010, 0.03, 0.024);
  void arm(double x0, double y0, double x1, double y1, double r, Tex t) {
    final dx = x1 - x0, dy = y1 - y0, l = math.sqrt(dx * dx + dy * dy);
    s.turned(
      t,
      (x0 + x1) / 2,
      (y0 + y1) / 2,
      -0.12,
      l / 2,
      r,
      r,
      roll: -math.atan2(dx, dy),
    );
  }

  const ex = 0.415, ey = 0.50, hx = 0.035, hy = 0.90;
  arm(0.30, 0.04, ex, ey, 0.0135, brass);
  arm(ex, ey, hx, hy, 0.0125, brass);
  final neck = s.at(hx, hy, -0.12);
  s
    ..ball(green, ex, ey, -0.12, 0.03)
    ..ball(green, hx, hy, -0.12, 0.028);
  // The shade looks down and a little towards the reader.
  const tilt = -0.42, lean = 0.20;
  final head = Rot(yaw: -0.12, roll: tilt, pitch: lean);
  final axis = head.toWorld(0, -1, 0);
  Frustum shade(Tex t, double along, double h2, double r0, double r1) {
    final k = s.k, a = along * k;
    final f = Frustum(
      s._t(t),
      neck[0] + axis[0] * a,
      neck[1] + axis[1] * a,
      neck[2] + axis[2] * a,
      h2 * k,
      r0 * k,
      r1 * k,
      rot: head,
    );
    s.shapes.add(f);
    return f;
  }

  shade(brass, 0.035, 0.03, 0.05, 0.032);
  shade(
    (x, y, z, f, o) {
      if (f == 2) {
        // Looking up into the lamp.
        o.rgb(0.2, 0.16, 0.1);
        final q = math.sqrt(x * x + z * z) / 0.24;
        if (!day) o.glow(3.4 - 1.5 * q, 2.3 - 1.1 * q, 1.15 - 0.6 * q);
        return;
      }
      green(x, y, z, f, o);
      if (y < -0.082) {
        o
          ..rgb(0.52, 0.36, 0.15)
          ..shine(0.26, metal: 0.95);
      }
    },
    0.155,
    0.09,
    0.20,
    0.055,
  );

  // The book: covers, two blocks of pages that rise to the gutter.
  final cover = matte(0x6E3220, grain: 0.18, scale: 150, rough: 0.5);
  const bw = 0.33, bd = 0.25;
  for (final sx in const [-1.0, 1.0]) {
    s.box(
      cover,
      -0.13 + sx * bw / 2,
      0.008,
      0.13,
      bw / 2 + 0.008,
      0.007,
      bd + 0.012,
    );
    s.box(
      (x, y, z, f, o) {
        // The paper is browner at its edges.
        final rim = math.max(x.abs() / (bw / 2), z.abs() / bd);
        final paper =
            0.74 +
            0.22 * fbm(x * 9, y * 9, z * 9) -
            0.14 * _smooth(0.8, 1.02, rim);
        o.rgb(0.83 * paper, 0.76 * paper, 0.63 * paper);
        if (f != 2) {
          o.scale(0.72 + 0.4 * noise(y * 1100, x * 2, z * 2));
          return;
        }
        final u = x * sx, line = (z + bd) / 0.027;
        final row = line.floor(), part = line - row;
        // A drawing on one page, a column of text on the other.
        if (sx < 0 && z < 0.02 && z > -bd + 0.05 && x.abs() < bw / 2 - 0.045) {
          final dx = x, dz = z + 0.09;
          final ring = (math.sqrt(dx * dx + dz * dz) - 0.072).abs();
          if (ring < 0.0032 ||
              (dz - dx * 0.5).abs() < 0.0026 && dx.abs() < 0.1 ||
              dx.abs() < 0.0022 && dz.abs() < 0.095)
            o.scale(0.24);
          return;
        }
        final long = 0.35 + 0.65 * noise(row * 2.3, sx * 4, 1.5);
        if (row > 1 &&
            row < 17 &&
            part < 0.3 &&
            u > -bw / 2 + 0.035 &&
            u < -bw / 2 + 0.035 + (bw - 0.075) * long)
          o.scale(0.36);
      },
      -0.13 + sx * (bw / 2 - 0.004),
      0.040,
      0.13,
      bw / 2 - 0.006,
      0.019,
      bd,
      roll: -sx * 0.075,
    );
  }
  s.box(
    matte(0xA8431F, grain: 0.12),
    -0.10,
    0.064,
    0.30,
    0.011,
    0.0015,
    0.13,
    pitch: 0.06,
  );

  final mouth = [
    neck[0] + axis[0] * 0.31,
    neck[1] + axis[1] * 0.31,
    neck[2] + axis[2] * 0.31,
  ];
  final u = head.toWorld(0.15, 0, 0), v = head.toWorld(0, 0, 0.15);
  final lit = RectLight(mouth, u, v, axis, _lightOf(9));
  return Prop([
    Group(s.shapes, plinthX, plinthTop + 0.5, plinthZ, 1.1),
  ], day ? const [] : [lit]);
}

/// Heights in the hourglass, from its neck, for the share [left] of the sand
/// that is still above: where the hollow is, and the top of the hill. Without
/// a share it stands as on the plate.
({double hollow, double hill}) sandIn([double? left]) {
  if (left == null) return (hollow: 0.17, hill: -0.215);
  // How much sand lies in the glass is measured in thin rings.
  double above(double hollow) =>
      _sandVolume((q, y) => y >= 0 && y <= hollow + 0.32 * q);
  double below(double hill) => _sandVolume((q, y) => y <= hill - 0.62 * q);
  double find(
    double want,
    double low,
    double high,
    double Function(double) of,
  ) {
    for (var i = 0; i < 24; i++) {
      final mid = (low + high) / 2;
      of(mid) < want ? low = mid : high = mid;
    }
    return (low + high) / 2;
  }

  final all = above(0.17) + below(-0.215);
  return (
    hollow: find(all * left, -0.08, 0.42, above),
    hill: find(all * (1 - left), -0.44, -0.02, below),
  );
}

double _sandVolume(bool Function(double q, double y) filled) {
  const step = 0.004;
  var sum = 0.0;
  for (var y = -0.43 + step / 2; y < 0.43; y += step) {
    final edge = _glassAt(y) - 0.012;
    for (var q = step / 2; q < edge; q += step) {
      if (filled(q, y)) sum += q;
    }
  }
  return sum;
}

const double glassRadius = 0.265;

/// How wide the hourglass is at the height [y] from its neck.
double _glassAt(double y) {
  final v = (y.abs() / 0.44).clamp(0.0, 1.0);
  final swell = math.pow(math.sin(v * math.pi * 0.5), 0.8).toDouble();
  final close = v > 0.82
      ? math.sqrt(math.max(0, 1 - math.pow((v - 0.82) / 0.2, 2)))
      : 1.0;
  return 0.020 + (glassRadius - 0.05) * swell * (0.55 + 0.45 * close);
}

/// Focus: an hourglass. The sand that has fallen is a hill with a house on it,
/// and the hill lifts the house. [left] is what is still above.
Prop hourglass(bool day, {double? left}) {
  final (:hollow, :hill) = sandIn(left);
  // The house stands on the hill, or on the glass while there is none.
  final house = math.max(hill - 0.032, -0.404);
  final s = _Set(plinthX, plinthTop, plinthZ, -0.3, 1.16);
  // Turned mahogany with a polish, and brass.
  void wood(double x, double y, double z, int f, Surf o) {
    final a = math.atan2(x, z), q = math.sqrt(x * x + z * z);
    final n = f == 0
        ? fbm(math.cos(a) * 5, y * 42, math.sin(a) * 5)
        : fbm(x * 5 + 2, 3, z * 58 + 2 * fbm(x * 4, 1, z * 4));
    final ring = f == 0 ? 0.0 : 0.05 * math.sin(q * 210);
    final k = 0.52 + 0.92 * n + ring;
    o
      ..rgb(0.104 * k, 0.0245 * k, 0.0150 * k)
      ..shine(0.24 + 0.2 * n);
  }

  final brass = tarnish(0xC79F58);
  const h = 1.02, r = glassRadius;
  for (final y in const [0.0, h]) {
    s
      ..turned(
        wood,
        0,
        y + (y == 0 ? 0.022 : 0.022),
        0,
        0.022,
        r + 0.055,
        r + 0.055,
      )
      ..turned(
        brass,
        0,
        y == 0 ? 0.052 : h - 0.007,
        0,
        0.008,
        r + 0.02,
        r + 0.02,
      );
  }
  for (var i = 0; i < 3; i++) {
    final a = 0.55 + i * 2 * math.pi / 3;
    final x = math.sin(a) * (r + 0.022), z = math.cos(a) * (r + 0.022);
    s
      ..turned(wood, x, h / 2 + 0.02, z, h / 2 - 0.03, 0.0135, 0.0135)
      ..turned(brass, x, h / 2 + 0.02, z, 0.02, 0.021, 0.021);
  }
  const mid = h / 2 + 0.022;
  double shell(double x, double y, double z) {
    final q = math.sqrt(x * x + z * z) - _glassAt(y);
    final cap = y.abs() - 0.44;
    return math.max(q * 0.62, cap);
  }

  // Sand above, with a hollow where it runs out, and the hill below.
  void sand(double x, double y, double z, int f, Surf o) {
    // Grains of several colours; they have slid down in tongues, and dust has
    // settled where the sand leans on the glass.
    final n = noise(x * 420, y * 420, z * 420), m = fbm(x * 14, y * 40, z * 14);
    final coarse = noise(x * 170, y * 170, z * 170);
    final a = math.atan2(x, z), q = math.sqrt(x * x + z * z);
    final tongue = fbm(math.cos(a) * 5, q * 5, math.sin(a) * 5);
    final side = _smooth(0.045, 0.0, _glassAt(y) - 0.012 - q);
    final k =
        (0.50 + 0.26 * n + 0.20 * coarse + 0.24 * m + 0.22 * tongue) *
        (1 - 0.30 * side);
    final warm = 1 + 0.12 * (tongue - 0.5) + 0.1 * (coarse - 0.5);
    o
      ..rgb(0.84 * k * warm, 0.625 * k, 0.40 * k / warm)
      ..shine(0.95, spec: 0.02);
  }

  s
    ..field(sand, 0, mid, 0, 0.5, (x, y, z) {
      final q = math.sqrt(x * x + z * z);
      final inside = (q - (_glassAt(y) - 0.012)) * 0.62;
      final level = y - (hollow + 0.32 * q);
      return math.max(math.max(inside, level * 0.9), -y);
    })
    ..field(sand, 0, mid, 0, 0.5, (x, y, z) {
      final q = math.sqrt(x * x + z * z);
      final inside = (q - (_glassAt(y) - 0.012)) * 0.62;
      final ripple =
          0.0022 * math.sin(q * 70) + 0.010 * (fbm(x * 16, 2, z * 16) - 0.5);
      final slope = y - (hill - 0.62 * q + ripple);
      return math.max(math.max(inside, slope * 0.8), -0.43 - y);
    });
  // The thread, from the neck to the hill. It is there until all has run out.
  if (left == null || left > 0.004) {
    final foot = math.max(hill, -0.43);
    s
            .turned(
              sand,
              0,
              mid + (0.01 + foot - 0.015) / 2,
              0,
              (0.01 - foot + 0.015) / 2,
              0.0035,
              0.0035,
            )
            .castsShadow =
        false;
  }
  // The house on the hill, no bigger than a thumbnail.
  final glow = Lin(0xFFB860);
  s
    ..box(
      (x, y, z, f, o) {
        o.rgb(0.30, 0.25, 0.21);
        final wx = (x.abs() - 0.0), wy = y - 0.002;
        if (f == 4 && wx < 0.008 && wy.abs() < 0.010) {
          o.rgb(0.12, 0.09, 0.06);
          if (!day) o.glow(glow.r * 4.6, glow.g * 4.6, glow.b * 4.6);
        }
      },
      0.075,
      mid + house,
      0.082,
      0.026,
      0.024,
      0.022,
      yaw: 0.35,
    )
    ..turned(
      matte(0x7E3F25),
      0.075,
      mid + house + 0.039,
      0.082,
      0.017,
      0.043,
      0.003,
    );
  s.glass(0, mid, 0, 0.5, shell);
  // A pocket ribbon marks the page the hour was spent on.
  s.box(satin(0.017), 0.29, -0.09, 0.415, 0.017, 0.10, 0.0018, yaw: 0.3);
  s.box(satin(0.017), 0.27, 0.004, 0.34, 0.017, 0.0016, 0.08, yaw: 0.3);

  final w = s.at(0.075, mid + house + 0.002, 0.112);
  final lit = RectLight(
    w,
    s.way(0.012, 0, 0),
    const [0, 0.014, 0],
    s.rot.toWorld(0, 0, 1),
    _lightOf(22),
  );
  return Prop([
    Group(s.shapes, plinthX, plinthTop + 0.6, plinthZ, 1.1),
  ], day ? const [] : [lit]);
}

// ---------------------------------------------------------------------------
// Light
Look nightLook({
  required Hour hour,
  List<double> sun = const [1.75, 1.95, 2.15],
  List<double> sky = const [0.36, 0.5, 0.68],
  List<double> ambient = const [0.036, 0.031, 0.028],
  List<double> spot = const [6.6, 3.5, 1.95],
  double yaw = 0,
  double pitch = 0,
}) {
  final lamp = lampAt(yaw, pitch);
  return Look(
    sunDir: const [0.62, 1.0, -0.60],
    sun: sun,
    sunSoft: 0.05,
    sky: sky,
    ambient: ambient,
    spotFrom: lamp.from,
    spotAt: lamp.at,
    spot: spot,
    spotCos: 0.9775,
    spotEdge: 0.0078,
    hour: hour,
    pane: 16,
  );
}

/// Where the lamp of the night stands and where it points, when the room has
/// been turned under it by [yaw] and [pitch], in radians. The lamp stays where
/// it is in the world; seen from the room, it goes round the plinth.
({List<double> from, List<double> at}) lampAt(double yaw, double pitch) {
  const from = [-1.9, 1.35, 4.6], at = [-0.42, 1.42, 0.2];
  final dx = from[0] - at[0], dy = from[1] - at[1], dz = from[2] - at[2];
  final cy = math.cos(yaw), sy = math.sin(yaw);
  final cp = math.cos(pitch), sp = math.sin(pitch);
  final x = dx * cy + dz * sy, z = dz * cy - dx * sy;
  final y = dy * cp + z * sp, w = z * cp - dy * sp;
  // The pool of light slides over the wall a little, away from the lamp.
  final ax = at[0] - lampSlide * sy, ay = at[1] - lampSlide * sp;
  return (from: [at[0] + x, at[1] + y, at[2] + w], at: [ax, ay, at[2]]);
}

const double lampSlide = 0.35;

Look dayLook() => Look(
  sunDir: const [0.62, 1.0, -0.60],
  sun: const [6.6, 5.8, 4.5],
  sunSoft: 0.03,
  sky: const [5.2, 5.4, 5.2],
  ambient: const [0.78, 0.72, 0.63],
  // A tall window on the right, out of the picture.
  spotFrom: const [2.9, 2.9, 4.6],
  spotAt: const [-0.42, 1.0, 0],
  spot: const [9.5, 9.0, 8.0],
  spotSize: 1.0,
  spotCos: -2,
  spotEdge: 0.005,
  fall: 0.42,
  hour: hourOf('', true),
);

/// The object of a tab by itself.
Prop props(
  String name,
  bool day, {
  bool cut = false,
  bool plain = false,
  double? sand,
}) =>
    switch (name) {
      'home' => booksHouse(day),
      'subjects' => drawerStairs(day, cut: cut, plain: plain),
      'practice' => pencilLight(day, cut: cut, plain: plain),
      'mentor' => lampTeacher(day),
      'focus' => hourglass(day, left: sand),
      _ => throw ArgumentError(name),
    };

Scene buildScene(
  String name,
  bool day, {
  double? sand,
  double yaw = 0,
  double pitch = 0,
}) {
  final prop = props(name, day, sand: sand);
  final hour = hourOf(name, false);
  // Each page has its own hour: the same lamp, a different sky.
  final night = switch (name) {
    'subjects' => nightLook(
      hour: hour,
      yaw: yaw,
      pitch: pitch,
      ambient: const [0.030, 0.034, 0.028],
      sky: const [0.36, 0.54, 0.56],
      spot: const [6.1, 3.7, 1.95],
    ),
    'practice' => nightLook(
      hour: hour,
      yaw: yaw,
      pitch: pitch,
      ambient: const [0.026, 0.031, 0.044],
      sky: const [0.30, 0.46, 0.80],
      spot: const [5.7, 3.5, 2.3],
    ),
    'mentor' => nightLook(
      hour: hour,
      yaw: yaw,
      pitch: pitch,
      ambient: const [0.040, 0.033, 0.026],
      spot: const [4.6, 2.35, 1.25],
    ),
    'focus' => nightLook(
      hour: hour,
      yaw: yaw,
      pitch: pitch,
      ambient: const [0.042, 0.028, 0.030],
      sky: const [0.50, 0.44, 0.60],
      spot: const [6.6, 3.1, 2.0],
    ),
    _ => nightLook(hour: hour, yaw: yaw, pitch: pitch),
  };
  return Scene(day ? dayLook() : night, [
    ...room(),
    ...plinth(),
    ...prop.shapes,
  ], prop.rects);
}
