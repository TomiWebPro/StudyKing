import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

/// Hands of a dial, as clockwise turns from twelve.
@immutable
class DialTime {
  const DialTime({required this.hour, required this.minute});

  factory DialTime.of(DateTime time) =>
      DialTime.hours(time.hour % 12 + time.minute / 60 + time.second / 3600);

  /// Hands geared as on a real clock: twelve minute turns per hour turn.
  const DialTime.hours(double hours) : hour = hours / 12, minute = hours;

  final double hour;
  final double minute;

  @override
  bool operator ==(Object other) =>
      other is DialTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);
}

Offset _polar(Offset center, double turns, double radius) {
  final angle = turns * 2 * math.pi - math.pi / 2;
  return center + Offset(math.cos(angle), math.sin(angle)) * radius;
}

/// A slender hand with a counterweight, tapering to its tip.
void paintDialHand(
  Canvas canvas,
  Offset center,
  double turns, {
  required double length,
  required double width,
  required Paint paint,
}) {
  final tip = _polar(center, turns, length);
  final belly = _polar(center, turns, length * 0.22);
  final tail = _polar(center, turns + 0.5, length * 0.2);
  final side = _polar(Offset.zero, turns + 0.25, width / 2);
  canvas.drawPath(
    Path()
      ..moveTo(tail.dx, tail.dy)
      ..lineTo(belly.dx + side.dx, belly.dy + side.dy)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(belly.dx - side.dx, belly.dy - side.dy)
      ..close(),
    paint,
  );
}
