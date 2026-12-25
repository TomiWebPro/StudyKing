import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';
import 'package:studyking/core/widgets/r99/r99_pane.dart';
import 'package:studyking/core/widgets/r99/r99_rain.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/r99/r99_tower.dart';
import 'package:studyking/core/widgets/r99/r99_track.dart';

/// Where the room of the new interface stands on the screen: the frame of its
/// plate, and from where on the page covers it, on its right side or below.
typedef R99Landing = ({Rect frame, double? beside, double? below});

/// When things happen, in milliseconds.
///
/// Each one is the cause of the next: the rain stops and time with it, the
/// hand ticks back, the rain follows it up, the year falls into place, and the
/// camera draws back into the room where the lamp goes on.
abstract final class _Beat {
  static const double length = 5200;

  /// From here on nothing of the old interface can be seen.
  static const double hidden = 1010;

  /// Everything stands still from here until [tick], so the interface changes
  /// now: the long frame it takes cannot be noticed.
  static const double covered = 1200;
  static const double tick = 1520;
  static const double turn = 1700;
  static const double arrives = 3380;
  static const double draws = 3660;

  /// The ground of the page comes over the room, and lies.
  static const double sheet = 4280;
  static const double ground = 4860;

  /// The room is where it will stay, and gives way to the real one.
  static const double lands = 4760;

  /// The same if there is no picture of the room to land in.
  static const double fades = 4250;
}

/// The way of the hands and of the year, from 0 to 1. The [last] year is a
/// step of its own: it hangs for a moment and drops into its notch, with [drop]
/// for its speed.
R99Track _count(double last, double drop) => R99Track([
  (_Beat.turn, _minute, 0),
  (2140, 0.27, 1.32),
  (2990, 1 - last, 0.055),
  (_Beat.arrives, 1, drop),
]);

/// One minute of the twelve hours that the hands go back.
const double _minute = 1 / 720;

/// How far the rain has fallen, in heights of the screen.
const _rainfall = R99Track([
  (0, 0, 1.9),
  (600, 1.14, 1.9),
  (1080, 1.5, 0),
  (_Beat.turn + 40, 1.5, 0),
  (2300, 0.95, -2.1),
  (3000, -0.35, -1.5),
  (3700, -1, -0.6),
]);

/// How far the camera has crept towards the clock. It stops with the rain.
const _creep = R99Track([
  (300, -0.075, 0.12),
  (1080, 0, 0),
  (_Beat.turn, 0, 0),
  (2500, 0.022, 0.03),
  (_Beat.draws, 0.05, 0),
]);

/// How far the camera has drawn back into the room.
const _drawBack = R99Track([
  (_Beat.draws, 0, 0),
  (4120, 0.42, 1.75),
  (4800, 1, 0),
]);

/// The lamp: the wire glows up, sags and takes hold.
const _lamp = R99Track([
  (4180, 0, 0),
  (4330, 0.62, 2.4),
  (4430, 0.6, -0.6),
  (4700, 1, 0),
]);

/// The change into the 1999 interface.
///
/// The old screen sinks behind a wet pane. Outside stands the clock of the
/// tower; the rain stops in the air, and when it begins to rise the hands run
/// back once around while the year goes from now to 1999. Then the camera draws
/// back through the window until the room stands exactly where the new
/// interface has it.
class R99Rewind extends StatefulWidget {
  const R99Rewind({
    super.key,
    required this.now,
    required this.caption,
    required this.skipLabel,
    required this.onCovered,
    required this.onDone,
    this.landing,
  });

  static const Duration length = Duration(milliseconds: 5200);
  static const int targetYear = 1999;

  final DateTime now;

  /// What happens, for those who cannot see it.
  final String caption;
  final String skipLabel;

  /// Called once, while nothing behind can be seen.
  final VoidCallback onCovered;
  final VoidCallback onDone;

  /// Asked once, after the interface has changed. Null where its room is out of
  /// sight.
  final R99Landing? Function()? landing;

  @override
  State<R99Rewind> createState() => _R99RewindState();
}

class _R99RewindState extends State<R99Rewind> with TickerProviderStateMixin {
  static final Logger _logger = const Logger('R99Rewind');

  late final AnimationController _controller =
      AnimationController(vsync: this, duration: R99Rewind.length)
        ..addListener(_advance)
        ..addStatusListener((status) {
          // It also completes where a hurried start ends.
          if (status.isCompleted && _controller.value == 1) _finish();
        });

  /// Runs when somebody does not want to wait: the picture of the moment
  /// dissolves.
  late final AnimationController _leaving =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 620),
      )..addStatusListener((status) {
        if (status.isCompleted) _finish();
      });

  late final Listenable _repaint = Listenable.merge([_controller, _leaving]);

  late Brightness _brightness;
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    (info, _) {
      _plate?.dispose();
      _plate = info;
    },
    onError: (error, stack) =>
        _logger.w('Could not load the room', error, stack),
  );
  ImageInfo? _plate;

  _Set? _set;
  bool _started = false;
  bool _covered = false;
  bool _skipped = false;
  bool _done = false;

  /// Whether the camera draws back. Decided once, because a picture that comes
  /// too late must not drop into the middle of it.
  bool? _draws;
  R99Landing? _landing;

  double get _ms => _controller.value * _Beat.length;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _brightness = Theme.of(context).brightness;
    _stream = AssetImage(
      R99Plate.home.asset(_brightness),
    ).resolve(createLocalImageConfiguration(context))..addListener(_listener);
    _controller.forward();
  }

  void _advance() {
    final ms = _ms;
    if (!_covered && ms >= _Beat.covered) {
      _covered = true;
      widget.onCovered();
      _announceCovered();
    }
    if (_draws == null && ms >= _Beat.draws) {
      _draws = _plate != null;
      _landing = widget.landing?.call();
    }
  }

  /// The interface has changed where it cannot be seen: says so, because a
  /// reader would otherwise be swapped without a word.
  void _announceCovered() {
    if (!mounted) return;
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        widget.caption,
        Directionality.of(context),
      ),
    );
  }

  void _finish() {
    if (_done) return;
    _done = true;
    widget.onDone();
  }

  /// Leaves for the new interface at once. Before it is there, the old one is
  /// covered first, quickly.
  void _skip() {
    if (_skipped || _ms >= _Beat.fades) return;
    _skipped = true;
    if (_covered) {
      _leaving.forward();
      return;
    }
    unawaited(
      _controller
          .animateTo(
            (_Beat.covered + 1) / _Beat.length,
            duration: const Duration(milliseconds: 170),
            curve: Curves.easeOut,
          )
          .whenComplete(() {
            if (mounted) unawaited(_leaving.forward());
          }),
    );
  }

  /// How much is left of the picture.
  double get _presence {
    final from = _draws ?? false ? _Beat.lands : _Beat.fades;
    // The new interface takes a moment to be built.
    final left = 1 - r99Ramp(_leaving.value, 0.24, 1);
    return left * (1 - r99Ramp(_ms, from, _Beat.length));
  }

  _Set _setFor(Size size, double pixelRatio) {
    final old = _set;
    if (old != null && old.size == size) return old;
    old?.dispose();
    return _set = _Set(
      size: size,
      pixelRatio: pixelRatio,
      brightness: _brightness,
      now: widget.now,
    );
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _plate?.dispose();
    _controller.dispose();
    _leaving.dispose();
    _set?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    return BlockSemantics(
      child: FocusableActionDetector(
        autofocus: true,
        // Enter and space do what a tap does, so the rewind can be left
        // without a pointer.
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (intent) {
              _skip();
              return null;
            },
          ),
        },
        child: Semantics(
          button: true,
          label: widget.skipLabel,
          value: widget.caption,
          onTap: _skip,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: _skip,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // The eye lets go of the page before the page is gone.
                AnimatedBuilder(
                  animation: _controller,
                  builder: (context, child) {
                    final sigma = 15 * r99Ramp(_ms, 60, 720);
                    return sigma < 0.2 || _ms >= _Beat.hidden
                        ? const SizedBox.shrink()
                        : BackdropFilter(
                            filter: ui.ImageFilter.blur(
                              sigmaX: sigma,
                              sigmaY: sigma,
                              tileMode: TileMode.mirror,
                            ),
                            child: const SizedBox.expand(),
                          );
                  },
                ),
                RepaintBoundary(
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _RewindPainter(
                      state: this,
                      pixelRatio: pixelRatio,
                      repaint: _repaint,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Parts of the plate. The same numbers as `_Anchor` in `r99_room.dart`, where
/// they come from the renderer; change both together.
abstract final class _Plate {
  static const clock = Offset(0.72398, 0.28919);
  static const clockRadius = 0.0103;
  static const window = Rect.fromLTRB(0.6042, 0.0759, 0.7710, 0.4676);
  static const spring = 0.2267;
  static const mullion = (0.6850, 0.6908);
  static const bars = [(0.2218, 0.2300), (0.3080, 0.3143), (0.3960, 0.4022)];

  /// The middle of the pane in which the clock stands.
  static const pane = Offset(0.7309, 0.269);

  /// The glass between the bars, and everything else.
  static final Path panes = _panes();
  static final Path room = Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(const Rect.fromLTRB(0, 0, 1, 1))
    ..addPath(panes, Offset.zero);

  static Path _panes() {
    final glass = Path()
      ..moveTo(window.left, window.bottom)
      ..lineTo(window.left, spring)
      ..arcToPoint(
        Offset(window.right, spring),
        radius: Radius.elliptical(window.width / 2, spring - window.top),
      )
      ..lineTo(window.right, window.bottom)
      ..close();
    final cross = Path()..addRect(Rect.fromLTRB(mullion.$1, 0, mullion.$2, 1));
    for (final (from, to) in bars) {
      cross.addRect(Rect.fromLTRB(0, from, 1, to));
    }
    return Path.combine(PathOperation.difference, glass, cross);
  }
}

/// What is built once for a screen: the clock, the pane, and the numbers.
class _Set {
  _Set({
    required this.size,
    required double pixelRatio,
    required this.brightness,
    required DateTime now,
  }) : style = R99Style.forBrightness(brightness),
       // As large as the screen lets a whole dial be.
       reach = math.min(size.height * 0.355, size.width * 0.47),
       clock = Offset(size.width / 2, size.height * 0.46),
       year = now.year.toDouble(),
       hours = DialTime.of(now).minute {
    tower = R99Tower(
      brightness: brightness,
      time: DialTime.of(now),
      pixels: reach * pixelRatio,
    );
    pane = R99Pane(brightness: brightness, size: size);
    // The last step is one year, or a small part of a short way.
    final last = 1 / math.max(12, (year - R99Rewind.targetYear).abs());
    yearCount = _count(last, 2.1 * last);
    handCount = _count(last, 0.021);
  }

  final Size size;
  final Brightness brightness;
  final R99Style style;

  /// Radius and middle of the dial up close.
  final double reach;
  final Offset clock;

  /// The year now, and the time on the dial, in hours.
  final double year, hours;

  late final R99Tower tower;
  late final R99Pane pane;
  late final R99Track yearCount, handCount;

  /// The rain in the window of the room, which the room has as well.
  final RainField rain = RainField(density: 0.5);

  bool get night => brightness == Brightness.dark;

  void dispose() {
    tower.dispose();
    pane.dispose();
  }
}

/// Where the camera stands.
class _Camera {
  _Camera(_Set set, double ms, {required bool draws, R99Landing? landing}) {
    final size = set.size;
    final frame = landing?.frame ?? R99Room.frameIn(size);
    final last = frame.width * _Plate.clockRadius;
    final end = Offset(
      frame.left + frame.width * _Plate.clock.dx,
      frame.top + frame.height * _Plate.clock.dy,
    );
    back = draws ? _drawBack.at(ms).clamp(0.0, 1.0) : 0.0;
    // Equal steps look equal when each is the same part of the size.
    final near = set.reach * math.exp(_creep.at(ms) * (1 - back));
    reach = near * math.pow(last / near, back);
    final way = near == last ? 0.0 : (reach - last) / (near - last);
    clock = Offset.lerp(end, set.clock, way)!;
    plate = _frame(clock, frame.width / frame.height);

    // Up close the camera stands right at the glass, in the middle of a pane, so
    // no bar is in the picture. They come in from all sides when it steps back.
    meets = size.height * 0.135;
    final under = set.reach <= meets
        ? 0.0
        : (math.log(reach / meets) / math.log(set.reach / meets)).clamp(
            0.0,
            1.0,
          );
    final close = under * under * (3 - 2 * under);
    final width = plate.width * (1 + close * 0.5);
    final height = plate.height * (1 + close * 0.5);
    const pane = _Plate.pane;
    final middle = Offset.lerp(
      plate.topLeft + Offset(plate.width * pane.dx, plate.height * pane.dy),
      size.center(Offset.zero),
      close,
    )!;
    window = Rect.fromLTWH(
      middle.dx - width * pane.dx,
      middle.dy - height * pane.dy,
      width,
      height,
    );
  }

  Rect _frame(Offset clock, double ratio) {
    final width = reach / _Plate.clockRadius, height = width / ratio;
    return Rect.fromLTWH(
      clock.dx - width * _Plate.clock.dx,
      clock.dy - height * _Plate.clock.dy,
      width,
      height,
    );
  }

  /// From 0 up close to 1 in the room.
  late final double back;

  /// Radius and middle of the dial on the screen.
  late final double reach;
  late final Offset clock;

  /// Where the plate lies if it is seen from the clock, and from the window.
  /// Below the radius [meets] they are one.
  late final Rect plate, window;
  late final double meets;
}

class _RewindPainter extends CustomPainter {
  _RewindPainter({
    required this.state,
    required this.pixelRatio,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _R99RewindState state;
  final double pixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final ms = state._ms, presence = state._presence;
    if (presence <= 0) return;
    final set = state._setFor(size, pixelRatio);
    final camera = _Camera(
      set,
      ms,
      draws: state._draws ?? false,
      landing: state._landing,
    );
    final rect = Offset.zero & size;
    final leaving = presence < 1;
    if (leaving) {
      canvas.saveLayer(
        rect,
        Paint()..color = Color.fromRGBO(0, 0, 0, presence),
      );
    }
    if (ms < _Beat.hidden) {
      // Night falls on the page, or the mist of the morning.
      final veil = r99Ramp(ms, 30, 600);
      canvas.drawRect(
        rect,
        Paint()
          ..color =
              (set.night ? const Color(0xFF0C0F13) : const Color(0xFFD3D0C6))
                  .withValues(alpha: veil),
      );
    }
    _outside(canvas, rect, set, camera, ms);
    _air(canvas, rect, set, camera, ms);
    _drops(canvas, set, camera, ms);
    final plate = state._plate?.image;
    if (camera.back > 0 && plate != null) {
      _room(canvas, size, set, camera, ms, plate);
    }
    if (leaving) canvas.restore();
  }

  void _outside(Canvas canvas, Rect rect, _Set set, _Camera camera, double ms) {
    final shown = r99Ramp(ms, 380, 1000);
    if (shown <= 0) return;
    // The eye finds the clock through the glass just before everything stops.
    final blur = camera.reach * 0.12 * (1 - r99Ramp(ms, 520, 1130));
    final layer = shown < 1 || blur > 0.3;
    if (layer) {
      canvas.saveLayer(
        rect,
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, shown)
          ..imageFilter = blur > 0.3
              ? ui.ImageFilter.blur(
                  sigmaX: blur,
                  sigmaY: blur,
                  tileMode: TileMode.clamp,
                )
              : null,
      );
    }
    // The plate knows the rest of the city, and takes over as it comes into
    // the picture.
    final plate = state._plate?.image;
    final known = camera.back <= 0 || plate == null
        ? 0.0
        : 1 - r99Ramp(camera.reach, camera.meets * 0.6, camera.meets);
    if (known < 1) {
      canvas
        ..save()
        ..translate(camera.clock.dx, camera.clock.dy)
        ..scale(camera.reach);
      set.tower.paintCity(canvas, dusk: 1 - r99Ramp(camera.back, 0.1, 0.5));
      canvas.restore();
    }
    if (known > 0) {
      canvas
        ..save()
        ..translate(camera.plate.left, camera.plate.top)
        ..scale(camera.plate.width, camera.plate.height)
        ..clipPath(_Plate.panes);
      _drawPlate(canvas, plate!, Paint(), known);
      canvas.restore();
    }
    _clock(canvas, set, camera, ms);
    if (layer) canvas.restore();
  }

  /// The rain on this side of the clock, the grain and the dark corners.
  void _air(Canvas canvas, Rect rect, _Set set, _Camera camera, double ms) {
    final air = 1 - r99Ramp(camera.back, 0.05, 0.4);
    final shown = air * r99Ramp(ms, 380, 1000);
    if (air > 0) {
      set.pane.paintRain(
        canvas,
        rect.size,
        travel: _rainfall.at(ms) + 4,
        speed: _rainfall.speedAt(ms),
        strength: air * r99Ramp(ms, -60, 120),
        lamp: camera.clock,
        reach: camera.reach,
      );
      // Grain, so that nothing is as smooth as a screen. It moves, or it would
      // look like dirt on the glass.
      final step = (ms / 42).floor();
      canvas
        ..save()
        ..translate(
          -(step * 47 % 160).toDouble(),
          -(step * 89 % 160).toDouble(),
        )
        ..drawRect(
          (Offset.zero & rect.size).inflate(160).shift(const Offset(160, 160)),
          Paint()
            ..color = Color.fromRGBO(0, 0, 0, shown)
            ..shader = R99GroundPainter.grainShader(dark: set.night),
        )
        ..restore();
    }
    final corners = (set.night ? 0.7 : 0.2) * shown;
    if (corners > 0) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.radial(
            camera.clock,
            math.max(rect.width, rect.height) * 0.72,
            [
              for (final part in const [0.0, 0.1, 0.42, 1.0])
                (set.night ? const Color(0xFF07090C) : const Color(0xFF5B5546))
                    .withValues(alpha: corners * part),
            ],
            const [0.3, 0.52, 0.76, 1],
          ),
      );
    }
  }

  void _clock(Canvas canvas, _Set set, _Camera camera, double ms) {
    final away = R99Rewind.targetYear - set.year;
    final (gone, speed) = _counted(set.handCount, ms);
    final (years, yearSpeed) = ms < _Beat.turn
        ? (0.0, 0.0)
        : _counted(set.yearCount, ms);
    // Once around for the small hand: the clock ends at the time it left, and
    // that is what the clock in the room shows.
    final hours = set.hours - 12 * gone;
    // Drawn sharp as long as the plate would be a blur.
    final near = r99Ramp(camera.reach, 24, 46);
    canvas
      ..save()
      ..translate(camera.clock.dx, camera.clock.dy)
      ..scale(camera.reach);
    if (near < 1 && camera.back > 0) {
      final time = DialTime.hours(set.hours);
      // As the room paints them.
      final ink = Paint()
        ..color = set.night ? const Color(0xFF1B1713) : const Color(0xFF4A463F);
      paintDialHand(
        canvas,
        Offset.zero,
        time.hour,
        length: 0.52,
        width: math.max(1.6 / camera.reach, 0.2),
        paint: ink,
      );
      paintDialHand(
        canvas,
        Offset.zero,
        time.minute,
        length: 0.84,
        width: math.max(1.2 / camera.reach, 0.13),
        paint: ink,
      );
    }
    set.tower
      ..paintFace(
        canvas,
        hours: hours,
        speed: 12 * speed,
        year: set.year + away * years,
        yearSpeed: away * yearSpeed,
        opacity: near,
        far: 1 - r99Ramp(camera.reach, 40, 130),
      )
      ..paintSpill(canvas, near);
    canvas.restore();
  }

  /// How much of the way back is over, and how fast it goes.
  static (double, double) _counted(R99Track track, double ms) {
    if (ms <= _Beat.tick) return (0, 0);
    if (ms < _Beat.turn) {
      // One minute back, with the knock of a clock, and a pause.
      final since = ms - _Beat.tick;
      return (_minute * (1 - _ring(since, 26, 74)), 0);
    }
    if (ms <= _Beat.arrives) return (track.at(ms), track.speedAt(ms));
    // Into the notch, a hair too far, and back.
    final since = ms - _Beat.arrives;
    final late = track.speedAt(_Beat.arrives) * 0.028;
    return (1 + late * math.sin(since / 28) * math.exp(-since / 62), 0);
  }

  /// A blow that dies away, from 1 to 0.
  static double _ring(double since, double beat, double fade) =>
      math.cos(since / beat) * math.exp(-since / fade * 2);

  void _drops(Canvas canvas, _Set set, _Camera camera, double ms) {
    // The pane goes away from the eye much faster than the clock behind it.
    final scale = math.pow(camera.reach / set.reach, 1.35).toDouble();
    final far = r99Ramp(camera.back, 0.02, 0.3);
    if (far >= 1) return;
    final anchor = camera.clock;
    set.pane.paintDrops(
      canvas,
      set.size,
      ms: ms,
      fallen: _rainfall.at(math.min(ms, _Beat.turn)) / 1.5,
      turn: _Beat.turn,
      view: set.tower.view,
      span: R99Tower.viewSpan,
      lamp: camera.clock,
      reach: camera.reach,
      place: (at) => anchor + (at - set.clock) * scale,
      scale: scale,
      soft: math.max(far, 0.55 * r99Ramp(ms, 1750, 2500)),
      strength: 1 - far,
    );
  }

  void _drawPlate(Canvas canvas, ui.Image plate, Paint paint, double opacity) =>
      canvas.drawImageRect(
        plate,
        Offset.zero & Size(plate.width.toDouble(), plate.height.toDouble()),
        const Rect.fromLTRB(0, 0, 1, 1),
        paint
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, opacity),
      );

  /// The room this side of the glass, dark until the lamp goes on.
  void _room(
    Canvas canvas,
    Size size,
    _Set set,
    _Camera camera,
    double ms,
    ui.Image plate,
  ) {
    final window = camera.window;
    final wet = r99Ramp(camera.back, 0.6, 0.95);
    if (wet > 0) {
      final glass = Rect.fromLTRB(
        window.left + window.width * _Plate.window.left,
        window.top + window.height * _Plate.window.top,
        window.left + window.width * _Plate.window.right,
        window.top + window.height * _Plate.window.bottom,
      );
      canvas
        ..save()
        ..clipRect(glass)
        ..translate(glass.left, glass.top);
      set.rain.paint(
        canvas,
        glass.size,
        color: set.style.rain.withValues(alpha: wet * (set.night ? 1 : 0.85)),
        travel: 8 - ms / 1000,
        stretch: 0.45,
      );
      canvas.restore();
    }

    final light = _lamp.at(ms).clamp(0.0, 1.0);
    final dark = set.night ? const Color(0xFF23282F) : const Color(0xFF7F8488);
    canvas
      ..save()
      ..translate(window.left, window.top)
      ..scale(window.width, window.height)
      ..clipPath(_Plate.room);
    _drawPlate(
      canvas,
      plate,
      Paint()
        ..colorFilter = light >= 1
            ? null
            : ColorFilter.mode(
                Color.lerp(dark, Colors.white, light)!,
                BlendMode.modulate,
              ),
      1,
    );
    canvas.restore();
    _ends(canvas, size, set, window);
    _sheet(canvas, size, set, ms);
  }

  /// The ground on which the page will be read comes over the room as it does
  /// in the room itself, from the far side or from below. The window goes under
  /// before there is a word on it.
  void _sheet(Canvas canvas, Size size, _Set set, double ms) {
    final landing = state._landing;
    final beside = landing?.beside, below = landing?.below;
    final rest = beside ?? below;
    if (rest == null || ms <= _Beat.sheet) return;
    final come = Curves.easeInOutCubic.transform(
      math.min(1, (ms - _Beat.sheet) / (_Beat.ground - _Beat.sheet)),
    );
    final far = beside == null ? size.height : size.width;
    // It comes as a wide shadow. With the edge it has at rest it would be a
    // curtain drawn across the picture.
    final wide = far * 0.7;
    final soft = ui.lerpDouble(wide, beside == null ? 52 : 130, come)!;
    final edge = ui.lerpDouble(far + wide, rest, come)!;
    Offset at(double x) => beside == null ? Offset(0, x) : Offset(x, 0);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          at(edge - soft),
          at(edge),
          [
            for (final alpha in const [0.0, 0.2, 0.74, 1.0])
              set.style.background.withValues(alpha: alpha),
          ],
          const [0, 0.48, 0.8, 1],
        ),
    );
  }

  /// Lets the picture run out into the ground where it ends before the screen
  /// does, in the places where the room does it.
  void _ends(Canvas canvas, Size size, _Set set, Rect frame) {
    final ground = set.style.background;
    void end(Offset from, Offset to, Rect rest) {
      if (rest.isEmpty) return;
      canvas.drawRect(
        rest,
        Paint()
          ..shader = ui.Gradient.linear(from, to, [
            ground.withValues(alpha: 0),
            ground,
          ]),
      );
    }

    final foot = frame.bottom;
    if (foot < size.height) {
      final soft = frame.height * 0.46;
      end(
        Offset(0, foot - soft),
        Offset(0, foot),
        Rect.fromLTRB(0, foot - soft, size.width, size.height),
      );
    }
    if (frame.right < size.width) {
      final soft = frame.width * 0.2;
      end(
        Offset(frame.right - soft, 0),
        Offset(frame.right, 0),
        Rect.fromLTRB(frame.right - soft, 0, size.width, size.height),
      );
    }
    if (frame.left > 0) {
      final soft = frame.width * 0.26;
      end(
        Offset(frame.left + soft, 0),
        Offset(frame.left, 0),
        Rect.fromLTRB(0, 0, frame.left + soft, size.height),
      );
    }
  }

  @override
  bool shouldRepaint(_RewindPainter oldDelegate) =>
      oldDelegate.state != state || oldDelegate.pixelRatio != pixelRatio;
}
