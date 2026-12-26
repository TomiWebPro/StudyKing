// The city of 2077 as the window of the room shows it, in four depths.
//
// Lengths are metres. The eye is high over a boulevard that runs away from it
// a little to the right; x goes right, y up from the street, z towards the
// viewer. What is seen through the window is a narrow part of it, as through a
// long lens, so the towers stand close behind each other.
import 'dart:math' as math;

import 'solid.dart';

/// How high the eye is over the street.
const double eyeHigh = 70;

/// How the boulevard runs: so much to the right for every metre away.
final double _way = math.atan(0.2);

/// Light that falls on what is near it: a sign, or the lamps of a road.
class Glow77 {
  const Glow77(
    this.x,
    this.y,
    this.z,
    this.power, {
    this.kind = 0,
    this.wide = 1,
  });
  final double x, y, z, power;

  /// 0 for warm light, 1 for cool light.
  final int kind;

  /// Nearer than this it gets no stronger.
  final double wide;
}

class District {
  District(this.name, this.away, this.soft, void Function(District) build) {
    build(this);
    _mark();
  }

  final String name;

  /// So far away it is for an eye that moves: a toy city, or nothing would
  /// move against anything else.
  final double away;

  /// How much it is out of focus, in pixels of the plate.
  final double soft;
  final List<Solid> solids = [];
  final List<Glow77> glows = [];
  int _done = 0, _turn = 0;

  void _mark() {
    for (; _done < solids.length; _done++) {
      solids[_done].turn = _turn;
    }
  }

  /// What comes from here on is built in this [turn] of four: towers do not
  /// all grow at once.
  void at4(int turn) {
    _mark();
    _turn = turn;
  }

  /// The point [along] the boulevard from the eye and [beside] it.
  (double, double) at(double along, double beside) => (
    along * math.sin(_way) + beside * math.cos(_way),
    -along * math.cos(_way) + beside * math.sin(_way),
  );

  /// A block that lies along the boulevard.
  Solid block(
    double along,
    double beside,
    double halfWide,
    double halfDeep,
    double low,
    double high,
    Paint77 paint, {
    double turn = 0,
    double cut = 0,
    double top = 1,
  }) {
    final (x, z) = at(along, beside);
    final solid = Solid.block(
      x,
      z,
      halfWide,
      halfDeep,
      low,
      high,
      paint,
      yaw: -_way + turn,
      cut: cut,
      top: top,
    );
    solids.add(solid);
    return solid;
  }

  void glow(
    double along,
    double beside,
    double y,
    double power, {
    int kind = 0,
    double wide = 1,
  }) {
    final (x, z) = at(along, beside);
    glows.add(Glow77(x, y, z, power, kind: kind, wide: wide));
  }
}

double _smooth(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double noise77(double x, double y, int seed) => _noise(x, y, seed);

double _noise(double x, double y, int seed) {
  final ix = x.floor(), iy = y.floor();
  final fx = x - ix, fy = y - iy;
  final u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy);
  final a = hash77(ix, iy, seed), b = hash77(ix + 1, iy, seed);
  final c = hash77(ix, iy + 1, seed), d = hash77(ix + 1, iy + 1, seed);
  return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v;
}

/// Cast concrete and steel that has stood in the rain: darker where water runs.
double _worn(double u, double v, int seed) =>
    0.72 +
    0.34 * _noise(u * 0.35, v * 0.035, seed) +
    0.16 * _noise(u * 1.6, v * 0.3, seed + 5) -
    0.08 * _noise(u * 7, v * 7, seed + 9);

Paint77 plain(double tone, int seed, {double panel = 0}) =>
    (u, v, w, up, skin) {
      var k = tone * _worn(u, v, seed);
      if (up) k = tone * (0.8 + 0.4 * _noise(u * 0.4, w * 0.4, seed));
      if (panel > 0 && !up) {
        final a = u / panel, b = v / panel;
        final line = math.min(
          (a - a.floor()).clamp(0, 1),
          (b - b.floor()).clamp(0, 1),
        );
        k *= 0.88 + 0.24 * hash77(a.floor(), b.floor(), seed);
        if (line * panel < 0.09) k *= 0.45;
      }
      skin
        ..tone = k
        ..gloss = up ? 0.05 : 0.02;
    };

/// A lamp, or a line of lamps.
Paint77 shining(double power, {int kind = 0}) => (u, v, w, up, skin) {
  skin.tone = 0.2;
  if (kind == 0) skin.warm = power;
  if (kind == 1) skin.cool = power;
};

/// The front of a building: floors of [floor] metres with windows [bay] wide.
/// Of these a share of [lit] has somebody behind it.
Paint77 facade(
  int seed, {
  double tone = 0.32,
  double floor = 3.7,
  double bay = 3.2,
  double lit = 0.2,
  double cool = 0.4,
  double sill = 0.34,
  double pier = 0.14,
  double blank = 0,
  bool machines = true,
  double Function(double y)? late,
}) => (u, v, w, up, skin) {
  if (up) {
    skin
      ..tone = tone * (0.7 + 0.5 * _noise(u * 0.4, w * 0.4, seed))
      ..gloss = 0.05;
    return;
  }
  final f = v / floor, b = u / bay;
  final row = f.floor(), col = b.floor();
  final y = f - row, x = b - col;
  final wall = tone * _worn(u, v, seed);
  // Floors without windows, for machines, and strips without any.
  final closed =
      machines && hash77(row ~/ 9, 3, seed) > 0.93 ||
      blank > 0 && _noise(col / 5, 7, seed) < blank;
  if (closed || y < sill || y > 0.93 || x < pier || x > 1 - pier) {
    skin.tone = wall;
    // The joint between two floors, and a shadow under each sill.
    if (y < 0.05 || y > sill - 0.05 && y < sill) skin.tone = wall * 0.6;
    if (closed) {
      final slot = v * 1.4;
      if (slot - slot.floor() < 0.45) skin.tone = wall * 0.4;
    }
    return;
  }
  skin
    ..tone = 0.035
    ..gloss = 0.55
    ..rough = 0.05;
  // A frame in the middle.
  if ((x - 0.5).abs() < 0.025) {
    skin
      ..tone = wall * 0.6
      ..gloss = 0;
    return;
  }
  // Whole floors work late, and so do parts of them.
  final office = _noise(col / 7.0, row / 1.6, seed + 21);
  final one = hash77(col, row, seed + 2);
  final share =
      lit * (0.25 + 2.1 * _smooth(0.42, 0.78, office)) * (late?.call(v) ?? 1);
  if (one > share) return;
  final how = hash77(col, row, seed + 3);
  // Lamps hang under the ceiling; blinds are half down.
  final high = (y - sill) / (0.93 - sill);
  final blind = hash77(col, row, seed + 4);
  var power = (0.34 + 0.9 * how * how) * (0.45 + 0.75 * high * high);
  if (blind > 0.55 && high > 1.3 - blind * 0.9) power *= 0.42;
  final inside = _noise(u * 2.6, v * 1.7, seed + 6);
  power *= 0.6 + 0.6 * inside;
  skin.gloss = 0.2;
  if (hash77(col ~/ 4, row, seed + 5) < cool) {
    skin.cool = power * 0.8;
  } else {
    skin.warm = power;
  }
};

/// A window of its own, 2.6 metres wide, with somebody home: a cross of wood,
/// and a blind over the upper part.
Paint77 _home(double middle, double low, double high, double power) =>
    (u, v, w, up, skin) {
      final x = (u - middle).abs(), y = (v - low) / (high - low);
      skin
        ..tone = 0.06
        ..gloss = 0.1;
      if (up || x > 1.16 || x < 0.05 || y < 0.05 || y > 0.95) return;
      if ((y - 0.6).abs() < 0.02) return;
      var k = power * (0.5 + 0.7 * y) * (0.6 + 0.7 * _noise(u * 2.6, v * 1.7, 5));
      if (y > 0.6 && v * 5 - (v * 5).floor() < 0.55) k *= 0.45;
      skin.warm = k;
    };

/// Signs without words: an open book, an arrow, a star, three bars.
double _sign(int kind, double x, double y) {
  double line(double ax, double ay, double bx, double by, double r) {
    final px = x - ax, py = y - ay, qx = bx - ax, qy = by - ay;
    final h = ((px * qx + py * qy) / (qx * qx + qy * qy)).clamp(0.0, 1.0);
    final dx = px - qx * h, dy = py - qy * h;
    return math.sqrt(dx * dx + dy * dy) < r ? 1 : 0;
  }

  switch (kind) {
    case 0:
      return math.max(
        math.max(line(0, -0.5, 0, 0.42, 0.055), line(0, 0.42, -0.7, 0.62, 0.06)),
        math.max(
          math.max(
            line(0, 0.42, 0.7, 0.62, 0.06),
            line(-0.7, 0.62, -0.7, -0.3, 0.06),
          ),
          math.max(
            line(0.7, 0.62, 0.7, -0.3, 0.06),
            math.max(
              line(0, -0.5, -0.7, -0.3, 0.06),
              line(0, -0.5, 0.7, -0.3, 0.06),
            ),
          ),
        ),
      );
    case 1:
      return math.max(
        line(0, -0.6, 0, 0.6, 0.09),
        math.max(line(0, 0.62, -0.5, 0.1, 0.09), line(0, 0.62, 0.5, 0.1, 0.09)),
      );
    case 2:
      final a = x.abs(), b = y.abs();
      return math.sqrt(a) + math.sqrt(b) < 0.82 ? 1 : 0;
    default:
      return x.abs() < 0.6 && (y.abs() < 0.1 || (y.abs() - 0.42).abs() < 0.1)
          ? 1
          : 0;
  }
}

/// A sign of so many fields, one over the other.
Paint77 board(
  int seed,
  double wide,
  double low,
  double high, {
  int kind = 1,
  double power = 1.3,
  double middle = 0,
}) {
  final fields = math.max(1, ((high - low) / wide).round());
  return (u, v, w, up, skin) {
    skin.tone = 0.08;
    if (up) return;
    final x = (u - middle) / wide * 2;
    final f = (v - low) / (high - low) * fields;
    final row = f.floor(), y = (f - row) * 2 - 1;
    if (x.abs() > 1.02) return;
    final rim = x.abs() > 0.93 || (v - low) < 0.3 || (high - v) < 0.3;
    final mark = _sign((hash77(row, 1, seed) * 4).floor(), x * 1.15, y * 1.1);
    // The ground of it glows a little, in lines.
    final lines = (v * 2.2 - (v * 2.2).floor()) < 0.6 ? 0.09 : 0.05;
    final light = power * (rim ? 0.8 : math.max(mark, lines));
    if (kind == 0) skin.warm = light;
    if (kind == 1) skin.cool = light;
  };
}

/// What stands on a roof: housings, tanks, and masts with a lamp.
void _roof(
  District d,
  double along,
  double beside,
  double halfWide,
  double halfDeep,
  double high,
  int seed,
) {
  final steel = plain(0.22, seed);
  // A wall around it.
  for (final (a, b, w, l) in [
    (0.0, -halfWide + 0.4, 0.4, halfDeep),
    (0.0, halfWide - 0.4, 0.4, halfDeep),
    (-halfDeep + 0.4, 0.0, halfWide, 0.4),
    (halfDeep - 0.4, 0.0, halfWide, 0.4),
  ]) {
    d.block(along + a, beside + b, w, l, high, high + 1.5, steel);
  }
  for (var i = 0; i < 6; i++) {
    final a = (hash77(i, 1, seed) - 0.5) * 1.4 * halfDeep;
    final b = (hash77(i, 2, seed) - 0.5) * 1.4 * halfWide;
    final w = 1.2 + 2.6 * hash77(i, 3, seed), t = 1.4 + 4 * hash77(i, 4, seed);
    d.block(along + a, beside + b, w, w * 0.8, high, high + t, steel);
  }
  // One of them would stand before the board with the time.
  final masts = seed == 45 + 11 ? 0 : 1 + (hash77(7, 7, seed) * 3).floor();
  for (var i = 0; i < masts; i++) {
    final a = (hash77(i, 5, seed) - 0.5) * halfDeep;
    final b = (hash77(i, 6, seed) - 0.5) * halfWide;
    final t = 9 + 20 * hash77(i, 8, seed);
    d
      ..block(along + a, beside + b, 0.22, 0.22, high, high + t, steel)
      ..block(along + a, beside + b, 1.1, 0.12, high + t * 0.6,
          high + t * 0.6 + 0.2, steel)
      ..block(along + a, beside + b, 0.35, 0.35, high + t, high + t + 0.7,
          shining(2.2, kind: 0));
  }
}

/// A tower of one body with ribs up its sides, set back at the top.
void _ribbed(
  District d,
  double along,
  double beside,
  double halfWide,
  double halfDeep,
  double high,
  int seed, {
  double low = 0,
  double lit = 0.2,
  double cool = 0.4,
  double tone = 0.3,
  double every = 7,
  double cut = 0,
  double rib = 0.9,
  double Function(double y)? late,
}) {
  d.at4((hash77(seed, 41, 7) * 4).floor());
  final front = facade(
    seed,
    tone: tone,
    lit: lit,
    cool: cool,
    blank: late == null ? 0.3 : 0.12,
    machines: late == null,
    late: late,
  );
  final steel = plain(tone * 0.85, seed + 1);
  d.block(along, beside, halfWide, halfDeep, low, high, front, cut: cut);
  for (var u = -halfWide + cut; u <= halfWide - cut + 0.01; u += every) {
    for (final s in [-1.0, 1.0]) {
      d.block(
        along + s * (halfDeep + rib / 2),
        beside + u,
        0.45,
        rib / 2,
        low,
        high + 2.4,
        steel,
      );
    }
  }
  for (var w = -halfDeep + cut; w <= halfDeep - cut + 0.01; w += every) {
    for (final s in [-1.0, 1.0]) {
      d.block(
        along + w,
        beside + s * (halfWide + rib / 2),
        rib / 2,
        0.45,
        low,
        high + 2.4,
        steel,
      );
    }
  }
  // Belts that hold the ribs.
  for (var y = low + 26 + 20 * hash77(1, 1, seed); y < high; y += 41) {
    d.block(
      along,
      beside,
      halfWide + rib + 0.35,
      halfDeep + rib + 0.35,
      y,
      y + 2.2,
      steel,
      cut: cut,
    );
  }
  final k = 0.62 + 0.2 * hash77(2, 2, seed);
  final up = high + 8 + 10 * hash77(3, 3, seed);
  d.block(along, beside, halfWide * k, halfDeep * k, high, up, front);
  _roof(d, along, beside, halfWide * k, halfDeep * k, up, seed + 11);
}

/// Slabs that lie on each other and do not fit, with light in the gaps.
void _stacked(
  District d,
  double along,
  double beside,
  double halfWide,
  double halfDeep,
  double high,
  int seed, {
  double lit = 0.24,
  double cool = 0.5,
  double tone = 0.34,
  int kind = 1,
}) {
  d.at4((hash77(seed, 41, 7) * 4).floor());
  var y = 0.0, i = 0;
  while (y < high) {
    final t = 18 + 30 * hash77(i, 1, seed);
    final to = math.min(high, y + t);
    final a = (hash77(i, 2, seed) - 0.5) * halfDeep * 0.34;
    final b = (hash77(i, 3, seed) - 0.5) * halfWide * 0.34;
    final k = 0.86 + 0.2 * hash77(i, 4, seed);
    d.block(
      along + a,
      beside + b,
      halfWide * k,
      halfDeep * k,
      y,
      to,
      facade(
        seed + i * 7,
        tone: tone * (0.8 + 0.4 * hash77(i, 5, seed)),
        lit: lit,
        cool: cool,
        bay: 2.6 + 2.4 * hash77(i, 6, seed),
        blank: 0.22,
      ),
      cut: hash77(i, 7, seed) > 0.5 ? 3.5 : 0,
    );
    if (to < high) {
      d.block(
        along,
        beside,
        halfWide * 0.8,
        halfDeep * 0.8,
        to,
        to + 2.6,
        hash77(i, 8, seed) > 0.45 ? shining(0.8, kind: kind) : plain(0.1, seed),
      );
    }
    y = to + 2.6;
    i++;
  }
  _roof(d, along, beside, halfWide * 0.7, halfDeep * 0.7, high, seed + 5);
}

/// A road on legs along the boulevard. The lamps under its rims are seen from
/// far away; what drives on it is drawn live.
void _road(
  District d,
  double from,
  double to,
  double beside,
  double high, {
  double half = 8,
}) {
  d.at4(0);
  final steel = plain(0.26, 77, panel: 5);
  final asphalt = plain(0.12, 78);
  final middle = (from + to) / 2, long = (to - from) / 2;
  d
    ..block(middle, beside, half, long, high - 2, high, asphalt)
    ..block(middle, beside - half, 0.4, long, high - 2.6, high + 1.1, steel)
    ..block(middle, beside + half, 0.4, long, high - 2.6, high + 1.1, steel)
    ..block(middle, beside - half - 0.45, 0.06, long, high - 1.5, high - 1.2,
        shining(1.1, kind: 0))
    ..block(middle, beside + half + 0.45, 0.06, long, high - 1.5, high - 1.2,
        shining(1.1, kind: 0));
  for (var s = from + 10; s < to; s += 34) {
    d
      ..block(s, beside, half * 0.8, 1.1, high - 5, high - 2, steel)
      ..block(s, beside, 1.8, 1.4, 0, high - 4, steel);
    for (final side in [-1.0, 1.0]) {
      d
        ..block(s, beside + side * (half + 0.3), 0.12, 0.12, high, high + 8,
            steel)
        ..block(s, beside + side * (half - 1), 1.1, 0.16, high + 8, high + 8.2,
            shining(2.4, kind: 0))
        ..glow(s, beside + side * (half - 1.5), high + 7.4, 26, wide: 3);
    }
  }
}

/// The street: wet, with the light of the shops along its edges.
void _ground(District d, double from, double to) {
  d.at4(0);
  final middle = (from + to) / 2, long = (to - from) / 2;
  d.block(middle, 0, 900, long, -3, 0, (u, v, w, up, skin) {
    final n = _noise(u * 0.09, w * 0.02, 5);
    skin
      ..tone = 0.10 + 0.06 * n
      ..gloss = 0.5
      ..rough = 0.25;
  });
  for (final side in const [-24.0, -15.0, 21.0, 24.0]) {
    d.block(middle, side, 0.35, long, 0, 0.4, shining(1.5));
  }
}

/// A closed walk from one tower to another, lit from inside.
void _walk(
  District d,
  double along,
  double from,
  double to,
  double high,
  int seed,
) {
  // It needs two towers first.
  d.at4(3);
  final middle = (from + to) / 2, half = (to - from) / 2;
  final steel = plain(0.24, seed);
  d
    ..block(along, middle, half, 1.9, high, high + 0.6, steel)
    ..block(along, middle, half, 1.9, high + 3.6, high + 4.3, steel)
    ..block(along, middle, half, 1.6, high + 0.6, high + 3.6,
        (u, v, w, up, skin) {
      final x = u / 2.4 - (u / 2.4).floor();
      skin
        ..tone = 0.05
        ..gloss = 0.3
        ..warm = x < 0.1 ? 0.02 : 0.10 + 0.42 * math.pow(_noise(u * 0.3, 1, seed), 2);
    });
  for (var u = from + 3; u < to; u += 7) {
    d.block(along - 1.9, u, 0.2, 0.2, high, high + 4.3, steel);
  }
}

/// The glass of a stairwell: a landing for every floor.
void _stairs(double u, double v, double w, bool up, Skin skin) {
  final f = v / 3.7 - (v / 3.7).floor();
  skin.tone = 0.08;
  if (up || f < 0.12) return;
  final flight = (f - 0.12) / 0.88;
  skin.warm = 0.27 * (0.55 + 0.45 * flight) *
      ((flight - (w / 3 - (w / 3).floor())).abs() < 0.09 ? 0.45 : 1);
}

void _near(District d) {
  // On the left a wall of a tower goes up out of sight. People live there;
  // where the thing on the plinth is seen before it, fewer lights are on.
  double late(double y) => 0.25 + 0.75 * _smooth(64, 80, y);
  _ribbed(d, 146, -52, 25, 58, 210, 11,
      lit: 0.5, cool: 0.26, tone: 0.2, every: 8.2, rib: 1.6, late: late);
  _ribbed(d, 70, -48, 22, 14, 230, 12,
      lit: 0.42, cool: 0.24, tone: 0.16, every: 9, rib: 1.4, late: late);
  // A stairwell of glass, lit all night, and a gallery with lamps.
  d
    ..block(94, -25.4, 0.8, 1.5, 30, 205, _stairs)
    ..glow(94, -22.5, 84, 14, wide: 3)
    ..block(152, -24.6, 1.6, 44, 92, 92.6, plain(0.2, 5))
    ..block(152, -23.2, 0.1, 44, 92.6, 93.9, plain(0.12, 5));
  for (var s = 112.0; s < 196; s += 9) {
    d
      ..block(s, -25.6, 0.2, 0.9, 95.4, 95.7, shining(2))
      ..glow(s, -24.4, 95, 9, wide: 2);
  }
  final steel = plain(0.17, 5, panel: 4), pipe = plain(0.2, 9);
  // Balconies, ducts and pipes on the side that is seen along.
  for (var i = 0; i < 30; i++) {
    final s = 92 + 108 * hash77(i, 1, 3), y = 38 + 66 * hash77(i, 2, 3);
    final w = 1.6 + 2.6 * hash77(i, 3, 3);
    d.block(s, -25.4, 1.5, w, y, y + 2.4 + 3 * hash77(i, 4, 3), steel);
  }
  for (final s in [104.0, 131.0, 133.2, 172.0, 174.4]) {
    d.block(s, -25.2, 0.6, 0.6, 0, 210, pipe);
  }
  // One sign on its edge, end on to the boulevard.
  d
    ..block(196, -21.5, 3.4, 0.5, 66, 94,
        board(4, 6.6, 66, 94, kind: 1, power: 1.15, middle: _middle(d, 196, -21.5)))
    ..glow(194, -21.5, 80, 130, kind: 1, wide: 6);

  // On the right the end of another one, with a balcony of lamps.
  _ribbed(d, 186, 66, 34, 30, 190, 23,
      lit: 0.46, cool: 0.4, tone: 0.2, every: 8.4, rib: 1.5);
  for (var i = 0; i < 26; i++) {
    final s = 153.0 - 0.2, b = 34 + 60 * hash77(i, 1, 8);
    final y = 44 + 60 * hash77(i, 2, 8);
    d.block(s, b, 1.4 + 2 * hash77(i, 3, 8), 1.3, y, y + 1.2 + 2.6 * hash77(i, 4, 8),
        plain(0.2, 6, panel: 2));
  }
  // Some of them are at home.
  for (final (b, y, power) in const [
    (35.4, 71.5, 1.0),
    (39.4, 71.5, 0.45),
    (37.0, 49.5, 0.8),
    (36.4, 86.0, 0.6),
  ]) {
    d
      ..block(155.2, b, 1.55, 0.3, y - 0.3, y + 3.9, steel)
      ..block(154.8, b, 1.3, 0.2, y, y + 3.6,
          _home(_middle(d, 154.8, b), y, y + 3.6, power));
  }
  _ribbed(d, 128, 74, 22, 17, 58, 27,
      lit: 0.3, cool: 0.35, tone: 0.24, every: 6, rib: 1);
  d
    ..block(158, 30.5, 1.9, 0.5, 74, 92,
        board(9, 3.6, 74, 92, kind: 0, power: 0.9, middle: _middle(d, 158, 30.5)))
    ..glow(156, 30.5, 83, 40, wide: 6);
}

/// Where the middle of a front lies that looks at the eye, as [Paint77] counts
/// its first length.
double _middle(District d, double along, double beside) {
  final (x, z) = d.at(along, beside);
  return x * math.cos(_way) + z * math.sin(_way);
}

void _street(District d) {
  _stacked(d, 262, -48, 23, 40, 118, 31, lit: 0.26, cool: 0.55);
  _ribbed(d, 352, -60, 22, 34, 96, 33, lit: 0.24, cool: 0.3, cut: 4);
  _stacked(d, 424, -46, 18, 24, 74, 35, lit: 0.3, cool: 0.4, kind: 0);
  _ribbed(d, 262, 52, 24, 26, 62, 41, lit: 0.26, cool: 0.35);
  _stacked(d, 330, 58, 30, 30, 57, 43, lit: 0.3, cool: 0.5);
  _ribbed(d, 404, 50, 22, 30, 66, 45, lit: 0.26, cool: 0.25, cut: 5);
  _ribbed(d, 310, 128, 30, 40, 128, 47, lit: 0.2, cool: 0.4);
  _stacked(d, 420, 150, 34, 40, 172, 49, lit: 0.22, cool: 0.3);
  _road(d, 120, 470, 4, 40);
  _ground(d, 60, 470);
  _walk(d, 300, -26, 29, 60, 51);
  _walk(d, 352, -38, 30, 82, 52);
  // One that crosses higher up.
  final deck = plain(0.24, 81, panel: 6);
  final (x, z) = d.at(395, 0);
  const turn = 0.86;
  d.solids
    ..add(Solid.block(x, z, 190, 7, 49, 51.4, deck, yaw: turn))
    ..add(Solid.block(x, z, 190, 0.3, 51.4, 52.6, deck, yaw: turn));
  final c = math.cos(turn), s = math.sin(turn);
  for (var u = -180.0; u <= 180; u += 24) {
    final px = x + u * c + 6.4 * s, pz = z - u * s + 6.4 * c;
    d
      ..solids.add(Solid.block(px, pz, 0.1, 0.1, 51, 58.5, deck, yaw: turn))
      ..solids.add(
        Solid.block(px, pz, 0.9, 0.14, 58.5, 58.75, shining(2.2), yaw: turn),
      )
      ..glows.add(Glow77(px, 57.6, pz, 22, wide: 3));
  }
  d
    ..block(238, -23.5, 2.6, 0.5, 58, 82,
        board(14, 5, 58, 82, kind: 0, power: 1.1, middle: _middle(d, 238, -23.5)))
    ..glow(236, -23.5, 70, 120, wide: 6)
    ..block(300, 26.5, 2.4, 0.5, 52, 71,
        board(16, 4.6, 52, 71, kind: 1, power: 1.3, middle: _middle(d, 300, 26.5)))
    ..glow(298, 26.5, 62, 110, kind: 1, wide: 5);
}

/// The tower that tells the time, and where its board is.
const double timeAlong = 560,
    timeBeside = 50,
    timeHalf = 22,
    timeDeep = 20,
    timeLow = 116,
    timeHigh = 134;

void _middleTown(District d) {
  // Two legs, a body between them, and a crown cut at a slant.
  d.at4(1);
  final front = facade(61, tone: 0.3, lit: 0.22, cool: 0.6, bay: 2.8);
  final steel = plain(0.22, 62);
  d
    ..block(timeAlong, timeBeside, timeHalf, timeDeep, 0, 112, front, cut: 5)
    ..block(timeAlong, timeBeside, timeHalf - 5, timeDeep - 5, 112, 115, steel)
    ..block(timeAlong, timeBeside, timeHalf + 1.5, timeDeep, 115, 135, steel,
        cut: 3)
    ..block(timeAlong, timeBeside, timeHalf - 4, timeDeep - 4, 135, 166, front,
        cut: 5, top: 0.72)
    ..block(timeAlong, timeBeside, 0.7, 0.7, 166, 204, steel)
    ..block(timeAlong, timeBeside, 1, 1, 204, 205.6, shining(2.4));
  for (final s in [-1.0, 1.0]) {
    d.block(timeAlong - timeDeep - 1, timeBeside + s * (timeHalf - 3), 1.6, 2,
        0, 148, steel);
  }
  _walk(d, 610, -22, 30, 74, 53);
  _walk(d, 760, -30, 36, 96, 54);
  for (final (a, b, w, l, h, seed, kind) in const [
    (620.0, -40.0, 20.0, 24.0, 96.0, 63, 0),
    (520.0, -66.0, 26.0, 26.0, 88.0, 64, 1),
    (700.0, -70.0, 30.0, 30.0, 150.0, 65, 1),
    (820.0, -46.0, 22.0, 26.0, 116.0, 66, 0),
    (690.0, 44.0, 20.0, 26.0, 84.0, 67, 1),
    (640.0, 118.0, 30.0, 26.0, 132.0, 68, 0),
    (560.0, 190.0, 34.0, 30.0, 160.0, 69, 1),
    (820.0, 60.0, 26.0, 28.0, 128.0, 70, 0),
    (880.0, 150.0, 36.0, 30.0, 176.0, 71, 1),
    (980.0, -60.0, 32.0, 28.0, 140.0, 72, 1),
    (980.0, 40.0, 24.0, 24.0, 104.0, 73, 0),
    (760.0, 240.0, 40.0, 34.0, 186.0, 74, 0),
  ]) {
    if (kind == 0) {
      _ribbed(d, a, b, w, l, h, seed, lit: 0.4, cool: 0.35, every: 9);
    } else {
      _stacked(d, a, b, w, l, h, seed, lit: 0.42, cool: 0.35);
    }
  }
  _road(d, 470, 1100, 4, 40);
  _ground(d, 470, 1150);
  d
    ..block(500, -39, 2.6, 0.5, 60, 84,
        board(24, 5, 60, 84, kind: 0, power: 1.2, middle: _middle(d, 500, -39)))
    ..block(610, 88, 9, 0.5, 96, 112,
        board(27, 16, 96, 112, kind: 1, power: 1.1, middle: _middle(d, 610, 88)));
}

void _far(District d) {
  // An arcology: a hill that somebody built, with its floors in terraces.
  final (px, pz) = (430.0, -2700.0);
  d.at4(1);
  for (var i = 0; i < 9; i++) {
    final low = i * 38.0, half = 330.0 - i * 30;
    d.solids
      ..add(
        Solid.block(px, pz, half, half * 0.7, low, low + 33,
            facade(80 + i, floor: 6, bay: 8, lit: 0.55, cool: 0.3, tone: 0.3),
            yaw: 0.3, cut: 60, top: 0.95),
      )
      ..add(
        Solid.block(px, pz, half - 14, half * 0.7 - 14, low + 33, low + 38,
            i.isEven ? shining(0.5, kind: 1) : plain(0.12, 80),
            yaw: 0.3, cut: 60),
      );
  }
  d.solids.add(
    Solid.block(px, pz, 30, 30, 342, 470, plain(0.25, 90), yaw: 0.3, top: 0.4),
  );
  for (var i = 0; i < 150; i++) {
    final z = -(1250 + 2600 * hash77(i, 1, 99));
    final x = -z * (-0.2 + 0.82 * hash77(i, 2, 99));
    d.at4((hash77(i, 41, 99) * 4).floor());
    // The boulevard stays open.
    if ((x / -z - 0.2).abs() < 26 / -z + 0.012) continue;
    final h = 60 + 210 * math.pow(hash77(i, 3, 99), 2.2);
    final w = 18 + 26 * hash77(i, 4, 99), l = 18 + 22 * hash77(i, 5, 99);
    final front = facade(
      100 + i,
      floor: 4.4,
      bay: 5,
      lit: 0.5,
      cool: 0.3,
      tone: 0.3,
    );
    final yaw = -_way + 0.5 * (hash77(i, 6, 99) - 0.5);
    d.solids.add(
      Solid.block(x, z, w, l, 0, h.toDouble(), front,
          yaw: yaw, cut: hash77(i, 7, 99) > 0.6 ? 6 : 0),
    );
    final t = h + 8 + 40 * hash77(i, 8, 99);
    d.solids.add(
      Solid.block(x, z, w * 0.55, l * 0.55, h.toDouble(), t, front, yaw: yaw),
    );
    if (hash77(i, 9, 99) > 0.5) {
      d.solids
        ..add(Solid.block(x, z, 0.7, 0.7, t, t + 40, plain(0.2, 3)))
        ..add(Solid.block(x, z, 1.2, 1.2, t + 40, t + 42.4, shining(2.6)));
    }
  }
  _road(d, 1100, 2600, 4, 40);
  _ground(d, 1150, 4200);
}

List<District> city() => [
  District('far', 170, 0.7, _far),
  District('middle', 72, 0.75, _middleTown),
  District('street', 34, 0.9, _street),
  District('near', 14, 1.5, _near),
];
