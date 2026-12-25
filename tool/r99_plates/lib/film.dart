// What the film does to the light: halation, vignette, tones and grain. Plates
// and the frames between two plates go through the same steps, or the change
// from one to the other would show.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// The part of the plate a picture shows, as fractions of it.
typedef Crop = ({double left, double top, double width, double height});

const Crop wholePlate = (left: 0, top: 0, width: 1, height: 1);
void _blur(Float32List a, int w, int h, int radius) {
  final t = Float32List(a.length);
  for (var pass = 0; pass < 3; pass++) {
    for (final (src, dst, along, across, stride, jump) in [
      (a, t, w, h, 1, w),
      (t, a, h, w, w, 1),
    ]) {
      for (var j = 0; j < across; j++) {
        final base = j * jump;
        var sum = 0.0;
        for (var i = -radius; i <= radius; i++) {
          sum += src[base + i.clamp(0, along - 1) * stride];
        }
        for (var i = 0; i < along; i++) {
          dst[base + i * stride] = sum / (2 * radius + 1);
          sum += src[base + math.min(i + radius + 1, along - 1) * stride];
          sum -= src[base + math.max(i - radius, 0) * stride];
        }
      }
    }
  }
}

double _s(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// Develops [w] by [h] pixels of linear light, one list for each colour.
/// [day] runs from night (0) to day (1); only the ends are used.
/// How much of the light at the point [u], [v] of a plate reaches the film.
double exposed(double u, double v, {required bool day}) {
  final du = (u - 0.55) * 1.55, dv = (v - 0.48) * 1.35;
  final vig = 1 - (day ? 0.24 : 0.52) * _s(0.18, 1.05, du * du + dv * dv);
  // The side that carries the words lies further from the light.
  final words = day ? 1.0 : 1 - 0.34 * (1 - _s(0.05, 0.43, u));
  // A heavy curtain at the edge of the frame, out of focus.
  final edge =
      0.905 + 0.02 * math.sin(v * 5 + 0.6) + 0.05 * math.pow(v - 0.42, 2) * 4;
  final folds = 0.5 + 0.5 * math.sin((u - edge) * 105 + math.sin(v * 3) * 0.8);
  final drape =
      _s(edge - 0.02, edge + 0.035, u) *
      (day ? 0.5 : 0.86) *
      (0.86 + 0.14 * folds);
  return (day ? 1.24 : 1.65) * vig * words * (1 - drape);
}

img.Image develop(
  List<Float32List> c,
  int w,
  int h, {
  required bool day,
  Crop crop = wholePlate,
}) {
  // Halation: bright parts bleed a little warmth into the film.
  final glow = Float32List(w * h);
  for (var i = 0; i < w * h; i++) {
    final l = 0.3 * c[0][i] + 0.55 * c[1][i] + 0.15 * c[2][i];
    glow[i] = math.max(0, math.min(l, 2.4) - (day ? 1.4 : 0.55));
  }
  _blur(glow, w, h, (w / crop.width / 130).round());

  final picture = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      final u = crop.left + x / w * crop.width,
          v = crop.top + y / h * crop.height;
      final k = exposed(u, v, day: day);
      var r = (c[0][i] + glow[i] * 0.32) * k;
      var g = (c[1][i] + glow[i] * 0.21) * k;
      var b = (c[2][i] + glow[i] * 0.13) * k;
      double tone(double q) {
        final t = 1 - math.exp(-q * 1.25);
        return math.pow(t, 1 / 2.2).toDouble();
      }

      r = tone(r);
      g = tone(g);
      b = tone(b);
      final l = 0.3 * r + 0.59 * g + 0.11 * b;
      final sat = day ? 0.86 : 0.94;
      r = l + (r - l) * sat;
      g = l + (g - l) * sat;
      b = l + (b - l) * sat;
      // Film ends: nothing is black, nothing is white.
      double ends(double q, double lo, double hi) {
        final s = q * q * (3 - 2 * q);
        final m = q * 0.62 + s * 0.38;
        return lo + (hi - lo) * m;
      }

      final dither = ((x * 12.9898 + y * 78.233) * 0.5453).remainder(1) - 0.5;
      int out(double q) => (q * 255 + dither).round().clamp(0, 255);
      picture.setPixelRgb(
        x,
        y, //
        out(day ? ends(r, 0.052, 0.975) : ends(r, 0.047, 0.90)),
        out(day ? ends(g, 0.047, 0.95) : ends(g, 0.045, 0.875)),
        out(day ? ends(b, 0.042, 0.90) : ends(b, 0.040, 0.835)),
      );
    }
  }
  return picture;
}

/// The grain of the film, as the app lays it over the frames between two
/// plates (`R99Grain`): dark specks, and a few light ones. A pixel of a plate
/// of 1920 has one speck. What shines has none, and what is dark hardly any. A
/// part of a plate begins [from] a pixel of it.
void grain(
  img.Image picture, {
  required bool day,
  int? whole,
  (int, int) from = (0, 0),
}) {
  const side = 256;
  final (dark, light) = day ? (3.4, 4.0) : (5.2, 1.4);
  final random = math.Random(99);
  final specks = Float32List(side * side);
  for (var i = 0; i < specks.length; i++) {
    final n =
        math.sqrt(-2 * math.log(1 - random.nextDouble())) *
        math.cos(2 * math.pi * random.nextDouble());
    random.nextDouble();
    specks[i] = n * (n < 0 ? dark : light);
  }
  final step = 1920 / (whole ?? picture.width);
  for (final p in picture) {
    final x = (p.x + from.$1) * step, y = (p.y + from.$2) * step;
    final i = y.floor() % side * side + x.floor() % side;
    final l = (0.3 * p.r + 0.59 * p.g + 0.11 * p.b) / 255;
    final s = specks[i];
    final a =
        s.abs() / 255 * (1 - _s(0.62, 0.9, l)) * (s < 0 ? 1 : _s(0.0, 0.3, l));
    num on(num v) => (s < 0 ? v * (1 - a) : v + (255 - v) * a).round();
    p.setRgb(on(p.r), on(p.g), on(p.b));
  }
}

/// All frames in one file: `R99F`, how many there are, how long each one is,
/// and the pictures one after the other. Numbers are little-endian.
Uint8List bindFilm(List<Uint8List> pictures) {
  final head = ByteData(6 + 4 * pictures.length)
    ..setUint32(0, 0x46393952, Endian.little)
    ..setUint16(4, pictures.length, Endian.little);
  for (final (i, p) in pictures.indexed) {
    head.setUint32(6 + 4 * i, p.length, Endian.little);
  }
  final all = BytesBuilder(copy: false)..add(head.buffer.asUint8List());
  pictures.forEach(all.add);
  return all.takeBytes();
}

/// One lucky path into a lamp leaves a pixel far brighter than all around it.
/// Such a pixel gets no more light than the third brightest next to it.
void _despeckle(List<Float32List> light, int w, int h) {
  final sum = Float32List.fromList([
    for (var i = 0; i < w * h; i++) light[0][i] + light[1][i] + light[2][i],
  ]);
  final around = Float32List(8);
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final i = y * w + x;
      var n = 0;
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          if (dx != 0 || dy != 0) around[n++] = sum[i + dy * w + dx];
        }
      }
      around.sort();
      if (sum[i] < around[5] + 0.3) continue;
      final k = around[5] / sum[i];
      for (final channel in light) {
        channel[i] *= k;
      }
    }
  }
}

/// The light that fell on [w] by [h] pixels, without what it fell on.
///
/// [seen] holds ten means for each pixel, as `Tracer.seen` has them.
class Exposure {
  Exposure(List<Float32List> c, this.seen, this.w, this.h)
    : light = List.generate(3, (_) => Float32List(w * h)),
      mean = Float32List(w * h) {
    for (var i = 0; i < w * h; i++) {
      for (var k = 0; k < 3; k++) {
        final own = seen[i * 10 + 3 + k];
        // Compressed, or one bright sample would win every average.
        final l = math.max(0.0, c[k][i] - own) / (seen[i * 10 + k] + 0.02);
        light[k][i] = math.log(1 + l);
      }
    }
    _despeckle(light, w, h);
    for (var i = 0; i < w * h; i++) {
      mean[i] = (light[0][i] + light[1][i] + light[2][i]) / 3;
    }
    _blur(mean, w, h, 1);
  }

  final int w, h;
  final Float32List seen;
  final List<Float32List> light;

  /// How bright it is around each pixel.
  final Float32List mean;
}

/// Averages the light of [frame] with that of the frames [beside] it, so that
/// the noise of a surface does not swarm. Each comes with its weight; that of
/// [frame] itself is one.
///
/// Only the same surface counts, in the same light: where something has moved,
/// or a shadow has passed, the frame stays alone.
List<Float32List> _steady(Exposure frame, List<(Exposure, double)> beside) {
  final w = frame.w, h = frame.h, seen = frame.seen;
  final out = List.generate(3, (_) => Float32List(w * h));
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x, p = i * 10;
      var sum = 1.0;
      var r = frame.light[0][i], g = frame.light[1][i], b = frame.light[2][i];
      for (final (other, share) in beside) {
        final j = (y + 0.5) * other.h ~/ h * other.w + (x + 0.5) * other.w ~/ w;
        final q = j * 10, there = other.seen;
        final nx = seen[p + 6] - there[q + 6],
            ny = seen[p + 7] - there[q + 7],
            nz = seen[p + 8] - there[q + 8],
            far = (seen[p + 9] - there[q + 9]).abs(),
            bright = (frame.mean[i] - other.mean[j]) / 0.12;
        final k =
            share *
            math.exp(
              -(nx * nx + ny * ny + nz * nz) * 30 - far * 14 - bright * bright,
            );
        sum += k;
        r += other.light[0][j] * k;
        g += other.light[1][j] * k;
        b += other.light[2][j] * k;
      }
      out[0][i] = r / sum;
      out[1][i] = g / sum;
      out[2][i] = b / sum;
    }
  }
  return out;
}

/// Smooths the light, not what it fell on, and gives back the picture.
///
/// The light is averaged only over neighbours with the same normal and
/// distance, so the edges and the grain of every surface stay as they were
/// traced. With the frames [beside] it, a frame does not flicker either.
List<Float32List> denoise(
  Exposure frame, {
  List<(Exposure, double)> beside = const [],
}) {
  final w = frame.w, h = frame.h, seen = frame.seen, n = w * h;
  var a = _steady(frame, beside);
  var b = List.generate(3, (_) => Float32List(n));
  const kernel = [0.375, 0.25, 0.0625];
  for (final step in const [1, 2, 4]) {
    final tolerance = 0.55 / step;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x, p = i * 10;
        var sum = 0.0, r = 0.0, g = 0.0, d = 0.0;
        for (var dy = -2; dy <= 2; dy++) {
          final yy = y + dy * step;
          if (yy < 0 || yy >= h) continue;
          for (var dx = -2; dx <= 2; dx++) {
            final xx = x + dx * step;
            if (xx < 0 || xx >= w) continue;
            final j = yy * w + xx, q = j * 10;
            final nx = seen[p + 6] - seen[q + 6],
                ny = seen[p + 7] - seen[q + 7],
                nz = seen[p + 8] - seen[q + 8],
                far = (seen[p + 9] - seen[q + 9]).abs();
            final l =
                (a[0][i] - a[0][j]).abs() +
                (a[1][i] - a[1][j]).abs() +
                (a[2][i] - a[2][j]).abs();
            final weight =
                kernel[dx.abs()] *
                kernel[dy.abs()] *
                math.exp(
                  -(nx * nx + ny * ny + nz * nz) * 30 -
                      far * 14 / step -
                      l / tolerance,
                );
            sum += weight;
            r += a[0][j] * weight;
            g += a[1][j] * weight;
            d += a[2][j] * weight;
          }
        }
        b[0][i] = r / sum;
        b[1][i] = g / sum;
        b[2][i] = d / sum;
      }
    }
    final t = a;
    a = b;
    b = t;
  }
  for (var i = 0; i < n; i++) {
    for (var k = 0; k < 3; k++) {
      a[k][i] =
          (math.exp(a[k][i]) - 1) * (seen[i * 10 + k] + 0.02) +
          seen[i * 10 + 3 + k];
    }
  }
  return a;
}
