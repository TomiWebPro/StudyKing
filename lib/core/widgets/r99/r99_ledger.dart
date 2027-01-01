import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';

/// The ordinal of an entry, `01/`, in the second voice. The order is already
/// told by the list itself, so it is decoration for assistive technology.
class R99Index extends StatelessWidget {
  const R99Index(this.order, {super.key, required this.color, this.size = 15});

  final int order;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Text(
      '${'$order'.padLeft(2, '0')}/',
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
      maxLines: 1,
      softWrap: false,
      style: R99Type.voice(color, size: size),
    ),
  );
}

/// An entry of a catalogue: a hairline above, the ordinal, a strip of the
/// entry's own cloth, its name, and what is worth knowing about it on the
/// right. Pointing at it inks the hairline again from the start.
///
/// The caller supplies the button semantics when it needs a label of its own.
class R99LedgerRow extends StatefulWidget {
  const R99LedgerRow({
    super.key,
    required this.style,
    required this.title,
    this.order,
    this.cloth,
    this.volume,
    this.icon,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.dense = false,
  });

  final R99Style style;
  final int? order;
  final String title;
  final Widget? subtitle;

  /// Colour of the binding, for entries that have one.
  final Color? cloth;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// A disabled entry can still be tapped, to learn why.
  final bool enabled;

  /// Which volume the [cloth] belongs to, see [R99Spine.tag].
  final Object? volume;

  /// For plain facts, which nobody has to hit with a finger.
  final bool dense;

  @override
  State<R99LedgerRow> createState() => _R99LedgerRowState();
}

class _R99LedgerRowState extends State<R99LedgerRow> {
  bool _hovered = false;
  bool _focused = false;

  void _use() {
    // The pointer is gone when the page comes back, and nobody says so.
    setState(() => _hovered = false);
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    // A lazy list does not build its entries again when the light changes, so
    // the entry looks for itself.
    final style = R99Style.maybeOf(context) ?? widget.style;
    final text = Theme.of(context).textTheme;
    final lit = _hovered || _focused;
    final still = MediaQuery.disableAnimationsOf(context);
    final faint = lit ? style.accentText : style.textFaint;
    // Very large type on a narrow page: the name needs the width more than
    // its ornaments do.
    final tight =
        MediaQuery.textScalerOf(context).scale(16) > 24 &&
        MediaQuery.sizeOf(context).width < 480;
    final icon = tight ? null : widget.icon;
    final cloth = widget.cloth;
    final order = tight ? null : widget.order;
    return InkWell(
      onTap: widget.onTap == null ? null : _use,
      onHover: (value) => setState(() => _hovered = value),
      onFocusChange: (value) => setState(() => _focused = value),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: lit ? 1 : 0),
        duration: still ? Duration.zero : R99Motion.hover,
        curve: Curves.easeOutCubic,
        builder: (context, t, child) => CustomPaint(
          foregroundPainter: _EntryRulePainter(
            base: style.lineStrong,
            drawn: style.accentText,
            t: t,
            rtl: Directionality.of(context) == TextDirection.rtl,
          ),
          child: child,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: widget.dense ? 52 : 72),
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              order == null && cloth == null ? 0 : 4,
              widget.dense ? 11 : 16,
              widget.onTap == null ? 0 : 6,
              widget.dense ? 11 : 16,
            ),
            child: Row(
              children: [
                if (order != null)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 38),
                    child: R99Index(order, color: faint),
                  ),
                if (cloth != null) ...[
                  R99Spine(color: cloth, tag: widget.volume),
                  const SizedBox(width: 16),
                ],
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 20,
                    color: widget.enabled ? style.camel : style.textFaint,
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style:
                            (widget.dense ? text.bodyLarge : text.titleMedium)
                                ?.copyWith(
                                  color: widget.enabled
                                      ? style.text
                                      : style.textMuted,
                                ),
                      ),
                      if (widget.subtitle case final subtitle?)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: DefaultTextStyle.merge(
                            style: text.bodySmall?.copyWith(
                              color: style.textMuted,
                            ),
                            child: subtitle,
                          ),
                        ),
                    ],
                  ),
                ),
                if (widget.trailing case final trailing?) ...[
                  const SizedBox(width: 12),
                  trailing,
                ],
                if (widget.onTap != null) ...[
                  const SizedBox(width: 14),
                  R99Chevrons(
                    color: widget.enabled ? style.accentText : style.textFaint,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EntryRulePainter extends CustomPainter {
  const _EntryRulePainter({
    required this.base,
    required this.drawn,
    required this.t,
    required this.rtl,
  });

  final Color base;
  final Color drawn;
  final double t;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    paintBrokenRule(
      canvas,
      const Offset(0, 0.5),
      size.width,
      Paint()
        ..color = base
        ..strokeWidth = 1,
      rtl: rtl,
    );
    if (t == 0) return;
    final reach = math.max(0.0, size.width - 46) * t;
    canvas.drawLine(
      Offset(rtl ? size.width : 0, 0.8),
      Offset(rtl ? size.width - reach : reach, 0.8),
      Paint()
        ..color = drawn
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(_EntryRulePainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.base != base ||
      oldDelegate.drawn != drawn ||
      oldDelegate.rtl != rtl;
}

/// The back of a bound volume: a strip of cloth with two raised bands.
class R99Spine extends StatelessWidget {
  const R99Spine({
    super.key,
    required this.color,
    this.width = 11,
    this.height = 40,
    this.tag,
  });

  final Color color;
  final double width;
  final double height;

  /// Which volume this is. The same one on the next page is this one, taken
  /// off the shelf: it flies there.
  final Object? tag;

  /// Screen colours are dyes: with less of it, and a little umber, they are
  /// cloth. The hue stays, so two subjects can still be told apart.
  static Color clothOf(Color dye) {
    final color = HSLColor.fromColor(dye);
    final matt = color
        .withSaturation(color.saturation * 0.62)
        .withLightness(color.lightness.clamp(0.26, 0.5))
        .toColor();
    return Color.alphaBlend(const Color(0x3D3A2A1C), matt);
  }

  @override
  Widget build(BuildContext context) {
    final volume = CustomPaint(
      size: Size(width, height),
      painter: _SpinePainter(clothOf(color)),
    );
    final tag = this.tag;
    return tag == null ? volume : Hero(tag: ('r99-volume', tag), child: volume);
  }
}

class _SpinePainter extends CustomPainter {
  const _SpinePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: [
            Color.lerp(color, Colors.black, 0.34)!,
            color,
            Color.lerp(color, Colors.white, 0.16)!,
            Color.lerp(color, Colors.black, 0.28)!,
          ],
          stops: const [0, 0.34, 0.56, 1],
        ).createShader(rect),
    );
    final band = Paint()
      ..color = const Color(0xFFD9BB7A).withValues(alpha: 0.85)
      ..strokeWidth = 1;
    for (final y in [0.16, 0.22, 0.8]) {
      canvas.drawLine(
        Offset(0, size.height * y),
        Offset(size.width, size.height * y),
        band,
      );
    }
  }

  @override
  bool shouldRepaint(_SpinePainter oldDelegate) => oldDelegate.color != color;
}

/// Lets a list that ends above a button run out into [ground] instead of
/// being cut through a line of text.
class R99FootFade extends StatelessWidget {
  const R99FootFade({super.key, required this.ground, required this.child});

  final Color ground;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.bottomCenter,
        end: const Alignment(0, 0.84),
        colors: [ground, ground.withValues(alpha: 0)],
      ),
    ),
    child: child,
  );
}

/// A number worth reading from across the room, with its name under it.
class R99Figure extends StatelessWidget {
  const R99Figure({
    super.key,
    required this.style,
    required this.value,
    required this.label,
    this.unit,
    this.color,
    this.scale = 1,
    this.minLabelHeight = 0,
    this.ruled = true,
  });

  final R99Style style;
  final String value;
  final String? unit;
  final String label;
  final Color? color;

  /// Shared by neighbours, so that a long value does not shrink alone.
  final double scale;
  final double minLabelHeight;

  /// A hairline above, for figures that stand on their own.
  final bool ruled;

  /// The letters of [value], for callers that have to measure it.
  static TextStyle valueStyle(BuildContext context, R99Style style) =>
      R99Type.style(
        size: (Theme.of(context).textTheme.titleLarge?.fontSize ?? 22) * 1.62,
        color: style.text,
        weight: FontWeight.w600,
        height: 1.1,
        features: R99Type.tabular,
      );

  /// The [scale] at which each of [values] fits into a figure [width] wide.
  static double scaleToFit(
    BuildContext context,
    R99Style style,
    List<String> values,
    double width,
  ) {
    var widest = 0.0;
    for (final value in values) {
      final painter = TextPainter(
        text: TextSpan(text: value, style: valueStyle(context, style)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    // The figure keeps some space to its neighbour.
    final inside = width - 8;
    return widest <= inside || inside <= 0 ? 1 : inside / widest;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text.rich(
            TextSpan(
              text: value,
              style: valueStyle(
                context,
                style,
              ).apply(color: color, fontSizeFactor: scale),
              children: [
                if (unit case final unit?)
                  TextSpan(
                    text: unit,
                    style: text.labelLarge?.copyWith(color: style.textMuted),
                  ),
              ],
            ),
            maxLines: 1,
            softWrap: false,
          ),
        ),
        const SizedBox(height: 4),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: minLabelHeight),
          child: Text(
            label,
            style: text.bodySmall?.copyWith(color: style.textMuted),
          ),
        ),
      ],
    );
    if (!ruled) return column;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: R99RuleBorder(color: style.lineStrong),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(0, 14, 8, 10),
        child: column,
      ),
    );
  }
}

/// A mark to choose with: an open diamond, filled once it is the chosen one.
class R99Choice extends StatelessWidget {
  const R99Choice({super.key, required this.selected, required this.color});

  final bool selected;
  final Color color;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: selected ? 1 : 0),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : R99Motion.press,
    builder: (context, t, _) => CustomPaint(
      size: const Size.square(22),
      painter: _ChoicePainter(color: color, t: t),
    ),
  );
}

class _ChoicePainter extends CustomPainter {
  const _ChoicePainter({required this.color, required this.t});

  final Color color;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    canvas.drawPath(
      r99Diamond(center, 9.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = color,
    );
    if (t > 0) {
      canvas.drawPath(r99Diamond(center, 5.2 * t), Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_ChoicePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.t != t;
}

/// A result pressed onto the page with a rubber stamp, a little askew. It
/// repeats a figure that is also printed, so it is only decoration.
class R99Stamp extends StatelessWidget {
  const R99Stamp({
    super.key,
    required this.style,
    required this.value,
    required this.date,
    this.size = 168,
  });

  final R99Style style;
  final String value;
  final String date;
  final double size;

  @override
  Widget build(BuildContext context) {
    final stamp = ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _StampPainter(style.accentText),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'READING ROOM',
                textScaler: TextScaler.noScaling,
                style: R99Type.micro(style.accentText, size: size * 0.05),
              ),
              SizedBox(height: size * 0.02),
              SizedBox(
                width: size * 0.62,
                child: FittedBox(
                  child: Text(
                    value,
                    maxLines: 1,
                    textScaler: TextScaler.noScaling,
                    style: R99Type.style(
                      size: size * 0.27,
                      color: style.accentText,
                      weight: FontWeight.w600,
                      height: 1.05,
                    ),
                  ),
                ),
              ),
              SizedBox(height: size * 0.02),
              Text(
                date,
                textScaler: TextScaler.noScaling,
                style: R99Type.micro(style.accentText, size: size * 0.05),
              ),
            ],
          ),
        ),
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      return Transform.rotate(angle: _askew, child: stamp);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 620),
      builder: (context, t, child) {
        // The page is read first, then the stamp comes down.
        final fall = Curves.easeOutQuart.transform(
          ((t - 0.5) * 2).clamp(0.0, 1.0),
        );
        return Opacity(
          opacity: fall,
          child: Transform.rotate(
            angle: _askew * (2 - fall),
            child: Transform.scale(scale: 1.32 - 0.32 * fall, child: child),
          ),
        );
      },
      child: stamp,
    );
  }

  static const double _askew = -0.15;
}

class _StampPainter extends CustomPainter {
  const _StampPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = color;
    // The pad was not inked evenly: the ring misses two short pieces.
    for (final (r, width, gaps) in [
      (radius * 0.95, 2.4, const [(0.4, 5.1), (5.24, 6.55)]),
      (radius * 0.84, 1.0, const [(-0.6, 2.2), (2.3, 5.55)]),
    ]) {
      for (final (from, to) in gaps) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: r),
          from,
          to - from,
          false,
          line..strokeWidth = width,
        );
      }
    }
    for (final side in [-1.0, 1.0]) {
      canvas.drawPath(
        r99Star(center + Offset(side * radius * 0.7, 0), radius * 0.055),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_StampPainter oldDelegate) => oldDelegate.color != color;
}

/// The face of a clock for a stretch of time: sixty marks, those still to
/// come lit, and the ring of the present between them.
class R99CountRing extends StatelessWidget {
  const R99CountRing({
    super.key,
    required this.style,
    required this.progress,
    required this.color,
    this.child,
  });

  final R99Style style;

  /// How much of the time has passed, 0 to 1.
  final double progress;
  final Color color;
  final Widget? child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _CountRingPainter(
      progress: progress.clamp(0.0, 1.0),
      lit: style.camel,
      dim: style.lineStrong,
      mark: color,
    ),
    child: child,
  );
}

class _CountRingPainter extends CustomPainter {
  const _CountRingPainter({
    required this.progress,
    required this.lit,
    required this.dim,
    required this.mark,
  });

  final double progress;
  final Color lit;
  final Color dim;
  final Color mark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.shortestSide / 2 - 9;
    Offset at(double turn, double radius) =>
        center + Offset.fromDirection(turn * 2 * math.pi - math.pi / 2, radius);
    for (var i = 0; i < 60; i++) {
      final hour = i % 5 == 0;
      final gone = i / 60 < progress;
      canvas.drawLine(
        at(i / 60, outer),
        at(i / 60, outer - (hour ? 15 : 8)),
        Paint()
          ..color = gone ? dim : lit
          ..strokeWidth = hour ? 2 : 1.1,
      );
    }
    final here = at(progress, outer - 4);
    canvas
      ..drawCircle(
        here,
        8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = mark,
      )
      ..drawCircle(here, 3.4, Paint()..color = mark);
  }

  @override
  bool shouldRepaint(_CountRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.lit != lit ||
      oldDelegate.dim != dim ||
      oldDelegate.mark != mark;
}
