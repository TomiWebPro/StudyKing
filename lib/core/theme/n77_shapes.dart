import 'dart:math' as math;
import 'dart:ui' show ClipOp, lerpDouble;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

/// How much is cut from each corner of a box, at 45 degrees.
@immutable
class N77Cuts {
  const N77Cuts({
    this.topLeft = 0,
    this.topRight = 0,
    this.bottomRight = 0,
    this.bottomLeft = 0,
  });

  /// Two corners across from each other, as in the letters of the interface.
  const N77Cuts.across(double cut)
    : topLeft = cut,
      topRight = 0,
      bottomRight = cut,
      bottomLeft = 0;

  /// Only the corner where a page of text ends.
  const N77Cuts.end(double cut)
    : topLeft = 0,
      topRight = 0,
      bottomRight = cut,
      bottomLeft = 0;

  final double topLeft, topRight, bottomRight, bottomLeft;

  /// The outline of [rect] without its corners. They never meet, however small
  /// it is.
  Path path(Rect rect, {bool rtl = false}) {
    final most = math.max(0.0, rect.shortestSide) / 2;
    double of(double left, double right) => math.min(rtl ? right : left, most);
    final tl = of(topLeft, topRight), tr = of(topRight, topLeft);
    final bl = of(bottomLeft, bottomRight), br = of(bottomRight, bottomLeft);
    return Path()
      ..moveTo(rect.left + tl, rect.top)
      ..lineTo(rect.right - tr, rect.top)
      ..lineTo(rect.right, rect.top + tr)
      ..lineTo(rect.right, rect.bottom - br)
      ..lineTo(rect.right - br, rect.bottom)
      ..lineTo(rect.left + bl, rect.bottom)
      ..lineTo(rect.left, rect.bottom - bl)
      ..lineTo(rect.left, rect.top + tl)
      ..close();
  }

  /// The cuts of a line [by] further in, which stays parallel to this one.
  N77Cuts inset(double by) {
    double less(double cut) =>
        cut == 0 ? 0 : math.max(0, cut - by * (2 - math.sqrt2));
    return N77Cuts(
      topLeft: less(topLeft),
      topRight: less(topRight),
      bottomRight: less(bottomRight),
      bottomLeft: less(bottomLeft),
    );
  }

  static N77Cuts lerp(N77Cuts a, N77Cuts b, double t) => N77Cuts(
    topLeft: lerpDouble(a.topLeft, b.topLeft, t)!,
    topRight: lerpDouble(a.topRight, b.topRight, t)!,
    bottomRight: lerpDouble(a.bottomRight, b.bottomRight, t)!,
    bottomLeft: lerpDouble(a.bottomLeft, b.bottomLeft, t)!,
  );

  N77Cuts operator *(double by) => N77Cuts(
    topLeft: topLeft * by,
    topRight: topRight * by,
    bottomRight: bottomRight * by,
    bottomLeft: bottomLeft * by,
  );

  @override
  bool operator ==(Object other) =>
      other is N77Cuts &&
      other.topLeft == topLeft &&
      other.topRight == topRight &&
      other.bottomRight == bottomRight &&
      other.bottomLeft == bottomLeft;

  @override
  int get hashCode => Object.hash(topLeft, topRight, bottomRight, bottomLeft);
}

/// A panel with cut corners. Its edge follows the cut.
class N77CutBorder extends OutlinedBorder {
  const N77CutBorder({super.side, this.cuts = const N77Cuts.across(10)});

  final N77Cuts cuts;

  Path _path(Rect rect, double inset, TextDirection? direction) => cuts
      .inset(inset)
      .path(rect.deflate(inset), rtl: direction == TextDirection.rtl);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _path(rect, side.strokeInset, textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      _path(rect, 0, textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width == 0) return;
    canvas.drawPath(
      _path(rect, side.strokeInset - side.width / 2, textDirection),
      side.toPaint()..strokeJoin = StrokeJoin.miter,
    );
  }

  @override
  N77CutBorder copyWith({BorderSide? side, N77Cuts? cuts}) =>
      N77CutBorder(side: side ?? this.side, cuts: cuts ?? this.cuts);

  @override
  N77CutBorder scale(double t) =>
      N77CutBorder(side: side.scale(t), cuts: cuts * t);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is N77CutBorder
      ? N77CutBorder(
          side: BorderSide.lerp(a.side, side, t),
          cuts: N77Cuts.lerp(a.cuts, cuts, t),
        )
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is N77CutBorder
      ? N77CutBorder(
          side: BorderSide.lerp(side, b.side, t),
          cuts: N77Cuts.lerp(cuts, b.cuts, t),
        )
      : super.lerpTo(b, t);

  @override
  bool operator ==(Object other) =>
      other is N77CutBorder &&
      other.runtimeType == runtimeType &&
      other.side == side &&
      other.cuts == cuts;

  @override
  int get hashCode => Object.hash(side, cuts);
}

/// The frame of a dialog: cut across, with a bar of light on the edge where
/// the first line of it begins.
class N77FrameBorder extends N77CutBorder {
  const N77FrameBorder({super.side, super.cuts, required this.light});

  final Color light;

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    super.paint(canvas, rect, textDirection: textDirection);
    final rtl = textDirection == TextDirection.rtl;
    final from = cuts.topLeft + 10, long = math.min(56.0, rect.width / 4);
    final left = rtl ? rect.right - from - long : rect.left + from;
    canvas.drawRect(
      Rect.fromLTWH(left, rect.top, long, 3),
      Paint()..color = light,
    );
  }

  @override
  N77FrameBorder copyWith({BorderSide? side, N77Cuts? cuts}) => N77FrameBorder(
    side: side ?? this.side,
    cuts: cuts ?? this.cuts,
    light: light,
  );

  @override
  N77FrameBorder scale(double t) => N77FrameBorder(
    side: side.scale(t),
    cuts: cuts * t,
    light: light.withValues(alpha: (light.a * t).clamp(0, 1)),
  );

  @override
  bool operator ==(Object other) =>
      super == other && other is N77FrameBorder && other.light == light;

  @override
  int get hashCode => Object.hash(super.hashCode, light);
}

/// The outline of a field to write in.
class N77InputBorder extends OutlineInputBorder {
  const N77InputBorder({super.borderSide, this.cut = 8})
    : super(borderRadius: BorderRadius.zero, gapPadding: 4);

  final double cut;

  N77Cuts get _cuts => N77Cuts.end(cut);

  @override
  N77InputBorder copyWith({
    BorderSide? borderSide,
    BorderRadius? borderRadius,
    double? gapPadding,
  }) => N77InputBorder(borderSide: borderSide ?? this.borderSide, cut: cut);

  @override
  N77InputBorder scale(double t) =>
      N77InputBorder(borderSide: borderSide.scale(t), cut: cut * t);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is N77InputBorder
      ? N77InputBorder(
          borderSide: BorderSide.lerp(a.borderSide, borderSide, t),
          cut: lerpDouble(a.cut, cut, t)!,
        )
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is N77InputBorder
      ? N77InputBorder(
          borderSide: BorderSide.lerp(borderSide, b.borderSide, t),
          cut: lerpDouble(cut, b.cut, t)!,
        )
      : super.lerpTo(b, t);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      _cuts.path(rect, rtl: textDirection == TextDirection.rtl);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _cuts
      .inset(borderSide.width)
      .path(
        rect.deflate(borderSide.width),
        rtl: textDirection == TextDirection.rtl,
      );

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) {
    if (borderSide.style == BorderStyle.none) return;
    final outline = _cuts
        .inset(borderSide.width / 2)
        .path(
          rect.deflate(borderSide.width / 2),
          rtl: textDirection == TextDirection.rtl,
        );
    canvas.save();
    if (gapStart != null && gapExtent > 0 && gapPercentage > 0) {
      // The label stands in the edge.
      final long = (gapExtent + gapPadding * 2) * gapPercentage;
      final from = textDirection == TextDirection.rtl
          ? gapStart + gapPadding - long
          : gapStart - gapPadding;
      canvas.clipRect(
        Rect.fromLTWH(from, rect.top - 2, long, 6),
        clipOp: ClipOp.difference,
      );
    }
    canvas
      ..drawPath(outline, borderSide.toPaint()..strokeJoin = StrokeJoin.miter)
      ..restore();
  }

  @override
  bool operator ==(Object other) =>
      other is N77InputBorder &&
      other.borderSide == borderSide &&
      other.cut == cut;

  @override
  int get hashCode => Object.hash(borderSide, cut);
}

/// Slider handle: an upright key with two corners cut.
class N77KeyThumb extends SliderComponentShape {
  const N77KeyThumb();

  static const Size _size = Size(12, 22);

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => _size;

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
      const N77Cuts.across(5).path(
        Rect.fromCenter(
          center: center,
          width: _size.width,
          height: _size.height,
        ),
      ),
      Paint()..color = color,
    );
  }
}

/// The bar of light over the current tab, with its end cut.
class N77TabLight extends Decoration {
  const N77TabLight({required this.color, required this.fill});

  final Color color, fill;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _TabLightPainter(this);

  @override
  bool operator ==(Object other) =>
      other is N77TabLight && other.color == color && other.fill == fill;

  @override
  int get hashCode => Object.hash(color, fill);
}

class _TabLightPainter extends BoxPainter {
  const _TabLightPainter(this.tab);

  final N77TabLight tab;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final rect = offset & configuration.size!;
    final rtl = configuration.textDirection == TextDirection.rtl;
    canvas
      ..drawPath(
        const N77Cuts(topRight: 12).path(rect, rtl: rtl),
        Paint()..color = tab.fill,
      )
      ..drawRect(
        Rect.fromLTWH(rect.left, rect.bottom - 3, rect.width, 3),
        Paint()..color = tab.color,
      );
  }
}
