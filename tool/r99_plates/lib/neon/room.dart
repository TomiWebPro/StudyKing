// The room over the city: the one of 1999, seventy-eight years later.
//
// The wall has a wider window with cut corners, the plinth has become a
// projector, and a few paper books are still there. Lengths are metres, as in
// the first room; the wall stands at z = 0.
import 'dart:math' as math;

import 'city.dart' show noise77;
import 'frame.dart';
import 'solid.dart';

/// Where the projector stands, and how high it is.
const double projectorX = -0.34, projectorZ = 0.8, projectorTop = 0.86;

double _fbm(double x, double y, int seed) =>
    0.5 * noise77(x, y, seed) +
    0.3 * noise77(x * 2.1, y * 2.1, seed + 1) +
    0.2 * noise77(x * 4.3, y * 4.3, seed + 2);

/// Cast concrete in panels, with the holes of the forms it was cast in.
void _wall(double u, double v, double w, bool up, Skin skin) {
  const wide = 1.24, high = 0.93;
  final a = (u + 0.26) / wide, b = (v + 0.02) / high;
  final col = a.floor(), row = b.floor();
  final x = (a - col) * wide, y = (b - row) * high;
  final edge = math.min(math.min(x, wide - x), math.min(y, high - y));
  var k = 0.36 * (0.9 + 0.2 * hash77(col, row, 3));
  k *= 0.74 + 0.5 * _fbm(u * 1.6, v * 1.6, 4);
  k *= 0.93 + 0.14 * noise77(u * 40, v * 40, 8);
  // Water has run out of the joints.
  k *= 1 - 0.18 * smooth(0.5, 0.9, noise77(u * 9, v * 0.7, 6));
  if (edge < 0.006) k *= 0.28;
  if (edge >= 0.006 && edge < 0.012) k *= 1.12;
  for (final hx in const [0.31, 0.93]) {
    for (final hy in const [0.21, 0.72]) {
      final d = math.sqrt((x - hx) * (x - hx) + (y - hy) * (y - hy));
      if (d < 0.017) k *= 0.25;
      if (d >= 0.017 && d < 0.024) k *= 1.1;
    }
  }
  skin
    ..tone = k
    ..gloss = 0.03
    ..rough = 0.6;
}

/// Ground concrete, sealed, so that the window lies in it.
void _floor(double u, double v, double w, bool up, Skin skin) {
  const tile = 1.24;
  final a = (u + 0.26) / tile, b = (w + 0.1) / tile;
  final x = a - a.floor(), y = b - b.floor();
  final edge = math.min(math.min(x, 1 - x), math.min(y, 1 - y)) * tile;
  final worn = _fbm(u * 1.4, w * 1.4, 14);
  final grit = noise77(u * 55, w * 55, 15);
  final scratch = noise77(u * 3 + w * 60, w * 2, 17);
  skin
    ..tone = 0.15 * (0.7 + 0.5 * worn) * (0.9 + 0.2 * grit)
    ..gloss = (0.62 - 0.42 * smooth(0.42, 0.72, worn)) * (0.9 + 0.1 * scratch)
    ..rough = 0.16 + 0.5 * worn;
  if (edge < 0.005) {
    skin
      ..tone = 0.03
      ..gloss = 0.05;
  }
}

Paint77 _steel(double tone, {int seed = 1, double gloss = 0.16}) =>
    (u, v, w, up, skin) {
      final n = _fbm(u * 5, (up ? w : v) * 5, seed);
      final brushed = noise77(u * 6, v * 240, seed + 3);
      skin
        ..tone = tone * (0.78 + 0.4 * n) * (0.92 + 0.16 * brushed)
        ..gloss = gloss
        ..rough = 0.25 + 0.2 * n;
    };

/// Panels on the projector: seams, screws and a grille.
void _shell(double u, double v, double w, bool up, Skin skin) {
  _steel(0.115, seed: 21, gloss: 0.22)(u, v, w, up, skin);
  if (up) return;
  final x = u - projectorX;
  if ((v - 0.36).abs() < 0.0035 || (x.abs() - 0.26).abs() < 0.0035) {
    skin.tone *= 0.25;
  }
  if (v > 0.42 && v < 0.62 && x.abs() < 0.2) {
    final slot = v * 34;
    if (slot - slot.floor() < 0.46) {
      skin
        ..tone = 0.012
        ..gloss = 0;
    }
  }
}

Paint77 _light({double warm = 0, double cool = 0}) => (u, v, w, up, skin) {
  skin
    ..tone = 0.1
    ..warm = warm
    ..cool = cool;
};

/// The lens the picture comes out of: a grid of small lights under glass.
void _lens(double u, double v, double w, bool up, Skin skin) {
  skin
    ..tone = 0.02
    ..gloss = 0.4
    ..rough = 0.05;
  if (!up) return;
  final a = (u - projectorX) * 26, b = (w - projectorZ) * 26;
  final x = a - a.floor() - 0.5, y = b - b.floor() - 0.5;
  final d = math.sqrt(x * x + y * y);
  final far = math.sqrt(
    math.pow((u - projectorX) / 0.42, 2) + math.pow((w - projectorZ) / 0.32, 2),
  );
  skin.cool =
      (d < 0.24 ? 1.5 : 0.08) * (1 - 0.65 * far.clamp(0, 1)) +
      0.5 * math.exp(-math.pow((far - 0.94) * 26, 2));
}

const double _deep = -0.24;

/// Everything that does not move against the wall.
List<Solid> walls() {
  final steel = _steel(0.10, seed: 5), dark = _steel(0.07, seed: 7);
  const l = openLeft, r = openRight, b = openLow, t = openHigh, k = openCut;
  Solid plate(List<(double, double)> outline, [Paint77 paint = _wall]) =>
      Solid.plate(outline, _deep, 0, paint);
  Solid box(double x0, double y0, double z0, double x1, double y1, double z1,
          Paint77 paint) =>
      Solid.plate([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], z0, z1, paint);
  // A frame of steel that follows the opening.
  const f = 0.045, out = 0.03;
  Solid rim(double x0, double y0, double x1, double y1) {
    final dx = x1 - x0, dy = y1 - y0, n = math.sqrt(dx * dx + dy * dy);
    // Into the opening, which lies to the left of the way around it.
    final ix = -dy / n * f, iy = dx / n * f;
    return Solid.plate(
      [(x0, y0), (x1, y1), (x1 + ix, y1 + iy), (x0 + ix, y0 + iy)],
      _deep - 0.02,
      out,
      steel,
    );
  }

  return [
    Solid.plate([(-9, -0.2), (9, -0.2), (9, 0), (-9, 0)], _deep, 14, _floor),
    // The wall around the opening, and its cut corners.
    plate([(-9, 0), (l, 0), (l, 6), (-9, 6)]),
    plate([(l, 0), (9, 0), (9, b), (l, b)]),
    plate([(l, t), (9, t), (9, 6), (l, 6)]),
    plate([(r, b), (9, b), (9, t), (r, t)]),
    plate([(l, b), (l + k, b), (l, b + k)]),
    plate([(l, t), (l, t - k), (l + k, t)]),
    rim(l + k, b, r, b),
    rim(r, t, l + k, t),
    rim(l + k, t, l, t - k),
    rim(l, t - k, l, b + k),
    rim(l, b + k, l + k, b),
    // Posts, and a brace between two of them.
    box(0.68, b, _deep, 0.735, t, -0.06, steel),
    box(2.92, b, _deep, 2.975, t, -0.06, steel),
    box(0.735, 2.17, -0.2, 2.92, 2.195, -0.12, steel),
    // A sill deep enough to sit on, and what lies on it.
    box(l + k, b - 0.05, 0, r, b + 0.012, 0.30, _steel(0.13, seed: 9)),
    ..._books(b + 0.012),
    // A line of light where the wall meets the floor, and one over the window,
    // which ends before the buttons at the top of a page.
    box(-9, 0.028, 0, l - 0.1, 0.046, 0.012, _light(warm: 1.6)),
    box(-9, 0.06, 0, l - 0.1, 0.10, 0.03, dark),
    box(l + k, t + 0.10, 0, 2.35, t + 0.118, 0.010, _light(warm: 0.9)),
    // Ducts on the wall over the window, and one down its side.
    box(-9, t + 0.17, 0, 9, t + 0.235, 0.07, dark),
    for (final x in const [-3.6, -2.1, 0.2, 2.2])
      box(x, t + 0.155, 0, x + 0.05, t + 0.25, 0.085, steel),
    box(-1.86, 0.1, 0, -1.80, t + 0.17, 0.05, dark),
    box(-1.775, 0.1, 0, -1.75, t + 0.17, 0.028, dark),
    for (final y in const [0.7, 1.55, 2.4])
      box(-1.88, y, 0, -1.73, y + 0.035, 0.062, steel),
    // The rest of the room, behind the eye: it only gives light back.
    Solid.plate([(-9, 0), (9, 0), (9, 6), (-9, 6)], 13.6, 14, _plain),
    Solid.plate([(-9.4, 0), (-6.2, 0), (-6.2, 6), (-9.4, 6)], _deep, 14, _plain),
    Solid.plate([(6.2, 0), (9.4, 0), (9.4, 6), (6.2, 6)], _deep, 14, _wall),
    Solid.plate([(-9, 4.3), (9, 4.3), (9, 6), (-9, 6)], 0, 14, _plain),
  ];
}

void _plain(double u, double v, double w, bool up, Skin skin) =>
    skin.tone = 0.32;

/// Books of paper on the sill, and a cup.
List<Solid> _books(double y) {
  final out = <Solid>[];
  var at = y;
  for (final (i, (wide, thick, turn)) in const [
    (0.150, 0.034, 0.12),
    (0.140, 0.026, -0.10),
    (0.145, 0.042, 0.04),
    (0.120, 0.022, 0.30),
  ].indexed) {
    final top = at + thick;
    void cover(double u, double v, double w, bool up, Skin skin) {
      skin
        ..tone = 0.16 + 0.2 * hash77(i, 2, 5)
        ..gloss = 0.05;
      // Pages between two covers.
      if (!up && v > at + 0.004 && v < top - 0.004) {
        skin.tone = 0.55 * (0.8 + 0.3 * noise77(u * 3, v * 900, i));
      }
    }

    out.add(
      Solid.block(1.36, 0.14, wide, 0.105, at, top, cover, yaw: turn),
    );
    at = top;
  }
  for (final (i, (x, high)) in const [
    (1.70, 0.235),
    (1.742, 0.215),
    (1.786, 0.25),
    (1.828, 0.225),
  ].indexed) {
    out.add(
      Solid.block(x, 0.13, 0.0185, 0.085, y, y + high, (u, v, w, up, skin) {
        skin
          ..tone = 0.14 + 0.26 * hash77(i, 9, 5)
          ..gloss = 0.05;
        if ((v - y - high * 0.78).abs() < 0.008) skin.tone = 0.5;
      }),
    );
  }
  const n = 14;
  out.add(
    Solid.prism(
      [
        for (var i = 0; i < n; i++)
          (
            1.06 + 0.037 * math.cos(2 * math.pi * i / n),
            0.15 + 0.037 * math.sin(2 * math.pi * i / n),
          ),
      ],
      y,
      y + 0.088,
      (u, v, w, up, skin) => skin
        ..tone = up ? 0.05 : 0.6
        ..gloss = 0.1,
    ),
  );
  return out;
}

/// The projector, which stands before the wall and moves against it.
List<Solid> projector() {
  const x = projectorX, z = projectorZ, t = projectorTop;
  Solid block(double w, double d, double low, double high, Paint77 paint,
          {double cut = 0, double top = 1}) =>
      Solid.block(x, z, w, d, low, high, paint, cut: cut, top: top);
  final steel = _steel(0.13, seed: 25, gloss: 0.25);
  return [
    block(0.36, 0.27, 0, 0.05, _steel(0.05)),
    block(0.45, 0.35, 0.05, 0.69, _shell, cut: 0.1),
    block(0.41, 0.31, 0.69, 0.718, _light(cool: 1.5), cut: 0.1),
    block(0.56, 0.43, 0.718, t, steel, cut: 0.13),
    block(0.585, 0.455, 0.765, 0.80, _steel(0.07, seed: 31), cut: 0.14),
    block(0.45, 0.34, t, t + 0.004, _lens, cut: 0.11),
    // Handles on its sides, and the cable to the wall.
    for (final s in const [-1.0, 1.0])
      Solid.block(x + s * 0.485, z, 0.03, 0.16, 0.30, 0.52, steel),
  ];
}
