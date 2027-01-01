import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ClipOp;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/r99/r99_depth.dart';
import 'package:studyking/core/widgets/r99/r99_film.dart';

/// The life in the lamp that shines on the object at night.
///
/// It breathes: the lamp gives a little less and comes back, and it hangs, so
/// its light wanders by a hair. What it lights is dimmed in proportion, as a
/// weaker lamp would do it; nothing is laid over the picture that glows. The
/// dark of the room and the light in the window stay as they are.
class R99Lamplight extends StatefulWidget {
  const R99Lamplight({super.key, required this.lit, this.lamp});

  /// By day, and where the object is out of the picture, no lamp is needed.
  final bool lit;

  /// Where it hangs, from -1 to 1 to the right and up, if it does not stay in
  /// its place.
  final ValueListenable<Offset>? lamp;

  /// The part of its light that the lamp holds back after [seconds], from 0
  /// to 1. Breaths are calm, start from the full lamp and are never equally
  /// deep twice in a row.
  static double breath(double seconds) =>
      (0.5 - 0.5 * math.cos(2 * math.pi * seconds / _breath)) *
      (0.8 + 0.2 * math.sin(2 * math.pi * seconds / 31));

  /// How far the light has wandered, as a fraction of the plate's width.
  static Offset sway(double seconds) => Offset(
    0.005 * math.sin(2 * math.pi * seconds / 19),
    0.003 * math.sin(2 * math.pi * seconds / 13),
  );

  static const double _breath = 7.6;

  @override
  State<R99Lamplight> createState() => _R99LamplightState();
}

class _R99LamplightState extends State<R99Lamplight> {
  /// Light this slow needs no more pictures than this. A ticker would wake
  /// the screen four times as often, on every page and as long as it is open.
  static const Duration _frame = Duration(milliseconds: 66);

  /// How long it takes until the lamp breathes freely.
  static const double _rise = 1.6;

  final ValueNotifier<double> _time = ValueNotifier(0);
  double _strength = 0;
  Timer? _timer;
  bool _awake = false;

  void _step(Timer timer) {
    final step = _frame.inMilliseconds / 1000;
    _strength = (_strength + (widget.lit ? step : -step) / _rise).clamp(0, 1);
    _time.value += step;
    if (!widget.lit && _strength == 0) _rest();
  }

  void _rest() {
    _timer?.cancel();
    _timer = null;
  }

  void _follow() {
    if (!_awake) {
      _rest();
    } else if (widget.lit) {
      _timer ??= Timer.periodic(_frame, _step);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still) _strength = 0;
    _awake = !still && TickerMode.valuesOf(context).enabled;
    _follow();
  }

  @override
  void didUpdateWidget(R99Lamplight oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  @override
  void dispose() {
    _rest();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _LampPainter(_time, () => _strength, widget.lamp),
    ),
  );
}

class _LampPainter extends CustomPainter {
  _LampPainter(this.time, this.strength, this.lamp)
    : super(repaint: Listenable.merge([time, lamp]));

  final ValueNotifier<double> time;
  final double Function() strength;
  final ValueListenable<Offset>? lamp;

  /// The pool of light in the plates: its middle, where its rim is still
  /// lit and where the wall is dark, in widths, and how much taller it is than
  /// wide. The dark wall around it has nothing to lose, or it would show as a
  /// ring.
  static const Offset _middle = Offset(0.486, 0.428);
  static const double _rim = 0.108, _reach = 0.142, _tall = 1.14;

  /// The window has its own light.
  static const Rect _window = Rect.fromLTRB(0.6012, 0.066, 0.782, 0.494);

  /// What is gone at the end of the deepest breath, in the middle and at the
  /// rim, which draws in.
  static const double _inner = 0.1, _outer = 0.24;

  @override
  void paint(Canvas canvas, Size size) {
    final missing = strength() * R99Lamplight.breath(time.value);
    if (missing <= 0) return;
    // The weaker the lamp, the warmer: blue goes first.
    Color light(double lost) => Color.from(
      alpha: 1,
      red: 1 - lost * 0.88,
      green: 1 - lost,
      blue: 1 - lost * 1.16,
    );
    final middle =
        Offset(_middle.dx * size.width, _middle.dy * size.height) +
        R99Lamplight.sway(time.value) * size.width +
        R99Depth.poolOf(lamp?.value ?? Offset.zero) *
            (size.width / R99Reel.plate.width);
    final pool = Rect.fromCircle(
      center: Offset.zero,
      radius: _reach * size.width,
    );
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(
          _window.left * size.width,
          _window.top * size.height,
          _window.right * size.width,
          _window.bottom * size.height,
        ),
        clipOp: ClipOp.difference,
      )
      ..translate(middle.dx, middle.dy)
      ..scale(1, _tall)
      ..drawRect(
        pool,
        Paint()
          ..blendMode = BlendMode.multiply
          ..shader = RadialGradient(
            colors: [
              light(missing * _inner),
              light(missing * (_inner * 0.8 + _outer * 0.2)),
              light(missing * _outer),
              light(0),
            ],
            stops: const [0, _rim * 0.55 / _reach, _rim / _reach, 1],
          ).createShader(pool),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_LampPainter oldDelegate) =>
      oldDelegate.time != time || oldDelegate.lamp != lamp;
}
