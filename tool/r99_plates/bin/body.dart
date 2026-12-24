// The objects of the 1999 room as solids of light, for the projector of the
// 2077 one while nothing changes. `scan.dart` makes the lines they fall apart
// into when they become something else.
//
// dart run bin/body.dart <out.body> [preview.png]
//
// There is no depth buffer in the app. But the projector is seen from the front
// only, so there is one order in which every face covers what is behind it from
// wherever the eye may be. It is found here, and what nobody can ever see is
// left out.
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:r99_plates/scenes.dart';
import 'package:r99_plates/tracer.dart';

const List<String> names = ['home', 'subjects', 'practice', 'mentor', 'focus'];

/// Bytes of an item: what it is and of what, four shades, two normals, how far
/// up it is, and four points.
const int itemBytes = 36;
const int isLine = 1, isSeam = 2, isLit = 4, isGlass = 8;

/// What a face is of, in the next two bits: cloth and wood; pages and paint
/// that is as light; a roof, and all else that was red; brass and glaze.
const int cloth = 0, pages = 1 << 4, roof = 2 << 4, brass = 3 << 4;

int stuffOf(V ink) {
  final most = math.max(ink.x, math.max(ink.y, ink.z));
  final least = math.min(ink.x, math.min(ink.y, ink.z));
  final full = most <= 0 ? 0.0 : (most - least) / most;
  if (most > 0.68 && full < 0.42) return pages;
  if (ink.x == most && full > 0.42) {
    final green = (ink.y - least) / (most - least);
    if (green < 0.34 && most > 0.34) return roof;
    if (green > 0.5 && most > 0.55) return brass;
  }
  return cloth;
}

/// How a piece of a surface looks: how light, how much of it shines, and its
/// colour, all as the eye takes them.
typedef Look = ({double tone, double lit, V ink});

/// The largest face, and how fine a drawing on one is seen, in metres.
const double _most = 0.06, _fine = 0.0014;

class V {
  const V(this.x, this.y, this.z);
  factory V.of(List<double> p) => V(p[0], p[1], p[2]);
  final double x, y, z;
  V operator +(V o) => V(x + o.x, y + o.y, z + o.z);
  V operator -(V o) => V(x - o.x, y - o.y, z - o.z);
  V operator *(double k) => V(x * k, y * k, z * k);
  double dot(V o) => x * o.x + y * o.y + z * o.z;
  double get length => math.sqrt(dot(this));
  V get unit => this * (1 / math.max(length, 1e-12));
}

class Item {
  Item(this.what, this.at, this.a, this.b, {List<double>? shade})
    : shade = shade ?? [1, 1, 1, 1];
  int what;

  /// Four corners, or the two ends of a line.
  final List<V> at;

  /// The way it looks, on its first side and on its second; or how the two
  /// faces look that meet in a line.
  final V a, b;
  List<double> shade;

  bool get line => what & (isLine | isSeam) != 0;
  V get middle => at.reduce((a, b) => a + b) * (1 / at.length);
}

/// A part of a shape of which it is not yet known what it is of.
class Face {
  Face(
    this.what,
    this.at,
    this.a,
    this.b, {
    required this.tone,
    required this.ink,
    required this.size,
  });
  final int what;
  final List<V> at;
  final V a, b, ink;
  final double tone, size;
  int kind = 0, stuff = 0;

  /// Whether it is no wider than a line of writing.
  bool thin = false;
}

/// Which face each piece of a flat side belongs to.
class Panel {
  Panel(this.cols, this.rows, this.owner, this.to, this.normal);
  final int cols, rows;
  final Int32List owner;
  final V Function(double s, double t) to;
  final V normal;

  /// Calls [line] for every straight line between two kinds.
  void outline(List<Face> faces, void Function(V from, V to) line) {
    const least = 5;
    bool apart(int a, int b) {
      final x = faces[owner[a]], y = faces[owner[b]];
      if (x.kind == y.kind || (x.what | y.what) & isLit != 0) return false;
      // Writing on a page is a line already.
      return !(x.stuff == pages && y.thin || y.stuff == pages && x.thin);
    }

    for (var i = 1; i < cols; i++) {
      var from = 0;
      for (var j = 0; j <= rows; j++) {
        if (j < rows && apart(j * cols + i - 1, j * cols + i)) continue;
        if (j - from >= least) line(to(i / cols, from / rows), to(i / cols, j / rows));
        from = j + 1;
      }
    }
    for (var j = 1; j < rows; j++) {
      var from = 0;
      for (var i = 0; i <= cols; i++) {
        if (i < cols && apart((j - 1) * cols + i, j * cols + i)) continue;
        if (i - from >= least) line(to(from / cols, j / rows), to(i / cols, j / rows));
        from = i + 1;
      }
    }
  }
}

class Body {
  Body(this.name) {
    final prop = props(name, false, plain: true);
    _marks = prop.marks;
    prop.shapes.forEach(_add);
    for (final item in items) {
      top = math.max(top, item.at.map((p) => p.y).reduce(math.max));
    }
  }

  final String name;
  final List<Item> items = [];
  final List<Shape> _solid = [];
  List<Mark> _marks = const [];
  final Surf _surf = Surf();
  final math.Random _random = math.Random(5);
  double top = 0;

  static const V _foot = V(plinthX, plinthTop, plinthZ);

  void _add(Shape shape) {
    if (shape is Group) {
      _solid.add(shape);
      shape.shapes.forEach(_add);
      return;
    }
    if (shape is! Placed) throw ArgumentError('${shape.runtimeType}');
    final before = items.length;
    // A ribbon that hangs over the edge of the plinth has nothing to hang on.
    if (shape is Box &&
        math.min(shape.hx, math.min(shape.hy, shape.hz)) < 0.0022 &&
        shape.cy < _foot.y + 0.012) {
      return;
    }
    V world(double x, double y, double z) =>
        V.of(shape.rot.toWorld(x, y, z)) +
        V(shape.cx, shape.cy, shape.cz) -
        _foot;
    V way(double x, double y, double z) => V.of(shape.rot.toWorld(x, y, z));
    switch (shape) {
      case Box():
        _box(shape, world, way);
      case Frustum(:final h2, :final r0, :final r1):
        final parts = math.max(1, (2 * h2 / _most).ceil());
        _turned(
          shape,
          [
            for (var i = 0; i <= parts; i++)
              (-h2 + 2 * h2 * i / parts, r0 + (r1 - r0) * i / parts),
          ],
          world,
          way,
        );
      case Ball(:final r):
        const parts = 10;
        _turned(
          shape,
          [
            for (var i = 0; i <= parts; i++)
              (
                -r * math.cos(math.pi * i / parts),
                r * math.sin(math.pi * i / parts),
              ),
          ],
          world,
          way,
          round: true,
        );
      case Convex():
        _convex(shape, world, way);
      case Field():
        _field(shape, world, way);
      default:
        throw ArgumentError('${shape.runtimeType}');
    }
    // A line is seen on what most of the shape is of.
    for (final item in items.skip(before)) {
      if (item.line) item.what |= _mostly;
    }
    for (final mark in _marks) {
      if (identical(mark.on, shape)) _mark(mark, world, way(0, 0, 1));
    }
  }

  /// A door, a window or a label, each on a layer of its own before the face it
  /// is on.
  void _mark(
    Mark mark,
    V Function(double, double, double) world,
    V normal,
  ) {
    const layer = 0.002;
    final (on: _, :kind, :x, :y, :z, :w, :h) = mark;
    void quad(
      int what,
      double tone,
      int above,
      List<(double, double)> at,
    ) => items.add(
      Item(
        what,
        [for (final (u, v) in at) world(x + u, y + v, z + above * layer)],
        normal,
        normal,
        shade: List.filled(4, tone),
      ),
    );
    void plate(int what, double tone, int above, double w, double h) =>
        quad(what, tone, above, [(-w, -h), (w, -h), (w, h), (-w, h)]);
    void line(int what, (double, double) from, (double, double) to) => _line(
      world(x + from.$1, y + from.$2, z + 3 * layer),
      world(x + to.$1, y + to.$2, z + 3 * layer),
      normal,
      normal,
      0.9,
      what: isLine | what,
    );
    if (kind == MarkKind.label) {
      plate(brass, 0.8, 1, w, h);
      plate(pages, 0.95, 2, w * 0.86, h * 0.72);
      line(pages, (-w * 0.62, h * 0.24), (w * 0.60, h * 0.24));
      line(pages, (-w * 0.62, -h * 0.26), (w * 0.18, -h * 0.26));
      return;
    }
    // Upright strips under half a circle.
    void arch(int what, double tone, int above, double more) {
      const parts = 12;
      final wide = w + more;
      (double, double) at(int i) {
        final a = math.pi * i / parts;
        return (-wide * math.cos(a), h + wide * math.sin(a));
      }

      for (var i = 0; i < parts; i++) {
        final (u0, v0) = at(i);
        final (u1, v1) = at(i + 1);
        quad(what, tone, above, [(u0, -h), (u1, -h), (u1, v1), (u0, v0)]);
      }
    }

    final lit = kind == MarkKind.lit;
    arch(brass, 0.7, 1, lit ? w * 0.24 : w * 0.2);
    arch(lit ? isLit : cloth, 0.16, 2, 0);
    if (!lit) return;
    final bar = math.max(0.0016, w * 0.055);
    quad(cloth, 0.2, 3, [(-bar, -h), (bar, -h), (bar, h + w), (-bar, h + w)]);
    quad(cloth, 0.2, 3, [
      (-w, h * 0.96 - bar),
      (w, h * 0.96 - bar),
      (w, h * 0.96 + bar),
      (-w, h * 0.96 + bar),
    ]);
  }

  int _mostly = 0;

  /// What a surface looks like around a point of it: how bright, and how much
  /// of it shines.
  Look _look(
    Placed shape,
    int face,
    double Function(double u, double v) x,
    double Function(double u, double v) y,
    double Function(double u, double v) z,
    int count,
  ) {
    var tone = 0.0, lit = 0.0;
    var ink = const V(0, 0, 0);
    double eye(double k) => math.pow(k.clamp(0, 1), 1 / 2.2).toDouble();
    for (var i = 0; i < count; i++) {
      final u = (i + _random.nextDouble()) / count, v = _random.nextDouble();
      shape.tex(x(u, v), y(u, v), z(u, v), face, _surf);
      final s = _surf;
      final light = 0.3 * s.er + 0.59 * s.eg + 0.11 * s.eb;
      if (light > 0.25) lit += 1 / count;
      final k = 0.3 * s.r + 0.59 * s.g + 0.11 * s.b;
      tone += eye(k) / count;
      ink += V(eye(s.r), eye(s.g), eye(s.b)) * (1 / count);
    }
    return (tone: tone, lit: lit, ink: ink);
  }

  final List<Face> _faces = [];
  final List<Panel> _panels = [];

  /// A flat face cut up along what is drawn on it, and where it is too large.
  /// [from] is where its colour comes from and [to] where it is, for a share of
  /// [wide] and of [long].
  void _panel({
    required Placed shape,
    required int face,
    required double wide,
    required double long,
    required V Function(double s, double t) from,
    required V Function(double s, double t) to,
    required V normal,
  }) {
    final step = math.max(_fine, math.max(wide, long) / 420);
    final cols = math.max(1, (wide / step).round());
    final rows = math.max(1, (long / step).round());
    // How it looks: a sum over everything above and to the left.
    final w = cols + 1;
    final sums = List.generate(5, (_) => Float64List(w * (rows + 1)));
    double eye(double k) => math.pow(k.clamp(0, 1), 1 / 2.2).toDouble();
    const count = 4;
    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < cols; i++) {
        final all = [0.0, 0.0, 0.0, 0.0, 0.0];
        for (var k = 0; k < count; k++) {
          final p = from(
            (i + _random.nextDouble()) / cols,
            (j + _random.nextDouble()) / rows,
          );
          shape.tex(p.x, p.y, p.z, face, _surf);
          final s = _surf;
          all[0] += eye(s.r) / count;
          all[1] += eye(s.g) / count;
          all[2] += eye(s.b) / count;
          all[3] += eye(0.3 * s.r + 0.59 * s.g + 0.11 * s.b) / count;
          if (0.3 * s.er + 0.59 * s.eg + 0.11 * s.eb > 0.25) all[4] += 1 / count;
        }
        final to = (j + 1) * w + i + 1;
        for (var c = 0; c < 5; c++) {
          final sum = sums[c];
          sum[to] = all[c] + sum[to - 1] + sum[to - w] - sum[to - w - 1];
        }
      }
    }
    double mean(int c, int i0, int j0, int i1, int j1) {
      final sum = sums[c];
      return (sum[j1 * w + i1] - sum[j0 * w + i1] - sum[j1 * w + i0] +
              sum[j0 * w + i0]) /
          ((i1 - i0) * (j1 - j0));
    }

    // Where a line of the drawing is: between two columns, or two rows.
    double change(int i, int j, {required bool across}) {
      const far = 3;
      final int a0, b0, a1, b1, c0, d0, c1, d1;
      if (across) {
        a0 = math.max(0, i - far);
        a1 = c0 = i;
        c1 = math.min(cols, i + far);
        b0 = d0 = math.max(0, j - 1);
        b1 = d1 = math.min(rows, j + 2);
      } else {
        b0 = math.max(0, j - far);
        b1 = d0 = j;
        d1 = math.min(rows, j + far);
        a0 = c0 = math.max(0, i - 1);
        a1 = c1 = math.min(cols, i + 2);
      }
      var most = 0.0;
      for (final c in const [0, 1, 2, 4]) {
        final d = (mean(c, a0, b0, a1, b1) - mean(c, c0, d0, c1, d1)).abs();
        if (d > most) most = d;
      }
      return most;
    }

    // Only where it changes most, and only if it does.
    Float64List lines({required bool across}) {
      final raw = Float64List(w * (rows + 1));
      for (var j = across ? 0 : 1; j < rows; j++) {
        for (var i = across ? 1 : 0; i < cols; i++) {
          raw[j * w + i] = change(i, j, across: across);
        }
      }
      final out = Float64List(w * (rows + 1));
      final next = across ? 1 : w;
      final end = across ? cols : rows;
      for (var j = across ? 0 : 1; j < rows; j++) {
        for (var i = across ? 1 : 0; i < cols; i++) {
          final at = j * w + i, k = raw[at], place = across ? i : j;
          var best = k > 0.14;
          for (var d = 1; d <= 3 && best; d++) {
            if (place - d > 0 && raw[at - d * next] > k) best = false;
            if (place + d < end && raw[at + d * next] >= k) best = false;
          }
          if (best) out[at] = k;
        }
      }
      return out;
    }

    final upright = lines(across: true), level = lines(across: false);
    final leaves = <(int, int, int, int)>[];
    void cut(int i0, int j0, int i1, int j1) {
      var best = 0.55, where = -1;
      var across = true;
      for (var i = i0 + 1; i < i1; i++) {
        var sum = 0.0;
        for (var j = j0; j < j1; j++) {
          sum += upright[j * w + i];
        }
        if (sum > best) (best, where, across) = (sum, i, true);
      }
      for (var j = j0 + 1; j < j1; j++) {
        var sum = 0.0;
        for (var i = i0; i < i1; i++) {
          sum += level[j * w + i];
        }
        if (sum > best) (best, where, across) = (sum, j, false);
      }
      if (where < 0) {
        final du = (i1 - i0) / cols * wide, dv = (j1 - j0) / rows * long;
        if (math.max(du, dv) <= _most) {
          leaves.add((i0, j0, i1, j1));
          return;
        }
        across = du > dv;
        where = across ? (i0 + i1) ~/ 2 : (j0 + j1) ~/ 2;
      }
      if (across) {
        cut(i0, j0, where, j1);
        cut(where, j0, i1, j1);
      } else {
        cut(i0, j0, i1, where);
        cut(i0, where, i1, j1);
      }
    }

    cut(0, 0, cols, rows);
    final owner = Int32List(cols * rows);
    for (final (i0, j0, i1, j1) in leaves) {
      for (var j = j0; j < j1; j++) {
        owner.fillRange(j * cols + i0, j * cols + i1, _faces.length);
      }
      // Its middle, as its sides have some of what is beside it.
      final di = i1 - i0 > 4 ? 1 : 0, dj = j1 - j0 > 4 ? 1 : 0;
      double look(int c) => mean(c, i0 + di, j0 + dj, i1 - di, j1 - dj);
      _faces.add(
        Face(
          look(4) > 0.5 ? isLit : 0,
          [
            for (final (i, j) in [(i0, j0), (i1, j0), (i1, j1), (i0, j1)])
              to(i / cols, j / rows),
          ],
          normal,
          normal,
          tone: look(3),
          ink: V(look(0), look(1), look(2)),
          size: (i1 - i0) * (j1 - j0) * step * step,
        )..thin = math.min(i1 - i0, j1 - j0) < 5,
      );
    }
    _panels.add(Panel(cols, rows, owner, to, normal));
  }

  /// Finds out of what the faces of a shape are: those that look alike, by less
  /// than [apart], are of the same. Where two kinds meet on one face there is a
  /// line.
  void _settle(double apart) {
    final kinds = <({V ink, List<Face> of})>[];
    var most = 0.0;
    for (final face in [..._faces]..sort((a, b) => b.size.compareTo(a.size))) {
      ({V ink, List<Face> of})? near;
      var least = apart;
      for (final kind in kinds) {
        final d = kind.ink - face.ink;
        final far = math.max(d.x.abs(), math.max(d.y.abs(), d.z.abs()));
        if (far < least && kind.of.first.what == face.what) {
          near = kind;
          least = far;
        }
      }
      if (near == null) {
        kinds.add((ink: face.ink, of: [face]));
      } else {
        near.of.add(face);
      }
    }
    for (final (index, (ink: _, :of)) in kinds.indexed) {
      var size = 0.0, tone = 0.0;
      var ink = const V(0, 0, 0);
      for (final face in of) {
        size += face.size;
        tone += face.tone * face.size;
        ink += face.ink * face.size;
      }
      final stuff = stuffOf(ink * (1 / size));
      if (size > most) {
        most = size;
        _mostly = stuff;
      }
      for (final face in of) {
        face
          ..kind = index
          ..stuff = stuff;
        items.add(
          Item(
            face.what | (face.what & isLit != 0 ? 0 : stuff),
            face.at,
            face.a,
            face.b,
            shade: List.filled(4, tone / size),
          ),
        );
      }
    }
    for (final panel in _panels) {
      panel.outline(_faces, (from, to) {
        _line(from, to, panel.normal, panel.normal, 0.8);
      });
    }
    _faces.clear();
    _panels.clear();
  }

  void _box(
    Box box,
    V Function(double, double, double) world,
    V Function(double, double, double) way,
  ) {
    final h = [box.hx, box.hy, box.hz];
    V turned(int axis, double s, double u, double v) {
      // The two axes that follow this one.
      final p = [0.0, 0.0, 0.0];
      p[axis] = s * h[axis];
      p[(axis + 1) % 3] = u;
      p[(axis + 2) % 3] = v;
      return V(p[0], p[1], p[2]);
    }

    for (var axis = 0; axis < 3; axis++) {
      final hu = h[(axis + 1) % 3], hv = h[(axis + 2) % 3];
      for (final s in const [1.0, -1.0]) {
        final face = axis * 2 + (s > 0 ? 0 : 1);
        final normal = way(
          axis == 0 ? s : 0,
          axis == 1 ? s : 0,
          axis == 2 ? s : 0,
        );
        _panel(
          shape: box,
          face: face,
          wide: 2 * hu,
          long: 2 * hv,
          // Not the worn edge, which would make every small face a light one.
          from: (s1, t) => turned(
            axis,
            s,
            hu * (2 * s1 - 1).clamp(-0.94, 0.94),
            hv * (2 * t - 1).clamp(-0.94, 0.94),
          ),
          to: (s1, t) {
            final p = turned(axis, s, hu * (2 * s1 - 1), hv * (2 * t - 1));
            return world(p.x, p.y, p.z);
          },
          normal: normal,
        );
      }
    }
    _settle(0.17);
    // Its edges, each between two faces.
    final thin = h.reduce(math.min);
    for (var axis = 0; axis < 3; axis++) {
      final u = (axis + 1) % 3, v = (axis + 2) % 3;
      // Both edges of a thin sheet would lie on each other.
      final weight = h[u] < 0.004 || h[v] < 0.004
          ? 0.5
          : thin < 0.008
          ? 0.75
          : 1.0;
      if (h[axis] < 0.004) continue;
      for (final su in const [-1.0, 1.0]) {
        for (final sv in const [-1.0, 1.0]) {
          V on(double k) {
            final p = [0.0, 0.0, 0.0];
            p[axis] = k * h[axis];
            p[u] = su * h[u];
            p[v] = sv * h[v];
            return world(p[0], p[1], p[2]);
          }

          V out(int i, double s) =>
              way(i == 0 ? s : 0, i == 1 ? s : 0, i == 2 ? s : 0);
          _line(on(-1), on(1), out(u, su), out(v, sv), weight);
        }
      }
    }
  }

  /// A line in pieces, as something may cover a part of it.
  void _line(V from, V to, V a, V b, double weight, {int what = isLine}) {
    final parts = math.max(1, ((to - from).length / _most).ceil());
    for (var i = 0; i < parts; i++) {
      items.add(
        Item(
          what,
          [
            from + (to - from) * (i / parts),
            from + (to - from) * ((i + 1) / parts),
          ],
          a,
          b,
          shade: List.filled(4, weight),
        ),
      );
    }
  }

  /// A thing from the lathe, from its foot to its top: heights and radii.
  void _turned(
    Placed shape,
    List<(double, double)> profile,
    V Function(double, double, double) world,
    V Function(double, double, double) way, {
    bool round = false,
    int what = 0,
  }) {
    final wide = profile.map((p) => p.$2).reduce(math.max);
    final sides = wide < 0.006
        ? 6
        : wide < 0.03
        ? 12
        : wide < 0.1
        ? 20
        : 32;
    double angle(int i) => 2 * math.pi * i / sides;
    V on(double y, double r, int i) =>
        world(r * math.sin(angle(i)), y, r * math.cos(angle(i)));
    final glass = what & isGlass != 0;
    for (var j = 0; j + 1 < profile.length; j++) {
      final (y0, r0) = profile[j];
      final (y1, r1) = profile[j + 1];
      final l = math.sqrt((r1 - r0) * (r1 - r0) + (y1 - y0) * (y1 - y0));
      if (l < 1e-6) continue;
      final out = (y1 - y0) / l, up = -(r1 - r0) / l;
      V normal(int i) =>
          way(out * math.sin(angle(i)), up, out * math.cos(angle(i)));
      for (var i = 0; i < sides; i++) {
        final (:tone, :lit, :ink) = glass
            ? (tone: 0.6, lit: 0.0, ink: const V(0, 0, 0))
            : _look(
                shape,
                0,
                (u, v) =>
                    (r0 + (r1 - r0) * v) *
                    math.sin(angle(i) + u * 2 * math.pi / sides),
                (u, v) => y0 + (y1 - y0) * v,
                (u, v) =>
                    (r0 + (r1 - r0) * v) *
                    math.cos(angle(i) + u * 2 * math.pi / sides),
                16,
              );
        _faces.add(
          Face(
            what | (lit > 0.5 ? isLit : 0),
            [on(y0, r0, i), on(y0, r0, i + 1), on(y1, r1, i + 1), on(y1, r1, i)],
            normal(i),
            normal(i + 1),
            tone: tone,
            ink: ink,
            size: l * (r0 + r1),
          ),
        );
        // Where it turns away from the eye there is a line.
        if (wide > 0.006) {
          final a = normal(i);
          _line(
            on(y0, r0, i),
            on(y1, r1, i),
            a,
            a,
            glass ? 0.7 : 1,
            what: isSeam,
          );
        }
      }
    }
    if (round) return _settle(0.32);
    for (final (y, r, s) in [
      (profile.first.$1, profile.first.$2, -1.0),
      (profile.last.$1, profile.last.$2, 1.0),
    ]) {
      if (r < 0.002) continue;
      final flat = way(0, s, 0);
      final rings = math.max(1, (r / _most).ceil());
      for (var i = 0; i < sides; i++) {
        final side = way(math.sin(angle(i) + math.pi / sides), 0,
            math.cos(angle(i) + math.pi / sides));
        if (r > 0.005) _line(on(y, r, i), on(y, r, i + 1), flat, side, 0.9);
        if (glass) continue;
        for (var j = 0; j < rings; j++) {
          final from = r * j / rings, to = r * (j + 1) / rings;
          final (:tone, :lit, :ink) = _look(
            shape,
            s > 0 ? 1 : 2,
            (u, v) =>
                (from + (to - from) * v) *
                math.sin(angle(i) + u * 2 * math.pi / sides),
            (u, v) => y,
            (u, v) =>
                (from + (to - from) * v) *
                math.cos(angle(i) + u * 2 * math.pi / sides),
            16,
          );
          _faces.add(
            Face(
              what | (lit > 0.5 ? isLit : 0),
              [on(y, from, i), on(y, from, i + 1), on(y, to, i + 1), on(y, to, i)],
              flat,
              flat,
              tone: tone,
              ink: ink,
              size: to * to - from * from,
            ),
          );
        }
      }
    }
    _settle(0.32);
  }

  void _convex(
    Convex solid,
    V Function(double, double, double) world,
    V Function(double, double, double) way,
  ) {
    final p = solid.planes;
    final count = p.length ~/ 4;
    V normal(int i) => V(p[i * 4], p[i * 4 + 1], p[i * 4 + 2]);
    for (var i = 0; i < count; i++) {
      final n = normal(i);
      final u = (n.y.abs() < 0.9 ? V(n.z, 0, -n.x) : const V(1, 0, 0)).unit;
      final v = V(
        n.y * u.z - n.z * u.y,
        n.z * u.x - n.x * u.z,
        n.x * u.y - n.y * u.x,
      );
      // A large square, cut by all the others.
      var face = [
        for (final (a, b) in const [(-2.0, -2.0), (2.0, -2.0), (2.0, 2.0), (-2.0, 2.0)])
          (n * p[i * 4 + 3] + u * a + v * b, -1),
      ];
      for (var j = 0; j < count && face.isNotEmpty; j++) {
        if (j == i) continue;
        final m = normal(j), d = p[j * 4 + 3];
        final next = <(V, int)>[];
        for (var k = 0; k < face.length; k++) {
          final (a, edge) = face[k];
          final (b, _) = face[(k + 1) % face.length];
          final da = m.dot(a) - d, db = m.dot(b) - d;
          if (da <= 1e-9) {
            next.add((a, edge));
            if (db > 1e-9) next.add((a + (b - a) * (da / (da - db)), j));
          } else if (db <= 1e-9) {
            next.add((a + (b - a) * (da / (da - db)), edge));
          }
        }
        face = next;
      }
      if (face.length < 3) continue;
      final out = way(n.x, n.y, n.z);
      V to(V q) => world(q.x, q.y, q.z);
      for (var k = 0; k < face.length; k++) {
        final (a, edge) = face[k];
        final (b, _) = face[(k + 1) % face.length];
        if (edge > i) {
          final m = normal(edge);
          _line(to(a), to(b), out, way(m.x, m.y, m.z), 1);
        }
      }
      void split(V a, V b, V c, V d) {
        V at(double s, double t) =>
            (a + (b - a) * s) * (1 - t) + (d + (c - d) * s) * t;
        _panel(
          shape: solid,
          face: i,
          wide: math.max((b - a).length, (c - d).length),
          long: math.max((d - a).length, (c - b).length),
          from: (s, t) =>
              at(s.clamp(0.03, 0.97).toDouble(), t.clamp(0.03, 0.97).toDouble()),
          to: (s, t) => to(at(s, t)),
          normal: out,
        );
      }

      final q = [for (final (at, _) in face) at];
      if (q.length == 4) {
        split(q[0], q[1], q[2], q[3]);
      } else {
        for (var k = 1; k + 1 < q.length; k += 2) {
          split(q[0], q[k], q[k + 1], q[math.min(k + 2, q.length - 1)]);
        }
      }
    }
    _settle(0.17);
  }

  /// All of these came from a lathe too.
  void _field(
    Field field,
    V Function(double, double, double) world,
    V Function(double, double, double) way,
  ) {
    final glass = field is Glass;
    final profile = <(double, double)>[];
    // How far out it is at this height, if at all.
    double? radius(double y) {
      double? last;
      for (var r = 0.0; r < field.radius; r += 0.002) {
        if (field.sdf(r, y, 0) <= 0) last = r;
      }
      if (last == null) return null;
      var a = last, b = last + 0.002;
      for (var i = 0; i < 16; i++) {
        final m = (a + b) / 2;
        field.sdf(m, y, 0) <= 0 ? a = m : b = m;
      }
      return a;
    }

    const fine = 0.002;
    final all = <(double, double)>[];
    for (var y = -field.radius; y < field.radius; y += fine) {
      final r = radius(y);
      if (r != null) all.add((y, r));
    }
    // Keeps a point where the way turns, and one every so often.
    for (var i = 0; i < all.length; i++) {
      if (i == 0 || i == all.length - 1) {
        profile.add(all[i]);
        continue;
      }
      final (y0, r0) = profile.last;
      final (y1, r1) = all[i + 1];
      final (y, r) = all[i];
      final k = (y - y0) / (y1 - y0);
      final off = (r - (r0 + (r1 - r0) * k)).abs();
      final long = math.sqrt((y1 - y0) * (y1 - y0) + (r1 - r0) * (r1 - r0));
      if (off > 0.0016 || long > 0.05) profile.add(all[i]);
    }
    _turned(field, profile, world, way, what: glass ? isGlass : 0);
  }

  /// How much of the light around it gets to each corner.
  void shadeAll() {
    final hit = Hit()..shadow = true;
    final known = <int, double>{};
    double open(V p, V n) {
      final key = Object.hash(
        (p.x * 400).round(),
        (p.y * 400).round(),
        (p.z * 400).round(),
        (n.x * 8).round(),
        (n.y * 8).round(),
        (n.z * 8).round(),
      );
      return known[key] ??= () {
        const rays = 72;
        var free = 0.0, all = 0.0;
        for (var i = 0; i < rays; i++) {
          final up = _random.nextDouble() * 2 - 1;
          final a = _random.nextDouble() * 2 * math.pi;
          final s = math.sqrt(1 - up * up);
          // Around the normal, and more of it straight away from the face.
          final d = (n + V(s * math.cos(a), up, s * math.sin(a))).unit;
          final o = p + n * 0.004 + _foot;
          hit
            ..t = 0.4
            ..shape = null;
          for (final shape in _solid) {
            shape.hit(o.x, o.y, o.z, d.x, d.y, d.z, hit);
          }
          all++;
          if (hit.shape == null) free++;
        }
        return free / all;
      }();
    }

    for (final item in items) {
      if (item.line || item.what & isGlass != 0) continue;
      final middle = item.middle;
      item.shade = [
        for (final (i, p) in item.at.indexed)
          (item.shade[i] * 0.6 + 0.4) *
              // In a corner it would look into the wall.
              math.pow(
                open(p + (middle - p) * 0.12, i == 0 || i == 3 ? item.a : item.b),
                0.8,
              ),
      ];
    }
  }
}

/// How the app sees it, see `N77Hologram.project`.
class View {
  View(this.turn, double gx, double gy)
    : ex = -0.28 + gx * 0.46,
      ey = 3 - gy * 0.2;
  final double turn, ex, ey;
  static const double ez = 7.5, x = -0.34, y = 0.86 + 0.075, z = 0.8;

  V place(V p) {
    final c = math.cos(turn), s = math.sin(turn);
    return V(x + p.x * c + p.z * s, y + p.y, z + p.z * c - p.x * s);
  }

  V way(V n) {
    final c = math.cos(turn), s = math.sin(turn);
    return V(n.x * c + n.z * s, n.y, n.z * c - n.x * s);
  }

  /// Where it is on a screen of [scale] pixels for a metre, and how near.
  (double, double, double) see(V p, double scale) {
    final w = place(p), k = 1 / (ez - w.z);
    return (
      ((w.x - ex) * k * (ez - z) + ex - x + 0.85) * scale,
      (1.45 - (w.y - ey) * k * (ez - z) - ey + y) * scale,
      k,
    );
  }

  double toward(V normal, V at) {
    final w = place(at);
    return way(normal).dot((V(ex, ey, ez) - w).unit);
  }
}

final List<View> _views = [
  for (final turn in const [-0.10, 0.0, 0.10, 0.22, 0.34])
    for (final (x, y) in const [(0.0, 0.0), (-1.0, -0.6), (1.0, -0.6), (-0.6, 1.0), (0.6, 1.0)])
      View(turn, x, y),
];

/// Calls [found] for every pixel of the item, with how near it is there.
void _draw(
  Item item,
  View view,
  double scale,
  int wide,
  int high,
  void Function(int cell, double near) found,
) {
  final at = [for (final p in item.at) view.see(p, scale)];
  if (item.line) {
    final (x0, y0, k0) = at[0];
    final (x1, y1, k1) = at[1];
    final steps = math.max((x1 - x0).abs(), (y1 - y0).abs()).ceil() + 1;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final x = (x0 + (x1 - x0) * t).floor(), y = (y0 + (y1 - y0) * t).floor();
      if (x < 0 || y < 0 || x >= wide || y >= high) continue;
      // Just before the faces it lies on.
      found(y * wide + x, 1 / (1 / (k0 + (k1 - k0) * t) - 0.004));
    }
    return;
  }
  void corner((double, double, double) a, (double, double, double) b,
      (double, double, double) c) {
    final area = (b.$1 - a.$1) * (c.$2 - a.$2) - (c.$1 - a.$1) * (b.$2 - a.$2);
    if (area.abs() < 1e-6) return;
    final x0 = math.max(0, math.min(a.$1, math.min(b.$1, c.$1)).floor());
    final x1 = math.min(wide - 1, math.max(a.$1, math.max(b.$1, c.$1)).ceil());
    final y0 = math.max(0, math.min(a.$2, math.min(b.$2, c.$2)).floor());
    final y1 = math.min(high - 1, math.max(a.$2, math.max(b.$2, c.$2)).ceil());
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        final px = x + 0.5, py = y + 0.5;
        final u = ((px - a.$1) * (c.$2 - a.$2) - (c.$1 - a.$1) * (py - a.$2)) / area;
        final v = ((b.$1 - a.$1) * (py - a.$2) - (px - a.$1) * (b.$2 - a.$2)) / area;
        if (u < -1e-6 || v < -1e-6 || u + v > 1 + 1e-6) continue;
        found(y * wide + x, a.$3 + (b.$3 - a.$3) * u + (c.$3 - a.$3) * v);
      }
    }
  }

  corner(at[0], at[1], at[2]);
  corner(at[0], at[2], at[3]);
}

bool _turnedAway(Item item, View view) {
  final m = item.middle;
  if (item.what & isSeam != 0) return false;
  return view.toward(item.a, m) <= 0 && view.toward(item.b, m) <= 0;
}

/// What can be seen of [items], the hindmost first.
List<Item> _order(List<Item> items) {
  const scale = 330.0;
  const wide = 560, high = 560;
  final seen = List.filled(items.length, false);
  for (final view in _views) {
    final near = Float64List(wide * high);
    for (final item in items) {
      if (item.line || item.what & isGlass != 0 || _turnedAway(item, view)) continue;
      _draw(item, view, scale, wide, high, (cell, k) {
        if (k > near[cell]) near[cell] = k;
      });
    }
    for (final (i, item) in items.indexed) {
      if (seen[i] || _turnedAway(item, view)) continue;
      _draw(item, view, scale, wide, high, (cell, k) {
        if (near[cell] == 0 || 1 / k < 1 / near[cell] + 0.003) seen[i] = true;
      });
    }
  }
  final left = [for (final (i, item) in items.indexed) if (seen[i]) item];

  // Which one lies before which other one, and how often.
  final before = <int, int>{};
  final n = left.length;
  for (final view in _views) {
    final cells = List<List<(double, int)>?>.filled(wide * high, null);
    for (final (i, item) in left.indexed) {
      if (_turnedAway(item, view)) continue;
      _draw(item, view, scale, wide, high, (cell, k) {
        final list = cells[cell] ??= [];
        if (list.isEmpty || list.last.$2 != i) list.add((k, i));
      });
    }
    for (final list in cells) {
      if (list == null || list.length < 2) continue;
      list.sort((a, b) => a.$1.compareTo(b.$1));
      for (var j = 0; j + 1 < list.length; j++) {
        // What lies in one plane has no order.
        if (1 / list[j].$1 - 1 / list[j + 1].$1 < 0.0012) continue;
        final key = list[j].$2 * n + list[j + 1].$2;
        before[key] = (before[key] ?? 0) + 1;
      }
    }
  }
  final after = List.generate(n, (_) => <(int, int)>[]);
  final weight = List.filled(n, 0), count = List.filled(n, 0);
  for (final MapEntry(:key, :value) in before.entries) {
    after[key ~/ n].add((key % n, value));
    weight[key % n] += value;
    count[key % n]++;
  }
  // Faces first and lines last, where it does not matter.
  final done = List.filled(n, false);
  final ready = [for (var i = 0; i < n; i++) if (count[i] == 0) i];
  final out = <Item>[];
  var broken = 0;
  while (out.length < n) {
    int next;
    if (ready.isNotEmpty) {
      next = ready.removeLast();
      if (done[next]) continue;
    } else {
      // Some that go round each other: give up what matters least, among those
      // that wait for nobody else.
      next = -1;
      for (final i in _knot(n, after, done)) {
        if (next < 0 || weight[i] < weight[next]) next = i;
      }
      broken += weight[next];
    }
    done[next] = true;
    out.add(left[next]);
    for (final (to, value) in after[next]) {
      if (done[to]) continue;
      weight[to] -= value;
      if (--count[to] == 0) ready.add(to);
    }
  }
  print('  ${items.length} items, $n can be seen, $broken pixels out of order');
  return out;
}

/// A group of items that wait for each other and for no other one.
List<int> _knot(int n, List<List<(int, int)>> after, List<bool> done) {
  // In the order in which they are left (Kosaraju), the last one is in it.
  final seen = List.filled(n, false);
  var last = -1;
  void walk(int from, void Function(int) left, List<List<int>>? back) {
    final path = <(int, int)>[(from, 0)];
    seen[from] = true;
    while (path.isNotEmpty) {
      final (at, i) = path.removeLast();
      final count = back == null ? after[at].length : back[at].length;
      if (i == count) {
        left(at);
        continue;
      }
      path.add((at, i + 1));
      final to = back == null ? after[at][i].$1 : back[at][i];
      if (!seen[to] && !done[to]) {
        seen[to] = true;
        path.add((to, 0));
      }
    }
  }

  for (var i = 0; i < n; i++) {
    if (!seen[i] && !done[i]) walk(i, (at) => last = at, null);
  }
  final back = List.generate(n, (_) => <int>[]);
  for (var i = 0; i < n; i++) {
    if (done[i]) continue;
    for (final (to, _) in after[i]) {
      back[to].add(i);
    }
  }
  seen.fillRange(0, n, false);
  final knot = <int>[];
  walk(last, knot.add, back);
  return knot;
}

Uint8List _pack(Body body, List<Item> items) {
  final data = ByteData(items.length * itemBytes);
  for (final (i, item) in items.indexed) {
    final to = i * itemBytes;
    data.setUint8(to, item.what);
    for (var j = 0; j < 4; j++) {
      data.setUint8(to + 1 + j, (item.shade[j].clamp(0, 1) * 255).round());
    }
    for (final (j, n) in [item.a, item.b].indexed) {
      data
        ..setInt8(to + 5 + j * 3, (n.x * 127).round())
        ..setInt8(to + 6 + j * 3, (n.y * 127).round())
        ..setInt8(to + 7 + j * 3, (n.z * 127).round());
    }
    data.setUint8(
      to + 11,
      (item.middle.y / body.top * 255).round().clamp(0, 255),
    );
    for (var j = 0; j < 4; j++) {
      final p = item.at[math.min(j, item.at.length - 1)];
      int part(double v) => (v / 1.2 * 32767).round().clamp(-32767, 32767);
      data
        ..setInt16(to + 12 + j * 6, part(p.x), Endian.little)
        ..setInt16(to + 14 + j * 6, part(p.y), Endian.little)
        ..setInt16(to + 16 + j * 6, part(p.z), Endian.little);
    }
  }
  return data.buffer.asUint8List();
}

Future<void> main(List<String> args) async {
  final clock = Stopwatch()..start();
  final bodies = await Future.wait([
    for (final name in names)
      Isolate.run(() {
        final body = Body(name);
        print('$name: ${body.top.toStringAsFixed(2)} m');
        // What nobody sees needs no shade.
        final items = _order(body.items);
        body.items
          ..clear()
          ..addAll(items);
        body.shadeAll();
        return _pack(body, items);
      }),
  ]);
  final head = ByteData(names.length * 4);
  for (final (i, body) in bodies.indexed) {
    head.setUint32(i * 4, body.length ~/ itemBytes, Endian.little);
  }
  final out = BytesBuilder()..add(head.buffer.asUint8List());
  bodies.forEach(out.add);
  final bytes = out.takeBytes();
  File(args[0]).writeAsBytesSync(bytes);
  print('${bytes.length ~/ 1024} KB, ${clock.elapsed.inSeconds} s');
  if (args.length > 1) _preview(bodies, args[1]);
}

/// All of them next to each other, much as the app draws them.
void _preview(List<Uint8List> bodies, String to) {
  const size = 760, over = 2;
  final image = img.Image(width: size * bodies.length, height: size);
  for (final (index, bytes) in bodies.indexed) {
    const wide = size * over;
    final view = View(0.12, 0, 0);
    final ink = Float64List(wide * wide * 3);
    for (var i = 0; i < ink.length; i += 3) {
      ink
        ..[i] = 9
        ..[i + 1] = 13
        ..[i + 2] = 18;
    }
    final data = ByteData.sublistView(bytes);
    for (var i = 0; i < bytes.length; i += itemBytes) {
      final what = data.getUint8(i);
      V normal(int at) => V(
        data.getInt8(at) / 127,
        data.getInt8(at + 1) / 127,
        data.getInt8(at + 2) / 127,
      );
      final item = Item(
        what,
        [
          for (var j = 0; j < (what & 3 != 0 ? 2 : 4); j++)
            V(
              data.getInt16(i + 12 + j * 6, Endian.little) / 32767 * 1.2,
              data.getInt16(i + 14 + j * 6, Endian.little) / 32767 * 1.2,
              data.getInt16(i + 16 + j * 6, Endian.little) / 32767 * 1.2,
            ),
        ],
        normal(i + 5),
        normal(i + 8),
        shade: [for (var j = 0; j < 4; j++) data.getUint8(i + 1 + j) / 255],
      );
      final m = item.middle;
      final a = view.toward(item.a, m), b = view.toward(item.b, m);
      double k;
      List<double> color;
      if (item.line) {
        if (what & isSeam != 0) {
          k = (1 - a.abs() / 0.3).clamp(0, 1) * item.shade[0];
        } else {
          if (a <= 0 && b <= 0) continue;
          k = item.shade[0] * 0.9;
        }
        color = [110, 236, 255];
      } else {
        if (a <= 0 && b <= 0) continue;
        final n = view.way((item.a + item.b) * 0.5);
        final light = 0.4 + 0.6 * math.max(0, n.dot(const V(0.42, 0.78, 0.46)));
        final shade = item.shade.reduce((a, b) => a + b) / 4 * light;
        final rim = math.pow(1 - math.max(a, b).clamp(0, 1), 3);
        final s = shade * 0.75 + rim * 0.35;
        color = what & isLit != 0
            ? [255, 214, 110]
            : switch (what & brass) {
                pages => [30 + 210 * s, 90 + 165 * s, 100 + 155 * s],
                roof => [10 + 40 * s, 40 + 110 * s, 90 + 150 * s],
                brass => [60 + 190 * s, 60 + 130 * s, 30 + 70 * s],
                _ => [8 + 20 * s, 40 + 90 * s, 54 + 100 * s],
              };
        k = what & isGlass != 0 ? 0.10 + 0.3 * rim : 0.94;
      }
      if (k <= 0) continue;
      _draw(item, view, size * over / 1.7, wide, wide, (cell, _) {
        for (var c = 0; c < 3; c++) {
          ink[cell * 3 + c] += (color[c] - ink[cell * 3 + c]) * k;
        }
      });
    }
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        double c(int i) {
          var sum = 0.0;
          for (var a = 0; a < over; a++) {
            for (var b = 0; b < over; b++) {
              sum += ink[((y * over + a) * wide + x * over + b) * 3 + i];
            }
          }
          return sum / over / over;
        }

        image.setPixelRgb(index * size + x, y, c(0).round(), c(1).round(), c(2).round());
      }
    }
  }
  File(to).writeAsBytesSync(img.encodePng(image));
}
