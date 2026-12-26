// dart run bin/town.dart <samples> <town.png> <glow.png>
//
// Traces the five depths of the town for the window. Each one is a cell of the
// atlas, seen from the middle of the room: red is what the sky lights, blue
// what the moon or the sun lights, green is warm light of its own, and alpha
// says where there is anything. The sixth cell holds the clouds.
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:r99_plates/outside.dart';
import 'package:r99_plates/town.dart';
import 'package:r99_plates/tracer.dart';

const int w = TownAtlas.cellWide, h = TownAtlas.cellHigh;

class _Eye {
  _Eye(this.depth, int seed) : rng = Rng(seed);

  final Depth depth;
  final Rng rng;
  final Hit _h = Hit(), _s = Hit();
  final Surf _o = Surf();
  final Float64List out = Float64List(4);

  static final List<double> _sun = () {
    const d = [0.62, 1.0, -0.60];
    final l = math.sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    return [for (final v in d) v / l];
  }();

  bool _free(
    double x,
    double y,
    double z,
    double dx,
    double dy,
    double dz, [
    double most = 1e29,
  ]) {
    _s
      ..t = most
      ..shape = null;
    for (final shape in depth.shapes) {
      shape.hit(x, y, z, dx, dy, dz, _s);
      if (_s.shape != null) return false;
    }
    return true;
  }

  /// The sky is brightest over the roofs.
  static double _sky(double dy) =>
      dy <= 0 ? 0.1 : 0.55 + 0.75 * math.exp(-dy * 4);

  void look(double x, double y) {
    out.fillRange(0, 4, 0);
    const ox = Camera.ex, oy = horizon, oz = Camera.ez;
    var dx = x - ox, dy = y - oy, dz = -oz;
    final l = math.sqrt(dx * dx + dy * dy + dz * dz);
    dx /= l;
    dy /= l;
    dz /= l;
    _h
      ..t = 1e30
      ..shape = null;
    for (final shape in depth.shapes) {
      shape.hit(ox, oy, oz, dx, dy, dz, _h);
    }
    final shape = _h.shape;
    if (shape == null) return;
    out[3] = 1;
    _o.rgb(0.4, 0.4, 0.4);
    shape.tex(_h.lx, _h.ly, _h.lz, _h.face, _o);
    final k = _o.r;
    final nx = _h.nx, ny = _h.ny, nz = _h.nz;
    final px = ox + dx * _h.t, py = oy + dy * _h.t, pz = oz + dz * _h.t;
    final e = 0.002 * depth.scale;
    final qx = px + nx * e, qy = py + ny * e, qz = pz + nz * e;
    out[1] = _o.er;

    // The sky, from a way that the surface sees.
    final a = 2 * math.pi * rng.next(), q = rng.next(), r = math.sqrt(q);
    final ux = nx.abs() > 0.5 ? 0.0 : 1.0, uy = 1 - ux;
    var tx = uy * nz, ty = -ux * nz, tz = ux * ny - uy * nx;
    final tl = math.sqrt(tx * tx + ty * ty + tz * tz);
    tx /= tl;
    ty /= tl;
    tz /= tl;
    final sx = ny * tz - nz * ty,
        sy = nz * tx - nx * tz,
        sz = nx * ty - ny * tx;
    final ca = math.cos(a) * r, sa = math.sin(a) * r, up = math.sqrt(1 - q);
    final bx = tx * ca + sx * sa + nx * up,
        by = ty * ca + sy * sa + ny * up,
        bz = tz * ca + sz * sa + nz * up;
    // In a lane the houses across it take half of the sky.
    if (_free(qx, qy, qz, bx, by, bz)) out[0] = k * _sky(by);

    // Wet slates and dark glass have the sky in them.
    if (shape.gloss > 0) {
      final c = dx * nx + dy * ny + dz * nz;
      final rx = dx - 2 * c * nx + (rng.next() - 0.5) * 0.16,
          ry = dy - 2 * c * ny + (rng.next() - 0.5) * 0.16,
          rz = dz - 2 * c * nz + (rng.next() - 0.5) * 0.16;
      final f = 0.04 + 0.96 * math.pow(1 - c.abs(), 4);
      if (_free(qx, qy, qz, rx, ry, rz))
        out[0] += shape.gloss * f * _sky(ry) * 0.8;
    }

    // The moon or the sun, behind the town on the right.
    final jx = _sun[0] + (rng.next() - 0.5) * 0.04,
        jy = _sun[1] + (rng.next() - 0.5) * 0.04,
        jz = _sun[2] + (rng.next() - 0.5) * 0.04;
    final n = nx * jx + ny * jy + nz * jz;
    if (n > 0 && _free(qx, qy, qz, jx, jy, jz)) out[2] = k * n;

    // Light from the windows on what is beside them.
    for (final lamp in depth.lamps) {
      final vx = lamp.x - qx, vy = lamp.y - qy, vz = lamp.z - qz;
      final d2 = vx * vx + vy * vy + vz * vz;
      if (d2 > lamp.power * 130) continue;
      final d = math.sqrt(d2);
      final c = (nx * vx + ny * vy + nz * vz) / d;
      if (c <= 0) continue;
      out[1] += k * c * lamp.power / (d2 + lamp.power * 0.12) * 0.8;
    }
  }
}

Float32List _rows(int index, int from, int step, int spp) {
  final depth = town()[index];
  final eye = _Eye(depth, from * 7919 + index * 131 + 13);
  final side = math.sqrt(spp).floor();
  final rows = [for (var y = from; y < h; y += step) y];
  final out = Float32List(rows.length * w * 4);
  var i = 0;
  for (final y in rows) {
    for (var x = 0; x < w; x++) {
      for (var s = 0; s < side * side; s++) {
        final u = (x + (s % side + eye.rng.next()) / side) / w;
        final v = (y + (s ~/ side + eye.rng.next()) / side) / h;
        final (px, py) = TownAtlas.wall(u, v);
        eye.look(px, py);
        for (var c = 0; c < 4; c++) {
          out[i + c] += eye.out[c] / (side * side);
        }
      }
      i += 4;
    }
  }
  return out;
}

Future<void> main(List<String> args) async {
  final spp = int.parse(args[0]);
  final clock = Stopwatch()..start();
  final jobs = math.max(1, Platform.numberOfProcessors - 3);
  final count = town().length;
  final atlas = img.Image(
    width: w * TownAtlas.columns,
    height: h * TownAtlas.rows,
    numChannels: 4,
  );
  final glow = img.Image(
    width: w ~/ 4 * TownAtlas.columns,
    height: h ~/ 4 * TownAtlas.rows,
  );
  for (var d = 0; d < count; d++) {
    final parts = await Future.wait([
      for (var i = 0; i < jobs; i++) Isolate.run(() => _rows(d, i, jobs, spp)),
    ]);
    final cell = Float32List(w * h * 4);
    for (var y = 0; y < h; y++) {
      cell.setRange(
        y * w * 4,
        (y + 1) * w * 4,
        Float32List.sublistView(parts[y % jobs], (y ~/ jobs) * w * 4),
      );
    }
    TownAtlas.write(atlas, glow, d, cell);
    stdout.writeln('${town()[d].name} ${clock.elapsed.inMilliseconds / 1000}s');
  }
  TownAtlas.writeClouds(atlas);
  final png = img.encodePng(atlas, level: 9);
  File(args[1]).writeAsBytesSync(png);
  final small = img.encodePng(glow, level: 9);
  File(args[2]).writeAsBytesSync(small);
  stdout.writeln('${png.length ~/ 1024} KB and ${small.length ~/ 1024} KB');
}
