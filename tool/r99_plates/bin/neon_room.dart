// dart run bin/neon_room.dart <samples> <light.jpg> <more.jpg> <even.jpg> [preview.png] [width]
//
// Traces the room of 2077, once for each light that is in it, so that the app
// can turn them up and down. In the first picture red is the light of the
// window, green that of the projector and blue that of the lamps in the room.
// In the second one red is the sun, green how much of the city is mirrored
// there, and blue what is glass, or for the projector what is there at all.
// The third one is the room in even light, as bright walls behind the viewer
// give it by day. The projector stands below the room, because it moves against
// it. The width is that of the picture; the plate is `roomWide` times as wide.
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:r99_plates/neon/frame.dart';
import 'package:r99_plates/neon/room.dart';
import 'package:r99_plates/neon/solid.dart';
import 'package:r99_plates/tracer.dart' show Rng;

const int parts = 7;
const double most = 2;

/// Where the projector is in the picture, in parts of it.
const double partLeft = 0.375, partRight = 0.595, partTop = 0.585, partLow = 0.895;

class _Eye {
  _Eye(int seed) : rng = Rng(seed);

  final Tree room = Tree(walls()),
      thing = Tree(projector()),
      all = Tree([...walls(), ...projector()]);
  final Rng rng;
  final Met _met = Met(), _next = Met(), _dark = Met();
  final Skin _skin = Skin(), _other = Skin();
  final Float64List out = Float64List(parts);

  static final List<double> _sun = () {
    const d = [0.60, 0.60, -0.52];
    final l = math.sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    return [for (final v in d) v / l];
  }();

  static bool _open(double x, double y) =>
      x > openLeft &&
      x < openRight &&
      y > openLow &&
      y < openHigh &&
      (x - openLeft) + (y - openLow) > openCut &&
      (x - openLeft) + (openHigh - y) > openCut;

  bool _free(double x, double y, double z, double dx, double dy, double dz,
      double far) {
    _dark.t = far;
    all.look(x, y, z, dx, dy, dz, _dark, any: true);
    return _dark.solid == null;
  }

  void _paint(Met m, double x, double y, double z, Skin skin) {
    skin.reset();
    final up = m.ny.abs() > 0.7;
    final k = math.sqrt(m.nx * m.nx + m.nz * m.nz);
    m.solid!.paint(up ? x : (x * m.nz - z * m.nx) / k, y, z, up, skin);
  }

  /// Adds the light that comes straight to a point, times [k].
  void _direct(double x, double y, double z, double nx, double ny, double nz,
      double k) {
    // The window.
    var wx = 0.0, wy = 0.0;
    do {
      wx = openLeft + (openRight - openLeft) * rng.next();
      wy = openLow + (openHigh - openLow) * rng.next();
    } while (!_open(wx, wy));
    const area = (openRight - openLeft) * (openHigh - openLow);
    var dx = wx - x, dy = wy - y, dz = -0.25 - z;
    var d2 = dx * dx + dy * dy + dz * dz, d = math.sqrt(d2);
    dx /= d;
    dy /= d;
    dz /= d;
    var c = nx * dx + ny * dy + nz * dz;
    if (c > 0 && dz < 0 && _free(x, y, z, dx, dy, dz, d)) {
      // More comes from the sky than from the street.
      final sky = 0.55 + 0.75 * smooth(0.4, 3, wy);
      out[0] += k * math.min(c * -dz * area / (math.pi * d2), 1.6) * sky;
    }
    // The picture over the projector.
    final a = 2 * math.pi * rng.next(), r = 0.3 * math.sqrt(rng.next());
    dx = projectorX + math.cos(a) * r - x;
    dy = projectorTop + 0.06 + 0.72 * rng.next() - y;
    dz = projectorZ + math.sin(a) * r - z;
    d2 = dx * dx + dy * dy + dz * dz;
    d = math.sqrt(d2);
    dx /= d;
    dy /= d;
    dz /= d;
    c = nx * dx + ny * dy + nz * dz;
    if (c > 0 && _free(x, y, z, dx, dy, dz, d)) {
      out[1] += k * c * 0.42 / (d2 + 0.05);
    }
    // The line on the floor, and the one over the window.
    final low = rng.next() < 0.5;
    dx = (low ? -8 + 6.4 * rng.next() : openLeft + 0.4 + 5.4 * rng.next()) - x;
    dy = (low ? 0.037 : openHigh + 0.108) - y;
    dz = 0.02 - z;
    d2 = dx * dx + dy * dy + dz * dz;
    d = math.sqrt(d2);
    dx /= d;
    dy /= d;
    dz /= d;
    c = nx * dx + ny * dy + nz * dz;
    if (c > 0 && dz < 0 && _free(x, y, z, dx, dy, dz, d - 0.02)) {
      out[2] += 2 * k * math.min(c * -dz * (low ? 0.085 : 0.03) / (d2 + 0.002), 1);
    }
    // The sun.
    final sx = _sun[0] + (rng.next() - 0.5) * 0.012,
        sy = _sun[1] + (rng.next() - 0.5) * 0.012,
        sz = _sun[2] + (rng.next() - 0.5) * 0.012;
    c = nx * sx + ny * sy + nz * sz;
    if (c > 0) {
      final t = (z + 0.25) / -sz;
      if (_open(x + sx * t, y + sy * t) && _free(x, y, z, sx, sy, sz, t)) {
        out[3] += k * c;
      }
    }
  }

  void _shine(Skin skin, double k) {
    out[2] += k * skin.warm;
    out[1] += k * skin.cool;
  }

  void look(double u, double v, {required bool part}) {
    out.fillRange(0, parts, 0);
    var dx = (u - 0.5) * planeWide;
    var dy = planeMiddle + (0.5 - v) * planeHigh - eyeY;
    var dz = planeZ - eyeZ;
    final l = math.sqrt(dx * dx + dy * dy + dz * dz);
    dx /= l;
    dy /= l;
    dz /= l;
    final m = _met..t = 1e30;
    (part ? thing : room).look(eyeX, eyeY, eyeZ, dx, dy, dz, m);
    if (m.solid == null) {
      if (!part) out[5] = 1;
      return;
    }
    if (part) out[5] = 1;
    var x = eyeX + dx * m.t, y = eyeY + dy * m.t, z = eyeZ + dz * m.t;
    var nx = m.nx, ny = m.ny, nz = m.nz;
    const e = 1e-4;
    x += nx * e;
    y += ny * e;
    z += nz * e;
    final skin = _skin;
    _paint(m, x, y, z, skin);
    _shine(skin, 1);
    var k = skin.tone;
    _direct(x, y, z, nx, ny, nz, k);

    if (skin.gloss > 0.01) {
      final c = dx * nx + dy * ny + dz * nz;
      final wide = skin.rough * 0.05;
      // Ground, not cast: it throws lights out of shape along the way.
      final rx = dx - 2 * c * nx + (rng.next() - 0.5) * wide,
          ry = dy - 2 * c * ny + (rng.next() - 0.5) * wide * 3,
          rz = dz - 2 * c * nz + (rng.next() - 0.5) * wide;
      final f = skin.gloss * (0.05 + 0.95 * math.pow(1 - c.abs(), 5));
      final n = _next..t = 1e30;
      all.look(x, y, z, rx, ry, rz, n);
      if (n.solid == null) {
        out[4] += f;
      } else {
        final qx = x + rx * n.t + n.nx * e,
            qy = y + ry * n.t + n.ny * e,
            qz = z + rz * n.t + n.nz * e;
        _paint(n, qx, qy, qz, _other);
        _shine(_other, f);
        _direct(qx, qy, qz, n.nx, n.ny, n.nz, f * _other.tone);
      }
    }

    for (var turn = 0; turn < 3; turn++) {
      final a = 2 * math.pi * rng.next(), q = rng.next(), r = math.sqrt(q);
      final hx = nx.abs() > 0.5 ? 0.0 : 1.0, hy = 1 - hx;
      var tx = hy * nz, ty = -hx * nz, tz = hx * ny - hy * nx;
      final tl = math.sqrt(tx * tx + ty * ty + tz * tz);
      tx /= tl;
      ty /= tl;
      tz /= tl;
      final sx = ny * tz - nz * ty,
          sy = nz * tx - nx * tz,
          sz = nx * ty - ny * tx;
      final ca = math.cos(a) * r, sa = math.sin(a) * r, cu = math.sqrt(1 - q);
      dx = tx * ca + sx * sa + nx * cu;
      dy = ty * ca + sy * sa + ny * cu;
      dz = tz * ca + sz * sa + nz * cu;
      final n = _next..t = 1e30;
      all.look(x, y, z, dx, dy, dz, n);
      if (turn == 0) out[6] = k * (1 - math.exp(-n.t / 0.8));
      if (n.solid == null) return;
      x += dx * n.t + n.nx * e;
      y += dy * n.t + n.ny * e;
      z += dz * n.t + n.nz * e;
      nx = n.nx;
      ny = n.ny;
      nz = n.nz;
      _paint(n, x, y, z, _other);
      k *= _other.tone;
      if (k < 0.002) return;
      _direct(x, y, z, nx, ny, nz, k);
    }
  }
}

typedef _Job = ({
  double left,
  double top,
  double right,
  double low,
  int w,
  int h,
  bool part,
});

Float32List _rows(_Job job, int from, int step, int spp) {
  final eye = _Eye(from * 7919 + (job.part ? 131 : 13));
  final side = math.sqrt(spp).floor();
  final rows = [for (var y = from; y < job.h; y += step) y];
  final out = Float32List(rows.length * job.w * parts);
  var i = 0;
  for (final y in rows) {
    for (var x = 0; x < job.w; x++) {
      for (var s = 0; s < side * side; s++) {
        final u = (x + (s % side + eye.rng.next()) / side) / job.w;
        final v = (y + (s ~/ side + eye.rng.next()) / side) / job.h;
        eye.look(
          job.left + (job.right - job.left) * u,
          job.top + (job.low - job.top) * v,
          part: job.part,
        );
        for (var c = 0; c < parts; c++) {
          out[i + c] += math.min(eye.out[c], 3) / (side * side);
        }
      }
      i += parts;
    }
  }
  return out;
}

Future<void> main(List<String> args) async {
  final spp = int.parse(args[0]);
  final w = args.length > 5 ? int.parse(args[5]) : 1920;
  final h = w * 9 ~/ 16;
  final clock = Stopwatch()..start();
  final jobs = math.max(1, Platform.numberOfProcessors - 3);
  final _Job whole = (
    left: 0,
    top: 0,
    right: roomWide,
    low: 1,
    w: (w * roomWide).round(),
    h: h,
    part: false,
  );
  final _Job part = (
    left: partLeft,
    top: partTop,
    right: partRight,
    low: partLow,
    w: (w * (partRight - partLeft)).round(),
    h: (h * (partLow - partTop)).round(),
    part: true,
  );
  final light = img.Image(width: whole.w, height: h + part.h);
  final more = img.Image(width: whole.w, height: h + part.h);
  final even = img.Image(width: whole.w, height: h + part.h);
  final cells = <Float32List>[];
  for (final job in [whole, part]) {
    final all = await Future.wait([
      for (var i = 0; i < jobs; i++) Isolate.run(() => _rows(job, i, jobs, spp)),
    ]);
    final cell = Float32List(job.w * job.h * parts);
    cells.add(cell);
    final line = job.w * parts;
    for (var y = 0; y < job.h; y++) {
      cell.setRange(
        y * line,
        (y + 1) * line,
        Float32List.sublistView(all[y % jobs], (y ~/ jobs) * line),
      );
      for (var x = 0; x < job.w; x++) {
        final i = (y * job.w + x) * parts, down = job.part ? h : 0;
        light.setPixelRgb(x, y + down, byteOf(cell[i], most),
            byteOf(cell[i + 1], most), byteOf(cell[i + 2], most));
        more.setPixelRgb(x, y + down, byteOf(cell[i + 3], most),
            byteOf(cell[i + 4], 1), (cell[i + 5] * 255).round());
        final k = byteOf(cell[i + 6], 1);
        even.setPixelRgb(x, y + down, k, k, k);
      }
    }
    stdout.writeln('${clock.elapsed.inMilliseconds / 1000}s');
  }
  var size = 0;
  for (final (picture, to) in [
    (light, args[1]),
    (more, args[2]),
    (even, args[3]),
  ]) {
    final jpg = img.JpegEncoder(quality: 92)
        .encode(picture, chroma: img.JpegChroma.yuv444);
    File(to).writeAsBytesSync(jpg);
    size += jpg.length ~/ 1024;
  }
  stdout.writeln('$size KB');
  if (args.length > 4) _preview(cells, whole, part, args[4]);
}

/// Night over day.
void _preview(List<Float32List> cells, _Job whole, _Job part, String to) {
  final w = whole.w, h = whole.h;
  final out = img.Image(width: w, height: h * 2);
  final px = (partLeft * w / roomWide).round(), py = (partTop * h).round();
  for (var day = 0; day < 2; day++) {
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final c = [0.0, 0.0, 0.0];
        void lay(Float32List cell, int i, bool thing) {
          final a = thing ? cell[i + 5] : 1.0;
          for (var k = 0; k < 3; k++) {
            final sky = day == 1 ? [1.9, 1.95, 2.0][k] : [0.10, 0.16, 0.20][k];
            final holo = [0.05, 0.85, 1.0][k] * (day == 1 ? 0.25 : 0.8);
            final lamp = [1.0, 0.66, 0.34][k] * (day == 1 ? 0.2 : 0.9);
            final sun = day == 1 ? [3.4, 3.0, 2.4][k] : 0.0;
            final city = day == 1 ? [1.2, 1.2, 1.15][k] : [0.14, 0.22, 0.27][k];
            c[k] = c[k] * (1 - a) +
                cell[i] * sky +
                cell[i + 1] * holo +
                cell[i + 2] * lamp +
                cell[i + 3] * sun +
                cell[i + 4] * city +
                cell[i + 6] * day * 1.4 +
                (thing ? 0 : cell[i + 5] * city);
          }
        }

        lay(cells[0], (y * w + x) * parts, false);
        final qx = x - px, qy = y - py;
        if (qx >= 0 && qy >= 0 && qx < part.w && qy < part.h) {
          lay(cells[1], (qy * part.w + qx) * parts, true);
        }
        double tone(double v) =>
            math.pow(1 - math.exp(-v * (day == 1 ? 1.2 : 1.9)), 1 / 2.2) * 255;
        out.setPixelRgb(x, y + day * h, tone(c[0]), tone(c[1]), tone(c[2]));
      }
    }
  }
  File(to).writeAsBytesSync(img.encodePng(out));
}
