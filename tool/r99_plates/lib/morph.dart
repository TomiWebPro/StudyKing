// The way from one object to the next.
//
// Nothing is faded. Every part of the first object grows into a part of the
// second where it stands: its size, its shape and what it is made of. Things
// go one after the other from the ground up, and what stands on a thing is
// carried by it. The light that burns in the first object leaves it and is
// carried over into the second, so the plinth is never dark. `moves.dart` says
// who becomes what, and when.
import 'dart:math' as math;
import 'dart:typed_data';

import 'moves.dart';
import 'outside.dart';
import 'scenes.dart';
import 'tracer.dart';

typedef _Fn = double Function(double x, double y, double z);

/// How far a point is outside a surface that fills the cube from -1 to 1. A
/// class for each kind, as they are asked far too often to be closures.
abstract class _Unit {
  double at(double x, double y, double z);
}

class _Cube extends _Unit {
  @override
  double at(double x, double y, double z) =>
      math.max(x.abs(), math.max(y.abs(), z.abs())) - 1;
}

class _Sphere extends _Unit {
  @override
  double at(double x, double y, double z) =>
      math.sqrt(x * x + y * y + z * z) - 1;
}

class _Turned extends _Unit {
  _Turned(this.a, this.b);

  /// The radii below and above.
  final double a, b;

  @override
  double at(double x, double y, double z) => math.max(
    (math.sqrt(x * x + z * z) - a - (b - a) * (y + 1) / 2) * 0.8,
    y.abs() - 1,
  );
}

/// One that is only known by its distance function.
class _Solid extends _Unit {
  _Solid(this.f, _V half, _V off, this.big)
    : hx = half[0],
      hy = half[1],
      hz = half[2],
      x0 = off[0],
      y0 = off[1],
      z0 = off[2];
  final _Fn f;
  final double hx, hy, hz, x0, y0, z0, big;

  @override
  double at(double x, double y, double z) =>
      f(x * hx + x0, y * hy + y0, z * hz + z0) / big;
}

/// Between [a] and [b], which is turned by [m].
class _Between extends _Unit {
  _Between(this.a, this.b, _V m, this.s)
    : m0 = m[0],
      m1 = m[1],
      m2 = m[2],
      m3 = m[3],
      m4 = m[4],
      m5 = m[5],
      m6 = m[6],
      m7 = m[7],
      m8 = m[8];
  final _Unit a, b;
  final double s, m0, m1, m2, m3, m4, m5, m6, m7, m8;

  @override
  double at(double x, double y, double z) {
    final p = a.at(x, y, z);
    final q = b.at(
      m0 * x + m1 * y + m2 * z,
      m3 * x + m4 * y + m5 * z,
      m6 * x + m7 * y + m8 * z,
    );
    return p + (q - p) * s;
  }
}

typedef _V = List<double>;

/// What a shape on its way is made of, for a renderer that cannot call its
/// texture. See `gpu.dart`.
class Mixed {
  Mixed(
    this.a,
    this.b,
    this.turn,
    this.half,
    this.s,
    this.seed,
    this.glowA,
    this.glowB,
  );

  /// The mix of a shape that has one.
  static final Expando<Mixed> of = Expando();

  /// What it was and what it becomes, as in [Morph.parts].
  final PartFacts a, b;

  /// From its own axes to those of [b], and its half sizes.
  final List<double> turn, half;

  /// How far it is, and what decides how the new stuff runs over it.
  final double s;
  final int seed;

  /// What is left of the light both parts give.
  final double glowA, glowB;
}

/// A part that stays what it is: its surface fills a box of the size [half]
/// around the point [off] of [shape].
abstract interface class PartFacts {
  Placed get shape;
  List<double> get half;
  List<double> get off;

  /// How far a point is outside, when the box is the cube from -1 to 1.
  double outside(double x, double y, double z);
}

/// What is known of [shape].
PartFacts factsOf(Placed shape) => _partOf(shape);

enum _Kind { box, turned, other }

/// A part in its own frame: a surface inside the cube from -1 to 1, stretched
/// by [half].
class _Part implements PartFacts {
  _Part(this.shape, this.kind, this.half, this.off, this.unit)
    : axes = [
        for (var i = 0; i < 3; i++)
          for (var j = 0; j < 3; j++) shape.rot.m[j * 3 + i],
      ],
      at = _place(shape, off);

  static _V _place(Placed shape, _V off) {
    final p = shape.rot.toWorld(off[0], off[1], off[2]);
    return [
      shape.cx + p[0] - plinthX,
      shape.cy + p[1] - plinthTop,
      shape.cz + p[2] - plinthZ,
    ];
  }

  @override
  final Placed shape;
  final _Kind kind;
  @override
  final _V half, off;
  final _Unit unit;

  /// Local to world, row by row.
  final _V axes;

  /// Centre, from the middle of the top of the plinth.
  final _V at;

  double get volume => half[0] * half[1] * half[2];

  @override
  double outside(double x, double y, double z) => unit.at(x, y, z);

  void paint(double x, double y, double z, Surf o) {
    var face = 0;
    if (kind == _Kind.box) {
      final ax = x.abs(), ay = y.abs(), az = z.abs();
      final axis = ax > ay && ax > az ? 0 : (ay > az ? 1 : 2);
      face = axis * 2 + ((axis == 0 ? x : (axis == 1 ? y : z)) > 0 ? 0 : 1);
    } else if (kind == _Kind.turned && y.abs() > 0.995) {
      // Not the outer edge, which belongs to the side.
      final s = shape as Frustum, r = y > 0 ? s.r1 : s.r0;
      final inside = r / math.max(s.r0, s.r1) * 0.985;
      if (x * x + z * z < inside * inside) face = y > 0 ? 1 : 2;
    }
    shape.tex(
      x * half[0] + off[0],
      y * half[1] + off[1],
      z * half[2] + off[2],
      face,
      o,
    );
  }
}

/// Finds the box around a solid that is only known by its distance function.
(_V, _V) _bounds(_Fn f, double radius) {
  final lo = [1e9, 1e9, 1e9], hi = [-1e9, -1e9, -1e9];
  const n = 60;
  for (var i = 0; i <= n; i++) {
    for (var j = 0; j <= n; j++) {
      for (var k = 0; k <= n; k++) {
        final p = [
          for (final q in [i, j, k]) (q / n * 2 - 1) * radius,
        ];
        if (f(p[0], p[1], p[2]) > 0) continue;
        for (var a = 0; a < 3; a++) {
          lo[a] = math.min(lo[a], p[a]);
          hi[a] = math.max(hi[a], p[a]);
        }
      }
    }
  }
  // It ends somewhere between two planes of that grid. A box that is too small
  // cuts off the end of the way, and one that is too large leaves a gap.
  bool fills(int a, double at) {
    for (var i = 0; i <= n; i++) {
      for (var j = 0; j <= n; j++) {
        final p = [at, at, at];
        p[(a + 1) % 3] = (i / n * 2 - 1) * radius;
        p[(a + 2) % 3] = (j / n * 2 - 1) * radius;
        if (f(p[0], p[1], p[2]) <= 0) return true;
      }
    }
    return false;
  }

  for (var a = 0; a < 3; a++) {
    for (final (ends, way) in [(lo, -1), (hi, 1)]) {
      var step = 2 * radius / n;
      for (var k = 0; k < 10; k++) {
        step /= 2;
        if (fills(a, ends[a] + way * step)) ends[a] += way * step;
      }
    }
  }
  return (
    [for (var a = 0; a < 3; a++) (hi[a] - lo[a]) / 2],
    [for (var a = 0; a < 3; a++) (hi[a] + lo[a]) / 2],
  );
}

_Part _partOf(Placed s) {
  switch (s) {
    case Box():
      return _Part(s, _Kind.box, [s.hx, s.hy, s.hz], const [0, 0, 0], _Cube());
    case Frustum():
      final r = math.max(s.r0, s.r1), a = s.r0 / r, b = s.r1 / r;
      return _Part(
        s,
        _Kind.turned,
        [r, s.h2, r],
        const [0, 0, 0],
        _Turned(a, b),
      );
    case Ball():
      return _Part(s, _Kind.other, [s.r, s.r, s.r], const [0, 0, 0], _Sphere());
    default:
      final _Fn f = switch (s) {
        Convex() => s.distance,
        Field() => s.sdf,
        _ => throw StateError('no surface for ${s.runtimeType}'),
      };
      final (half, off) = _bounds(f, s.radius);
      final big = half.reduce(math.max);
      return _Part(s, _Kind.other, half, off, _Solid(f, half, off, big));
  }
}

/// All shapes, also those in groups.
Iterable<Placed> flat(List<Shape> shapes) sync* {
  for (final s in shapes) {
    if (s is Group) {
      yield* flat(s.shapes);
    } else if (s is Placed) {
      yield s;
    }
  }
}

_V _mul(_V a, _V b) => [
  for (var i = 0; i < 3; i++)
    for (var j = 0; j < 3; j++)
      a[i * 3] * b[j] + a[i * 3 + 1] * b[3 + j] + a[i * 3 + 2] * b[6 + j],
];

_V _quat(_V m) {
  final t = m[0] + m[4] + m[8];
  if (t > 0) {
    final s = math.sqrt(t + 1) * 2;
    return [s / 4, (m[7] - m[5]) / s, (m[2] - m[6]) / s, (m[3] - m[1]) / s];
  }
  if (m[0] > m[4] && m[0] > m[8]) {
    final s = math.sqrt(1 + m[0] - m[4] - m[8]) * 2;
    return [(m[7] - m[5]) / s, s / 4, (m[1] + m[3]) / s, (m[2] + m[6]) / s];
  }
  if (m[4] > m[8]) {
    final s = math.sqrt(1 + m[4] - m[0] - m[8]) * 2;
    return [(m[2] - m[6]) / s, (m[1] + m[3]) / s, s / 4, (m[5] + m[7]) / s];
  }
  final s = math.sqrt(1 + m[8] - m[0] - m[4]) * 2;
  return [(m[3] - m[1]) / s, (m[2] + m[6]) / s, (m[5] + m[7]) / s, s / 4];
}

_V _matrix(_V q) {
  final w = q[0], x = q[1], y = q[2], z = q[3];
  return [
    1 - 2 * (y * y + z * z), 2 * (x * y - w * z), 2 * (x * z + w * y), //
    2 * (x * y + w * z), 1 - 2 * (x * x + z * z), 2 * (y * z - w * x),
    2 * (x * z - w * y), 2 * (y * z + w * x), 1 - 2 * (x * x + y * y),
  ];
}

_V _slerp(_V a, _V b, double t) {
  var d = 0.0;
  for (var i = 0; i < 4; i++) {
    d += a[i] * b[i];
  }
  final sign = d < 0 ? -1.0 : 1.0;
  final angle = math.acos((d * sign).clamp(-1.0, 1.0));
  final s = math.sin(angle);
  final ka = s < 1e-5 ? 1 - t : math.sin((1 - t) * angle) / s;
  final kb = (s < 1e-5 ? t : math.sin(t * angle) / s) * sign;
  final q = [for (var i = 0; i < 4; i++) a[i] * ka + b[i] * kb];
  final l = math.sqrt(q.fold<double>(0, (n, v) => n + v * v));
  return [for (final v in q) v / l];
}

double _angle(_V a, _V b) {
  final p = _quat(a), q = _quat(b);
  var d = 0.0;
  for (var i = 0; i < 4; i++) {
    d += p[i] * q[i];
  }
  return 2 * math.acos(d.abs().clamp(0.0, 1.0));
}

/// The 24 ways to put a cube back into itself.
final List<_V> _turns = () {
  final out = <_V>[];
  for (final (a, b) in [
    for (var a = 0; a < 6; a++)
      for (var b = 0; b < 6; b++)
        if (a ~/ 2 != b ~/ 2) (a, b),
  ]) {
    _V unit(int i) => [
      for (var k = 0; k < 3; k++) k == i ~/ 2 ? (i.isEven ? 1.0 : -1.0) : 0.0,
    ];
    final x = unit(a), y = unit(b);
    final z = [
      x[1] * y[2] - x[2] * y[1],
      x[2] * y[0] - x[0] * y[2],
      x[0] * y[1] - x[1] * y[0],
    ];
    out.add([x[0], y[0], z[0], x[1], y[1], z[1], x[2], y[2], z[2]]);
  }
  return out;
}();

double _step(double x) {
  final t = x.clamp(0.0, 1.0);
  return t * t * t * (t * (t * 6 - 15) + 10);
}

double _ease(double a, double b, double x) => _step((x - a) / (b - a));

/// How everything with a weight moves, drawers too.
///
/// The speed is t²(1-t)²(3-2t): it grows out of nothing, is highest after
/// 44 % of the time, at 1.9 times the mean, and dies away. Force does not
/// jump anywhere, neither at the ends nor on the way back, when the same
/// frames run the other way round.
double _heavy(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * t * (15 + t * (-30 + t * (21 - 5 * t)));
}

double _mixd(double a, double b, double t) => a + (b - a) * t;

/// One part on its way from [a] to [b].
class _Piece {
  _Piece(
    this.a,
    this.b,
    this.seed, {
    required this.wholeA,
    required this.wholeB,
    required this.pullA,
    required this.pullB,
    required this.peel,
    required (_V, _V) boxA,
    required (_V, _V) boxB,
  }) {
    var best = 1e30;
    late _V axesB, wide;
    for (final m in _turns) {
      final axes = _mul(b.axes, m);
      final half = [
        for (var i = 0; i < 3; i++)
          (m[i] * b.half[0]).abs() +
              (m[3 + i] * b.half[1]).abs() +
              (m[6 + i] * b.half[2]).abs(),
      ];
      var cost = 0.8 * _angle(a.axes, axes);
      // What only goes along does not turn on its way.
      if (wholeA && wholeB) {
        for (var i = 0; i < 3; i++) {
          cost += math.log(half[i] / a.half[i]).abs();
        }
      }
      if (cost < best) {
        best = cost;
        turn = m;
        wide = half;
        axesB = axes;
      }
    }
    _qa = _quat(a.axes);
    _qb = _quat(axesB);
    // Only one piece is the thing itself. The others come out of it, or go
    // into it, as a small copy of the place they have among their kind.
    final (p, halfA) = wholeA
        ? (a.at, a.half)
        : _nested(b.at, axesB, wide, boxB, a.at, a.axes, a.half);
    final (q, halfB) = wholeB
        ? (b.at, wide)
        : _nested(a.at, a.axes, a.half, boxA, b.at, axesB, wide);
    start = p;
    end = q;
    _halfA = halfA;
    _halfB = halfB;
  }

  /// Where something with its middle in [at], its [axes] and its [half] sizes,
  /// one of all that fills [box], comes to lie when the box is put inside
  /// another part.
  static (_V, _V) _nested(
    _V at,
    _V axes,
    _V half,
    (_V, _V) box,
    _V inAt,
    _V inAxes,
    _V inHalf,
  ) {
    final (lo, hi) = box;
    final place = [...inAt], size = <double>[];
    for (var i = 0; i < 3; i++) {
      var reach = 1e-3, along = 0.0;
      for (var w = 0; w < 3; w++) {
        reach += axes[w * 3 + i].abs() * (hi[w] - lo[w]) / 2;
        along += axes[w * 3 + i] * (at[w] - (lo[w] + hi[w]) / 2);
      }
      size.add(inHalf[i] * math.min(1, half[i] / reach) * 0.8);
      final k = (along / reach).clamp(-1.0, 1.0) * 0.6 * inHalf[i];
      for (var w = 0; w < 3; w++) {
        place[w] += inAxes[w * 3 + i] * k;
      }
    }
    return (place, size);
  }

  final _Part a, b;
  final int seed;
  final bool wholeA, wholeB;

  /// How far it is pulled out of its case at the beginning and at the end.
  final _V? pullA, pullB;

  /// How far it is turned while it goes into another part or comes out.
  final double peel;

  /// From the axes of the piece to those of [b].
  late _V turn;
  late _V _halfA, _halfB, _qa, _qb;
  late final _V start, end;

  /// Sizes change by factors, so thin things stay thin for long. What comes
  /// out of another part has its size early, or it would be a crumb for as
  /// long, and what goes into one is small before that one is.
  double _half(int i, double s) {
    if (!wholeA) {
      return _mixd(_halfA[i], _halfB[i], 1 - math.pow(1 - s, 2.2).toDouble());
    }
    final k = wholeB ? s : 1 - math.pow(1 - s, 1.7);
    return _halfA[i] * math.pow(_halfB[i] / _halfA[i], k).toDouble();
  }

  /// How tall it is at [s], as a box around it.
  double tall(double s) {
    final axes = _matrix(_slerp(_qa, _qb, s));
    var h = 0.0;
    for (var i = 0; i < 3; i++) {
      h += axes[3 + i].abs() * _half(i, s);
    }
    return h;
  }

  /// The middle of its upper end at [s], without what a drawer slides.
  _V tip(double s) {
    final axes = _matrix(_slerp(_qa, _qb, s));
    final half = [for (var i = 0; i < 3; i++) _half(i, s)];
    // The end that is up need not be the same one at the end of the way.
    _V upper(_V q) {
      final m = _matrix(q);
      var up = 0;
      for (var i = 1; i < 3; i++) {
        if (m[3 + i].abs() > m[3 + up].abs()) up = i;
      }
      final k = m[3 + up].sign * half[up];
      return [for (var w = 0; w < 3; w++) axes[w * 3 + up] * k];
    }

    final p = upper(_qa), q = upper(_qb);
    return [
      for (var w = 0; w < 3; w++)
        _mixd(start[w] - (pullA?[w] ?? 0), end[w] - (pullB?[w] ?? 0), s) +
            _mixd(p[w], q[w], s),
    ];
  }

  /// Where its middle is at [s] of its way, its half sizes and its axes.
  (_V, _V, _V) pose(double s, double slid, _V by, double lift, double out) {
    final half = [for (var i = 0; i < 3; i++) _half(i, s)];
    final p = [for (var i = 0; i < 3; i++) _mixd(start[i], end[i], s) + by[i]];
    for (final (pull, k) in [(pullA, s - slid), (pullB, slid - s)]) {
      if (pull == null) continue;
      p[0] += pull[0] * k;
      p[2] += pull[2] * k;
    }
    final loose = math.sin(math.pi * s);
    p[1] += lift * loose;
    p[2] += out * loose;
    final axes = _matrix(_slerp(_qa, _qb, s));
    if (peel > 0 && wholeA != wholeB) _peel(p, half, axes, s);
    return (p, half, axes);
  }

  /// A flat piece that sinks into a flat face, and lies along it, is gone all
  /// at once. Turned a little it goes in from one end to the other. A piece
  /// that stands upright opens like a door for that: one end stays where it is.
  void _peel(_V p, _V half, _V axes, double s) {
    final flat = wholeA ? _halfA : _halfB;
    var thin = 0, long = 0;
    for (var i = 1; i < 3; i++) {
      if (flat[i] < flat[thin]) thin = i;
      if (flat[i] > flat[long]) long = i;
    }
    if (thin == long) return;
    final angle = peel * _ease(0, 0.12, wholeA ? s : 1 - s);
    final c = math.cos(angle), k = math.sin(angle);
    final out = [for (var w = 0; w < 3; w++) axes[w * 3 + thin]];
    var side = 0.0;
    for (var w = 0; w < 3; w++) {
      side += out[w] * (start[w] - end[w]) * (wholeA ? 1 : -1);
    }
    final door = out[1].abs() < 0.5 ? side.sign * k * half[long] : 0.0;
    for (var w = 0; w < 3; w++) {
      final u = axes[w * 3 + long], v = out[w];
      p[w] += v * door;
      axes[w * 3 + long] = u * c + v * k;
      axes[w * 3 + thin] = v * c - u * k;
    }
  }

  /// The piece at [s] of its way, moved by [by]. [slid] is how far
  /// the drawer has gone, and [glowA] and [glowB] what is left of the lights
  /// painted on both parts. Null once it has gone into another one.
  ///
  /// Some parts cast no shadow. Between one of them and another part, [dice]
  /// decides, a number from 0 to 1 that differs from moment to moment, so the
  /// shadow of a frame comes little by little.
  Placed? at(
    double s,
    double slid,
    _V by,
    double lift,
    double out,
    double glowA,
    double glowB,
    double dice,
  ) {
    final b = this.b, a = this.a, m = turn;
    final rests = _long(by) < 1e-6;
    if (s <= 0 && slid <= 0) {
      if (!wholeA) return null;
      if (glowA >= 1 && rests) return a.shape;
    }
    if (s >= 1 && (pullB == null || slid >= 1)) {
      if (!wholeB) return null;
      if (glowB >= 1 && rests) return b.shape;
    }
    final (p, half, axes) = pose(s, slid, by, lift, out);
    final rot = Rot.of(
      Float64List.fromList([
        for (var i = 0; i < 3; i++)
          for (var j = 0; j < 3; j++) axes[j * 3 + i],
      ]),
    );
    final x = plinthX + p[0], y = plinthTop + p[1], z = plinthZ + p[2];

    final sa = Surf(), sb = Surf();
    void tex(double lx, double ly, double lz, int f, Surf o) {
      final u = lx / half[0], v = ly / half[1], w = lz / half[2];
      // The new stuff runs over the piece from one end, like ink in paper.
      final n =
          0.8 * (u + 1) / 2 + 0.2 * noise(lx * 40 + seed, ly * 40, lz * 40);
      final k = _ease(0, 1, (s - 0.14 - 0.42 * n) / 0.26);
      if (k < 1) {
        a.paint(u, v, w, sa);
        final g = wholeA ? glowA : 0.0;
        sa.glow(sa.er * g, sa.eg * g, sa.eb * g);
      }
      if (k > 0) {
        b.paint(
          m[0] * u + m[1] * v + m[2] * w,
          m[3] * u + m[4] * v + m[5] * w,
          m[6] * u + m[7] * v + m[8] * w,
          sb,
        );
        final g = wholeB ? glowB : 0.0;
        sb.glow(sb.er * g, sb.eg * g, sb.eb * g);
      }
      if (k <= 0) {
        o
          ..rgb(sa.r, sa.g, sa.b)
          ..shine(sa.rough, spec: sa.spec, metal: sa.metal)
          ..glow(sa.er, sa.eg, sa.eb);
      } else if (k >= 1) {
        o
          ..rgb(sb.r, sb.g, sb.b)
          ..shine(sb.rough, spec: sb.spec, metal: sb.metal)
          ..glow(sb.er, sb.eg, sb.eb);
      } else {
        o
          ..rgb(
            _mixd(sa.r, sb.r, k),
            _mixd(sa.g, sb.g, k),
            _mixd(sa.b, sb.b, k),
          )
          ..shine(
            _mixd(sa.rough, sb.rough, k),
            spec: _mixd(sa.spec, sb.spec, k),
            metal: _mixd(sa.metal, sb.metal, k),
          )
          ..glow(
            _mixd(sa.er, sb.er, k),
            _mixd(sa.eg, sb.eg, k),
            _mixd(sa.eb, sb.eb, k),
          );
      }
    }

    final Placed shape;
    final fa = a.unit, fb = b.unit;
    if (a.kind == _Kind.box && b.kind == _Kind.box) {
      // The parts bring their worn edges with them.
      shape = Box(tex, x, y, z, half[0], half[1], half[2], rot: rot, wear: 0);
    } else {
      shape = _Blend(
        tex,
        x,
        y,
        z,
        half,
        s <= 0 ? fa : _Between(fa, fb, m, s),
        rot: rot,
      );
    }
    shape.relief = _mixd(a.shape.relief, b.shape.relief, s);
    shape.castsShadow = (dice < _ease(0.25, 0.75, s) ? b : a).shape.castsShadow;
    Mixed.of[shape] = Mixed(
      a,
      b,
      m,
      half,
      s,
      seed,
      wholeA ? glowA : 0,
      wholeB ? glowB : 0,
    );
    return shape;
  }
}

/// The pieces of one [Move].
class _Thing {
  _Thing(this.move, this.pieces)
    : _own = [
        for (final p in pieces)
          if (p.wholeA && p.wholeB) p,
      ];

  final Move move;
  final List<_Piece> pieces;

  /// Pieces that are something at both ends.
  final List<_Piece> _own;

  /// Something stands on it, or it stands on something.
  bool stands = false;

  /// Where the next thing stands on it.
  _V tip(double s) => (_own.isEmpty ? pieces : _own).first.tip(s);

  /// How far it would sink into what is below it. A part that turns on its
  /// way is taller in between than at both ends.
  double sunk(double s) {
    if (!stands || s <= 0 || s >= 1 || _own.isEmpty) return 0;
    final x = s * _steps, i = math.min(x.floor(), _steps - 1), f = x - i;
    final a = _depth(i - 1), b = _depth(i), c = _depth(i + 1);
    final d = _depth(i + 2);
    // A curve through all points, whose slope does not jump at any of them.
    return b +
        f *
            0.5 *
            (c -
                a +
                f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a)));
  }

  static const int _steps = 64;

  /// Beyond both ends the curve goes on as its own mirror image, so it leaves
  /// them as straight as it comes.
  double _depth(int i) => i < 0
      ? -_depths[-i]
      : i > _steps
      ? -_depths[2 * _steps - i]
      : _depths[i];

  /// Which corner is the lowest changes from one moment to the next, and with
  /// it the speed. All that stands on this would feel the jolt, so it is
  /// rounded off.
  late List<double> _depths = () {
    double low(double s) => [
      for (final p in _own) _mixd(p.start[1], p.end[1], s) - p.tall(s),
    ].reduce(math.min);
    final a = low(0), b = low(1);
    _depths = [
      for (var i = 0; i <= _steps; i++)
        low(i / _steps) - _mixd(a, b, i / _steps),
    ];
    for (var pass = 0; pass < 24; pass++) {
      _depths = [
        for (var i = 0; i <= _steps; i++)
          (_depth(i - 1) + 2 * _depth(i) + _depth(i + 1)) / 4,
      ];
    }
    return _depths;
  }();
}

/// A surface between two others, marched in the cube both of them fill.
class _Blend extends Placed {
  _Blend(
    Tex tex,
    double cx,
    double cy,
    double cz,
    this.half,
    this.f, {
    required Rot rot,
  }) : super(
         tex,
         cx,
         cy,
         cz,
         rot,
         math.sqrt(half.fold<double>(0, (n, v) => n + v * v)) * 1.01,
       );

  final _V half;
  final _Unit f;

  @override
  void local(
    double ox,
    double oy,
    double oz,
    double dx,
    double dy,
    double dz,
    Hit h,
  ) {
    final hx = half[0], hy = half[1], hz = half[2];
    final ux = ox / hx, uy = oy / hy, uz = oz / hz;
    final vx = dx / hx, vy = dy / hy, vz = dz / hz;
    var tn = 1e-4, tf = h.t, side = -1;
    for (var i = 0; i < 3; i++) {
      final o = i == 0 ? ux : (i == 1 ? uy : uz);
      final d = i == 0 ? vx : (i == 1 ? vy : vz);
      if (d.abs() < 1e-9) {
        if (o.abs() > 1.01) return;
        continue;
      }
      final a = (-1.01 - o) / d, b = (1.01 - o) / d;
      if (math.min(a, b) > tn) {
        tn = math.min(a, b);
        side = i;
      }
      tf = math.min(tf, math.max(a, b));
      if (tn > tf) return;
    }
    final speed = math.sqrt(vx * vx + vy * vy + vz * vz);
    var t = tn;
    final f = this.f;
    final first = f.at(ux + vx * t, uy + vy * t, uz + vz * t);
    if (side >= 0 && first < 0) {
      // It fills the cube up to this side, which is its surface then.
      double n(int i, double d) => i != side ? 0 : (d > 0 ? -1 : 1);
      final x = ox + dx * t, y = oy + dy * t, z = oz + dz * t;
      put(h, t, x, y, z, n(0, vx), n(1, vy), n(2, vz), 0);
      return;
    }
    final sign = first < 0 ? -1.0 : 1.0;
    for (var i = 0; i < 90 && t < tf; i++) {
      final x = ux + vx * t, y = uy + vy * t, z = uz + vz * t;
      final d = (i == 0 ? first : f.at(x, y, z)) * sign;
      if (d < 1.5e-3 && t > 2e-3) {
        if (h.shadow) {
          h.shape = this;
          return;
        }
        // As wide as the edges of the plates are round.
        final e = math.min(0.010, 0.4 * math.min(hx, math.min(hy, hz)));
        final ex = math.max(2e-3, e / hx),
            ey = math.max(2e-3, e / hy),
            ez = math.max(2e-3, e / hz);
        var nx = (f.at(x + ex, y, z) - f.at(x - ex, y, z)) / (ex * hx);
        var ny = (f.at(x, y + ey, z) - f.at(x, y - ey, z)) / (ey * hy);
        var nz = (f.at(x, y, z + ez) - f.at(x, y, z - ez)) / (ez * hz);
        final l = math.sqrt(nx * nx + ny * ny + nz * nz) + 1e-12;
        nx = nx / l * sign;
        ny = ny / l * sign;
        nz = nz / l * sign;
        put(h, t, x * hx, y * hy, z * hz, nx, ny, nz, 0);
        return;
      }
      t += math.max(d * 0.9, 2e-3) / speed;
    }
  }
}

Look _between(Look a, Look b, double t) {
  _V mix(_V p, _V q) => [for (var i = 0; i < 3; i++) _mixd(p[i], q[i], t)];
  return Look(
    sunDir: a.sunDir,
    sun: mix(a.sun, b.sun),
    sunSoft: a.sunSoft,
    sky: mix(a.sky, b.sky),
    ambient: mix(a.ambient, b.ambient),
    spotFrom: a.spotFrom,
    spotAt: a.spotAt,
    spot: mix(a.spot, b.spot),
    spotCos: _mixd(a.spotCos, b.spotCos, t),
    spotEdge: _mixd(a.spotEdge, b.spotEdge, t),
    hour: Hour.lerp(a.hour, b.hour, t),
    pane: _mixd(a.pane, b.pane, t),
    spotSize: _mixd(a.spotSize, b.spotSize, t),
    fall: _mixd(a.fall, b.fall, t),
  );
}

/// How far the light of the second plate has come at [t]. The app fades the
/// rest of the room by the same curve.
double lightAt(double t) => _ease(0.1, 0.9, t);

/// The light of an object, where it burns.
class _Lamp {
  _Lamp(
    this.c,
    this.u,
    this.v,
    this.n,
    this.power, [
    this.gain = 1,
    this.mouth = 0,
  ]);

  factory _Lamp.of(String name, List<RectLight> rects) {
    final r = rects.last;
    _V scaled(_V v, double to) {
      final l = math.sqrt(v.fold<double>(0, (n, x) => n + x * x));
      return [for (final x in v) x / l * to];
    }

    return switch (name) {
      // Two panes of one lantern: the light comes out in front of it.
      'practice' => _Lamp(
        [
          for (var i = 0; i < 3; i++)
            (r.c[i] + rects.first.c[i]) / 2 + const [0.03, 0.0, 0.115][i],
        ],
        const [0.055, 0, 0],
        const [0, 0.05, 0],
        const [0, 0, 1],
        r.power,
        3.3,
      ),
      // The bulb, just below the mouth of the shade.
      'mentor' => _Lamp(
        [for (var i = 0; i < 3; i++) r.c[i] + r.n[i] * 0.05],
        scaled(r.u, 0.06),
        scaled(r.v, 0.06),
        r.n,
        r.power,
        _long(r.u) * _long(r.v) / 0.0036,
        0.34,
      ),
      _ => _Lamp(r.c, r.u, r.v, r.n, r.power),
    };
  }

  /// The part it burns in.
  static int partOf(String name) => switch (name) {
    'home' => 10,
    'subjects' => 34,
    'focus' => 13,
    _ => 7,
  };

  final _V c, u, v, n;
  final Lin power;

  /// How much more it shines than a pane of this size would.
  final double gain;

  /// How far out in front of it the light passes. A shade has one way in.
  final double mouth;
}

double _long(_V v) => math.sqrt(v.fold<double>(0, (n, x) => n + x * x));

/// Everything between two plates.
class Morph {
  Morph(String from, String to, this.day)
    : _from = buildScene(from, day),
      _to = buildScene(to, day),
      moves = _movesOf(from, to) {
    final shapesA = flat(props(from, day, cut: true).shapes).toList(),
        shapesB = flat(props(to, day, cut: true).shapes).toList();
    final a = [
      for (final s in shapesA)
        if (s is! Glass) _partOf(s),
    ];
    final b = [
      for (final s in shapesB)
        if (s is! Glass) _partOf(s),
    ];
    parts = [...a, ...b];
    var seed = 1;
    final seenA = <int>{}, seenB = <int>{};
    (_V, _V) box(Iterable<_Part> parts) {
      final lo = [1e9, 1e9, 1e9], hi = [-1e9, -1e9, -1e9];
      for (final p in parts) {
        for (var w = 0; w < 3; w++) {
          var h = 0.0;
          for (var i = 0; i < 3; i++) {
            h += p.axes[w * 3 + i].abs() * p.half[i];
          }
          lo[w] = math.min(lo[w], p.at[w] - h);
          hi[w] = math.max(hi[w], p.at[w] + h);
        }
      }
      return (lo, hi);
    }

    _things = [
      for (final move in moves.list)
        _Thing(move, [
          for (final (i, j) in move.parts)
            _Piece(
              a[i],
              b[j],
              seed++,
              wholeA: seenA.add(i),
              wholeB: seenB.add(j),
              peel: move.peel,
              pullA: from == 'subjects' ? drawerPull(i) : null,
              pullB: to == 'subjects' ? drawerPull(j) : null,
              boxA: box([
                for (final (p, q) in move.parts)
                  if (q == j) a[p],
              ]),
              boxB: box([
                for (final (p, q) in move.parts)
                  if (p == i) b[q],
              ]),
            ),
        ]),
    ];
    for (final thing in _things) {
      final on = thing.move.on;
      if (on != null) thing.stands = _things[on].stands = true;
    }
    if (seenA.length != a.length || seenB.length != b.length) {
      throw StateError(
        '$from-$to forgets '
        '${[for (var i = 0; i < a.length; i++)
          if (!seenA.contains(i)) i]} '
        'and ${[for (var j = 0; j < b.length; j++)
          if (!seenB.contains(j)) j]}',
      );
    }
    _glassFrom = shapesA.whereType<Glass>().toList();
    _glassTo = shapesB.whereType<Glass>().toList();
    _litA = a[_Lamp.partOf(from)];
    _litB = b[_Lamp.partOf(to)];
    if (!day) {
      _lampFrom = _Lamp.of(from, _from.rects);
      _lampTo = _Lamp.of(to, _to.rects);
    }
    var end = 0.0;
    for (final m in moves.list) {
      end = math.max(end, math.max(m.to, m.glide?.$2 ?? 0));
    }
    _span = math.max(end, math.max(moves.light.$2, moves.glass?.$2 ?? 0));
  }

  static Moves _movesOf(String from, String to) =>
      allMoves[(from, to)] ?? (throw ArgumentError('$from-$to'));

  final bool day;
  final Moves moves;
  final Scene _from, _to;

  /// Every part of both objects.
  late final List<PartFacts> parts;
  late final List<_Thing> _things;
  late final List<Glass> _glassFrom, _glassTo;
  late final _Lamp _lampFrom, _lampTo;
  late final _Part _litA, _litB;
  late final double _span;

  /// Things begin at once and are done a little before the film is.
  static const double done = 0.985;

  /// Glass that is filled in from below.
  Glass _risen(Glass g, double k) {
    final top = _mixd(-1.02, 1.02, k) * g.radius;
    return Glass(
      g.cx,
      g.cy,
      g.cz,
      g.radius,
      (x, y, z) => math.max(g.sdf(x, y, z), y - top),
      top: top,
    );
  }

  /// How far everything is, and where that carries what stands on it.
  (List<double>, List<_V>) _stateAt(double now) {
    final by = <_V>[], way = <double>[];
    for (final thing in _things) {
      final s = _heavy(thing.move.from, thing.move.to, now);
      final d = [0.0, -thing.sunk(s), 0.0];
      if (thing.move.on case final on?) {
        final below = _things[on];
        final here = below.tip(way[on]), p = below.tip(0), q = below.tip(1);
        for (var w = 0; w < 3; w++) {
          d[w] += here[w] + by[on][w] - _mixd(p[w], q[w], s);
        }
      }
      way.add(s);
      by.add(d);
    }
    return (way, by);
  }

  /// The corners of every part that is something at both ends, on the plate,
  /// as x and y in fractions of it. One list for each thing. For measuring how
  /// smooth the way is.
  List<List<_V>> corners(double t, double aspect) {
    final now = t.clamp(0.0, 1.0) / done * _span;
    final (way, by) = _stateAt(now);
    return [
      for (final (i, thing) in _things.indexed)
        [
          for (final p in thing._own)
            for (final (x, y, z) in const [(-1, -1, 1), (1, 1, 1), (1, -1, -1)])
              () {
                final move = thing.move, glide = move.glide;
                final (at, half, axes) = p.pose(
                  way[i],
                  glide == null || p.pullA == null && p.pullB == null
                      ? way[i]
                      : _heavy(glide.$1, glide.$2, now),
                  by[i],
                  move.lift,
                  move.out,
                );
                final c = [x * half[0], y * half[1], z * half[2]];
                double w(int r) =>
                    axes[r * 3] * c[0] +
                    axes[r * 3 + 1] * c[1] +
                    axes[r * 3 + 2] * c[2];
                return Camera.project(
                  plinthX + at[0] + w(0),
                  plinthTop + at[1] + w(1),
                  plinthZ + at[2] + w(2),
                  aspect,
                );
              }(),
        ],
    ];
  }

  /// The scene at [t], from 0 to 1. See [_Piece.at] for [dice].
  Scene at(double t, {double dice = 0.5}) {
    if (t <= 0) return _from;
    if (t >= 1) return _to;
    final now = t / done * _span;
    final (l0, l1) = moves.light;
    final leaving = _ease(l0, l0 + 120, now),
        arriving = _ease(l1 - 110, l1 + 10, now);
    final (way, by) = _stateAt(now);
    RectLight dim(RectLight l, double k, _V by) => RectLight(
      [for (var w = 0; w < 3; w++) l.c[w] + by[w]],
      l.u,
      l.v,
      l.n,
      Lin.raw(l.power.r * k, l.power.g * k, l.power.b * k),
    );
    final shapes = <Shape>[], rects = <RectLight>[];
    var riseA = const [0.0, 0.0, 0.0], riseB = riseA;
    for (final (i, thing) in _things.indexed) {
      final move = thing.move, s = way[i], glide = move.glide;
      final slid = glide == null ? s : _heavy(glide.$1, glide.$2, now);
      for (final p in thing.pieces) {
        // A window is carried by its book before the light leaves it.
        if (p.wholeA && p.a == _litA) riseA = _way(p, s, by[i]);
        if (p.wholeB && p.b == _litB) riseB = _way(p, s, by[i], back: true);
        final shape = p.at(
          s,
          p.pullA == null && p.pullB == null ? s : slid,
          by[i],
          move.lift,
          move.out,
          1 - leaving,
          arriving,
          dice,
        );
        if (shape != null) shapes.add(shape);
      }
    }
    if (!day) {
      if (leaving < 1) {
        rects.addAll([for (final l in _from.rects) dim(l, 1 - leaving, riseA)]);
      }
      if (arriving > 0) {
        rects.addAll([for (final l in _to.rects) dim(l, arriving, riseB)]);
      }
      final burning = math.min(leaving, 1 - arriving);
      if (burning > 0.01) {
        final s = _ease(l0 + 20, l1, now);
        final (pane, lights) = _carried(s, burning, riseA, riseB);
        shapes.add(pane);
        rects.addAll(lights);
      }
    }
    final glassA = _glassFrom.isEmpty || moves.glass == null
        ? 1.0
        : 1 - _ease(moves.glass!.$1, moves.glass!.$2, now);
    final glassB = moves.glass == null
        ? 1.0
        : _ease(moves.glass!.$1, moves.glass!.$2, now);
    return Scene(_between(_from.look, _to.look, lightAt(t)), [
      ...room(),
      ...plinth(),
      Group(shapes, plinthX, plinthTop + 0.7, plinthZ, 1.5),
      for (final g in _glassFrom)
        if (glassA > 0.01) _risen(g, glassA),
      for (final g in _glassTo)
        if (glassB > 0.01) glassB >= 1 ? g : _risen(g, glassB),
    ], rects);
  }

  /// How far a piece is from where it began, or from where it will end.
  static _V _way(_Piece p, double s, _V by, {bool back = false}) => [
    for (var w = 0; w < 3; w++)
      _mixd(p.start[w], p.end[w], s) + by[w] - (back ? p.end : p.start)[w],
  ];

  /// The light on its way: a small pane, and what falls from both its sides.
  (Shape, List<RectLight>) _carried(
    double s,
    double burning,
    _V riseA,
    _V riseB,
  ) {
    final a = _lampFrom, b = _lampTo;
    double size(_V p, _V q) =>
        _long(p) * math.pow(_long(q) / _long(p), s).toDouble() +
        0.018 * math.sin(math.pi * s);
    final hu = size(a.u, b.u), hv = size(a.v, b.v);
    final loose = math.sin(math.pi * s);
    final c = [
      for (var i = 0; i < 3; i++)
        _mixd(a.c[i] + riseA[i], b.c[i] + riseB[i], s),
    ];
    c[1] += 0.10 * loose;
    c[2] += moves.arc * loose * loose + 0.006;
    final off = a.mouth * 4 * s * (1 - s) * (1 - s),
        on = b.mouth * 4 * s * s * (1 - s);
    for (var i = 0; i < 3; i++) {
      c[i] += a.n[i] * off + b.n[i] * on;
    }
    _V unit(_V v) {
      final l = _long(v);
      return [for (final x in v) x / l];
    }

    _V frame(_Lamp l) {
      final x = unit(l.u), z = unit(l.n);
      final y = [
        z[1] * x[2] - z[2] * x[1],
        z[2] * x[0] - z[0] * x[2],
        z[0] * x[1] - z[1] * x[0],
      ];
      return [x[0], y[0], z[0], x[1], y[1], z[1], x[2], y[2], z[2]];
    }

    final axes = _matrix(_slerp(_quat(frame(a)), _quat(frame(b)), s));
    _V column(int i, double k) => [
      for (var r = 0; r < 3; r++) axes[r * 3 + i] * k,
    ];
    final glow = Lin(0xFFB860);
    final pane = Box(
      (x, y, z, f, o) {
        o.rgb(0.15, 0.10, 0.07);
        final u = x.abs() / hu, v = y.abs() / hv;
        final bar = u < 0.07 || v < 0.06 || u > 0.86 || v > 0.86;
        if (!bar && f >= 4) {
          final k = 3.4 * burning;
          o.glow(glow.r * k, glow.g * k, glow.b * k);
        }
      },
      c[0],
      c[1],
      c[2],
      hu,
      hv,
      0.011,
      rot: Rot.of(
        Float64List.fromList([
          for (var i = 0; i < 3; i++)
            for (var j = 0; j < 3; j++) axes[j * 3 + i],
        ]),
      ),
    )..castsShadow = false;
    // As much light as the lamps at both ends give, whatever its size.
    double flux(double Function(Lin) of) {
      final p = of(a.power) * a.gain * _long(a.u) * _long(a.v),
          q = of(b.power) * b.gain * _long(b.u) * _long(b.v);
      return p * math.pow(q / p, s).toDouble() / (hu * hv) * burning;
    }

    final power = Lin.raw(flux((l) => l.r), flux((l) => l.g), flux((l) => l.b));
    final n = column(2, 1);
    return (
      pane,
      [
        RectLight(c, column(0, hu), column(1, hv), n, power),
        RectLight(c, column(0, hu), column(1, hv), [
          for (final v in n) -v,
        ], power),
      ],
    );
  }
}
