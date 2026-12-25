// dart run bin/render.dart <scene> <night|day> <width> <samples> <out.jpg>
//     [quality] [left,top,width,height]
//
// The last one picks a part of the plate, for a look at the details.
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:r99_plates/film.dart';
import 'package:r99_plates/scenes.dart';
import 'package:r99_plates/town.dart';
import 'package:r99_plates/tracer.dart';

const double aspect = 16 / 9;

/// Three numbers for each pixel of the light, and ten for what it fell on.
Float32List _rows(
  String scene,
  bool day,
  int w,
  int h,
  int from,
  int step,
  int spp,
  Crop crop,
) {
  final rows = [for (var y = from; y < h; y += step) y];
  final out = Float32List(rows.length * w * 13);
  final tracer = Tracer(buildScene(scene, day), from * 7919 + 13);
  final side = math.sqrt(spp).floor();
  var i = 0;
  for (final y in rows) {
    for (var x = 0; x < w; x++) {
      var n = side * side;
      final start = i;
      tracer.begin();
      for (var s = 0; s < n; s++) {
        final jx = (s % side + tracer.rng.next()) / side;
        final jy = (s ~/ side % side + tracer.rng.next()) / side;
        tracer.sample(
          crop.left + (x + jx) / w * crop.width,
          crop.top + (y + jy) / h * crop.height,
          aspect,
        );
        // One stray path must not leave a white speck.
        // A glint in glass is rare and bright: it takes more to be smooth.
        if (tracer.glassy) n = side * side * 5;
        final most = tracer.glassy ? 2.5 : 6.0;
        out[i] += math.min(tracer.lr, most);
        out[i + 1] += math.min(tracer.lg, most);
        out[i + 2] += math.min(tracer.lb, most);
        for (var k = 0; k < 10; k++) {
          out[i + 3 + k] += math.min(tracer.seen[k], k == 9 ? 20 : 6);
        }
      }
      for (; i < start + 13; i++) {
        out[i] /= n;
      }
    }
  }
  return out;
}

Future<void> main(List<String> args) async {
  final scene = args[0], day = args[1] == 'day';
  final w = int.parse(args[2]), spp = int.parse(args[3]);
  final part = args.length > 6
      ? [for (final v in args[6].split(',')) double.parse(v)]
      : null;
  final Crop crop = part == null
      ? wholePlate
      : (left: part[0], top: part[1], width: part[2], height: part[3]);
  final h = (w / aspect * crop.height / crop.width).round();
  final clock = Stopwatch()..start();
  final jobs = math.max(1, Platform.numberOfProcessors - 2);
  final parts = await Future.wait([
    for (var i = 0; i < jobs; i++)
      Isolate.run(() => _rows(scene, day, w, h, i, jobs, spp, crop)),
  ]);
  final c = List.generate(3, (_) => Float32List(w * h));
  final seen = Float32List(w * h * 10);
  for (var y = 0; y < h; y++) {
    final p = parts[y % jobs];
    final row = y ~/ jobs;
    for (var x = 0; x < w; x++) {
      for (var k = 0; k < 3; k++) {
        c[k][y * w + x] = p[(row * w + x) * 13 + k];
      }
      final at = (row * w + x) * 13 + 3;
      seen.setRange((y * w + x) * 10, (y * w + x) * 10 + 10, p, at);
    }
  }
  stdout.writeln('traced in ${clock.elapsed.inMilliseconds / 1000}s');

  final light = denoise(Exposure(c, seen, w, h));
  final picture = develop(light, w, h, day: day, crop: crop);
  grain(picture, day: day, whole: (w / crop.width).round());
  final quality = args.length > 5 ? int.parse(args[5]) : 88;
  final bytes = img.encodeJpg(picture, quality: quality);
  File(args[4]).writeAsBytesSync(bytes);

  double sum = 0;
  for (final p in picture) {
    sum += math.max(p.r, math.max(p.g, p.b));
  }
  final (cx, cy, cr) = dialOnWall();
  final face = Camera.project(cx, cy, 0, aspect);
  final rim = Camera.project(cx + cr, cy, 0, aspect);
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
