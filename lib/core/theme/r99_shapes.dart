import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Square panel with one cut corner (top end), the only shape the 1999
/// interface uses. [ticks] adds short printer's marks inside the three square
/// corners.
class R99CutBorder extends OutlinedBorder {
  const R99CutBorder({super.side, this.cut = 12, this.ticks = false});

  final double cut;
  final bool ticks;

  Path _path(Rect rect, TextDirection? direction) {
    final size = cut.clamp(0.0, rect.shortestSide / 2);
    if (direction == TextDirection.rtl) {
      return Path()
        ..moveTo(rect.left + size, rect.top)
        ..lineTo(rect.right, rect.top)
        ..lineTo(rect.right, rect.bottom)
        ..lineTo(rect.left, rect.bottom)
        ..lineTo(rect.left, rect.top + size)
        ..close();
    }
    return Path()
      ..moveTo(rect.left, rect.top)
      ..lineTo(rect.right - size, rect.top)
      ..lineTo(rect.right, rect.top + size)
      ..lineTo(rect.right, rect.bottom)
      ..lineTo(rect.left, rect.bottom)
      ..close();
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.strokeInset);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _path(rect.deflate(side.strokeInset), textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      _path(rect, textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || rect.isEmpty) return;
    canvas.drawPath(
      _path(rect.deflate(side.width / 2), textDirection),
      side.toPaint(),
    );
    if (!ticks || rect.shortestSide < 48) return;
    final mark = side.copyWith(width: 1).toPaint();
    final box = rect.deflate(5);
    const arm = 7.0;
    final rtl = textDirection == TextDirection.rtl;
    void corner(Offset at, double dx, double dy) {
      canvas
        ..drawLine(at, at.translate(dx * arm, 0), mark)
        ..drawLine(at, at.translate(0, dy * arm), mark);
    }

    if (rtl) {
      corner(box.topRight, -1, 1);
    } else {
      corner(box.topLeft, 1, 1);
    }
    corner(box.bottomLeft, 1, -1);
    corner(box.bottomRight, -1, -1);
  }

  @override
  R99CutBorder copyWith({BorderSide? side, double? cut, bool? ticks}) =>
      R99CutBorder(
        side: side ?? this.side,
        cut: cut ?? this.cut,
        ticks: ticks ?? this.ticks,
      );

  @override
  R99CutBorder scale(double t) =>
      R99CutBorder(side: side.scale(t), cut: cut * t, ticks: ticks);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is R99CutBorder
      ? R99CutBorder(
          side: BorderSide.lerp(a.side, side, t),
          cut: lerpDouble(a.cut, cut, t)!,
          ticks: t < 0.5 ? a.ticks : ticks,
        )
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is R99CutBorder
      ? R99CutBorder(
          side: BorderSide.lerp(side, b.side, t),
          cut: lerpDouble(cut, b.cut, t)!,
          ticks: t < 0.5 ? ticks : b.ticks,
        )
      : super.lerpTo(b, t);

  @override
  bool operator ==(Object other) =>
      other is R99CutBorder &&
      other.side == side &&
      other.cut == cut &&
      other.ticks == ticks;

  @override
  int get hashCode => Object.hash(side, cut, ticks);
}

/// Navigation mark: a short accent line next to the icon instead of a filled
/// pill. The navigation bar scales its indicator horizontally, which makes
/// this line draw itself out from the middle.
class R99NavMark extends ShapeBorder {
  const R99NavMark({required this.color, this.above = true});

  final Color color;

  /// Above the icon in the bottom bar, below it in the rail.
  final bool above;

  static const double _width = 28;
  static const double _gap = 9;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final y = above ? rect.top - _gap : rect.bottom - 1;
    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(rect.center.dx, y),
        width: _width,
        height: 2,
      ),
      Paint()..color = color,
    );
  }

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) =>
      other is R99NavMark && other.color == color && other.above == above;

  @override
  int get hashCode => Object.hash(color, above);
}

/// Slider handle: a square turned on its point.
class R99DiamondThumb extends SliderComponentShape {
  const R99DiamondThumb();

  static const double _radius = 9;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(_radius * 2);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final color = ColorTween(
      begin: sliderTheme.disabledThumbColor,
      end: sliderTheme.thumbColor,
    ).evaluate(enableAnimation)!;
    context.canvas.drawPath(
      Path()
        ..moveTo(center.dx, center.dy - _radius)
        ..lineTo(center.dx + _radius, center.dy)
        ..lineTo(center.dx, center.dy + _radius)
        ..lineTo(center.dx - _radius, center.dy)
        ..close(),
      Paint()..color = color,
    );
  }
}
