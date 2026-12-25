// dart run bin/neon_city.dart <samples> <light.jpg> <lamps.jpg> <more.jpg> <glow.jpg> <tower.jpg> [preview.png] [depth]
//
// Traces the four depths of the city of 2077, one over the other. In the first
// picture red is what the sky lights, green what the sun lights from the right,
// and blue says where there is anything. In the second one red is warm light,
// green is cool light, and blue is how much air lies before it. In the third
// one red is what the sun lights from the left, and green when it is built. The
// fourth one has the lamps of all depths, spread as the air over a city spreads
// them, and the last one the first three once more, for the tower with the time
// alone, as sharp as somebody at the window sees it.
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:r99_plates/neon/city.dart';
import 'package:r99_plates/neon/frame.dart';
import 'package:r99_plates/neon/solid.dart';
import 'package:r99_plates/tracer.dart' show Rng;

const int w = cityWide, h = cityTall;
const int parts = 8;

/// The most light a byte can hold.
const double most = 2;

class _Eye {
  _Eye(this.d, int seed) : tree = Tree(d.solids), rng = Rng(seed);

  final District d;
  final Tree tree;
  final Rng rng;
  final Met _met = Met(), _other = Met();
  final Skin _skin = Skin();
  final Float64List out = Float64List(parts);

  static final List<double> _sun = () {
    const d = [0.86, 0.66, -0.18];
    final l = math.sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    return [for (final v in d) v / l];
  }();

  bool _free(double x, double y, double z, double dx, double dy, double dz,
      [double most = 1e29]) {
    if (dy < 0 && y / -dy < most) return false;
    _other.t = most;
    tree.look(x, y, z, dx, dy, dz, _other, any: true);
    return _other.solid == null;
  }

  static double _sky(double dy) =>
      dy <= 0 ? 0.08 : 0.55 + 0.8 * math.exp(-dy * 3.5);

  void look(double wx, double wy) {
    out.fillRange(0, parts, 0);
    var dx = wx - eyeX, dy = wy - horizon, dz = -eyeZ;
    final l = math.sqrt(dx * dx + dy * dy + dz * dz);
    dx /= l;
    dy /= l;
    dz /= l;
    const oy = eyeHigh;
    final met = _met..t = 1e30;
    tree.look(0, oy, 0, dx, dy, dz, met);
    if (met.solid == null) return;
    out[3] = 1;
    out[7] = met.solid!.turn / 3;
    final t = met.t;
    final x = dx * t, y = oy + dy * t, z = dz * t;
    final nx = met.nx, ny = met.ny, nz = met.nz;
    final up = ny.abs() > 0.7;
    final k = math.sqrt(nx * nx + nz * nz);
    final u = up ? x : (x * nz - z * nx) / k;
    final skin = _skin..reset();
    met.solid!.paint(u, y, z, up, skin);
    out[2] = skin.warm;
    out[4] = skin.cool;
    // Air, more of it near the street.
    out[5] = 1 - math.exp(-t / 1500 * (1 + 1.6 * math.exp(-y / 45)));
    final e = 0.004 + t * 1e-6;
    final qx = x + nx * e, qy = y + ny * e, qz = z + nz * e;
    final tone = skin.tone;

    // The sky.
    final a = 2 * math.pi * rng.next(), q = rng.next(), r = math.sqrt(q);
    final hx = nx.abs() > 0.5 ? 0.0 : 1.0, hy = 1 - hx;
    var tx = hy * nz, ty = -hx * nz, tz = hx * ny - hy * nx;
    final tl = math.sqrt(tx * tx + ty * ty + tz * tz);
    tx /= tl;
    ty /= tl;
    tz /= tl;
    final sx = ny * tz - nz * ty, sy = nz * tx - nx * tz, sz = nx * ty - ny * tx;
    final ca = math.cos(a) * r, sa = math.sin(a) * r, cu = math.sqrt(1 - q);
    final bx = tx * ca + sx * sa + nx * cu,
        by = ty * ca + sy * sa + ny * cu,
        bz = tz * ca + sz * sa + nz * cu;
    if (_free(qx, qy, qz, bx, by, bz, 160)) out[0] = tone * _sky(by);

    // The sun, once from each side: it goes over the city in a day.
    for (final (side, to) in const [(1.0, 1), (-1.0, 6)]) {
      final jx = side * _sun[0] + (rng.next() - 0.5) * 0.02,
          jy = _sun[1] + (rng.next() - 0.5) * 0.02,
          jz = _sun[2] + (rng.next() - 0.5) * 0.02;
      final n = nx * jx + ny * jy + nz * jz;
      if (n > 0 && _free(qx, qy, qz, jx, jy, jz)) out[to] = tone * n;
    }

    if (skin.gloss > 0) {
      final c = dx * nx + dy * ny + dz * nz;
      final wide = 0.02 + skin.rough * 0.3;
      final rx = dx - 2 * c * nx + (rng.next() - 0.5) * wide,
          ry = dy - 2 * c * ny + (rng.next() - 0.5) * wide,
          rz = dz - 2 * c * nz + (rng.next() - 0.5) * wide;
      final f = skin.gloss * (0.06 + 0.94 * math.pow(1 - c.abs(), 4));
      _other.t = 1e29;
      tree.look(qx, qy, qz, rx, ry, rz, _other);
      final solid = _other.solid;
      if (solid == null) {
        out[0] += f * _sky(ry);
      } else {
        // Lamps in dark glass.
        final m = _other;
        final sx = qx + rx * m.t, sy = qy + ry * m.t, sz = qz + rz * m.t;
        final k = math.sqrt(m.nx * m.nx + m.nz * m.nz);
        final up = m.ny.abs() > 0.7;
        skin.reset();
        solid.paint(up ? sx : (sx * m.nz - sz * m.nx) / k, sy, sz, up, skin);
        out[2] += f * skin.warm;
        out[4] += f * skin.cool;
      }
    }

    // The street gives light from below, and signs do from the side.
    final low = math.exp(-y / 26) * (0.6 - 0.4 * ny) * 0.5;
    out[2] += tone * low;
    for (final glow in d.glows) {
      final vx = glow.x - qx, vy = glow.y - qy, vz = glow.z - qz;
      final d2 = vx * vx + vy * vy + vz * vz;
      if (d2 > glow.power * 90) continue;
      final far = math.sqrt(d2);
      final c = (nx * vx + ny * vy + nz * vz) / far;
      if (c <= 0) continue;
      if (rng.next() > 0.5 ||
          !_free(qx, qy, qz, vx / far, vy / far, vz / far, far - glow.wide)) {
        continue;
      }
      final light = 2 * tone * c * glow.power / (d2 + glow.wide * glow.wide);
      out[const [2, 4][glow.kind]] += light;
    }
  }
}

/// A part of the wall in metres, and the pixels it is painted with.
typedef _View = ({
  double left,
  double high,
  double right,
  double low,
  int w,
  int h,
  double soft,
});

const _View _all = (
  left: cityLeft,
  high: cityHigh,
  right: cityRight,
  low: cityLow,
  w: w,
  h: h,
  soft: 1,
);

/// The tower with the time.
const _View _tower = (
  left: towerLeft,
  high: towerHigh,
  right: towerRight,
  low: towerLow,
  w: towerWide,
  h: towerTall,
  soft: 1.1,
);

Float32List _rows(_View view, int index, int from, int step, int spp) {
  final _View(:w, :h) = view;
  final d = city()[index];
  final eye = _Eye(d, from * 7919 + index * 131 + 13);
  final side = math.sqrt(spp).floor();
  final rows = [for (var y = from; y < h; y += step) y];
  final out = Float32List(rows.length * w * parts);
  var i = 0;
  for (final y in rows) {
    for (var x = 0; x < w; x++) {
      for (var s = 0; s < side * side; s++) {
        // Out of focus, as what is far behind the thing on the plinth is.
        final a = 2 * math.pi * eye.rng.next();
        final r = d.soft * view.soft * math.sqrt(eye.rng.next());
        final u = x + (s % side + eye.rng.next()) / side + math.cos(a) * r;
        final v = y + (s ~/ side + eye.rng.next()) / side + math.sin(a) * r;
        eye.look(
          view.left + (view.right - view.left) * u / w,
          view.high - (view.high - view.low) * v / h,
        );
        for (var c = 0; c < parts; c++) {
          out[i + c] += math.min(eye.out[c], 4) / (side * side);
        }
      }
      i += parts;
    }
  }
  return out;
}

Future<Float32List> _trace(_View view, int index, int spp) async {
  final jobs = math.max(1, Platform.numberOfProcessors - 3);
  final line = view.w * parts;
  final all = await Future.wait([
    for (var i = 0; i < jobs; i++)
      Isolate.run(() => _rows(view, index, i, jobs, spp)),
  ]);
  final cell = Float32List(line * view.h);
  for (var y = 0; y < view.h; y++) {
    cell.setRange(
      y * line,
      (y + 1) * line,
      Float32List.sublistView(all[y % jobs], (y ~/ jobs) * line),
    );
  }
  return cell;
}

void _write(
  Float32List cell,
  int w,
  int h,
  (img.Image, int) light,
  (img.Image, int) lamps,
  (img.Image, int) more,
) {
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * parts;
      final a = cell[i + 3];
      light.$1.setPixelRgb(x, y + light.$2, byteOf(cell[i], most),
          byteOf(cell[i + 1], most), (a * 255).round());
      lamps.$1.setPixelRgb(x, y + lamps.$2, byteOf(cell[i + 2], most),
          byteOf(cell[i + 4], most), (cell[i + 5] * 255).round());
      more.$1.setPixelRgb(x, y + more.$2, byteOf(cell[i + 6], most),
          a < 0.01 ? 0 : (cell[i + 7] / a * 255).round(), 0);
    }
  }
}

Future<void> main(List<String> args) async {
  final spp = int.parse(args[0]);
  final only = args.length > 7 ? int.parse(args[7]) : null;
  final clock = Stopwatch()..start();
  final count = city().length;
  final light = img.Image(width: w, height: h * count);
  final lamps = img.Image(width: w, height: h * count);
  final more = img.Image(width: w, height: h * count);
  final cells = <Float32List>[];
  for (var d = 0; d < count; d++) {
    if (only != null && only != d) {
      cells.add(Float32List(w * h * parts));
      continue;
    }
    final cell = await _trace(_all, d, spp);
    cells.add(cell);
    _write(cell, w, h, (light, d * h), (lamps, d * h), (more, d * h));
    stdout.writeln('${city()[d].name} ${clock.elapsed.inMilliseconds / 1000}s');
  }
  final tower = img.Image(width: towerWide, height: towerTall * 3);
  if (only == null || only == towerRow) {
    _write(
      await _trace(_tower, towerRow, spp),
      towerWide,
      towerTall,
      (tower, 0),
      (tower, towerTall),
      (tower, towerTall * 2),
    );
    stdout.writeln('tower ${clock.elapsed.inMilliseconds / 1000}s');
  }
  var size = 0;
  for (final (picture, to, quality) in [
    (light, args[1], 91),
    (lamps, args[2], 91),
    (more, args[3], 82),
    (_glow(cells), args[4], 90),
    (tower, args[5], 90),
  ]) {
    final jpg = img.JpegEncoder(quality: quality)
        .encode(picture, chroma: img.JpegChroma.yuv444);
    File(to).writeAsBytesSync(jpg);
    size += jpg.length ~/ 1024;
  }
  stdout.writeln('$size KB');
  if (args.length > 6) _preview(cells, args[6], only);
}

/// The lamps of all depths in one small picture, once softly spread and once
/// widely.
img.Image _glow(List<Float32List> cells) {
  const small = 4, gw = w ~/ small, gh = h ~/ small;
  final sum = [Float64List(gw * gh), Float64List(gw * gh)];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var warm = 0.0, cool = 0.0;
      for (final cell in cells) {
        final i = (y * w + x) * parts, a = cell[i + 3];
        final clear = 1 - 0.6 * cell[i + 5];
        warm = warm * (1 - a) + math.max(0, cell[i + 2] - 0.12) * clear;
        cool = cool * (1 - a) + math.max(0, cell[i + 4] - 0.12) * clear;
      }
      final to = (y ~/ small) * gw + x ~/ small;
      sum[0][to] += warm / (small * small);
      sum[1][to] += cool / (small * small);
    }
  }
  Float64List spread(Float64List from, double by) {
    final reach = (by * 3).ceil();
    final k = [for (var i = -reach; i <= reach; i++) math.exp(-i * i / (2 * by * by))];
    final all = k.reduce((a, b) => a + b);
    var data = from;
    for (final (dx, dy) in const [(1, 0), (0, 1)]) {
      final out = Float64List(gw * gh);
      for (var y = 0; y < gh; y++) {
        for (var x = 0; x < gw; x++) {
          for (var i = -reach; i <= reach; i++) {
            final px = (x + i * dx).clamp(0, gw - 1), py = (y + i * dy).clamp(0, gh - 1);
            out[y * gw + x] += data[py * gw + px] * k[i + reach] / all;
          }
        }
      }
      data = out;
    }
    return data;
  }

  final near = [for (final s in sum) spread(s, 1.6)];
  final wide = [for (final s in sum) spread(s, 9)];
  final out = img.Image(width: gw, height: gh);
  for (var i = 0; i < gw * gh; i++) {
    double of(int c) => near[c][i] * 0.55 + wide[c][i] * 0.9;
    out.setPixelRgb(i % gw, i ~/ gw, byteOf(of(0), 1), byteOf(of(1), 1), 0);
  }
  return out;
}

/// Night over day, as the app might light them.
void _preview(List<Float32List> cells, String to, int? only) {
  final out = img.Image(width: w, height: h * 2);
  for (var day = 0; day < 2; day++) {
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final up = 1 - y / h;
        final low = day == 1 ? [1.25, 1.12, 0.92] : [0.085, 0.135, 0.17];
        final top = day == 1 ? [0.62, 0.78, 0.92] : [0.010, 0.018, 0.034];
        final t = smooth(0.42, 1.0, up);
        final c = [for (var k = 0; k < 3; k++) low[k] + (top[k] - low[k]) * t];
        for (final cell in cells) {
          final i = (y * w + x) * parts, a = cell[i + 3];
          if (a <= 0) continue;
          for (var k = 0; k < 3; k++) {
            final sky = day == 1 ? [0.50, 0.55, 0.60][k] : [0.045, 0.062, 0.08][k];
            final sun = day == 1 ? [1.9, 1.65, 1.3][k] : [0.03, 0.045, 0.06][k];
            final warm = [1.0, 0.62, 0.28][k] * (day == 1 ? 0.25 : 1.15);
            final cool = [0.10, 0.85, 1.0][k] * (day == 1 ? 0.4 : 1.15);
            final own = cell[i] * sky + cell[i + 1] * sun;
            final lamp = cell[i + 2] * warm + cell[i + 4] * cool;
            final air = cell[i + 5] / a;
            final lit = own / a * (1 - air) + low[k] * air * 0.92;
            c[k] = c[k] * (1 - a) + lit * a + lamp * (1 - air * 0.55);
          }
        }
        double tone(double v) =>
            math.pow(1 - math.exp(-v * (day == 1 ? 1.35 : 1.9)), 1 / 2.2) * 255;
        out.setPixelRgb(x, y + day * h, tone(c[0]), tone(c[1]), tone(c[2]));
      }
    }
  }
  File(to).writeAsBytesSync(img.encodePng(out));
}
