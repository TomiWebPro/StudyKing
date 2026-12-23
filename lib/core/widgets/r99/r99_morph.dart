import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/r99/r99_conductor.dart';
import 'package:studyking/core/widgets/r99/r99_film.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';

/// The object on the plinth, with the room around it.
///
/// When [plate] changes, the object that stands there turns into the next one.
/// A tap during a change is not lost: going back runs the film backwards, and
/// going on lets it finish quickly first.
class R99Morph extends StatefulWidget {
  const R99Morph({
    super.key,
    required this.plate,
    required this.brightness,
    this.onHung,
    this.onStand,
  });

  final R99Plate plate;
  final Brightness brightness;

  /// Called when the first plate is on screen.
  final VoidCallback? onHung;

  /// Called when an object stands still on the plinth, with null when it
  /// begins to change.
  final ValueChanged<R99Plate?>? onStand;

  static const Duration change = R99Reel.length;

  /// The last frame shows what the second plate shows, and gives way to it.
  static const Duration settle = Duration(milliseconds: 160);

  @override
  State<R99Morph> createState() => _R99MorphState();
}

class _R99MorphState extends State<R99Morph>
    with SingleTickerProviderStateMixin {
  static final Logger _logger = const Logger('R99Morph');
  static const _hurry = Duration(milliseconds: 300);

  /// What turns round on its way brakes first, and what has to hurry gets
  /// faster from the speed it has: nothing heavy changes its pace at once.
  static const _turn = Cubic(0.12, -0.1, 0.5, 0.42),
      _rush = Cubic(0.35, 0.15, 0.8, 0.9);

  /// Where a film starts whose object was already on the move.
  static const double _running = 0.07;

  static final double _film =
      1 + R99Morph.settle.inMicroseconds / R99Morph.change.inMicroseconds;

  /// Runs to [_film]: the film ends at 1.
  late final AnimationController _controller =
      AnimationController(
          vsync: this,
          duration: R99Morph.change + R99Morph.settle,
          upperBound: _film,
        )
        ..addListener(_seek)
        ..addStatusListener(_onStatus);

  final R99Films _films = R99Films();

  /// The plate on the wall, and the one that is on its way.
  late R99Plate _shown = widget.plate;
  R99Plate? _next;

  /// The film for the change, or null while there is none.
  R99Strip? _strip;
  bool _hung = false, _opened = false;
  int _request = 0;

  void _seek() {
    _strip?.seek(math.min(1, _controller.value));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opened) return;
    _opened = true;
    R99Conductor.hold(context, _prepare(_shown), most: R99Conductor.opening);
  }

  @override
  void didUpdateWidget(R99Morph oldWidget) {
    super.didUpdateWidget(oldWidget);
    final plate = widget.plate;
    if (oldWidget.plate == plate) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _drop();
      _controller.value = 0;
      _shown = plate;
      _tellStanding();
    } else if (_next == null) {
      _start();
    } else if (!_controller.isAnimating) {
      // The film of a change that nobody wants any more has not begun.
      _drop();
      if (_shown != plate) _start();
    } else if (plate == _shown) {
      if (_controller.status != AnimationStatus.reverse) {
        _controller.animateBack(
          0,
          duration: R99Morph.change * (_controller.value + 0.1),
          curve: _turn,
        );
      }
    } else if (plate == _next) {
      if (_controller.status != AnimationStatus.forward) {
        _controller.animateTo(
          _film,
          duration: R99Morph.change * (_film - _controller.value + 0.1),
          curve: _turn,
        );
      }
    } else {
      final back = _controller.value < 0.35;
      if (back) {
        _controller.animateBack(
          0,
          duration: _hurry * (_controller.value + 0.5),
          curve: _controller.status == AnimationStatus.reverse ? _rush : _turn,
        );
      } else {
        _controller.animateTo(
          _film,
          duration: _hurry * (1.5 - _controller.value),
          curve: _controller.status == AnimationStatus.forward ? _rush : _turn,
        );
      }
      // The object hurries home, and what comes after is made ready.
      final reel = R99Reel(back ? _shown : _next!, plate, widget.brightness);
      unawaited(_films.open(DefaultAssetBundle.of(context), reel));
      unawaited(_prepare(plate));
    }
  }

  /// Turns [_shown] into the plate that is asked for, on the next beat or, if
  /// it is on the move already, at once.
  void _start({bool running = false}) {
    final request = ++_request;
    final next = _next = widget.plate;
    final reel = R99Reel(_shown, next, widget.brightness);
    _tellStanding();
    var loaded = false, beat = running;
    void run() {
      if (!loaded || !beat || !mounted || request != _request) return;
      setState(() {
        _controller.forward(from: running ? _running : 0);
      });
    }

    Future<void> load() async {
      final film = _films.take(DefaultAssetBundle.of(context), reel);
      await _prepare(next);
      final strip = await film;
      if (!mounted || request != _request) {
        strip?.dispose();
        return;
      }
      _strip = strip?..seek(running ? _running : 0);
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

  Future<void> _prepare(R99Plate plate) => precacheImage(
    AssetImage(plate.asset(widget.brightness)),
    context,
    onError: (error, stack) =>
        _logger.w('Could not load ${plate.name}', error, stack),
  );

  /// After this frame, because somebody above may be building.
  void _tellStanding() {
    if (widget.onStand == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onStand?.call(_next == null ? _shown : null);
    });
  }

  void _drop() {
    _request++;
    _next = null;
    _strip?.dispose();
    _strip = null;
  }

  void _onStatus(AnimationStatus status) {
    if (status.isAnimating || _next == null) return;
    setState(() {
      if (status.isCompleted) _shown = _next!;
      _drop();
      _controller.value = 0;
    });
    if (_shown != widget.plate) {
      _start(running: true);
    } else {
      _tellStanding();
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
    _strip?.dispose();
    _films.dispose();
    _controller.dispose();
    super.dispose();
  }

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
    final next = _next;
    final strip = _strip;
    return Stack(
      fit: StackFit.expand,
      children: [
        KeyedSubtree(key: ValueKey(_shown), child: _plate(_shown, first: true)),
        if (next != null && _controller.isAnimating) ...[
          KeyedSubtree(
            key: ValueKey(next),
            child: _plate(next, opacity: _controller.drive(_LightTween(strip))),
          ),
          if (strip != null)
            CustomPaint(
              painter: _FilmPainter(
                strip: strip,
                grain: R99Grain.of(widget.brightness),
                progress: _controller,
              ),
            ),
        ],
      ],
    );
  }
}

class _LightTween extends Animatable<double> {
  const _LightTween(this.strip);

  final R99Strip? strip;

  @override
  double transform(double t) =>
      R99Reel.light(strip?.progress ?? math.min(1, t));
}

/// Shows the frame of the moment over the plates.
///
/// Frames are never mixed: two outlines of one thing would look like neither.
class _FilmPainter extends CustomPainter {
  _FilmPainter({
    required this.strip,
    required this.grain,
    required this.progress,
  }) : super(repaint: progress);

  final R99Strip strip;
  final ui.Image? grain;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = strip.current;
    if (frame == null) return;
    // The first and the last frames show what the plates show, so they hand
    // over without anybody noticing.
    final end = _R99MorphState._film, t = progress.value;
    const stage = R99Reel.stage;
    final place = Rect.fromLTWH(
      stage.left * size.width,
      stage.top * size.height,
      stage.width * size.width,
      stage.height * size.height,
    );
    final opacity = math.min(1.0, math.min(t / 0.02, (end - t) / (end - 1)));
    paintSoftly(canvas, frame, place, opacity: opacity);
    if (grain case final grain?) {
      const plate = R99Reel.plate;
      paintSoftly(
        canvas,
        grain,
        place,
        from:
            Offset.zero &
            Size(stage.width * plate.width, stage.height * plate.height),
        opacity: opacity,
      );
    }
  }

  @override
  bool shouldRepaint(_FilmPainter oldDelegate) => oldDelegate.strip != strip;
}
