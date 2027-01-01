import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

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

/// The printer's marks a button carries like a ticket: small triangles in the
/// top end corner and six dots below them.
void paintPrintMarks(
  Canvas canvas,
  Rect rect,
  Color mark, {
  int triangles = 2,
  bool rtl = false,
}) {
  // Smaller blocks have no room for them beside their label.
  if (rect.width < 90 || rect.height < 34) return;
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
        center: Offset(x(6.0 + (i % 3) * 3.4), rect.bottom - 6 - (i ~/ 3) * 3.4),
        width: 1.2,
        height: 1.2,
      ),
      dot,
    );
  }
}

/// The shape of a button whose shadow and focus ring lie outside of it. A
/// button with layers of its own is cut out along its shape, so this one
/// reaches further. It paints nothing itself, except a line it was given.
class R99ReachBorder extends OutlinedBorder {
  const R99ReachBorder({super.side, this.reach = 22});

  final double reach;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect.deflate(side.strokeInset));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect.inflate(reach));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width == 0) return;
    canvas.drawRect(rect.deflate(side.width / 2), side.toPaint());
  }

  @override
  R99ReachBorder copyWith({BorderSide? side}) =>
      R99ReachBorder(side: side ?? this.side, reach: reach);

  @override
  R99ReachBorder scale(double t) =>
      R99ReachBorder(side: side.scale(t), reach: reach);

  /// On the way to or from another interface the button has a colour that
  /// would fill the reach as well.
  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is R99ReachBorder
      ? R99ReachBorder(side: BorderSide.lerp(a.side, side, t), reach: reach)
      : R99ReachBorder(side: side, reach: t < 1 ? 0 : reach);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is R99ReachBorder
      ? b.lerpFrom(this, t)
      : R99ReachBorder(side: side, reach: t > 0 ? 0 : reach);

  @override
  bool operator ==(Object other) =>
      other is R99ReachBorder && other.side == side && other.reach == reach;

  @override
  int get hashCode => Object.hash(side, reach);
}

/// An index tab: a line under it, and light on its upper edge.
class R99TabBorder extends OutlinedBorder {
  const R99TabBorder({super.side, required this.light});

  final Color light;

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
    canvas.drawRect(
      Rect.fromLTWH(rect.left, rect.top, rect.width, 0.75),
      Paint()..color = light,
    );
    if (side.style == BorderStyle.none) return;
    canvas.drawRect(
      Rect.fromLTRB(
        rect.left,
        rect.bottom - side.width,
        rect.right,
        rect.bottom,
      ),
      Paint()..color = side.color,
    );
  }

  @override
  R99TabBorder copyWith({BorderSide? side}) =>
      R99TabBorder(side: side ?? this.side, light: light);

  @override
  R99TabBorder scale(double t) =>
      R99TabBorder(side: side.scale(t), light: light);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is R99TabBorder
      ? R99TabBorder(
          side: BorderSide.lerp(a.side, side, t),
          light: Color.lerp(a.light, light, t)!,
        )
      : super.lerpFrom(a, t);

  @override
  bool operator ==(Object other) =>
      other is R99TabBorder && other.side == side && other.light == light;

  @override
  int get hashCode => Object.hash(side, light);
}

/// A shallow tray for choices that belong together: a line around them, and
/// under it the shade of the wall that faces the lamp.
class R99TrayBorder extends OutlinedBorder {
  const R99TrayBorder({super.side, required this.shade});

  final Color shade;

  static const double _reach = 3;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect.deflate(side.strokeInset));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    paintHollow(canvas, rect, shade, _reach);
    if (side.style == BorderStyle.none) return;
    canvas.drawRect(rect.deflate(side.width / 2), side.toPaint());
  }

  @override
  R99TrayBorder copyWith({BorderSide? side}) =>
      R99TrayBorder(side: side ?? this.side, shade: shade);

  @override
  R99TrayBorder scale(double t) =>
      R99TrayBorder(side: side.scale(t), shade: shade);

  @override
  bool operator ==(Object other) =>
      other is R99TrayBorder && other.side == side && other.shade == shade;

  @override
  int get hashCode => Object.hash(side, shade);
}

/// The shade that the wall on the side of the lamp throws into a hollow. It is
/// gone after [reach].
void paintHollow(Canvas canvas, Rect rect, Color shade, double reach) {
  if (shade.a == 0) return;
  for (final (band, end, strength) in [
    (
      Rect.fromLTWH(rect.left, rect.top, rect.width, reach),
      Alignment.bottomCenter,
      1.0,
    ),
    (
      Rect.fromLTWH(rect.left, rect.top, reach, rect.height),
      Alignment.centerRight,
      0.7,
    ),
  ]) {
    canvas.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: -end,
          end: end,
          colors: [
            for (final part in [1.0, 0.36, 0.0])
              shade.withValues(alpha: shade.a * strength * part),
          ],
          stops: const [0, 0.4, 1],
        ).createShader(band),
    );
  }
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
