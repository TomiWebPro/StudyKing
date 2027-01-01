import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/scheduler.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/utils/sun.dart';
import 'package:studyking/core/widgets/n77/n77_hologram.dart';
import 'package:studyking/core/widgets/n77/n77_hour.dart';
import 'package:studyking/core/widgets/n77/n77_picture.dart';
import 'package:studyking/core/widgets/n77/n77_room.dart';
import 'package:studyking/core/widgets/n77/n77_scene.dart';
import 'package:studyking/core/widgets/n77/n77_wipe.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/r99/r99_track.dart';

/// Where the room of the interface stands on the screen, and what its
/// projector shows.
typedef N77Landing = ({Rect frame, int thing, Offset aside});

/// When things happen, in milliseconds.
///
/// Each one is the cause of the next: the edge leaves an empty room behind, the
/// eye goes to its window, and there time runs. The towers come up, days pass
/// over them, and when the year stands still the lamps are on. The board shows
/// the time again, the eye goes back, and the projector finds somebody to work
/// for.
abstract final class _Beat {
  static const double length = 5000;

  /// The edge has gone over the old interface.
  static const double wiped = 640;

  /// Everything stands still from [wiped] until [goes], so the interface
  /// changes now: the long frame it takes cannot be noticed.
  static const double covered = 660;
  static const double goes = 860;

  /// The board shows the year from here, and it runs.
  static const double runs = 1200;
  static const double stands = 2480;

  /// With the last year every lamp of the city comes on. That is what all of
  /// this was for, so there is time to look at it.
  static const double shines = 2960;
  static const double draws = 3080;

  /// For those who want it light, the morning comes now.
  static const double breaks = 3000;

  /// The board shows the time again.
  static const double tells = 3260;

  /// The lamps of the room come on, and the thing rises from the projector.
  static const double lamps = 3660;
  static const double rises = 3780;

  /// The edge comes back with the new interface.
  static const double leaves = 4520;
  static const double leaving = 560;

  /// The edge is as heavy as the screen is wide: it is seen to start, and to
  /// arrive.
  static const Curve edge = Cubic(0.42, 0, 0.16, 1);
}

/// How the eye goes to the window and back: it is heavy, takes a moment to get
/// going, runs, and brakes for a long time.
class _Way {
  const _Way(this.from, this.up, this.even, this.down);

  final double from, up, even, down;

  static double _swell(double x) => x * x * x * (1 - x / 2);

  double at(double ms) {
    // How far it would have come with its full speed all the way.
    final way = up / 2 + even + down / 2;
    final t = (ms - from).clamp(0.0, up + even + down);
    if (t < up) return up * _swell(t / up) / way;
    if (t < up + even) return (t - up / 2) / way;
    return 1 - down * _swell(1 - (t - up - even) / down) / way;
  }
}

const _Way _in = _Way(_Beat.goes, 420, 140, 900);
const _Way _out = _Way(_Beat.draws, 420, 260, 800);

/// How much of each row of towers is there, from the far ones to the near ones.
/// Within a row they do not come up together, see the shader; fast, and with a
/// slow end. All of them stand when the year does, before the lamps come on.
const List<R99Track> _towers = [
  R99Track([(900, 0.3, 0), (1500, 0.82, 0.75), (2050, 1, 0)]),
  R99Track([(1050, 0.12, 0), (1650, 0.76, 0.9), (2300, 1, 0)]),
  R99Track([(1300, 0, 0), (1860, 0.74, 1.0), (2400, 1, 0)]),
  R99Track([(1400, 0, 0), (1950, 0.74, 1.0), (_Beat.stands, 1, 0)]),
];

/// The board is dark for a moment before it shows the time.
const R99Track _board = R99Track([
  (_Beat.tells - 60, 1, 0),
  (_Beat.tells, 0.08, 0),
  (_Beat.tells + 50, 0.3, 0),
  (_Beat.tells + 130, 1, 0),
]);

/// The lamps of the room take hold on the second try.
const R99Track _lamps = R99Track([
  (_Beat.lamps, 0, 0),
  (_Beat.lamps + 70, 0.5, 0),
  (_Beat.lamps + 130, 0.24, 0),
  (_Beat.lamps + 420, 1, 0),
]);

/// The change into the 2077 interface.
///
/// An edge of light goes over the screen, and behind it stands the room as it
/// will be when everybody has left. The eye goes to the window; outside the
/// years run to 2077, day and night pass, and the city grows up to the glass.
/// Then the eye comes back to where the new interface has its room, and the
/// edge brings the rest.
class N77Arrival extends StatefulWidget {
  const N77Arrival({
    super.key,
    required this.now,
    required this.caption,
    required this.skipLabel,
    required this.onCovered,
    required this.onLeaving,
    required this.onDone,
    this.year,
    this.landing,
    this.place,
  });

  static const Duration length = Duration(milliseconds: 5000);
  static const int targetYear = 2077;

  final DateTime now;

  /// The year it starts in, which is the one of [now] if there is none.
  final int? year;

  /// What happens, for those who cannot see it.
  final String caption;
  final String skipLabel;

  /// Called once, while nothing behind can be seen.
  final VoidCallback onCovered;

  /// Called once, before anything behind can be seen again.
  final VoidCallback onLeaving;
  final VoidCallback onDone;

  /// Null where the room is out of sight. Asked before the change and after it.
  final N77Landing? Function()? landing;

  /// Where the reader is, for the light over the city.
  final GeoPlace? place;

  @override
  State<N77Arrival> createState() => _N77ArrivalState();
}

class _N77ArrivalState extends State<N77Arrival>
    with SingleTickerProviderStateMixin {
  /// How far it has come, and how far the edge is that takes it away, both in
  /// milliseconds.
  final ValueNotifier<double> _run = ValueNotifier(0),
      _leave = ValueNotifier(0);
  late final Ticker _ticker = createTicker(_tick);
  Duration _before = Duration.zero;

  /// A frame that takes long, as the first of the city and of the interface
  /// may, makes it late: otherwise nobody would see what happens then. On a
  /// device where every frame takes long it must not go on for ever.
  static const double _frame = 50;
  double _patience = 1500;

  /// More than 1 for those who do not want to wait.
  double _pace = 1;

  N77Scene? _scene;
  N77Hologram? _hologram;
  bool _asked = false;
  bool _covered = false;
  bool _found = false;
  bool _skipped = false;
  bool _left = false;
  bool _done = false;
  N77Landing? _from, _to;
  late Brightness _brightness;

  double get _ms => _run.value;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    _brightness = Theme.of(context).brightness;
    unawaited(_open());
  }

  Future<void> _open() async {
    final bundle = DefaultAssetBundle.of(context);
    final (scene, hologram) = await (
      N77Scene.take(bundle),
      N77Hologram.open(bundle),
    ).wait;
    if (!mounted) return;
    setState(() {
      _scene = scene;
      _hologram = hologram;
      _from = _to = widget.landing?.call();
    });
    unawaited(_ticker.start());
  }

  void _tick(Duration elapsed) {
    var step = (elapsed - _before).inMicroseconds / 1000;
    _before = elapsed;
    final late = (step - _frame).clamp(0.0, _patience);
    _patience -= late;
    step -= late;
    if (_left) {
      _leave.value = math.min(_leave.value + step, _Beat.leaving);
      if (_leave.value == _Beat.leaving) _finish();
    }
    if (_run.value < _Beat.length && !_done) {
      _run.value = math.min(_run.value + step * _pace, _Beat.length);
      _advance();
    }
  }

  void _advance() {
    final ms = _ms;
    if (!_covered && ms >= _Beat.covered) {
      _covered = true;
      widget.onCovered();
    }
    // By now the new room has been laid out.
    if (!_found && ms >= _Beat.goes + 100) {
      _found = true;
      _to = widget.landing?.call();
    }
    // Without its pictures there is nothing to see here.
    if (ms >= (_scene == null || _skipped ? _Beat.goes : _Beat.leaves)) _go();
  }

  void _go() {
    if (_left) return;
    _left = true;
    widget.onLeaving();
  }

  void _finish() {
    if (_done) return;
    _done = true;
    _ticker.stop();
    widget.onDone();
  }

  /// Leaves for the new interface at once. Before it is there, the old one is
  /// covered first, quickly.
  void _skip() {
    if (_skipped || _left || !_ticker.isActive) return;
    _skipped = true;
    if (_covered) {
      _go();
    } else {
      _pace = math.max(1, (_Beat.goes - _ms) / 240);
    }
  }

  @override
  void dispose() {
    if (_asked) N77Scene.release();
    _ticker.dispose();
    _run.dispose();
    _leave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = N77Style.forBrightness(_brightness);
    final pixel = 1 / MediaQuery.devicePixelRatioOf(context);
    return Semantics(
      button: true,
      label: widget.skipLabel,
      value: widget.caption,
      onTap: _skip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: _skip,
        child: AnimatedBuilder(
          animation: Listenable.merge([_run, _leave]),
          builder: (context, child) => N77Wipe(
            style: style,
            t: _left
                ? _Beat.edge.transform(_leave.value / _Beat.leaving)
                : _Beat.edge.transform((_ms / _Beat.wiped).clamp(0.0, 1.0)),
            away: _left,
            slide: 0,
            child: child!,
          ),
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              painter: _ArrivalPainter(state: this, style: style, pixel: pixel),
            ),
          ),
        ),
      ),
    );
  }
}

class _ArrivalPainter extends CustomPainter {
  _ArrivalPainter({
    required this.state,
    required this.style,
    required this.pixel,
  }) : super(repaint: Listenable.merge([state._run, state._leave]));

  final _N77ArrivalState state;
  final N77Style style;
  final double pixel;

  /// How often an evening burns down before the years are over, for whoever
  /// wants it dark. Three times in a second would be the most that is safe for
  /// everybody; this is less than two.
  static const double _days = 2;

  /// Whoever wants it dark has no days, only evenings that burn down one after
  /// the other. Where it is evening already, the night comes instead.
  static N77Hour _evening(Sun sun) => N77Hour.of(
    Brightness.dark,
    sun.height > -9 && sun.height < 10 && !sun.rising
        ? null
        : const Sun(height: -1, turn: 80),
  );

  /// Whoever wants it light has one day, which grows late while the city grows.
  /// From white to night more than once would be hard on the eye.
  static final N77Hour _late = N77Hour.of(
    Brightness.light,
    const Sun(height: 3, rising: false, turn: 76),
  );

  /// How many seconds of clouds go by while the years do.
  static const double _clouds = 190;

  @override
  void paint(Canvas canvas, Size size) {
    final whole = Offset.zero & size;
    canvas.drawRect(whole, Paint()..color = style.ground);
    final scene = state._scene;
    if (scene == null) return;
    final ms = state._ms, now = state.widget.now;
    final seconds = N77Picture.secondsNow;

    final near = _in.at(ms) * (1 - _out.at(ms));
    final landing = ms < _Beat.draws ? state._from : state._to;
    final frame = _frame(size, landing?.frame ?? R99Room.frameIn(size), near);

    final gone = N77Scene.toBoard(near * _nearest);
    final place = state.widget.place;
    final sun = Sun.over(place ?? Sun.by(now), now);
    final own = N77Hour.of(style.brightness, sun);
    final other = style.isDark ? _evening(sun) : N77Hour.of(Brightness.dark);
    final years = r99Ramp(ms, _Beat.goes, _Beat.stands);
    final passed = _passed(ms, years);
    // By night there is little to see of a room without lamps, so the window
    // gives more until they are on.
    final wide = style.isDark ? 2.6 * (1 - r99Ramp(ms, 3000, 3900)) : 0.0;
    final hour = N77Hour.lerp(
      style.isDark || ms >= _Beat.stands
          ? own
          : N77Hour.lerp(own, _late, r99Ramp(ms, _Beat.goes, 1500)),
      other,
      passed,
    ).facing(own.from, window: 1 + wide);
    // Some lamps of the street are always on.
    final lit =
        0.34 * r99Ramp(ms, 1500, _Beat.stands) +
        0.66 * r99Ramp(ms, _Beat.stands - 40, _Beat.shines);

    final board = ms <= _Beat.tells - 60
        ? 1 + 0.3 * r99Ramp(ms, _Beat.stands, _Beat.stands + 300)
        : _board.at(math.min(ms, _Beat.tells + 130));
    final rise = ((ms - _Beat.rises) / N77Room.rise.inMilliseconds * 1.6).clamp(
      0.0,
      1.0,
    );
    scene.paint(
      canvas,
      frame,
      whole,
      gaze: Offset.zero,
      // The first that is seen of the years are the clouds. At the end it is
      // as late as in the room below.
      seconds: seconds - _clouds * (1 - r99Ramp(ms, 0, 2000)),
      hour: hour,
      light: _light(ms, years, passed, hour, sun, seconds, 1 - near),
      time: now,
      holo: N77Picture.light(rise),
      lamp: ms <= _Beat.lamps ? 0 : _lamps.at(math.min(ms, _Beat.lamps + 420)),
      grown: (_grown(0, ms), _grown(1, ms), _grown(2, ms), _grown(3, ms)),
      lit: lit,
      year: ms < _Beat.tells ? _year(ms) : null,
      board: board,
      gone: gone,
      aside: (landing?.aside ?? Offset.zero) * (1 - near),
    );
    final hologram = state._hologram;
    if (hologram != null && rise > 0) {
      N77Picture.thing(
        canvas,
        N77Scene.nearer(frame, gone),
        hologram: hologram,
        style: style,
        from: landing?.thing ?? 0,
        share: rise - 1,
        rise: rise,
        gaze: Offset.zero,
        seconds: seconds,
        day: hour.day,
        pixel: pixel,
      );
    }
    N77Picture.ends(canvas, N77Scene.all(frame), whole, style.ground);
  }

  /// How far it is from the hour it is to the other one. The last year ends at
  /// night, when a city can show its lamps; who wants it light sees the morning
  /// come on the way back.
  double _passed(double ms, double years) {
    if (style.isDark) return (1 - math.cos(2 * math.pi * _days * years)) / 2;
    if (ms >= _Beat.stands) return 1 - r99Ramp(ms, _Beat.breaks, _Beat.lamps);
    return r99Ramp(ms, 1800, 2400);
  }

  /// What throws light into the room, and from where: the sun, which goes over
  /// the floor with every day, or by night what is on its way outside.
  (N77Tone, N77Tone) _light(
    double ms,
    double years,
    double passed,
    N77Hour hour,
    Sun? sun,
    double seconds,
    double room,
  ) {
    final round = style.isDark ? 360 * _days * years : 76 * years;
    final light = style.isDark ? passed : 1 - passed;
    if (light > 0.5) {
      final noon = style.isDark ? 180.0 : (sun?.turn ?? 38).clamp(-60.0, 60.0);
      final turn = (noon + round + 180) % 360 - 180;
      final from = ms <= _Beat.goes || ms >= _Beat.breaks
          ? hour.from
          : N77Hour.way(
              4 + 40 * math.max(0, math.cos(turn * math.pi / 180)).toDouble(),
              turn,
            );
      final k = style.isDark
          // At the window there is nothing left of the floor it falls on.
          ? r99Ramp(light, 0.5, 0.9) * 0.6 * room
          : r99Ramp(light, 0.5, 0.8) * room;
      final (r, g, b) = style.isDark ? const (0.42, 0.2, 0.09) : hour.sun;
      return ((r * k, g * k, b * k), from);
    }
    // The edge that has uncovered the room goes on over its floor.
    final after = r99Ramp(ms, 3700, 4400);
    final own = N77Scene.passing(seconds);
    if (after > 0) {
      final (r, g, b) = own.$1;
      return ((r * after, g * after, b * after), own.$2);
    }
    final k = r99Ramp(light, 0.5, 0.2) * (1 - r99Ramp(ms, 3000, 3700)) * 0.75;
    final turn = -75 + 60 * r99Ramp(ms, 300, 1500) + 60 * (years * _days % 1);
    return ((0.05 * k, 0.32 * k, 0.42 * k), N77Hour.way(8, turn));
  }

  /// How far the eye goes into the room, in metres.
  static const double _nearest = 4.6;

  static double _grown(int row, double ms) {
    final track = _towers[row];
    if (ms <= track.knots.first.$1) return track.knots.first.$2;
    if (ms >= track.knots.last.$1) return 1;
    return track.at(ms);
  }

  int _year(double ms) {
    final from = state.widget.year ?? state.widget.now.year;
    final way = N77Arrival.targetYear - from;
    // The last years come one by one.
    final done = R99Track([
      (_Beat.runs, 0, 0),
      (1780, 0.6, 1.25),
      (_Beat.stands, 1, 0.02),
    ]).at(ms.clamp(_Beat.runs, _Beat.stands));
    return from + (way * done).floor().clamp(0, way);
  }

  /// Where the picture lies when the eye is [near] the window: in the end the
  /// board is before the eye, and as wide as can be read.
  static Rect _frame(Size size, Rect room, double near) {
    if (near <= 0) return room;
    const board = N77Scene.board;
    final wide = math.min(size.width * 0.6, size.height * 0.46);
    final close = math.max(wide / N77Scene.boardWidth, room.width);
    // Equal steps look equal when each is the same part of the size.
    final width = room.width * math.pow(close / room.width, near);
    final height = width * room.height / room.width;
    final way = close == room.width
        ? near
        : (width - room.width) / (close - room.width);
    final at = Offset.lerp(
      room.topLeft + Offset(room.width * board.dx, room.height * board.dy),
      Offset(
        size.width / 2,
        math.min(
          size.height * 0.42,
          close * room.height / room.width * board.dy,
        ),
      ),
      way,
    )!;
    return Rect.fromLTWH(
      at.dx - width * board.dx,
      at.dy - height * board.dy,
      width,
      height,
    );
  }

  @override
  bool shouldRepaint(_ArrivalPainter oldDelegate) =>
      oldDelegate.style != style || oldDelegate.pixel != pixel;
}
