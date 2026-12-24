import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/n77/n77_body.dart';
import 'package:studyking/core/widgets/n77/n77_scene.dart';

/// The things of the 1999 room, made of light over the projector.
///
/// While nothing changes they are solids, see [N77Body]. To become another one
/// a thing falls apart into short lines, from the foot up, and these were
/// scanned from the same solids (`tool/r99_plates/bin/scan.dart`): of every
/// thing the same number in the same order, level by level and around the
/// middle within a level. So one becomes the next by moving them, and where
/// they have come to rest it is solid again.
class N77Hologram {
  N77Hologram(ByteData scans, [this._body]) : _objects = _read(scans);

  static final Logger _logger = const Logger('N77Hologram');

  static Future<N77Hologram?> open(AssetBundle bundle) async {
    try {
      final (scans, solids) = await (
        bundle.load('assets/n77/objects.scan'),
        bundle.load('assets/n77/objects.body'),
      ).wait;
      return N77Hologram(scans, N77Body(solids));
    } catch (error, stack) {
      _logger.w('The projector stays dark', error, stack);
      return null;
    }
  }

  static const int levels = 60, each = 172, count = levels * each;
  static const int _bytes = 13;

  /// Numbers of a line in memory: its middle, half of its way, its normal, how
  /// bright it is, and whether it shines by itself.
  static const int _parts = 11;

  /// Where the projector is, in metres of the room, and how far over it the
  /// thing floats.
  static const double _x = -0.34, _y = 0.86, _z = 0.8, _over = 0.075;
  static const double _eyeX = -0.28, _eyeY = 3, _eyeZ = 7.5;
  static const double _wide = 3.9 * 16 / 9, _high = 3.9, _middle = 1.25;

  final List<Float32List> _objects;
  final N77Body? _body;

  /// Two places for what is kept of a change that was given up.
  final List<Float32List> _kept = [
    for (var i = 0; i < 2; i++) Float32List(count * _parts),
  ];

  /// The lines as they were painted last, and how loose each was.
  final Float32List _now = Float32List(count * _parts);
  final Float32List _loose = Float32List(count);
  int _last = 0;

  /// How much of the solids is there at each level: of the one that goes and of
  /// the one that comes.
  final Float32List _old = Float32List(N77Body.levels),
      _new = Float32List(N77Body.levels);

  /// The solids of what was kept, which may not have fallen apart yet.
  final List<int?> _solid = [null, null];
  final List<Float32List> _rest = [
    for (var i = 0; i < 2; i++) Float32List(N77Body.levels),
  ];
  int? _oldThing, _newThing;

  int get objects => _objects.length;

  Float32List _thing(int index) =>
      index < objects ? _objects[index] : _kept[index - objects];

  /// Keeps what was painted last as a thing of its own and gives its number, so
  /// that the next change can start from there.
  int keep() {
    _last = 1 - _last;
    _kept[_last].setAll(0, _now);
    final more = _sum(_new) > _sum(_old);
    _rest[_last].setAll(0, more ? _new : _old);
    _solid[_last] = more ? _newThing : _oldThing;
    return objects + _last;
  }

  static double _sum(Float32List all) => all.fold(0, (a, b) => a + b);

  /// Works out where there are solids, [share] of the way from [from] to [to].
  void _harden(int from, int? to, double share) {
    if (_body == null) return;
    final kept = from >= objects;
    _oldThing = kept ? _solid[from - objects] : from;
    _newThing = to;
    for (var level = 0; level < N77Body.levels; level++) {
      final start = 0.40 * level / N77Body.levels;
      final now = share < 0 ? 1 + share : share;
      // Where the last lines have landed, and where the first ones leave.
      final landed = ((now - start - 0.42) / 0.18).clamp(0.0, 1.0);
      final left = ((now - start) / 0.09).clamp(0.0, 1.0);
      final before = kept ? _rest[from - objects][level] : 1.0;
      if (share < 0) {
        _old[level] = landed;
        _new[level] = 0;
      } else if (to == null || share == 0) {
        _old[level] = before;
        _new[level] = 0;
      } else {
        _old[level] = before * (1 - left);
        _new[level] = landed;
      }
    }
  }

  static List<Float32List> _read(ByteData data) {
    const size = count * _bytes;
    if (data.lengthInBytes % size != 0) {
      throw FormatException('not a scan: ${data.lengthInBytes} bytes');
    }
    return [
      for (var from = 0; from < data.lengthInBytes; from += size)
        _object(data, from),
    ];
  }

  static Float32List _object(ByteData data, int from) {
    final out = Float32List(count * _parts);
    for (var i = 0; i < count; i++) {
      final at = from + i * _bytes, to = i * _parts;
      final what = data.getUint8(at + 9);
      final edge = what & 64 != 0;
      out
        ..[to] = data.getInt16(at, Endian.little) / 32767
        ..[to + 1] = data.getInt16(at + 2, Endian.little) / 32767 * 1.2
        ..[to + 2] = data.getInt16(at + 4, Endian.little) / 32767
        ..[to + 3] = data.getInt8(at + 10) / 127 * 0.02
        ..[to + 4] = data.getInt8(at + 11) / 127 * 0.02
        ..[to + 5] = data.getInt8(at + 12) / 127 * 0.02
        ..[to + 6] = data.getInt8(at + 6) / 127
        ..[to + 7] = data.getInt8(at + 7) / 127
        ..[to + 8] = data.getInt8(at + 8) / 127
        ..[to + 9] = edge ? 1 : 0.09 + 0.15 * (what & 63) / 63
        ..[to + 10] = what & 128 != 0 ? 1 : 0;
    }
    return out;
  }

  final Float32List _places = Float32List(count * 8);
  final Int32List _inks = Int32List(count * 4);
  static final Float32List _corners = () {
    final out = Float32List(count * 8);
    for (var i = 0; i < count * 8; i += 8) {
      out
        ..[i + 2] = _long
        ..[i + 4] = _long
        ..[i + 5] = _tall
        ..[i + 7] = _tall;
    }
    return out;
  }();
  static final Uint16List _order = () {
    final out = Uint16List(count * 6);
    for (var i = 0; i < count; i++) {
      out.setAll(i * 6, [
        i * 4, i * 4 + 1, i * 4 + 2, i * 4, i * 4 + 2, i * 4 + 3, //
      ]);
    }
    return out;
  }();

  static const double _long = 64, _tall = 16;

  /// A line with soft sides and soft ends: of ink, and of light, which has a
  /// glow around it.
  static final ui.Image _ink = _line(14, 0.16), _light = _line(64, 0.09);

  static ui.Image _line(double thin, double glow) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (var y = 0; y < _tall; y++) {
      final d = (y + 0.5 - _tall / 2).abs() / (_tall / 2);
      final core = math.exp(-d * d * thin), air = glow * (1 - d) * (1 - d);
      final k = (core + air).clamp(0.0, 1.0);
      canvas.drawRect(
        Rect.fromLTWH(0, y.toDouble(), _long, 1),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            const Offset(_long, 0),
            [
              const Color(0x00FFFFFF),
              Color.fromRGBO(255, 255, 255, k),
              Color.fromRGBO(255, 255, 255, k),
              const Color(0x00FFFFFF),
            ],
            const [0, 0.12, 0.88, 1],
          ),
      );
    }
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(_long.toInt(), _tall.toInt());
    } finally {
      picture.dispose();
    }
  }

  /// The screen around the thing in squares, and which of them it is in.
  static const int _rows = 30, _columns = 36;
  final Uint8List _filled = Uint8List(_rows * _columns);

  /// The thing has a body, or its back would be as clear as its front: a haze
  /// in its own shape, dark at night and white by day. The first square is at
  /// [from], and each is [size] wide.
  void _haze(Canvas canvas, Offset from, double size, double alpha, bool ink) {
    // Between two lines that are so near each other there is a face.
    const gap = 5;
    final path = Path();
    for (var row = 0; row < _rows; row++) {
      var start = -1, end = -1;
      for (var column = 0; column <= _columns; column++) {
        final here = column < _columns && _filled[row * _columns + column] > 0;
        if (here) {
          if (start < 0) start = column;
          end = column;
        } else if (start >= 0 && (column - end > gap || column == _columns)) {
          path.addRect(
            Rect.fromLTRB(
              from.dx + (start + 0.3) * size,
              from.dy + row * size,
              from.dx + (end + 0.7) * size,
              from.dy + (row + 1.02) * size,
            ),
          );
          start = -1;
        }
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = ink
            // On a day there is only so much of it that the lines hold
            // together: more would be seen by itself, as a pale cloud.
            ? Color.fromRGBO(214, 230, 232, 0.1 * alpha)
            : Color.fromRGBO(3, 26, 34, 0.5 * alpha)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, size * 0.4),
    );
  }

  /// Where a point of the thing is seen in a picture that lies at [frame]:
  /// [at] is in metres from the middle of its foot.
  static Offset project(
    (double, double, double) at,
    Rect frame,
    Offset gaze, {
    double turn = 0,
  }) {
    final c = math.cos(turn), s = math.sin(turn);
    final ex = _eyeX + gaze.dx * N77Scene.reach.dx;
    final ey = _eyeY - gaze.dy * N77Scene.reach.dy;
    final x = _x + at.$1 * c + at.$3 * s, z = _z + at.$3 * c - at.$1 * s;
    final k = (_eyeZ - 1) / (_eyeZ - z);
    final px = ex + (x - ex) * k, py = ey + (_y + _over + at.$2 - ey) * k;
    return Offset(
      frame.left + ((px - _eyeX) / _wide + 0.5) * frame.width,
      frame.top + (0.5 - (py - _middle) / _high) * frame.height,
    );
  }

  /// Always the same for one line, and never the same for its neighbour.
  static double _luck(int i) => ((i * 0x9E3779B1) & 0xFFFF) / 0xFFFF;

  /// Puts every line where it is [share] of the way from [a] to [b].
  void _settle(Float32List a, Float32List? b, double share) {
    final now = _now;
    final rising = share < 0;
    final birth = rising ? 1 + share : 1.0;
    final moves = b != null && share > 0;
    for (var i = 0; i < count; i++) {
      final p = i * _parts;
      final level = (i ~/ each) / levels;
      final luck = _luck(i);
      var x = a[p], y = a[p + 1], z = a[p + 2];
      var tx = a[p + 3], ty = a[p + 4], tz = a[p + 5];
      var nx = a[p + 6], ny = a[p + 7], nz = a[p + 8];
      var bright = a[p + 9], own = a[p + 10];
      var loose = 0.0;
      if (moves) {
        final t = _step(share, level, luck);
        if (t > 0) {
          final bx = b[p], by = b[p + 1], bz = b[p + 2];
          final hop = math.sin(math.pi * t.clamp(0.0, 1.0));
          loose = hop;
          // Out and around on the way, and more so for some.
          final swing = hop * (0.10 + 0.22 * luck);
          final mx = x + (bx - x) * t, mz = z + (bz - z) * t;
          final angle = swing * 1.5;
          final ca = math.cos(angle), sa = math.sin(angle);
          final far = 1 + swing * 0.55;
          x = (mx * ca + mz * sa) * far;
          z = (mz * ca - mx * sa) * far;
          y += (by - y) * t + hop * 0.05 * (luck - 0.3);
          final k = 1 - 0.75 * hop;
          tx = (tx + (b[p + 3] - tx) * t) * k;
          ty = (ty + (b[p + 4] - ty) * t) * k + hop * 0.006;
          tz = (tz + (b[p + 5] - tz) * t) * k;
          nx += (b[p + 6] - nx) * t;
          ny += (b[p + 7] - ny) * t;
          nz += (b[p + 8] - nz) * t;
          bright += (b[p + 9] - bright) * t;
          own += (b[p + 10] - own) * t;
        }
      } else if (rising) {
        final t = _step(birth, level, luck);
        final u = 1 - t;
        loose = u.clamp(0.0, 1.0);
        // From a point of the lens straight up to its place.
        x *= 0.55 + 0.45 * t;
        z *= 0.55 + 0.45 * t;
        y = y * t - _over * u;
        tx *= t;
        tz *= t;
        ty = ty * t + 0.012 * math.sin(math.pi * t.clamp(0.0, 1.0));
        if (t <= 0) bright = 0;
      }
      now
        ..[p] = x
        ..[p + 1] = y
        ..[p + 2] = z
        ..[p + 3] = tx
        ..[p + 4] = ty
        ..[p + 5] = tz
        ..[p + 6] = nx
        ..[p + 7] = ny
        ..[p + 8] = nz
        ..[p + 9] = bright
        ..[p + 10] = own;
      _loose[i] = loose;
    }
  }

  /// Draws the thing [from], or what lies [share] of the way from it to the
  /// thing [to]. Below zero it is on its way out of the projector: at -1 there
  /// is only the light in the lens.
  void paint(
    Canvas canvas,
    Rect frame, {
    required int from,
    required Offset gaze,
    int? to,
    double share = 0,
    double turn = 0,
    double seconds = 0,
    double strength = 1,
    double day = 0,
    double pixel = 1,
  }) {
    if (strength <= 0) return;
    _harden(from, to, share);
    _settle(_thing(from), to == null ? null : _thing(to), share);
    final now = _now;
    final c = math.cos(turn), s = math.sin(turn);
    final ex = _eyeX + gaze.dx * N77Scene.reach.dx;
    final ey = _eyeY - gaze.dy * N77Scene.reach.dy;
    final scale = frame.height / _high;
    final places = _places, inks = _inks;
    // Lines are as thin as the screen can show them, and no thinner.
    final wide = math.max(1.15 * pixel, frame.height / 560);
    final band = (seconds * 0.21) % 1.6 - 0.2;
    // Light on the night, ink on the day.
    final ink = day > 0.5;
    final head = project((0, 1.35, 0), frame, gaze);
    final size = (project((0, -0.02, 0), frame, gaze).dy - head.dy) / _rows;
    final corner = head.translate(-size * _columns / 2, 0);
    _filled.fillRange(0, _filled.length, 0);
    var moving = 0;
    for (var i = 0; i < count; i++) {
      final p = i * _parts;
      final level = i ~/ each;
      final solid = _body == null ? 0.0 : math.max(_old[level], _new[level]);
      if (solid >= 1) {
        final v = i * 4;
        inks[v] = inks[v + 1] = inks[v + 2] = inks[v + 3] = 0;
        continue;
      }
      moving++;
      final x = now[p], y = now[p + 1], z = now[p + 2];
      final tx = now[p + 3], ty = now[p + 4], tz = now[p + 5];
      final nx = now[p + 6], ny = now[p + 7], nz = now[p + 8];
      final bright = now[p + 9], own = now[p + 10], loose = _loose[i];
      final luck = _luck(i);
      final wx = _x + x * c + z * s, wz = _z + z * c - x * s;
      final k = (_eyeZ - 1) / (_eyeZ - wz);
      final sx =
          frame.left +
          ((ex + (wx - ex) * k - _eyeX) / _wide + 0.5) * frame.width;
      final sy =
          frame.top +
          (0.5 - (ey + (_y + _over + y - ey) * k - _middle) / _high) *
              frame.height;
      if (bright > 0 && loose < 0.4 && solid < 0.5) {
        final row = ((sy - corner.dy) / size).floor();
        final column = ((sx - corner.dx) / size).floor();
        if (row >= 0 && row < _rows && column >= 0 && column < _columns) {
          _filled[row * _columns + column] = 1;
        }
      }
      // The way of the line, as far as the eye sees it.
      final gx = tx * c + tz * s, gz = tz * c - tx * s;
      var hx = (gx + (wx - ex) * gz / (_eyeZ - wz)) * k * scale;
      var hy = -(ty + (_y + y - ey) * gz / (_eyeZ - wz)) * k * scale;
      var length = math.sqrt(hx * hx + hy * hy);
      if (length < 1e-4) {
        hx = 1;
        hy = 0;
        length = 1;
      }
      final ux = hx / length, uy = hy / length;
      final half = math.max(length * 1.14, wide * 0.7);
      final w = wide * (ink ? 1.9 : 3.2);
      final q = i * 8;
      places
        ..[q] = sx - ux * half - uy * w
        ..[q + 1] = sy - uy * half + ux * w
        ..[q + 2] = sx + ux * half - uy * w
        ..[q + 3] = sy + uy * half + ux * w
        ..[q + 4] = sx + ux * half + uy * w
        ..[q + 5] = sy + uy * half - ux * w
        ..[q + 6] = sx - ux * half + uy * w
        ..[q + 7] = sy - uy * half - ux * w;

      // What looks away is seen through the rest, but only just.
      final toward = (nz * c - nx * s) * 0.93 + ny * 0.36;
      final face = 0.05 + 0.95 * ((toward + 0.12) * 3.2).clamp(0.0, 1.0);
      final near = 0.82 + 0.30 * (wz - _z + 0.35);
      final d = (y - band) * 16;
      final pass = d.abs() < 3 ? 0.55 * math.exp(-d * d) : 0.0;
      final alive = 0.93 + 0.07 * math.sin(seconds * 2.3 + luck * 40);
      var k2 = bright * face * near * alive * (1 + pass) + loose * 0.32;
      k2 = (k2 * strength * (1 - solid)).clamp(0.0, 1.0);
      final int color;
      if (ink) {
        final alpha = (k2 * 1.9).clamp(0.0, 1.0) * 245;
        color = own > 0.5
            ? alpha.toInt() << 24 | 0xA06A00
            : alpha.toInt() << 24 | 0x04323C;
      } else {
        // White at its hottest.
        final hot = (k2 - 0.8).clamp(0.0, 0.2) * 1.6;
        final r = own > 0.5 ? 1.0 : 0.05 + hot, g = own > 0.5 ? 0.80 : 0.90;
        final blue = own > 0.5 ? 0.24 : 1.0;
        color =
            (k2 * 255).toInt() << 24 |
            (r.clamp(0, 1) * 255).toInt() << 16 |
            (g * 255).toInt() << 8 |
            (blue * 255).toInt();
      }
      final v = i * 4;
      inks
        ..[v] = color
        ..[v + 1] = color
        ..[v + 2] = color
        ..[v + 3] = color;
    }
    if (_body != null) {
      final eye = (
        c: c,
        s: s,
        x: _x,
        y: _y + _over,
        z: _z,
        ex: ex,
        ey: ey,
        ez: _eyeZ,
        left: frame.left + (0.5 - _eyeX / _wide) * frame.width,
        top: frame.top + (0.5 + _middle / _high) * frame.height,
        scale: scale,
      );
      for (final (thing, there) in [(_oldThing, _old), (_newThing, _new)]) {
        if (thing == null || _sum(there) == 0) continue;
        _body.paint(
          canvas,
          thing,
          there,
          eye: eye,
          strength: strength,
          day: ink,
          wide: wide * 1.3,
          band: band,
        );
      }
    }
    if (moving == 0) return;
    _haze(canvas, corner, size, strength, ink);
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      places,
      colors: inks,
      textureCoordinates: _corners,
      indices: _order,
    );
    canvas.drawVertices(
      vertices,
      BlendMode.modulate,
      Paint()
        ..blendMode = ink ? BlendMode.srcOver : BlendMode.plus
        ..shader = ui.ImageShader(
          ink ? _ink : _light,
          TileMode.clamp,
          TileMode.clamp,
          _still,
          filterQuality: FilterQuality.medium,
        ),
    );
    vertices.dispose();
  }

  static final Float64List _still = Float64List(16)
    ..[0] = 1
    ..[5] = 1
    ..[10] = 1
    ..[15] = 1;

  /// How far one line is: the change goes up through the thing, and each lands
  /// a little beyond its place and comes back.
  static double _step(double share, double level, double luck) {
    final from = 0.40 * level + 0.08 * luck;
    final t = ((share - from) / 0.52).clamp(0.0, 1.0);
    if (t >= 1) return 1;
    final u = 1 - t;
    return 1 - u * u * u * (1 - 1.9 * t);
  }
}
