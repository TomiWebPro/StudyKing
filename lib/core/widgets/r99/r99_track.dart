import 'package:flutter/foundation.dart';

/// A movement told by where a thing is at a few moments, and how fast.
///
/// One curve over a whole move gives everything the same soft start and stop.
/// Here each stretch hands its speed to the next one, so a thing can start
/// late, run, and fall into its place without a seam.
@immutable
class R99Track {
  const R99Track(this.knots);

  /// Time in milliseconds, place, and speed per second, in order of time.
  final List<(double, double, double)> knots;

  /// The place at [ms]. Before the first and after the last knot the thing
  /// goes on with the speed it has there.
  double at(double ms) => _read(ms).$1;

  /// The speed per second at [ms].
  double speedAt(double ms) => _read(ms).$2;

  (double, double) _read(double ms) {
    final first = knots.first, last = knots.last;
    if (ms <= first.$1) {
      return (first.$2 + first.$3 * (ms - first.$1) / 1000, first.$3);
    }
    if (ms >= last.$1) {
      return (last.$2 + last.$3 * (ms - last.$1) / 1000, last.$3);
    }
    var i = 1;
    while (knots[i].$1 < ms) {
      i++;
    }
    final (from, a, va) = knots[i - 1];
    final (to, b, vb) = knots[i];
    final span = (to - from) / 1000, x = (ms - from) / (to - from);
    final p = va * span, q = vb * span;
    final c = 3 * (b - a) - 2 * p - q, d = 2 * (a - b) + p + q;
    return (
      a + x * (p + x * (c + x * d)),
      (p + x * (2 * c + x * 3 * d)) / span,
    );
  }
}

/// From 0 to 1 while [ms] goes from [from] to [to], soft at both ends. The two
/// may stand the other way round.
double r99Ramp(double ms, double from, double to) {
  final x = ((ms - from) / (to - from)).clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}
