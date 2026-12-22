import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_style.dart';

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

/// The large line-drawn dial with roman numerals.
///
/// Numerals are laid out once per radius, because this is painted on every
/// frame of the rewind.
class RomanDial {
  RomanDial({required this.radius, required this.color})
    : _numerals = [
        for (final numeral in _roman)
          TextPainter(
            text: TextSpan(
              text: numeral,
              style: R99Type.style(
                size: radius * 0.13,
                color: color,
                weight: FontWeight.w600,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(),
      ];

  static const _roman = [
    'XII', 'I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X', 'XI', //
  ];

  final double radius;
  final Color color;
  final List<TextPainter> _numerals;

  void paint(Canvas canvas, Offset center) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color.withValues(alpha: color.a * 0.55);
    canvas
      ..drawCircle(center, radius, line..strokeWidth = 1.4)
      ..drawCircle(center, radius * 0.965, line..strokeWidth = 0.8)
      ..drawCircle(center, radius * 0.72, line)
      ..drawCircle(center, radius * 0.7, line);

    for (var i = 0; i < 60; i++) {
      final hour = i % 5 == 0;
      canvas.drawLine(
        _polar(center, i / 60, radius * 0.965),
        _polar(center, i / 60, radius * (hour ? 0.915 : 0.94)),
        line..strokeWidth = hour ? 2 : 0.8,
      );
    }

    for (var i = 0; i < 12; i++) {
      final text = _numerals[i];
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..rotate(i / 12 * 2 * math.pi)
        ..translate(-text.width / 2, -radius * 0.82 - text.height / 2);
      text.paint(canvas, Offset.zero);
      canvas.restore();
    }
  }

  void dispose() {
    for (final numeral in _numerals) {
      numeral.dispose();
    }
  }
}
