// Solids for the city of 2077 and the room over it, and a tree to find them.
//
// Everything here is convex: a tower is a prism or a stump of a pyramid, and
// what sticks out of it are smaller ones.
import 'dart:math' as math;
import 'dart:typed_data';

/// Paints a surface: where it was hit in metres along the face ([u]), up from
/// the ground ([v]) and through ([w]), with [up] telling a roof or a floor from
/// a wall.
typedef Paint77 =
    void Function(double u, double v, double w, bool up, Skin skin);

/// What a surface is like where it was hit.
class Skin {
  /// How much light it throws back.
  double tone = 0.4;

  /// Light of its own: from lamps, and from screens.
  double warm = 0, cool = 0;

  /// How much of a mirror it is, and how rough that mirror is.
  double gloss = 0, rough = 0.5;

  void reset() {
    tone = 0.4;
    warm = cool = gloss = 0;
    rough = 0.5;
  }
}

class Solid {
  /// From the half spaces a x + b y + c z <= d, given one after the other.
  Solid(this.planes, this.box, this.paint);

  /// When what it belongs to is built, from 0 to 3.
  int turn = 0;

  /// A prism over a convex outline (x, z), counter-clockwise as seen from
  /// above with x to the right and z towards the viewer, from [low] to [high].
  /// At the top it is [top] times as wide.
  factory Solid.prism(
    List<(double, double)> outline,
    double low,
    double high,
    Paint77 paint, {
    double top = 1,
  }) {
    final n = outline.length;
    var mx = 0.0, mz = 0.0;
    for (final (x, z) in outline) {
      mx += x / n;
      mz += z / n;
    }
    final planes = Float64List((n + 2) * 4);
    final box = Float64List.fromList([
      1e30, low, 1e30, -1e30, high, -1e30, //
    ]);
    for (var i = 0; i < n; i++) {
      final (ax, az) = outline[i];
      final (bx, bz) = outline[(i + 1) % n];
      for (final k in [1.0, top]) {
        final x = mx + (ax - mx) * k, z = mz + (az - mz) * k;
        box[0] = math.min(box[0], x);
        box[2] = math.min(box[2], z);
        box[3] = math.max(box[3], x);
        box[5] = math.max(box[5], z);
      }
      // Out of the outline, and up where the wall leans back.
      var nx = az - bz, nz = bx - ax;
      if (nx * (ax - mx) + nz * (az - mz) < 0) {
        nx = -nx;
        nz = -nz;
      }
      final l = math.sqrt(nx * nx + nz * nz);
      nx /= l;
      nz /= l;
      final out = nx * (ax - mx) + nz * (az - mz);
      final ny = out * (1 - top) / (high - low);
      final m = math.sqrt(1 + ny * ny);
      planes
        ..[i * 4] = nx / m
        ..[i * 4 + 1] = ny / m
        ..[i * 4 + 2] = nz / m
        ..[i * 4 + 3] = (nx * ax + nz * az + ny * low) / m;
    }
    planes
      ..[n * 4 + 1] = 1
      ..[n * 4 + 3] = high
      ..[n * 4 + 5] = -1
      ..[n * 4 + 7] = -low;
    return Solid(planes, box, paint);
  }

  /// A box around ([x], [z]) that is turned by [yaw], with its corners cut by
  /// [cut].
  factory Solid.block(
    double x,
    double z,
    double halfWide,
    double halfDeep,
    double low,
    double high,
    Paint77 paint, {
    double yaw = 0,
    double cut = 0,
    double top = 1,
  }) {
    final c = math.cos(yaw), s = math.sin(yaw);
    (double, double) at(double u, double w) =>
        (x + u * c + w * s, z - u * s + w * c);
    final a = halfWide, b = halfDeep, k = cut;
    return Solid.prism(
      k <= 0
          ? [at(-a, -b), at(a, -b), at(a, b), at(-a, b)]
          : [
              at(-a + k, -b), at(a - k, -b), at(a, -b + k), at(a, b - k), //
              at(a - k, b), at(-a + k, b), at(-a, b - k), at(-a, -b + k),
            ],
      low,
      high,
      paint,
      top: top,
    );
  }

  /// A plate over a convex outline (x, y) that reaches from [back] to [front].
  factory Solid.plate(
    List<(double, double)> outline,
    double back,
    double front,
    Paint77 paint,
  ) {
    final flat = Solid.prism(
      [for (final (x, y) in outline) (x, -y)],
      back,
      front,
      paint,
    );
    // What went up now comes to the front, and what went away goes up.
    final p = flat.planes, b = flat.box;
    final planes = Float64List(p.length);
    for (var i = 0; i < p.length; i += 4) {
      planes
        ..[i] = p[i]
        ..[i + 1] = -p[i + 2]
        ..[i + 2] = p[i + 1]
        ..[i + 3] = p[i + 3];
    }
    return Solid(
      planes,
      Float64List.fromList([b[0], -b[5], b[1], b[3], -b[2], b[4]]),
      paint,
    );
  }

  final Float64List planes, box;
  final Paint77 paint;

  /// It throws no shadow, as a beam of light does not.
  bool ghost = false;
}

/// What a ray has met.
class Met {
  double t = 1e30;
  double nx = 0, ny = 0, nz = 0;
  Solid? solid;
}

/// Boxes in boxes. Two children lie next to each other.
class Tree {
  Tree(List<Solid> all) : _all = [...all] {
    if (_all.isEmpty) return;
    _grow(0, _all.length);
  }

  final List<Solid> _all;
  final List<Float64List> _boxes = [];

  /// The first child, or the first solid as a negative number less one.
  final List<int> _first = [], _count = [];

  int _grow(int from, int to) {
    final box = Float64List.fromList([1e30, 1e30, 1e30, -1e30, -1e30, -1e30]);
    for (var i = from; i < to; i++) {
      final b = _all[i].box;
      for (var a = 0; a < 3; a++) {
        box[a] = math.min(box[a], b[a]);
        box[a + 3] = math.max(box[a + 3], b[a + 3]);
      }
    }
    final me = _boxes.length;
    _boxes.add(box);
    _first.add(-from - 1);
    _count.add(to - from);
    if (to - from <= 3) return me;
    var axis = 0;
    for (var a = 1; a < 3; a++) {
      if (box[a + 3] - box[a] > box[axis + 3] - box[axis]) axis = a;
    }
    final part = _all.sublist(from, to)
      ..sort(
        (p, q) => (p.box[axis] + p.box[axis + 3]).compareTo(
          q.box[axis] + q.box[axis + 3],
        ),
      );
    _all.setRange(from, to, part);
    final middle = (from + to) ~/ 2;
    _count[me] = 0;
    final left = _grow(from, middle);
    final right = _grow(middle, to);
    _first[me] = left;
    _right[me] = right;
    return me;
  }

  final Map<int, int> _right = {};
  late final Int32List _rights = Int32List.fromList([
    for (var i = 0; i < _boxes.length; i++) _right[i] ?? 0,
  ]);
  late final Int32List _firsts = Int32List.fromList(_first);
  late final Int32List _counts = Int32List.fromList(_count);
  late final Float64List _flat = () {
    final flat = Float64List(_boxes.length * 6);
    for (var i = 0; i < _boxes.length; i++) {
      flat.setAll(i * 6, _boxes[i]);
    }
    return flat;
  }();
  final Int32List _stack = Int32List(128);

  /// Finds the first thing within `met.t`, or with [any] whatever is there.
  void look(
    double ox,
    double oy,
    double oz,
    double dx,
    double dy,
    double dz,
    Met met, {
    bool any = false,
  }) {
    met.solid = null;
    if (_all.isEmpty) return;
    final ix = 1 / (dx.abs() < 1e-12 ? 1e-12 : dx);
    final iy = 1 / (dy.abs() < 1e-12 ? 1e-12 : dy);
    final iz = 1 / (dz.abs() < 1e-12 ? 1e-12 : dz);
    final flat = _flat, stack = _stack;
    var top = 0;
    stack[top++] = 0;
    while (top > 0) {
      final node = stack[--top], b = node * 6;
      final x1 = (flat[b] - ox) * ix, x2 = (flat[b + 3] - ox) * ix;
      final y1 = (flat[b + 1] - oy) * iy, y2 = (flat[b + 4] - oy) * iy;
      final z1 = (flat[b + 2] - oz) * iz, z2 = (flat[b + 5] - oz) * iz;
      var near = x1 < x2 ? x1 : x2, far = x1 < x2 ? x2 : x1;
      final yn = y1 < y2 ? y1 : y2, yf = y1 < y2 ? y2 : y1;
      final zn = z1 < z2 ? z1 : z2, zf = z1 < z2 ? z2 : z1;
      if (yn > near) near = yn;
      if (zn > near) near = zn;
      if (yf < far) far = yf;
      if (zf < far) far = zf;
      if (far < 0 || near > far || near > met.t) continue;
      final count = _counts[node];
      if (count == 0) {
        stack[top++] = _firsts[node];
        stack[top++] = _rights[node];
        continue;
      }
      final from = -_firsts[node] - 1;
      for (var i = from; i < from + count; i++) {
        final solid = _all[i];
        if (any && solid.ghost) continue;
        final p = solid.planes, n = p.length;
        var enter = -1e30, leave = 1e30, side = -1;
        for (var k = 0; k < n; k += 4) {
          final out = p[k] * ox + p[k + 1] * oy + p[k + 2] * oz - p[k + 3];
          final way = p[k] * dx + p[k + 1] * dy + p[k + 2] * dz;
          if (way.abs() < 1e-12) {
            if (out > 0) {
              leave = -1;
              break;
            }
            continue;
          }
          final t = -out / way;
          if (way < 0) {
            if (t > enter) {
              enter = t;
              side = k;
            }
          } else if (t < leave) {
            leave = t;
          }
          if (enter > leave) break;
        }
        if (enter > leave || enter < 1e-6 || enter >= met.t || side < 0) {
          continue;
        }
        met
          ..t = enter
          ..nx = p[side]
          ..ny = p[side + 1]
          ..nz = p[side + 2]
          ..solid = solid;
        if (any) return;
      }
    }
  }
}

/// A number from 0 to 1 that always belongs to these three.
double hash77(int a, int b, int c) {
  var h = (a * 0x27D4EB2F + b * 0x165667B1 + c * 0x9E3779B1) & 0x7FFFFFFF;
  h = ((h ^ (h >> 15)) * 0x2C1B3C6D) & 0x7FFFFFFF;
  h = ((h ^ (h >> 12)) * 0x297A2D39) & 0x7FFFFFFF;
  return ((h ^ (h >> 15)) & 0xFFFFFF) / 0x1000000;
}
