import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';
import 'package:studyking/core/widgets/r99/r99_light.dart';

/// Colours of the clock up close.
typedef _Tones = ({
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
/// The window shows it thirty pixels wide, so what the camera sees up close is
/// drawn here. All measures are radii of the dial, counted from its middle and
/// taken from the plates, and so is the light that lies on it: when the camera
/// goes back, the one becomes the other.
///
/// By night the dial is opal glass with lamps behind it and everything in
/// front of it stands against the light. By day the light comes from the sky
/// and the hands throw a shadow.
class R99Tower {
  /// [pixels] is the radius the dial is made for, in pixels of the screen.
  R99Tower({
    required this.brightness,
    required R99Hour hour,
    required DialTime time,
    required double pixels,
  }) : _hour = hour,
       _pixels = math.min(pixels, 600),
       _slot = slotFor(time) {
    _city = _drawCity();
    _near = _bake(_detail.width, _detail.height, _pixels * 0.8, (canvas) {
      canvas.translate(-_detail.left, -_detail.top);
      _drawDetail(canvas);
    });
    ui.Image face(void Function(Canvas) more) =>
        _bake(_reach * 2, _reach * 2, _pixels, (canvas) {
          canvas.translate(_reach, _reach);
          more(canvas);
        });
    _plain = face(_drawFace);
    _face = face((canvas) {
      _paintGlass(canvas, _plain, 1);
      _drawSlot(canvas);
    });
    _digits = _bakeDigits();
    // As coarse as a drop is small, or its picture would have steps.
    view = _bake(viewSpan, viewSpan, 12, (canvas) {
      canvas.translate(viewSpan / 2, viewSpan / 2);
      paintSky(canvas);
      paintWalls(canvas);
      paintNear(canvas, 1, detail: 0);
      // Seen through a drop nothing is sharp, and a dial with its marks would
      // be a second clock.
      canvas.drawCircle(
        Offset.zero,
        1,
        _blurred(Color.lerp(_tones.glass, _tones.glassEdge, 0.12)!, 0.1),
      );
    });
  }

  final Brightness brightness;

  /// The light over the town while the camera is outside.
  final R99Hour _hour;
  final double _pixels;

  /// Where the year stands on the dial.
  final Rect _slot;

  late final ui.Picture _city;

  /// The dial with the slot for the year, and without.
  late final ui.Image _face, _plain, _digits;

  /// What is seen of the stone from close by, on [_detail].
  late final ui.Image _near;
  static const Rect _detail = Rect.fromLTRB(-1.89, -1.9, 1.7, 3.6);

  /// The whole scene, small, for what is seen through a drop of water.
  late final ui.Image view;
  static const double viewSpan = 6;

  bool get _night => brightness == Brightness.dark;
  _Tones get _tones => _night ? _nightTones : _dayTones;

  static const _Tones _nightTones = (
    stone: Color(0xFF24272C),
    stoneByLamp: Color(0xFF6A4A2C),
    ledge: Color(0xFF4C5F70),
    glass: Color(0xFFDDC493),
    glassEdge: Color(0xFF7A5329),
    ironDark: Color(0xFF0D0E10),
    ironLit: Color(0xFF4B5A68),
  );

  static const _Tones _dayTones = (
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

  /// How high in the window a point of the tower is seen, from the sill (0) to
  /// the top (1).
  static double _up(double y) => 0.458 - 0.0462 * y;

  late final Paint _sky = () {
    const from = -11.0, to = 5.7, steps = 10;
    return Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, from),
        const Offset(0, to),
        [
          for (var i = 0; i <= steps; i++)
            _hour.skyAt(_up(from + (to - from) * i / steps)),
        ],
        [for (var i = 0; i <= steps; i++) i / steps],
      );
  }();

  static const Rect _all = Rect.fromLTRB(-90, -90, 90, 90);

  /// The sky as the window shows it. The canvas is in radii, with the clock in
  /// its origin.
  void paintSky(Canvas canvas) => canvas.drawRect(_all, _sky);

  /// The tower as the window shows it. It [ends] over the roofs of the street
  /// if there is another below, which has them.
  void paintWalls(Canvas canvas, {double opacity = 1, bool ends = false}) {
    if (opacity <= 0) return;
    if (!ends && opacity >= 1) {
      canvas.drawPicture(_city);
      return;
    }
    const all = Rect.fromLTRB(-2.2, -7.6, 1.9, 3.5);
    canvas
      ..saveLayer(all, Paint()..color = Color.fromRGBO(0, 0, 0, opacity))
      ..drawPicture(_city)
      ..drawRect(
        const Rect.fromLTRB(-90, 2.7, 90, 90),
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            const Offset(0, 2.7),
            const Offset(0, 3.4),
            const [Color(0xFF000000), Color(0x00000000)],
          ),
      )
      ..restore();
  }

  /// Gives the city the look it has from [near]by: at night the eye looks into
  /// the lamps, and all that is not lit falls back; by day there is no mist
  /// between.
  /// How the stone is cut and worn is seen for as long as [detail] says.
  void paintNear(Canvas canvas, double near, {double detail = 1}) {
    if (near <= 0) return;
    final shade = _night ? const Color(0xFF070A10) : const Color(0xFF3A372F);
    canvas
      ..drawRect(
        _all,
        Paint()..color = shade.withValues(alpha: (_night ? 0.46 : 0.03) * near),
      )
      ..drawPath(
        _walls,
        Paint()
          // Farther down stand the roofs of the street.
          ..shader =
              ui.Gradient.linear(const Offset(0, 2.8), const Offset(0, 4), [
                shade.withValues(alpha: (_night ? 0.5 : 0.24) * near),
                shade.withValues(alpha: 0),
              ]),
      )
      ..drawImageRect(
        _near,
        Offset.zero & Size(_near.width.toDouble(), _near.height.toDouble()),
        _detail,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, detail),
      );
  }

  /// The front of the tower, and the side that is seen of it: it does not look
  /// straight at the window.
  static const Rect _front = Rect.fromLTRB(-1.57, -1.9, 1.57, 40),
      _side = Rect.fromLTRB(-1.89, -1.9, -1.57, 40);

  /// Everything up there as one shape, as the renderer has it.
  static const List<Rect> _belfry = [
    Rect.fromLTRB(-1.43, -3.27, 1.27, -2.3),
    Rect.fromLTRB(-1.68, -3.42, 1.4, -3.2),
  ];
  static const List<Rect> _cornice = [
    Rect.fromLTRB(-1.78, -2.39, 1.76, -1.93),
    Rect.fromLTRB(-2.03, -2.18, 1.62, -1.69),
  ];

  /// The frame around the clock.
  static const Rect _frame = Rect.fromLTRB(-1.25, -1.25, 1.25, 1.25);
  static const Rect _trim = Rect.fromLTRB(-1.93, 1.9, 1.61, 2.05);
  static const List<Offset> _roof = [
    Offset(-1.42, -3.4),
    Offset(-0.18, -6.66),
    Offset(1.32, -3.4),
  ];

  static final Path _walls = Path()
    ..addPolygon(_roof, true)
    ..addRect(const Rect.fromLTRB(-0.215, -7.38, -0.145, -6.5))
    ..addRect(const Rect.fromLTRB(-0.38, -7.25, 0.02, -7.19))
    ..addOval(Rect.fromCircle(center: const Offset(-0.18, -6.72), radius: 0.11))
    ..addRect(Rect.fromLTRB(_side.left, _front.top, _front.right, 40))
    ..addRect(_trim)
    ..addRect(_belfry.first)
    ..addRect(_belfry.last)
    ..addRect(_cornice.first)
    ..addRect(_cornice.last);

  ui.Picture _drawCity() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final hour = _hour;
    // What the sky and what the lamps give each part: measured on the plates,
    // where the light has been traced.
    final roof = hour.wall(0.12, 0.02), bell = hour.wall(0.08, 0.14);
    final ledge = hour.wall(0.09, 0.27), side = hour.wall(0.12, 0.16);
    final stone = hour.wall(0.06, 0.36), trim = hour.wall(0, 0.76);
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
        _blurred(hour.skyAt(i.isEven ? 0.95 : 0.2).withValues(alpha: 0.2), 0.3),
      );
    }
    canvas
      ..drawPath(_walls, Paint()..color = roof)
      ..drawPath(
        // The slates on the side that is turned away.
        Path()..addPolygon([
          _roof.first,
          _roof[1],
          Offset(_roof.first.dx + 0.3, _roof.first.dy),
        ], true),
        Paint()..color = const Color(0x12000000),
      )
      ..drawRect(_belfry.last, Paint()..color = bell)
      ..drawRect(_belfry.first, Paint()..color = bell);
    for (final (from, to) in const [
      (-0.98, -0.54),
      (-0.27, 0.20),
      (0.44, 0.76),
    ]) {
      canvas.drawRect(
        Rect.fromLTRB(from, -3.18, to, -2.36),
        Paint()..color = hour.wall(0, 0.08),
      );
    }
    canvas
      ..drawRect(_cornice.first, Paint()..color = ledge)
      ..drawRect(
        Rect.fromLTRB(
          _cornice.first.left,
          _cornice.first.top,
          _cornice.first.right,
          _cornice.first.top + 0.03,
        ),
        Paint()..color = const Color(0x10FFFFFF),
      )
      ..drawRect(
        _side,
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(0, -1.9),
            const Offset(0, 5),
            [side, side, hour.wall(0.1, 0.3), side],
            const [0, 0.45, 0.66, 1],
          ),
      )
      // Lamps stand at its foot and shine up the wall.
      ..drawRect(
        _front,
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(0, -1.9),
            const Offset(0, 4.5),
            [
              hour.wall(0.06, 0.3),
              stone,
              hour.wall(0.03, 0.56),
              hour.wall(0, 0.78),
              hour.wall(0.04, 0.5),
              stone,
            ],
            const [0, 0.3, 0.5, 0.71, 0.86, 1],
          ),
      )
      ..save()
      ..clipRect(_front);

    // From here the courses of the stone are no more than a hint. The frame
    // around the clock is of other stones.
    canvas.clipRect(_frame, clipOp: ui.ClipOp.difference);
    final joint = Color.fromRGBO(0, 0, 0, _night ? 0.12 : 0.06);
    for (final (block, tone) in _blocks) {
      canvas
        ..drawRect(
          block,
          Paint()
            ..color =
                (tone > 0 ? const Color(0xFFFFFFFF) : const Color(0xFF000000))
                    .withValues(alpha: tone.abs() * 0.06),
        )
        ..drawRect(
          Rect.fromLTWH(block.left, block.top, block.width, 0.01),
          Paint()..color = joint,
        );
    }
    canvas
      ..restore()
      ..drawRect(_cornice.last, Paint()..color = ledge)
      // Its end is turned away, and its foot has no sky over it.
      ..drawRect(
        Rect.fromLTRB(
          _cornice.last.left,
          _cornice.last.top,
          _front.left,
          _cornice.last.bottom,
        ),
        Paint()..color = const Color(0x18000000),
      )
      ..drawRect(
        Rect.fromLTRB(
          _cornice.last.left,
          _cornice.last.bottom - 0.09,
          _cornice.last.right,
          _cornice.last.bottom,
        ),
        Paint()..color = const Color(0x26000000),
      )
      // It throws a shadow on the wall.
      ..drawRect(
        const Rect.fromLTRB(-1.89, -1.69, 1.57, -1.41),
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(0, -1.69),
            const Offset(0, -1.41),
            const [Color(0x30000000), Color(0x00000000)],
          ),
      )
      ..drawRect(_trim, Paint()..color = trim)
      ..drawRect(
        const Rect.fromLTRB(-1.89, 2.05, 1.57, 2.12),
        Paint()..color = const Color(0x1A000000),
      );

    // A square frame of stone, and in it the panel with the clock.
    const square = _frame;
    final panel = Rect.fromCircle(center: Offset.zero, radius: 1.15);
    canvas
      ..drawRect(square, Paint()..color = hour.wall(0.05, 0.43))
      ..drawRect(panel, Paint()..color = hour.wall(0.06, 0.38))
      ..drawRect(
        Rect.fromLTRB(panel.left, panel.top, panel.right, panel.top + 0.05),
        Paint()..color = const Color(0x24000000),
      )
      ..drawRect(
        Rect.fromLTRB(panel.left, panel.top, panel.left + 0.03, panel.bottom),
        Paint()..color = const Color(0x18000000),
      );
    // A narrow window on the stairs.
    canvas.drawRect(
      const Rect.fromLTRB(-0.17, 2.82, 0.12, 3.68),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.05
        ..color = const Color(0x2E000000),
    );
    return recorder.endRecording();
  }

  /// The blocks of the wall, and how pale or dark each one is, from -0.5 to
  /// 0.5: no two of them took the weather alike.
  static final List<(Rect, double)> _blocks = () {
    final random = math.Random(1999);
    const course = 0.31;
    return [
      for (var row = 0; row < 22; row++)
        for (
          var x = -1.57 - (row.isOdd ? 0.31 : 0), long = 0.0;
          x < _front.right;
          x += long
        )
          (
            Rect.fromLTWH(
              x,
              _front.top + row * course,
              long = 0.62 * (0.75 + 0.5 * random.nextDouble()),
              course,
            ),
            random.nextDouble() - 0.5,
          ),
    ];
  }();

  /// What only somebody sees who is near: how the stone is cut and worn, the
  /// light that comes through the glass and lies on it, and a round moulding
  /// inside which the wall is cut back.
  void _drawDetail(Canvas canvas) {
    final t = _tones, random = math.Random(41);
    // By day there is light in every joint.
    Color ink(double alpha) =>
        Color.fromRGBO(0, 0, 0, alpha * (_night ? 1 : 0.55));
    Color chalk(double alpha) =>
        (_night ? const Color(0xFFC9D3DA) : const Color(0xFFFFFFFF)).withValues(
          alpha: alpha,
        );
    // The side that is turned away has the same courses. They run to where the
    // eye is, and the blocks of the corner go round it by turns.
    var long = false;
    for (var y = _side.top; y < _detail.bottom; y += 0.31, long = !long) {
      double far(double y, double x) =>
          y * (1 - 0.055 * (_side.right - x) / _side.width);
      Path course(double from, double to, double left, double right) =>
          Path()..addPolygon([
            Offset(left, far(from, left)),
            Offset(right, far(from, right)),
            Offset(right, far(to, right)),
            Offset(left, far(to, left)),
          ], true);
      final cut = _side.left + _side.width * (long ? 0.3 : 0.62);
      canvas
        ..drawPath(
          course(y, y + 0.31, cut, _side.right),
          Paint()..color = ink(0.18 * random.nextDouble()),
        )
        ..drawPath(
          course(y, y + 0.31, _side.left, cut),
          Paint()..color = ink(0.18 * random.nextDouble()),
        )
        ..drawPath(
          course(y - 0.014, y, _side.left, _side.right),
          Paint()..color = ink(0.26),
        )
        ..drawPath(
          course(y, y + 0.31, cut - 0.004, cut + 0.004),
          Paint()..color = ink(0.26),
        );
    }
    canvas
      ..drawRect(
        Rect.fromLTRB(_side.right - 0.02, _side.top, _side.right + 0.012, 4),
        Paint()..color = chalk(0.1),
      )
      ..save()
      ..clipRect(_front)
      ..save()
      ..clipRect(_frame, clipOp: ui.ClipOp.difference);
    for (final (block, tone) in _blocks) {
      if (block.top > _detail.bottom) break;
      final Rect(:left, :top, :right, :bottom) = block;
      canvas
        ..drawRect(
          block,
          Paint()..color = tone > 0 ? chalk(tone * 0.09) : ink(-tone * 0.2),
        )
        // Each one is a little rounded at its edges.
        ..drawRect(
          Rect.fromLTRB(left, top + 0.012, right, top + 0.026),
          Paint()..color = chalk(0.075),
        )
        ..drawRect(
          Rect.fromLTRB(left + 0.01, top, left + 0.02, bottom),
          Paint()..color = chalk(0.04),
        )
        ..drawRect(
          Rect.fromLTRB(left, bottom - 0.03, right, bottom),
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(0, bottom - 0.03),
              Offset(0, bottom),
              [ink(0), ink(0.26)],
            ),
        )
        ..drawRect(
          Rect.fromLTRB(left - 0.006, top, left + 0.006, bottom),
          Paint()..color = ink(0.3),
        );
    }
    canvas.restore();
    // The panel in the frame has large slabs of its own.
    for (final (i, y) in const [-0.98, -0.32, 0.42, 1.04].indexed) {
      canvas
        ..drawRect(
          Rect.fromLTRB(-1.18, y, 1.18, i == 3 ? 1.18 : [-0.32, 0.42, 1.04][i]),
          Paint()..color = i.isEven ? ink(0.05) : chalk(0.02),
        )
        ..drawRect(
          Rect.fromLTRB(-1.18, y, 1.18, y + 0.009),
          Paint()..color = ink(0.24),
        )
        ..drawRect(
          Rect.fromLTRB(-1.18, y + 0.012, 1.18, y + 0.022),
          Paint()..color = chalk(0.06),
        );
    }
    // Pits, chips and lichen.
    for (var i = 0; i < 900; i++) {
      final at = Offset(
        _front.left + random.nextDouble() * _front.width,
        _front.top + random.nextDouble() * (_detail.bottom - _front.top),
      );
      final size = 0.004 + 0.016 * math.pow(random.nextDouble(), 3);
      canvas.drawOval(
        Rect.fromCenter(
          center: at,
          width: size * (1 + random.nextDouble()),
          height: size,
        ),
        Paint()
          ..color = i % 3 == 0
              ? chalk(0.05 + 0.07 * random.nextDouble())
              : ink(0.08 + 0.2 * random.nextDouble()),
      );
    }
    // The rain of a hundred years has run down it, from the ledge and from the
    // corners of the frame.
    for (var i = 0; i < 26; i++) {
      final x = i < 6
          ? (i.isEven ? -1.22 : 1.22) + (random.nextDouble() - 0.5) * 0.16
          : _front.left + random.nextDouble() * _front.width;
      final from = i < 6 ? 1.2 : _front.top;
      final long = 0.5 + 1.3 * random.nextDouble();
      canvas.drawRect(
        Rect.fromLTWH(x, from, 0.04 + 0.12 * random.nextDouble(), long),
        Paint()
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.03)
          ..shader = ui.Gradient.linear(
            Offset(0, from),
            Offset(0, from + long),
            [ink(0.05 + 0.13 * random.nextDouble()), ink(0)],
          ),
      );
    }
    canvas.restore();

    // The frame stands out a little: its upper and left edges have the sky, the
    // others lie in the dark.
    void step(Rect at, double wide, {required bool out}) {
      final Rect(:left, :top, :right, :bottom) = at;
      final up = Paint()..color = out ? chalk(0.13) : ink(0.42);
      final low = Paint()..color = out ? ink(0.36) : chalk(0.1);
      canvas
        ..drawRect(Rect.fromLTRB(left, top, right, top + wide), up)
        ..drawRect(Rect.fromLTRB(left, top, left + wide * 0.7, bottom), up)
        ..drawRect(Rect.fromLTRB(left, bottom - wide, right, bottom), low)
        ..drawRect(Rect.fromLTRB(right - wide * 0.7, top, right, bottom), low);
    }

    // It is one piece, and no joint of the wall goes through it.
    canvas.drawDRRect(
      RRect.fromRectAndRadius(_frame, Radius.zero),
      RRect.fromRectAndRadius(_frame.deflate(0.07), Radius.zero),
      Paint()
        ..color = Color.lerp(
          _hour.wall(0.06, 0.4),
          const Color(0xFF0A0B0E),
          _night ? 0.6 : 0.12,
        )!,
    );
    step(_frame, 0.018, out: true);
    step(Rect.fromCircle(center: Offset.zero, radius: 1.18), 0.03, out: false);

    if (_night) {
      // What comes through the glass lies on the stone around it.
      canvas.drawRect(_front, _pool(Offset.zero, 1.95, t.stoneByLamp, 0.62));
    }
    final stone = Color.lerp(
      _hour.wall(0.06, 0.4),
      const Color(0xFF0A0B0E),
      _night ? 0.62 : 0.16,
    )!;
    Color shaded(double by) => by > 0
        ? Color.lerp(stone, _night ? t.ledge : const Color(0xFFF4F1E8), by)!
        : Color.lerp(stone, const Color(0xFF000000), -by)!;
    canvas
      ..drawCircle(
        _night ? const Offset(0, 0.04) : const Offset(0.05, 0.12),
        1.15,
        _blurred(ink(_night ? 0.6 : 0.34), 0.06),
      )
      // A ring of cut stones, round like a rope: its upper half looks at the
      // sky, the lower half at the street.
      ..drawCircle(
        Offset.zero,
        1.105,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.1
          ..shader = ui.Gradient.linear(
            const Offset(-0.5, -1.1),
            const Offset(0.5, 1.1),
            [shaded(0.34), shaded(0.1), shaded(-0.24), shaded(-0.5)],
            const [0, 0.35, 0.65, 1],
          ),
      );
    for (final (r, wide, color) in [
      (1.078, 0.03, ink(0.2)),
      (1.128, 0.018, chalk(_night ? 0.1 : 0.3)),
      (1.151, 0.016, ink(0.45)),
      (1.062, 0.014, ink(0.5)),
    ]) {
      canvas.drawCircle(Offset.zero, r, _blurred(color, 0.006, stroke: wide));
    }
    for (var i = 0; i < 20; i++) {
      final angle = (i + 0.5) * math.pi / 10;
      final way = Offset(math.sin(angle), math.cos(angle));
      canvas
        ..drawLine(
          way * 1.06,
          way * 1.152,
          Paint()
            ..strokeWidth = 0.012
            ..color = ink(0.42),
        )
        ..drawLine(
          way * 1.06 + const Offset(0.01, 0.008),
          way * 1.15 + const Offset(0.01, 0.008),
          Paint()
            ..strokeWidth = 0.007
            ..color = chalk(0.12),
        );
    }
    canvas.drawCircle(
      Offset.zero,
      1.03,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.075
        ..shader = _night
            // The lamps graze it: bright at the glass, gone at its edge.
            ? ui.Gradient.radial(
                const Offset(0, 0.006),
                1.075,
                const [Color(0xFF9A6E3C), Color(0xFF5A4028), Color(0xFF241C16)],
                const [0.925, 0.952, 1],
              )
            : ui.Gradient.linear(
                const Offset(0, -1),
                const Offset(0, 1),
                [shaded(-0.42), shaded(-0.24), shaded(0.3)],
                const [0, 0.55, 1],
              ),
    );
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
      void column(double left, double light) {
        for (var i = 0; i < _cells; i++) {
          final figure = TextPainter(
            text: TextSpan(
              text: '${(i + 9) % 10}',
              style: R99Type.style(
                // Laid out large, or it would be rounded to whole units.
                size: _cell * 100,
                color: Color.lerp(
                  const Color(0xFFF6EDDA),
                  const Color(0xFFFFFFFF),
                  light - 1,
                )!,
                weight: FontWeight.w600,
                height: 1.1,
                features: R99Type.tabular,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          canvas
            ..save()
            ..translate(left, i * _cell)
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

      column(0, 1);
      canvas
        ..save()
        ..clipRect(Rect.fromLTWH(width, 0, width, _cell * _cells))
        ..saveLayer(
          null,
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
              sigmaX: _cell * 0.004,
              sigmaY: _cell * 0.4,
              tileMode: TileMode.decal,
            ),
        );
      column(width, 1.2);
      canvas
        ..restore()
        ..restore();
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

  void _paintGlass(Canvas canvas, ui.Image glass, double opacity) =>
      canvas.drawImageRect(
        glass,
        Offset.zero & Size(glass.width.toDouble(), glass.height.toDouble()),
        const Rect.fromLTRB(-_reach, -_reach, _reach, _reach),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(255, 255, 255, opacity),
      );

  /// The dial with its hands and the year. The canvas is in radii.
  ///
  /// [hours] is what the clock shows, [speed] how many hours go by in a
  /// second. [far] goes to 1 where the hands have to be as broad as those of
  /// the small clock on the plate. A shutter of the same glass goes down before
  /// the year as [shut] goes to 1, and [dim] is what the lamps behind the dial
  /// lose. By day there is more [mist] before it the farther away it is.
  void paintFace(
    Canvas canvas, {
    required double hours,
    required double speed,
    required double year,
    required double yearSpeed,
    double opacity = 1,
    double far = 0,
    double shut = 0,
    double dim = 0,
    double mist = 0,
  }) {
    if (opacity <= 0) return;
    if (shut >= 1) {
      _paintGlass(canvas, _plain, opacity);
    } else {
      _paintGlass(canvas, _face, opacity);
      _paintYear(canvas, year, yearSpeed, opacity);
      if (shut > 0) _paintShutter(canvas, shut, opacity);
    }
    if (dim > 0) {
      canvas.drawCircle(
        Offset.zero,
        1,
        Paint()..color = Color.fromRGBO(20, 10, 0, dim * opacity),
      );
    }
    final time = DialTime.hours(hours);
    // The picture is taken for two thirds of the time it is shown, and for all
    // of it when a hand goes so far that it would seem to jump.
    final exposed =
        speed / 60 * (0.66 + 0.34 * r99Clamp((speed.abs() * 6 - 30) / 20));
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
    if (_night || mist <= 0) return;
    canvas.drawCircle(
      Offset.zero,
      1.04,
      Paint()
        ..color = _hour.wall(0.08, 0.7).withValues(alpha: 0.6 * mist * opacity),
    );
  }

  void _paintShutter(Canvas canvas, double shut, double opacity) {
    // Two leaves meet in the middle, as an eye closes. The year is the last
    // that is seen, and the first.
    final whole = _slot.inflate(0.06);
    final gap = whole.height / 2 * (1 - shut), middle = whole.center.dy;
    // The last crack is no line of cut digits: the glass closes over it.
    final crack = 1 - r99Clamp(gap / 0.07);
    canvas
      ..save()
      ..clipRect(whole)
      ..clipRect(
        Rect.fromLTRB(whole.left, middle - gap, whole.right, middle + gap),
        clipOp: ui.ClipOp.difference,
      );
    _paintGlass(canvas, _plain, opacity);
    canvas.restore();
    if (crack > 0) {
      canvas
        ..save()
        ..clipRect(whole);
      _paintGlass(canvas, _plain, opacity * crack);
      canvas.restore();
    }
    // The leaves come out from behind the frame, so there is no edge of them
    // on it.
    final out = r99Clamp((_slot.height / 2 - gap) / 0.03);
    final seam = Paint()
      ..color = _tones.ironDark.withValues(
        alpha: 0.7 * opacity * (1 - crack) * out,
      );
    canvas
      ..drawRect(
        Rect.fromLTRB(
          _slot.left,
          middle - gap,
          _slot.right,
          middle - gap + 0.01,
        ),
        seam,
      )
      ..drawRect(
        Rect.fromLTRB(
          _slot.left,
          middle + gap - 0.01,
          _slot.right,
          middle + gap,
        ),
        seam,
      )
      ..drawRect(
        Rect.fromLTRB(
          _slot.left,
          middle - gap + 0.01,
          _slot.right,
          math.min(middle + gap, middle - gap + 0.045),
        ),
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, 0.32 * opacity * (1 - crack) * out),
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
    _near.dispose();
    _face.dispose();
    _plain.dispose();
    _digits.dispose();
    view.dispose();
  }
}

/// Between nothing and all of it.
double r99Clamp(double value) => value.clamp(0.0, 1.0);
