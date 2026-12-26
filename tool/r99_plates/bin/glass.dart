// dart run bin/glass.dart <night|day> <samples> <out> [frame,frame]
//
// Renders the hourglass from full to empty. A name that ends in `.jpg` gets a
// quick look at a few frames, side by side, instead.
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:r99_plates/baked.dart';
import 'package:r99_plates/film.dart';
import 'package:r99_plates/jpeg.dart';
import 'package:r99_plates/scenes.dart';
import 'package:r99_plates/tracer.dart';

const double aspect = 16 / 9;

/// The glass on the plate, and how many levels there are. `r99_sand.dart` in
/// the app has the same numbers.
const Crop glass = (left: 0.434, top: 0.275, width: 0.156, height: 0.31);
const int frames = 25;
const (int, int) size = (360, 402);

/// The share of the sand that is still above in a frame.
double _left(int f) => 1 - f / (frames - 1);

List<Float32List> _frame(bool day, int f, int spp, int baked) {
  Baked.use(baked);
  final (w, h) = size;
  final out = List.generate(3, (_) => Float32List(w * h));
  final seen = Float32List(w * h * 10);
  // The same grain in every frame, so that only the sand moves.
  final tracer = Tracer(buildScene('focus', day, sand: _left(f)), 4711);
  for (var i = 0; i < w * h; i++) {
    final x = i % w, y = i ~/ w;
    final sum = [0.0, 0.0, 0.0];
    final first = List.filled(10, 0.0);
    var n = spp;
    tracer.begin();
    for (var s = 0; s < n; s++) {
      tracer.sample(
        glass.left + (x + tracer.rng.next()) / w * glass.width,
        glass.top + (y + tracer.rng.next()) / h * glass.height,
        aspect,
      );
      if (tracer.glassy) n = spp * 3;
      sum[0] += math.min(tracer.lr, 4);
      sum[1] += math.min(tracer.lg, 4);
      sum[2] += math.min(tracer.lb, 4);
      for (var k = 0; k < 10; k++) {
        first[k] += math.min(tracer.seen[k], k == 9 ? 20 : 4);
      }
    }
    for (var k = 0; k < 3; k++) {
      out[k][i] = sum[k] / n;
    }
    for (var k = 0; k < 10; k++) {
      seen[i * 10 + k] = first[k] / n;
    }
  }
  return denoise(Exposure(out, seen, w, h));
}

Future<void> main(List<String> args) async {
  final day = args[0] == 'day', spp = int.parse(args[1]);
  final look = args[2].endsWith('.jpg');
  final clock = Stopwatch()..start();
  final todo = args.length > 3
      ? [for (final f in args[3].split(',')) int.parse(f)]
      : [for (var f = 0; f < frames; f++) f];
  final baked = await bakeRoom();
  final pictures = <int, img.Image>{};
  var next = 0;
  Future<void> work() async {
    while (next < todo.length) {
      final f = todo[next++];
      final frame = await Isolate.run(() => _frame(day, f, spp, baked));
      pictures[f] = develop(frame, size.$1, size.$2, day: day, crop: glass);
    }
  }

  await Future.wait([
    for (var i = 0; i < math.max(1, Platform.numberOfProcessors - 4); i++)
      work(),
  ]);
  final Uint8List bytes;
  if (look) {
    final sheet = img.Image(width: todo.length * size.$1, height: size.$2);
    for (final (i, f) in todo.indexed) {
      img.compositeImage(
        sheet,
        pictures[f]!,
        dstX: i * size.$1,
        blend: img.BlendMode.direct,
      );
    }
    bytes = img.encodeJpg(sheet, quality: 88);
  } else {
    bytes = bindFilm([
      for (final f in todo) JpegPicture(pictures[f]!).encode(86),
    ]);
  }
  File(args[2]).writeAsBytesSync(bytes);
  stdout.writeln(
    'glass ${day ? 'day' : 'night'} ${bytes.length ~/ 1024} KB '
    '${clock.elapsed.inMilliseconds / 1000}s',
  );
  // Where the thread ends, for the grains that fall along it.
  stdout.writeln(
    [
      for (var f = 0; f < frames; f++) sandIn(_left(f)).hill.toStringAsFixed(3),
    ].join(', '),
  );
}
