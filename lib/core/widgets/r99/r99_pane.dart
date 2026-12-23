import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:studyking/core/widgets/r99/r99_track.dart';

/// Soft specks and streaks, drawn in one go.
class _Specks {
  _Specks(int most)
    : _places = Float32List(most * 8),
      _pixels = Float32List(most * 8),
      _colors = Int32List(most * 4),
      _cells = Uint16List.fromList([
        for (var i = 0; i < most; i++)
          for (final corner in const [0, 1, 2, 1, 3, 2]) i * 4 + corner,
      ]);

  static const double _side = 32;

  final Float32List _places, _pixels;
  final Int32List _colors;
  final Uint16List _cells;
  int _count = 0;

  /// Adds one that reaches [long] to both sides along [way], which has the
  /// length one, and [broad] across it.
  void add(Offset at, Offset way, double long, double broad, Color color) {
    if (_count * 4 >= _colors.length || color.a <= 0.004) return;
    final value = color.toARGB32();
    for (var i = 0; i < 4; i++) {
      final along = i.isEven ? -1 : 1, across = i < 2 ? -1 : 1;
      final v = _count * 4 + i;
      _places[v * 2] = at.dx + way.dx * long * along - way.dy * broad * across;
      _places[v * 2 + 1] =
          at.dy + way.dy * long * along + way.dx * broad * across;
      _pixels[v * 2] = (along + 1) / 2 * _side;
      _pixels[v * 2 + 1] = (across + 1) / 2 * _side;
      _colors[v] = value;
    }
    _count++;
  }

  void paint(Canvas canvas, Shader speck) {
    if (_count == 0) return;
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      Float32List.sublistView(_places, 0, _count * 8),
      textureCoordinates: Float32List.sublistView(_pixels, 0, _count * 8),
      colors: Int32List.sublistView(_colors, 0, _count * 4),
      indices: Uint16List.sublistView(_cells, 0, _count * 6),
    );
    canvas.drawVertices(mesh, BlendMode.modulate, Paint()..shader = speck);
    mesh.dispose();
    _count = 0;
  }

  /// A speck of light that has no edge.
  static ui.Image bake() {
    final recorder = ui.PictureRecorder();
    const middle = Offset(_side / 2, _side / 2);
    Canvas(recorder).drawRect(
      const Rect.fromLTWH(0, 0, _side, _side),
      Paint()
        ..shader = ui.Gradient.radial(
          middle,
          _side / 2,
          [
            for (var i = 0; i <= 8; i++)
              const Color(0xFFFFFFFF).withValues(
                alpha: i == 8 ? 0 : math.exp(-math.pow(i / 8 * 2, 2)),
              ),
          ],
          [for (var i = 0; i <= 8; i++) i / 8],
        ),
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(_side.toInt(), _side.toInt());
    picture.dispose();
    return image;
  }
}

class _Rain {
  _Rain(math.Random random)
    : x = random.nextDouble(),
      phase = random.nextDouble(),
      // More of it far away than near.
      near = math.pow(random.nextDouble(), 1.7).toDouble();

  final double x, phase, near;
}

class _Drop {
  _Drop(math.Random random, {required this.large})
    : x = random.nextDouble(),
      y = random.nextDouble(),
      radius = large
          ? 5.5 + 17 * math.pow(random.nextDouble(), 3.4)
          : 1.6 + 3.2 * math.pow(random.nextDouble(), 1.6),
      lands = 40 + 940 * math.pow(random.nextDouble(), 0.8).toDouble(),
      waits = random.nextDouble(),
      runs = large && random.nextDouble() < 0.28
          ? 0.5 + random.nextDouble()
          : 0,
      shape = random.nextDouble() * 6.28;

  final bool large;

  /// Place on the pane, from 0 to 1, and radius in pixels.
  final double x, y, radius;

  /// When it hits the glass, and how long it hesitates when time turns.
  final double lands, waits;

  /// How far it runs down before everything stops.
  final double runs;
  final double shape;

  /// Where it stands on a pane of [size] when everything has stopped.
  Offset rest(Size size) => Offset(x * size.width, _y(size.height, 1));

  double _y(double height, double fallen) =>
      (y * 1.04 + runs * fallen * 0.2) * height;
}

/// The rain in the air and the drops on the glass between the viewer and the
/// clock.
///
/// Streaks are as long as the way a drop goes while a picture is taken, so
/// rain that stops hangs in the air as points. Every drop on the glass shows
/// what is behind it, upside down, as a lens does.
class R99Pane {
  /// No drop that shows a picture gets in front of the [free] part of the
  /// screen, on its way either.
  R99Pane({
    required this.brightness,
    required Size size,
    Rect? free,
    int seed = 99,
  }) {
    final random = math.Random(seed);
    final area = (size.width * size.height / 1.296e6).clamp(0.3, 1.5);
    _rain = [for (var i = 0; i < 340 * math.sqrt(area); i++) _Rain(random)];
    // They leave upwards, so none may stand below it.
    bool clear(_Drop drop) {
      if (free == null || drop.radius < _lensFrom) return true;
      final at = drop.rest(size), near = free.inflate(drop.radius * 1.3);
      return at.dy < near.top || at.dx < near.left || at.dx > near.right;
    }

    final large = <_Drop>[];
    // Water that touches is one drop, so none of them may.
    bool fits(_Drop drop) {
      final at = drop.rest(size);
      return clear(drop) &&
          large.every(
            (other) =>
                (other.rest(size) - at).distance >
                (other.radius + drop.radius) * 1.15 + 4,
          );
    }

    for (var i = 0; i < 46 * area; i++) {
      for (var tries = 0; tries < 12; tries++) {
        final drop = _Drop(random, large: true);
        if (!fits(drop)) continue;
        large.add(drop);
        break;
      }
    }
    _drops = [
      for (var i = 0; i < 78 * area; i++)
        if (_Drop(random, large: false) case final drop when clear(drop)) drop,
      ...large,
    ];
    _streaks = _Specks(_rain.length * 2);
    _glints = _Specks(_drops.length * 3);
    _speckImage = _Specks.bake();
    _speck = ImageShader(
      _speckImage,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.low,
    );
    _places = Float32List(_drops.length * _points * 2);
    _pixels = Float32List(_drops.length * _points * 2);
    _colors = Int32List(_drops.length * _points);
    _cells = Uint16List.fromList([
      for (var drop = 0; drop < _drops.length; drop++)
        for (final i in _lens) drop * _points + i,
    ]);
  }

  final Brightness brightness;
  late final List<_Rain> _rain;
  late final List<_Drop> _drops;
  late final _Specks _streaks, _glints;
  late final ui.Image _speckImage;
  late final ImageShader _speck;

  late final Float32List _places, _pixels;
  late final Int32List _colors;
  late final Uint16List _cells;
  ImageShader? _view;

  bool get _night => brightness == Brightness.dark;

  /// A drop smaller than this is a spark and shows no picture.
  static const double _lensFrom = 3;

  /// Sideways drift for each step down, the same as in the window of the room.
  static const double _slant = 0.18;

  /// How long a picture is exposed, in seconds.
  static const double _exposure = 0.036;

  /// The rain between the glass and the clock. [travel] is how far it has
  /// fallen, in heights of the screen, and [speed] how fast it does.
  ///
  /// [lamp] is the middle of the dial and [reach] its radius: the nearer to it,
  /// the more light a drop has to pass on. [scale] is less than 1 for rain that
  /// is farther away.
  void paintRain(
    Canvas canvas,
    Size size, {
    required double travel,
    required double speed,
    required double strength,
    required Offset lamp,
    required double reach,
    double scale = 1,
  }) {
    if (strength <= 0) return;
    final norm = math.sqrt(1 + _slant * _slant);
    final way = Offset(-_slant / norm, 1 / norm);
    final span = size.height * 1.24;
    final still = 1 - (speed.abs() / 0.5).clamp(0.0, 1.0);
    for (final drop in _rain) {
      final pace = 0.55 + 0.85 * drop.near;
      final phase = drop.phase + travel * pace;
      final y = (phase - phase.floorToDouble()) * span - size.height * 0.12;
      final x = drop.x * (size.width + size.height * _slant) - y * _slant;
      final at = Offset(x, y);
      // Near ones are out of focus: broad and faint.
      final broad = (1.7 + 5.5 * drop.near * drop.near) * scale;
      final long = broad + speed.abs() * pace * size.height * _exposure * scale;
      final d = (at - lamp).distance / (reach * 2.1);
      final lit = _night ? 0.75 + 1.1 * math.exp(-d * d) : 1.2;
      // The same light, spread over the length of the streak.
      final spread = math.pow(broad / long, 0.42);
      final alpha = strength * lit * spread * (0.8 - 0.5 * drop.near);
      _streaks.add(
        at,
        way,
        long,
        broad,
        (_night ? const Color(0xFFC3C6C2) : const Color(0xFF6B7A7E)).withValues(
          alpha: alpha.clamp(0.0, 1.0),
        ),
      );
      if (still > 0) {
        // At rest it is a small round lens with the lamp in it.
        _streaks.add(
          at.translate(-broad * 0.12, -broad * 0.16),
          way,
          broad * 0.55,
          broad * 0.55,
          const Color(0xFFFFFFFF).withValues(
            alpha: (strength * still * lit * (0.8 - 0.5 * drop.near)).clamp(
              0.0,
              1.0,
            ),
          ),
        );
      }
    }
    _streaks.paint(canvas, _speck);
  }

  // One point in the middle and three rings; the last ring is clear, which
  // makes the edge soft.
  static const int _around = 18, _points = 1 + _around * 3;
  static final List<int> _lens = [
    for (var i = 0; i < _around; i++) ...[
      0,
      1 + i,
      1 + (i + 1) % _around,
      for (var ring = 0; ring < 2; ring++) ...[
        1 + ring * _around + i,
        1 + (ring + 1) * _around + i,
        1 + ring * _around + (i + 1) % _around,
        1 + ring * _around + (i + 1) % _around,
        1 + (ring + 1) * _around + i,
        1 + (ring + 1) * _around + (i + 1) % _around,
      ],
    ],
  ];
  static final List<(double, double)> _turns = [
    for (var i = 0; i < _around; i++)
      (
        math.cos(i / _around * 2 * math.pi),
        math.sin(i / _around * 2 * math.pi),
      ),
  ];

  /// The drops at [ms]. They run down, stand still with everything else, and
  /// go back up from [turn] on.
  ///
  /// [view] is a picture of the scene, [span] radii of the dial wide, which is
  /// at [lamp] and [reach] large. [place] moves the pane with the camera, and
  /// [soft] is how far the drops are out of focus, from 0 to 1. [light] is what
  /// there is of the scene.
  void paintDrops(
    Canvas canvas,
    Size size, {
    required double ms,
    required double fallen,
    required double turn,
    required ui.Image view,
    required double span,
    required Offset lamp,
    required double reach,
    required Offset Function(Offset) place,
    double scale = 1,
    double soft = 0,
    double strength = 1,
    double light = 1,
  }) {
    if (strength <= 0) return;
    final shader = _view ??= ImageShader(
      view,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.low,
    );
    final unit = view.width / span;
    final h = size.height;
    var count = 0;
    for (final drop in _drops) {
      final age = ms - drop.lands;
      if (age <= 0) continue;
      // It spreads when it hits the glass, and draws together again.
      final hit = age < 150
          ? math.sin(math.min(1, age / 90) * math.pi / 2) *
                (1 + 0.28 * math.sin(math.min(1, age / 150) * math.pi))
          : 1.0;
      var y = drop._y(h, fallen);
      // The heavy ones let go first. None of them glides: water sticks.
      final since =
          (ms - turn) / 1000 -
          (drop.large ? 0.5 * drop.waits : 0.35 + 1.1 * drop.waits);
      var rush = 0.0;
      if (since > 0) {
        final slip = since + 0.045 * math.sin(since * 11 + drop.shape);
        final pull = drop.large ? 0.75 : 0.34;
        y -= h * pull * slip * slip * (1 + drop.runs * 0.5);
        rush = math.min(1, since * 1.2) * (drop.large ? 1 : 0.6);
      }
      final radius = drop.radius * hit * scale * (1 + 0.7 * soft);
      final at = place(Offset(drop.x * size.width, y));
      if (radius < 0.4 ||
          at.dy < -radius * 6 ||
          at.dy > h + radius * 2 ||
          at.dx < -radius * 2 ||
          at.dx > size.width + radius * 2) {
        continue;
      }
      final clear = strength * (1 - 0.35 * soft);

      // A shadow on the wet glass, the track it leaves, and the sky in it.
      _glints.add(
        at.translate(radius * 0.1, radius * 0.35),
        const Offset(0, 1),
        radius * 1.7,
        radius * 1.5,
        const Color(
          0xFF000000,
        ).withValues(alpha: clear * (_night ? 0.24 : 0.14)),
      );
      if (rush > 0.05) {
        _glints.add(
          at.translate(0, radius * (1 + 3.5 * rush)),
          const Offset(0, 1),
          radius * (1.5 + 5 * rush),
          radius * 0.8,
          (_night ? const Color(0xFFB9C4CC) : const Color(0xFFFFFFFF))
              .withValues(alpha: clear * 0.16 * rush),
        );
      }

      if (drop.radius < _lensFrom) {
        // Too small for a picture: a spark of the sky.
        _glints.add(
          at,
          const Offset(0, 1),
          radius * 0.9,
          radius * 0.8,
          (_night ? const Color(0xFFD9D2C2) : const Color(0xFFFFFFFF))
              .withValues(alpha: clear * light * 0.42),
        );
        continue;
      }

      final base = count * _points;
      final sag = 0.1 + 0.22 * rush;
      // What a lens shows is the whole scene, seen from its own place: in the
      // middle what is behind it, and the lamp on the side away from the lamp.
      final from = Offset(span / 2, span / 2) + (at - lamp) / reach * 0.85;
      void point(int i, double dx, double dy, double r, Color color) {
        final wave = 1 + 0.07 * math.sin(2 * math.atan2(dy, dx) + drop.shape);
        final v = base + i;
        _places[v * 2] = at.dx + dx * r * radius * wave;
        // Heavier below, and drawn out behind when it runs.
        _places[v * 2 + 1] =
            at.dy + dy * r * radius * (dy > 0 ? 1.1 + sag : 1.0 - sag * 0.2);
        final bend = 1.9 * r * r * (0.4 + 0.6 * r) + 0.5 * r;
        _pixels[v * 2] = ((from.dx - dx * bend) * unit).clamp(
          1,
          view.width - 1,
        );
        _pixels[v * 2 + 1] = ((from.dy - dy * bend) * unit).clamp(
          1,
          view.height - 1,
        );
        _colors[v] = color.toARGB32();
      }

      // By night a drop has no more light than the scene behind it. By day it
      // stands before a bright page, and is only clearer the more there is to
      // see in it.
      Color grey(double shade, double alpha) {
        final lit = _night ? shade * light : shade;
        final l = (lit.clamp(0.0, 1.0) * 255).round();
        return Color.fromARGB((alpha * 255).round(), l, l, l);
      }

      // The rim of a small one is too thin to be seen.
      final thin = r99Ramp(radius, 5, 2);
      final inner = 0.56 - 0.3 * soft, rim = 0.87 - 0.45 * soft;
      final body = clear * (_night ? 0.72 : 0.66 * light);
      point(0, 0, 0, 0, grey(1, body));
      for (var i = 0; i < _around; i++) {
        final (dx, dy) = _turns[i];
        // Dark above and bright below: it gathers the light of the sky.
        final edge = ui.lerpDouble(
          _night ? 0.42 + 0.3 * dy : 0.76 + 0.2 * dy,
          0.9,
          thin,
        )!;
        point(1 + i, dx, dy, inner, grey(1, body));
        point(
          1 + _around + i,
          dx,
          dy,
          rim,
          grey(edge, math.min(1, body * 1.2)),
        );
        point(1 + _around * 2 + i, dx, dy, 1.03, grey(edge * 0.6, 0));
      }
      count++;
    }
    _glints.paint(canvas, _speck);
    if (count > 0) {
      final mesh = ui.Vertices.raw(
        ui.VertexMode.triangles,
        Float32List.sublistView(_places, 0, count * _points * 2),
        textureCoordinates: Float32List.sublistView(
          _pixels,
          0,
          count * _points * 2,
        ),
        colors: Int32List.sublistView(_colors, 0, count * _points),
        indices: Uint16List.sublistView(_cells, 0, count * _lens.length),
      );
      canvas.drawVertices(mesh, BlendMode.modulate, Paint()..shader = shader);
      mesh.dispose();
      // The sky itself, small and sharp, on the shoulder of every large drop.
      for (var i = 0; i < count; i++) {
        final v = i * _points * 2;
        final at = Offset(_places[v], _places[v + 1]);
        final right = _places[v + 2 + _around * 4];
        final radius = (right - at.dx).abs();
        if (radius < 3.4) continue;
        _glints.add(
          at.translate(-radius * 0.36, -radius * 0.42),
          const Offset(0.8, -0.6),
          radius * 0.34,
          radius * 0.2,
          const Color(0xFFFFFFFF).withValues(
            alpha: strength * light * (1 - soft) * (_night ? 0.7 : 0.9),
          ),
        );
      }
      _glints.paint(canvas, _speck);
    }
  }

  void dispose() {
    _view?.dispose();
    _speck.dispose();
    _speckImage.dispose();
  }
}
