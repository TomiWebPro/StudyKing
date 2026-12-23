// dart run bin/behind.dart <scene> <night|day> <samples> <out.jpg> [shape.png]
//     [quality]
//
// What is behind the object on a plate and its plinth: the same wall, skirting
// and floor in the same light, with the shadows on them, but without the thing
// that throws them. The app needs it where a camera moves, because then more of
// the wall comes out from behind the object. The second picture is the shape of
// the object, as the alpha of a white one.
//
// Both show [part] of a plate of 1920 pixels.
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:r99_plates/film.dart';
import 'package:r99_plates/scenes.dart';
import 'package:r99_plates/tracer.dart';

const double aspect = 16 / 9;
const int wide = 1920, high = 1080;

/// In pixels of the plate; `R99Behind.part` in the app is the same.
const int left = 704, top = 360, w = 416, h = 576;

/// So much more is traced on each side: bright things shine into the film
/// around them, and the denoiser looks about.
const int rim = 72, tw = w + 2 * rim, th = h + 2 * rim;

Set<Shape> _all(List<Shape> shapes) => {
  for (final s in shapes) ...s is Group ? _all(s.shapes) : {s},
};

/// Three numbers of light, ten of what it fell on, and how much of the pixel is
/// the object.
Float32List _rows(String name, bool day, int from, int step, int spp) {
  final whole = buildScene(name, day);
  final walls = room();
  final standing = [...plinth(), ...props(name, day).shapes];
  final scene = Scene(whole.look, [...walls, ...standing], whole.rects);
  final behind = Tracer(scene, from * 7919 + 13, shown: walls);
  final shape = Tracer(scene, from * 7919 + 13, bounce: false);
  final object = _all(standing);
  final side = math.sqrt(spp).floor();
  final rows = [for (var y = from; y < th; y += step) y];
  final out = Float32List(rows.length * tw * 14);
  var i = 0;
  double across(double x) => (left - rim + x) / wide;
  double down(double y) => (top - rim + y) / high;
  for (final y in rows) {
    for (var x = 0; x < tw; x++, i += 14) {
      var n = side * side;
      behind.begin();
      for (var s = 0; s < n; s++) {
        behind.sample(
          across(x + (s % side + behind.rng.next()) / side),
          down(y + (s ~/ side % side + behind.rng.next()) / side),
          aspect,
        );
        if (behind.glassy) n = side * side * 5;
        final most = behind.glassy ? 2.5 : 6.0;
        out[i] += math.min(behind.lr, most);
        out[i + 1] += math.min(behind.lg, most);
        out[i + 2] += math.min(behind.lb, most);
        for (var k = 0; k < 10; k++) {
          out[i + 3 + k] += math.min(behind.seen[k], k == 9 ? 20 : 6);
        }
      }
      for (var k = 0; k < 13; k++) {
        out[i + k] /= n;
      }
      var hits = 0;
      shape.begin();
      for (var s = 0; s < 16; s++) {
        shape.sample(
          across(x + (s % 4 + 0.5) / 4),
          down(y + (s ~/ 4 + 0.5) / 4),
          aspect,
        );
        if (object.contains(shape.first)) hits++;
      }
      out[i + 13] = hits / 16;
    }
  }
  return out;
}

Future<void> main(List<String> args) async {
  final scene = args[0], day = args[1] == 'day', spp = int.parse(args[2]);
  final clock = Stopwatch()..start();
  final jobs = math.max(1, Platform.numberOfProcessors - 2);
  final parts = await Future.wait([
    for (var i = 0; i < jobs; i++)
      Isolate.run(() => _rows(scene, day, i, jobs, spp)),
  ]);
  final c = List.generate(3, (_) => Float32List(tw * th));
  final seen = Float32List(tw * th * 10);
  final cover = Float32List(tw * th);
  for (var y = 0; y < th; y++) {
    final p = parts[y % jobs];
    for (var x = 0; x < tw; x++) {
      final to = y * tw + x, at = ((y ~/ jobs) * tw + x) * 14;
      for (var k = 0; k < 3; k++) {
        c[k][to] = p[at + k];
      }
      seen.setRange(to * 10, to * 10 + 10, p, at + 3);
      cover[to] = p[at + 13];
    }
  }
  final picture = develop(
    denoise(Exposure(c, seen, tw, th)),
    tw,
    th,
    day: day,
    crop: (
      left: (left - rim) / wide,
      top: (top - rim) / high,
      width: tw / wide,
      height: th / high,
    ),
  );
  grain(picture, day: day, whole: wide, from: (left - rim, top - rim));
  img.Image cut(img.Image from) =>
      img.copyCrop(from, x: rim, y: rim, width: w, height: h);
  final quality = args.length > 5 ? int.parse(args[5]) : 84;
  File(args[3]).writeAsBytesSync(img.encodeJpg(cut(picture), quality: quality));
  if (args.length > 4) {
    final shape = img.Image(width: tw, height: th, numChannels: 4);
    for (final p in shape) {
      p.setRgba(255, 255, 255, (cover[p.y * tw + p.x] * 255).round());
    }
    File(args[4]).writeAsBytesSync(img.encodePng(cut(shape), level: 9));
  }
  stdout.writeln('done in ${clock.elapsed.inMilliseconds / 1000}s');
}
