import 'dart:math' as math;
import 'dart:ui';

/// How deep the room in the plates is, and what of it moves when the eye does.
///
/// The numbers are those of the camera in `tool/r99_plates/lib/tracer.dart`.
/// The wall stands still. What stands before it goes the other way than the
/// eye, and more so the nearer it is; what lies behind it, outside of the
/// window, goes along.
abstract final class R99Depth {
  /// The eye stands so far before the wall and so high, and the room is drawn
  /// on a plane one metre before the wall, so high, around this middle.
  static const double _far = 7.5, _eyeHigh = 3, _high = 3.9, _middle = 1.25;
  static const double _eyeAt = -0.28;

  /// Height and width of a plate, in its own pixels.
  static const double _tall = 1080, _wide = 1920;

  /// How far the eye goes to each side and up, in metres.
  static const Offset reach = Offset(0.42, 0.2);

  /// Pixels of the plate for a metre on the wall.
  static const double metre = _tall / _high * (_far - 1) / _far;

  /// The eye of [gaze], which goes from -1 to 1 and down, in metres and up.
  static Offset eyeOf(Offset gaze) =>
      Offset(gaze.dx * reach.dx, -gaze.dy * reach.dy);

  /// Where the wall is seen at [point] of the plate: metres to the right of
  /// the middle of the room, and up.
  static Offset wallAt(Offset point) => Offset(
    _eyeAt + (point.dx - _wide / 2) / metre,
    _eyeHigh +
        (_middle + (_tall / 2 - point.dy) / _tall * _high - _eyeHigh) *
            _far /
            (_far - 1),
  );

  /// How much of the way of the eye a thing [before] metres before the wall
  /// goes, back. A thing behind the wall has less than nothing.
  static double share(double before) => before / (_far - before);

  /// Where the floor meets the wall, in pixels from the top.
  static const double floor = _tall * 0.7179;

  /// How far before the wall the floor is at the height [y].
  static double _floorAt(double y) {
    if (y <= floor) return 0;
    final h = _middle + (_tall / 2 - y) / _tall * _high;
    return _far - (_far - 1) * _eyeHigh / (_eyeHigh - h);
  }

  static double _smooth(double from, double to, double x) {
    final t = ((x - from) / (to - from)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  /// The object and the plinth go as one from here, or what stands on the edge
  /// would bend. Down its front the plinth comes to where it meets the floor.
  static const double _object = 1, _front = 1.2;

  /// How far the whole picture is drawn larger than the screen, and how far it
  /// sways with the eye, as a fraction of its size. A room that is held in the
  /// hand is never quite still.
  static const double overscan = 1.026, _sway = 0.0115;

  static Offset swayOf(Offset gaze) => gaze * _sway;

  /// Where a picture that has this [frame] lies while nobody looks about; or the
  /// way [back], from there to its frame.
  static Rect held(Rect frame, {bool back = false}) {
    const by = overscan;
    final scale = back ? 1 / by : by;
    return Rect.fromCenter(
      center: frame.center,
      width: frame.width * scale,
      height: frame.height * scale,
    );
  }

  /// By how much of its size the picture can stand out of its place, with a
  /// little for an eye that goes too far and comes back.
  static const double beyond = (overscan - 1) / 2 + _sway * 1.15;

  /// Where the object goes when the eye is at [gaze], in pixels of the plate.
  static Offset object(Offset gaze) => _shift(eyeOf(gaze), share(_object));

  static Offset _shift(Offset eye, double share) =>
      Offset(-eye.dx, eye.dy) * (metre * share);

  /// Where [point] of the plate goes when the eye is at [gaze].
  ///
  /// The plinth and what stands on it go as one; the wall beside them, which
  /// is plain, stretches a little and hides that nothing is behind them.
  static Offset move(Offset point, Offset gaze) {
    final Offset(dx: x, dy: y) = point;
    final ground = share(_floorAt(y));
    final high =
        _smooth(96, 206, y) *
        // Below the plinth there is only the floor again.
        (1 - _smooth(912, 960, y));
    final wide = _smooth(628, 706, x) * (1 - _smooth(1104, 1152, x));
    // The skirting runs on behind the plinth. It may slide along itself, but
    // must not bend: up and down, the plinth moves from its very edge.
    final low = _smooth(664, 704, y);
    final edge = _smooth(789, 793, x) * (1 - _smooth(1092, 1096, x));
    final body = share(
      _object + (_front - _object) * ((y - 680) / 232).clamp(0.0, 1.0),
    );
    // The picture ends where the screen ends, and nothing is behind it.
    final side = _smooth(0, 220, x) * (1 - _smooth(_wide - 220, _wide, x));
    final foot = 1 - _smooth(_tall - 90, _tall, y);
    final eye = eyeOf(gaze);
    final near = high * wide, upright = high * (wide + (edge - wide) * low);
    return Offset(
      _shift(eye, ground + (body - ground) * near).dx * side,
      _shift(eye, ground + (body - ground) * upright).dy * foot,
    );
  }

  /// The eye of the plate, and the pane from which the camera draws back, in
  /// pixels.
  static const Offset _eyePoint = Offset(960, 55.4), _pane = Offset(1403, 290);

  /// Where [point] of the plate goes for a camera that is on its way from the
  /// window to its place, when the wall still is [zoom] times as large: a point
  /// of the room, or of the [object] in it.
  ///
  /// The wall stays. What stands before it is nearer to the camera by far: it
  /// comes into the picture later, and faster.
  static Offset dolly(Offset point, double zoom, {bool object = false}) {
    final away = _far / zoom.clamp(1.0, 3.2);
    final eye = (_pane - _eyePoint) * (1 - away / _far);
    final before = object
        ? _object +
              (_front - _object) * ((point.dy - 680) / 232).clamp(0.0, 1.0)
        : _floorAt(point.dy);
    final near = math.min(before, away * 0.6);
    // Where the thing is, as the plate has it on its wall.
    final place = (point - _eyePoint) * ((_far - before) / _far);
    return eye + (place - eye) * (away / (away - near)) + _eyePoint - point;
  }

  /// The lines of a net over the plate that is fine where things bend, in
  /// pixels.
  static const List<double> _across = [
    0, 73, 147, 220, 330, 460, 560, 628, 641, 654, 667, 680, 693, 706, 736, //
    768, 789, 791, 793, 806, 838, 870, 904, 938, 972, 1006, 1040, 1070, 1092,
    1094, 1096, 1109, 1121,
    1133, 1142, 1152, 1230, 1340, 1480, 1620, 1700, 1773, 1846, 1920,
  ];
  static const List<double> _down = [
    0, 48, 96, 114, 132, 151, 169, 188, 206, 234, 262, 290, 318, 346, 374, //
    402, 430, 458, 486, 514, 542, 570, 598, 622, 636, 644, 652, 660, 668, 677,
    686,
    695,
    704,
    738,
    775.4,
    806,
    838,
    875,
    912,
    924,
    936,
    948,
    960,
    990,
    1020,
    1050,
    1080,
  ];

  /// The lines that run through [part] of the plate, as fractions of it, with
  /// an edge of [soft] to each side. All parts have the lines of the whole, so
  /// two of them that lie on each other bend as one.
  static (List<double> across, List<double> down) net(
    Rect part, {
    Offset soft = Offset.zero,
  }) => _nets[(part, soft)] ??= (
    _lines(_across, part.left * _wide, part.width * _wide, soft.dx),
    _lines(_down, part.top * _tall, part.height * _tall, soft.dy),
  );

  static final Map<(Rect, Offset), (List<double>, List<double>)> _nets = {};

  static List<double> _lines(
    List<double> all,
    double from,
    double length,
    double soft,
  ) => [
    0,
    if (soft > 0) soft,
    for (final line in all)
      if ((line - from) / length case final at
          when at > soft + 1e-6 && at < 1 - soft - 1e-6)
        at,
    if (soft > 0) 1 - soft,
    1,
  ];

  /// Where the lamp of the night has gone when the phone has turned to [gaze],
  /// from -1 to 1, to the right and up. It hangs in the world and not in the
  /// phone, so it goes round the plinth as the eye does.
  static Offset lampOf(Offset gaze) => Offset(gaze.dx, -gaze.dy);

  /// The angles at the ends of its way, in radians, and how far the spot it
  /// shines on goes the other way, in metres. `lampAt` in the renderer has the
  /// same numbers.
  static const double _yaw = 16 * math.pi / 180, _pitch = 12 * math.pi / 180;
  static const double _slide = 0.35;
  static const (double, double, double) _hangs = (-1.9, 1.35, 4.6),
      _aims = (-0.42, 1.42, 0.2);

  /// Where the pool of its light has gone on the wall, in pixels of the plate.
  static Offset poolOf(Offset lamp) => _pool(lamp) - _pool(Offset.zero);

  static Offset _pool(Offset lamp) {
    final yaw = lamp.dx * _yaw, pitch = lamp.dy * _pitch;
    final (ax, ay, az) = _aims;
    final dx = _hangs.$1 - ax, dy = _hangs.$2 - ay, dz = _hangs.$3 - az;
    final z = dz * math.cos(yaw) - dx * math.sin(yaw);
    final fx = ax + dx * math.cos(yaw) + dz * math.sin(yaw),
        fy = ay + dy * math.cos(pitch) + z * math.sin(pitch),
        fz = az + z * math.cos(pitch) - dy * math.sin(pitch);
    final tx = ax - _slide * math.sin(yaw), ty = ay - _slide * math.sin(pitch);
    final t = fz / (fz - az);
    return Offset(fx + (tx - fx) * t, -(fy + (ty - fy) * t)) * metre;
  }
}
