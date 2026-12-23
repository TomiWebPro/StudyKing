import 'dart:ui';

import 'package:studyking/core/widgets/r99/r99_rain.dart';

/// Where things are in the plates, as fractions of their size.
///
/// The numbers come from the renderer (`tool/r99_plates`). Whoever draws
/// something on a plate takes them from here: when the town was traced anew and
/// the clock went to another place, a copy that was forgotten had the hands
/// turn in the wall of the tower.
abstract final class R99Anchor {
  static const Offset clock = Offset(0.73201, 0.29399);

  /// In widths of the plate.
  static const double clockRadius = 0.01081;

  static const Rect window = Rect.fromLTRB(0.6042, 0.0759, 0.7710, 0.4676);

  /// Where the arch of the window begins.
  static const double spring = 0.2267;

  /// The bar that stands, and those that lie.
  static const (double, double) mullion = (0.6850, 0.6908);
  static const List<(double, double)> bars = [
    (0.2218, 0.2300),
    (0.3080, 0.3143),
    (0.3960, 0.4022),
  ];

  /// The glass, as fractions of the window.
  static final RainPane pane = RainPane(
    spring: (spring - window.top) / window.height,
    across: [
      for (final (from, to) in bars)
        (
          (from - window.top) / window.height,
          (to - window.top) / window.height,
        ),
    ],
    down: [
      (
        (mullion.$1 - window.left) / window.width,
        (mullion.$2 - window.left) / window.width,
      ),
    ],
  );
}
