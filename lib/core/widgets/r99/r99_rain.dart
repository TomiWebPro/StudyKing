import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';

/// One depth plane of the rain.
class _RainPlane {
  _RainPlane({
    required math.Random random,
    required int count,
    required this.speed,
    required this.width,
    required this.opacity,
    required double minLength,
    required double maxLength,
  }) : _seeds = Float32List(count * 3),
       _points = Float32List(count * 4) {
    for (var i = 0; i < count; i++) {
      _seeds[i * 3] = random.nextDouble();
      _seeds[i * 3 + 1] = random.nextDouble();
      _seeds[i * 3 + 2] =
          minLength + random.nextDouble() * (maxLength - minLength);
    }
  }

  /// Screen heights per unit of travel.
  final double speed;
  final double width;
  final double opacity;

  /// x, y phase and streak length per drop.
  final Float32List _seeds;
  final Float32List _points;

  void paint(
    Canvas canvas,
    Size size,
    Color color,
    double travel,
    double stretch,
  ) {
    final count = _seeds.length ~/ 3;
    // Drops enter above and leave below the frame, so the wrap is unseen.
    final span = size.height * 1.25;
    final reach = size.width + size.height * RainField.slant;
    for (var i = 0; i < count; i++) {
      final phase = _seeds[i * 3 + 1] + travel * speed;
      final y = (phase - phase.floorToDouble()) * span - size.height * 0.15;
      final x =
          _seeds[i * 3] * reach -
          (y / size.height) * size.height * RainField.slant;
      final length = _seeds[i * 3 + 2] * stretch;
      _points[i * 4] = x;
      _points[i * 4 + 1] = y;
      _points[i * 4 + 2] = x - length * RainField.slant;
      _points[i * 4 + 3] = y + length;
    }
    canvas.drawRawPoints(
      PointMode.lines,
      _points,
      Paint()
        ..color = color.withValues(alpha: opacity * color.a)
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
  }
}

/// Seeded rain in three depth planes.
///
/// [paint] takes the distance travelled rather than a clock, so the same
/// field can fall, hang still or run backwards without any drop jumping.
class RainField {
  RainField({int seed = 1999, double density = 1})
    : _planes = _build(math.Random(seed), density);

  /// Horizontal drift per unit of fall.
  static const double slant = 0.18;

  final List<_RainPlane> _planes;

  static List<_RainPlane> _build(math.Random random, double density) => [
    _RainPlane(
      random: random,
      count: (150 * density).round(),
      speed: 0.55,
      width: 0.8,
      opacity: 0.10,
      minLength: 10,
      maxLength: 26,
    ),
    _RainPlane(
      random: random,
      count: (80 * density).round(),
      speed: 0.85,
      width: 1,
      opacity: 0.14,
      minLength: 24,
      maxLength: 56,
    ),
    _RainPlane(
      random: random,
      count: (26 * density).round(),
      speed: 1.25,
      width: 1.3,
      opacity: 0.17,
      minLength: 60,
      maxLength: 130,
    ),
  ];

  void paint(
    Canvas canvas,
    Size size, {
    required Color color,
    required double travel,
    double stretch = 1,
  }) {
    if (size.isEmpty) return;
    for (final plane in _planes) {
      plane.paint(canvas, size, color, travel, stretch);
    }
  }
}

/// Paints a [RainField] at the distance held by [travel].
class RainPainter extends CustomPainter {
  RainPainter({
    required this.field,
    required this.travel,
    required this.color,
    this.stretch = 1,
  }) : super(repaint: travel);

  final RainField field;
  final ValueNotifier<double> travel;
  final Color color;
  final double stretch;

  @override
  void paint(Canvas canvas, Size size) => field.paint(
    canvas,
    size,
    color: color,
    travel: travel.value,
    stretch: stretch,
  );

  @override
  bool shouldRepaint(RainPainter oldDelegate) =>
      oldDelegate.field != field ||
      oldDelegate.travel != travel ||
      oldDelegate.color != color ||
      oldDelegate.stretch != stretch;
}

/// Continuous rain. With animations disabled it hangs still.
class R99Rain extends StatefulWidget {
  const R99Rain({
    super.key,
    required this.color,
    this.density = 1,
    this.seed = 1999,
    this.scale = 1,
    this.rising = false,
  });

  final Color color;
  final double density;
  final int seed;

  /// Length of the streaks: rain further away is shorter.
  final double scale;

  /// Rain that goes back up, the one thing wrong with an ordinary window.
  final bool rising;

  @override
  State<R99Rain> createState() => _R99RainState();
}

class _R99RainState extends State<R99Rain> with SingleTickerProviderStateMixin {
  /// Rain reads the same at 30 frames and costs half the paint work.
  static const double _frame = 1 / 32;

  late RainField _field = RainField(seed: widget.seed, density: widget.density);
  final ValueNotifier<double> _travel = ValueNotifier(0.37);
  late final _ticker = createTicker(_onTick);
  double _last = 0;

  void _onTick(Duration elapsed) {
    final now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (now < _last) _last = now;
    if (now - _last < _frame) return;
    _travel.value += (now - _last) * (widget.rising ? -1 : 1);
    _last = now;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still && _ticker.isActive) {
      _ticker.stop();
    } else if (!still && !_ticker.isActive) {
      _last = 0;
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(R99Rain oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seed != widget.seed || oldWidget.density != widget.density) {
      _field = RainField(seed: widget.seed, density: widget.density);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _travel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: RainPainter(
            field: _field,
            travel: _travel,
            color: widget.color,
            stretch: widget.scale,
          ),
          size: Size.infinite,
        ),
      ),
    ),
  );
}
