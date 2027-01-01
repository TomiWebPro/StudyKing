import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/r99_style.dart';

/// Plain linen, as light and shade to lay over any colour.
///
/// The threads run unevenly in width, tone and along their length: an even
/// weave would look like bricks.
abstract final class R99Weave {
  /// Threads side by side until the cloth repeats. The pieces are wide and
  /// low.
  static const int _across = 160, _down = 48;

  /// Below this height a piece of cloth is too small to show its threads.
  static const double minHeight = 36;

  static final Map<int, ui.Image> _tiles = {};
  static final Map<int, Future<void>> _weaving = {};

  /// Counts the weaves that are ready. What is painted before that is plain.
  static final ValueNotifier<int> ready = ValueNotifier(0);

  /// How many pixels of the screen a thread is wide. Thinner than two, there
  /// would be no light and shade on it.
  static int pitchAt(double pixelRatio) =>
      math.max(2, (1.5 * pixelRatio).round());

  /// Weaves for a screen of [pixelRatio]. It is done once.
  static Future<void> load(double pixelRatio) {
    final pitch = pitchAt(pixelRatio);
    return _weaving[pitch] ??= _weave(pitch).then((tile) {
      _tiles[pitch] = tile;
      ready.value++;
    });
  }

  /// The weave at the pixels of the screen, or null as long as it is not
  /// ready.
  static Shader? shader(double pixelRatio, Offset origin) {
    final tile = _tiles[pitchAt(pixelRatio)];
    if (tile == null) {
      unawaited(load(pixelRatio));
      return null;
    }
    return ImageShader(
      tile,
      TileMode.repeated,
      TileMode.repeated,
      (Matrix4.translationValues(origin.dx, origin.dy, 0)
            ..scaleByDouble(1 / pixelRatio, 1 / pixelRatio, 1, 1))
          .storage,
      filterQuality: FilterQuality.low,
    );
  }

  static Future<ui.Image> _weave(int pitch) {
    final random = math.Random(1999);
    final across = _Threads(random, _across, pitch, crossed: _down);
    final down = _Threads(random, _down, pitch, crossed: _across);
    final width = across.at.length, height = down.at.length;

    // Tones from -1, a gap, to 1, the lit side of a thread.
    final tones = Float32List(width * height);
    var sum = 0.0, squares = 0.0;
    for (var y = 0; y < height; y++) {
      final weft = down.at[y];
      for (var x = 0; x < width; x++) {
        final warp = across.at[x];
        // One goes over the other, and at the next crossing under it.
        final upright = (warp + weft).isEven;
        final side = upright ? across.side[x] : down.side[y];
        final run = upright ? down.side[y] : across.side[x];
        final slub = upright
            ? across.slubs[warp * _down + weft]
            : down.slubs[weft * _across + warp];
        final tone =
            (0.5 - side) * 0.9 - (2 * run - 1) * (2 * run - 1) * 0.45 + slub;
        tones[y * width + x] = tone;
        sum += tone;
        squares += tone * tone;
      }
    }
    final mean = sum / tones.length;
    final spread = math.sqrt(squares / tones.length - mean * mean);

    final pixels = Uint8List(tones.length * 4);
    for (var i = 0; i < tones.length; i++) {
      final tone = ((tones[i] - mean) / spread).clamp(-2.2, 1.8);
      // White or black, already multiplied with its alpha.
      final alpha = (tone.abs() * (tone > 0 ? 0.022 : 0.036) * 255).round();
      if (tone > 0) pixels.fillRange(i * 4, i * 4 + 3, alpha);
      pixels[i * 4 + 3] = alpha;
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      width,
      height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }
}

/// The threads of one direction, side by side until they repeat.
class _Threads {
  _Threads(math.Random random, int count, int pitch, {required int crossed})
    : slubs = Float32List(count * crossed) {
    for (var i = 0; i < count; i++) {
      final spare = random.nextDouble();
      final width = math.max(
        2,
        pitch +
            (spare < 0.25
                ? -1
                : spare > 0.75
                ? 1
                : 0),
      );
      for (var x = 0; x < width; x++) {
        at.add(i);
        side.add((x + 0.5) / width);
      }
      final tone = (random.nextDouble() - 0.5) * 0.5;
      final swell = random.nextDouble() * 0.26;
      final phase = random.nextDouble() * 2 * math.pi;
      // The slubs are as long on a long piece as on a short one.
      final turns = math.max(1, (crossed / 36).round());
      for (var j = 0; j < crossed; j++) {
        final turn = 2 * math.pi * turns * j / crossed;
        slubs[i * crossed + j] =
            tone +
            swell * math.sin(turn + phase) +
            swell * 0.7 * math.sin(turn * 2 + phase * 3);
      }
    }
  }

  /// For each pixel, which thread it is on and how far across it.
  final List<int> at = [];
  final List<double> side = [];

  /// How much lighter each thread is at each crossing: thicker places catch
  /// more light.
  final Float32List slubs;
}

/// What the lamp, up on the left, does to things that lie on the page.
@immutable
class R99Lamp {
  const R99Lamp._({
    required this.edge,
    required this.contact,
    required this.cast,
    required this.plate,
    required this.hollow,
    required this.lineFrom,
    required this.lineTo,
    required this.lip,
    required this.sink,
    required this.press,
    required this.gap,
    required this.catchLip,
    required this.catchLine,
  });

  factory R99Lamp.of(R99Style style) => style.isDark ? _night : _day;

  /// The edge that faces it.
  final Color edge;

  /// The shadow right under a thing, and the one it throws.
  final Color contact;
  final Color cast;

  /// The floor of a place that is pressed into the page, the shade its near
  /// wall throws on it, its line from the near to the far corner, and the lit
  /// lip behind that.
  final Color plate;
  final Color hollow;
  final double lineFrom;
  final double lineTo;
  final Color lip;

  /// How much darker the shade and the floor get under a finger.
  final double sink;
  final double press;

  /// How much darker than its cloth the wall is that shows over a board when
  /// it goes down.
  final double gap;

  /// How much more the far edge of a plate catches of the lamp when it goes
  /// deeper. By night its floor is black already and cannot tell.
  final double catchLip;
  final double catchLine;

  static const _night = R99Lamp._(
    edge: Color(0x6BFFD9B0),
    contact: Color(0x80050504),
    cast: Color(0xB3050504),
    plate: Color(0x33000000),
    hollow: Color(0x73000000),
    lineFrom: 0.24,
    lineTo: 0.44,
    lip: Color(0x29E9DCCD),
    sink: 0.25,
    press: 0.14,
    gap: 0.75,
    catchLip: 0.2,
    catchLine: 0.16,
  );

  static const _day = R99Lamp._(
    edge: Color(0x66FFF0DC),
    contact: Color(0x572B1C10),
    cast: Color(0x3D2B1C10),
    plate: Color(0x0D4A3520),
    hollow: Color(0x294A3520),
    lineFrom: 0.52,
    lineTo: 0.32,
    lip: Color(0x80FFFFFF),
    sink: 0.18,
    press: 0.07,
    gap: 0.6,
    catchLip: 0,
    catchLine: 0,
  );
}

/// The face of a board covered in [cloth]: paler where the lamp is, with its
/// threads. [area] is the whole board when [path] is a part of it. With [near]
/// at 1 the board has come up to the lamp, and the light reaches across it.
void paintCloth(
  Canvas canvas,
  Path path,
  Rect area,
  Color cloth, {
  required double pixelRatio,
  required bool dark,
  double near = 0,
}) {
  canvas.drawPath(
    path,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(cloth, Colors.white, dark ? 0.012 : 0)!,
          Color.lerp(
            cloth,
            Colors.black,
            dark ? 0.07 - 0.06 * near : 0.085 - 0.065 * near,
          )!,
        ],
      ).createShader(area),
  );
  if (area.height < R99Weave.minHeight) return;
  final weave = R99Weave.shader(
    pixelRatio,
    _onPixel(canvas, area.topLeft, pixelRatio),
  );
  if (weave != null) canvas.drawPath(path, Paint()..shader = weave);
}

/// [point], moved onto the nearest pixel of the screen: between two of them
/// threads that are two pixels wide would be a blur.
Offset _onPixel(Canvas canvas, Offset point, double pixelRatio) {
  final matrix = canvas.getTransform();
  if (matrix[0] != 1 || matrix[1] != 0) return point;
  double snap(double value, double shift) =>
      ((value + shift) * pixelRatio).roundToDouble() / pixelRatio - shift;
  return Offset(snap(point.dx, matrix[12]), snap(point.dy, matrix[13]));
}

/// The two edges that face the lamp. The light on them is gone before the far
/// corners: with light all round it would be a bead of plastic.
void paintLitEdge(Canvas canvas, Rect rect, Color light, {double width = 0.75}) {
  if (light.a == 0) return;
  final clear = light.withValues(alpha: 0);
  for (final (band, end) in [
    (
      Rect.fromLTWH(rect.left, rect.top, rect.width, width),
      Alignment.centerRight,
    ),
    (
      Rect.fromLTWH(rect.left, rect.top, width, rect.height),
      Alignment.bottomCenter,
    ),
  ]) {
    canvas.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: -end,
          end: end,
          colors: [light, light.withValues(alpha: light.a * 0.55), clear],
          stops: const [0, 0.5, 1],
        ).createShader(band),
    );
  }
}
