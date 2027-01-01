import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

/// An arched window with its bars, as fractions of the box it fills.
///
/// Drops are cut where the glass ends, so the canvas does not have to be
/// clipped to that shape in every frame.
@immutable
class RainPane {
  const RainPane({
    required this.spring,
    this.across = const [],
    this.down = const [],
  });

  /// Where the arch begins, from the top.
  final double spring;

  /// The bars, each from one line to another: those that lie, from the top,
  /// and those that stand, from the left.
  final List<(double, double)> across, down;

  /// Calls [draw] with each part of the line from ([x], [y]) to ([u], [v])
  /// that is seen through the glass of a window of [size]. A part is given as
  /// two fractions of the line.
  void cut(
    Size size,
    double x,
    double y,
    double u,
    double v,
    void Function(double from, double to) draw,
  ) {
    // The glass has no dents, so the line is in it from one point to another.
    final x0 = x / size.width, y0 = y / size.height;
    final dx = u / size.width - x0, dy = v / size.height - y0;
    var from = 0.0, to = 1.0;
    void keep(double start, double way, double low, double high) {
      if (way == 0) {
        if (start < low || start > high) to = -1;
        return;
      }
      final a = (low - start) / way, b = (high - start) / way;
      from = math.max(from, math.min(a, b));
      to = math.min(to, math.max(a, b));
    }

    keep(x0, dx, 0, 1);
    keep(y0, dy, 0, 1);
    if (from >= to) return;
    // In the arch, where the ellipse is a circle of radius one.
    double inArch(double t) {
      final h = (y0 + dy * t - spring) / spring;
      if (h >= 0) return -1;
      final w = (x0 + dx * t) * 2 - 1;
      return w * w + h * h - 1;
    }

    final first = inArch(from) <= 0, last = inArch(to) <= 0;
    if (!first || !last) {
      final px = x0 * 2 - 1, py = (y0 - spring) / spring;
      final qx = dx * 2, qy = dy / spring;
      final a = qx * qx + qy * qy, b = px * qx + py * qy;
      final root = b * b - a * (px * px + py * py - 1);
      if (root <= 0) return;
      if (!first) from = math.max(from, (-b - math.sqrt(root)) / a);
      if (!last) to = math.min(to, (-b + math.sqrt(root)) / a);
      if (from >= to) return;
    }
    // What is left of it between the bars.
    void rest(double from, double to, int bar) {
      if (to - from < 1e-6) return;
      if (bar == across.length + down.length) return draw(from, to);
      final lies = bar < across.length;
      final (low, high) = lies ? across[bar] : down[bar - across.length];
      final start = lies ? y0 : x0, way = lies ? dy : dx;
      if (way == 0) {
        if (start <= low || start >= high) rest(from, to, bar + 1);
        return;
      }
      final a = (low - start) / way, b = (high - start) / way;
      rest(from, math.min(to, math.min(a, b)), bar + 1);
      rest(math.max(from, math.max(a, b)), to, bar + 1);
    }

    rest(from, to, 0);
  }
}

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
       // A drop may be seen in several panes.
       _points = Float32List(count * 4 * _parts) {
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
  static const int _parts = 4;

  void paint(
    Canvas canvas,
    Size size,
    Color color,
    double travel,
    double stretch,
    RainPane? pane,
  ) {
    final count = _seeds.length ~/ 3;
    var used = 0;
    void line(double x, double y, double u, double v) {
      if (used + 4 > _points.length) return;
      _points[used++] = x;
      _points[used++] = y;
      _points[used++] = u;
      _points[used++] = v;
    }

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
      final dx = -length * RainField.slant;
      if (pane == null) {
        line(x, y, x + dx, y + length);
      } else {
        pane.cut(
          size,
          x,
          y,
          x + dx,
          y + length,
          (a, b) =>
              line(x + dx * a, y + length * a, x + dx * b, y + length * b),
        );
      }
    }
    if (used == 0) return;
    // The ends are square: round ones are drawn one by one as shapes, and on
    // lines this thin nobody could tell.
    canvas.drawRawPoints(
      PointMode.lines,
      Float32List.sublistView(_points, 0, used),
      Paint()
        ..color = color.withValues(alpha: opacity * color.a)
        ..strokeWidth = width,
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
    RainPane? pane,
  }) {
    if (size.isEmpty) return;
    for (final plane in _planes) {
      plane.paint(canvas, size, color, travel, stretch, pane);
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
    this.pane,
  }) : super(repaint: travel);

  final RainField field;
  final ValueNotifier<double> travel;
  final Color color;
  final double stretch;
  final RainPane? pane;

  @override
  void paint(Canvas canvas, Size size) => field.paint(
    canvas,
    size,
    color: color,
    travel: travel.value,
    stretch: stretch,
    pane: pane,
  );

  @override
  bool shouldRepaint(RainPainter oldDelegate) =>
      oldDelegate.field != field ||
      oldDelegate.travel != travel ||
      oldDelegate.color != color ||
      oldDelegate.stretch != stretch ||
      oldDelegate.pane != pane;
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
    this.pane,
  });

  final Color color;
  final double density;
  final int seed;

  /// Length of the streaks: rain further away is shorter.
  final double scale;

  /// Rain that goes back up, the one thing wrong with an ordinary window.
  final bool rising;

  /// The window it is seen through. Without one it fills its box.
  final RainPane? pane;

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
            pane: widget.pane,
          ),
          size: Size.infinite,
        ),
      ),
    ),
  );
}
