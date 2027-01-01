import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:studyking/core/theme/n77_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/utils/countdown.dart';
import 'package:studyking/core/utils/sun.dart';
import 'package:studyking/core/widgets/n77/n77_hologram.dart';
import 'package:studyking/core/widgets/n77/n77_hour.dart';
import 'package:studyking/core/widgets/n77/n77_picture.dart';
import 'package:studyking/core/widgets/n77/n77_scene.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/r99/r99_conductor.dart';
import 'package:studyking/core/widgets/r99/r99_gaze.dart';
import 'package:studyking/core/widgets/r99/r99_minutes.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/r99/r99_surroundings.dart';

/// The room behind the main tabs of the 2077 interface.
///
/// It is the study room of 1999 with the same camera and the same five things,
/// seventy-eight years later: the plinth has become a projector, the things on
/// it lines of light, and a city has grown over the town outside. The tower
/// still tells the time of the device, and the sun outside is still the one
/// over the reader.
///
/// When another tab is opened, every line of the old thing goes to its place in
/// the new one.
class N77Room extends StatefulWidget {
  const N77Room({
    super.key,
    required this.style,
    required this.thing,
    this.page = R99Page.cover,
    this.railWidth = 0,
    this.remaining,
    this.sunk,
    this.pose,
    this.stand,
    this.foot,
    this.clock = DateTime.now,
  });

  final N77Style style;

  /// What the projector shows, by the number of its tab.
  final int thing;
  final R99Page page;

  /// Width of the navigation beside the page.
  final double railWidth;

  /// What is left of the session that runs, if one does. It is a ring of light
  /// on the projector.
  final Countdown? remaining;

  /// How far the cover is scrolled over the room, which goes dark behind it.
  final ValueListenable<double>? sunk;

  /// Is told how the thing stands, for those who point at it.
  final ValueNotifier<({Offset gaze, double turn})>? pose;

  /// Is told where the room stands, for the pages that move with it.
  final ValueNotifier<N77Stand?>? stand;

  /// Says where the sheet can end, if the page on it is a short one.
  final ValueListenable<double?>? foot;
  final DateTime Function() clock;

  /// How long one thing takes to become the next, and to rise when the
  /// projector is switched on.
  static const Duration change = Duration(milliseconds: 680),
      rise = Duration(milliseconds: 1150);

  /// How far round the projector the camera goes for a [page], in metres to the
  /// left and down: beside a sheet there is only a narrow part of the window to
  /// be seen, and the street and the tower with the time are to be in it.
  static Offset aside(
    Size size, {
    required R99Page page,
    double railWidth = 0,
  }) => page == R99Page.cover
      // On a phone the tower would stand at the edge of the screen.
      ? (R99Room.fills(size) ? Offset.zero : const Offset(0.4, 0))
      : R99Room.asideIn(size, railWidth) > 0
      ? const Offset(2.0, 0)
      // So far down that the bar of the window is above the time.
      : const Offset(0.95, 0.6);

  @override
  State<N77Room> createState() => _N77RoomState();
}

class _N77RoomState extends State<N77Room> with TickerProviderStateMixin {
  /// A camera with some weight, and a sheet that is there before it.
  static final SpringDescription _pan = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 640),
  );
  static final SpringDescription _slide =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 380),
      );
  static const Tolerance _near = Tolerance(distance: 5e-4, velocity: 0.01);

  late final AnimationController _camera = _controller(),
      _sheet = _controller();

  /// The lower edge of the sheet on its way to where the page ends.
  late final AnimationController _fold = AnimationController(
    vsync: this,
    value: 1,
  );
  double? _foldFrom, _foldTo;
  Size _size = Size.zero;

  /// Where the sheet ends now.
  double get _end {
    final whole = N77SheetEdge.whole(_size);
    return lerpDouble(_foldFrom ?? whole, _foldTo ?? whole, _fold.value)!;
  }

  void _refold() {
    final to = widget.foot?.value;
    if (to == _foldTo) return;
    final from = _end;
    _foldFrom = from;
    _foldTo = to;
    if (_still || _sheet.value == 0) {
      _fold.value = 1;
      return;
    }
    // There is paper before there are words on it, and it goes after them.
    final longer = to == null || to > from;
    _fold
      ..value = 0
      ..animateTo(
        1,
        duration: Duration(milliseconds: longer ? 240 : 560),
        curve: longer
            ? N77Motion.curve
            : const Interval(0.45, 1, curve: N77Motion.curve),
      );
  }

  /// The change from [_from] to [_to], and the way out of the projector.
  late final AnimationController _change = AnimationController(
    vsync: this,
    duration: N77Room.change,
  )..addStatusListener(_changed);
  late final AnimationController _rise = AnimationController(
    vsync: this,
    duration: N77Room.rise,
  );
  late int _from = widget.thing;
  int? _to;

  /// The light comes on when the pictures are there.
  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  /// From the light of one hour to that of another.
  late final AnimationController _dusk = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    value: 1,
  );
  N77Hour? _hourFrom, _hourTo;

  late final AnimationController _depth = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );

  late final R99Gaze _gaze = R99Gaze(this);
  late final Ticker _life = createTicker(_tick);
  final ValueNotifier<double> _seconds = ValueNotifier(0);

  N77Scene? _scene;
  N77Hologram? _hologram;
  bool _asked = false;

  /// True while the way into the interface lies over the room.
  ValueListenable<bool>? _hidden;
  bool get _seen => !(_hidden?.value ?? false);

  bool _still = false;

  AnimationController _controller() => AnimationController(
    vsync: this,
    value: widget.page == R99Page.sheet ? 1 : 0,
  );

  @override
  void initState() {
    super.initState();
    widget.sunk?.addListener(_sink);
    _gaze.addListener(_tell);
    _seconds.addListener(_tell);
    _camera.addListener(_place);
    _sheet.addListener(_place);
    _fold.addListener(_place);
    widget.foot?.addListener(_refold);
    _foldTo = widget.foot?.value;
  }

  void _tell() => widget.pose?.value = (
    gaze: _gaze.eye,
    turn: N77Picture.turnAt(_seconds.value),
  );

  /// Where the picture lies for a cover and for a sheet.
  Rect _wide = Rect.zero, _close = Rect.zero;

  void _place() {
    final stand = widget.stand;
    if (stand == null) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _place();
      });
      return;
    }
    stand.value = (
      camera: _camera.value,
      sheet: _sheet.value,
      end: _end,
      frame: Rect.lerp(_wide, _close, _camera.value)!,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final hidden = R99Surroundings.maybeOf(context)?.hidden;
    if (hidden != _hidden) {
      _hidden?.removeListener(_uncover);
      _hidden = hidden?..addListener(_uncover);
    }
    if (!_asked) {
      _asked = true;
      unawaited(_load());
    }
    _still = MediaQuery.disableAnimationsOf(context);
    _live();
  }

  Future<void> _load() async {
    final bundle = DefaultAssetBundle.of(context);
    final (scene, hologram) = await (
      N77Scene.take(bundle),
      N77Hologram.open(bundle),
    ).wait;
    if (!mounted) return;
    setState(() {
      _scene = scene;
      _hologram = hologram;
    });
    if (_still || !_seen) {
      _open.value = _rise.value = 1;
    } else {
      unawaited(_open.forward());
      unawaited(_rise.forward());
    }
    _live();
  }

  /// The way into the interface ends in the room as it is, with the thing on
  /// the projector.
  void _uncover() {
    setState(() {});
    _live();
  }

  /// The city moves as long as somebody can see it.
  void _live() {
    final lives = !_still && _scene != null && _seen && _visible;
    if (lives == _life.isActive) return;
    if (lives) {
      unawaited(_life.start());
    } else {
      _life.stop();
    }
  }

  bool _visible = true;

  void _tick(Duration elapsed) {
    final now = N77Picture.secondsNow;
    // Whatever is far away and slow does not need every frame.
    if ((now - _seconds.value).abs() < 0.03) return;
    _seconds.value = now;
  }

  void _sink() {
    final deep = ((widget.sunk?.value ?? 0) / 200).clamp(0.0, 1.0);
    if (deep == _depth.value) return;
    if (_still) {
      _depth.value = deep;
    } else {
      _depth.animateTo(deep, curve: Curves.easeOut);
    }
  }

  @override
  void didUpdateWidget(N77Room oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sunk != widget.sunk) {
      oldWidget.sunk?.removeListener(_sink);
      widget.sunk?.addListener(_sink);
      _sink();
    }
    if (oldWidget.foot != widget.foot) {
      oldWidget.foot?.removeListener(_refold);
      widget.foot?.addListener(_refold);
      _refold();
    }
    if (oldWidget.thing != widget.thing) {
      if (_still || _hologram == null) {
        _from = widget.thing;
        _to = null;
        _change.value = 0;
      } else {
        R99Conductor.wait(context, _become);
      }
    }
    if (oldWidget.page != widget.page) {
      if (_still) {
        _camera.value = _sheet.value = _goal;
      } else {
        R99Conductor.wait(context, _go);
      }
    }
  }

  void _become() {
    final hologram = _hologram;
    if (!mounted || hologram == null || (_to ?? _from) == widget.thing) return;
    // Given up halfway: go on from what is there now.
    if (_to != null || _rise.isAnimating) _from = hologram.keep();
    _rise.value = 1;
    _to = widget.thing;
    unawaited(_change.forward(from: 0));
  }

  void _changed(AnimationStatus status) {
    if (!status.isCompleted) return;
    _from = _to ?? _from;
    _to = null;
    _change.value = 0;
  }

  double get _goal => widget.page == R99Page.sheet ? 1 : 0;

  void _go() {
    if (!mounted) return;
    final goal = _goal;
    if (_camera.value == goal && _sheet.value == goal) return;
    _pull(_camera, _pan, goal);
    _pull(_sheet, _slide, goal);
  }

  static void _pull(
    AnimationController controller,
    SpringDescription spring,
    double goal,
  ) => controller.animateWith(
    SpringSimulation(
      spring,
      controller.value,
      goal,
      controller.velocity,
      tolerance: _near,
      snapToEnd: true,
    ),
  );

  N77Hour get _hour {
    final to = _hourTo!;
    final from = _hourFrom;
    return from == null
        ? to
        : N77Hour.lerp(from, to, Curves.easeInOut.transform(_dusk.value));
  }

  /// Turns the sky to what it is [now].
  void _look(DateTime now) {
    final place = R99Surroundings.maybeOf(context)?.place;
    final hour = N77Hour.of(
      widget.style.brightness,
      Sun.over(place ?? Sun.by(now), now),
    );
    if (hour == _hourTo) return;
    if (_hourTo == null || _still) {
      _hourFrom = null;
      _hourTo = hour;
      _dusk.value = 1;
      return;
    }
    _hourFrom = _hour;
    _hourTo = hour;
    _dusk.value = 0;
    unawaited(_dusk.forward());
  }

  @override
  void dispose() {
    widget.sunk?.removeListener(_sink);
    widget.foot?.removeListener(_refold);
    _hidden?.removeListener(_uncover);
    _life.dispose();
    for (final controller in [
      _camera,
      _sheet,
      _fold,
      _change,
      _rise,
      _open,
      _dusk,
      _depth,
    ]) {
      controller.dispose();
    }
    _gaze.dispose();
    _seconds.dispose();
    if (_asked) N77Scene.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final N77Room(:style, :page, :railWidth, :remaining) = widget;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final inset = MediaQuery.paddingOf(context).top;
    final pixel = 1 / MediaQuery.devicePixelRatioOf(context);
    return R99Eyes(
      gaze: _gaze,
      lit: _scene != null && _seen,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: R99Minutes(
            clock: widget.clock,
            builder: (context, now) => LayoutBuilder(
              builder: (context, constraints) {
                _look(now);
                final size = _size = constraints.biggest;
                _wide = R99Room.frameIn(size);
                _close = R99Room.frameIn(
                  size,
                  page: R99Page.sheet,
                  railWidth: railWidth,
                  inset: inset,
                  typing: typing,
                );
                _place();
                final aside = R99Room.asideIn(size, railWidth);
                final band = R99Room.bandIn(size, railWidth, typing: typing);
                final seen = page == R99Page.cover || aside > 0 || band > 0;
                if (seen != _visible) {
                  _visible = seen;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _live();
                  });
                }
                return CustomPaint(
                  size: size,
                  painter: _RoomPainter(
                    room: this,
                    style: style,
                    now: now,
                    pixel: pixel,
                    fills: R99Room.fills(size),
                    wide: _wide,
                    close: _close,
                    before: N77Room.aside(size, page: R99Page.cover),
                    round: N77Room.aside(
                      size,
                      page: R99Page.sheet,
                      railWidth: railWidth,
                    ),
                    rail: railWidth,
                    aside: aside,
                    band: band == 0 ? 0 : band + inset,
                    bar: inset,
                    remaining: remaining,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _RoomPainter extends CustomPainter {
  _RoomPainter({
    required this.room,
    required this.style,
    required this.now,
    required this.pixel,
    required this.fills,
    required this.wide,
    required this.close,
    required this.before,
    required this.round,
    required this.rail,
    required this.aside,
    required this.band,
    required this.bar,
    required this.remaining,
  }) : super(
         repaint: Listenable.merge([
           room._camera,
           room._sheet,
           room._fold,
           room._change,
           room._rise,
           room._open,
           room._dusk,
           room._depth,
           room._gaze,
           room._seconds,
           remaining,
         ]),
       );

  final _N77RoomState room;
  final N77Style style;
  final DateTime now;
  final double pixel;
  final bool fills;

  /// Where the picture lies for a cover and for a sheet.
  final Rect wide, close;

  /// How far the camera goes round for a cover and for a sheet.
  final Offset before, round;
  final double rail, aside, band;

  /// Height of the bar of the system at the top.
  final double bar;
  final Countdown? remaining;

  @override
  void paint(Canvas canvas, Size size) {
    final whole = Offset.zero & size;
    canvas
      ..clipRect(whole)
      ..drawRect(whole, Paint()..color = style.ground);
    final scene = room._scene;
    final camera = room._camera.value, sheet = room._sheet.value;
    if (scene != null && room._open.value > 0) {
      final frame = Rect.lerp(wide, close, camera)!;
      final shown = _shown(whole, sheet);
      if (shown.any((part) => !part.isEmpty)) {
        _picture(canvas, scene, frame, shown);
        N77Picture.ends(canvas, N77Scene.all(frame), whole, style.ground);
        _dark(canvas, whole, frame, camera);
      }
    }
    if (sheet > 0) _paper(canvas, whole, sheet);
  }

  /// What of the room is not under the sheet.
  List<Rect> _shown(Rect whole, double sheet) {
    if (sheet < 1) return [whole];
    if (aside == 0) return [Rect.fromLTRB(0, 0, whole.right, band)];
    final beside = rail + aside;
    final low = room._end - N77SheetEdge.jog;
    return [
      Rect.fromLTRB(0, 0, beside, whole.bottom),
      if (low < whole.bottom)
        Rect.fromLTRB(beside, low, whole.right, whole.bottom),
    ];
  }

  void _picture(Canvas canvas, N77Scene scene, Rect frame, List<Rect> shown) {
    final seconds = room._seconds.value, gaze = room._gaze.eye;
    final hour = room._hour;
    final rise = room._rise.value;
    for (final part in shown) {
      scene.paint(
        canvas,
        frame,
        part,
        gaze: gaze,
        seconds: seconds,
        hour: hour,
        time: now,
        holo: N77Picture.light(rise),
        aside: Offset.lerp(before, round, room._camera.value)!,
      );
    }
    final all = shown.reduce((all, one) => all.expandToInclude(one));
    final hologram = room._hologram;
    if (hologram != null) {
      final change = Curves.easeInOut.transform(room._change.value);
      canvas
        ..save()
        ..clipRect(all);
      N77Picture.thing(
        canvas,
        frame,
        hologram: hologram,
        style: style,
        from: room._from,
        to: room._to,
        share: rise < 1 ? rise - 1 : change,
        rise: rise,
        gaze: gaze,
        seconds: seconds,
        day: hour.day,
        pixel: pixel,
      );
      _ring(canvas, frame, gaze, hour.day);
      canvas.restore();
    }
    final dim = 1 - room._open.value;
    if (dim > 0) {
      canvas.drawRect(
        all,
        Paint()..color = style.ground.withValues(alpha: dim),
      );
    }
  }

  /// What is left of the session, around the lens.
  void _ring(Canvas canvas, Rect frame, Offset gaze, double day) {
    final remaining = this.remaining;
    if (remaining?.value == null) return;
    Path arc(double from, double to) {
      final path = Path();
      const parts = 90;
      for (var i = 0; i <= parts; i++) {
        final angle = (from + (to - from) * i / parts) * 2 * math.pi;
        final at = N77Hologram.project(
          (0.37 * math.sin(angle), -0.068, 0.37 * math.cos(angle)),
          frame,
          gaze,
        );
        i == 0 ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
      }
      return path;
    }

    final width = math.max(2.0, frame.height / 260);
    Paint light(double alpha, [double by = 1]) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width * by
      ..color = style.signal.withValues(alpha: alpha);
    canvas.drawPath(arc(0, 1), light(0.22));
    final left = remaining!.share;
    if (left <= 0) return;
    if (day < 0.5) {
      canvas.drawPath(arc(0, left), light(0.25, 3.2));
    }
    canvas.drawPath(arc(0, left), light(remaining.resting ? 0.6 : 1, 1.4));
  }

  /// What lies between the room and the words on it.
  void _dark(Canvas canvas, Rect whole, Rect frame, double camera) {
    // It is there before the words are, when they come back.
    final open = math.min(1.0, (1 - camera) * 2.2);
    if (open > 0 && fills) {
      canvas.drawRect(
        whole,
        Paint()
          ..shader = LinearGradient(
            colors: [
              style.ground.withValues(alpha: 0.62 * open),
              style.ground.withValues(alpha: 0.42 * open),
              style.ground.withValues(alpha: 0),
            ],
            stops: const [0, 0.24, 0.42],
          ).createShader(whole),
      );
    }
    if (open > 0 && !fills) {
      // The title of the page lies on the window.
      final top = Rect.fromLTRB(0, 0, whole.right, bar + 64);
      canvas.drawRect(
        top,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              style.ground.withValues(alpha: 0.78 * open),
              style.ground.withValues(alpha: 0.6 * open),
              style.ground.withValues(alpha: 0),
            ],
            stops: const [0, 0.5, 1],
          ).createShader(top),
      );
    }
    if (rail > 0) {
      // The navigation stands on glass, so that it can be read on any wall.
      canvas
        ..drawRect(
          Rect.fromLTRB(0, 0, rail, whole.bottom),
          Paint()
            ..color = style.ground.withValues(alpha: style.isDark ? 0.56 : 0.8),
        )
        ..drawRect(
          Rect.fromLTRB(rail - 1, 0, rail, whole.bottom),
          Paint()..color = style.lineStrong.withValues(alpha: 0.36),
        );
    }
    final deep = room._depth.value * open;
    if (deep > 0) {
      canvas.drawRect(
        whole,
        Paint()..color = style.ground.withValues(alpha: 0.84 * deep),
      );
    }
  }

  /// The sheet has a hard edge that steps aside once, at 45 degrees, and a line
  /// of light where it does.
  void _paper(Canvas canvas, Rect whole, double t) {
    final off = N77SheetEdge.off(
      whole.size,
      rail: rail,
      aside: aside,
      band: band,
      t: t,
    );
    final beside = aside > 0 ? rail + aside : 0.0;
    final end = room._end;
    final line = N77SheetEdge.line(
      whole.size,
      aside: beside,
      band: band,
      end: end,
    );
    canvas
      ..save()
      ..translate(off.dx, off.dy);
    // By day it stands before the room in the same light as everything else.
    if (aside > 0 && !style.isDark) {
      canvas.drawPath(
        Path()..addPolygon([for (final at in line) at.translate(-5, 8)], false),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 26
          ..color = style.text.withValues(alpha: 0.26)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 11),
      );
    }
    canvas
      ..drawPath(
        N77SheetEdge.cover(whole.size, aside: beside, band: band, end: end),
        Paint()..color = style.ground,
      )
      ..drawPath(
        Path()..addPolygon(line, false),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = style.lineStrong,
      )
      ..drawPath(
        Path()..addPolygon([
          line[1].translate(aside > 0 ? 0 : -34, aside > 0 ? -34 : 0),
          line[1],
          line[2],
        ], false),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = style.signal,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_RoomPainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.now != now ||
      oldDelegate.pixel != pixel ||
      oldDelegate.fills != fills ||
      oldDelegate.wide != wide ||
      oldDelegate.close != close ||
      oldDelegate.rail != rail ||
      oldDelegate.aside != aside ||
      oldDelegate.band != band ||
      oldDelegate.bar != bar ||
      oldDelegate.remaining != remaining;
}

/// The plain ground of a page that lies over everything.
class N77Ground extends StatelessWidget {
  const N77Ground({super.key, required this.style});

  final N77Style style;

  @override
  Widget build(BuildContext context) =>
      IgnorePointer(child: ColoredBox(color: style.ground));
}

/// The part of the dashboard that slides over the room, with the same step in
/// its edge as a sheet beside the room.
class N77Sheet extends StatelessWidget {
  const N77Sheet({super.key, required this.style, required this.child});

  final N77Style style;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(color: style.ground, shape: _SheetEdge(style)),
    child: child,
  );
}

class _SheetEdge extends ShapeBorder {
  const _SheetEdge(this.style);

  final N77Style style;
  static const double _step = 20;

  static List<Offset> _line(Rect rect) {
    final bend = rect.left + rect.width * 0.34;
    return [
      rect.topLeft,
      Offset(bend, rect.top),
      Offset(bend + _step, rect.top + _step),
      Offset(rect.right, rect.top + _step),
    ];
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()
        ..addPolygon([..._line(rect), rect.bottomRight, rect.bottomLeft], true);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final line = _line(rect);
    canvas
      ..drawPath(
        Path()..addPolygon(line, false),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = style.lineStrong,
      )
      ..drawPath(
        Path()
          ..addPolygon([line[1].translate(-40, 0), line[1], line[2]], false),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = style.signal,
      );
  }

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) => other is _SheetEdge && other.style == style;

  @override
  int get hashCode => style.hashCode;
}

/// A label on the glass of the room: dark, so that it can be read over any part
/// of the city.
class N77Plate extends StatelessWidget {
  const N77Plate({
    super.key,
    required this.style,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(14, 9, 18, 10),
    this.cuts = const N77Cuts.across(10),
  });

  final N77Style style;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final N77Cuts cuts;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: style.panel.withValues(alpha: 0.9),
      shape: N77CutBorder(
        side: BorderSide(color: style.lineStrong),
        cuts: cuts,
      ),
    ),
    child: Padding(padding: padding, child: child),
  );
}
