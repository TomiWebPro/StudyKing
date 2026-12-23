import 'dart:math' as math;

import 'tracer.dart';

double _mix(double a, double b, double t) => a + (b - a) * t;
double _clamp01(double x) => x < 0 ? 0 : (x > 1 ? 1 : x);
double _smooth(double a, double b, double x) {
  final t = _clamp01((x - a) / (b - a));
  return t * t * (3 - 2 * t);
}

/// Cloth, paper and plaster are never one flat value.
Tex matte(int hex, {double grain = 0.16, double scale = 60}) {
  final c = Lin(hex);
  return (x, y, z, f, o) {
    final n = fbm(x * scale, y * scale, z * scale);
    final k = 1 - grain + 2 * grain * n;
    o.rgb(c.r * k, c.g * k, c.b * k);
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

void _wallTex(double x, double y, double z, int face, Surf o) {
  final big = fbm(x * 0.9 + 3, y * 0.9, 1.7);
  final fine = fbm(x * 9, y * 9, 4.2);
  final trowel = noise(x * 3 + y * 1.4, y * 14, 8);
  final k = 0.72 + 0.34 * big + 0.12 * (fine - 0.5) + 0.05 * (trowel - 0.5);
  o.rgb(0.52 * k, 0.49 * k, 0.44 * k);
}

void _floorTex(double x, double y, double z, int face, Surf o) {
  const board = 0.34;
  final row = (z / board).floor();
  final edge = (z / board) - row;
  final shift = noise(row * 3.7, 0.5, 0.5) * 2.1;
  final along = (x + shift) / 1.9;
  final cut = along - along.floor();
  final tone = noise(row * 5.1, along.floor() * 3.3, 2.5);
  final grain = fbm(x * 2.2 + row * 7, z * 46, row * 1.3);
  var k = 0.55 + 0.34 * tone + 0.36 * (grain - 0.5);
  if (edge < 0.022 || cut < 0.004) k *= 0.25;
  o.rgb(0.30 * k, 0.225 * k, 0.165 * k);
}

List<Shape> room() {
  final frame = matte(0x2A2621, grain: 0.1);
  final wood = matte(0x37302A, grain: 0.12, scale: 24);
  final plaster = matte(0xBDB3A4, grain: 0.1, scale: 16);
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
      ),
  ];
  return [
    WindowWall(_wallTex),
    Floor(_floorTex),
    Box(wood, 0, 0.075, 0.012, 9, 0.075, 0.014),
    Box(wood, 0, 0.158, 0.008, 9, 0.008, 0.012),
    Group(window, w, (s + top) / 2, -0.05, 1.22),
  ];
}

const double plinthX = -0.34, plinthZ = 0.8, plinthTop = 0.86;

List<Shape> plinth() => [
  Box(
    (x, y, z, f, o) {
      final n = fbm(x * 7 + 2, y * 7, z * 7 + 5);
      final pit = noise(x * 70, y * 70, z * 70);
      final k = 0.82 + 0.22 * n - (pit > 0.83 ? 0.16 : 0);
      o.rgb(0.62 * k, 0.585 * k, 0.53 * k);
    },
    plinthX,
    plinthTop / 2,
    plinthZ,
    0.52,
    plinthTop / 2,
    0.40,
  ),
];

// ---------------------------------------------------------------------------
// The city outside

/// Clock face of the tower, in window coordinates.
const double clockX = 0.43, clockY = 0.455, clockR = 0.118;

typedef CityTones = ({
  int skyLow,
  int skyMid,
  int skyTop,
  int far,
  int near,
  int lamp,
  int face,
  double gain,
  bool stars,
});

void Function(double, double, Surf) city(CityTones t) {
  final low = Lin(t.skyLow), mid = Lin(t.skyMid), top = Lin(t.skyTop);
  final far = Lin(t.far),
      near = Lin(t.near),
      lamp = Lin(t.lamp),
      face = Lin(t.face);
  final g = t.gain;
  double gable(double x, double c, double w, double base, double rise) {
    final d = (x - c).abs();
    return d > w ? 0 : base + rise * (1 - d / w);
  }

  return (x, y, o) {
    void set(Lin c, [double k = 1]) =>
        o.rgb(c.r * g * k, c.g * g * k, c.b * g * k);
    final a = _smooth(0.05, 0.5, y), b = _smooth(0.42, 1, y);
    final cloud = fbm(x * 1.4 + 5, y * 5.5, 3.1);
    final k = 0.86 + 0.34 * cloud;
    o.rgb(
      _mix(_mix(low.r, mid.r, a), top.r, b) * g * k,
      _mix(_mix(low.g, mid.g, a), top.g, b) * g * k,
      _mix(_mix(low.b, mid.b, a), top.b, b) * g * k,
    );
    if (t.stars && y > 0.45) {
      final cx = (x * 26).floor(), cy = (y * 34).floor();
      final h = noise(cx * 7.13 + 0.5, cy * 3.77 + 0.5, 0.5);
      if (h > 0.86) {
        final px = x * 26 - cx - 0.5, py = y * 34 - cy - 0.5;
        final d = px * px + py * py * 0.9;
        if (d < 0.03) o.rgb(o.r + g * 0.7, o.g + g * 0.7, o.b + g * 0.64);
      }
    }

    // Far roofs, a step darker than the haze.
    final col = (x * 6.2 + 20).floor();
    final hFar = 0.15 + 0.10 * noise(col * 3.3, 0.5, 1.5);
    if (y < math.max(hFar, gable(x, -0.42, 0.13, 0.20, 0.09))) set(far);

    // The tower.
    final dx = (x - clockX).abs();
    final yy = y;
    final inTower =
        (dx < 0.165 && yy < 0.545) ||
        (dx < 0.195 && yy > 0.545 && yy < 0.562) ||
        (dx < 0.13 && yy >= 0.562 && yy < 0.605) ||
        (dx < 0.15 && yy >= 0.605 && yy < 0.615) ||
        (yy >= 0.615 && dx < 0.135 * (1 - (yy - 0.615) / 0.15)) ||
        (yy >= 0.74 && yy < 0.80 && dx < 0.007);
    if (inTower) {
      set(near, 1.15);
      if (yy >= 0.568 && yy < 0.6 && dx < 0.09 && (dx % 0.06) > 0.018)
        set(far, 1.2);
      // Window units differ in x and y, so the face is measured in metres.
      final mx = (x - clockX) * RoomSpec.r;
      final my = (y - clockY) * (RoomSpec.spring + RoomSpec.r - RoomSpec.sill);
      final d = math.sqrt(mx * mx + my * my) / RoomSpec.r;
      if (d < clockR + 0.016) set(near, 0.6);
      if (d < clockR) {
        set(face);
        final turn = (math.atan2(mx, my) / (math.pi / 6));
        final tick = (turn - turn.roundToDouble()).abs();
        if (d > clockR * 0.8 && d < clockR * 0.94 && tick < 0.13)
          set(near, 0.7);
      }
    }

    // Near roofs.
    var h = 0.0;
    if (x < -0.7) h = 0.155;
    if (x >= -0.7 && x < -0.18)
      h = math.max(h, gable(x, -0.44, 0.27, 0.10, 0.10));
    if (x > -0.62 && x < -0.55) h = 0.225;
    if (x >= -0.18 && x < 0.14) h = 0.125;
    if (x > 0.0 && x < 0.05) h = 0.175;
    if (x >= 0.14 && x < 0.7) h = math.max(h, gable(x, 0.4, 0.3, 0.075, 0.085));
    if (x >= 0.7) h = 0.17;
    if (x > 0.8 && x < 0.86) h = 0.215;
    if (y < h) {
      set(near);
      final wx = (x * 15 + 40), wy = y * 40;
      final ix = wx.floor(), iy = wy.floor();
      if (wx - ix > 0.32 &&
          wx - ix < 0.68 &&
          wy - iy > 0.25 &&
          wy - iy < 0.8 &&
          iy > 0) {
        if (noise(ix * 4.7, iy * 9.1, 6.5) > 0.80) set(lamp);
      }
    }
  };
}

// ---------------------------------------------------------------------------
// Objects

class Prop {
  Prop(this.shapes, [this.rects = const []]);
  final List<Shape> shapes;
  final List<RectLight> rects;
}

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
    final weave =
        noise(lx * 420, ly * 420, 1.5) * 0.2 + fbm(lx * 9, ly * 30, 7) * 0.4;
    final k = 0.68 + weave;
    o.rgb(c.r * k, c.g * k, c.b * k);
    if (f != 4) return;
    for (final b in bands) {
      final e = (lx - b).abs();
      if (e < 0.0032 || (e > 0.0085 && e < 0.0105)) {
        o.rgb(gold.r * 0.7, gold.g * 0.7, gold.b * 0.7);
      }
    }
    for (final l in labels) {
      final ex = (lx - l.x).abs() / l.w, ey = ly.abs() / l.h;
      if (ex > 1.16 || ey > 1.14) continue;
      if (ex > 1 || ey > 1) {
        o.rgb(gold.r * 0.55, gold.g * 0.55, gold.b * 0.55);
        continue;
      }
      // A printed label, or a sash window: the same two crossing rules.
      final cross =
          (lx - l.x).abs() < 0.0032 || (ly - l.h * 0.12).abs() < 0.0028;
      if (cross) {
        o.rgb(dark.r, dark.g, dark.b);
      } else if (l.lit) {
        o.rgb(0.05, 0.04, 0.03);
        final fall = 0.75 + 0.45 * (1 - ey);
        o.glow(
          glow.r * lamp * fall,
          glow.g * lamp * fall,
          glow.b * lamp * fall,
        );
      } else {
        o.rgb(card.r * 0.34, card.g * 0.34, card.b * 0.36);
      }
    }
  }

  void pages(double lx, double ly, double lz, int f, Surf o) {
    final n = noise(ly * 900 + lx * 3, lz * 4, lx * 4);
    final k = 0.72 + 0.34 * n;
    o.rgb(0.80 * k, 0.72 * k, 0.58 * k);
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
  final cloth = matte(0x7E3F25, grain: 0.18, scale: 140);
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
    final k = 0.7 + 0.36 * n;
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
      glowing(0xFFAE58, 1.5 * lamp),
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
  final stub = yaw.toWorld(0.235 * k, 0, -0.06);
  final cx = x + stub[0], cz = z + stub[2], top = ridge - 0.02;
  shapes
    ..add(
      Frustum(
        matte(0xB55829, grain: 0.12, scale: 90),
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
  final ribbon = matte(0xA8431F, grain: 0.12, scale: 200);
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
  final volume = matte(0x5B6A66, grain: 0.18, scale: 150),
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
/// two leaves of a roof.
Prop drawerStairs(bool day, {bool cut = false}) {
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
    final n =
        fbm(x * 5, y * 46, z * 5 + 2) * 0.5 +
        noise(x * 2, y * 160, z * 2) * 0.2;
    final k = 0.66 + n;
    o.rgb(wood.r * k, wood.g * k, wood.b * k);
  }

  // The case: sides, back, top, and shelves between the drawers.
  const rows = 4, h = row * rows + 0.03;
  for (final sx in const [-1.0, 1.0]) {
    s.box(grain, sx * (w / 2 - 0.012), h / 2, 0, 0.012, h / 2, d / 2);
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
      grain(x + i * 3.3, y + i, z, f, o);
      if (f != 4) return;
      if (x.abs() > fw - 0.012 || y.abs() > fh - 0.012) {
        o.scale(0.62);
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
          if (!bars) o.glow(glow.r * k, glow.g * k, glow.b * k);
          return;
        }
        if (rim) {
          o.rgb(brass.r * 0.6, brass.g * 0.6, brass.b * 0.6);
          return;
        }
      }
      for (final c in const [-0.24, 0.24]) {
        final ex = (x - c).abs(), ey = (y - 0.018).abs();
        if (ex < 0.068 && ey < 0.03) {
          if (ex > 0.058 || ey > 0.021) {
            o.rgb(brass.r * 0.75, brass.g * 0.75, brass.b * 0.75);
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

    s.box(face, 0, cy, front, fw, fh, 0.011);
    if (i < rows - 1) {
      for (final c in const [-0.24, 0.24]) {
        s.turned(
          (x, y, z, f, o) => o.rgb(brass.r * 0.8, brass.g * 0.8, brass.b * 0.8),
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
  ], day ? const [] : [lit]);
}

/// Practice: a pencil set upright is a lighthouse; its shavings are the sea.
///
/// With [cut] the tower is a stack of its bands, which the frames between two
/// plates move one by one.
Prop pencilLight(bool day, {bool cut = false}) {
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
    final k = 0.80 + 0.22 * fbm(x * 8, y * 40, z * 8);
    o.rgb(c.r * k, c.g * k, c.b * k);
    final near = (v * 4.999 - band);
    if (near < 0.03) o.rgb(gold.r * 0.5, gold.g * 0.5, gold.b * 0.5);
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
  // An eraser for a rock.
  s.box(
    (x, y, z, f, o) {
      final k = 0.75 + 0.35 * fbm(x * 12, y * 12, z * 12);
      final sleeve = x > 0.02;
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
  final dark = matte(0x231F1B, grain: 0.1);
  s
    ..turned(dark, 0, top + 0.010, 0, 0.011, r + 0.022, r + 0.026)
    ..turned(
      (x, y, z, f, o) {
        final a = math.atan2(x, z) / (math.pi / 6);
        final post = (a - a.roundToDouble()).abs() < 0.07;
        o.rgb(0.10, 0.08, 0.06);
        if (!post && !day) o.glow(glow.r * 2.7, glow.g * 2.7, glow.b * 2.7);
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
    o.rgb(0.66 * k, 0.49 * k, 0.31 * k);
  }

  s
    ..turned(wood, 0, top + 0.250, 0, 0.122, 0.114, 0.036)
    ..turned(
      matte(0x24262B, grain: 0.14, scale: 120),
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
  ], day ? const [] : [side(-0.6, -0.8), side(0.6, 0.8)]);
}

/// Mentor: a desk lamp bent over an open book, like somebody explaining it.
Prop lampTeacher(bool day) {
  final s = _Set(plinthX, plinthTop, plinthZ, -0.12, 1.2);
  final green = matte(0x56786A, grain: 0.12, scale: 70),
      brass = matte(0xA98548, grain: 0.14, scale: 90);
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
        final q = math.sqrt(x * x + z * z) / 0.2;
        if (!day) o.glow(3.4 - 1.5 * q, 2.3 - 1.1 * q, 1.15 - 0.6 * q);
        return;
      }
      green(x, y, z, f, o);
      if (y < -0.082) o.rgb(0.34, 0.26, 0.13);
    },
    0.155,
    0.09,
    0.20,
    0.055,
  );

  // The book: covers, two blocks of pages that rise to the gutter.
  final cover = matte(0x6E3220, grain: 0.18, scale: 150);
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
        final paper = 0.80 + 0.1 * fbm(x * 9, y * 9, z * 9);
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

const double _glassRadius = 0.265;

/// How wide the hourglass is at the height [y] from its neck.
double _glassAt(double y) {
  final v = (y.abs() / 0.44).clamp(0.0, 1.0);
  final swell = math.pow(math.sin(v * math.pi * 0.5), 0.8).toDouble();
  final close = v > 0.82
      ? math.sqrt(math.max(0, 1 - math.pow((v - 0.82) / 0.2, 2)))
      : 1.0;
  return 0.020 + (_glassRadius - 0.05) * swell * (0.55 + 0.45 * close);
}

/// Focus: an hourglass. The sand that has fallen is a hill with a house on it,
/// and the hill lifts the house. [left] is what is still above.
Prop hourglass(bool day, {double? left}) {
  final (:hollow, :hill) = sandIn(left);
  // The house stands on the hill, or on the glass while there is none.
  final house = math.max(hill - 0.032, -0.404);
  final s = _Set(plinthX, plinthTop, plinthZ, -0.3, 1.16);
  final wood = matte(0x5A2A20, grain: 0.22, scale: 26),
      brass = matte(0xB08C4C, grain: 0.14, scale: 90);
  const h = 1.02, r = _glassRadius;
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
    final n = noise(x * 420, y * 420, z * 420), m = fbm(x * 14, y * 40, z * 14);
    final k = 0.66 + 0.3 * n + 0.2 * m;
    o.rgb(0.95 * k, 0.74 * k, 0.50 * k);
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
      final ripple = 0.004 * math.sin(q * 70);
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
  s.box(
    matte(0xA8431F, grain: 0.12),
    0.29,
    -0.09,
    0.415,
    0.017,
    0.10,
    0.0018,
    yaw: 0.3,
  );
  s.box(
    matte(0xA8431F, grain: 0.12),
    0.27,
    0.004,
    0.34,
    0.017,
    0.0016,
    0.08,
    yaw: 0.3,
  );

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
  CityTones? tones,
  List<double> sun = const [2.3, 2.75, 3.3],
  List<double> sky = const [0.36, 0.5, 0.68],
  List<double> ambient = const [0.036, 0.031, 0.028],
  List<double> spot = const [6.6, 3.5, 1.95],
}) => Look(
  sunDir: const [0.62, 1.0, -0.60],
  sun: sun,
  sunSoft: 0.05,
  sky: sky,
  ambient: ambient,
  spotFrom: const [-1.9, 1.35, 4.6],
  spotAt: const [-0.42, 1.42, 0.2],
  spot: spot,
  spotCos: 0.9775,
  spotEdge: 0.0078,
  city: city(
    tones ??
        (
          skyLow: 0x7F9DB0,
          skyMid: 0x48688A,
          skyTop: 0x22364F,
          far: 0x2C4258,
          near: 0x10161D,
          lamp: 0xFFC36B,
          face: 0xF3E3BE,
          gain: 1.0,
          stars: true,
        ),
  ),
);

Look dayLook() => Look(
  sunDir: const [0.62, 1.0, -0.60],
  sun: const [5.4, 4.9, 4.0],
  sunSoft: 0.03,
  sky: const [3.4, 3.7, 3.8],
  ambient: const [1.55, 1.46, 1.32],
  spotFrom: const [-1.9, 1.35, 4.6],
  spotAt: const [-0.42, 1.42, 0.2],
  spot: const [0, 0, 0],
  spotCos: 0.9785,
  spotEdge: 0.005,
  city: city((
    skyLow: 0xF1E7D3,
    skyMid: 0xD9DED8,
    skyTop: 0xA9BEC4,
    far: 0xB9BFB9,
    near: 0x6F7672,
    lamp: 0x5A605E,
    face: 0xF6EEDC,
    gain: 1.55,
    stars: false,
  )),
);

/// The object of a tab by itself.
Prop props(String name, bool day, {bool cut = false, double? sand}) =>
    switch (name) {
      'home' => booksHouse(day),
      'subjects' => drawerStairs(day, cut: cut),
      'practice' => pencilLight(day, cut: cut),
      'mentor' => lampTeacher(day),
      'focus' => hourglass(day, left: sand),
      _ => throw ArgumentError(name),
    };

Scene buildScene(String name, bool day, {double? sand}) {
  final prop = props(name, day, sand: sand);
  // Each page has its own hour: the same lamp, a different sky.
  final night = switch (name) {
    'subjects' => nightLook(
      ambient: const [0.030, 0.034, 0.028],
      sky: const [0.36, 0.54, 0.56],
      spot: const [6.1, 3.7, 1.95],
      tones: (
        skyLow: 0x9DB4A2,
        skyMid: 0x55796F,
        skyTop: 0x22403C,
        far: 0x2F4C49,
        near: 0x101A18,
        lamp: 0xFFC36B,
        face: 0xF3E3BE,
        gain: 1.0,
        stars: true,
      ),
    ),
    'practice' => nightLook(
      ambient: const [0.026, 0.031, 0.044],
      sky: const [0.30, 0.46, 0.80],
      spot: const [5.7, 3.5, 2.3],
      tones: (
        skyLow: 0x6787B4,
        skyMid: 0x2F4C80,
        skyTop: 0x121F40,
        far: 0x1F3158,
        near: 0x0A0F1C,
        lamp: 0xFFC36B,
        face: 0xF3E3BE,
        gain: 1.0,
        stars: true,
      ),
    ),
    'mentor' => nightLook(
      ambient: const [0.040, 0.033, 0.026],
      spot: const [4.6, 2.35, 1.25],
      tones: (
        skyLow: 0xB59A83,
        skyMid: 0x66687A,
        skyTop: 0x2A3348,
        far: 0x3A4152,
        near: 0x13151C,
        lamp: 0xFFC36B,
        face: 0xF3E3BE,
        gain: 1.0,
        stars: true,
      ),
    ),
    'focus' => nightLook(
      ambient: const [0.042, 0.028, 0.030],
      sky: const [0.50, 0.44, 0.60],
      spot: const [6.6, 3.1, 2.0],
      tones: (
        skyLow: 0xC58E7C,
        skyMid: 0x7A566C,
        skyTop: 0x2F2744,
        far: 0x4A3852,
        near: 0x17111B,
        lamp: 0xFFC36B,
        face: 0xF3E3BE,
        gain: 1.0,
        stars: true,
      ),
    ),
    _ => nightLook(),
  };
  return Scene(day ? dayLook() : night, [
    ...room(),
    ...plinth(),
    ...prop.shapes,
  ], prop.rects);
}
