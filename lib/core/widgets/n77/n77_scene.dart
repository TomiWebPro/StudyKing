import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/n77/n77_hour.dart';

/// How far a viewer has gone through the room, in metres: to the right, up, and
/// towards the window. They must not go through it.
typedef N77Step = (double right, double up, double near);

/// The room of the 2077 interface with the city under its window, painted live
/// from the plates that `tool/r99_plates` makes.
class N77Scene {
  N77Scene._(this._shader, this._pictures);

  static final Logger _logger = const Logger('N77Scene');

  /// In the order of the samplers of the shader.
  static const List<String> _assets = [
    'assets/n77/room_light.jpg',
    'assets/n77/room_more.jpg',
    'assets/n77/room_even.jpg',
    'assets/n77/city_light.jpg',
    'assets/n77/city_lamps.jpg',
    'assets/n77/city_glow.jpg',
    'assets/n77/city_more.jpg',
    'assets/n77/city_tower.jpg',
  ];

  /// How far the eye goes to each side and up, in metres.
  static const Offset reach = Offset(0.46, 0.2);

  /// Where the board of the tower is in the picture, in parts of it, and how
  /// wide it is.
  static const Offset board = Offset(0.7795, 0.1594);
  static const double boardWidth = 0.0758;

  /// The part of the picture that the middle of the eye looks at, and how far
  /// the projector is from it, in metres.
  static const Offset _middle = Offset(0.5, 0.0513);
  static const double _away = 6.35, _plane = 6.5, _wide = 6.9333;
  static const double _high = 3.9;

  /// All there is of the room, when its picture lies at [frame]. On the right
  /// it goes on, for a room that is seen at the side of a wide window.
  static Rect all(Rect frame) =>
      frame.topLeft & Size(frame.width * 4 / 3, frame.height);

  /// The way of somebody who goes straight up to the board, for each metre
  /// towards the window.
  static N77Step toBoard(double near) => (0.298 * near, -0.065 * near, near);

  /// Where a picture would lie that shows the projector as this one, at
  /// [frame], does for somebody who has gone so far through the room.
  static Rect nearer(Rect frame, N77Step gone) {
    final (right, up, near) = gone;
    if (near <= 0) return frame;
    final k = _away / (_away - near);
    final at = Offset(
      frame.left + frame.width * _middle.dx,
      frame.top + frame.height * _middle.dy,
    );
    final side = Offset(
      -_plane * right / _wide / (_away - near) * frame.width,
      _plane * up / _high / (_away - near) * frame.height,
    );
    return Rect.fromLTRB(
      at.dx + (frame.left - at.dx) * k,
      at.dy + (frame.top - at.dy) * k,
      at.dx + (frame.right - at.dx) * k,
      at.dy + (frame.bottom - at.dy) * k,
    ).shift(side);
  }

  final ui.FragmentShader _shader;
  final List<ui.Image> _pictures;

  static Future<N77Scene?>? _shared;
  static int _users = 0;

  /// The one scene of the app, for the room and for the way into it. Every call
  /// needs a [release], or its pictures stay in memory.
  static Future<N77Scene?> take(AssetBundle bundle) {
    _users++;
    return _shared ??= open(bundle);
  }

  static void release() {
    if (--_users > 0) return;
    final last = _shared;
    _shared = null;
    unawaited(last?.then((scene) => scene?.dispose()));
  }

  /// Null where it cannot be had; the interface then has a plain ground.
  static Future<N77Scene?> open(AssetBundle bundle) async {
    try {
      final (program, pictures) = await (
        ui.FragmentProgram.fromAsset('shaders/n77_scene.frag'),
        Future.wait([for (final asset in _assets) _picture(bundle, asset)]),
      ).wait;
      return N77Scene._(program.fragmentShader(), pictures);
    } catch (error, stack) {
      _logger.w('The room of 2077 stays dark', error, stack);
      return null;
    }
  }

  static Future<ui.Image> _picture(AssetBundle bundle, String asset) async {
    final data = await bundle.load(asset);
    final codec = await ui.instantiateImageCodec(Uint8List.sublistView(data));
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  /// Paints what [shown] has of the picture that lies at [frame].
  ///
  /// The eye of [gaze] goes from -1 to 1 to the right and down. [holo] is how
  /// bright the projector is and [lamp] how bright the lamps of the room are.
  /// [grown] is how much of the city is built, from the far towers to the near
  /// ones, and [lit] how many of its lamps are on. The board of the tower shows
  /// the [time], or a [year], and is as bright as [board]. What throws [light]
  /// into the room, and from where, is the sun of the [hour] or something that
  /// flies by. Somebody who has gone [aside], in metres to the left and down,
  /// sees another part of the city beside the projector.
  void paint(
    Canvas canvas,
    Rect frame,
    Rect shown, {
    required Offset gaze,
    required double seconds,
    required N77Hour hour,
    required DateTime time,
    double holo = 1,
    double lamp = 1,
    (double, double, double, double) grown = (1, 1, 1, 1),
    double lit = 1,
    int? year,
    double board = 1,
    (N77Tone, N77Tone)? light,
    N77Step gone = (0, 0, 0),
    Offset aside = Offset.zero,
  }) {
    final day = hour.day;
    final digits = year ?? time.hour * 100 + time.minute;
    var i = 0;
    void put(double value) => _shader.setFloat(i++, value);
    void tone(N77Tone tone, [double by = 1]) {
      put(tone.$1 * by);
      put(tone.$2 * by);
      put(tone.$3 * by);
    }

    put(frame.width);
    put(frame.height);
    put(gaze.dx * reach.dx);
    put(-gaze.dy * reach.dy);
    put(seconds);
    put(day);
    tone(hour.low);
    tone(hour.top);
    tone(hour.shade);
    tone(hour.beam);
    put(hour.lamps);
    put(hour.air);
    tone(hour.window);
    tone(const (0.04, 0.62, 0.78), holo * (0.85 - 0.45 * day));
    tone(const (1, 0.70, 0.42), lamp * (0.62 - 0.3 * day));
    final (sun, from) =
        light ?? (day > 0.5 ? (hour.sun, hour.from) : passing(seconds));
    tone(sun, light == null ? (day - 0.5).abs() * 2 : 1);
    tone(hour.even);
    for (final place in const [1000, 100, 10, 1]) {
      put((digits ~/ place % 10).toDouble());
    }
    put(grown.$1);
    put(grown.$2);
    put(grown.$3);
    put(grown.$4);
    put(gone.$1);
    put(gone.$2);
    put(gone.$3);
    put(year == null ? 1 : 0);
    put(board);
    tone(from);
    final right = ((from.$1 + 0.35) / 0.7).clamp(0.0, 1.0);
    put(right);
    put(1 - right);
    put(lit);
    put(aside.dx);
    put(aside.dy);
    for (final (index, picture) in _pictures.indexed) {
      _shader.setImageSampler(index, picture, filterQuality: FilterQuality.low);
    }
    final part = shown.intersect(all(frame));
    if (part.isEmpty) return;
    canvas
      ..save()
      ..translate(frame.left, frame.top)
      ..drawRect(part.shift(-frame.topLeft), Paint()..shader = _shader)
      ..restore();
  }

  /// By night a light of the city wanders over the floor and back, through the
  /// window: what it is, and where it comes from. It never goes out.
  static (N77Tone, N77Tone) passing(double seconds) {
    const every = 38.0;
    final a = 2 * math.pi * seconds / every;
    final side = math.sin(a), middle = 1 - side * side;
    final power = 0.13 + 0.37 * middle;
    // Now it is one of the cool signs, now a lamp.
    final warm = 0.5 + 0.5 * math.sin(a / 2);
    return (
      (
        (0.05 + 0.39 * warm) * power,
        (0.34 - 0.10 * warm) * power,
        (0.44 - 0.34 * warm) * power,
      ),
      N77Hour.way(10 + 7 * middle, 64 * side),
    );
  }

  void dispose() {
    _shader.dispose();
    for (final picture in _pictures) {
      picture.dispose();
    }
  }
}
