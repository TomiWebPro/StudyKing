// Renders the frames of a film on a graphics card, with `tracer.cl`. A card
// cannot call the textures of `scenes.dart`, which are functions, so all parts
// are painted onto maps beforehand, on all cores. What is on its way is mixed
// from the maps of its two ends, as `morph.dart` does it.
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'film.dart';
import 'morph.dart';
import 'opencl.dart';
import 'outside.dart';
import 'scenes.dart';
import 'tracer.dart';

// As in `tracer.cl`.
const int _inst = 40, _part = 16, _look = 56, _lamps = 8, _panes = 2;

/// So many metres one point of a map covers, and one of what is seen in
/// passing only.
const double _fine = 0.0008, _coarse = 0.002;

/// The long boards along the floor are painted this far to both sides.
const double _reach = 2.6;

/// One map: where it begins, how large it is, and what is at each point.
class _Map {
  _Map(this.first, this.w, this.h, this.at);
  final int first, w, h;

  /// Paints the point [a], [b], both from -1 to 1.
  final void Function(double a, double b, Surf o) at;
}

/// All that is known before the first frame. The same in every isolate, so
/// each can paint a share of the maps.
class _Yard {
  _Yard(String from, String to, bool day) : morph = Morph(from, to, day) {
    // The boards, the window and the plinth, in the order `tracer.cl` has.
    still = [
      for (final s in flat([...room(), ...plinth()])) s,
    ];
    void plane(
      Tex tex,
      double left,
      double low,
      double wide,
      double high,
      double step, {
      bool lies = false,
    }) => _map((wide / step).round() + 1, (high / step).round() + 1, (a, b, o) {
      final u = left + (a + 1) / 2 * wide, v = low + (b + 1) / 2 * high;
      o.rgb(0.5, 0.5, 0.5);
      lies ? tex(u, 0, v, 0, o) : tex(u, v, 0, 0, o);
    });
    final wall = room().whereType<WindowWall>().single.tex;
    final floor = room().whereType<Floor>().single.tex;
    plane(wall, -1.70, -0.01, 2.8, 3.06, 0.001);
    plane(wall, -7, 0, 14, 7, 0.008);
    plane(floor, -2.6, 0, 4.6, 3, 0.002, lies: true);
    plane(floor, -7, 0, 14, 8, 0.008, lies: true);
    for (final s in still) {
      _add(factsOf(s));
    }
    morph.parts.forEach(_add);
    // The plates themselves are not cut in pieces.
    for (final t in const [0.0, 1.0]) {
      for (final s in _own(morph.at(t))) {
        if (!_index.containsKey(s)) _add(factsOf(s));
      }
    }
  }

  final Morph morph;
  late final List<Placed> still;
  final List<_Map> maps = [];
  final List<double> parts = [], planes = [];
  final Map<Placed, int> _index = Map.identity();
  int points = 0;

  /// What stands on the plinth, but for glass.
  static List<Placed> _own(Scene scene) => [
    for (final s in flat([scene.shapes.whereType<Group>().last]))
      if (s is! Glass) s,
  ];

  void _map(int w, int h, void Function(double, double, Surf) at) {
    maps.add(_Map(points, w, h, at));
    points += w * h;
  }

  void _add(PartFacts p) {
    final s = p.shape, half = p.half, off = p.off;
    _index[s] = _index.length;
    var a = 0.0, b = 0.0, first = 0;
    final int look, unit;
    switch (s) {
      case Box():
        look = 0;
        unit = 0;
      case Frustum():
        look = 1;
        unit = 1;
        a = s.r0 / math.max(s.r0, s.r1);
        b = s.r1 / math.max(s.r0, s.r1);
      case Ball():
        look = 2;
        unit = 2;
      case Convex():
        look = 2;
        unit = 3;
        first = planes.length ~/ 4;
        planes.addAll(s.planes);
      case Field():
        look = 2;
        // Sand that is above reaches higher than the neck of the glass.
        unit = off[1] > 0 ? 4 : 5;
      default:
        throw StateError('no map for ${s.runtimeType}');
    }
    final squeeze = look == 0 && half[0] > _reach ? half[0] / _reach : 1.0;
    void paint(double x, double y, double z, int f, Surf o) {
      o.rgb(0.5, 0.5, 0.5);
      s.tex(
        x * half[0] + off[0],
        y * half[1] + off[1],
        z * half[2] + off[2],
        f,
        o,
      );
    }

    int wide(double metres) {
      final step = squeeze > 1 ? _coarse : _fine;
      return (metres / step).ceil().clamp(48, 2600) + 1;
    }

    final from = maps.length;
    if (look == 1) {
      final r = half[0];
      _map(wide(2 * math.pi * r), wide(2 * half[1]), (u, v, o) {
        final q = math.max(1e-4, a + (b - a) * (v + 1) / 2);
        paint(math.sin(u * math.pi) * q, v, math.cos(u * math.pi) * q, 0, o);
      });
      for (final (y, f) in const [(1.0, 1), (-1.0, 2)]) {
        _map(wide(2 * r), wide(2 * r), (u, v, o) => paint(u, y, v, f, o));
      }
      for (var i = 0; i < 3; i++) {
        _map(0, 0, (_, _, _) {});
      }
    } else {
      for (var f = 0; f < 6; f++) {
        final axis = f ~/ 2, on = f.isEven ? 1.0 : -1.0;
        final i = axis == 0 ? 2 : 0, j = axis == 1 ? 2 : 1;
        final k = i == 0 ? 1 / squeeze : 1.0;
        _map(wide(2 * half[i] * k), wide(2 * half[j]), (u, v, o) {
          final c = [0.0, 0.0, 0.0];
          c[axis] = on;
          c[i] = u * k;
          c[j] = v;
          if (look == 0) return paint(c[0], c[1], c[2], f, o);
          // Where the way out of the middle meets the surface.
          var lo = 0.0, hi = 1.0;
          for (var n = 0; n < 18; n++) {
            final m = (lo + hi) / 2;
            p.outside(c[0] * m, c[1] * m, c[2] * m) < 0 ? lo = m : hi = m;
          }
          paint(c[0] * lo, c[1] * lo, c[2] * lo, 0, o);
        });
      }
    }
    // How much it throws back is the same all over a part.
    final o = Surf();
    var spec = 0.0, n = 0;
    for (final m in maps.skip(from)) {
      if (m.w == 0) continue;
      for (var i = 0; i < 9; i++) {
        m.at((i % 3 - 1) * 0.7, (i ~/ 3 - 1) * 0.7, o);
        spec += o.spec;
        n++;
      }
    }
    parts.addAll([
      look.toDouble(), ...half, ...off, unit.toDouble(), a, b, //
      half.reduce(math.max), first.toDouble(), planes.length / 4 - first,
      spec / n, squeeze, 0,
    ]);
  }

  /// Paints every [jobs]th row of all maps.
  void fill(Pointer<Uint16> store, int job, int jobs) {
    final o = Surf();
    int whole(double v, double one) => (v * one).round().clamp(0, 65535);
    var row = 0;
    for (final m in maps) {
      for (var y = 0; y < m.h; y++) {
        if (row++ % jobs != job) continue;
        for (var x = 0; x < m.w; x++) {
          m.at(x / (m.w - 1) * 2 - 1, y / (m.h - 1) * 2 - 1, o);
          final k = (m.first + y * m.w + x) * 8;
          store[k] = whole(o.r, 32768);
          store[k + 1] = whole(o.g, 32768);
          store[k + 2] = whole(o.b, 32768);
          store[k + 3] = whole(o.rough, 32768);
          store[k + 4] = whole(o.er, 4096);
          store[k + 5] = whole(o.eg, 4096);
          store[k + 6] = whole(o.eb, 4096);
          store[k + 7] = whole(o.metal, 65535);
        }
      }
    }
  }

  /// Forty numbers that say all about [s].
  Float32List pack(Placed s) {
    final o = Float32List(_inst), mixed = Mixed.of[s];
    o.setAll(1, [s.cx, s.cy, s.cz, s.radius, ...s.rot.m]);
    o[17] = s is Box && s.sharp ? 1 : 0;
    o[18] = s.castsShadow ? 1 : 0;
    o[19] = s.relief;
    if (mixed != null) {
      o[0] = s is Box ? 0 : 5;
      o.setAll(14, mixed.half);
      o.setAll(20, [
        1, _index[mixed.a.shape]!.toDouble(), //
        _index[mixed.b.shape]!.toDouble(), mixed.s, mixed.glowA, mixed.glowB,
        mixed.seed.toDouble(), ...mixed.turn, ...mixed.half,
      ]);
      return o;
    }
    switch (s) {
      case Box():
        o.setAll(14, [s.hx, s.hy, s.hz]);
      case Frustum():
        o[0] = 1;
        o.setAll(14, [s.h2, s.r0, s.r1]);
      case Ball():
        o[0] = 2;
        o[14] = s.r;
      case Convex():
        o[0] = 3;
      case Field():
        o[0] = 4;
        o[14] = parts[_index[s]! * _part + 7];
      default:
        throw StateError('cannot draw ${s.runtimeType}');
    }
    if (_index[s] case final i?) {
      o[21] = i.toDouble();
    } else {
      // Only the light on its way is made anew for every moment.
      final c = Surf(), box = s as Box;
      box.tex(box.hx / 2, box.hy / 2, 0, 4, c);
      o[20] = 2;
      o.setAll(24, [c.er, c.eg, c.eb]);
    }
    return o;
  }
}

List<double> _unit(List<double> v) {
  final l = math.sqrt(v.fold<double>(0, (n, x) => n + x * x));
  return [for (final x in v) x / l];
}

Float32List _lookOf(Look l, Group group) {
  final h = l.hour;
  final o = Float32List(_look);
  o.setAll(0, [
    ..._unit(l.sunDir), ...l.sun, l.sunSoft, ...l.sky, ...l.ambient, //
    ...l.spotFrom,
    ..._unit([for (var i = 0; i < 3; i++) l.spotAt[i] - l.spotFrom[i]]),
    ...l.spot, l.spotCos, l.spotEdge, l.pane, l.spotSize, l.fall,
    ...h.low, ...h.mid, ...h.top, ...h.shade, ...h.beam, ...h.warm,
    h.stars, h.clouds, group.cx, group.cy, group.cz, group.radius,
  ]);
  return o;
}

/// A film on a graphics card.
class CardFilm {
  CardFilm._(this._yard, this._card, this._tex, this._atlas, this._glow)
    : _parts = _card.hold(Float32List.fromList(_yard.parts)),
      _planes = _card.hold(Float32List.fromList([..._yard.planes, 0])),
      _faces = _card.hold(
        Int32List.fromList([
          for (final m in _yard.maps) ...[m.first, m.w, m.h],
        ]),
      ),
      _hazes = _card.hold(
        Float32List.fromList([for (final d in Outside.here.depths) d.haze]),
      );

  final _Yard _yard;
  final Card _card;
  final CardBuffer _tex, _atlas, _glow, _parts, _planes, _faces, _hazes;

  Morph get morph => _yard.morph;

  /// Paints the maps and gets the card ready.
  static Future<CardFilm> open(
    String from,
    String to,
    bool day, {
    void Function(String)? log,
  }) async {
    final clock = Stopwatch()..start();
    void say(String s) => log?.call('$s ${clock.elapsedMilliseconds} ms');
    final yard = _Yard(from, to, day), bytes = yard.points * 16;
    say('${yard.maps.length} maps, ${bytes ~/ 1000000} MB');
    final store = memory<Uint16>(bytes), at = store.address;
    final jobs = Platform.numberOfProcessors;
    await Future.wait([
      for (var i = 0; i < jobs; i++)
        Isolate.run(_painting(from, to, day, at, i, jobs)),
    ]);
    say('painted');
    final card = Card(
      File('lib/tracer.cl').readAsStringSync(),
      'film',
      options: '-cl-fast-relaxed-math -DGLASS_RADIUS=${glassRadius}f',
    );
    say('compiled for ${card.name}');
    final tex = card.buffer(bytes)..let((b) => card.send(b, store, bytes));
    letGo(store);
    Uint8List picture(img.Image i) =>
        i.convert(numChannels: 4, alpha: 255).getBytes();
    final film = CardFilm._(
      yard,
      card,
      tex,
      card.hold(Outside.here.atlas.getBytes(order: img.ChannelOrder.rgba)),
      card.hold(picture(Outside.here.glow)),
    );
    say('ready');
    return film;
  }

  static void Function() _painting(
    String from,
    String to,
    bool day,
    int at,
    int job,
    int jobs,
  ) =>
      () => _Yard(from, to, day).fill(Pointer.fromAddress(at), job, jobs);

  /// The light in the part [stage] of the plate. The [scenes] are the moments
  /// of its exposure. Glass gets [more] times the [spp] samples.
  Future<Exposure> frame(
    List<Scene> scenes,
    Crop stage,
    (int, int) size,
    int spp, {
    required int seed,
    int more = 5,
    double most = 4,
  }) async {
    final (w, h) = size;
    final inst = <Float32List>[for (final s in _yard.still) _yard.pack(s)];
    final looks = Float32List(scenes.length * _look);
    final rects = Float32List(scenes.length * _lamps * 15);
    final glasses = Float32List(scenes.length * _panes * 5);
    final moments = Int32List(scenes.length * 4);
    for (final (m, scene) in scenes.indexed) {
      final group = scene.shapes.whereType<Group>().last;
      final own = _Yard._own(scene);
      final panes = flat([
        for (final s in scene.shapes)
          if (s is Group || s is Placed) s,
      ]).whereType<Glass>().toList();
      if (scene.rects.length > _lamps || panes.length > _panes) {
        throw StateError('too many lights');
      }
      looks.setAll(m * _look, _lookOf(scene.look, group));
      moments.setAll(m * 4, [
        inst.length, own.length, scene.rects.length, panes.length, //
      ]);
      for (final (i, r) in scene.rects.indexed) {
        rects.setAll((m * _lamps + i) * 15, [
          ...r.c, ...r.u, ...r.v, ...r.n, r.power.r, r.power.g, r.power.b, //
        ]);
      }
      for (final (i, g) in panes.indexed) {
        glasses.setAll((m * _panes + i) * 5, [
          g.cx, g.cy, g.cz, g.radius, math.min(g.top, 1e9), //
        ]);
      }
      inst.addAll(own.map(_yard.pack));
    }
    final flatInst = Float32List(inst.length * _inst);
    for (final (i, o) in inst.indexed) {
      flatInst.setAll(i * _inst, o);
    }
    final bytes = w * h * 13 * 4;
    final out = _card.buffer(bytes);
    final sent = [
      _card.hold(flatInst),
      _card.hold(looks),
      _card.hold(moments),
      _card.hold(rects),
      _card.hold(glasses),
    ];
    _card.arguments([
      out, ...sent, _parts, _faces, _planes, _tex, _atlas, _glow, _hazes, //
      _yard.still.length, scenes.length, w, h, spp, more, seed,
      [stage.left, stage.top, stage.width, stage.height], most,
    ]);
    // The driver gives up on work that takes it more than two seconds, and the
    // screen has to be drawn in between.
    const tile = 96;
    for (var y = 0; y < h; y += tile) {
      for (var x = 0; x < w; x += tile * 2) {
        _card.run(x, y, math.min(tile * 2, w - x), math.min(tile, h - y));
        await Future<void>.delayed(Duration.zero);
      }
    }
    final p = memory<Float>(bytes);
    _card.fetch(out, p, bytes);
    final all = p.asTypedList(w * h * 13);
    final light = List.generate(3, (_) => Float32List(w * h));
    final seen = Float32List(w * h * 10);
    for (var i = 0; i < w * h; i++) {
      for (var k = 0; k < 3; k++) {
        light[k][i] = all[i * 13 + k];
      }
      for (var k = 0; k < 10; k++) {
        seen[i * 10 + k] = all[i * 13 + 3 + k];
      }
    }
    letGo(p);
    [out, ...sent].forEach(_card.free);
    return Exposure(light, seen, w, h);
  }
}

extension<T> on T {
  void let(void Function(T) f) => f(this);
}
