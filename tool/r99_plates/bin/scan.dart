// The objects of the 1999 room as the 2077 one keeps them: points of light on
// their edges and on level cuts through them.
//
// dart run bin/scan.dart <out.scan> [preview.png]
//
// Every object has the same number of points in the same order: level by level
// from the foot up, and around the middle within a level. So point 700 of one
// object is near point 700 of any other, and one can become the other without
// a tangle.
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:r99_plates/scenes.dart';
import 'package:r99_plates/tracer.dart';

const List<String> names = ['home', 'subjects', 'practice', 'mentor', 'focus'];

/// Level cuts, points on each of them, and points on the edges that go with it.
const int levels = 60, cut = 72, edge = 100;
const int each = cut + edge;

/// The box all objects fit in: half its width and depth, and its height, in
/// metres over the plinth.
const double half = 0.72, high = 1.15;

class _Found {
  _Found(this.x, this.y, this.z, this.nx, this.ny, this.nz, this.tone, this.lit, this.of);
  final double x, y, z, nx, ny, nz, tone;
  final bool lit;

  /// The thing it lies on.
  final Shape of;

  /// Half of the line it draws, along the edge or the cut it is on.
  double tx = 0, ty = 0, tz = 0;
}

class _Object {
  _Object(String name) {
    final prop = props(name, false);
    shapes = prop.shapes;
  }
  late final List<Shape> shapes;
  final Hit _hit = Hit();
  final Surf _surf = Surf();

  _Found? look(
    double ox,
    double oy,
    double oz,
    double dx,
    double dy,
    double dz,
  ) {
    final h = _hit
      ..t = 1e30
      ..shape = null;
    for (final shape in shapes) {
      shape.hit(ox, oy, oz, dx, dy, dz, h);
    }
    final shape = h.shape;
    if (shape == null || h.t > 20) return null;
    final x = ox + dx * h.t, y = oy + dy * h.t, z = oz + dz * h.t;
    if (y < plinthTop - 0.004 || y > plinthTop + high) return null;
    if ((x - plinthX).abs() > half || (z - plinthZ).abs() > half) return null;
    shape.tex(h.lx, h.ly, h.lz, h.face, _surf);
    final s = _surf;
    final light = 0.3 * s.er + 0.59 * s.eg + 0.11 * s.eb;
    final tone = 0.3 * s.r + 0.59 * s.g + 0.11 * s.b;
    // The side of it that is seen.
    final f = h.nx * dx + h.ny * dy + h.nz * dz > 0 ? -1.0 : 1.0;
    return _Found(
      x - plinthX,
      y - plinthTop,
      z - plinthZ,
      h.nx * f,
      h.ny * f,
      h.nz * f,
      math.pow(tone.clamp(0, 1), 1 / 2.2).toDouble(),
      light > 0.25,
      shape,
    );
  }
}

bool _breaks(_Found a, _Found? b, double away) {
  if (b == null) return true;
  final turn = a.nx * b.nx + a.ny * b.ny + a.nz * b.nz;
  final dx = b.x - a.x, dy = b.y - a.y, dz = b.z - a.z;
  final step = (dx * a.nx + dy * a.ny + dz * a.nz).abs();
  // The grain of the wood is no edge, but where one thing ends on another is.
  return turn < 0.8 || step > away * 1.8 || !identical(a.of, b.of) || a.lit != b.lit;
}

/// Gives each of [points] the way the edge runs there: the longest way of what
/// [all] has around it. [length] is half of what it draws.
void _follow(List<_Found> points, List<_Found> all, double length) {
  const r = 0.012;
  final cells = <int, List<_Found>>{};
  int cell(int x, int y, int z) => (x + 512) * 1048576 + (y + 512) * 1024 + z + 512;
  for (final p in all) {
    (cells[cell((p.x / r).floor(), (p.y / r).floor(), (p.z / r).floor())] ??= []).add(p);
  }
  for (final p in points) {
    final cx = (p.x / r).floor(), cy = (p.y / r).floor(), cz = (p.z / r).floor();
    var xx = 0.0, xy = 0.0, xz = 0.0, yy = 0.0, yz = 0.0, zz = 0.0, n = 0;
    for (var i = -1; i <= 1; i++) {
      for (var j = -1; j <= 1; j++) {
        for (var k = -1; k <= 1; k++) {
          for (final o in cells[cell(cx + i, cy + j, cz + k)] ?? const <_Found>[]) {
            final x = o.x - p.x, y = o.y - p.y, z = o.z - p.z;
            if (x * x + y * y + z * z > r * r) continue;
            xx += x * x;
            xy += x * y;
            xz += x * z;
            yy += y * y;
            yz += y * z;
            zz += z * z;
            n++;
          }
        }
      }
    }
    if (n < 6) continue;
    // The longest way, by turning any way towards it again and again.
    var x = 0.61, y = 0.52, z = 0.6;
    for (var turn = 0; turn < 24; turn++) {
      final a = xx * x + xy * y + xz * z, b = xy * x + yy * y + yz * z, c = xz * x + yz * y + zz * z;
      final l = math.sqrt(a * a + b * b + c * c) + 1e-20;
      x = a / l;
      y = b / l;
      z = c / l;
    }
    final along = xx * x * x + yy * y * y + zz * z * z + 2 * (xy * x * y + xz * x * z + yz * y * z);
    // In a corner there is no way, and it stays a point.
    final straight = ((along / (xx + yy + zz) - 0.62) / 0.25).clamp(0.0, 1.0);
    p
      ..tx = x * length * straight
      ..ty = y * length * straight
      ..tz = z * length * straight;
  }
}

/// How far the points of the last [_spread] keep apart.
double _apart = 0;

/// Points of [from] that keep their distance, about [count] of them.
List<_Found> _spread(List<_Found> from, int count, math.Random random) {
  from.shuffle(random);
  var low = 0.0005, big = 0.2;
  List<_Found> best = const [];
  for (var tries = 0; tries < 18; tries++) {
    final r = math.sqrt(low * big), kept = <_Found>[];
    final cells = <int, List<_Found>>{};
    int cell(int x, int y, int z) => (x + 512) * 1048576 + (y + 512) * 1024 + z + 512;
    for (final p in from) {
      final cx = (p.x / r).floor(), cy = (p.y / r).floor(), cz = (p.z / r).floor();
      var free = true;
      search:
      for (var i = -1; i <= 1; i++) {
        for (var j = -1; j <= 1; j++) {
          for (var k = -1; k <= 1; k++) {
            for (final o in cells[cell(cx + i, cy + j, cz + k)] ?? const <_Found>[]) {
              final x = o.x - p.x, y = o.y - p.y, z = o.z - p.z;
              if (x * x + y * y + z * z < r * r) {
                free = false;
                break search;
              }
            }
          }
        }
      }
      if (!free) continue;
      kept.add(p);
      (cells[cell(cx, cy, cz)] ??= []).add(p);
    }
    if (kept.length >= count) {
      best = kept;
      low = r;
      _apart = r;
    } else {
      big = r;
    }
  }
  while (best.length > count) {
    best.removeLast();
  }
  return best;
}

double _around(_Found p) => math.atan2(p.x, p.z);

List<(_Found, bool)> _scan(String name) {
  final object = _Object(name), random = math.Random(7);
  double r() => random.nextDouble();
  // How high it is, for the levels to be spread over all of it.
  var top = 0.0;
  for (var i = 0; i < 60000; i++) {
    final x = (r() * 2 - 1) * half, z = (r() * 2 - 1) * half;
    final p = object.look(plinthX + x, plinthTop + 3, plinthZ + z, 0, -1, 0);
    if (p != null && p.y > top) top = p.y;
  }
  // Edges: where a ray and its neighbour do not see the same surface.
  final edges = <_Found>[];
  const near = 0.0035;
  for (var i = 0; i < 1500000; i++) {
    final a = r() * 2 * math.pi, up = r() * 1.5 - 0.35;
    final c = math.sqrt(math.max(0, 1 - up.clamp(-1, 1) * up.clamp(-1, 1)));
    final dx = -math.sin(a) * c, dy = -up.clamp(-1.0, 1.0), dz = -math.cos(a) * c;
    // Two directions across the ray.
    final ux = math.cos(a), uz = -math.sin(a);
    final vx = dy * uz, vy = dz * ux - dx * uz, vz = -dy * ux;
    final s = (r() * 2 - 1) * 0.95, t = (r() * 2 - 1) * 0.95;
    final ox = plinthX - dx * 4 + ux * s + vx * t,
        oy = plinthTop + top / 2 - dy * 4 + vy * t,
        oz = plinthZ - dz * 4 + uz * s + vz * t;
    final p = object.look(ox, oy, oz, dx, dy, dz);
    if (p == null) continue;
    // Comes as close to the edge as it can: a line must not tremble.
    _Found? find(double sx, double sy, double sz) {
      _Found? at(double k) => object.look(
        ox + sx * near * k,
        oy + sy * near * k,
        oz + sz * near * k,
        dx,
        dy,
        dz,
      );
      if (!_breaks(p, at(1), near)) return null;
      var here = 0.0, over = 1.0, best = p;
      for (var i = 0; i < 6; i++) {
        final k = (here + over) / 2, q = at(k);
        if (_breaks(best, q, near * (k - here))) {
          over = k;
        } else {
          here = k;
          best = q!;
        }
      }
      return best;
    }

    final edge = find(ux, 0, uz) ?? find(vx, vy, vz);
    if (edge != null) edges.add(edge);
  }
  final kept = _spread(edges, levels * edge, random)
    ..sort((a, b) => a.y.compareTo(b.y));
  _follow(kept, edges, math.min(_apart * 0.66, _longest));
  print('$name: edge every ${(_apart * 1000).toStringAsFixed(1)} mm');
  final out = <(_Found, bool)>[];
  for (var level = 0; level < levels; level++) {
    final y = top * (level + 0.5) / levels;
    final ring = <_Found>[];
    for (var i = 0; i < 5200; i++) {
      final a = r() * 2 * math.pi, s = (r() * 2 - 1) * 0.95;
      final dx = -math.sin(a), dz = -math.cos(a);
      final p = object.look(
        plinthX - dx * 4 + dz * s,
        plinthTop + y,
        plinthZ - dz * 4 - dx * s,
        dx,
        0,
        dz,
      );
      if (p != null) ring.add(p);
    }
    final some = ring.isEmpty ? <_Found>[] : _spread(ring, math.min(cut, ring.length ~/ 3), random);
    // A cut runs along the surface, and level.
    for (final p in some) {
      final l = math.sqrt(p.nx * p.nx + p.nz * p.nz);
      if (l < 0.05) continue;
      final half = math.min(_apart * 0.34, _longest);
      p
        ..tx = p.nz / l * half
        ..tz = -p.nx / l * half;
    }
    final rim = kept.sublist(level * edge, (level + 1) * edge);
    // A level with nothing in it lends its points to the edges.
    while (some.length < cut) {
      some.add(some.isEmpty ? rim[random.nextInt(rim.length)] : some[random.nextInt(some.length)]);
    }
    some.sort((a, b) => _around(a).compareTo(_around(b)));
    rim.sort((a, b) => _around(a).compareTo(_around(b)));
    out
      ..addAll([for (final p in some) (p, false)])
      ..addAll([for (final p in rim) (p, true)]);
  }
  return out;
}

/// The longest half of a line that fits the file, in metres.
const double _longest = 0.02;

Future<void> main(List<String> args) async {
  final clock = Stopwatch()..start();
  final scans = await Future.wait([
    for (final name in names)
      Isolate.run(() {
        final points = _scan(name);
        final data = ByteData(points.length * 13);
        for (final (i, (p, edge)) in points.indexed) {
          int part(double v, double most) =>
              (v / most * 32767).round().clamp(-32767, 32767);
          data
            ..setInt16(i * 13, part(p.x, 1), Endian.little)
            ..setInt16(i * 13 + 2, part(p.y, 1.2), Endian.little)
            ..setInt16(i * 13 + 4, part(p.z, 1), Endian.little)
            ..setInt8(i * 13 + 6, (p.nx * 127).round())
            ..setInt8(i * 13 + 7, (p.ny * 127).round())
            ..setInt8(i * 13 + 8, (p.nz * 127).round())
            // Its tone, whether it is on an edge, and whether it shines.
            ..setInt8(i * 13 + 10, (p.tx / _longest * 127).round())
            ..setInt8(i * 13 + 11, (p.ty / _longest * 127).round())
            ..setInt8(i * 13 + 12, (p.tz / _longest * 127).round())
            ..setUint8(
              i * 13 + 9,
              (p.tone * 63).round() | (edge ? 64 : 0) | (p.lit ? 128 : 0),
            );
        }
        return data.buffer.asUint8List();
      }),
  ]);
  final out = BytesBuilder();
  for (final scan in scans) {
    out.add(scan);
  }
  final bytes = out.takeBytes();
  File(args[0]).writeAsBytesSync(bytes);
  print('${names.length} × ${levels * each} points, '
      '${bytes.length ~/ 1024} KB, ${clock.elapsed.inSeconds} s');
  if (args.length > 1) _preview(bytes, args[1]);
}

/// All of them next to each other, as the app might draw them.
void _preview(Uint8List bytes, String to) {
  const size = 720;
  final image = img.Image(width: size * names.length, height: size);
  img.fill(image, color: img.ColorRgb8(9, 11, 16));
  final data = ByteData.sublistView(bytes);
  void dot(int n, double x, double y, double k, int r, int g, int b) {
    final fx = x.floor(), fy = y.floor();
    for (var i = 0; i < 2; i++) {
      for (var j = 0; j < 2; j++) {
        final px = fx + i, py = fy + j;
        if (px < 0 || py < 0 || px >= size || py >= size) continue;
        final w = k * (i == 0 ? 1 - x + fx : x - fx) * (j == 0 ? 1 - y + fy : y - fy);
        final p = image.getPixel(n * size + px, py);
        p
          ..r = math.min(255, p.r + r * w)
          ..g = math.min(255, p.g + g * w)
          ..b = math.min(255, p.b + b * w);
      }
    }
  }

  const count = levels * each;
  for (var n = 0; n < names.length; n++) {
    final yaw = 0.16, c = math.cos(yaw), s = math.sin(yaw);
    final far = <int, double>{};
    final all = <(double, double, double, double, int, double, double)>[];
    for (var i = 0; i < count; i++) {
      final at = (n * count + i) * 13;
      double v(int k, double most) => data.getInt16(at + k, Endian.little) / 32767 * most;
      final x = v(0, 1), y = v(2, 1.2), z = v(4, 1);
      final nx = data.getInt8(at + 6) / 127, ny = data.getInt8(at + 7) / 127, nz = data.getInt8(at + 8) / 127;
      final px = x * c + z * s, pz = z * c - x * s;
      final mz = nz * c - nx * s;
      const ey = 1.15, ez = 3.6;
      final k = 3.6 / (ez - pz);
      final sx = size / 2 + px * k * 490, sy = size * 0.86 - (ey + (y - ey) * k) * 490;
      final face = mz * 0.92 + ny * 0.38;
      double t(int k) => data.getInt8(at + k) / 127 * _longest;
      final tx = t(10) * c + t(12) * s;
      all.add((sx, sy, pz, face, bytes[at + 9], tx * k * 490, -t(11) * k * 490));
      final cell = (sx ~/ 9) * 1000 + sy ~/ 9;
      if (face > 0.05 && pz > (far[cell] ?? -9)) far[cell] = pz;
    }
    for (final (sx, sy, z, face, what, tx, ty) in all) {
      final cell = (sx ~/ 9) * 1000 + sy ~/ 9;
      final hidden = z < (far[cell] ?? -9) - 0.05 || face < 0;
      final edge = what & 64 != 0, lit = what & 128 != 0;
      var k = edge ? 1.0 : 0.34 + 0.3 * (what & 63) / 63;
      if (hidden) k *= 0.1;
      final r = lit ? 252 : 60, g = lit ? 238 : 229, b = lit ? 60 : 245;
      final long = math.sqrt(tx * tx + ty * ty), steps = math.max(1, (long * 2).ceil());
      for (var i = 0; i <= steps; i++) {
        final u = steps == 1 ? 0.0 : i / steps * 2 - 1;
        dot(n, sx + tx * u, sy + ty * u, k * 0.8, r, g, b);
      }
    }
  }
  File(to).writeAsBytesSync(img.encodePng(image));
}
