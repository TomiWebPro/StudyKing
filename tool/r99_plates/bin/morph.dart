// dart run bin/morph.dart <from> <to> <night|day> <samples> <out>
//
// Renders the frames between two plates. A name that ends in `.jpg` gets a
// quick look instead: every fourth frame, small, side by side; a sixth
// argument picks other frames, such as `10,12,14`.
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:r99_plates/film.dart';
import 'package:r99_plates/morph.dart';
import 'package:r99_plates/tracer.dart';

const double aspect = 16 / 9;

/// The part of the plate in which anything moves, and how many frames there
/// are. `r99_morph.dart` in the app has the same numbers.
const Crop stage = (left: 0.33, top: 0.05, width: 0.33, height: 0.67);
const int frames = 52;

/// Things that stand are looked at; things on the move are not that sharp.
/// The first and the last frames are as fine as the plate itself, and towards
/// the end they get there little by little.
const int still = 5, nearly = 13;
const (int, int) fine = (640, 732),
    middle = (544, 622),
    coarse = (464, 530),
    small = (300, 342);

/// The most a film may weigh.
const int budget = 640 * 1024;

/// Moments per frame, and the part of its time the shutter is open.
const int moments = 6;
const double open = 0.7;

(int, int) _sizeOf(int f) => f < 2 || f >= frames - still
    ? fine
    : f < 5 || f >= frames - nearly
    ? middle
    : coarse;

List<Float32List> _frame(
  String from,
  String to,
  bool day,
  int f,
  (int, int) size,
  int spp,
) {
  final (w, h) = size;
  final out = List.generate(3, (_) => Float32List(w * h));
  final seen = Float32List(w * h * 10);
  final morph = Morph(from, to, day);
  final each = math.max(1, spp ~/ moments);
  for (var m = 0; m < moments; m++) {
    // The first frame is the first plate, and the last one the second.
    final t = f == 0 || f == frames - 1
        ? f / (frames - 1)
        : (f + ((m + 0.5) / moments - 0.5) * open) / (frames - 1);
    final tracer = Tracer(morph.at(t), f * 7919 + m * 101 + 13);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        final sum = [0.0, 0.0, 0.0];
        final first = List.filled(10, 0.0);
        var n = each;
        for (var s = 0; s < n; s++) {
          tracer.sample(
            stage.left + (x + tracer.rng.next()) / w * stage.width,
            stage.top + (y + tracer.rng.next()) / h * stage.height,
            aspect,
          );
          // A glint in glass is rare and bright: it takes more to be smooth.
          if (tracer.glassy) n = each * 5;
          sum[0] += math.min(tracer.lr, 4);
          sum[1] += math.min(tracer.lg, 4);
          sum[2] += math.min(tracer.lb, 4);
          for (var k = 0; k < 10; k++) {
            first[k] += math.min(tracer.seen[k], k == 9 ? 20 : 4);
          }
        }
        for (var k = 0; k < 3; k++) {
          out[k][i] += sum[k] / (n * moments);
        }
        for (var k = 0; k < 10; k++) {
          seen[i * 10 + k] += first[k] / (n * moments);
        }
      }
    }
  }
  denoise(out, seen, w, h);
  return out;
}

Uint8List _encode(img.Image picture, int quality) =>
    img.encodeJpg(picture, quality: quality, chroma: img.JpegChroma.yuv420);

Future<void> main(List<String> args) async {
  final from = args[0], to = args[1], day = args[2] == 'day';
  final spp = int.parse(args[3]);
  final look = args[4].endsWith('.jpg');
  final clock = Stopwatch()..start();

  final todo = !look
      ? [for (var f = 0; f < frames; f++) f]
      : args.length > 5
      ? [for (final f in args[5].split(',')) int.parse(f)]
      : [for (var f = 3; f < frames; f += 4) f];
  final pictures = <int, img.Image>{};
  var next = 0;
  Future<void> work() async {
    while (next < todo.length) {
      final f = todo[next++];
      final size = look ? small : _sizeOf(f);
      // Where nothing moves, twice the light costs little and shows.
      final light = spp * (!look && _sizeOf(f) == fine ? 2 : 1);
      final frame = await Isolate.run(
        () => _frame(from, to, day, f, size, light),
      );
      pictures[f] = develop(frame, size.$1, size.$2, day: day, crop: stage);
    }
  }

  await Future.wait([
    for (var i = 0; i < math.max(1, Platform.numberOfProcessors - 4); i++)
      work(),
  ]);
  final Uint8List bytes;
  if (look) {
    final columns = math.min(todo.length, 6);
    final sheet = img.Image(
      width: columns * small.$1,
      height: (todo.length / columns).ceil() * small.$2,
    );
    for (final (i, f) in todo.indexed) {
      img.compositeImage(
        sheet,
        pictures[f]!,
        dstX: i % columns * small.$1,
        dstY: i ~/ columns * small.$2,
        blend: img.BlendMode.direct,
      );
    }
    bytes = _encode(sheet, 84);
  } else {
    // As good as can be, unless the film gets too heavy for a phone.
    var film = Uint8List(0);
    for (var q = 70; q > 30; q -= 4) {
      film = bindFilm([
        for (final f in todo)
          _encode(pictures[f]!, _sizeOf(f) == fine ? math.min(q + 18, 84) : q),
      ]);
      if (film.length <= budget) break;
    }
    bytes = film;
  }
  File(args[4]).writeAsBytesSync(bytes);
  stdout.writeln(
    '$from-$to ${day ? 'day' : 'night'} ${bytes.length ~/ 1024} KB '
    '${clock.elapsed.inMilliseconds / 1000}s',
  );
}
