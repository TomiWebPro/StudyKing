import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Closed diamond around [center].
Path r99Diamond(Offset center, double radius) => Path()
  ..moveTo(center.dx, center.dy - radius)
  ..lineTo(center.dx + radius, center.dy)
  ..lineTo(center.dx, center.dy + radius)
  ..lineTo(center.dx - radius, center.dy)
  ..close();

/// Four points and hollow sides, the upright arm a little longer.
Path r99Star(Offset center, double radius) {
  final tall = radius * 1.2;
  final waist = radius * 0.13;
  final path = Path()..moveTo(center.dx, center.dy - tall);
  void side(double sx, double sy, double x, double y) => path.quadraticBezierTo(
    center.dx + sx * waist,
    center.dy + sy * waist,
    center.dx + x,
    center.dy + y,
  );
  side(1, -1, radius, 0);
  side(1, 1, 0, tall);
  side(-1, 1, -radius, 0);
  side(-1, -1, 0, -tall);
  return path..close();
}

/// The printed hairline: one long stretch that breaks into two short ones.
/// The break has one size, so rules of any length look like one press.
void paintBrokenRule(
  Canvas canvas,
  Offset start,
  double width,
  Paint paint, {
  bool rtl = false,
}) {
  final tail = width < 260 ? width * 0.18 : 46.0;
  for (final (from, to) in [
    (0.0, width - tail),
    (width - tail * 0.84, width - tail * 0.44),
    (width - tail * 0.24, width),
  ]) {
    final a = start.dx + (rtl ? width - from : from);
    final b = start.dx + (rtl ? width - to : to);
    canvas.drawLine(Offset(a, start.dy), Offset(b, start.dy), paint);
  }
}

/// A block of content without a box: only a broken hairline over its top.
class R99RuleBorder extends ShapeBorder {
  const R99RuleBorder({required this.color});

  final Color color;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) =>
      paintBrokenRule(
        canvas,
        Offset(rect.left, rect.top + 0.5),
        rect.width,
        Paint()
          ..color = color
          ..strokeWidth = 1,
        rtl: textDirection == TextDirection.rtl,
      );

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) =>
      other is R99RuleBorder && other.color == color;

  @override
  int get hashCode => color.hashCode;
}

/// A frame that never closes: its four hairlines stop short of the corners.
class R99FrameBorder extends OutlinedBorder {
  const R99FrameBorder({super.side, this.gap = 9});

  final double gap;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.strokeInset);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect.deflate(side.strokeInset));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || rect.isEmpty) return;
    final box = rect.deflate(side.width / 2);
    final open = gap.clamp(0.0, box.shortestSide / 4);
    final paint = side.toPaint();
    canvas
      ..drawLine(
        box.topLeft.translate(open, 0),
        box.topRight.translate(-open, 0),
        paint,
      )
      ..drawLine(
        box.bottomLeft.translate(open, 0),
        box.bottomRight.translate(-open, 0),
        paint,
      )
      ..drawLine(
        box.topLeft.translate(0, open),
        box.bottomLeft.translate(0, -open),
        paint,
      )
      ..drawLine(
        box.topRight.translate(0, open),
        box.bottomRight.translate(0, -open),
        paint,
      );
  }

  @override
  R99FrameBorder copyWith({BorderSide? side, double? gap}) =>
      R99FrameBorder(side: side ?? this.side, gap: gap ?? this.gap);

  @override
  R99FrameBorder scale(double t) =>
      R99FrameBorder(side: side.scale(t), gap: gap * t);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is R99FrameBorder
      ? R99FrameBorder(
          side: BorderSide.lerp(a.side, side, t),
          gap: lerpDouble(a.gap, gap, t)!,
        )
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is R99FrameBorder
      ? R99FrameBorder(
          side: BorderSide.lerp(side, b.side, t),
          gap: lerpDouble(gap, b.gap, t)!,
        )
      : super.lerpTo(b, t);

  @override
  bool operator ==(Object other) =>
      other is R99FrameBorder && other.side == side && other.gap == gap;

  @override
  int get hashCode => Object.hash(side, gap);
}

/// A printed button: a square block with the printer's marks a ticket
/// carries, small triangles in the top end corner and six dots below them.
class R99PrintBorder extends OutlinedBorder {
  const R99PrintBorder({super.side, required this.mark, this.triangles = 2});

  final Color mark;
  final int triangles;

  static const _radius = Radius.circular(2);

  /// Smaller blocks have no room for marks beside their label.
  static const double _minWidth = 92;
  static const double _minHeight = 36;

  Path _path(Rect rect) =>
      Path()..addRRect(RRect.fromRectAndRadius(rect, _radius));

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _path(rect.deflate(side.strokeInset));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style != BorderStyle.none && side.width > 0) {
      canvas.drawPath(_path(rect.deflate(side.width / 2)), side.toPaint());
    }
    if (rect.width < _minWidth || rect.height < _minHeight) return;
    final rtl = textDirection == TextDirection.rtl;
    double x(double inset) => rtl ? rect.left + inset : rect.right - inset;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = mark;
    for (var i = 0; i < triangles; i++) {
      final center = x(8 + i * 7.5);
      canvas.drawPath(
        Path()
          ..moveTo(center - 2.7, rect.top + 5)
          ..lineTo(center + 2.7, rect.top + 5)
          ..lineTo(center, rect.top + 9)
          ..close(),
        line,
      );
    }
    final dot = Paint()..color = mark;
    for (var i = 0; i < 6; i++) {
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(
            x(6.0 + (i % 3) * 3.4),
            rect.bottom - 6 - (i ~/ 3) * 3.4,
          ),
          width: 1.2,
          height: 1.2,
        ),
        dot,
      );
    }
  }

  @override
  R99PrintBorder copyWith({BorderSide? side}) =>
      R99PrintBorder(side: side ?? this.side, mark: mark, triangles: triangles);

  @override
  R99PrintBorder scale(double t) => R99PrintBorder(
    side: side.scale(t),
    mark: mark.withValues(alpha: (mark.a * t).clamp(0, 1)),
    triangles: triangles,
  );

  @override
  bool operator ==(Object other) =>
      other is R99PrintBorder &&
      other.side == side &&
      other.mark == mark &&
      other.triangles == triangles;

  @override
  int get hashCode => Object.hash(side, mark, triangles);
}

/// A solid diamond inside an outlined one, a few degrees apart: the mark of
/// the current item. [open] draws the outer one out of the inner one.
void paintCurrentMark(
  Canvas canvas,
  Offset center,
  Color color, {
  double scale = 1,
  double open = 1,
}) {
  canvas.drawPath(r99Diamond(center, 3.8 * scale), Paint()..color = color);
  if (open <= 0) return;
  canvas
    ..save()
    ..translate(center.dx, center.dy)
    ..rotate(0.16 * open)
    ..drawPath(
      r99Diamond(Offset.zero, (3.8 + 4.8 * open) * scale),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = color.withValues(alpha: color.a * open.clamp(0, 1)),
    )
    ..restore();
}

/// Current item of the bottom bar: [paintCurrentMark] over the icon instead
/// of a filled pill behind it.
class R99NavMark extends ShapeBorder {
  const R99NavMark({required this.color});

  final Color color;

  static const double _gap = 5;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) =>
      paintCurrentMark(
        canvas,
        Offset(rect.center.dx, rect.top - _gap),
        color,
        scale: 0.8,
      );

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) => other is R99NavMark && other.color == color;

  @override
  int get hashCode => color.hashCode;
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
      r99Diamond(center, _radius),
      Paint()..color = color,
    );
  }
}
