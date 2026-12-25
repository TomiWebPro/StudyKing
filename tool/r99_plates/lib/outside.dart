// What the window shows: the depths of the town, put together for an eye that
// may be anywhere in the room. `shaders/r99_outside.frag` in the app does the
// same for every picture; the plates use this for an eye in the middle.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'town.dart';
import 'tracer.dart';

/// How the depths lie in `town.png`.
abstract final class TownAtlas {
  static const int cellWide = 720, cellHigh = 768, columns = 3, rows = 2;

  /// What a cell covers of the wall, in half widths of the window: from the
  /// middle to the side, and from the sill down and up.
  static const double side = 1.5, below = 0.3, above = 2.9;

  /// The brightest value of each channel.
  static const double most = 1.6;

  /// The point of the wall at [u], [v] of a cell, both from 0 to 1.
  static (double, double) wall(double u, double v) => (
    RoomSpec.wx + RoomSpec.r * side * (2 * u - 1),
    RoomSpec.sill + RoomSpec.r * (above - (above + below) * v),
  );

  static int _byte(double q) =>
      (math.sqrt((q / most).clamp(0.0, 1.0)) * 255).round();

  /// Puts four values for each pixel into the cell [index], and their warm
  /// light once more without an edge, as the damp air shows it.
  static void write(img.Image atlas, img.Image glow, int index, Float32List c) {
    final left = index % columns * cellWide, top = index ~/ columns * cellHigh;
    for (var y = 0; y < cellHigh; y++) {
      for (var x = 0; x < cellWide; x++) {
        final i = (y * cellWide + x) * 4, a = c[i + 3];
        if (a <= 0) continue;
        atlas.setPixelRgba(
          left + x,
          top + y,
          _byte(c[i] / a),
          _byte(c[i + 1] / a),
          _byte(c[i + 2] / a),
          (a * 255).round(),
        );
      }
    }
    const w = cellWide ~/ 4, h = cellHigh ~/ 4;
    var a = Float32List(w * h);
    for (var y = 0; y < cellHigh; y++) {
      for (var x = 0; x < cellWide; x++) {
        a[y ~/ 4 * w + x ~/ 4] +=
            math.min(c[(y * cellWide + x) * 4 + 1], 1.5) / 16;
      }
    }
    final wide = _soft(_soft(a, w, h, 5), w, h, 5);
    a = _soft(_soft(a, w, h, 1), w, h, 1);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        glow.setPixelRgb(
          index % columns * w + x,
          index ~/ columns * h + y,
          _byte(a[i]),
          _byte(wide[i]),
          0,
        );
      }
    }
  }

  static Float32List _soft(Float32List a, int w, int h, int radius) {
    final t = Float32List(a.length), out = Float32List(a.length);
    final n = 2 * radius + 1;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        for (var d = -radius; d <= radius; d++) {
          t[y * w + x] += a[y * w + (x + d).clamp(0, w - 1)] / n;
        }
      }
    }
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        for (var d = -radius; d <= radius; d++) {
          out[y * w + x] += t[(y + d).clamp(0, h - 1) * w + x] / n;
        }
      }
    }
    return out;
  }

  /// Torn rain clouds in two heights, red and green, and blue for the stars.
  static void writeClouds(img.Image atlas) {
    const left = 2 * cellWide, top = cellHigh;
    for (var y = 0; y < cellHigh; y++) {
      for (var x = 0; x < cellWide; x++) {
        final u = x / cellWide * 3, v = y / cellHigh * 3.2;
        double folds(double sx, double sy, double seed) {
          final warp = fbm(u * 1.1 + seed, v * 1.9, seed) - 0.5;
          var sum = 0.0, size = 0.5, k = 1.0;
          for (var o = 0; o < 5; o++) {
            sum +=
                size *
                noise(
                  u * sx * k + warp * 1.6 + seed * 3,
                  v * sy * k + warp,
                  seed + o,
                );
            size *= 0.5;
            k *= 2.03;
          }
          return sum;
        }

        final low = folds(0.9, 2.6, 2.5), high = folds(0.7, 3.4, 8.5);
        final cx = (u * 13).floor(), cy = (v * 13).floor();
        var star = 0.0;
        if (noise(cx * 7.13 + 0.5, cy * 3.77 + 0.5, 0.5) > 0.8) {
          final px = u * 13 - cx - 0.5, py = v * 13 - cy - 0.5;
          star = math.exp(-(px * px + py * py) * 90);
        }
        atlas.setPixelRgba(
          left + x,
          top + y,
          (low * 255).round().clamp(0, 255),
          (high * 255).round().clamp(0, 255),
          (star * 255).round().clamp(0, 255),
          255,
        );
      }
    }
  }
}

/// The colours of an hour outside, as linear light.
class Hour {
  const Hour({
    required this.low,
    required this.mid,
    required this.top,
    required this.shade,
    required this.beam,
    required this.warm,
    required this.stars,
    required this.clouds,
  });

  /// The sky over the roofs, in the middle and at the top of the window.
  final List<double> low, mid, top;

  /// What the sky and what the moon or sun give the town, and its lamps.
  final List<double> shade, beam, warm;
  final double stars, clouds;

  static Hour lerp(Hour a, Hour b, double t) {
    double of(double p, double q) => p + (q - p) * t;
    List<double> mix(List<double> p, List<double> q) => [
      for (var i = 0; i < 3; i++) of(p[i], q[i]),
    ];
    return Hour(
      low: mix(a.low, b.low),
      mid: mix(a.mid, b.mid),
      top: mix(a.top, b.top),
      shade: mix(a.shade, b.shade),
      beam: mix(a.beam, b.beam),
      warm: mix(a.warm, b.warm),
      stars: of(a.stars, b.stars),
      clouds: of(a.clouds, b.clouds),
    );
  }
}

/// Puts the depths together.
class Outside {
  Outside(this.atlas, this.glow)
    : depths = [for (final d in town()) (away: d.away, haze: d.haze)];

  factory Outside.read(Uint8List atlas, Uint8List glow) =>
      Outside(img.decodePng(atlas)!, img.decodePng(glow)!);

  /// The town as the app has it. Run `bin/town.dart` first.
  static final Outside here = Outside.read(
    File('../../assets/r99/town.png').readAsBytesSync(),
    File('../../assets/r99/town_glow.png').readAsBytesSync(),
  );

  final img.Image atlas, glow;
  final List<({double away, double haze})> depths;
  late final Uint8List _atlas = atlas.getBytes(order: img.ChannelOrder.rgba),
      _glows = glow.getBytes(order: img.ChannelOrder.rgb);

  static double _smooth(double a, double b, double x) {
    final t = unit((x - a) / (b - a));
    return t * t * (3 - 2 * t);
  }

  /// Light that comes through the point [x], [y] of the wall, for an eye that
  /// has moved by [ex], [ey].
  List<double> at(
    double x,
    double y,
    Hour hour, {
    double ex = 0,
    double ey = 0,
  }) {
    final out = [0.0, 0.0, 0.0];
    // The sky is so far away that it goes along with the eye.
    final b = (y - ey - RoomSpec.sill) / RoomSpec.r / 2.6;
    final u = (x - ex - RoomSpec.wx) / RoomSpec.r;
    _read(5, u, b * 2.6, 1);
    final cloudy = _found[0], torn = _found[1], star = _found[2];
    final m = _smooth(0.1, 0.52, b), t = _smooth(0.45, 1.02, b);
    final low = _smooth(0.36, 0.66, cloudy) * hour.clouds;
    final high = _smooth(0.4, 0.72, torn) * hour.clouds;
    for (var i = 0; i < 3; i++) {
      final sky = hour.low[i] + (hour.mid[i] - hour.low[i]) * m;
      var c = sky + (hour.top[i] - sky) * t;
      // Clouds have the light of the town below them and the dark above.
      c += (hour.low[i] * 0.86 - c) * high * 0.5 * (1 - 0.4 * t);
      c += (hour.top[i] * 1.15 - c) * low * 0.42 * (1 - m * 0.3);
      c += hour.stars * star * t * (1 - low) * (1 - high);
      out[i] = c;
    }
    for (var d = 0; d < depths.length; d++) {
      final (:away, :haze) = depths[d];
      // How much of its way a thing at this distance goes with the eye.
      final k = away / (Camera.ez + away);
      final px = (x - ex * k - RoomSpec.wx) / RoomSpec.r,
          py = (y - ey * k - RoomSpec.sill) / RoomSpec.r;
      const most = TownAtlas.most;
      _read(d, px, py, 1);
      final shade = _found[0] * _found[0] * most,
          warm = _found[1] * _found[1] * most,
          beam = _found[2] * _found[2] * most,
          there = _found[3];
      _read(d, px, py, 4);
      final near = _found[0] * _found[0] * most,
          wide = _found[1] * _found[1] * most;
      // The damp lies in the streets.
      final foot = 1 - _smooth(-0.1, 0.75, py);
      final fog = haze + (1 - haze) * foot * (0.12 + haze * 0.7);
      for (var i = 0; i < 3; i++) {
        final lit =
            shade * hour.shade[i] + beam * hour.beam[i] + warm * hour.warm[i];
        final own =
            lit +
            (hour.low[i] * 0.8 - lit) * fog * (1 - 0.6 * math.min(1.0, warm));
        out[i] += (own - out[i]) * there;
        out[i] += (near * 0.1 + wide * (0.2 + haze * 0.5)) * hour.warm[i];
      }
    }
    return out;
  }

  /// The last thing that was read.
  final Float64List _found = Float64List(4);

  void _read(int cell, double u, double b, int shrink) {
    final w = TownAtlas.cellWide ~/ shrink, h = TownAtlas.cellHigh ~/ shrink;
    final x = _within(unit((u / TownAtlas.side + 1) / 2) * w - 0.5, w - 1.001);
    final y = _within(
      unit((TownAtlas.above - b) / (TownAtlas.above + TownAtlas.below)) * h -
          0.5,
      h - 1.001,
    );
    final x0 = x.floor(), y0 = y.floor();
    final fx = x - x0, fy = y - y0;
    final left = cell % TownAtlas.columns * w,
        top = cell ~/ TownAtlas.columns * h;
    final clear = shrink == 1;
    final from = clear ? _atlas : _glows, size = clear ? 4 : 3;
    final row = w * TownAtlas.columns;
    var r = 0.0, g = 0.0, s = 0.0, all = 0.0;
    for (var n = 0; n < 4; n++) {
      final dx = n & 1, dy = n >> 1;
      final k = (dx == 0 ? 1 - fx : fx) * (dy == 0 ? 1 - fy : fy);
      final p = ((top + y0 + dy) * row + left + x0 + dx) * size;
      final a = (clear ? from[p + 3] / 255 : 1.0) * k;
      r += from[p] / 255 * a;
      g += from[p + 1] / 255 * a;
      s += from[p + 2] / 255 * a;
      all += a;
    }
    final share = all > 0 ? 1 / all : 1.0;
    _found
      ..[0] = r * share
      ..[1] = g * share
      ..[2] = s * share
      ..[3] = all;
  }

  static double _within(double x, double most) =>
      x < 0 ? 0 : (x > most ? most : x);
}
