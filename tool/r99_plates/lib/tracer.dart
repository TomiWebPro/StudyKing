// A small path tracer for the still lifes of the 1999 interface.
//
// One room, one window, one camera. Only the object on the plinth and the
// light change, so every plate shares the same skeleton.
import 'dart:math' as math;
import 'dart:typed_data';

import 'outside.dart';

class Rng {
  Rng(int seed) : _s = (seed * 0x9E3779B1 + 0x7F4A7C15) & 0x7FFFFFFF | 1;
  int _s;
  double next() {
    _s ^= (_s << 13) & 0xFFFFFFFF;
    _s ^= _s >> 17;
    _s ^= (_s << 5) & 0xFFFFFFFF;
    return (_s & 0xFFFFFF) / 0x1000000;
  }
}

class Hit {
  /// Looking for shadows only, which some shapes do not cast.
  bool shadow = false;

  double t = 1e30;
  double nx = 0, ny = 0, nz = 0;
  double lx = 0, ly = 0, lz = 0;
  int face = 0;
  Shape? shape;
}

class Surf {
  double r = 0.5, g = 0.5, b = 0.5;
  double er = 0, eg = 0, eb = 0;

  /// How dull it is, from 0 (a mirror) to 1, how much of the light it throws
  /// back unchanged when it is looked at straight, and whether it is a metal,
  /// which colours what it throws back.
  double rough = _dull, spec = 0.04, metal = 0;
  static const double _dull = 0.8;

  void rgb(double r, double g, double b) {
    this.r = r;
    this.g = g;
    this.b = b;
    er = eg = eb = 0;
    rough = _dull;
    spec = 0.04;
    metal = 0;
  }

  /// After [rgb], which makes it dull.
  void shine(double rough, {double spec = 0.04, double metal = 0}) {
    this.rough = rough;
    this.spec = spec;
    this.metal = metal;
  }

  void scale(double k) {
    r *= k;
    g *= k;
    b *= k;
  }

  void glow(double r, double g, double b) {
    er = r;
    eg = g;
    eb = b;
  }
}

typedef Tex = void Function(double x, double y, double z, int face, Surf out);

/// sRGB hex to a linear texture value.
class Lin {
  Lin(int hex)
    : r = _c((hex >> 16) & 255),
      g = _c((hex >> 8) & 255),
      b = _c(hex & 255);

  /// Linear values, which may exceed one for light.
  Lin.raw(this.r, this.g, this.b);
  final double r, g, b;
  static double _c(int v) {
    final x = v / 255;
    return x <= 0.04045
        ? x / 12.92
        : math.pow((x + 0.055) / 1.055, 2.4).toDouble();
  }
}

double _hash(int x, int y, int z) {
  var h = x * 374761393 + y * 668265263 + z * 2147483647 % 1000003;
  h = (h ^ (h >> 13)) * 1274126177;
  h = h ^ (h >> 16);
  return (h & 0xFFFF) / 0xFFFF;
}

/// [x] from 0 to 1.
@pragma('vm:prefer-inline')
double unit(double x) => x < 0 ? 0 : (x > 1 ? 1 : x);

double noise(double x, double y, double z) {
  final xi = x.floor(), yi = y.floor(), zi = z.floor();
  var fx = x - xi, fy = y - yi, fz = z - zi;
  fx = fx * fx * (3 - 2 * fx);
  fy = fy * fy * (3 - 2 * fy);
  fz = fz * fz * (3 - 2 * fz);
  double l(double a, double b, double t) => a + (b - a) * t;
  return l(
    l(
      l(_hash(xi, yi, zi), _hash(xi + 1, yi, zi), fx),
      l(_hash(xi, yi + 1, zi), _hash(xi + 1, yi + 1, zi), fx),
      fy,
    ),
    l(
      l(_hash(xi, yi, zi + 1), _hash(xi + 1, yi, zi + 1), fx),
      l(_hash(xi, yi + 1, zi + 1), _hash(xi + 1, yi + 1, zi + 1), fx),
      fy,
    ),
    fz,
  );
}

/// Broken stones: how deep inside of one a point is, from 0 at its edge, and a
/// number that belongs to that stone.
(double, double) stones(double x, double y, double z) {
  final xi = x.floor(), yi = y.floor(), zi = z.floor();
  final fx = x - xi, fy = y - yi, fz = z - zi;
  var near = 9.0, next = 9.0;
  var na = 0, nb = 0, nc = 0;
  // The nearest cells come first, and those too far off to matter are left out.
  for (var k = 0; k < 3; k++) {
    final oz = k == 0 ? 0 : 2 * k - 3, c = zi + oz;
    final wz = oz == 0 ? 0.0 : (oz < 0 ? fz : 1 - fz);
    if (wz * wz >= next) continue;
    for (var j = 0; j < 3; j++) {
      final oy = j == 0 ? 0 : 2 * j - 3, b = yi + oy;
      final wy = oy == 0 ? 0.0 : (oy < 0 ? fy : 1 - fy);
      final wide = wz * wz + wy * wy;
      if (wide >= next) continue;
      for (var i = 0; i < 3; i++) {
        final ox = i == 0 ? 0 : 2 * i - 3;
        final wx = ox == 0 ? 0.0 : (ox < 0 ? fx : 1 - fx);
        if (wide + wx * wx >= next) continue;
        final a = xi + ox;
        final dx = ox + _hash(a, b, c) - fx,
            dy = oy + _hash(a + 71, b, c) - fy,
            dz = oz + _hash(a, b + 37, c) - fz;
        final d = dx * dx + dy * dy + dz * dz;
        if (d < near) {
          next = near;
          near = d;
          na = a;
          nb = b;
          nc = c;
        } else if (d < next) {
          next = d;
        }
      }
    }
  }
  return (math.sqrt(next) - math.sqrt(near), _hash(na, nb, nc + 19));
}

double fbm(double x, double y, double z) =>
    noise(x, y, z) * 0.55 +
    noise(x * 2.1, y * 2.1, z * 2.1) * 0.28 +
    noise(x * 4.3, y * 4.3, z * 4.3) * 0.17;

abstract class Shape {
  Shape(this.tex);
  final Tex tex;
  bool castsShadow = true;

  /// How deep the grain of its texture is, in metres: what is dark lies lower.
  double relief = 0.0010;

  /// Mirror-like share of the surface (0 = plaster).
  double gloss = 0;
  void hit(
    double ox,
    double oy,
    double oz,
    double dx,
    double dy,
    double dz,
    Hit h,
  );
}

/// Rotation given as rows of a world-to-local matrix.
class Rot {
  Rot({double yaw = 0, double roll = 0, double pitch = 0}) {
    final cy = math.cos(yaw), sy = math.sin(yaw);
    final cr = math.cos(roll), sr = math.sin(roll);
    final cp = math.cos(pitch), sp = math.sin(pitch);
    // local -> world = Ry * Rx * Rz ; columns are the local axes.
    m = Float64List(9);
    final a = [
      cy * cr + sy * sp * sr, -cy * sr + sy * sp * cr, sy * cp, //
      cp * sr, cp * cr, -sp,
      -sy * cr + cy * sp * sr, sy * sr + cy * sp * cr, cy * cp,
    ];
    for (var i = 0; i < 3; i++) {
      for (var j = 0; j < 3; j++) {
        m[i * 3 + j] = a[j * 3 + i];
      }
    }
  }

  /// From the rows of the matrix itself.
  Rot.of(this.m);
  late final Float64List m;

  List<double> toWorld(double x, double y, double z) => [
    m[0] * x + m[3] * y + m[6] * z,
    m[1] * x + m[4] * y + m[7] * z,
    m[2] * x + m[5] * y + m[8] * z,
  ];
}

abstract class Placed extends Shape {
  Placed(super.tex, this.cx, this.cy, this.cz, this.rot, this.radius);
  final double cx, cy, cz, radius;
  final Rot rot;

  void local(
    double ox,
    double oy,
    double oz,
    double dx,
    double dy,
    double dz,
    Hit h,
  );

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
    final px = ox - cx, py = oy - cy, pz = oz - cz;
    final b = px * dx + py * dy + pz * dz;
    final c = px * px + py * py + pz * pz - radius * radius;
    if (c > 0 && b > 0) return;
    if (b * b - c < 0) return;
    turned(px, py, pz, dx, dy, dz, h);
  }

  /// The same for a ray that is known to meet the sphere around it, from a
  /// point relative to its middle.
  void turned(
    double px,
    double py,
    double pz,
    double dx,
    double dy,
    double dz,
    Hit h,
  ) {
    final m = rot.m;
    local(
      m[0] * px + m[1] * py + m[2] * pz,
      m[3] * px + m[4] * py + m[5] * pz,
      m[6] * px + m[7] * py + m[8] * pz,
      m[0] * dx + m[1] * dy + m[2] * dz,
      m[3] * dx + m[4] * dy + m[5] * dz,
      m[6] * dx + m[7] * dy + m[8] * dz,
      h,
    );
  }

  void put(
    Hit h,
    double t,
    double x,
    double y,
    double z,
    double nx,
    double ny,
    double nz,
    int face,
  ) {
    if (h.shadow) {
      h.shape = this;
      return;
    }
    final m = rot.m;
    h
      ..t = t
      ..lx = x
      ..ly = y
      ..lz = z
      ..nx = m[0] * nx + m[3] * ny + m[6] * nz
      ..ny = m[1] * nx + m[4] * ny + m[7] * nz
      ..nz = m[2] * nx + m[5] * ny + m[8] * nz
      ..face = face
      ..shape = this;
  }
}

/// How far an edge is rounded whose thing is [half] thick at most. Only the
/// light sees it: nothing that is made has an edge without a gleam.
double _edge(double half) => math.min(0.010, half * 0.4);

/// Edges are where hands have been: the colour is rubbed off there.
Tex _worn(Tex tex, double hx, double hy, double hz, double wear) {
  if (wear <= 0 || math.min(hx, math.min(hy, hz)) < 0.004) return tex;
  return (x, y, z, f, o) {
    tex(x, y, z, f, o);
    if (o.er + o.eg + o.eb > 0) return;
    final dx = f < 2 ? 1.0 : hx - x.abs(),
        dy = f == 2 || f == 3 ? 1.0 : hy - y.abs(),
        dz = f > 3 ? 1.0 : hz - z.abs();
    final d = math.min(dx, math.min(dy, dz));
    if (d > 0.022) return;
    final n = fbm(x * 31 + hx * 90, y * 31 + 7, z * 31 + hz * 50);
    final reach = 0.0035 + 0.036 * math.max(0, n - 0.46);
    if (d > reach) return;
    final t = 1 - d / reach, k = wear * t * (0.45 + 0.55 * t);
    final l = 0.3 * o.r + 0.59 * o.g + 0.11 * o.b;
    o
      ..r += (o.r * 0.9 + l * 0.55 + 0.035 - o.r) * k
      ..g += (o.g * 0.9 + l * 0.55 + 0.031 - o.g) * k
      ..b += (o.b * 0.9 + l * 0.55 + 0.025 - o.b) * k
      ..rough += (0.62 - o.rough) * k * 0.5;
  };
}

class Box extends Placed {
  Box(
    Tex tex,
    double cx,
    double cy,
    double cz,
    this.hx,
    this.hy,
    this.hz, {
    Rot? rot,
    double wear = 0.75,
    this.sharp = false,
  }) : super(
         _worn(tex, hx, hy, hz, wear),
         cx,
         cy,
         cz,
         rot ?? Rot(),
         math.sqrt(hx * hx + hy * hy + hz * hz) + 1e-4,
       );
  final double hx, hy, hz;

  /// One of many that make up a longer thing: its ends are no edges.
  final bool sharp;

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
    // Long things along the floor have a sphere around them that is of no use.
    if (hx > 4 && dy >= 0 && oy > cy + hy + hz) return;
    super.hit(ox, oy, oz, dx, dy, dz, h);
  }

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
    var tn = -1e30, tf = 1e30;
    var axis = 0;
    var fAxis = 0;
    for (var i = 0; i < 3; i++) {
      final o = i == 0 ? ox : (i == 1 ? oy : oz);
      final d = i == 0 ? dx : (i == 1 ? dy : dz);
      final e = i == 0 ? hx : (i == 1 ? hy : hz);
      if (d.abs() < 1e-9) {
        if (o.abs() > e) return;
        continue;
      }
      var a = (-e - o) / d, b = (e - o) / d;
      if (a > b) {
        final s = a;
        a = b;
        b = s;
      }
      if (a > tn) {
        tn = a;
        axis = i;
      }
      if (b < tf) {
        tf = b;
        fAxis = i;
      }
      if (tn > tf) return;
    }
    var t = tn, ax = axis;
    var inside = false;
    if (t < 1e-5) {
      t = tf;
      ax = fAxis;
      inside = true;
    }
    if (t < 1e-5 || t >= h.t) return;
    final x = ox + dx * t, y = oy + dy * t, z = oz + dz * t;
    final s = (ax == 0 ? dx : (ax == 1 ? dy : dz)) > 0 ? -1.0 : 1.0;
    final out = inside ? -s : s;
    var nx = ax == 0 ? s : 0.0, ny = ax == 1 ? s : 0.0, nz = ax == 2 ? s : 0.0;
    if (!inside && !sharp && !h.shadow) {
      // Towards an edge the face turns to the one beyond it.
      final e = _edge(math.min(hx, math.min(hy, hz)));
      final qx = (e - hx + x.abs()) / e,
          qy = (e - hy + y.abs()) / e,
          qz = (e - hz + z.abs()) / e;
      if (ax != 0 && qx > 0) nx = x.sign * qx;
      if (ax != 1 && qy > 0) ny = y.sign * qy;
      if (ax != 2 && qz > 0) nz = z.sign * qz;
      final l = math.sqrt(nx * nx + ny * ny + nz * nz);
      nx /= l;
      ny /= l;
      nz /= l;
    }
    put(h, t, x, y, z, nx, ny, nz, ax * 2 + (out > 0 ? 0 : 1));
  }
}

/// Solid of revolution around the local y axis, r(y) linear between two radii.
class Frustum extends Placed {
  Frustum(
    Tex tex,
    double cx,
    double cy,
    double cz,
    this.h2,
    this.r0,
    this.r1, {
    Rot? rot,
  }) : super(
         tex,
         cx,
         cy,
         cz,
         rot ?? Rot(),
         math.sqrt(h2 * h2 + math.max(r0, r1) * math.max(r0, r1)) + 1e-4,
       );

  /// Half height, bottom radius, top radius.
  final double h2, r0, r1;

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
    final k = (r1 - r0) / (2 * h2);
    final m = (r0 + r1) / 2;
    final ro = m + k * oy;
    final a = dx * dx + dz * dz - k * k * dy * dy;
    final b = ox * dx + oz * dz - k * dy * ro;
    final c = ox * ox + oz * oz - ro * ro;
    final disc = b * b - a * c;
    if (disc > 0 && a.abs() > 1e-9) {
      final q = math.sqrt(disc);
      for (var i = 0; i < 2; i++) {
        final t = (-b + (i == 0 ? -q : q)) / a;
        if (t < 1e-5 || t >= h.t) continue;
        final y = oy + dy * t;
        if (y.abs() > h2 || m + k * y < 0) continue;
        final x = ox + dx * t, z = oz + dz * t;
        final l = math.sqrt(x * x + z * z);
        if (l < 1e-9) continue;
        var nx = x / l, ny = -k, nz = z / l;
        final e = _edge(math.min(h2, math.max(r0, r1)));
        final over = (e - h2 + y.abs()) / e;
        if (over > 0) ny += y.sign * over;
        final n = math.sqrt(nx * nx + ny * ny + nz * nz);
        nx /= n;
        ny /= n;
        nz /= n;
        if (nx * dx + ny * dy + nz * dz > 0) {
          nx = -nx;
          ny = -ny;
          nz = -nz;
        }
        put(h, t, x, y, z, nx, ny, nz, 0);
      }
    }
    if (dy.abs() > 1e-9) {
      for (var i = 0; i < 2; i++) {
        final cap = i == 0 ? h2 : -h2;
        final r = i == 0 ? r1 : r0;
        if (r <= 0) continue;
        final t = (cap - oy) / dy;
        if (t < 1e-5 || t >= h.t) continue;
        final x = ox + dx * t, z = oz + dz * t;
        final q = math.sqrt(x * x + z * z);
        if (q > r) continue;
        final e = _edge(math.min(h2, r));
        final over = math.max(0.0, (e - r + q) / e);
        final l = math.sqrt(1 + over * over) * math.max(q, 1e-9);
        put(
          h,
          t,
          x,
          cap,
          z,
          x * over / l,
          (dy > 0 ? -1 : 1) * q.clamp(1e-9, 1e9) / l,
          z * over / l,
          i + 1,
        );
      }
    }
  }
}

class Ball extends Placed {
  Ball(Tex tex, double cx, double cy, double cz, this.r, {Rot? rot})
    : super(tex, cx, cy, cz, rot ?? Rot(), r + 1e-4);
  final double r;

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
    final b = ox * dx + oy * dy + oz * dz;
    final c = ox * ox + oy * oy + oz * oz - r * r;
    final disc = b * b - c;
    if (disc < 0) return;
    final q = math.sqrt(disc);
    var t = -b - q;
    var s = 1.0;
    if (t < 1e-5) {
      t = -b + q;
      s = -1;
    }
    if (t < 1e-5 || t >= h.t) return;
    final x = ox + dx * t, y = oy + dy * t, z = oz + dz * t;
    put(h, t, x, y, z, s * x / r, s * y / r, s * z / r, 0);
  }
}

/// Convex solid from half spaces n.x <= d in local space.
class Convex extends Placed {
  Convex(
    Tex tex,
    double cx,
    double cy,
    double cz,
    double radius,
    List<List<double>> planes, {
    Rot? rot,
  }) : _p = Float64List.fromList([for (final p in planes) ..._unit(p)]),
       super(tex, cx, cy, cz, rot ?? Rot(), radius);
  final Float64List _p;

  /// Its faces, four numbers each: which way they look and how far out.
  Float64List get planes => _p;

  /// How far a local point is outside the nearest face.
  double distance(double x, double y, double z) {
    var d = -1e30;
    for (var i = 0; i < _p.length; i += 4) {
      d = math.max(d, _p[i] * x + _p[i + 1] * y + _p[i + 2] * z - _p[i + 3]);
    }
    return d;
  }

  static List<double> _unit(List<double> p) {
    final l = math.sqrt(p[0] * p[0] + p[1] * p[1] + p[2] * p[2]);
    return [p[0] / l, p[1] / l, p[2] / l, p[3] / l];
  }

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
    var tn = -1e30, tf = 1e30;
    var face = 0, fFace = 0;
    for (var i = 0; i < _p.length; i += 4) {
      final dn = _p[i] * dx + _p[i + 1] * dy + _p[i + 2] * dz;
      final on = _p[i + 3] - (_p[i] * ox + _p[i + 1] * oy + _p[i + 2] * oz);
      if (dn.abs() < 1e-9) {
        if (on < 0) return;
        continue;
      }
      final t = on / dn;
      if (dn < 0) {
        if (t > tn) {
          tn = t;
          face = i;
        }
      } else if (t < tf) {
        tf = t;
        fFace = i;
      }
      if (tn > tf) return;
    }
    var t = tn, f = face;
    var s = 1.0;
    if (t < 1e-5) {
      t = tf;
      f = fFace;
      s = -1;
    }
    if (t < 1e-5 || t >= h.t) return;
    final x = ox + dx * t, y = oy + dy * t, z = oz + dz * t;
    var nx = _p[f], ny = _p[f + 1], nz = _p[f + 2];
    if (!h.shadow) {
      final e = _edge(radius * 0.1);
      final ax = nx, ay = ny, az = nz;
      for (var i = 0; i < _p.length; i += 4) {
        if (i == f) continue;
        final d = _p[i + 3] - _p[i] * x - _p[i + 1] * y - _p[i + 2] * z;
        if (d >= e || _p[i] * ax + _p[i + 1] * ay + _p[i + 2] * az > 0.95) {
          continue;
        }
        final k = 1 - d / e;
        nx += _p[i] * k;
        ny += _p[i + 1] * k;
        nz += _p[i + 2] * k;
      }
      final l = math.sqrt(nx * nx + ny * ny + nz * nz);
      nx /= l;
      ny /= l;
      nz /= l;
    }
    put(h, t, x, y, z, s * nx, s * ny, s * nz, f ~/ 4);
  }
}

/// Signed-distance solid marched inside its bounding sphere.
class Field extends Placed {
  Field(
    Tex tex,
    double cx,
    double cy,
    double cz,
    double radius,
    this.sdf, {
    Rot? rot,
  }) : super(tex, cx, cy, cz, rot ?? Rot(), radius);
  final double Function(double x, double y, double z) sdf;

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
    final b = ox * dx + oy * dy + oz * dz;
    final c = ox * ox + oy * oy + oz * oz - radius * radius;
    final q = math.sqrt(math.max(0.0, b * b - c));
    var t = math.max(1e-4, -b - q);
    final end = math.min(h.t, -b + q);
    final start = sdf(ox + dx * t, oy + dy * t, oz + dz * t);
    final sign = start < 0 ? -1.0 : 1.0;
    for (var i = 0; i < 120 && t < end; i++) {
      final x = ox + dx * t, y = oy + dy * t, z = oz + dz * t;
      final d = sdf(x, y, z) * sign;
      if (d < 4e-4 && t > 2e-3) {
        final e = this is Glass ? 6e-3 : 6e-4;
        var nx = sdf(x + e, y, z) - sdf(x - e, y, z);
        var ny = sdf(x, y + e, z) - sdf(x, y - e, z);
        var nz = sdf(x, y, z + e) - sdf(x, y, z - e);
        final l = math.sqrt(nx * nx + ny * ny + nz * nz) + 1e-12;
        nx = nx / l * sign;
        ny = ny / l * sign;
        nz = nz / l * sign;
        put(h, t, x, y, z, nx, ny, nz, 0);
        return;
      }
      t += math.max(d * 0.85, 3e-4);
    }
  }
}

/// The room: back wall with an arched window, floor and skirting.
class RoomSpec {
  static const double wx = 1.25,
      sill = 1.05,
      spring = 2.2,
      r = 0.72,
      depth = 0.2;

  static bool inArch(double x, double y) {
    final dx = x - wx;
    if (dx.abs() >= r || y <= sill) return false;
    if (y < spring) return true;
    final dy = y - spring;
    return dx * dx + dy * dy < r * r;
  }
}

class WindowWall extends Shape {
  WindowWall(super.tex);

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
    if (dz.abs() < 1e-9) return;
    var ta = 0.0;
    if (oz > 0) {
      if (dz > 0) return;
      ta = -oz / dz;
      final x = ox + dx * ta, y = oy + dy * ta;
      if (!RoomSpec.inArch(x, y)) {
        if (ta < h.t && ta > 1e-5) {
          h
            ..t = ta
            ..nx = 0
            ..ny = 0
            ..nz = 1
            ..lx = x
            ..ly = y
            ..lz = 0
            ..face = 0
            ..shape = this;
        }
        return;
      }
    } else if (oz < -RoomSpec.depth) {
      return;
    }
    final tb = dz < 0 ? (-RoomSpec.depth - oz) / dz : -oz / dz;
    if (RoomSpec.inArch(ox + dx * tb, oy + dy * tb)) return;
    if (h.shadow && ta >= 1e-5 && tb < h.t) {
      h.shape = this;
      return;
    }
    var lo = ta, hi = tb;
    for (var i = 0; i < 24; i++) {
      final m = (lo + hi) / 2;
      if (RoomSpec.inArch(ox + dx * m, oy + dy * m)) {
        lo = m;
      } else {
        hi = m;
      }
    }
    if (lo >= h.t || lo < 1e-5) return;
    final x = ox + dx * lo, y = oy + dy * lo, z = oz + dz * lo;
    var nx = 0.0, ny = 0.0;
    if (y > RoomSpec.spring) {
      nx = RoomSpec.wx - x;
      ny = RoomSpec.spring - y;
      final l = math.sqrt(nx * nx + ny * ny);
      nx /= l;
      ny /= l;
    } else if (y - RoomSpec.sill < 1e-5) {
      ny = 1;
    } else {
      nx = x > RoomSpec.wx ? -1 : 1;
    }
    h
      ..t = lo
      ..nx = nx
      ..ny = ny
      ..nz = 0
      ..lx = x
      ..ly = y
      ..lz = z
      ..face = 1
      ..shape = this;
  }
}

class Floor extends Shape {
  Floor(super.tex);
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
    if (dy > -1e-9 || oy <= 0) return;
    final t = -oy / dy;
    if (t >= h.t || t < 1e-5) return;
    final z = oz + dz * t;
    if (z < 0) return;
    h
      ..t = t
      ..nx = 0
      ..ny = 1
      ..nz = 0
      ..lx = ox + dx * t
      ..ly = 0
      ..lz = z
      ..face = 0
      ..shape = this;
  }
}

/// A rectangle that shines: lit windows, the slit under a door.
class RectLight {
  RectLight(this.c, this.u, this.v, this.n, this.power);
  final List<double> c, u, v, n;
  final Lin power;
}

class Look {
  Look({
    required this.sunDir,
    required this.sun,
    required this.sunSoft,
    required this.sky,
    required this.ambient,
    required this.spotFrom,
    required this.spotAt,
    required this.spot,
    required this.spotCos,
    required this.spotEdge,
    required this.hour,
    this.pane = 9,
    this.spotSize = 0.22,
    this.fall = 0,
  });

  /// Direction towards the sun or moon.
  final List<double> sunDir;
  final List<double> sun;
  final double sunSoft;
  final List<double> sky;
  final List<double> ambient;
  final List<double> spotFrom;
  final List<double> spotAt;
  final List<double> spot;
  final double spotCos;
  final double spotEdge;

  /// The light over the town outside.
  final Hour hour;

  /// How bright the window behind the viewer is in what mirrors it.
  final double pane;

  /// How wide the lamp is, in metres.
  final double spotSize;

  /// How much less light there is on the far left.
  final double fall;
}

extension Lights on Look {
  /// The same light without some of it. An [open] lamp shines to all sides.
  Look only({
    bool moon = false,
    bool rest = false,
    bool lamp = false,
    bool open = false,
  }) {
    const none = [0.0, 0.0, 0.0];
    return Look(
      sunDir: sunDir,
      sun: moon ? sun : none,
      sunSoft: sunSoft,
      sky: rest ? sky : none,
      ambient: rest ? ambient : none,
      spotFrom: spotFrom,
      spotAt: spotAt,
      spot: lamp ? spot : none,
      spotCos: open ? -2 : spotCos,
      spotEdge: spotEdge,
      hour: hour,
      pane: pane,
      spotSize: spotSize,
      fall: fall,
    );
  }
}

class Scene {
  Scene(this.look, this.shapes, this.rects);
  final Look look;
  final List<Shape> shapes;
  final List<RectLight> rects;
}

class Camera {
  static const double ex = -0.28, ey = 3.0, ez = 7.5, cy = 1.25, height = 3.9;

  /// Image position (0..1, y down) of a point in the room.
  static List<double> project(double x, double y, double z, double aspect) {
    final k = (ez - 1) / (ez - z);
    final px = ex + (x - ex) * k, py = ey + (y - ey) * k;
    return [(px - ex) / (height * aspect) + 0.5, 0.5 - (py - cy) / height];
  }
}

class Tracer {
  /// The camera sees only the shapes of [shown], if they are given. The others
  /// still throw their shadows. Without [bounce] light goes one way only. What
  /// it sees gets its light straight from [near] and not from all lights of
  /// the scene, if that is given.
  Tracer(
    this.scene,
    int seed, {
    List<Shape>? shown,
    Look? near,
    this.bounce = true,
  }) : rng = Rng(seed),
       shown = shown ?? scene.shapes,
       near = near ?? scene.look {
    final l = scene.look;
    final d = [for (var i = 0; i < 3; i++) l.spotAt[i] - l.spotFrom[i]];
    final n = math.sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    _sx = d[0] / n;
    _sy = d[1] / n;
    _sz = d[2] / n;
    final s = l.sunDir;
    final m = math.sqrt(s[0] * s[0] + s[1] * s[1] + s[2] * s[2]);
    _lx = s[0] / m;
    _ly = s[1] / m;
    _lz = s[2] / m;
  }

  final Scene scene;
  final Rng rng;
  final List<Shape> shown;
  final Look near;
  final bool bounce;

  /// What the last sample saw first, but for glass.
  Shape? first;
  late final double _sx, _sy, _sz, _lx, _ly, _lz;

  final Hit _h = Hit(), _h2 = Hit(), _sh = Hit();
  final Surf _s = Surf(), _s2 = Surf(), _c = Surf();
  double lr = 0, lg = 0, lb = 0;

  /// The last sample went through glass, where chance picks between two ways.
  bool glassy = false;

  /// What the first surface was like: its colour, its own light, its normal
  /// and how far away it was. The denoiser keeps edges with these.
  final Float64List seen = Float64List(10);

  // The first surface as light glances off it: the way to the eye, how dull
  // it is, and the colour of what it throws back.
  double _vx = 0, _vy = 0, _vz = 0, _dull = 0;
  double _fr = 0, _fg = 0, _fb = 0;

  /// What glints on the glass in front.
  double _gr = 0, _gg = 0, _gb = 0;

  /// The gleam of light from [lx], [ly], [lz], pi times what comes back of it
  /// but for the colour. [fresnel] is how much whiter it is at this angle.
  double _gleam(
    double nx,
    double ny,
    double nz,
    double lx,
    double ly,
    double lz,
    double dull,
  ) {
    var hx = lx + _vx, hy = ly + _vy, hz = lz + _vz;
    final l = math.sqrt(hx * hx + hy * hy + hz * hz) + 1e-9;
    hx /= l;
    hy /= l;
    hz /= l;
    final nh = nx * hx + ny * hy + nz * hz;
    if (nh <= 0) return 0;
    final lh = math.max(0.0, lx * hx + ly * hy + lz * hz);
    final a = dull * dull, a2 = a * a;
    final d = nh * nh * (a2 - 1) + 1;
    final w = 1 - lh, w2 = w * w;
    _white = w2 * w2 * w;
    return math.min(
      24,
      a2 / (d * d) / (4 * math.max(0.1, lh * lh) * (dull + 0.5)),
    );
  }

  double _white = 0;

  // How much of the light from [dx], [dy], [dz] a grain catches. Where light
  // only grazes a surface its bumps lie in each other's shadow, and it is lit
  // as if it were smooth.
  @pragma('vm:prefer-inline')
  double _catches(
    double nx,
    double ny,
    double nz,
    double dx,
    double dy,
    double dz,
  ) {
    final c = nx * dx + ny * dy + nz * dz;
    if (_dull <= 0) return c;
    final flat = _gx * dx + _gy * dy + _gz * dz;
    return flat <= 0 ? 0 : flat + (c - flat) * math.min(1.0, flat * 1.8);
  }

  // Adds light of the strength [kr], [kg], [kb] from [dx], [dy], [dz] that
  // falls on the colour [r], [g], [b]. A wide light needs no lobe sharper than
  // itself, [least], which chance would hardly ever hit.
  void _add(
    double r,
    double g,
    double b,
    double nx,
    double ny,
    double nz,
    double kr,
    double kg,
    double kb,
    double dx,
    double dy,
    double dz,
    double least,
  ) {
    if (_dull <= 0) {
      lr += r * kr;
      lg += g * kg;
      lb += b * kb;
      return;
    }
    final s = _gleam(nx, ny, nz, dx, dy, dz, math.max(_dull, least));
    final w = _white;
    lr += (r + s * (_fr + (1 - _fr) * w)) * kr;
    lg += (g + s * (_fg + (1 - _fg) * w)) * kg;
    lb += (b + s * (_fb + (1 - _fb) * w)) * kb;
  }

  void _see(Surf s, double nx, double ny, double nz, double far) {
    seen[0] = s.r;
    seen[1] = s.g;
    seen[2] = s.b;
    seen[3] = s.er;
    seen[4] = s.eg;
    seen[5] = s.eb;
    seen[6] = nx;
    seen[7] = ny;
    seen[8] = nz;
    seen[9] = far;
  }

  void _trace(
    double ox,
    double oy,
    double oz,
    double dx,
    double dy,
    double dz,
    Hit h, [
    List<Shape>? of,
  ]) {
    h
      ..t = 1e30
      ..shape = null;
    final shapes = of ?? scene.shapes;
    for (var i = 0; i < shapes.length; i++) {
      shapes[i].hit(ox, oy, oz, dx, dy, dz, h);
    }
  }

  bool _blocked(
    double ox,
    double oy,
    double oz,
    double dx,
    double dy,
    double dz,
    double max,
  ) {
    final h = _sh
      ..t = max
      ..shadow = true
      ..shape = null;
    final shapes = scene.shapes;
    for (var i = 0; i < shapes.length; i++) {
      if (!shapes[i].castsShadow) continue;
      shapes[i].hit(ox, oy, oz, dx, dy, dz, h);
      if (h.shape != null) return true;
    }
    return false;
  }

  /// The light of [look] at a diffuse point, added to lr/lg/lb.
  void _direct(
    Look look,
    double x,
    double y,
    double z,
    double nx,
    double ny,
    double nz,
    double r,
    double g,
    double b,
  ) {
    final px = x + nx * 2e-3, py = y + ny * 2e-3, pz = z + nz * 2e-3;

    // Moon or sun, through the window.
    if (look.sun[0] + look.sun[2] > 0) {
      _even(0);
      final a = _evenA, e = _evenB;
      final dx = _lx + (a - 0.5) * look.sunSoft;
      final dy = _ly + (e - 0.5) * look.sunSoft;
      final dz = _lz + (rng.next() - 0.5) * look.sunSoft;
      final c = _catches(nx, ny, nz, dx, dy, dz);
      if (c > 0 && !_blocked(px, py, pz, dx, dy, dz, 1e29)) {
        _add(
          r,
          g,
          b,
          nx,
          ny,
          nz, //
          look.sun[0] * c,
          look.sun[1] * c,
          look.sun[2] * c,
          _lx,
          _ly,
          _lz,
          0.3,
        );
      }
    }

    // The sky, sampled as a glowing pane.
    {
      _even(1);
      final a = _evenA, e = _evenB;
      final wx = RoomSpec.wx + (a * 2 - 1) * RoomSpec.r;
      const h = RoomSpec.spring + RoomSpec.r - RoomSpec.sill;
      final wy = RoomSpec.sill + e * h;
      if (RoomSpec.inArch(wx, wy)) {
        var dx = wx - px, dy = wy - py, dz = -RoomSpec.depth - 0.01 - pz;
        final d2 = dx * dx + dy * dy + dz * dz;
        final d = math.sqrt(d2);
        dx /= d;
        dy /= d;
        dz /= d;
        final c = _catches(nx, ny, nz, dx, dy, dz);
        if (c > 0 && dz < 0 && !_blocked(px, py, pz, dx, dy, dz, d - 1e-3)) {
          // Right at the pane the sky is no brighter than the sky.
          final k =
              c * -dz * (2 * RoomSpec.r * h) / (math.max(d2, 0.35) * math.pi);
          _add(
            r,
            g,
            b,
            nx,
            ny,
            nz, //
            look.sky[0] * k,
            look.sky[1] * k,
            look.sky[2] * k,
            dx,
            dy,
            dz,
            0.5,
          );
        }
      }
    }

    // A theatre lamp from the side of the audience, or by day the window there.
    if (look.spot[0] > 0) {
      _even(2);
      final a = _evenA, e = _evenB;
      final sx = look.spotFrom[0] + (a - 0.5) * look.spotSize;
      final sy = look.spotFrom[1] + (e - 0.5) * look.spotSize;
      final sz = look.spotFrom[2] + (rng.next() - 0.5) * 0.22;
      var dx = sx - px, dy = sy - py, dz = sz - pz;
      final d2 = dx * dx + dy * dy + dz * dz;
      final d = math.sqrt(d2);
      dx /= d;
      dy /= d;
      dz /= d;
      final c = _catches(nx, ny, nz, dx, dy, dz);
      if (c > 0) {
        final a = -(dx * _sx + dy * _sy + dz * _sz);
        var f = (a - look.spotCos) / look.spotEdge;
        if (f > 0) {
          if (f > 1) f = 1;
          f = f * f * (3 - 2 * f);
          if (!_blocked(px, py, pz, dx, dy, dz, d - 1e-3)) {
            final k = c * f / d2;
            _add(
              r,
              g,
              b,
              nx,
              ny,
              nz, //
              look.spot[0] * k,
              look.spot[1] * k,
              look.spot[2] * k,
              dx,
              dy,
              dz,
              0,
            );
          }
        }
      }
    }

    // One of the small lit windows.
    final rects = scene.rects;
    if (rects.isNotEmpty) {
      final i = (rng.next() * rects.length).floor().clamp(0, rects.length - 1);
      final q = rects[i];
      final a = rng.next() * 2 - 1, e = rng.next() * 2 - 1;
      var dx = q.c[0] + q.u[0] * a + q.v[0] * e - px;
      var dy = q.c[1] + q.u[1] * a + q.v[1] * e - py;
      var dz = q.c[2] + q.u[2] * a + q.v[2] * e - pz;
      final d2 = dx * dx + dy * dy + dz * dz + 1e-3;
      final d = math.sqrt(d2);
      dx /= d;
      dy /= d;
      dz /= d;
      final c = nx * dx + ny * dy + nz * dz;
      final cl = -(q.n[0] * dx + q.n[1] * dy + q.n[2] * dz);
      if (c > 0 && cl > 0 && !_blocked(px, py, pz, dx, dy, dz, d - 6e-3)) {
        final ul = math.sqrt(
          q.u[0] * q.u[0] + q.u[1] * q.u[1] + q.u[2] * q.u[2],
        );
        final vl = math.sqrt(
          q.v[0] * q.v[0] + q.v[1] * q.v[1] + q.v[2] * q.v[2],
        );
        final k = c * cl * 4 * ul * vl * rects.length / (d2 * math.pi);
        _add(
          r,
          g,
          b,
          nx,
          ny,
          nz, //
          q.power.r * k,
          q.power.g * k,
          q.power.b * k,
          dx,
          dy,
          dz,
          0,
        );
      }
    }
  }

  /// Two numbers from 0 to 1 for the light [which]. Over the samples of one
  /// pixel they cover it evenly, which chance alone does not.
  void _even(int which) {
    // Light on the way to the first surface has numbers of its own.
    final k = which * 2 + (_dull > 0 ? 0 : 6);
    final a = _starts[k] + _count * 0.7548776662,
        b = _starts[k + 1] + _count * 0.5698402910;
    _evenA = a - a.floorToDouble();
    _evenB = b - b.floorToDouble();
  }

  double _evenA = 0, _evenB = 0;

  final Float64List _starts = Float64List(12);
  int _count = 0;

  /// The geometry under the grain.
  double _gx = 0, _gy = 0, _gz = 0;

  /// Begins another pixel, with the numbers of [other] if the two share it.
  void begin([Tracer? other]) {
    _count = 0;
    for (var i = 0; i < _starts.length; i++) {
      _starts[i] = other == null ? rng.next() : other._starts[i];
    }
  }

  /// Follows one ray, the [index]th of its pixel or the next one.
  void sample(double u, double v, double aspect, [int? index]) {
    _count = index ?? _count + 1;
    lr = lg = lb = 0;
    _gr = _gg = _gb = 0;
    _dull = 0;
    glassy = false;
    final tx = Camera.ex + (u - 0.5) * Camera.height * aspect;
    final ty = Camera.cy + (0.5 - v) * Camera.height;
    var dx = tx - Camera.ex, dy = ty - Camera.ey, dz = 1 - Camera.ez;
    final l = math.sqrt(dx * dx + dy * dy + dz * dz);
    dx /= l;
    dy /= l;
    dz /= l;
    var ox = Camera.ex, oy = Camera.ey, oz = Camera.ez;
    var tr = 1.0, tg = 1.0, tb = 1.0;

    // Glass in front of the subject: at most a few thin crossings.
    for (var depth = 0; depth < 6; depth++) {
      _trace(ox, oy, oz, dx, dy, dz, _h, shown);
      final shape = first = _h.shape;
      if (shape == null) {
        _outside(ox, oy, oz, dx, dy, dz);
        _s
          ..rgb(0, 0, 0)
          ..glow(lr, lg, lb);
        _see(_s, 0, 0, 0, 20);
        lr = lr * tr + _gr;
        lg = lg * tg + _gg;
        lb = lb * tb + _gb;
        return;
      }
      if (shape is Glass) {
        glassy = true;
        final c = (_h.nx * dx + _h.ny * dy + _h.nz * dz).abs();
        final f = 0.03 + 0.97 * math.pow(1 - c, 5);
        final hx = ox + dx * _h.t, hy = oy + dy * _h.t, hz = oz + dz * _h.t;
        final nx = _h.nx, ny = _h.ny, nz = _h.nz;
        _glint(hx, hy, hz, nx, ny, nz, dx, dy, dz, tr);
        if (rng.next() < f) {
          final k = 2 * (dx * nx + dy * ny + dz * nz);
          dx -= k * nx;
          dy -= k * ny;
          dz -= k * nz;
          ox = hx + nx * 3e-3;
          oy = hy + ny * 3e-3;
          oz = hz + nz * 3e-3;
        } else {
          ox = hx + dx * 3e-3;
          oy = hy + dy * 3e-3;
          oz = hz + dz * 3e-3;
          tr *= 0.965;
          tg *= 0.975;
          tb *= 0.97;
        }
        continue;
      }
      break;
    }
    if (_h.shape == null || _h.shape is Glass) {
      seen.fillRange(0, 10, 0);
      return;
    }

    final x = ox + dx * _h.t, y = oy + dy * _h.t, z = oz + dz * _h.t;
    final shape = _h.shape!;
    _s.rgb(0.5, 0.5, 0.5);
    shape.tex(_h.lx, _h.ly, _h.lz, _h.face, _s);
    _gx = _h.nx;
    _gy = _h.ny;
    _gz = _h.nz;
    // From the side the bumps are smaller than a pixel, and even out.
    _bump(shape, unit((-(dx * _gx + dy * _gy + dz * _gz) - 0.12) * 2));
    final nx = _h.nx, ny = _h.ny, nz = _h.nz;
    _see(_s, nx, ny, nz, 7.5 - z);
    lr = _s.er;
    lg = _s.eg;
    lb = _s.eb;
    // A metal has no colour under its gleam, but for the dirt on it.
    final own = 1 - 0.72 * _s.metal, m = _s.metal, f0 = _s.spec * (1 - m);
    final r = _s.r * own, g = _s.g * own, b = _s.b * own;
    _vx = -dx;
    _vy = -dy;
    _vz = -dz;
    _dull = _s.rough;
    _fr = f0 + _s.r * m;
    _fg = f0 + _s.g * m;
    _fb = f0 + _s.b * m;
    _direct(near, x, y, z, nx, ny, nz, r, g, b);
    final dull = _dull;
    _dull = 0;
    if (!bounce) {
      lr = lr * tr + _gr;
      lg = lg * tg + _gg;
      lb = lb * tb + _gb;
      return;
    }

    // One bounce, which is what fills the shadows with the room's own colour.
    final gloss = dull < 0.55;
    var mirrors = false;
    double bx, by, bz;
    var br = r, bg = g, bb = b;
    if (gloss && rng.next() < 0.5) {
      mirrors = true;
      final k = 2 * (dx * nx + dy * ny + dz * nz), wide = 1.7 * dull * dull;
      bx = dx - k * nx + (rng.next() - 0.5) * wide;
      by = dy - k * ny + (rng.next() - 0.5) * wide;
      bz = dz - k * nz + (rng.next() - 0.5) * wide;
      final c = 1 - (dx * nx + dy * ny + dz * nz).abs(), c2 = c * c;
      final w = c2 * c2 * c * (1 - dull);
      br = 2 * (_fr + (1 - _fr) * w);
      bg = 2 * (_fg + (1 - _fg) * w);
      bb = 2 * (_fb + (1 - _fb) * w);
    } else {
      final a = 2 * math.pi * rng.next();
      final q = rng.next();
      final rr = math.sqrt(q);
      final ux = nx.abs() > 0.5 ? 0.0 : 1.0, uy = nx.abs() > 0.5 ? 1.0 : 0.0;
      var tx = uy * nz, tyy = -ux * nz, tz = ux * ny - uy * nx;
      final tl = math.sqrt(tx * tx + tyy * tyy + tz * tz);
      tx /= tl;
      tyy /= tl;
      tz /= tl;
      final sx = ny * tz - nz * tyy,
          sy = nz * tx - nx * tz,
          sz = nx * tyy - ny * tx;
      final ca = math.cos(a) * rr, sa = math.sin(a) * rr, w = math.sqrt(1 - q);
      bx = tx * ca + sx * sa + nx * w;
      by = tyy * ca + sy * sa + ny * w;
      bz = tz * ca + sz * sa + nz * w;
      if (gloss) {
        br *= 2;
        bg *= 2;
        bb *= 2;
      }
    }
    final bl = math.sqrt(bx * bx + by * by + bz * bz);
    bx /= bl;
    by /= bl;
    bz /= bl;
    // By day it comes from windows on the right behind the viewer.
    final far = unit((x + 3.4) / 4.6);
    final fall = 1 - scene.look.fall * (1 - far * far * (3 - 2 * far));
    final ambient = scene.look.ambient;
    final ambR = ambient[0] * fall,
        ambG = ambient[1] * fall,
        ambB = ambient[2] * fall;
    _trace(x + nx * 2e-3, y + ny * 2e-3, z + nz * 2e-3, bx, by, bz, _h2);
    final s2 = _h2.shape;
    if (s2 == null || s2 is Glass) {
      if (bz > 0 || s2 is Glass) {
        final k = mirrors ? _studio(bx, by, bz) : 1.0;
        lr += br * ambR * k;
        lg += bg * ambG * k;
        lb += bb * ambB * k;
      }
    } else {
      _s2.rgb(0.5, 0.5, 0.5);
      s2.tex(_h2.lx, _h2.ly, _h2.lz, _h2.face, _s2);
      final qx = x + bx * _h2.t, qy = y + by * _h2.t, qz = z + bz * _h2.t;
      _direct(
        scene.look,
        qx,
        qy,
        qz,
        _h2.nx,
        _h2.ny,
        _h2.nz, //
        br * _s2.r,
        bg * _s2.g,
        bb * _s2.b,
      );
      lr += br * _s2.r * ambR * 0.55;
      lg += bg * _s2.g * ambG * 0.55;
      lb += bb * _s2.b * ambB * 0.55;
    }
    lr = lr * tr + _gr;
    lg = lg * tg + _gg;
    lb = lb * tb + _gb;
  }

  /// What a smooth thing mirrors of the room behind the viewer, as a multiple
  /// of the light there on the whole: a tall window with a curtain on the
  /// left, a dark floor, dark furniture and a paler wall between them.
  double _studio(double x, double y, double z) {
    double band(double v, double at, double half, double soft) {
      final t = unit((half - (v - at).abs()) / soft + 0.5);
      return t * t * (3 - 2 * t);
    }

    final turn = math.atan2(x, z), up = y / math.sqrt(x * x + z * z + 1e-6);
    final pane =
        band(turn, -0.62, 0.13, 0.05) * band(up, 0.42, 0.55, 0.12) +
        0.35 * band(turn, 0.85, 0.05, 0.05) * band(up, 0.3, 0.5, 0.15);
    final wall = 0.10 + 0.85 * band(up, 0.75, 0.6, 0.5);
    return wall + pane * scene.look.pane;
  }

  /// Turns the normal of the first surface as its grain does.
  void _bump(Shape shape, double seen) {
    final h = _h, relief = shape.relief * seen;
    if (relief <= 0 || _s.er + _s.eg + _s.eb > 0) return;
    const step = 0.0032;
    double tone(Surf s) => math.log(0.3 * s.r + 0.59 * s.g + 0.11 * s.b + 0.02);
    final nx = h.nx, ny = h.ny, nz = h.nz;
    final flat = nx.abs() > 0.7;
    var ax = flat ? 0.0 : 1.0, ay = flat ? 1.0 : 0.0, az = 0.0;
    final d = ax * nx + ay * ny;
    ax -= d * nx;
    ay -= d * ny;
    az -= d * nz;
    final l = math.sqrt(ax * ax + ay * ay + az * az);
    ax /= l;
    ay /= l;
    az /= l;
    final bx = ny * az - nz * ay,
        by = nz * ax - nx * az,
        bz = nx * ay - ny * ax;
    final here = tone(_s);
    double rise(double x, double y, double z) {
      var u = x * step, v = y * step, w = z * step;
      if (shape is Placed) {
        final m = shape.rot.m, a = u, b = v, c = w;
        u = m[0] * a + m[1] * b + m[2] * c;
        v = m[3] * a + m[4] * b + m[5] * c;
        w = m[6] * a + m[7] * b + m[8] * c;
      }
      _c.rgb(0.5, 0.5, 0.5);
      shape.tex(h.lx + u, h.ly + v, h.lz + w, h.face, _c);
      final up = (tone(_c) - here) * relief / step, most = 0.2 * seen;
      return up < -most ? -most : (up > most ? most : up);
    }

    final p = rise(ax, ay, az), q = rise(bx, by, bz);
    final mx = nx - p * ax - q * bx,
        my = ny - p * ay - q * by,
        mz = nz - p * az - q * bz;
    final k = math.sqrt(mx * mx + my * my + mz * mz);
    h
      ..nx = mx / k
      ..ny = my / k
      ..nz = mz / k;
  }

  /// The lamp and the moon, or the sun, on a clear surface.
  void _glint(
    double x,
    double y,
    double z,
    double nx,
    double ny,
    double nz,
    double dx,
    double dy,
    double dz,
    double through,
  ) {
    _vx = -dx;
    _vy = -dy;
    _vz = -dz;
    final look = scene.look;
    void shine(
      double lx,
      double ly,
      double lz,
      List<double> power,
      double far,
    ) {
      final c = (nx * lx + ny * ly + nz * lz).abs();
      final side = nx * lx + ny * ly + nz * lz < 0 ? -1.0 : 1.0;
      final s =
          _gleam(nx * side, ny * side, nz * side, lx, ly, lz, 0.24) *
          (0.04 + 0.96 * _white) *
          c *
          through;
      if (s < 2e-3) return;
      if (_blocked(
        x + lx * 0.02,
        y + ly * 0.02,
        z + lz * 0.02,
        lx,
        ly,
        lz,
        far,
      )) {
        return;
      }
      final k = far > 1e20 ? s : s / (far * far);
      _gr += power[0] * k;
      _gg += power[1] * k;
      _gb += power[2] * k;
    }

    // The outer face mirrors the window behind the viewer.
    if (nx * dx + ny * dy + nz * dz < 0) {
      final k = 2 * (dx * nx + dy * ny + dz * nz);
      final rx = dx - k * nx, ry = dy - k * ny, rz = dz - k * nz;
      if (rz > 0) {
        final c = 1 + k / 2, c2 = c * c;
        final s =
            (0.05 + 0.95 * c2 * c2 * c) * through * _studio(rx, ry, rz) * 0.9;
        _gr += look.ambient[0] * s;
        _gg += look.ambient[1] * s;
        _gb += look.ambient[2] * s;
      }
    }
    if (look.sun[0] > 0) shine(_lx, _ly, _lz, look.sun, 1e29);
    if (look.spot[0] > 0) {
      final ax = look.spotFrom[0] - x,
          ay = look.spotFrom[1] - y,
          az = look.spotFrom[2] - z;
      final d = math.sqrt(ax * ax + ay * ay + az * az);
      shine(ax / d, ay / d, az / d, look.spot, d);
    }
  }

  static final Outside _outsideHere = Outside.here;

  void _outside(
    double ox,
    double oy,
    double oz,
    double dx,
    double dy,
    double dz,
  ) {
    if (dz >= 0) return;
    final t = -oz / dz;
    final c = _outsideHere.at(ox + dx * t, oy + dy * t, scene.look.hour);
    lr = c[0];
    lg = c[1];
    lb = c[2];
  }
}

/// Shapes that share a bounding sphere, so most rays skip them all at once.
class Group extends Shape {
  Group(this.shapes, this.cx, this.cy, this.cz, this.radius)
    : super((_, _, _, _, _) {}) {
    for (var i = 0; i < shapes.length; i++) {
      final s = shapes[i];
      if (s is! Placed) throw ArgumentError('no middle: ${s.runtimeType}');
      _own.add(s);
      _spheres
        ..[i * 4] = s.cx
        ..[i * 4 + 1] = s.cy
        ..[i * 4 + 2] = s.cz
        ..[i * 4 + 3] = s.radius;
    }
    // Neighbours in the list are mostly neighbours in the room.
    for (var j = 0; j * _few < shapes.length; j++) {
      final from = j * _few, to = math.min(from + _few, shapes.length);
      for (var a = 0; a < 3; a++) {
        var lo = 1e30, hi = -1e30;
        for (var i = from; i < to; i++) {
          final at = _spheres[i * 4 + a], r = _spheres[i * 4 + 3];
          lo = math.min(lo, at - r);
          hi = math.max(hi, at + r);
        }
        _bunches[j * 4 + a] = (lo + hi) / 2;
      }
      for (var i = from; i < to; i++) {
        final x = _spheres[i * 4] - _bunches[j * 4],
            y = _spheres[i * 4 + 1] - _bunches[j * 4 + 1],
            z = _spheres[i * 4 + 2] - _bunches[j * 4 + 2];
        _bunches[j * 4 + 3] = math.max(
          _bunches[j * 4 + 3],
          math.sqrt(x * x + y * y + z * z) + _spheres[i * 4 + 3] + 1e-6,
        );
      }
    }
  }
  final List<Shape> shapes;
  final double cx, cy, cz, radius;

  /// So many shapes share another sphere.
  static const int _few = 6;
  final List<Placed> _own = [];

  /// The spheres around the shapes and around each few of them.
  late final Float64List _spheres = Float64List(shapes.length * 4),
      _bunches = Float64List((shapes.length / _few).ceil() * 4);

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
    final px = ox - cx, py = oy - cy, pz = oz - cz;
    final b = px * dx + py * dy + pz * dz;
    final c = px * px + py * py + pz * pz - radius * radius;
    if ((c > 0 && b > 0) || b * b - c < 0) return;
    final own = _own, spheres = _spheres, bunches = _bunches;
    final n = own.length, shadow = h.shadow;
    for (var from = 0, j = 0; from < n; from += _few, j += 4) {
      final qx = ox - bunches[j], qy = oy - bunches[j + 1];
      final qz = oz - bunches[j + 2], s = bunches[j + 3];
      final e = qx * dx + qy * dy + qz * dz;
      final f = qx * qx + qy * qy + qz * qz - s * s;
      if ((f > 0 && e > 0) || e * e - f < 0 || -e - s > h.t) continue;
      final to = from + _few < n ? from + _few : n;
      for (var i = from; i < to; i++) {
        final k = i * 4;
        final px = ox - spheres[k], py = oy - spheres[k + 1];
        final pz = oz - spheres[k + 2], r = spheres[k + 3];
        final b = px * dx + py * dy + pz * dz;
        final c = px * px + py * py + pz * pz - r * r;
        if ((c > 0 && b > 0) || b * b - c < 0) continue;
        final shape = own[i];
        if (shadow && !shape.castsShadow) continue;
        shape.turned(px, py, pz, dx, dy, dz, h);
        if (shadow && h.shape != null) return;
      }
    }
  }
}

/// Thin clear shell; light passes with a slight tint and a Fresnel glint.
class Glass extends Field {
  Glass(
    double cx,
    double cy,
    double cz,
    double radius,
    double Function(double, double, double) sdf, {
    this.top = double.infinity,
  }) : super((_, _, _, _, _) {}, cx, cy, cz, radius, sdf) {
    castsShadow = false;
  }

  /// How far up it is there, from its middle. [sdf] knows that too.
  final double top;
}
