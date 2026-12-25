// dart run bin/lamp.dart <scene> <samples> <out.jpg>
//
// What the lamp of the night does to a plate when it stands somewhere else, in
// seventeen grey cells of one picture. The app puts its light together from them
// (`shaders/r99_lamp.frag`):
//
//   0-4   the light of the lamp on the object against all other light, when
//         the lamp hangs in the middle, on the left, on the right, above and
//         below
//   5-9   the shadow of the object on the wall, for the same five places
//   10    the light of the lamp on the wall against all other light, if its
//         cone were open
//   11    where the object stands
//   12    the light of the moon on the floor
//   13    the same without the plinth
//   14    the light of the moon on the floor against all other light
//   15    the light of the lamp on the wall as the film gets it
//   16    the light of the moon on the floor as the film gets it
//
// Light against other light is written as what it does to a picture: how many
// times as bright it gets, on a scale of steps that the eye finds equal
// ([_code]). Where light goes, the app divides by that; where it comes, the app
// adds the light itself, or it would also make the grain in the dark brighter.
//
// It also prints the colours of the lamp and the moon: against the light
// without them, on the object, the wall and the floor, and on wall and floor as
// they are.
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:r99_plates/film.dart';
import 'package:r99_plates/scenes.dart';
import 'package:r99_plates/tracer.dart';

const double aspect = 16 / 9;
const int w = 320, h = 366;

/// The parts of the plate that the cells show.
const Crop stage = (left: 0.33, top: 0.05, width: 0.33, height: 0.67);
const Crop floor = (left: 0.45, top: 0.72, width: 0.33, height: 0.26);

/// The five places of the lamp, in radians. `R99Depth` has the same numbers.
const double yaw = 16 * math.pi / 180, pitch = 12 * math.pi / 180;
const List<(double, double)> places = [
  (0, 0),
  (-yaw, 0),
  (yaw, 0),
  (0, pitch),
  (0, -pitch),
];

/// What is asked of the tracer: which light, and what is there.
typedef Shot = ({
  int place,
  bool moon,
  bool rest,
  bool lamp,
  bool open,
  bool wide,
  bool object,
  bool seen,
  bool bounce,
  Skip skip,
  Crop crop,
});

/// A light that shines in the room, but not straight on what is seen.
enum Skip { none, lamp, moon }

Shot shot({
  int place = 0,
  bool moon = false,
  bool rest = false,
  bool lamp = false,
  bool open = false,
  bool wide = false,
  bool object = true,
  bool seen = true,
  bool bounce = true,
  Skip skip = Skip.none,
  Crop crop = stage,
}) => (
  place: place,
  moon: moon,
  rest: rest,
  lamp: lamp,
  open: open,
  wide: wide,
  object: object,
  seen: seen,
  bounce: bounce,
  skip: skip,
  crop: crop,
);

Set<Shape> _all(List<Shape> shapes) => {
  for (final s in shapes) ...s is Group ? _all(s.shapes) : {s},
};

/// Three numbers of light, ten of what it fell on, and how much of the pixel
/// is the object. Light that things have of their own is no light of ours,
/// unless all the rest is asked for.
Float32List _rows(String name, Shot shot, int from, int step, int spp) {
  final (y, p) = places[shot.place];
  final whole = buildScene(name, false, yaw: y, pitch: p);
  final standing = [...plinth(), ...props(name, false).shapes];
  // With an open moon there is no house around the floor, and the shadow of an
  // open lamp falls on a wall without a window.
  final walls = shot.open
      ? [
          ...room().whereType<Floor>(),
          if (shot.lamp)
            Box(matte(0xBBBBBB, grain: 0), 0, 2, -0.5, 9, 3, 0.5, wear: 0),
        ]
      : room();
  final scene = Scene(
    whole.look.only(
      moon: shot.moon,
      rest: shot.rest,
      lamp: shot.lamp,
      open: shot.open || shot.wide,
    ),
    [...walls, if (shot.object) ...standing],
    shot.rest ? whole.rects : const [],
  );
  final tracer = Tracer(
    scene,
    // The same chances for every place of the lamp: what is noise in one is
    // the same noise in the others, and no change of light.
    from * 7919 + 17,
    shown: shot.seen ? null : walls,
    bounce: shot.bounce,
    near: shot.skip == Skip.none
        ? null
        : whole.look.only(
            moon: shot.moon && shot.skip != Skip.moon,
            rest: shot.rest,
            lamp: shot.lamp && shot.skip != Skip.lamp,
          ),
  );
  final object = _all(standing);
  final side = math.sqrt(spp).floor(), n = side * side;
  final rows = [for (var y = from; y < h; y += step) y];
  final out = Float32List(rows.length * w * 14);
  var i = 0;
  for (final y in rows) {
    for (var x = 0; x < w; x++, i += 14) {
      final all = Float64List(13), its = Float64List(13);
      var hits = 0;
      tracer.begin();
      for (var s = 0; s < n; s++) {
        tracer.sample(
          shot.crop.left +
              (x + (s % side + tracer.rng.next()) / side) / w * shot.crop.width,
          shot.crop.top +
              (y + (s ~/ side + tracer.rng.next()) / side) /
                  h *
                  shot.crop.height,
          aspect,
        );
        final its_ = shot.seen && shot.object && object.contains(tracer.first);
        if (its_) hits++;
        final own = shot.rest ? 0.0 : 1.0, seen = tracer.seen;
        for (final sum in [all, if (its_) its]) {
          sum[0] += math.min(3, math.max(0, tracer.lr - own * seen[3]));
          sum[1] += math.min(3, math.max(0, tracer.lg - own * seen[4]));
          sum[2] += math.min(3, math.max(0, tracer.lb - own * seen[5]));
          for (var k = 0; k < 10; k++) {
            sum[3 + k] += k > 2 && k < 6 && !shot.rest
                ? 0
                : math.min(seen[k], k == 9 ? 20 : 4);
          }
        }
      }
      // At its edge, only what belongs to the object.
      final sum = hits > 0 ? its : all;
      final count = hits > 0 ? hits : n;
      for (var k = 0; k < 13; k++) {
        out[i + k] = sum[k] / count;
      }
      out[i + 13] = hits / n;
    }
  }
  return out;
}

class _Light {
  _Light(this.rgb, this.cover);
  final List<Float32List> rgb;
  final Float32List cover;

  double at(int i) => 0.3 * rgb[0][i] + 0.55 * rgb[1][i] + 0.15 * rgb[2][i];
}

Future<_Light> _trace(
  String name,
  Shot shot,
  int spp, {
  bool soft = true,
}) async {
  final jobs = math.max(1, Platform.numberOfProcessors - 3);
  final parts = await Future.wait([
    for (var i = 0; i < jobs; i++)
      Isolate.run(() => _rows(name, shot, i, jobs, spp)),
  ]);
  final rgb = List.generate(3, (_) => Float32List(w * h));
  final seen = Float32List(w * h * 10), cover = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    final p = parts[y % jobs];
    for (var x = 0; x < w; x++) {
      final i = y * w + x, q = (y ~/ jobs * w + x) * 14;
      for (var k = 0; k < 3; k++) {
        rgb[k][i] = p[q + k];
      }
      seen.setRange(i * 10, i * 10 + 10, p, q + 3);
      cover[i] = p[q + 13];
    }
  }
  return _Light(soft ? denoise(Exposure(rgb, seen, w, h)) : rgb, cover);
}

/// The light [on] a spot against all [other] light there, as a grey.
double _code(double on, double other) => math.log(1 + on / (other + 1e-5)) / 4;

/// [light] as the film gets it, on the part of the plate that [crop] is.
Float32List _filmed(_Light light, Crop crop) => Float32List.fromList([
  for (var p = 0; p < w * h; p++)
    math.sqrt(
      light.at(p) *
          exposed(
            crop.left + (p % w + 0.5) / w * crop.width,
            crop.top + (p ~/ w + 0.5) / h * crop.height,
            day: false,
          ),
    ),
]);

/// The edge of a shadow without the noise of its few rays. It is much wider
/// than what is taken away here.
Float32List _calm(Float32List a) {
  var c = a;
  for (final (dx, dy) in const [(1, 0), (0, 1)]) {
    final b = Float32List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        double at(int s) =>
            c[(y + dy * s).clamp(0, h - 1) * w + (x + dx * s).clamp(0, w - 1)];
        b[y * w + x] = 0.25 * at(-1) + 0.5 * at(0) + 0.25 * at(1);
      }
    }
    c = b;
  }
  return c;
}

/// Carries what is known where [known] is set into the pixels around it.
void _spread(Float32List a, Float32List known) {
  final done = [for (final k in known) k > 0];
  for (var pass = 0; pass < 24; pass++) {
    final next = <int, double>{};
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (done[y * w + x]) continue;
        var sum = 0.0, n = 0;
        for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
          final u = x + dx, v = y + dy;
          if (u < 0 || v < 0 || u >= w || v >= h || !done[v * w + u]) continue;
          sum += a[v * w + u];
          n++;
        }
        if (n > 0) next[y * w + x] = sum / n;
      }
    }
    next.forEach((i, v) {
      a[i] = v;
      done[i] = true;
    });
  }
  for (final (i, there) in done.indexed) {
    if (!there) a[i] = 0.5;
  }
}

/// The colour of [a], against that of [b] if there is one.
String _tint(_Light a, _Light? b, bool Function(int i) where) {
  final sa = [0.0, 0.0, 0.0], sb = [0.0, 0.0, 0.0];
  for (var i = 0; i < w * h; i++) {
    if (!where(i)) continue;
    for (var k = 0; k < 3; k++) {
      sa[k] += a.rgb[k][i];
      sb[k] += b?.rgb[k][i] ?? 1;
    }
  }
  double lum(List<double> c) => 0.3 * c[0] + 0.55 * c[1] + 0.15 * c[2];
  final k = lum(sb) / lum(sa);
  final all = [
    for (var i = 0; i < 3; i++) (sa[i] / sb[i] * k).toStringAsFixed(3),
  ];
  return '(${all.join(', ')}),';
}

Future<void> main(List<String> args) async {
  final name = args[0], spp = int.parse(args[1]);
  final clock = Stopwatch()..start();
  final cells = <Float32List>[];

  // The object, and all the light on it that is not the lamp's.
  final rest = await _trace(name, shot(moon: true, rest: true), spp);
  final cover = rest.cover;
  for (var i = 0; i < places.length; i++) {
    final lamp = await _trace(name, shot(place: i, lamp: true), spp);
    if (i == 0) {
      stdout.writeln('$name on it ${_tint(lamp, rest, (i) => cover[i] > 0.9)}');
    }
    final cell = Float32List.fromList([
      for (var p = 0; p < w * h; p++) _code(lamp.at(p), rest.at(p)),
    ]);
    _spread(cell, cover);
    cells.add(cell);
  }

  // The wall behind it.
  final open = await _trace(
    name,
    shot(lamp: true, open: true, object: false, bounce: false),
    spp ~/ 4,
  );
  for (var i = 0; i < places.length; i++) {
    final bare = i == 0
        ? open
        : await _trace(
            name,
            shot(
              place: i,
              lamp: true,
              open: true,
              object: false,
              bounce: false,
            ),
            spp ~/ 4,
          );
    final shaded = await _trace(
      name,
      shot(place: i, lamp: true, open: true, seen: false, bounce: false),
      spp * 2,
      soft: false,
    );
    cells.add(
      _calm(
        Float32List.fromList([
          for (var p = 0; p < w * h; p++) shaded.at(p) / (bare.at(p) + 1e-5),
        ]),
      ),
    );
  }
  final wall = await _trace(
    name,
    shot(moon: true, rest: true, lamp: true, skip: Skip.lamp, seen: false),
    spp,
  );
  bool bare(int i) => i ~/ w < h * 0.8 && i % w < w * 0.75;
  stdout.writeln('$name on the wall ${_tint(open, wall, bare)}');
  final lit = await _trace(
    name,
    shot(lamp: true, wide: true, object: false, bounce: false),
    spp,
  );
  cells
    ..add(
      Float32List.fromList([
        for (var p = 0; p < w * h; p++) _code(lit.at(p), wall.at(p)),
      ]),
    )
    ..add(cover);

  // The floor, on which the moon draws the window.
  final full = await _trace(
    name,
    shot(moon: true, open: true, object: false, bounce: false, crop: floor),
    spp,
    soft: false,
  );
  final patch = await _trace(
    name,
    shot(moon: true, seen: false, bounce: false, crop: floor),
    spp * 2,
    soft: false,
  );
  final free = await _trace(
    name,
    shot(moon: true, object: false, bounce: false, crop: floor),
    spp * 2,
    soft: false,
  );
  final dark = await _trace(
    name,
    shot(
      moon: true,
      rest: true,
      lamp: true,
      skip: Skip.moon,
      seen: false,
      crop: floor,
    ),
    spp,
  );
  // Where the light of the moon may lie.
  bool near(int i) => i % w > w * 0.2 && i ~/ w > h * 0.25;
  stdout
    ..writeln('$name moon on the floor ${_tint(full, dark, near)}')
    ..writeln('$name light of the lamp ${_tint(open, null, bare)}')
    ..writeln('$name light of the moon ${_tint(full, null, near)}');
  cells
    ..add(
      _calm(
        Float32List.fromList([
          for (var p = 0; p < w * h; p++) patch.at(p) / (full.at(p) + 1e-5),
        ]),
      ),
    )
    ..add(
      _calm(
        Float32List.fromList([
          for (var p = 0; p < w * h; p++) free.at(p) / (full.at(p) + 1e-5),
        ]),
      ),
    )
    ..add(
      Float32List.fromList([
        for (var p = 0; p < w * h; p++) _code(full.at(p), dark.at(p)),
      ]),
    )
    ..add(_filmed(lit, stage))
    ..add(_filmed(full, floor));

  final sheet = img.Image(width: w * 4, height: h * 5);
  for (final (c, cell) in cells.indexed) {
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final v = (cell[y * w + x].clamp(0.0, 1.0) * 255).round();
        sheet.setPixelRgb(c % 4 * w + x, c ~/ 4 * h + y, v, v, v);
      }
    }
  }
  final bytes = img.encodeJpg(sheet, quality: 92);
  File(args[2]).writeAsBytesSync(bytes);
  stdout.writeln(
    '${bytes.length ~/ 1024} KB, ${clock.elapsed.inMilliseconds / 1000}s',
  );
}
