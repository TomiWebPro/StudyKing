import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/r99/r99_conductor.dart';
import 'package:studyking/core/widgets/r99/r99_depth.dart';
import 'package:studyking/core/widgets/r99/r99_film.dart';
import 'package:studyking/core/widgets/r99/r99_gaze.dart';
import 'package:studyking/core/widgets/r99/r99_give.dart';
import 'package:studyking/core/widgets/r99/r99_landing.dart';
import 'package:studyking/core/widgets/r99/r99_light.dart';
import 'package:studyking/core/widgets/r99/r99_relight.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/r99/r99_spring.dart';

/// The object on the plinth, with the room around it.
///
/// It gives way under a finger on a tab. When [plate] changes, a spring pulls
/// it into the shape of the next one, and it lands on the plinth. A tap during
/// a change is not lost: the same spring takes it back, or lets it finish
/// quickly first.
///
/// It stands before the wall and not on it: when the eye moves it is seen from
/// the side, and at night the lamp goes round it with its shadow.
class R99Morph extends StatefulWidget {
  const R99Morph({
    super.key,
    required this.plate,
    required this.brightness,
    this.gaze,
    this.light,
    this.isFirm,
    this.onHung,
    this.onStand,
  });

  final R99Plate plate;
  final Brightness brightness;

  /// From where the room is seen. Without it the eye never moves.
  final R99Gaze? gaze;

  /// Told how the light in the room changes.
  final R99Light? light;

  /// Tells whether it does not give way under a finger just now, because
  /// something is drawn over it that would stay where it is.
  final ValueGetter<bool>? isFirm;

  /// Called when the first plate is on screen.
  final VoidCallback? onHung;

  /// Called when an object stands still on the plinth, with null when it
  /// begins to change.
  final ValueChanged<R99Plate?>? onStand;

  /// Pulls one object into the next. It hits after [change], still at a
  /// quarter of its highest speed.
  static final SpringDescription spring =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 1350),
        bounce: 0.3,
      );
  static const Duration change = Duration(milliseconds: 706);

  /// The last frame shows what the second plate shows, and gives way to it.
  static const Duration settle = Duration(milliseconds: 160);

  @override
  State<R99Morph> createState() => _R99MorphState();
}

class _R99MorphState extends State<R99Morph> with TickerProviderStateMixin {
  static final Logger _logger = const Logger('R99Morph');

  /// For an object that is only on its way to another one.
  static final SpringDescription _brisk =
      SpringDescription.withDurationAndBounce(
        duration: const Duration(milliseconds: 520),
        bounce: 0.2,
      );

  /// Where a film starts whose object was already on the move, and how fast,
  /// in changes a second.
  static const double _running = 0.04, _pace = 1.4;

  /// It rises when it is let go, and drops when this much is left to do.
  static const double _drop = 0.1;

  /// The speed at which a spring that began at rest arrives.
  static const double _arriving = 0.47;

  /// How far the lamp follows the eye. A film knows it only in its place, and
  /// so it goes back there first.
  late final AnimationController _loose = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 700),
    reverseDuration: const Duration(milliseconds: 110),
  )..addListener(_swing);

  /// Where the lamp hangs, if nobody else wants to know.
  final ValueNotifier<Offset> _ownLamp = ValueNotifier(Offset.zero);
  ValueNotifier<Offset> get _lamp => widget.light?.lamp ?? _ownLamp;

  R99Relight? _relight;
  final R99Print _print = R99Print();

  /// How the light falls on the plate that is shown.
  (R99Plate, ui.Image)? _measures;
  R99Plate? _measuring;

  /// How far the change has come: 0 is the plate on the wall, 1 the next one.
  late final AnimationController _way = AnimationController(vsync: this)
    ..addListener(_seek)
    ..addStatusListener(_onStatus);

  /// How far the film has given way to the plate after it.
  late final AnimationController _rest =
      AnimationController(vsync: this, duration: R99Morph.settle)
        ..addStatusListener((status) {
          if (status.isCompleted) _finish();
        });

  late final R99Give _give = R99Give(this)..addListener(_onGive);
  final R99Films _films = R99Films();

  /// The plate on the wall, and the one that is on its way.
  late R99Plate _shown = widget.plate;
  R99Plate? _next;

  /// The film for the change, or null while there is none.
  R99Strip? _strip;
  bool _hung = false, _opened = false, _bends = false, _leans = false;
  int _request = 0;
  double _before = 0, _speed = 0;

  /// Plates to be bent, which an [Image] cannot do.
  final Map<R99Plate, ImageInfo> _pictures = {};
  ValueNotifier<bool>? _touch;

  /// Whether the object is on the way to [_next] and not back.
  bool get _onward => _way.status == AnimationStatus.forward;

  void _seek() {
    final now = _way.value;
    _strip?.seek(_placeOf(now), since: _placeOf(_before));
    _before = now;
    _tellLight();
    if (_way.isAnimating) _speed = _way.velocity.abs();
    final left = _onward ? 1 - now : now;
    if (left < _drop && _way.isAnimating) _give.rest();
  }

  /// The light of the next plate comes with the film, or with the change if
  /// there is none.
  void _tellLight() => widget.light?.passage.value = R99Passage(
    _shown,
    _next,
    _next == null ? 0 : R99Reel.light(_strip?.progress ?? _way.value),
  );

  Offset get _eye => widget.gaze?.eye ?? Offset.zero;

  void _onGaze() {
    _swing();
    if (_leans != (_eye == Offset.zero)) return;
    setState(() => _leans = _eye != Offset.zero);
  }

  /// Hangs the lamp where the eye wants it, if it is known how its light falls
  /// there.
  void _swing() {
    final can =
        widget.brightness == Brightness.dark &&
        _relight != null &&
        _measures?.$1 == _shown &&
        _eye != Offset.zero;
    if (can) _loosen(_next == null && !(widget.isFirm?.call() ?? false));
    _lamp.value = can
        ? R99Depth.lampOf(_eye) * Curves.easeInOut.transform(_loose.value)
        : Offset.zero;
    _print.follow(_shown, _lamp.value, _drawLight);
  }

  List<(Rect, ui.Picture)> _drawLight() {
    final picture = _pictures[_shown]?.image, measures = _measures;
    if (picture == null || measures?.$1 != _shown) return const [];
    return (_relight!..aim(_shown, picture, measures!.$2, _lamp.value)).draw(
      picture,
    );
  }

  void _loosen(bool free) {
    if (_touch?.value ?? false) free = false;
    if (free) {
      if (!_loose.isForwardOrCompleted) unawaited(_loose.forward());
    } else {
      if (_loose.isForwardOrCompleted) unawaited(_loose.reverse());
    }
  }

  /// Gets the measures of the light on the plate that stands there.
  Future<void> _measure() async {
    final plate = _shown;
    if (widget.brightness == Brightness.light ||
        widget.gaze == null ||
        _measuring == plate ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    _measuring = plate;
    final bundle = DefaultAssetBundle.of(context);
    final relight = _relight ?? await R99Relight.open();
    final measures = relight == null
        ? null
        : await R99Relight.measures(bundle, plate);
    if (!mounted) {
      measures?.dispose();
      if (relight != _relight) relight?.dispose();
      return;
    }
    if (_relight == null) {
      _relight = relight;
    } else if (relight != _relight) {
      relight?.dispose();
    }
    if (measures == null || plate != _shown) {
      measures?.dispose();
      return;
    }
    _measures?.$2.dispose();
    setState(() => _measures = (plate, measures));
    // It has hung in its place until now.
    _loose.value = 0;
    _swing();
  }

  /// Where in the film [change] is, in the direction in which it runs.
  double _placeOf(double change) => _strip?.backwards ?? false
      ? 1 - R99Reel.placeOf(1 - change)
      : R99Reel.placeOf(change);

  void _onGive() {
    if (_bends == !_give.isQuiet) return;
    setState(() => _bends = !_give.isQuiet);
  }

  void _onTouch() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _swing();
    if (_touch!.value) {
      if (_next == null) _press();
    } else {
      _letGo(2);
    }
  }

  void _press() {
    if (!(widget.isFirm?.call() ?? false)) _give.press();
  }

  /// Lets go of the object unless the tap turns out to change it, which is
  /// known a frame or two later.
  void _letGo(int frames) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted || _next != null || _touch!.value) return;
        frames > 1 ? _letGo(frames - 1) : _give.rest();
      })
      ..scheduleFrame();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final touch = R99Conductor.touchOf(context);
    if (touch != _touch) {
      _touch?.removeListener(_onTouch);
      _touch = touch?..addListener(_onTouch);
    }
    if (_opened) return;
    _opened = true;
    R99Conductor.hold(context, _prepare(_shown), most: R99Conductor.opening);
  }

  @override
  void initState() {
    super.initState();
    widget.gaze?.addListener(_onGaze);
  }

  @override
  void didUpdateWidget(R99Morph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.gaze != widget.gaze) {
      oldWidget.gaze?.removeListener(_onGaze);
      widget.gaze?.addListener(_onGaze);
    }
    final plate = widget.plate;
    if (oldWidget.plate == plate) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _cancel();
      _way.value = 0;
      _give.rest();
      _shown = plate;
      _tellLight();
      _tellStanding();
    } else if (_next == null) {
      _start();
    } else if (_rest.isAnimating) {
      // It has arrived already.
      _finish();
    } else if (!_way.isAnimating) {
      // The film of a change that nobody wants any more has not begun.
      _cancel();
      if (_shown == plate) {
        _give.rest();
      } else {
        _start();
      }
    } else if (plate == _shown || plate == _next) {
      _go(plate == _next ? 1 : 0, R99Morph.spring);
    } else {
      final back = _way.value < 0.35;
      _go(back ? 0 : 1, _brisk);
      // The object hurries home, and what comes after is made ready.
      final reel = R99Reel(back ? _shown : _next!, plate, widget.brightness);
      unawaited(_films.open(DefaultAssetBundle.of(context), reel));
      unawaited(_prepare(plate));
    }
  }

  /// Lets a spring pull the object to [goal], from where it is and with the
  /// speed it has. So it brakes before it turns round.
  void _go(double goal, SpringDescription spring, {double? speed}) {
    final way = R99Arrival(spring, _way.value, goal, speed ?? _way.velocity);
    unawaited(goal == 1 ? _way.animateWith(way) : _way.animateBackWith(way));
  }

  /// Turns [_shown] into the plate that is asked for, on the next beat or, if
  /// it is on the move already, at once.
  void _start({bool running = false}) {
    final request = ++_request;
    final next = _next = widget.plate;
    final reel = R99Reel(_shown, next, widget.brightness);
    _swing();
    _tellStanding();
    if (!running) _press();
    var loaded = false, beat = running;
    void run() {
      if (!loaded || !beat || !mounted || request != _request) return;
      setState(() {
        _way.value = _before = running ? _running : 0;
        _go(1, R99Morph.spring, speed: running ? _pace : 0);
      });
      _give.rise();
      unawaited(HapticFeedback.selectionClick());
    }

    Future<void> load() async {
      final film = _films.take(DefaultAssetBundle.of(context), reel);
      await _prepare(next);
      final strip = await film;
      if (!mounted || request != _request) {
        strip?.dispose();
        return;
      }
      _strip = strip;
      loaded = true;
      run();
    }

    final ready = load();
    if (running) return;
    R99Conductor.hold(context, ready);
    R99Conductor.wait(context, () {
      beat = true;
      run();
    });
  }

  Future<void> _prepare(R99Plate plate) async {
    final picture = AssetImage(plate.asset(widget.brightness));
    final configuration = createLocalImageConfiguration(context);
    await precacheImage(
      picture,
      context,
      onError: (error, stack) =>
          _logger.w('Could not load ${plate.name}', error, stack),
    );
    if (!mounted || plate != _shown && plate != _next) return;
    // It is in the cache now, and so comes at once.
    final stream = picture.resolve(configuration);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        stream.removeListener(listener);
        _pictures.remove(plate)?.dispose();
        if (mounted) {
          _pictures[plate] = info;
        } else {
          info.dispose();
        }
      },
      onError: (error, stack) {
        stream.removeListener(listener);
        _logger.w('Could not bend ${plate.name}', error, stack);
      },
    );
    stream.addListener(listener);
  }

  /// After this frame, because somebody above may be building.
  void _tellStanding() {
    if (widget.onStand == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onStand?.call(_next == null ? _shown : null);
    });
  }

  void _cancel() {
    _request++;
    _next = null;
    _strip?.dispose();
    _strip = null;
  }

  void _onStatus(AnimationStatus status) {
    if (status.isAnimating || _next == null) return;
    final plate = status.isCompleted ? _next : _shown;
    if (plate != widget.plate) {
      _finish();
      return;
    }
    // After a change of mind it has less of a way behind it.
    _give.land((_speed / _arriving).clamp(0.4, 1.1));
    unawaited(HapticFeedback.lightImpact());
    unawaited(_rest.forward(from: 0));
  }

  /// The object is there: the film goes and the plate stays.
  void _finish() {
    setState(() {
      if (_way.isCompleted) _shown = _next!;
      _cancel();
      _way.value = 0;
      _rest.value = 0;
      _pictures.removeWhere((plate, info) {
        if (plate == _shown) return false;
        info.dispose();
        return true;
      });
    });
    _tellLight();
    if (_shown != widget.plate) {
      _start(running: true);
    } else {
      _tellStanding();
      _swing();
      unawaited(_measure());
      unawaited(_fetchNeighbours());
    }
  }

  /// Opens what may be wanted next, so a change starts at once.
  Future<void> _fetchNeighbours() async {
    if (MediaQuery.disableAnimationsOf(context)) return;
    final shown = _shown;
    final others = [
      for (final plate in R99Plate.values)
        if (plate != shown) plate,
    ];
    await _films.expect(DefaultAssetBundle.of(context), [
      for (final plate in others) R99Reel(shown, plate, widget.brightness),
    ]);
    for (final plate in others) {
      if (!mounted || _shown != shown) return;
      await _prepare(plate);
    }
  }

  @override
  void dispose() {
    _request++;
    _touch?.removeListener(_onTouch);
    widget.gaze?.removeListener(_onGaze);
    _loose.dispose();
    _print.dispose();
    _relight?.dispose();
    _measures?.$2.dispose();
    _ownLamp.dispose();
    _strip?.dispose();
    _films.dispose();
    for (final info in _pictures.values) {
      info.dispose();
    }
    _way.dispose();
    _rest.dispose();
    _give.dispose();
    super.dispose();
  }

  /// A [plate] lying flat. Seen from the side it is drawn anew, over all of
  /// this, and drawing it twice would take half as long again for every frame.
  Widget _under(R99Plate plate, Widget picture) => Opacity(
    key: ValueKey(plate),
    opacity: _leans && _pictures.containsKey(plate) ? 0 : 1,
    child: picture,
  );

  Widget _plate(
    R99Plate plate, {
    bool first = false,
    Animation<double>? opacity,
  }) => Image.asset(
    plate.asset(widget.brightness),
    key: ValueKey(plate),
    fit: BoxFit.fill,
    opacity: opacity,
    filterQuality: FilterQuality.medium,
    gaplessPlayback: true,
    frameBuilder: !first
        ? null
        : (context, child, frame, sync) {
            if (frame != null && !_hung) {
              _hung = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                widget.onHung?.call();
                if (_next == null) widget.onStand?.call(_shown);
                unawaited(_measure());
                unawaited(_fetchNeighbours());
              });
            }
            return AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : R99Motion.enter,
              curve: Curves.easeOut,
              child: child,
            );
          },
  );

  @override
  Widget build(BuildContext context) {
    final next = _next, strip = _strip;
    final changes = next != null && (_way.isAnimating || _rest.isAnimating);
    return Stack(
      fit: StackFit.expand,
      children: [
        _under(_shown, _plate(_shown, first: true)),
        if (changes)
          _under(next, _plate(next, opacity: _way.drive(_LightTween(strip)))),
        if (changes || _bends || _leans)
          CustomPaint(
            painter: _FigurePainter(
              shown: _shown,
              next: changes ? next : null,
              strip: changes ? strip : null,
              pictures: _pictures,
              brightness: widget.brightness,
              way: _way,
              rest: _rest,
              give: _give,
              gaze: widget.gaze,
              lamp: _lamp,
              relight: changes ? null : _relight,
              print: _print,
              measures: _measures?.$1 == _shown ? _measures?.$2 : null,
            ),
          ),
      ],
    );
  }
}

class _LightTween extends Animatable<double> {
  const _LightTween(this.strip);

  final R99Strip? strip;

  @override
  double transform(double t) => R99Reel.light(strip?.progress ?? t);
}

/// Draws over the plates what they cannot show: the frame of the moment, the
/// object when it gives way, and the room for an eye that is not in the
/// middle.
class _FigurePainter extends CustomPainter {
  _FigurePainter({
    required this.shown,
    required this.next,
    required this.strip,
    required this.pictures,
    required this.brightness,
    required this.way,
    required this.rest,
    required this.give,
    required this.gaze,
    required this.lamp,
    required this.relight,
    required this.print,
    required this.measures,
  }) : super(repaint: Listenable.merge([way, rest, give, gaze, lamp, print]));

  final R99Plate shown;
  final R99Plate? next;
  final R99Strip? strip;
  final Map<R99Plate, ImageInfo> pictures;
  final Brightness brightness;
  final Animation<double> way, rest;
  final R99Give give;
  final R99Gaze? gaze;
  final ValueListenable<Offset> lamp;
  final R99Relight? relight;
  final R99Print print;
  final ui.Image? measures;

  /// The edges of a film, as fractions of it.
  static const Offset _soft = Offset(0.09, 0.06);

  @override
  void paint(Canvas canvas, Size size) {
    const stage = R99Reel.stage, plate = R99Reel.plate;
    final eye = gaze?.eye ?? Offset.zero, leans = eye != Offset.zero;
    final next = this.next;
    final here = R99Build.of(shown),
        there = next == null ? null : R99Build.of(next);
    final far = way.value, scale = size.width / plate.width;
    Offset warp(Offset point) {
      final at = point / scale;
      var by = Offset.zero;
      if (!give.isQuiet) {
        by = here.move(at, give);
        if (there != null) by = Offset.lerp(by, there.move(at, give), far)!;
      }
      return (leans ? by + R99Depth.move(at, eye) : by) * scale;
    }

    R99Mesh bent(Rect part, {bool soft = true}) {
      final (across, down) = R99Depth.net(
        part,
        soft: soft ? _soft : Offset.zero,
      );
      return R99Mesh(
        _on(size, part),
        across: across,
        down: down,
        soft: soft,
        warp: warp,
      );
    }

    if (leans) {
      _lean(canvas, bent(const Rect.fromLTWH(0, 0, 1, 1), soft: false));
      _shine(canvas, bent);
    }
    final mesh = give.isQuiet && !leans
        ? R99Mesh(_on(size, stage))
        : bent(stage);
    // The first and the last frames show what the plates show, so they hand
    // over without anybody noticing.
    final strip = this.strip;
    final filmed = strip == null
        ? 0.0
        : math.min(1.0, strip.progress / 0.02) * (1 - rest.value);
    // Without a film the plates fade into each other, and nothing covers them.
    final still = next != null && strip == null
        ? null
        : pictures[far < 0.5 ? shown : next ?? shown]?.image;
    if (still != null && filmed < 1 && !give.isQuiet && !leans) {
      mesh.paint(
        canvas,
        still,
        from: _on(Size(still.width.toDouble(), still.height.toDouble()), stage),
        quality: FilterQuality.medium,
      );
    }
    if (strip != null && filmed > 0) _film(canvas, mesh, strip, filmed);
    if (give.isQuiet) return;
    final aside = R99Depth.object(eye);
    canvas
      ..save()
      ..scale(scale)
      ..translate(aside.dx, aside.dy);
    R99Landing.paint(
      canvas,
      far < 0.5 ? here : there ?? here,
      give,
      brightness: brightness,
    );
    canvas.restore();
  }

  /// The plates once more, seen from the side.
  void _lean(Canvas canvas, R99Mesh mesh) {
    void draw(R99Plate plate, double opacity) {
      if (pictures[plate]?.image case final picture?) {
        mesh.paint(
          canvas,
          picture,
          opacity: opacity,
          quality: FilterQuality.medium,
        );
      }
    }

    draw(shown, 1);
    if (next case final next?) {
      draw(next, R99Reel.light(strip?.progress ?? way.value));
    }
  }

  /// The parts of the plate on which the lamp shines from another side.
  void _shine(Canvas canvas, R99Mesh Function(Rect part) bent) {
    final relight = this.relight, measures = this.measures;
    final picture = pictures[shown]?.image;
    if (lamp.value == Offset.zero ||
        relight == null ||
        measures == null ||
        picture == null) {
      return;
    }
    final whole = Size(picture.width.toDouble(), picture.height.toDouble());
    const parts = [R99Relight.stage, R99Relight.floor];
    if (print.of(shown, lamp.value) case final printed?) {
      for (final (i, part) in parts.indexed) {
        final (:place, :image) = printed[i];
        bent(
          part,
        ).paint(canvas, image, from: _on(whole, part).shift(-place.topLeft));
      }
      return;
    }
    relight.aim(shown, picture, measures, lamp.value);
    for (final part in parts) {
      bent(part).shade(canvas, relight.shader, _on(whole, part));
    }
  }

  void _film(Canvas canvas, R99Mesh mesh, R99Strip strip, double filmed) {
    // Each picture covers a part of those below it, and so they are mixed in
    // the shares they ought to have.
    var left = 1.0;
    final layers = <(ui.Image, double)>[];
    for (final (picture, share) in strip.pictures.reversed) {
      final opacity = math.min(1.0, filmed * share / left);
      layers.add((picture, opacity));
      left = math.max(1e-6, left * (1 - opacity));
    }
    for (final (picture, opacity) in layers.reversed) {
      mesh.paint(canvas, picture, opacity: opacity);
    }
    if (R99Grain.of(brightness) case final grain?) {
      const stage = R99Reel.stage, plate = R99Reel.plate;
      mesh.paint(
        canvas,
        grain,
        from:
            Offset.zero &
            Size(stage.width * plate.width, stage.height * plate.height),
        opacity: filmed,
      );
    }
  }

  static Rect _on(Size size, Rect part) => Rect.fromLTWH(
    part.left * size.width,
    part.top * size.height,
    part.width * size.width,
    part.height * size.height,
  );

  @override
  bool shouldRepaint(_FigurePainter oldDelegate) =>
      oldDelegate.strip != strip ||
      oldDelegate.shown != shown ||
      oldDelegate.next != next ||
      oldDelegate.gaze != gaze ||
      oldDelegate.lamp != lamp ||
      oldDelegate.relight != relight ||
      oldDelegate.measures != measures;
}
