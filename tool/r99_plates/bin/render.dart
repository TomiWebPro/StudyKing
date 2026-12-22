// dart run bin/render.dart <scene> <night|day> <width> <samples> <out.jpg> [quality]
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:r99_plates/scenes.dart';
import 'package:r99_plates/tracer.dart';

const double aspect = 16 / 9;

Float32List _rows(
  String scene,
  bool day,
  int w,
  int h,
  int from,
  int step,
  int spp,
) {
  final rows = [for (var y = from; y < h; y += step) y];
  final out = Float32List(rows.length * w * 3);
  final tracer = Tracer(buildScene(scene, day), from * 7919 + 13);
  final side = math.sqrt(spp).floor();
  var i = 0;
  for (final y in rows) {
    for (var x = 0; x < w; x++) {
      var r = 0.0, g = 0.0, b = 0.0;
      for (var s = 0; s < side * side; s++) {
        final jx = (s % side + tracer.rng.next()) / side;
        final jy = (s ~/ side + tracer.rng.next()) / side;
        tracer.sample((x + jx) / w, (y + jy) / h, aspect);
        // One stray path must not leave a white speck.
        r += math.min(tracer.lr, 6);
        g += math.min(tracer.lg, 6);
        b += math.min(tracer.lb, 6);
      }
      final n = side * side;
      out[i++] = r / n;
      out[i++] = g / n;
      out[i++] = b / n;
    }
  }
  return out;
}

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

Future<void> main(List<String> args) async {
  final scene = args[0], day = args[1] == 'day';
  final w = int.parse(args[2]), spp = int.parse(args[3]);
  final h = (w / aspect).round();
  final clock = Stopwatch()..start();
  final jobs = math.max(1, Platform.numberOfProcessors - 2);
  final parts = await Future.wait([
    for (var i = 0; i < jobs; i++)
      Isolate.run(() => _rows(scene, day, w, h, i, jobs, spp)),
  ]);
  final c = List.generate(3, (_) => Float32List(w * h));
  for (var y = 0; y < h; y++) {
    final p = parts[y % jobs];
    final row = y ~/ jobs;
    for (var x = 0; x < w; x++) {
      for (var k = 0; k < 3; k++) {
        c[k][y * w + x] = p[(row * w + x) * 3 + k];
      }
    }
  }
  stdout.writeln('traced in ${clock.elapsed.inMilliseconds / 1000}s');

  // Halation: bright parts bleed a little warmth into the film.
  final glow = Float32List(w * h);
  for (var i = 0; i < w * h; i++) {
    final l = 0.3 * c[0][i] + 0.55 * c[1][i] + 0.15 * c[2][i];
    glow[i] = math.max(0, math.min(l, 2.4) - (day ? 1.4 : 0.55));
  }
  _blur(glow, w, h, (w / 130).round());

  final picture = img.Image(width: w, height: h);
  final exposure = day ? 0.92 : 1.65;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      final u = x / w, v = y / h;
      final du = (u - 0.55) * 1.55, dv = (v - 0.48) * 1.35;
      final vig = 1 - (day ? 0.24 : 0.52) * _s(0.18, 1.05, du * du + dv * dv);
      // The side that carries the words lies further from the light.
      final words = day ? 1.0 : 1 - 0.34 * (1 - _s(0.05, 0.43, u));
      // A heavy curtain at the edge of the frame, out of focus.
      final edge =
          0.905 +
          0.02 * math.sin(v * 5 + 0.6) +
          0.05 * math.pow(v - 0.42, 2) * 4;
      final folds =
          0.5 + 0.5 * math.sin((u - edge) * 105 + math.sin(v * 3) * 0.8);
      final drape =
          _s(edge - 0.02, edge + 0.035, u) *
          (day ? 0.5 : 0.86) *
          (0.86 + 0.14 * folds);
      final k = exposure * vig * words * (1 - drape);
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
        out(day ? ends(r, 0.10, 0.955) : ends(r, 0.047, 0.90)),
        out(day ? ends(g, 0.09, 0.93) : ends(g, 0.045, 0.875)),
        out(day ? ends(b, 0.08, 0.89) : ends(b, 0.040, 0.835)),
      );
    }
  }
  final quality = args.length > 5 ? int.parse(args[5]) : 88;
  final bytes = img.encodeJpg(picture, quality: quality);
  File(args[4]).writeAsBytesSync(bytes);

  double sum = 0;
  for (final p in picture) {
    sum += math.max(p.r, math.max(p.g, p.b));
  }
  final cx = RoomSpec.wx + clockX * RoomSpec.r;
  final cy =
      RoomSpec.sill + clockY * (RoomSpec.spring + RoomSpec.r - RoomSpec.sill);
  final face = Camera.project(cx, cy, -RoomSpec.depth, aspect);
  final rim = Camera.project(
    cx + clockR * RoomSpec.r,
    cy,
    -RoomSpec.depth,
    aspect,
  );
  stdout
    ..writeln(
      'mean value ${(sum / (w * h) / 255 * 100).toStringAsFixed(1)}%  ${bytes.length ~/ 1024} KB  ${clock.elapsed.inMilliseconds / 1000}s',
    )
    ..writeln('clock $face radius ${rim[0] - face[0]}')
    ..writeln(
      'pane left/bottom ${Camera.project(RoomSpec.wx - RoomSpec.r, RoomSpec.sill, -0.1, aspect)}',
    )
    ..writeln(
      'pane right/spring ${Camera.project(RoomSpec.wx + RoomSpec.r, RoomSpec.spring, -0.1, aspect)}',
    )
    ..writeln(
      'pane top ${Camera.project(RoomSpec.wx, RoomSpec.spring + RoomSpec.r, -0.1, aspect)}',
    );
}
