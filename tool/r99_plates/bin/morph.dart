// dart run bin/morph.dart <from> <to> <night|day> <samples> <out>
//
// Renders the frames between two plates. A name that ends in `.jpg` gets a
// quick look instead: every fourth frame, small, side by side; a sixth
// argument picks other frames, such as `10,12,14`.
import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:r99_plates/film.dart';
import 'package:r99_plates/jpeg.dart';
import 'package:r99_plates/morph.dart';
import 'package:r99_plates/tracer.dart';

const double aspect = 16 / 9;

/// The part of the plate in which anything moves, as in `r99_film.dart` in the
/// app, and how many frames there are. The app plays them at the pace of a
/// spring and mixes what goes by between two pictures of the screen. That
/// looks like one movement as long as neighbours are close together.
const Crop stage = (left: 0.33, top: 0.05, width: 0.33, height: 0.67);
const int frames = 73;

/// The most a film may weigh.
const int budget = 880 * 1024;

/// Things that stand are looked at; things on the move are not that sharp. So
/// frames are finest at both ends, 1 there and 0 on the way, and get there in
/// steps too small to see: a jump in sharpness looks like a jolt.
double _fineness(int f) =>
    math.max(1 - f / 5, math.max(0.0, 1 - (frames - 1 - f) / 15));

(int, int) _sizeOf(int f) {
  final w = 544 + 16 * (6 * _fineness(f)).round();
  return (w, (w * 732 / 640).round());
}

const (int, int) small = (300, 342);

/// The scenes a frame is made of, one for each moment of its exposure. Four
/// neighbouring pixels see different ones, so whatever moves leaves a trace
/// without steps in it.
const int moments = 48;

/// When the moment at [u], from 0 to 1, is, in frames from the middle one.
///
/// The shutter takes a while to open and to close: it is fully open for 0.4 of
/// a frame and at all for a whole one. That gives a trace soft ends.
double _shutter(double u) => u < 3 / 14
    ? -0.5 + math.sqrt(0.42 * u)
    : u > 11 / 14
    ? 0.5 - math.sqrt(0.42 * (1 - u))
    : 0.7 * (u - 0.5);

Exposure _trace(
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
  // The first frame is the first plate, and the last one the second.
  final rests = f == 0 || f == frames - 1;
  final dice = math.Random(f);
  final tracers = [
    for (var m = 0; m < (rests ? 1 : moments); m++)
      Tracer(
        morph.at(
          (f + (rests ? 0 : _shutter((m + 0.5) / moments))) / (frames - 1),
          dice: dice.nextDouble(),
        ),
        f * 7919 + m * 101 + 13,
      ),
  ];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      final mine = (x % 2 * 2 + y % 2 + 0.5) / 4;
      var n = spp;
      for (var s = 0; s < n; s++) {
        final u = (s % spp + mine) / spp;
        final tracer = tracers[(u * tracers.length).floor()];
        tracer.sample(
          stage.left + (x + tracer.rng.next()) / w * stage.width,
          stage.top + (y + tracer.rng.next()) / h * stage.height,
          aspect,
        );
        // A glint in glass is rare and bright: it takes more to be smooth.
        if (tracer.glassy) n = spp * 5;
        out[0][i] += math.min(tracer.lr, 4);
        out[1][i] += math.min(tracer.lg, 4);
        out[2][i] += math.min(tracer.lb, 4);
        for (var k = 0; k < 10; k++) {
          seen[i * 10 + k] += math.min(tracer.seen[k], k == 9 ? 20 : 4);
        }
      }
      for (final channel in out) {
        channel[i] /= n;
      }
      for (var k = 0; k < 10; k++) {
        seen[i * 10 + k] /= n;
      }
    }
  }
  return Exposure(out, seen, w, h);
}

/// Runs work on all cores but a few. What finishes a frame goes first, so that
/// few of them have to be kept.
class _Pool {
  int _free = math.max(1, Platform.numberOfProcessors - 4);
  final Queue<void Function()> _soon = Queue(), _later = Queue();

  Future<T> run<T>(T Function() work, {bool first = false}) async {
    if (_free > 0) {
      _free--;
    } else {
      final turn = Completer<void>();
      (first ? _soon : _later).add(turn.complete);
      await turn.future;
    }
    try {
      return await Isolate.run(work);
    } finally {
      if (_soon.isNotEmpty) {
        _soon.removeFirst()();
      } else if (_later.isNotEmpty) {
        _later.removeFirst()();
      } else {
        _free++;
      }
    }
  }
}

// Work goes to another isolate together with all that the function around it
// knows, so these know little.
Exposure Function() _tracing(
  String from,
  String to,
  bool day,
  int f,
  (int, int) size,
  int spp,
) =>
    () => _trace(from, to, day, f, size, spp);

T Function() _developing<T>(
  Exposure frame,
  List<(Exposure, double)> beside,
  bool day,
  T Function(img.Image) end,
) => () {
  final light = denoise(frame, beside: beside);
  return end(develop(light, frame.w, frame.h, day: day, crop: stage));
};

img.Image _asItIs(img.Image picture) => picture;

const List<int> _qualities = [
  70, 67, 64, 61, 58, 55, 52, 49, 46, 43, 40, 37, 34, //
];

/// A frame in all qualities, better at both ends of the film.
List<Uint8List> Function(img.Image) _written(int f) => (picture) {
  final waves = JpegPicture(picture);
  return [
    for (final q in _qualities)
      waves.encode((q + (80 - q) * _fineness(f)).round()),
  ];
};

/// How much the frames beside a frame count.
const Map<int, double> _beside = {-2: 1 / 6, -1: 2 / 3, 1: 2 / 3, 2: 1 / 6};

Future<void> main(List<String> args) async {
  final from = args[0], to = args[1], day = args[2] == 'day';
  final spp = int.parse(args[3]);
  final look = args[4].endsWith('.jpg');
  final clock = Stopwatch()..start();
  final pool = _Pool();

  final todo = !look
      ? [for (var f = 0; f < frames; f++) f]
      : args.length > 5
      ? [for (final f in args[5].split(',')) int.parse(f)]
      : [for (var f = 4; f < frames; f += 4) f];
  final traced = <int, Future<Exposure>>{
    for (final f in todo)
      f: () {
        final size = look ? small : _sizeOf(f);
        // Where nothing moves, twice the light costs little and shows.
        final light = look ? spp : (spp * (1 + _fineness(f))).round();
        return pool.run(_tracing(from, to, day, f, size, light));
      }(),
  };
  final left = {
    for (final f in todo)
      f: 1 + _beside.keys.where((d) => !look && traced[f + d] != null).length,
  };
  Future<T> finish<T>(int f, T Function(img.Image) end) async {
    final frame = await traced[f]!;
    final beside = [
      if (!look)
        for (final MapEntry(key: d, value: share) in _beside.entries)
          if (traced[f + d] case final other?) (await other, share),
    ];
    final done = await pool.run(
      _developing(frame, beside, day, end),
      first: true,
    );
    // A frame nobody needs any more is let go.
    for (final d in [0, if (!look) ..._beside.keys]) {
      if (left[f + d] case final n?) {
        left[f + d] = n - 1;
        if (n == 1) traced[f + d] = Completer<Exposure>().future;
      }
    }
    return done;
  }

  final Uint8List bytes;
  if (look) {
    final pictures = await Future.wait([
      for (final f in todo) finish(f, _asItIs),
    ]);
    final columns = math.min(todo.length, 6);
    final sheet = img.Image(
      width: columns * small.$1,
      height: (todo.length / columns).ceil() * small.$2,
    );
    for (final (i, picture) in pictures.indexed) {
      img.compositeImage(
        sheet,
        picture,
        dstX: i % columns * small.$1,
        dstY: i ~/ columns * small.$2,
        blend: img.BlendMode.direct,
      );
    }
    bytes = JpegPicture(sheet).encode(84);
  } else {
    // As good as can be, unless the film gets too heavy for a phone.
    final written = await Future.wait([
      for (final f in todo) finish(f, _written(f)),
    ]);
    var film = Uint8List(0);
    for (final (i, q) in _qualities.indexed) {
      film = bindFilm([for (final frame in written) frame[i]]);
      if (film.length > budget) continue;
      stdout.write('quality $q, ');
      break;
    }
    bytes = film;
  }
  File(args[4]).writeAsBytesSync(bytes);
  stdout.writeln(
    '$from-$to ${day ? 'day' : 'night'} ${bytes.length ~/ 1024} KB '
    '${clock.elapsed.inMilliseconds / 1000}s',
  );
}
