// The town outside the window, as solid things in five depths.
//
// Seen through the window from across the room it is a narrow view, so what is
// in it is told by how things move against each other when the viewer moves.
// Each depth is traced by itself, also where another one stands before it.
import 'dart:math' as math;

import 'tracer.dart';

/// One depth of the town, [away] metres behind the wall. The far ones lie in
/// the [haze].
class Depth {
  Depth(this.name, this.away, this.haze, void Function(Site) build) {
    build(Site._(this));
  }

  final String name;
  final double away, haze;
  final List<Shape> shapes = [];
  final List<TownLamp> lamps = [];

  /// How much larger things are here than on the wall that they cover.
  double get scale => (Camera.ez + away) / Camera.ez;
}

/// A warm light outside: where, and how strong.
typedef TownLamp = ({double x, double y, double z, double power});

/// The horizon as the window shows it. The room looks down on its plinth, the
/// window does not: the town has an eye of its own height.
const double horizon = 1.5;

/// A place to build on. Lengths are half widths of the window at this depth:
/// it is seen from -1 to 1, and from 0 on the sill to 2.6 at the top.
class Site {
  Site._(this.depth, [this.x = 0, this.y = 0, this.z = 0, this.turn = 0]);

  final Depth depth;
  final double x, y, z, turn;

  Site at(double dx, double dy, double dz, [double yaw = 0]) {
    final p = _out(dx, dy, dz);
    return Site._(depth, p[0], p[1], p[2], turn + yaw);
  }

  List<double> _out(double dx, double dy, double dz) {
    final c = math.cos(turn), s = math.sin(turn);
    return [x + dx * c + dz * s, y + dy, z - dx * s + dz * c];
  }

  double get unit => RoomSpec.r * depth.scale;

  List<double> _world(double dx, double dy, double dz) {
    final p = _out(dx, dy, dz), k = depth.scale;
    return [
      Camera.ex + (RoomSpec.wx + RoomSpec.r * p[0] - Camera.ex) * k,
      horizon + (RoomSpec.sill + RoomSpec.r * p[1] - horizon) * k,
      -depth.away + RoomSpec.r * p[2] * k,
    ];
  }

  /// Textures are asked in the units of the site.
  Tex _tex(Tex tex) =>
      (x, y, z, f, o) => tex(x / unit, y / unit, z / unit, f, o);

  void add(Shape shape, {double gloss = 0}) {
    shape.gloss = gloss;
    depth.shapes.add(shape);
  }

  void box(
    Tex tex,
    double dx,
    double dy,
    double dz,
    double hx,
    double hy,
    double hz, {
    double gloss = 0,
    double roll = 0,
  }) {
    final c = _world(dx, dy, dz);
    add(
      Box(
        _tex(tex),
        c[0],
        c[1],
        c[2],
        hx * unit,
        hy * unit,
        hz * unit,
        rot: Rot(yaw: turn, roll: roll),
      ),
      gloss: gloss,
    );
  }

  void cone(
    Tex tex,
    double dx,
    double dy,
    double dz,
    double half,
    double low,
    double high, {
    double gloss = 0,
  }) {
    final c = _world(dx, dy, dz);
    add(
      Frustum(
        _tex(tex),
        c[0],
        c[1],
        c[2],
        half * unit,
        low * unit,
        high * unit,
      ),
      gloss: gloss,
    );
  }

  /// A solid from half spaces, around a point.
  void solid(
    Tex tex,
    double dx,
    double dy,
    double dz,
    double radius,
    List<List<double>> planes, {
    double gloss = 0,
  }) {
    final c = _world(dx, dy, dz);
    add(
      Convex(_tex(tex), c[0], c[1], c[2], radius * unit, [
        for (final p in planes) [p[0], p[1], p[2], p[3] * unit * _length(p)],
      ], rot: Rot(yaw: turn)),
      gloss: gloss,
    );
  }

  static double _length(List<double> p) =>
      math.sqrt(p[0] * p[0] + p[1] * p[1] + p[2] * p[2]);

  void lamp(double dx, double dy, double dz, double power) {
    final c = _world(dx, dy, dz);
    depth.lamps.add((x: c[0], y: c[1], z: c[2], power: power * unit * unit));
  }
}

// ---------------------------------------------------------------------------
// What it is made of. Only the brightness counts, the hour gives the colour;
// `er` is warm light of its own.

void _grey(Surf o, double k) => o.rgb(k, k, k);

Tex _slates(double base, {double row = 0.032, double wide = 0.045}) =>
    (x, y, z, f, o) {
      // Along the slope, whichever way it falls.
      final v = y / row, r = v.floor();
      final u = (x + z) / wide + (r.isOdd ? 0.5 : 0) + 40;
      final c = u.floor();
      final tone = noise(c * 3.7, r * 5.3, 1.5);
      final worn = fbm(x * 5, y * 5, z * 5 + 3);
      var k = base * (0.62 + 0.5 * tone + 0.35 * (worn - 0.5));
      final up = v - r, side = u - c;
      if (up < 0.16) k *= 0.5;
      if (side < 0.07) k *= 0.68;
      _grey(o, k);
    };

Tex _bricks(double base, {double row = 0.017, double wide = 0.05}) =>
    (x, y, z, f, o) {
      final v = y / row, r = v.floor();
      final u = (x + z) / wide + (r.isOdd ? 0.5 : 0) + 60;
      final c = u.floor();
      final tone = noise(c * 2.9, r * 7.1, 4.5);
      // Rain has run down it for a hundred years.
      final streak = fbm(x * 16 + 2, y * 1.6, z * 16);
      final damp = fbm(x * 3, y * 3, z * 3 + 9);
      var k = base * (0.8 + 0.22 * tone) * (0.62 + 0.42 * streak + 0.3 * damp);
      if (v - r < 0.14 || u - c < 0.05) k *= 0.82;
      _grey(o, k);
    };

Tex _plain(double base, {double scale = 9, double grain = 0.3}) =>
    (x, y, z, f, o) => _grey(
      o,
      base * (1 - grain / 2 + grain * fbm(x * scale, y * scale, z * scale)),
    );

/// A window that somebody sits behind, [seed] tells how.
Tex _lit(double hx, double hy, double power, int seed) => (x, y, z, f, o) {
  _grey(o, 0.03);
  final u = x / hx, v = y / hy;
  if (u.abs() > 1 || v.abs() > 1) return;
  final cross = u.abs() < 0.09 || (v - 0.24).abs() < 0.05;
  if (cross) return;
  // A curtain, a lamp behind it.
  final drawn = noise(seed * 3.1, 0.5, 0.5);
  final folds = 0.84 + 0.16 * math.sin(u * 17 + seed);
  final curtain = u.abs() > 1 - 0.7 * drawn ? 0.52 * folds : 1.0;
  final dx = u - 0.5 * (drawn - 0.5), dy = v + 0.15;
  final glow = math.exp(-(dx * dx + dy * dy) * 1.1);
  final k = power * curtain * (0.4 + 0.9 * glow);
  o.glow(k, k, k);
};

/// A dark window: the sky is in it.
void _dark(double x, double y, double z, int f, Surf o) => _grey(o, 0.035);

// ---------------------------------------------------------------------------
// Houses

/// A roof with its ridge along x, or along z: half lengths, and how high.
void _roof(
  Site s,
  Tex tex,
  double y,
  double hx,
  double hz,
  double rise, {
  bool gableToUs = false,
  double gloss = 0.5,
}) {
  final across = gableToUs ? hx : hz;
  final slope = rise / across;
  s.solid(tex, 0, y, 0, math.sqrt(hx * hx + hz * hz + rise * rise) + 0.01, [
    if (gableToUs) ...[
      [slope, 1, 0, rise / math.sqrt(1 + slope * slope)],
      [-slope, 1, 0, rise / math.sqrt(1 + slope * slope)],
      [0, 0, 1, hz],
      [0, 0, -1, hz],
    ] else ...[
      [0, 1, slope, rise / math.sqrt(1 + slope * slope)],
      [0, 1, -slope, rise / math.sqrt(1 + slope * slope)],
      [1, 0, 0, hx],
      [-1, 0, 0, hx],
    ],
    [0, -1, 0, 0.0],
  ], gloss: gloss);
}

void _chimney(Site s, double x, double y, double z, double w, double h) {
  s
    ..box(_bricks(0.34, row: 0.014, wide: 0.036), x, y + h / 2, z, w, h / 2, w)
    ..box(_plain(0.4), x, y + h, z, w * 1.22, h * 0.05, w * 1.22);
  for (final side in const [-0.45, 0.45]) {
    s.cone(
      _plain(0.36),
      x + side * w,
      y + h * 1.16,
      z,
      h * 0.13,
      w * 0.36,
      w * 0.3,
    );
  }
}

/// A window in a wall that looks to us, with its frame and its sill.
void _window(
  Site s,
  double x,
  double y,
  double z,
  double hx,
  double hy,
  double power,
  int seed,
) {
  s
    ..box(_plain(0.5), x, y, z, hx * 1.28, hy * 1.16, 0.006)
    ..box(
      power > 0 ? _lit(hx, hy, power, seed) : _dark,
      x,
      y,
      z + 0.004,
      hx,
      hy,
      0.005,
      gloss: power > 0 ? 0 : 0.7,
    )
    ..box(
      _plain(0.55),
      x,
      y - hy * 1.24,
      z + 0.008,
      hx * 1.5,
      hy * 0.08,
      0.016,
    );
  if (power <= 0) {
    // Its bars, which the dark needs more than the light.
    s
      ..box(_plain(0.42), x, y, z + 0.01, hx * 0.07, hy, 0.003)
      ..box(_plain(0.42), x, y + hy * 0.24, z + 0.01, hx, hy * 0.05, 0.003);
  } else {
    s.lamp(x, y, z + hy * 1.6, 0.035 * power);
  }
}

/// A house: half width and depth, height of the wall and of the roof.
void house(
  Site s, {
  required double w,
  required double d,
  required double wall,
  required double rise,
  bool gable = false,
  double tone = 0.36,
  List<(double, double, double)> windows = const [],
  double pane = 0.034,
  List<(double, double, double)> chimneys = const [],
  double dormer = double.nan,
  double dormerLight = 0,
  int seed = 1,
}) {
  final brick = _bricks(tone), slate = _slates(tone * 0.72);
  s
    ..box(brick, 0, wall / 2, 0, w, wall / 2, d)
    ..box(_plain(tone * 1.3), 0, wall - 0.012, 0, w * 1.03, 0.012, d * 1.05);
  _roof(s, slate, wall, w * 1.07, d * 1.12, rise, gableToUs: gable);
  if (gable) {
    // The wall goes on under the roof, and boards run along its edge.
    _roof(
      s,
      brick,
      wall,
      w * 0.98,
      d * 1.0,
      rise * 0.93,
      gableToUs: true,
      gloss: 0,
    );
    final slope = math.atan2(rise, w * 1.07);
    final long = math.sqrt(rise * rise + w * w * 1.145) / 2;
    for (final side in const [-1.0, 1.0]) {
      s.box(
        _plain(tone * 1.5),
        side * w * 0.535,
        wall + rise * 0.485,
        d * 1.125,
        long,
        0.011,
        0.012,
        roll: -side * slope,
      );
    }
  } else {
    s.box(_plain(tone), 0, wall + rise, 0, w * 1.08, 0.009, 0.012);
  }
  for (final (i, (x, y, power)) in windows.indexed) {
    _window(s, x, y, d + 0.002, pane, pane * 1.62, power, seed * 7 + i);
  }
  for (final (x, z, h) in chimneys) {
    final foot = gable
        ? wall + rise * (1 - x.abs() / (w * 1.07))
        : wall + rise * (1 - z.abs() / (d * 1.12));
    _chimney(s, x, foot - 0.03, z, 0.03, h + 0.03);
  }
  if (!dormer.isNaN) {
    final out = s.at(dormer, wall + rise * 0.18, d * 0.62);
    out.box(brick, 0, rise * 0.24, 0, pane * 1.7, rise * 0.24, d * 0.4);
    _roof(
      out,
      slate,
      rise * 0.48,
      pane * 2.15,
      d * 0.44,
      rise * 0.34,
      gableToUs: true,
    );
    _window(
      out,
      0,
      rise * 0.25,
      d * 0.4 + 0.002,
      pane * 0.9,
      rise * 0.17,
      dormerLight,
      seed * 5,
    );
  }
}

// ---------------------------------------------------------------------------
// The five depths

/// The clock of the tower, in units of the [Site].
const double dialX = 0.43, dialY = 1.1816, dialR = 0.118;

/// The tower does not look straight at us.
const double _towerTurn = -0.12;

/// How far the dial stands before the middle of its depth.
const double _dialOut = 0.182;

void _hills(Site s) {
  // A ridge of roofs a mile away, and what stands out of it.
  final random = math.Random(41);
  for (var row = 0; row < 3; row++) {
    for (var x = -2.1; x < 2.1;) {
      final w = 0.05 + 0.08 * random.nextDouble();
      final h = 0.24 - row * 0.05 + 0.1 * random.nextDouble();
      final at = s.at(
        x + w,
        0,
        -0.6 + row * 0.5,
        0.3 * (random.nextDouble() - 0.5),
      );
      at.box(_plain(0.4), 0, h / 2 - 0.3, 0, w, h / 2 + 0.3, 0.08);
      _roof(
        at,
        _plain(0.3),
        h,
        w * 1.05,
        0.09,
        0.03 + 0.05 * random.nextDouble(),
        gableToUs: random.nextBool(),
        gloss: 0.3,
      );
      if (random.nextDouble() > 0.62) {
        final y = h * (0.45 + 0.4 * random.nextDouble());
        at.box(
          _lit(0.012, 0.014, 0.8, 3),
          0.4 * w,
          y,
          0.083,
          0.012,
          0.014,
          0.003,
        );
      }
      x += w * (1.7 + 0.7 * random.nextDouble());
    }
  }
  // A dome, two spires and the chimneys of a mill.
  final dome = s.at(-0.62, 0.3, -1);
  dome
    ..cone(_plain(0.42), 0, 0.06, 0, 0.12, 0.13, 0.13)
    ..cone(_plain(0.36), 0, 0.21, 0, 0.035, 0.132, 0.112)
    ..cone(_plain(0.36), 0, 0.272, 0, 0.03, 0.112, 0.074)
    ..cone(_plain(0.36), 0, 0.318, 0, 0.018, 0.074, 0.03)
    ..cone(_plain(0.4), 0, 0.36, 0, 0.026, 0.018, 0.018)
    ..cone(_plain(0.4), 0, 0.41, 0, 0.03, 0.016, 0.001);
  for (final (x, h) in const [(-0.16, 0.62), (0.98, 0.7)]) {
    s.at(x, 0, -0.8)
      ..box(_plain(0.4), 0, h * 0.34, 0, 0.035, h * 0.34, 0.035)
      ..cone(_plain(0.32), 0, h * 0.84, 0, h * 0.17, 0.045, 0.001);
  }
  for (final x in const [-1.24, 0.12, 1.5]) {
    s.cone(_plain(0.36), x, 0.34, -1.1, 0.34, 0.03, 0.02);
  }
}

void _quarter(Site s) {
  final random = math.Random(7);
  // Streets that climb: a back row and a front row, no two houses alike.
  for (var row = 0; row < 2; row++) {
    var x = -1.95 + row * 0.1, i = 0;
    while (x < 1.95) {
      final w = 0.1 + 0.07 * random.nextDouble();
      final wall = (row == 0 ? 0.3 : 0.16) + 0.11 * random.nextDouble();
      final gable = random.nextDouble() > 0.45;
      final lights = [
        for (var c = -1; c <= 1; c += 2)
          for (final f in const [0.38, 0.72])
            (
              c * w * 0.45,
              wall * f + 0.02,
              random.nextDouble() > 0.76 ? 0.95 : 0.0,
            ),
      ];
      house(
        s.at(x + w, 0, row * 0.55 - 0.5, 0.5 * (random.nextDouble() - 0.5)),
        w: w,
        d: 0.11,
        wall: wall,
        rise: 0.08 + 0.06 * random.nextDouble(),
        gable: gable,
        tone: 0.3 + 0.14 * random.nextDouble(),
        windows: lights,
        pane: 0.017,
        chimneys: [
          if (random.nextDouble() > 0.3)
            (w * 0.6 * (random.nextBool() ? 1 : -1), 0, 0.06),
        ],
        seed: ++i + row * 20,
      );
      x += w * (2.02 + 0.25 * random.nextDouble());
    }
  }
}

void _tower(Site s) {
  final t = s.at(dialX, 0, 0, _towerTurn);
  final stone = _bricks(0.42, row: 0.034, wide: 0.085);
  final trim = _plain(0.52), roof = _slates(0.25, row: 0.022, wide: 0.03);
  const w = 0.156;
  t.box(stone, 0, 0.6, 0, w, 0.82, w);
  // Its corners, and the bands between the floors.
  for (final x in const [-1.0, 1.0]) {
    for (final z in const [-1.0, 1.0]) {
      t.box(stone, x * w, 0.62, z * w, 0.021, 0.8, 0.021);
    }
  }
  for (final y in const [0.34, 0.64, 0.95]) {
    t.box(trim, 0, y, 0, w + 0.024, 0.011, w + 0.024);
  }
  // Narrow windows up the stairs, one of them lit.
  for (final (y, power) in const [(0.5, 0.0), (0.8, 0.9)]) {
    _window(t, 0, y, w + 0.002, 0.018, 0.05, power, 4);
  }
  // The dial, in a frame of stone. The app draws the hands.
  final face = t.at(0, dialY, 0);
  face
    ..box(trim, 0, 0, w, 0.147, 0.147, 0.012)
    ..box(_plain(0.16), 0, 0, w + 0.004, 0.136, 0.136, 0.012);
  final dial = face._world(0, 0, _dialOut - 0.004);
  final u = s.unit;
  s
    ..add(
      _Disc(
        (x, y, z, f, o) {
          final d = math.sqrt(x * x + y * y) / u / dialR;
          _grey(o, 0.2);
          final turn = math.atan2(x, y) / (math.pi / 6);
          final hour = (turn - turn.roundToDouble()).abs();
          final minute = turn * 5;
          final minutes = (minute - minute.roundToDouble()).abs();
          if (d > 0.965) return;
          if (d > 0.915 && d < 0.94) return;
          if (d > 0.7 && d < 0.88 && hour < 0.075) return;
          if (d > 0.88 && d < 0.915 && minutes < 0.13) return;
          // Milk glass, brighter where the lamps are, and not quite clean.
          final stain = fbm(x / u * 22, y / u * 22, 2.2);
          final k = (1.0 - 0.3 * d * d) * (0.86 + 0.24 * stain);
          o.glow(1.5 * k, 1.5 * k, 1.5 * k);
        },
        dial[0],
        dial[1],
        dial[2],
        dialR * u,
        turn: t.turn,
      ),
    )
    ..lamp(dialX - 0.03, dialY - 0.05, 0.5, 0.16);
  // The gallery, the bells behind four openings, and the helmet.
  t
    ..box(trim, 0, 1.425, 0, w + 0.045, 0.016, w + 0.045)
    ..box(trim, 0, 1.452, 0, w + 0.03, 0.012, w + 0.03)
    ..box(_plain(0.1), 0, 1.51, 0, w * 0.62, 0.06, w * 0.62);
  for (final x in const [-1.0, -0.34, 0.34, 1.0]) {
    for (final z in const [-1.0, 1.0]) {
      t
        ..box(trim, x * w * 0.8, 1.515, z * w * 0.8, 0.014, 0.055, 0.014)
        ..box(trim, z * w * 0.8, 1.515, x * w * 0.8, 0.014, 0.055, 0.014);
    }
  }
  t.box(trim, 0, 1.58, 0, w + 0.012, 0.014, w + 0.012);
  const half = w + 0.004, high = 0.4;
  const lean = high / half;
  t
    ..solid(roof, 0, 1.592, 0, 0.46, const [
      [lean, 1, 0, high / 2.6907],
      [-lean, 1, 0, high / 2.6907],
      [0, 1, lean, high / 2.6907],
      [0, 1, -lean, high / 2.6907],
      [0, -1, 0, 0.0],
    ], gloss: 0.5)
    ..cone(trim, 0, 2.03, 0, 0.055, 0.007, 0.002)
    ..cone(_plain(0.5), 0, 1.99, 0, 0.012, 0.014, 0.014)
    ..box(trim, 0.012, 2.062, 0, 0.03, 0.0035, 0.002);
}

void _street(Site s) {
  // Behind: a long roof that runs away to the right.
  house(
    s.at(0.98, -0.2, -0.75, -0.42),
    w: 0.62,
    d: 0.26,
    wall: 0.56,
    rise: 0.26,
    tone: 0.33,
    windows: const [
      (-0.42, 0.4, 0),
      (-0.22, 0.4, 0),
      (-0.02, 0.4, 0.95),
      (0.2, 0.4, 0),
    ],
    pane: 0.036,
    chimneys: const [(-0.5, 0.0, 0.15), (0.22, 0.05, 0.13)],
    seed: 11,
  );
  house(
    s.at(-1.08, -0.2, -0.5, 0.36),
    w: 0.5,
    d: 0.28,
    wall: 0.6,
    rise: 0.25,
    tone: 0.36,
    windows: const [
      (-0.3, 0.42, 0),
      (-0.08, 0.42, 0),
      (0.14, 0.42, 0),
      (0.35, 0.42, 0.9),
    ],
    pane: 0.038,
    chimneys: const [(0.38, -0.02, 0.16)],
    dormer: 0.12,
    seed: 12,
  );
  // Before them: two gables that look at us.
  house(
    s.at(-0.42, -0.2, 0.05, 0.2),
    w: 0.27,
    d: 0.34,
    wall: 0.42,
    rise: 0.33,
    gable: true,
    tone: 0.4,
    windows: const [(-0.12, 0.34, 0.95), (0.12, 0.34, 0), (0, 0.55, 0.85)],
    pane: 0.036,
    chimneys: const [(-0.13, -0.1, 0.17)],
    seed: 13,
  );
  house(
    s.at(0.3, -0.24, 0.2, -0.16),
    w: 0.34,
    d: 0.3,
    wall: 0.36,
    rise: 0.24,
    tone: 0.34,
    windows: const [(-0.22, 0.3, 0), (0, 0.3, 0.9), (0.22, 0.3, 0)],
    pane: 0.036,
    chimneys: const [(0.26, 0.04, 0.15)],
    dormer: -0.1,
    dormerLight: 0.8,
    seed: 14,
  );
  house(
    s.at(-1.62, -0.2, 0.3, 0.1),
    w: 0.32,
    d: 0.3,
    wall: 0.4,
    rise: 0.3,
    gable: true,
    tone: 0.38,
    windows: const [(0.1, 0.32, 0.9), (-0.1, 0.32, 0)],
    pane: 0.036,
    seed: 15,
  );
  house(
    s.at(1.58, -0.22, 0.2, -0.3),
    w: 0.36,
    d: 0.3,
    wall: 0.42,
    rise: 0.34,
    gable: true,
    tone: 0.38,
    windows: const [(-0.1, 0.32, 0), (0.1, 0.32, 0.9)],
    pane: 0.036,
    seed: 16,
  );
}

/// Across the lane, near enough to count the slates: a ridge with its
/// chimneys, and the wires that go past the window.
void _near(Site s) {
  final roof = _slates(0.17, row: 0.05, wide: 0.075);
  final left = s.at(-1.05, -0.36, 0, 0.3);
  _roof(left, roof, 0, 0.98, 0.52, 0.56, gloss: 0.6);
  for (var i = 0; i < 22; i++) {
    // Ridge tiles, one over the other.
    left.box(
      _plain(0.22),
      -0.95 + i * 0.09,
      0.562,
      0,
      0.047,
      0.013 + (i.isEven ? 0.003 : 0),
      0.026,
    );
  }
  _chimney(left, 0.62, 0.36, 0.02, 0.085, 0.4);
  // A lightning rod with an old vane.
  left
    ..cone(_plain(0.14), -0.18, 0.78, 0, 0.22, 0.007, 0.004)
    ..box(_plain(0.14), -0.18, 0.88, 0, 0.075, 0.0045, 0.004)
    ..solid(_plain(0.14), -0.1, 0.88, 0, 0.05, const [
      [1, 1.4, 0, 0.02],
      [1, -1.4, 0, 0.02],
      [-1, 0, 0, 0.02],
      [0, 0, 1, 0.003],
      [0, 0, -1, 0.003],
    ]);
  final right = s.at(1.34, -0.42, 0.1, -0.34);
  _roof(right, roof, 0, 0.72, 0.5, 0.5, gloss: 0.6);
  _chimney(right, -0.36, 0.34, 0, 0.07, 0.3);
  // Three wires that hang from pole to pole.
  for (final (from, to, sag) in const [
    (0.93, 1.08, 0.2),
    (0.87, 1.03, 0.21),
    (0.72, 0.98, 0.24),
  ]) {
    double wire(double x) {
      final t = (x + 2.4) / 4.8;
      return from + (to - from) * t - sag * 4 * t * (1 - t);
    }

    const steps = 40;
    for (var i = 0; i < steps; i++) {
      final x0 = -2.4 + 4.8 * i / steps, x1 = -2.4 + 4.8 * (i + 1) / steps;
      final y0 = wire(x0), y1 = wire(x1);
      s.box(
        _plain(0.05, grain: 0),
        (x0 + x1) / 2,
        (y0 + y1) / 2,
        0.5,
        math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0)) / 2,
        0.0036,
        0.0036,
        roll: math.atan2(y1 - y0, x1 - x0),
      );
    }
  }
}

/// Where the dial covers the wall when it is seen from the middle of the room,
/// and how wide it is there.
(double, double, double) dialOnWall() {
  late (double, double, double) place;
  Depth('', 19, 0, (site) {
    final c = site.at(dialX, 0, 0, _towerTurn)._world(0, dialY, _dialOut);
    final k = Camera.ez / (Camera.ez - c[2]);
    place = (
      Camera.ex + (c[0] - Camera.ex) * k,
      horizon + (c[1] - horizon) * k,
      dialR * site.unit * k,
    );
  });
  return place;
}

List<Depth> town() => [
  Depth('far', 120, 0.74, _hills),
  Depth('quarter', 40, 0.5, _quarter),
  Depth('tower', 19, 0.27, _tower),
  Depth('street', 9.5, 0.13, _street),
  Depth('near', 4.2, 0.03, _near),
];

/// A flat round face that looks to us, turned about its upright axis.
class _Disc extends Shape {
  _Disc(super.tex, this.cx, this.cy, this.cz, this.r, {required double turn})
    : _nx = math.sin(turn),
      _nz = math.cos(turn);

  final double cx, cy, cz, r;
  final double _nx, _nz;

  @override
  void hit(
    double ox,
    double oy,
    double oz,
    double dx,
    double dy,
    double dz,
    Hit h,
  ) {
    final toward = dx * _nx + dz * _nz;
    if (toward > -1e-9) return;
    final t = ((cx - ox) * _nx + (cz - oz) * _nz) / toward;
    if (t < 1e-5 || t >= h.t) return;
    final px = ox + dx * t - cx, py = oy + dy * t - cy, pz = oz + dz * t - cz;
    final along = px * _nz - pz * _nx;
    if (along * along + py * py > r * r) return;
    h
      ..t = t
      ..nx = _nx
      ..ny = 0
      ..nz = _nz
      ..lx = along
      ..ly = py
      ..lz = 0
      ..face = 0
      ..shape = this;
  }
}
