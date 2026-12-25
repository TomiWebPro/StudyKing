// A small path tracer for the still lifes of the 1999 interface.
//
// One room, one window, one camera. Only the object on the plinth and the
// light change, so every plate shares the same skeleton.
import 'dart:math' as math;
import 'dart:typed_data';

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
  void rgb(double r, double g, double b) {
    this.r = r;
    this.g = g;
    this.b = b;
    er = eg = eb = 0;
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

double fbm(double x, double y, double z) =>
    noise(x, y, z) * 0.55 +
    noise(x * 2.1, y * 2.1, z * 2.1) * 0.28 +
    noise(x * 4.3, y * 4.3, z * 4.3) * 0.17;

abstract class Shape {
  Shape(this.tex);
  final Tex tex;
  bool castsShadow = true;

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
  }) : super(
         tex,
         cx,
         cy,
         cz,
         rot ?? Rot(),
         math.sqrt(hx * hx + hy * hy + hz * hz) + 1e-4,
       );
  final double hx, hy, hz;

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
    put(
      h,
      t,
      x,
      y,
      z, //
      ax == 0 ? s : 0,
      ax == 1 ? s : 0,
      ax == 2 ? s : 0,
      ax * 2 + (out > 0 ? 0 : 1),
    );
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
        if (x * x + z * z > r * r) continue;
        put(h, t, x, cap, z, 0, dy > 0 ? -1 : 1, 0, i + 1);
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
    put(
      h,
      t,
      ox + dx * t,
      oy + dy * t,
      oz + dz * t, //
      s * _p[f],
      s * _p[f + 1],
      s * _p[f + 2],
      f ~/ 4,
    );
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
    final q = math.sqrt(math.max(0, b * b - c));
    var t = math.max(1e-4, -b - q);
    final end = math.min(h.t, -b + q);
    final start = sdf(ox + dx * t, oy + dy * t, oz + dz * t);
    final sign = start < 0 ? -1.0 : 1.0;
    for (var i = 0; i < 120 && t < end; i++) {
      final x = ox + dx * t, y = oy + dy * t, z = oz + dz * t;
      final d = sdf(x, y, z) * sign;
      if (d < 4e-4 && t > 2e-3) {
        const e = 6e-4;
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
    } else if (y - RoomSpec.sill < 0.004) {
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
    required this.city,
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

  /// What stands outside: x in -1..1 across the window, y in 0..1 up it.
  final void Function(double x, double y, Surf out) city;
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
  Tracer(this.scene, int seed) : rng = Rng(seed) {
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
  late final double _sx, _sy, _sz, _lx, _ly, _lz;

  final Hit _h = Hit(), _h2 = Hit(), _sh = Hit();
  final Surf _s = Surf(), _s2 = Surf(), _c = Surf();
  double lr = 0, lg = 0, lb = 0;

  /// The last sample went through glass, where chance picks between two ways.
  bool glassy = false;

  /// What the first surface was like: its colour, its own light, its normal
  /// and how far away it was. The denoiser keeps edges with these.
  final Float64List seen = Float64List(10);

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
    Hit h,
  ) {
    h
      ..t = 1e30
      ..shape = null;
    final shapes = scene.shapes;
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

  /// Light arriving at a diffuse point, added to lr/lg/lb times [k].
  void _direct(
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
    final look = scene.look;
    final px = x + nx * 2e-3, py = y + ny * 2e-3, pz = z + nz * 2e-3;

    // Moon or sun, through the window.
    if (look.sun[0] + look.sun[2] > 0) {
      final dx = _lx + (rng.next() - 0.5) * look.sunSoft;
      final dy = _ly + (rng.next() - 0.5) * look.sunSoft;
      final dz = _lz + (rng.next() - 0.5) * look.sunSoft;
      final c = nx * dx + ny * dy + nz * dz;
      if (c > 0 && !_blocked(px, py, pz, dx, dy, dz, 1e29)) {
        lr += r * look.sun[0] * c;
        lg += g * look.sun[1] * c;
        lb += b * look.sun[2] * c;
      }
    }

    // The sky, sampled as a glowing pane.
    {
      final wx = RoomSpec.wx + (rng.next() * 2 - 1) * RoomSpec.r;
      const h = RoomSpec.spring + RoomSpec.r - RoomSpec.sill;
      final wy = RoomSpec.sill + rng.next() * h;
      if (RoomSpec.inArch(wx, wy)) {
        var dx = wx - px, dy = wy - py, dz = -RoomSpec.depth - 0.01 - pz;
        final d2 = dx * dx + dy * dy + dz * dz;
        final d = math.sqrt(d2);
        dx /= d;
        dy /= d;
        dz /= d;
        final c = nx * dx + ny * dy + nz * dz;
        if (c > 0 && dz < 0 && !_blocked(px, py, pz, dx, dy, dz, d - 1e-3)) {
          final k = c * -dz * (2 * RoomSpec.r * h) / (d2 * math.pi);
          lr += r * look.sky[0] * k;
          lg += g * look.sky[1] * k;
          lb += b * look.sky[2] * k;
        }
      }
    }

    // A theatre lamp from the side of the audience.
    if (look.spot[0] > 0) {
      final sx = look.spotFrom[0] + (rng.next() - 0.5) * 0.22;
      final sy = look.spotFrom[1] + (rng.next() - 0.5) * 0.22;
      final sz = look.spotFrom[2] + (rng.next() - 0.5) * 0.22;
      var dx = sx - px, dy = sy - py, dz = sz - pz;
      final d2 = dx * dx + dy * dy + dz * dz;
      final d = math.sqrt(d2);
      dx /= d;
      dy /= d;
      dz /= d;
      final c = nx * dx + ny * dy + nz * dz;
      if (c > 0) {
        final a = -(dx * _sx + dy * _sy + dz * _sz);
        var f = (a - look.spotCos) / look.spotEdge;
        if (f > 0) {
          if (f > 1) f = 1;
          f = f * f * (3 - 2 * f);
          if (!_blocked(px, py, pz, dx, dy, dz, d - 1e-3)) {
            final k = c * f / d2;
            lr += r * look.spot[0] * k;
            lg += g * look.spot[1] * k;
            lb += b * look.spot[2] * k;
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
        lr += r * q.power.r * k;
        lg += g * q.power.g * k;
        lb += b * q.power.b * k;
      }
    }
  }

  void sample(double u, double v, double aspect) {
    lr = lg = lb = 0;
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
      _trace(ox, oy, oz, dx, dy, dz, _h);
      final shape = _h.shape;
      if (shape == null) {
        _outside(ox, oy, oz, dx, dy, dz);
        _s
          ..rgb(0, 0, 0)
          ..glow(lr, lg, lb);
        _see(_s, 0, 0, 0, 20);
        lr *= tr;
        lg *= tg;
        lb *= tb;
        return;
      }
      if (shape is Glass) {
        glassy = true;
        final c = (_h.nx * dx + _h.ny * dy + _h.nz * dz).abs();
        final f = 0.03 + 0.97 * math.pow(1 - c, 5);
        final hx = ox + dx * _h.t, hy = oy + dy * _h.t, hz = oz + dz * _h.t;
        final nx = _h.nx, ny = _h.ny, nz = _h.nz;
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
    final nx = _h.nx, ny = _h.ny, nz = _h.nz;
    final shape = _h.shape!;
    _s.rgb(0.5, 0.5, 0.5);
    shape.tex(_h.lx, _h.ly, _h.lz, _h.face, _s);
    _see(_s, nx, ny, nz, 7.5 - z);
    lr = _s.er;
    lg = _s.eg;
    lb = _s.eb;
    final r = _s.r, g = _s.g, b = _s.b;
    _direct(x, y, z, nx, ny, nz, r, g, b);

    // One bounce, which is what fills the shadows with the room's own colour.
    final gloss = shape.gloss;
    double bx, by, bz;
    var br = r, bg = g, bb = b;
    if (gloss > 0 && rng.next() < 0.5) {
      final k = 2 * (dx * nx + dy * ny + dz * nz);
      bx = dx - k * nx + (rng.next() - 0.5) * 0.12;
      by = dy - k * ny + (rng.next() - 0.5) * 0.12;
      bz = dz - k * nz + (rng.next() - 0.5) * 0.12;
      final c = 1 - (dx * nx + dy * ny + dz * nz).abs();
      final f = 2 * gloss * (0.25 + 0.75 * c * c * c);
      br = bg = bb = f;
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
      if (gloss > 0) {
        br *= 2;
        bg *= 2;
        bb *= 2;
      }
    }
    final bl = math.sqrt(bx * bx + by * by + bz * bz);
    bx /= bl;
    by /= bl;
    bz /= bl;
    final amb = scene.look.ambient;
    _trace(x + nx * 2e-3, y + ny * 2e-3, z + nz * 2e-3, bx, by, bz, _h2);
    final s2 = _h2.shape;
    if (s2 == null || s2 is Glass) {
      if (bz > 0 || s2 is Glass) {
        lr += br * amb[0];
        lg += bg * amb[1];
        lb += bb * amb[2];
      }
    } else {
      _s2.rgb(0.5, 0.5, 0.5);
      s2.tex(_h2.lx, _h2.ly, _h2.lz, _h2.face, _s2);
      final qx = x + bx * _h2.t, qy = y + by * _h2.t, qz = z + bz * _h2.t;
      _direct(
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
      lr += br * _s2.r * amb[0] * 0.55;
      lg += bg * _s2.g * amb[1] * 0.55;
      lb += bb * _s2.b * amb[2] * 0.55;
    }
    lr *= tr;
    lg *= tg;
    lb *= tb;
  }

  void _outside(
    double ox,
    double oy,
    double oz,
    double dx,
    double dy,
    double dz,
  ) {
    if (dz >= 0) return;
    final t = (-RoomSpec.depth - oz) / dz;
    final x = (ox + dx * t - RoomSpec.wx) / RoomSpec.r;
    final y =
        (oy + dy * t - RoomSpec.sill) /
        (RoomSpec.spring + RoomSpec.r - RoomSpec.sill);
    _c.rgb(0, 0, 0);
    scene.look.city(x, y, _c);
    lr = _c.r;
    lg = _c.g;
    lb = _c.b;
  }
}

/// Shapes that share a bounding sphere, so most rays skip them all at once.
class Group extends Shape {
  Group(this.shapes, this.cx, this.cy, this.cz, this.radius)
    : super((_, _, _, _, _) {});
  final List<Shape> shapes;
  final double cx, cy, cz, radius;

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
    for (var i = 0; i < shapes.length; i++) {
      if (h.shadow && !shapes[i].castsShadow) continue;
      shapes[i].hit(ox, oy, oz, dx, dy, dz, h);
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
    double Function(double, double, double) sdf,
  ) : super((_, _, _, _, _) {}, cx, cy, cz, radius, sdf) {
    castsShadow = false;
  }
}
