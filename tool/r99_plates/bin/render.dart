// dart run bin/render.dart <scene> <night|day> <width> <samples> <out.jpg> [quality]
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:r99_plates/film.dart';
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

  final picture = develop(c, w, h, day: day);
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
