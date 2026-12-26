import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// How the eye sees a point of the thing on the projector.
typedef N77Eye = ({
  /// The turn of the thing, as cosine and sine.
  double c,
  double s,

  /// Where its foot is and where the eye is, in metres of the room.
  double x,
  double y,
  double z,
  double ex,
  double ey,
  double ez,

  /// From a metre in the plane of the picture to the screen.
  double left,
  double top,
  double scale,
});

/// The things on the projector as solids of light: what they are while nothing
/// changes. `tool/r99_plates/bin/body.dart` made them of the solids of 1999.
///
/// Their faces and lines come in the one order in which each covers what is
/// behind it, for an eye that is anywhere in front.
class N77Body {
  N77Body(ByteData data) : _things = _read(data);

  static const int _bytes = 36, _isLine = 1, _isSeam = 2, _isLit = 4;
  static const int _isGlass = 8;

  /// What a face is of, or what a line is on: cloth and wood if it is none of
  /// these.
  static const int _pages = 1, _roof = 2, _brass = 3;

  /// So many steps from the foot to the top may each be there or not.
  static const int levels = 60;

  final List<_Thing> _things;

  int get length => _things.length;

  static List<_Thing> _read(ByteData data) {
    final counts = <int>[];
    var sum = 0;
    // The numbers of the things come first, until all bytes are accounted for.
    while (4 * counts.length + sum * _bytes < data.lengthInBytes) {
      final count = data.getUint32(4 * counts.length, Endian.little);
      counts.add(count);
      sum += count;
    }
    if (4 * counts.length + sum * _bytes != data.lengthInBytes) {
      throw FormatException('not solids: ${data.lengthInBytes} bytes');
    }
    var from = 4 * counts.length;
    return [
      for (final count in counts)
        _Thing(data, (from += count * _bytes) - count * _bytes, count),
    ];
  }

  /// A white field for the faces under a line with soft sides.
  static final ui.Image _ink = () {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (var y = 0; y < 16; y++) {
      final d = (y + 0.5 - 8).abs() / 8;
      final k = math.exp(-d * d * 5) * (1 - d * d * d);
      canvas.drawRect(
        Rect.fromLTWH(0, y.toDouble(), 16, 1),
        Paint()..color = Color.fromRGBO(255, 255, 255, k),
      );
    }
    canvas.drawRect(
      const Rect.fromLTWH(0, 16, 16, 16),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(16, 32);
    } finally {
      picture.dispose();
    }
  }();

  static final Float64List _still = Float64List(16)
    ..[0] = 1
    ..[5] = 1
    ..[10] = 1
    ..[15] = 1;

  /// Draws the thing [index] as far as it is [there] at each level. A light
  /// goes up over it at [band]; [wide] is the width of a line.
  void paint(
    Canvas canvas,
    int index,
    Float32List there, {
    required N77Eye eye,
    required double strength,
    required bool day,
    required double wide,
    required double band,
  }) {
    if (index >= _things.length) return;
    final thing = _things[index];
    final places = thing.places, inks = thing.inks, data = thing.data;
    final N77Eye(:c, :s, :x, :y, :z, :ex, :ey, :ez) = eye;
    // Where the light of the room comes from, for the eye.
    const lx = 0.42, ly = 0.78, lz = 0.46;
    var low = double.infinity, high = -low, left = low, right = -low;
    for (var i = 0; i < thing.count; i++) {
      final p = i * _Thing.parts, q = i * 8, v = i * 4;
      final what = thing.what[i];
      final level = data[p + 10];
      final here = there[(level * (levels - 1)).round()];
      // The way from the middle to the eye, and how much each side looks
      // there.
      final nx = data[p] * c + data[p + 2] * s, ny = data[p + 1];
      final nz = data[p + 2] * c - data[p] * s;
      final mx = data[p + 3] * c + data[p + 5] * s, my = data[p + 4];
      final mz = data[p + 5] * c - data[p + 3] * s;
      final x0 = data[p + 11], y0 = data[p + 12], z0 = data[p + 13];
      final wx = x + x0 * c + z0 * s, wz = z + z0 * c - x0 * s;
      final gx = ex - wx, gy = ey - y - y0, gz = ez - wz;
      final far = 1 / math.sqrt(gx * gx + gy * gy + gz * gz);
      final a = (nx * gx + ny * gy + nz * gz) * far;
      final b = (mx * gx + my * gy + mz * gz) * far;
      final line = what & (_isLine | _isSeam) != 0;
      var k = here;
      if (what & _isSeam != 0) {
        k *= 1 - a.abs() * 3.3;
      } else if (a <= 0 && b <= 0) {
        k = 0;
      }
      if (k <= 0.004) {
        // Nothing to be seen: no larger than a point.
        for (var j = 0; j < 8; j++) {
          places[q + j] = 0;
        }
        inks[v] = inks[v + 1] = inks[v + 2] = inks[v + 3] = 0;
        continue;
      }
      final corners = line ? 2 : 4;
      for (var j = 0; j < corners; j++) {
        final at = p + 11 + j * 3;
        final px = data[at], pz = data[at + 2];
        final vx = x + px * c + pz * s, vz = z + pz * c - px * s;
        final near = (ez - 1) / (ez - vz);
        final sx = eye.left + (ex + (vx - ex) * near) * eye.scale;
        final sy = eye.top - (ey + (y + data[at + 1] - ey) * near) * eye.scale;
        places[q + j * 2] = sx;
        places[q + j * 2 + 1] = sy;
        if (sx < left) left = sx;
        if (sx > right) right = sx;
        if (sy < low) low = sy;
        if (sy > high) high = sy;
      }
      final away = (y0 - band) * 9;
      final pass = away.abs() < 2.5 ? math.exp(-away * away) : 0.0;
      if (line) {
        final ax = places[q], ay = places[q + 1];
        final bx = places[q + 2], by = places[q + 3];
        final dx = bx - ax, dy = by - ay;
        final long = math.sqrt(dx * dx + dy * dy) + 1e-6;
        final ux = -dy / long * wide, uy = dx / long * wide;
        places
          ..[q] = ax - ux
          ..[q + 1] = ay - uy
          ..[q + 2] = bx - ux
          ..[q + 3] = by - uy
          ..[q + 4] = bx + ux
          ..[q + 5] = by + uy
          ..[q + 6] = ax + ux
          ..[q + 7] = ay + uy;
        // Lines on the side that looks away are thinner to the eye.
        k *= data[p + 6] * (day ? 0.92 : 0.72 + 0.28 * pass);
        final alpha = (k.clamp(0.0, 1.0) * 255).toInt() << 24;
        final color = day
            // Light on what is dark.
            ? alpha | (what >> 4 == 0 ? 0xB4DADF : 0x0A3E49)
            : alpha | (pass > 0.4 ? 0xC4FBFF : 0x7BEFFC);
        inks[v] = inks[v + 1] = inks[v + 2] = inks[v + 3] = color;
        continue;
      }
      final lit = what & _isLit != 0, glass = what & _isGlass != 0;
      for (var j = 0; j < 4; j++) {
        final first = j == 0 || j == 3;
        final fx = first ? nx : mx, fy = first ? ny : my, fz = first ? nz : mz;
        final facing = (first ? a : b).clamp(0.0, 1.0);
        final aside = 1 - facing;
        final rim = aside * aside * aside;
        final light = math.max(0.0, fx * lx + fy * ly + fz * lz);
        final shade = data[p + 6 + j] * (0.36 + 0.64 * light);
        final double red, green, blue;
        var alpha = k;
        if (lit) {
          red = 1;
          green = day ? 0.72 : 0.85;
          blue = day ? 0.22 : 0.46;
        } else if (day) {
          final t = shade * 1.12 + 0.10 * pass;
          (red, green, blue) = switch (what >> 4) {
            _pages => (0.52 + 0.60 * t, 0.60 + 0.54 * t, 0.60 + 0.54 * t),
            _roof => (0.08 + 0.46 * t, 0.24 + 0.52 * t, 0.36 + 0.54 * t),
            _brass => (0.25 + 0.75 * t, 0.17 + 0.60 * t, 0.08 + 0.36 * t),
            _ => (0.04 + 0.37 * t, 0.18 + 0.50 * t, 0.23 + 0.49 * t),
          };
          alpha *= glass ? 0.14 + 0.34 * rim : 0.95;
        } else {
          // The projector is below: there it is brightest.
          final t =
              shade * (0.86 + 0.30 * (1 - level) * (1 - level)) +
              rim * 0.30 +
              pass * 0.16;
          (red, green, blue) = switch (what >> 4) {
            _pages => (0.05 + 0.56 * t, 0.20 + 0.72 * t, 0.27 + 0.68 * t),
            _roof => (0.03 + 0.15 * t, 0.08 + 0.64 * t, 0.16 + 0.80 * t),
            _brass => (0.10 + 0.86 * t, 0.09 + 0.63 * t, 0.08 + 0.30 * t),
            _ => (0.015 + 0.10 * t * t, 0.10 + 0.52 * t, 0.14 + 0.60 * t),
          };
          alpha *= glass ? 0.10 + 0.34 * rim : 0.93;
        }
        inks[v + j] =
            (alpha.clamp(0.0, 1.0) * 255).toInt() << 24 |
            (red.clamp(0.0, 1.0) * 255).toInt() << 16 |
            (green.clamp(0.0, 1.0) * 255).toInt() << 8 |
            (blue.clamp(0.0, 1.0) * 255).toInt();
      }
    }
    if (low > high) return;
    final bounds = Rect.fromLTRB(left, low, right, high).inflate(wide * 2 + 1);
    canvas.saveLayer(
      bounds,
      Paint()..color = Color.fromRGBO(0, 0, 0, strength.clamp(0, 1)),
    );
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      places,
      colors: inks,
      textureCoordinates: thing.corners,
      indices: thing.order,
    );
    canvas.drawVertices(
      vertices,
      BlendMode.modulate,
      Paint()
        ..shader = ui.ImageShader(
          _ink,
          TileMode.clamp,
          TileMode.clamp,
          _still,
          filterQuality: FilterQuality.low,
        ),
    );
    vertices.dispose();
    // It is made of lines, as every picture of a projector.
    final step = math.max(1.5, wide * 1.05);
    canvas
      ..drawRect(
        bounds,
        Paint()
          ..blendMode = BlendMode.srcATop
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, step * 2),
            day
                ? const [Color(0x00FFFFFF), Color(0x24FFFFFF)]
                : const [Color(0x00020A10), Color(0x30020A10)],
            const [0.5, 0.5],
            TileMode.repeated,
          ),
      )
      ..restore();
    _halo(canvas, thing, there, eye, strength, day);
  }

  /// The light of its windows in the air before it.
  void _halo(
    Canvas canvas,
    _Thing thing,
    Float32List there,
    N77Eye eye,
    double strength,
    bool day,
  ) {
    final N77Eye(:c, :s, :x, :y, :z, :ex, :ey, :ez) = eye;
    for (final (:at, :size, :level) in thing.lamps) {
      final k =
          there[(level * (levels - 1)).round()] * strength * (day ? 0.35 : 1);
      if (k <= 0) continue;
      final wx = x + at.$1 * c + at.$3 * s, wz = z + at.$3 * c - at.$1 * s;
      final near = (ez - 1) / (ez - wz);
      final middle = Offset(
        eye.left + (ex + (wx - ex) * near) * eye.scale,
        eye.top - (ey + (y + at.$2 - ey) * near) * eye.scale,
      );
      final far = (size * 0.8 + 0.075) * eye.scale;
      canvas.drawCircle(
        middle,
        far,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            middle,
            far,
            [
              Color.fromRGBO(255, 190, 84, 0.42 * k),
              Color.fromRGBO(255, 176, 70, 0.15 * k),
              const Color(0x00FFB046),
            ],
            const [0, 0.45, 1],
          ),
      );
    }
  }
}

class _Thing {
  _Thing(ByteData bytes, int from, this.count)
    : data = Float32List(count * parts),
      what = Uint8List(count),
      places = Float32List(count * 8),
      corners = Float32List(count * 8),
      inks = Int32List(count * 4),
      order = Uint16List(count * 6) {
    if (count * 4 > 65536) throw FormatException('too many faces: $count');
    for (var i = 0; i < count; i++) {
      final at = from + i * N77Body._bytes, p = i * parts;
      final kind = what[i] = bytes.getUint8(at);
      for (var j = 0; j < 6; j++) {
        data[p + j] = bytes.getInt8(at + 5 + j) / 127;
      }
      for (var j = 0; j < 4; j++) {
        data[p + 6 + j] = bytes.getUint8(at + 1 + j) / 255;
      }
      data[p + 10] = bytes.getUint8(at + 11) / 255;
      for (var j = 0; j < 12; j++) {
        data[p + 11 + j] =
            bytes.getInt16(at + 12 + j * 2, Endian.little) / 32767 * 1.2;
      }
      final line = kind & (N77Body._isLine | N77Body._isSeam) != 0;
      corners.setAll(
        i * 8,
        line
            ? const [1.0, 0.0, 15.0, 0.0, 15.0, 16.0, 1.0, 16.0]
            : const [8.0, 24.0, 8.0, 24.0, 8.0, 24.0, 8.0, 24.0],
      );
      order.setAll(i * 6, [
        i * 4, i * 4 + 1, i * 4 + 2, i * 4, i * 4 + 2, i * 4 + 3, //
      ]);
      if (kind & N77Body._isLit != 0) _light(p);
    }
  }

  /// Numbers of an item in memory: two ways it looks, four shades, how far up
  /// it is, and four points.
  static const int parts = 23;

  final int count;
  final Float32List data, places, corners;
  final Uint8List what;
  final Int32List inks;
  final Uint16List order;

  /// What shines, in groups: the middle, half of the size, and how far up.
  final List<({(double, double, double) at, double size, double level})> lamps =
      [];

  void _light(int p) {
    var x = 0.0, y = 0.0, z = 0.0;
    for (var j = 0; j < 4; j++) {
      x += data[p + 11 + j * 3] / 4;
      y += data[p + 12 + j * 3] / 4;
      z += data[p + 13 + j * 3] / 4;
    }
    for (final (i, (:at, :size, :level)) in lamps.indexed) {
      final dx = x - at.$1, dy = y - at.$2, dz = z - at.$3;
      final away = math.sqrt(dx * dx + dy * dy + dz * dz);
      if (away > size + 0.05) continue;
      if (away > size) {
        // Grows just enough to hold it.
        final more = (away - size) / 2, k = more / away;
        lamps[i] = (
          at: (at.$1 + dx * k, at.$2 + dy * k, at.$3 + dz * k),
          size: size + more,
          level: level,
        );
      }
      return;
    }
    lamps.add((at: (x, y, z), size: 0.004, level: data[p + 10]));
  }
}
