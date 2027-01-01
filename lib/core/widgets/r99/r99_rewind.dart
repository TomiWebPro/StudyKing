import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/sun.dart';
import 'package:studyking/core/widgets/r99/r99_anchor.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_behind.dart';
import 'package:studyking/core/widgets/r99/r99_depth.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';
import 'package:studyking/core/widgets/r99/r99_film.dart';
import 'package:studyking/core/widgets/r99/r99_light.dart';
import 'package:studyking/core/widgets/r99/r99_outside.dart';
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
/// camera draws back into the room. The lamp goes on when the camera brakes: any
/// sooner, and nobody would see it.
abstract final class _Beat {
  static const double length = 5600;

  /// From here on nothing of the old interface can be seen.
  static const double hidden = 1010;

  /// The town comes out of the dark.
  static const double dawns = 380;

  /// Everything stands still from here until [tick], so the interface changes
  /// now: the long frame it takes cannot be noticed.
  static const double covered = 1200;
  static const double tick = 1520;
  static const double turn = 1700;

  /// The year hangs at its last step from [hangs] to [falls].
  static const double hangs = 2940;
  static const double falls = 3070;
  static const double arrives = 3360;
  static const double draws = 3560;

  /// The ground of the page comes over the room, and lies.
  static const double sheet = 4480;
  static const double ground = 5260;

  /// The room is where it will stay but for a hair, and gives way to the real
  /// one.
  static const double lands = 5230;

  /// The same if there is no picture of the room to land in.
  static const double fades = 4100;
  static const double faded = 5000;
}

/// The way of the year, from 0 to 1. The [last] one is a step of its own: it
/// hangs for a moment, and falls into its notch faster and faster.
R99Track _years(double last) => R99Track([
  (_Beat.turn, _minute, 0),
  (2130, 0.27, 1.32),
  (_Beat.hangs, 1 - last, 0),
  (_Beat.falls, 1 - last, 0),
  (_Beat.arrives, 1, 2 * last * 1000 / (_Beat.arrives - _Beat.falls)),
]);

/// The hands go the same way, and come to rest while it falls.
R99Track _hands(double last) => R99Track([
  (_Beat.turn, _minute, 0),
  (2130, 0.27, 1.32),
  (_Beat.hangs, 1 - last, 0.16),
  (_Beat.arrives, 1, 0.021),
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
  (3000, -0.35, -1.6),
  (3700, -1.36, -1.25),
  (4700, -2.4, -0.95),
]);

/// How far the camera has crept towards the clock. It stops with the rain.
const _creep = R99Track([
  (300, -0.075, 0.12),
  (1080, 0, 0),
  (_Beat.turn, 0, 0),
  (2500, 0.022, 0.03),
  (_Beat.draws, 0.05, 0),
]);

/// How the camera draws back into the room: it is heavy, takes half a second to
/// get going, runs, and brakes for a long time.
abstract final class _Pull {
  static const double _up = 500, _even = 400, _down = 1000;

  /// How far it would have come with its full speed all the way.
  static const double _way = _up / 2 + _even + _down / 2;

  /// The way done while the speed grows softly to its full.
  static double _swell(double x) => x * x * x * (1 - x / 2);

  /// From 0 up close to 1 in the room, in equal parts of the size.
  static double at(double ms) {
    final t = (ms - _Beat.draws).clamp(0.0, _up + _even + _down);
    if (t < _up) return _up * _swell(t / _up) / _way;
    if (t < _up + _even) return (t - _up / 2) / _way;
    return 1 - _down * _swell(1 - (t - _up - _even) / _down) / _way;
  }

  /// The part of its full speed that it has.
  static double paceAt(double ms) {
    final t = ms - _Beat.draws;
    return r99Ramp(t, 0, _up) * r99Ramp(t, _up + _even + _down, _up + _even);
  }
}

/// The lamp: the wire glows up, sags and takes hold.
const _lamp = R99Track([
  (4660, 0, 0),
  (4785, 0.34, 0),
  (4825, 0.325, 0),
  (4900, 0.51, 2.1),
  (5250, 1, 0),
]);

/// What a blow does to things that hang loose, from 1 down to nothing.
double _shake(double since) => since <= 0 || since > 400
    ? 0
    : math.sin(since / 15) * math.exp(-since / 60);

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
    this.year,
    this.landing,
    this.place,
  });

  static const Duration length = Duration(milliseconds: 5600);
  static const int targetYear = 1999;

  final DateTime now;

  /// The year it starts in, which is the one of [now] if there is none.
  final int? year;

  /// What happens, for those who cannot see it.
  final String caption;
  final String skipLabel;

  /// Called once, while nothing behind can be seen.
  final VoidCallback onCovered;
  final VoidCallback onDone;

  /// Asked once, after the interface has changed. Null where its room is out of
  /// sight.
  final R99Landing? Function()? landing;

  /// Where the reader is, for the light over the town.
  final GeoPlace? place;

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
  R99Town? _town;
  R99Behind? _behind;

  /// The object of the room, cut out of its plate.
  ui.Image? _object;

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
    unawaited(
      R99Town.open(DefaultAssetBundle.of(context)).then((town) {
        // One that comes when the camera already moves is of no use.
        if (mounted && _draws == null) {
          _town = town;
        } else {
          town?.dispose();
        }
      }),
    );
    unawaited(
      R99Behind.open(
        DefaultAssetBundle.of(context),
        R99Plate.home,
        _brightness,
      ).then((behind) {
        if (mounted && _draws == null) {
          _behind = behind;
        } else {
          behind?.dispose();
        }
      }),
    );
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
    if (_draws == false && ms >= _Beat.faded) _finish();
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
    final (from, to) = _draws ?? false
        ? (_Beat.lands, _Beat.length)
        : (_Beat.fades, _Beat.faded);
    // The new interface takes a moment to be built.
    final left = 1 - r99Ramp(_leaving.value, 0.24, 1);
    return left * (1 - r99Ramp(_ms, from, to));
  }

  _Set _setFor(Size size, double pixelRatio) {
    final old = _set, place = widget.place;
    // The place may become known a moment later. Once the town is seen its
    // light stays.
    if (old != null &&
        old.size == size &&
        (old.place == place || _ms > _Beat.dawns)) {
      return old;
    }
    old?.dispose();
    return _set = _Set(
      size: size,
      pixelRatio: pixelRatio,
      brightness: _brightness,
      now: widget.now,
      year: widget.year ?? widget.now.year,
      place: place,
    );
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _plate?.dispose();
    _town?.dispose();
    _behind?.dispose();
    _object?.dispose();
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

/// The window of the plate as shapes, in fractions of it.
abstract final class _Plate {
  /// The glass between the bars, and everything else.
  static final Path panes = _panes();
  static final Path room = Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(const Rect.fromLTRB(0, 0, 1, 1))
    ..addPath(panes, Offset.zero);

  /// The bars around the pane with the clock, with the side that the clock
  /// shines on.
  static final List<(Rect, AxisDirection)> around = [
    for (final (i, (from, to)) in R99Anchor.bars.indexed)
      (
        Rect.fromLTRB(0, from, 1, to),
        i == 0 ? AxisDirection.down : AxisDirection.up,
      ),
    (
      Rect.fromLTRB(R99Anchor.mullion.$1, 0, R99Anchor.mullion.$2, 1),
      AxisDirection.right,
    ),
    (Rect.fromLTRB(R99Anchor.window.right, 0, 1, 1), AxisDirection.left),
  ];

  static Path _panes() {
    const window = R99Anchor.window;
    final glass = Path()
      ..moveTo(window.left, window.bottom)
      ..lineTo(window.left, R99Anchor.spring)
      ..arcToPoint(
        Offset(window.right, R99Anchor.spring),
        radius: Radius.elliptical(
          window.width / 2,
          R99Anchor.spring - window.top,
        ),
      )
      ..lineTo(window.right, window.bottom)
      ..close();
    final cross = Path()
      ..addRect(
        Rect.fromLTRB(R99Anchor.mullion.$1, 0, R99Anchor.mullion.$2, 1),
      );
    for (final (from, to) in R99Anchor.bars) {
      cross.addRect(Rect.fromLTRB(0, from, 1, to));
    }
    return Path.combine(PathOperation.difference, glass, cross);
  }

  /// [part] of a plate that lies at [frame].
  static Rect on(Rect frame, Rect part) => Rect.fromLTRB(
    frame.left + frame.width * part.left,
    frame.top + frame.height * part.top,
    frame.left + frame.width * part.right,
    frame.top + frame.height * part.bottom,
  );
}

/// What is built once for a screen: the clock, the pane, and the numbers.
class _Set {
  _Set({
    required this.size,
    required double pixelRatio,
    required this.brightness,
    required DateTime now,
    required int year,
    required this.place,
  }) : hour = R99Hour.of(
         R99Plate.home,
         brightness,
       ).under(place == null ? null : Sun.over(place, now)),
       style = R99Style.forBrightness(brightness),
       // As large as the screen lets a whole dial be.
       reach = math.min(size.height * 0.355, size.width * 0.47),
       clock = Offset(size.width / 2, size.height * 0.46),
       year = year.toDouble(),
       hours = DialTime.of(now).minute {
    tower = R99Tower(
      brightness: brightness,
      hour: hour,
      time: DialTime.of(now),
      pixels: reach * pixelRatio,
    );
    final slot = R99Tower.slotFor(DialTime.of(now)).inflate(0.12);
    pane = R99Pane(
      brightness: brightness,
      size: size,
      // The year has to be read.
      free: Rect.fromLTRB(
        clock.dx + slot.left * reach,
        clock.dy + slot.top * reach,
        clock.dx + slot.right * reach,
        clock.dy + slot.bottom * reach,
      ),
    );
    // The last step is one year, or a small part of a short way.
    final last = 1 / math.max(12, (year - R99Rewind.targetYear).abs());
    yearCount = _years(last);
    handCount = _hands(last);
  }

  final Size size;
  final Brightness brightness;
  final GeoPlace? place;

  /// The light over the town, the same as the window of the room will have.
  final R99Hour hour;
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
    final frame = landing?.frame ?? R99Depth.held(R99Room.frameIn(size));
    final last = frame.width * R99Anchor.clockRadius;
    final end = Offset(
      frame.left + frame.width * R99Anchor.clock.dx,
      frame.top + frame.height * R99Anchor.clock.dy,
    );
    back = draws ? _Pull.at(ms) : 0.0;
    // Equal steps look equal when each is the same part of the size.
    final near = set.reach * math.exp(_creep.at(ms) * (1 - back));
    reach = near * math.pow(last / near, back);
    share = reach / set.reach;
    final way = near == last ? 0.0 : (reach - last) / (near - last);
    clock = Offset.lerp(end, set.clock, way)!;
    plate = _frame(clock, frame.width / frame.height);

    // Up close the camera stands at the glass, in the middle of a pane. Of the
    // bars only the lower one is seen, as a soft edge: it says that this is a
    // window. The others come in from all sides when the camera steps back.
    final meets = size.height * 0.135;
    final under = set.reach <= meets
        ? 0.0
        : (math.log(reach / meets) / math.log(set.reach / meets)).clamp(
            0.0,
            1.0,
          );
    final close = under * under * (3 - 2 * under);
    final width = plate.width * (1 + close * 0.5);
    final height = plate.height * (1 + close * 0.5);
    final at = Offset(0.7309, R99Anchor.bars[1].$1);
    final middle = Offset.lerp(
      plate.topLeft + Offset(plate.width * at.dx, plate.height * at.dy),
      Offset(size.width / 2, size.height * 0.965),
      close,
    )!;
    window = Rect.fromLTWH(
      middle.dx - width * at.dx,
      middle.dy - height * at.dy,
      width,
      height,
    );
    zoom = window.width / frame.width;
    // The bars are too near to be sharp while the eye is on the clock, and a
    // picture that is taken while they rush by is not sharp either.
    final focus = 24 * r99Ramp(share, 0.31, 0.8);
    final rush = draws ? 6 * _Pull.paceAt(ms) * r99Ramp(share, 0.1, 0.3) : 0.0;
    soft = math.sqrt(focus * focus + rush * rush) * size.height / 900;
  }

  Rect _frame(Offset clock, double ratio) {
    final width = reach / R99Anchor.clockRadius, height = width / ratio;
    return Rect.fromLTWH(
      clock.dx - width * R99Anchor.clock.dx,
      clock.dy - height * R99Anchor.clock.dy,
      width,
      height,
    );
  }

  /// From 0 up close to 1 in the room.
  late final double back;

  /// Radius and middle of the dial on the screen, and the radius as a part of
  /// what it is up close.
  late final double reach, share;
  late final Offset clock;

  /// Where the plate lies if it is seen from the clock, and from the window.
  /// When the bars are sharp they are one.
  late final Rect plate, window;

  /// How much larger the window is than it will be in the room.
  late final double zoom;

  /// How far the bars are out of focus, in pixels.
  late final double soft;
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
    if (ms > _Beat.covered && ms < _Beat.tick) _warm(canvas, set);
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
    final shown = r99Ramp(ms, _Beat.dawns, 1000);
    _outside(canvas, rect, set, camera, ms, shown);
    _air(canvas, rect, set, camera, ms, shown);
    _drops(canvas, set, camera, ms, shown);
    _window(canvas, rect, set, camera, shown);
    final plate = state._plate?.image;
    if (camera.back > 0 && plate != null) {
      _room(canvas, size, set, camera, ms, plate);
    }
    _rims(canvas, rect, set, camera, shown);
    if (leaving) canvas.restore();
  }

  /// Has the pictures of the town and of the room brought to where they are
  /// drawn, while everything stands still. The first time costs a moment that
  /// would be seen when the camera moves.
  void _warm(Canvas canvas, _Set set) {
    canvas
      ..save()
      ..clipRect(const Rect.fromLTWH(0, 0, 1, 1));
    if (state._town case final town?) {
      const size = Size(64, 36);
      final at = R99Outside.windowIn(size).center;
      canvas
        ..save()
        ..translate(-at.dx, -at.dy);
      town.paint(
        canvas,
        size,
        gaze: Offset.zero,
        hour: set.hour,
        time: DialTime.hours(set.hours),
        bare: true,
      );
      canvas.restore();
    }
    if (state._plate?.image case final plate?) {
      _drawPlate(canvas, plate, 1);
      if (state._behind case final behind?) {
        _drawPlate(canvas, behind.room, 1);
        _drawPlate(canvas, state._object ??= behind.cut(plate), 1);
      }
    }
    canvas.restore();
  }

  void _outside(
    Canvas canvas,
    Rect rect,
    _Set set,
    _Camera camera,
    double ms,
    double shown,
  ) {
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
    // The town of the room has the rest of the city, and takes over as it comes
    // into the picture: the same tower in the same light.
    final town = state._town, plate = state._plate?.image;
    final known = camera.back <= 0 || town == null && plate == null
        ? 0.0
        : 1 - r99Ramp(camera.share, 0.48, 0.6);
    // The tower that is drawn is sharp for longer than the one of the room.
    final drawn = known <= 0 ? 1.0 : r99Ramp(camera.share, 0.14, 0.28);
    void atClock(void Function() draw) {
      canvas
        ..save()
        ..translate(camera.clock.dx, camera.clock.dy)
        ..scale(camera.reach);
      draw();
      canvas.restore();
    }

    atClock(() {
      set.tower.paintSky(canvas);
      if (known <= 0) set.tower.paintWalls(canvas);
    });
    if (known > 0) {
      final place = camera.plate;
      canvas
        ..save()
        ..translate(place.left, place.top);
      if (town != null) {
        if (known < 1) {
          canvas.saveLayer(
            R99Outside.windowIn(
              place.size,
            ).intersect(rect.shift(-place.topLeft)),
            Paint()..color = Color.fromRGBO(0, 0, 0, known),
          );
        }
        town.paint(
          canvas,
          place.size,
          gaze: Offset.zero,
          hour: set.hour,
          time: DialTime.hours(set.hours),
          bare: true,
        );
        if (known < 1) canvas.restore();
      } else {
        canvas
          ..scale(place.width, place.height)
          ..clipPath(_Plate.panes);
        _drawPlate(canvas, plate!, known);
      }
      canvas.restore();
    }
    // The eye looks into the lamps until there are others.
    atClock(() {
      if (known > 0) set.tower.paintWalls(canvas, opacity: drawn, ends: true);
      set.tower.paintNear(
        canvas,
        _close(camera, ms),
        detail: r99Ramp(camera.share, 0.2, 0.6),
      );
      _clock(canvas, set, camera, ms);
    });
    if (layer) canvas.restore();
  }

  /// How much the eye still is with the clock, which dims all the rest. It
  /// gets used to the room slowly, and the sky brightens with it.
  static double _close(_Camera camera, double ms) =>
      camera.back <= 0 ? 1 : 1 - r99Ramp(ms, 4100, 5200);

  /// The rain on this side of the clock, the grain and the dark corners.
  void _air(
    Canvas canvas,
    Rect rect,
    _Set set,
    _Camera camera,
    double ms,
    double shown,
  ) {
    final rain = 1 - r99Ramp(camera.back, 0.35, 0.7);
    if (rain > 0) {
      set.pane.paintRain(
        canvas,
        rect.size,
        travel: _rainfall.at(ms) + 6,
        speed: _rainfall.speedAt(ms),
        strength: rain * r99Ramp(ms, -60, 120),
        lamp: camera.clock,
        reach: camera.reach,
        scale: math.min(1, math.sqrt(camera.share)),
      );
    }
    final near = _close(camera, ms) * shown;
    if (near <= 0) return;
    // Grain, so that nothing is as smooth as a screen. It moves, or it would
    // look like dirt on the glass.
    final step = (ms / 50).floor();
    canvas
      ..save()
      ..translate(-(step * 47 % 160).toDouble(), -(step * 89 % 160).toDouble())
      ..drawRect(
        (Offset.zero & rect.size).inflate(160).shift(const Offset(160, 160)),
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, near)
          ..shader = R99GroundPainter.grainShader(dark: set.night),
      )
      ..restore();
    final corners = (set.night ? 0.7 : 0.2) * near;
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

  /// The dial. The canvas is in radii of it, with its middle in the origin.
  void _clock(Canvas canvas, _Set set, _Camera camera, double ms) {
    final away = R99Rewind.targetYear - set.year;
    final (gone, speed) = _counted(set.handCount, ms);
    final (years, yearSpeed) = ms < _Beat.turn
        ? (0.0, 0.0)
        : _counted(set.yearCount, ms);
    // Drawn sharp as long as the town would be a blur.
    final near = r99Ramp(camera.reach, 24, 46);
    if (near < 1 && state._town == null) {
      // As the room paints them on a plate.
      final time = DialTime.hours(set.hours);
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
    final since = ms - _Beat.arrives;
    set.tower
      ..paintFace(
        canvas,
        // Once around for the small hand: the clock ends at the time it left,
        // and that is what the clock in the room shows.
        hours: set.hours - 12 * gone,
        speed: -12 * speed,
        year: set.year + away * years,
        yearSpeed: away * yearSpeed,
        opacity: near,
        far: 1 - r99Ramp(camera.reach, 40, 130),
        // It opens when the eye has found the clock, and closes when the year
        // has been read: the clock of the room has none.
        shut: math.max(
          r99Ramp(ms, 1270, 1040),
          r99Ramp(camera.share, 0.62, 0.36),
        ),
        // The lamps feel the blow.
        dim: since > 0 ? 0.07 * r99Ramp(since, 90, 0) : 0,
        mist: r99Ramp(camera.share, 0.5, 0.12),
      )
      ..paintSpill(canvas, near);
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
    // Into the notch, too far, and back.
    final since = ms - _Beat.arrives;
    final late = track.speedAt(_Beat.arrives) * 0.028;
    return (1 + late * math.sin(since / 28) * math.exp(-since / 62), 0);
  }

  /// A blow that dies away, from 1 to 0.
  static double _ring(double since, double beat, double fade) =>
      math.cos(since / beat) * math.exp(-since / fade * 2);

  void _drops(
    Canvas canvas,
    _Set set,
    _Camera camera,
    double ms,
    double shown,
  ) {
    // The pane goes away from the eye much faster than the clock behind it.
    final scale = math.pow(camera.share, 1.35).toDouble();
    final far = r99Ramp(camera.back, 0.02, 0.3);
    if (far >= 1) return;
    // What the clock does is felt in the glass.
    final knock = Offset(
      0,
      1.2 * _shake(ms - _Beat.tick) + 3.4 * _shake(ms - _Beat.arrives),
    );
    final anchor = camera.clock + knock;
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
      // First the eye is on the glass, and then on the clock.
      soft: math.max(far, 0.5 * r99Ramp(ms, 640, 1130)),
      strength: 1 - far,
      light: 0.16 + 0.84 * shown,
    );
  }

  void _drawPlate(Canvas canvas, ui.Image plate, double opacity) =>
      canvas.drawImageRect(
        plate,
        Offset.zero & Size(plate.width.toDouble(), plate.height.toDouble()),
        const Rect.fromLTRB(0, 0, 1, 1),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, opacity),
      );

  /// The bars while they are too near to be sharp. The plate has them as soon
  /// as they are.
  void _window(
    Canvas canvas,
    Rect rect,
    _Set set,
    _Camera camera,
    double shown,
  ) {
    if (shown <= 0 || camera.soft < 0.5 || _solid(camera) >= 1) return;
    final paint = Paint()
      ..color = (set.night ? const Color(0xFF07080A) : const Color(0xFF2E2B26))
          .withValues(alpha: shown)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, camera.soft);
    final seen = rect.inflate(camera.soft * 4);
    for (final (part, _) in _Plate.around) {
      final bar = _Plate.on(camera.window, part).intersect(seen);
      if (!bar.isEmpty) canvas.drawRect(bar, paint);
    }
  }

  /// How far the room of the plate has come out of the blur.
  static double _solid(_Camera camera) => r99Ramp(camera.share, 0.6, 0.34);

  /// The light of the clock on the edges of the bars, before there is any other
  /// in the room.
  void _rims(Canvas canvas, Rect rect, _Set set, _Camera camera, double shown) {
    final strength = 0.42 * shown * r99Ramp(camera.share, 0.07, 0.24);
    if (!set.night || strength <= 0) return;
    final wide = 1.8 * set.size.height / 900;
    final paint = Paint()
      ..shader = ui.Gradient.radial(
        camera.clock,
        camera.reach * 3.4,
        [
          for (final part in const [1.0, 0.7, 0.2, 0.0])
            const Color(0xFFC9935A).withValues(alpha: strength * part),
        ],
        const [0.3, 0.5, 0.8, 1],
      );
    if (camera.soft > 0.5) {
      paint.maskFilter = MaskFilter.blur(BlurStyle.normal, camera.soft * 0.22);
    }
    for (final (part, side) in _Plate.around) {
      final bar = _Plate.on(camera.window, part);
      final edge = switch (side) {
        AxisDirection.up => Rect.fromLTWH(bar.left, bar.top, bar.width, wide),
        AxisDirection.down => Rect.fromLTWH(
          bar.left,
          bar.bottom - wide,
          bar.width,
          wide,
        ),
        AxisDirection.right => Rect.fromLTWH(
          bar.right - wide,
          bar.top,
          wide,
          bar.height,
        ),
        AxisDirection.left => Rect.fromLTWH(
          bar.left,
          bar.top,
          wide,
          bar.height,
        ),
      }.intersect(rect.inflate(8));
      if (!edge.isEmpty) canvas.drawRect(edge, paint);
    }
  }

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
    final wet = r99Ramp(camera.back, 0.3, 0.6);
    if (wet > 0) {
      final glass = _Plate.on(window, R99Anchor.window);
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

    // By night the lamp is lit. By day the sun comes in as the eye gets used to
    // the room.
    final light = set.night
        ? _lamp.at(ms).clamp(0.0, 1.0)
        : r99Ramp(ms, 4300, 5250);
    final dark = set.night ? const Color(0xFF23282F) : const Color(0xFF7F8488);
    final solid = _solid(camera);
    if (solid > 0) {
      const whole = R99Reel.plate;
      final scale = window.width / whole.width;
      final tint = light >= 1 ? null : Color.lerp(dark, Colors.white, light);
      // One layer of the room, bent as far as it stands before the wall.
      void lay(ui.Image picture, Rect part, {bool object = false}) {
        final (across, down) = R99Depth.net(part);
        R99Mesh(
          _Plate.on(window, part),
          across: across,
          down: down,
          soft: false,
          warp: camera.zoom <= 1.0005
              ? null
              : (point) =>
                    R99Depth.dolly(
                      (point - window.topLeft) / scale,
                      camera.zoom,
                      object: object,
                    ) *
                    scale,
        ).paint(
          canvas,
          picture,
          opacity: solid,
          quality: FilterQuality.medium,
          light: tint,
        );
      }

      canvas
        ..save()
        ..clipPath(
          _Plate.room.transform(
            (Matrix4.translationValues(
              window.left,
              window.top,
              0,
            )..scaleByDouble(window.width, window.height, 1, 1)).storage,
          ),
        );
      lay(plate, const Rect.fromLTRB(0, 0, 1, 1));
      final behind = state._behind;
      if (behind != null && camera.zoom > 1.0005) {
        // The object goes its own way, and the wall behind it comes out.
        final part = Rect.fromLTRB(
          R99Behind.part.left / whole.width,
          R99Behind.part.top / whole.height,
          R99Behind.part.right / whole.width,
          R99Behind.part.bottom / whole.height,
        );
        lay(behind.room, part);
        lay(state._object ??= behind.cut(plate), part, object: true);
      }
      canvas.restore();
    }
    final landing = state._landing;
    if (landing == null || landing.beside == null && landing.below == null) {
      _scrim(canvas, size, set, camera, ms);
    } else {
      _ends(canvas, size, set, window);
      _sheet(canvas, size, set, ms);
    }
  }

  /// The ground under the words of the cover, as the room has it. It comes while
  /// the camera brakes, so nothing gets darker when the page is there.
  void _scrim(Canvas canvas, Size size, _Set set, _Camera camera, double ms) {
    final frame = R99Depth.held(camera.window, back: true);
    paintRoomScrim(
      canvas,
      size,
      style: set.style,
      frame: frame,
      fills: R99Room.fills(size),
      // By day it is white, and would be a fog that rises over the object.
      strength: set.night
          ? r99Ramp(camera.back, 0.68, 0.985)
          : r99Ramp(ms, 4860, 5320),
      foot: 1,
    );
    if (camera.window.bottom < size.height) {
      canvas.drawRect(
        Rect.fromLTRB(0, camera.window.bottom, size.width, size.height),
        Paint()..color = set.style.background,
      );
    }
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
