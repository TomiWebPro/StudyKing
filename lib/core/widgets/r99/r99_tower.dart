import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';

/// Colours of the city, read from the plates, and of the clock up close.
typedef _Tones = ({
  List<Color> sky,
  Color stone,
  Color stoneByLamp,
  Color ledge,
  Color glass,
  Color glassEdge,
  Color ironDark,
  Color ironLit,
});

/// The clock on the tower outside the window, seen from close by.
///
/// The plates show it forty pixels wide, so what the camera sees up close is
/// drawn here. All measures are radii of the dial, counted from its middle and
/// taken from the plates: when the camera goes back, the one becomes the other.
///
/// By night the dial is opal glass with lamps behind it and everything in
/// front of it stands against the light. By day the light comes from the sky
/// and the hands throw a shadow.
class R99Tower {
  /// [pixels] is the radius the dial is made for, in pixels of the screen.
  R99Tower({
    required this.brightness,
    required DialTime time,
    required double pixels,
  }) : _pixels = math.min(pixels, 600),
       _slot = slotFor(time) {
    _city = _drawCity();
    _face = _bake(_reach * 2, _reach * 2, _pixels, (canvas) {
      canvas.translate(_reach, _reach);
      _drawFace(canvas);
    });
    _digits = _bakeDigits();
    view = _bake(viewSpan, viewSpan, 40, (canvas) {
      canvas.translate(viewSpan / 2, viewSpan / 2);
      paintCity(canvas);
      _paintGlass(canvas, 1);
    });
  }

  final Brightness brightness;
  final double _pixels;

  /// Where the year stands on the dial.
  final Rect _slot;

  late final ui.Picture _city;
  late final ui.Image _face, _digits;

  /// The whole scene, small, for what is seen through a drop of water.
  late final ui.Image view;
  static const double viewSpan = 6;

  bool get _night => brightness == Brightness.dark;
  _Tones get _tones => _night ? _nightTones : _dayTones;

  static const _Tones _nightTones = (
    sky: [
      Color(0xFF33455B),
      Color(0xFF4A627A),
      Color(0xFF5C7A93),
      Color(0xFF668699),
      Color(0xFF7791A0),
      Color(0xFF8AA0A7),
    ],
    stone: Color(0xFF24272C),
    stoneByLamp: Color(0xFF6A4A2C),
    ledge: Color(0xFF4C5F70),
    glass: Color(0xFFDDC493),
    glassEdge: Color(0xFF7A5329),
    ironDark: Color(0xFF0D0E10),
    ironLit: Color(0xFF4B5A68),
  );

  static const _Tones _dayTones = (
    sky: [
      Color(0xFFC1C8C1),
      Color(0xFFD2D2C9),
      Color(0xFFDCD8CD),
      Color(0xFFDEDACF),
      Color(0xFFE0DACC),
      Color(0xFFE1DACA),
    ],
    stone: Color(0xFF97998E),
    stoneByLamp: Color(0xFF7E8077),
    ledge: Color(0xFFBDBDB1),
    glass: Color(0xFFECE6D8),
    glassEdge: Color(0xFFC9C2B2),
    ironDark: Color(0xFF26241F),
    ironLit: Color(0xFF77746B),
  );

  /// How much of the plate the picture of the dial covers.
  static const double _reach = 1.02;

  /// The year stands where neither hand hides it at the end, below the middle
  /// if it can. The hands come back to the place they left, so that is known.
  @visibleForTesting
  static Rect slotFor(DialTime time) {
    double free(double turns) {
      double away(double hand) {
        final d = (hand - turns) % 1;
        return math.min(d, 1 - d);
      }

      return math.min(away(time.hour), away(time.minute));
    }

    const places = [0.5, 0.0, 0.25, 0.75];
    var best = places.first;
    for (final place in places) {
      if (free(best) >= 0.13) break;
      if (free(place) > free(best)) best = place;
    }
    final upright = best == 0.5 || best == 0;
    final angle = best * 2 * math.pi;
    return Rect.fromCenter(
      center: Offset(math.sin(angle), -math.cos(angle)) * 0.44,
      width: upright ? 0.88 : 0.58,
      height: upright ? 0.33 : 0.23,
    );
  }

  static ui.Image _bake(
    double width,
    double height,
    double pixels,
    void Function(Canvas) draw,
  ) {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder)..scale(pixels));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (width * pixels).ceil(),
      (height * pixels).ceil(),
    );
    picture.dispose();
    return image;
  }

  /// Light that falls off to nothing, without an edge.
  static Paint _pool(
    Offset at,
    double radius,
    Color color,
    double alpha, {
    BlendMode mode = BlendMode.srcOver,
  }) => Paint()
    ..blendMode = mode
    ..shader = ui.Gradient.radial(
      at,
      radius,
      [
        for (var i = 0; i <= 8; i++)
          color.withValues(
            alpha: i == 8 ? 0 : alpha * math.exp(-math.pow(i / 8 * 2.1, 2)),
          ),
      ],
      [for (var i = 0; i <= 8; i++) i / 8],
    );

  static Paint _blurred(Color color, double sigma, {double? stroke}) => Paint()
    ..color = color
    ..style = stroke == null ? PaintingStyle.fill : PaintingStyle.stroke
    ..strokeWidth = stroke ?? 0
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);

  // -------------------------------------------------------------------------
  // The city

  late final Paint _sky = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(0, -11),
      const Offset(0, 5.7),
      _tones.sky,
      const [0, 0.27, 0.5, 0.7, 0.8, 1],
    );

  /// Sky and tower. The canvas is in radii, with the clock in its origin.
  ///
  /// [dusk] takes light from them, as an eye does that looks into the lamps.
  void paintCity(Canvas canvas, {double dusk = 0}) {
    const all = Rect.fromLTRB(-90, -90, 90, 90);
    canvas
      ..drawRect(all, _sky)
      ..drawPicture(_city);
    if (dusk <= 0 || !_night) return;
    canvas.drawRect(
      all,
      Paint()..color = const Color(0xFF070B12).withValues(alpha: 0.5 * dusk),
    );
  }

  ui.Picture _drawCity() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final t = _tones;
    final body = const Rect.fromLTRB(-1.4, -1.98, 1.4, 40);
    // Clouds, or the sky would be a sheet of paper.
    final weather = math.Random(7);
    for (var i = 0; i < 14; i++) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(
            weather.nextDouble() * 9 - 4.5,
            weather.nextDouble() * 9 - 6.5,
          ),
          width: 1.6 + weather.nextDouble() * 2.6,
          height: 0.16 + weather.nextDouble() * 0.4,
        ),
        _blurred(
          (i.isEven ? t.sky.first : t.sky.last).withValues(alpha: 0.3),
          0.22,
        ),
      );
    }
    final walls = Path()
      ..addRect(body)
      ..addRect(const Rect.fromLTRB(-1.65, -2.33, 1.65, -1.97))
      ..addRect(const Rect.fromLTRB(-1.1, -2.45, 1.1, -2.32))
      ..addRect(const Rect.fromLTRB(-1.1, -3.64, 1.1, -3.14))
      ..addPolygon(const [
        Offset(-1.09, -3.6),
        Offset(0, -6.55),
        Offset(1.09, -3.6),
      ], true)
      ..addRect(const Rect.fromLTRB(-0.04, -7.45, 0.04, -6.3));
    for (final (from, to) in const [
      (-1.1, -0.73),
      (-0.65, -0.5),
      (-0.15, 0.15),
      (0.5, 0.65),
      (0.74, 1.1),
    ]) {
      walls.addRect(Rect.fromLTRB(from, -3.2, to, -2.4));
    }
    canvas
      ..drawPath(walls, Paint()..color = t.stone)
      ..save()
      ..clipRect(body);

    // Courses of stone: no two blocks took the weather alike.
    final random = math.Random(1999);
    const course = 0.31, block = 0.62;
    final joint = Color.fromRGBO(0, 0, 0, _night ? 0.24 : 0.12);
    for (var row = 0; row < 24; row++) {
      final y = body.top + row * course;
      for (var x = -2.2 + (row.isOdd ? block / 2 : 0); x < 1.6; x += block) {
        final tone = random.nextDouble() - 0.5;
        canvas.drawRect(
          Rect.fromLTWH(x, y, block, course),
          Paint()
            ..color =
                (tone > 0 ? const Color(0xFFFFFFFF) : const Color(0xFF000000))
                    .withValues(alpha: tone.abs() * (_night ? 0.05 : 0.09)),
        );
        canvas
          ..drawRect(Rect.fromLTWH(x, y, 0.009, course), Paint()..color = joint)
          ..drawRect(
            Rect.fromLTWH(x, y + 0.009, block, 0.007),
            Paint()..color = t.ledge.withValues(alpha: 0.12),
          );
      }
      canvas.drawRect(Rect.fromLTWH(-2, y, 4, 0.01), Paint()..color = joint);
    }
    // The sky reaches a little way round the corners.
    for (final side in const [-1.0, 1.0]) {
      canvas.drawRect(
        body,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(1.4 * side, 0),
            Offset(1.12 * side, 0),
            [
              t.sky[2].withValues(alpha: _night ? 0.2 : 0.24),
              t.sky[2].withValues(alpha: 0),
            ],
          ),
      );
    }
    if (_night) {
      canvas.drawRect(
        body,
        _pool(Offset.zero, 2.5, t.stoneByLamp, 0.6, mode: BlendMode.plus),
      );
    }
    canvas.restore();

    // A round moulding: the upper half of it looks at the sky, the lower half
    // at the street. Inside it the wall is cut back to the glass.
    canvas
      ..drawCircle(
        const Offset(0, 0.03),
        1.13,
        _blurred(
          const Color(0xFF000000).withValues(alpha: _night ? 0.5 : 0.22),
          0.05,
        ),
      )
      ..drawCircle(
        Offset.zero,
        1.105,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.09
          ..shader = ui.Gradient.linear(
            const Offset(0, -1.15),
            const Offset(0, 1.15),
            [
              Color.lerp(t.ledge, t.stone, _night ? 0.3 : 0)!,
              Color.lerp(t.ledge, t.stone, 0.8)!,
              Color.lerp(
                t.stone,
                const Color(0xFF000000),
                _night ? 0.5 : 0.25,
              )!,
            ],
            const [0, 0.45, 1],
          ),
      )
      ..drawCircle(
        Offset.zero,
        1.035,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.075
          ..shader = _night
              // The lamps graze it: bright at the glass, gone at its edge.
              ? ui.Gradient.radial(
                  const Offset(0, 0.006),
                  1.08,
                  const [
                    Color(0xFF8E6536),
                    Color(0xFF523B24),
                    Color(0xFF231C17),
                  ],
                  const [0.93, 0.955, 1],
                )
              : ui.Gradient.linear(
                  const Offset(0, -1),
                  const Offset(0, 1),
                  const [
                    Color(0xFF6A6B63),
                    Color(0xFF85867C),
                    Color(0xFFB9B9AD),
                  ],
                  const [0, 0.55, 1],
                ),
      );
    return recorder.endRecording();
  }

  // -------------------------------------------------------------------------
  // The dial

  void _drawFace(Canvas canvas) {
    final t = _tones;
    const all = Rect.fromLTRB(-1.02, -1.02, 1.02, 1.02);
    canvas
      ..save()
      ..clipPath(
        Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 1)),
      );
    if (_night) {
      canvas.drawRect(
        all,
        Paint()
          ..shader = ui.Gradient.radial(
            const Offset(0, 0.08),
            1.12,
            [
              t.glass,
              Color.lerp(t.glass, t.glassEdge, 0.14)!,
              Color.lerp(t.glass, t.glassEdge, 0.46)!,
              t.glassEdge,
            ],
            const [0, 0.42, 0.76, 1],
          ),
      );
      // Four lamps behind it, one of them older than the others.
      for (final (at, power) in const [
        (Offset(-0.42, -0.4), 0.7),
        (Offset(0.42, -0.36), 0.52),
        (Offset(-0.36, 0.3), 0.5),
        (Offset(0.4, 0.34), 0.3),
      ]) {
        canvas.drawRect(all, _pool(at, 0.66, const Color(0xFFFFF0CB), power));
      }
      // The iron that carries the panes, behind the glass and out of focus.
      final frame = _blurred(const Color(0x2E5A3C1C), 0.014, stroke: 0.026);
      canvas.drawCircle(Offset.zero, 0.6, frame);
      for (var i = 0; i < 12; i++) {
        final angle = (i + 0.5) * math.pi / 6;
        final way = Offset(math.sin(angle), math.cos(angle));
        canvas.drawLine(way * 0.6, way, frame);
      }
    } else {
      canvas.drawRect(
        all,
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(-0.5, -0.9),
            const Offset(0.5, 0.95),
            [t.glass, Color.lerp(t.glass, t.glassEdge, 0.4)!, t.glassEdge],
            const [0, 0.55, 1],
          ),
      );
    }
    // Weather has run down from the marks for a hundred years.
    final random = math.Random(12);
    for (var i = 0; i < 26; i++) {
      final x = random.nextDouble() * 1.8 - 0.9;
      final y = random.nextDouble() * 1.5 - 0.9;
      final long = 0.12 + random.nextDouble() * 0.4;
      canvas.drawOval(
        Rect.fromLTWH(x, y, 0.02 + random.nextDouble() * 0.05, long),
        _blurred(
          const Color(
            0xFF4A3520,
          ).withValues(alpha: 0.03 + random.nextDouble() * 0.05),
          0.02,
        ),
      );
    }
    // The wall stands before the glass, more so at the top.
    canvas
      ..drawCircle(
        const Offset(0, 0.03),
        1.05,
        _blurred(
          (_night ? const Color(0xFF241505) : const Color(0xFF3E3C36))
              .withValues(alpha: _night ? 0.62 : 0.5),
          0.045,
          stroke: 0.12,
        ),
      )
      ..drawRect(
        all,
        Paint()..shader = R99GroundPainter.grainShader(dark: false),
      )
      ..restore();
    _drawMarks(canvas);
    _drawSlot(canvas);
  }

  void _drawMarks(Canvas canvas) {
    final t = _tones;
    final marks = Path();
    for (var i = 0; i < 60; i++) {
      final angle = i * math.pi / 30, hour = i % 5 == 0;
      final out = Offset(math.sin(angle), -math.cos(angle));
      final side = Offset(-out.dy, out.dx);
      final half = !hour
          ? 0.005
          : i % 15 == 0
          ? 0.034
          : 0.022;
      final from = hour ? 0.79 : 0.9, to = 0.935;
      marks.addPolygon([
        out * from - side * half * 0.8,
        out * to - side * half,
        out * to + side * half,
        out * from + side * half * 0.8,
      ], true);
    }
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = t.ironDark.withValues(alpha: _night ? 0.86 : 0.8);
    if (!_night) {
      canvas.drawPath(
        marks.shift(const Offset(0.007, 0.016)),
        _blurred(const Color(0x59000000), 0.01),
      );
    }
    canvas
      ..drawCircle(Offset.zero, 0.955, ring..strokeWidth = 0.009)
      ..drawCircle(Offset.zero, 0.985, ring..strokeWidth = 0.03)
      ..drawPath(
        marks,
        Paint()..color = t.ironDark.withValues(alpha: _night ? 0.97 : 0.88),
      );
    if (!_night) return;
    // So much light comes past the iron that its edges are not quite black.
    canvas.drawPath(
      marks,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.007
        ..color = const Color(0x4DB98444),
    );
  }

  /// The frame round the year, let into the dial.
  void _drawSlot(Canvas canvas) {
    final t = _tones;
    final outer = RRect.fromRectAndRadius(
      _slot.inflate(0.028),
      const Radius.circular(0.035),
    );
    canvas
      ..drawRRect(
        outer.shift(const Offset(0.004, 0.018)),
        _blurred(
          const Color(0xFF000000).withValues(alpha: _night ? 0.4 : 0.34),
          0.02,
        ),
      )
      ..drawRRect(
        outer,
        Paint()
          ..shader = ui.Gradient.linear(
            outer.outerRect.topCenter,
            outer.outerRect.bottomCenter,
            [t.ironLit, Color.lerp(t.ironLit, t.ironDark, 0.7)!, t.ironDark],
            const [0, 0.12, 1],
          ),
      )
      ..drawRRect(
        RRect.fromRectAndRadius(_slot, const Radius.circular(0.012)),
        Paint()..color = const Color(0xFF08080A),
      );
  }

  // -------------------------------------------------------------------------
  // The year: four drums behind the slot

  /// Half the angle of a drum that can be seen, and the angle of one figure.
  static const double _seen = 0.64, _figure = 0.93;

  double get _drum => _slot.height / 2 / math.sin(_seen);

  /// Height of a figure on the drum.
  double get _cell => _drum * _figure;

  /// 9, then 0 to 9, then 0 and 1, so that a drum can turn over anywhere. The
  /// second column shows them while they fly past.
  static const int _cells = 13;

  ui.Image _bakeDigits() {
    final width = _slot.width / 4;
    return _bake(width * 2, _cell * _cells, _pixels, (canvas) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, width * 2, _cell * _cells),
        Paint()..color = const Color(0xFF34332F),
      );
      void column(double left, double shift, double alpha) {
        for (var i = 0; i < _cells; i++) {
          final figure = TextPainter(
            text: TextSpan(
              text: '${(i + 9) % 10}',
              style: R99Type.style(
                // Laid out large, or it would be rounded to whole units.
                size: _cell * 100,
                color: const Color(0xFFF6EDDA).withValues(alpha: alpha),
                weight: FontWeight.w600,
                height: 1.1,
                features: R99Type.tabular,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          canvas
            ..save()
            ..translate(left, (i + shift) * _cell)
            ..scale(0.01);
          figure.paint(
            canvas,
            Offset(
              (width * 100 - figure.width) / 2,
              // Figures have no descenders: lower them to the middle.
              (_cell * 100 - figure.height) / 2 + figure.height * 0.085,
            ),
          );
          canvas.restore();
          figure.dispose();
        }
      }

      column(0, 0, 1);
      canvas
        ..save()
        ..clipRect(Rect.fromLTWH(width, 0, width, _cell * _cells));
      for (var i = -11; i <= 11; i++) {
        column(width, i * 0.057, 0.085);
      }
      canvas.restore();
    });
  }

  static const int _rows = 9;
  static final Uint16List _drumCells = Uint16List.fromList([
    for (var drum = 0; drum < 4; drum++)
      for (var row = 0; row < _rows - 1; row++)
        ...() {
          final a = (drum * _rows + row) * 2;
          return [a, a + 1, a + 2, a + 1, a + 3, a + 2];
        }(),
  ]);

  late final ImageShader _digitShader = ImageShader(
    _digits,
    TileMode.clamp,
    TileMode.clamp,
    Matrix4.identity().storage,
    filterQuality: FilterQuality.medium,
  );

  /// How far each drum has turned when [year] is on its way to a whole one.
  /// A drum moves only while the one to its right goes from nine to zero.
  static double drumAt(double year, int place) {
    final power = math.pow(10, place).toDouble();
    final whole = (year / power).floorToDouble();
    final part = year / power - whole;
    final turn = place == 0
        ? part
        : math.max(0.0, (part - (1 - 1 / power)) * power);
    return whole % 10 + turn;
  }

  void _paintYear(Canvas canvas, double year, double speed, double opacity) {
    final width = _slot.width / 4, drum = _drum;
    // In the time of one picture each drum has its own way to go: the last one
    // is a blur long before the first one stirs.
    double smear(int place) {
      final way = (drumAt(year, place) - drumAt(year - speed / 60, place)) % 10;
      return r99Clamp((math.min(way, 10 - way) - 0.1) / 0.3);
    }

    void drums(double left, double Function(int place) alphaOf) {
      final places = Float32List(4 * _rows * 4),
          pixels = Float32List(4 * _rows * 4);
      final colors = Int32List(4 * _rows * 2);
      var v = 0;
      for (var i = 0; i < 4; i++) {
        final turned = drumAt(year, 3 - i), alpha = alphaOf(3 - i);
        final x = _slot.left + i * width;
        for (var row = 0; row < _rows; row++) {
          final angle = _seen * (row / (_rows - 1) * 2 - 1);
          // The light comes from above, so the drum is brightest over its
          // middle.
          final light =
              0.13 + 0.87 * math.max(0, math.cos((angle + 0.16) * 1.85));
          final shade = (light * 255).round();
          final color = Color.fromARGB(
            (alpha * 255).round(),
            shade,
            shade,
            shade,
          ).toARGB32();
          final y = _slot.center.dy + drum * math.sin(angle);
          final figure = (turned + angle / _figure + 1.5) * _cell * _pixels;
          for (var side = 0; side < 2; side++) {
            places[v * 2] = side == 0 ? x + 0.004 : x + width - 0.004;
            places[v * 2 + 1] = y;
            pixels[v * 2] = (left + side * width) * _pixels;
            pixels[v * 2 + 1] = figure;
            colors[v] = color;
            v++;
          }
        }
      }
      final mesh = ui.Vertices.raw(
        ui.VertexMode.triangles,
        places,
        textureCoordinates: pixels,
        colors: colors,
        indices: _drumCells,
      );
      canvas.drawVertices(
        mesh,
        BlendMode.modulate,
        Paint()..shader = _digitShader,
      );
      mesh.dispose();
    }

    drums(0, (place) => opacity);
    if (speed != 0) drums(width, (place) => opacity * smear(place));
    // The upper edge of the slot keeps the light off the drums.
    canvas.drawRect(
      _slot,
      Paint()
        ..shader = ui.Gradient.linear(
          _slot.topCenter,
          _slot.topCenter + Offset(0, _slot.height * 0.3),
          [Color.fromRGBO(0, 0, 0, 0.7 * opacity), const Color(0x00000000)],
        ),
    );
  }

  // -------------------------------------------------------------------------
  // What moves

  void _paintGlass(Canvas canvas, double opacity) => canvas.drawImageRect(
    _face,
    Offset.zero & Size(_face.width.toDouble(), _face.height.toDouble()),
    const Rect.fromLTRB(-_reach, -_reach, _reach, _reach),
    Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Color.fromRGBO(255, 255, 255, opacity),
  );

  /// The dial with its hands and the year. The canvas is in radii.
  ///
  /// [hours] is what the clock shows, [speed] how many hours go by in a
  /// second. [far] goes to 1 where the hands have to be as broad as those of
  /// the small clock on the plate.
  void paintFace(
    Canvas canvas, {
    required double hours,
    required double speed,
    required double year,
    required double yearSpeed,
    double opacity = 1,
    double far = 0,
  }) {
    if (opacity <= 0) return;
    _paintGlass(canvas, opacity);
    _paintYear(canvas, year, yearSpeed, opacity);
    final time = DialTime.hours(hours);
    // A shutter that is open for two thirds of a picture.
    final exposed = speed / 60 * 0.66;
    _paintHand(
      canvas,
      time.hour,
      exposed / 12,
      length: 0.55,
      width: 0.1 + 0.1 * far,
      opacity: opacity,
    );
    _paintHand(
      canvas,
      time.minute,
      exposed,
      length: 0.86,
      width: 0.07 + 0.06 * far,
      opacity: opacity,
    );
    canvas
      ..drawCircle(
        Offset.zero,
        0.062,
        Paint()..color = _tones.ironDark.withValues(alpha: opacity),
      )
      ..drawCircle(
        Offset.zero,
        0.046,
        Paint()
          ..shader = ui.Gradient.radial(const Offset(-0.012, -0.022), 0.06, [
            Color.lerp(
              _tones.ironLit,
              const Color(0xFFFFFFFF),
              0.25,
            )!.withValues(alpha: opacity),
            _tones.ironDark.withValues(alpha: opacity),
          ]),
      );
  }

  /// Light that spills over whatever stands in front of the glass, as it does
  /// in an eye or a lens. By day there is none.
  void paintSpill(Canvas canvas, double strength) {
    if (!_night || strength <= 0) return;
    canvas.drawRect(
      const Rect.fromLTRB(-3, -3, 3, 3),
      _pool(
        Offset.zero,
        3,
        const Color(0xFFB07A3C),
        0.2 * strength,
        mode: BlendMode.plus,
      ),
    );
  }

  /// A hand of folded iron: a ridge runs down its middle, and the two sides
  /// take the light of the sky by turns as it goes round.
  void _paintHand(
    Canvas canvas,
    double turns,
    double sweep, {
    required double length,
    required double width,
    required double opacity,
  }) {
    // Faster than this it is seen as what it leaves behind.
    final blur = r99Clamp((sweep.abs() * 360 - 3) / 14);
    if (blur > 0) {
      _paintSweep(canvas, turns, sweep, length, width, opacity * blur);
    }
    final solid = opacity * (1 - blur * 0.85);
    final half = width / 2, angle = turns * 2 * math.pi;
    Path side(double s) => Path()
      ..moveTo(0, -length)
      ..lineTo(s * half, -length * 0.2)
      ..lineTo(s * half * 0.62, length * 0.16)
      ..lineTo(s * half * 0.9, length * 0.26)
      ..lineTo(0, length * 0.3)
      ..close();
    final whole = Path()
      ..addPath(side(-1), Offset.zero)
      ..addPath(side(1), Offset.zero);
    if (!_night) {
      canvas
        ..save()
        ..translate(0.018, 0.042)
        ..rotate(angle)
        ..drawPath(
          whole,
          _blurred(Color.fromRGBO(30, 26, 20, 0.3 * solid), 0.02),
        )
        ..restore();
    }
    canvas
      ..save()
      ..rotate(angle);
    if (_night) {
      canvas.drawPath(
        whole,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.012
          ..color = const Color(0xFFB98444).withValues(alpha: 0.5 * solid),
      );
    }
    for (final s in const [-1.0, 1.0]) {
      // The sky stands above and a little to the left.
      final light = s * (-0.35 * math.cos(angle) - 0.94 * math.sin(angle));
      canvas.drawPath(
        side(s),
        Paint()
          ..color = Color.lerp(
            _tones.ironDark,
            _tones.ironLit,
            0.12 + 0.88 * math.pow(math.max(0, light), 1.4),
          )!.withValues(alpha: solid),
      );
    }
    canvas.restore();
  }

  /// What a hand covers while the shutter is open: dense at the hub, where it
  /// is broad and slow, and thin at the tip.
  void _paintSweep(
    Canvas canvas,
    double turns,
    double sweep,
    double length,
    double width,
    double opacity,
  ) {
    const rings = 7;
    final steps = (sweep.abs() * 40).ceil().clamp(4, 24);
    final places = Float32List((steps + 1) * rings * 2);
    final colors = Int32List((steps + 1) * rings);
    final cells = Uint16List(steps * (rings - 1) * 6);
    final arc = sweep.abs() * 2 * math.pi;
    var v = 0, c = 0;
    for (var step = 0; step <= steps; step++) {
      final angle = (turns - sweep * step / steps) * 2 * math.pi;
      final out = Offset(math.sin(angle), -math.cos(angle));
      final edge = step == 0 || step == steps ? 0.35 : 1.0;
      for (var ring = 0; ring < rings; ring++) {
        final r = length * (0.06 + 0.94 * ring / (rings - 1));
        final broad = width * math.min(1, 1.25 * (1 - r / length) + 0.1);
        final cover = math.min(1.0, broad / (arc * r));
        places[v * 2] = out.dx * r;
        places[v * 2 + 1] = out.dy * r;
        colors[v] = _tones.ironDark
            .withValues(alpha: opacity * edge * math.min(0.9, cover))
            .toARGB32();
        if (step < steps && ring < rings - 1) {
          for (final i in [
            v,
            v + 1,
            v + rings,
            v + 1,
            v + rings + 1,
            v + rings,
          ]) {
            cells[c++] = i;
          }
        }
        v++;
      }
    }
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      places,
      colors: colors,
      indices: cells,
    );
    canvas.drawVertices(
      mesh,
      BlendMode.modulate,
      Paint()..color = const Color(0xFFFFFFFF),
    );
    mesh.dispose();
  }

  void dispose() {
    _digitShader.dispose();
    _city.dispose();
    _face.dispose();
    _digits.dispose();
    view.dispose();
  }
}

/// Between nothing and all of it.
double r99Clamp(double value) => value.clamp(0.0, 1.0);
