import 'package:flutter/material.dart';
import 'package:studyking/core/theme/r99_style.dart';

/// Year in roman numerals, as on a colophon.
String romanYear(int year) {
  const values = [
    (1000, 'M'), (900, 'CM'), (500, 'D'), (400, 'CD'), (100, 'C'), (90, 'XC'),
    (50, 'L'),
    (40, 'XL'),
    (10, 'X'),
    (9, 'IX'),
    (5, 'V'),
    (4, 'IV'),
    (1, 'I'), //
  ];
  final buffer = StringBuffer();
  var rest = year;
  for (final (value, numeral) in values) {
    while (rest >= value) {
      buffer.write(numeral);
      rest -= value;
    }
  }
  return buffer.toString();
}

/// Section title of the 1999 interface: wide capitals over a hairline whose
/// first stretch is drawn in the accent.
class R99Heading extends StatelessWidget {
  const R99Heading({
    super.key,
    required this.style,
    required this.title,
    this.leading,
    this.trailing,
    this.headingLevel = 2,
  });

  final R99Style style;
  final String title;
  final Widget? leading;
  final Widget? trailing;
  final int headingLevel;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.titleSmall;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 10,
          children: [
            ?leading,
            Expanded(
              child: Semantics(
                headingLevel: headingLevel,
                child: Text(
                  title.toUpperCase(),
                  semanticsLabel: title,
                  style: base?.copyWith(
                    letterSpacing: (base.fontSize ?? 16) * 0.14,
                    height: 1.3,
                  ),
                ),
              ),
            ),
            ?trailing,
          ],
        ),
        const SizedBox(height: 8),
        CustomPaint(
          painter: _RulePainter(style: style, rtl: _isRtl(context)),
          size: const Size.fromHeight(2),
        ),
      ],
    );
  }

  static bool _isRtl(BuildContext context) =>
      Directionality.of(context) == TextDirection.rtl;
}

class _RulePainter extends CustomPainter {
  const _RulePainter({required this.style, required this.rtl});

  final R99Style style;
  final bool rtl;

  static const double _lead = 36;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..drawRect(
        Rect.fromLTWH(0, size.height - 1, size.width, 1),
        Paint()..color = style.line,
      )
      ..drawRect(
        Rect.fromLTWH(rtl ? size.width - _lead : 0, 0, _lead, size.height),
        Paint()..color = style.accent,
      );
  }

  @override
  bool shouldRepaint(_RulePainter oldDelegate) =>
      oldDelegate.style != style || oldDelegate.rtl != rtl;
}

/// Small capitals read from bottom to top along an edge. Decorative.
class R99Spine extends StatelessWidget {
  const R99Spine({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RotatedBox(
      quarterTurns: 3,
      child: Text(
        text.toUpperCase(),
        maxLines: 1,
        softWrap: false,
        textScaler: TextScaler.noScaling,
        style: R99Type.kicker(color, size: 10),
      ),
    ),
  );
}

/// The app's plate: a monogram in a square turned on its point.
class R99Emblem extends StatelessWidget {
  const R99Emblem({super.key, required this.style, this.size = 48});

  final R99Style style;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(size),
      painter: _EmblemPainter(style: style),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: Text(
            'SK',
            textScaler: TextScaler.noScaling,
            style: R99Type.style(
              size: size * 0.3,
              color: style.text,
              weight: FontWeight.w600,
              spacing: size * 0.02,
              height: 1,
            ),
          ),
        ),
      ),
    ),
  );
}

class _EmblemPainter extends CustomPainter {
  const _EmblemPainter({required this.style});

  final R99Style style;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final line = Paint()..style = PaintingStyle.stroke;
    void diamond(double radius, Color color, double width) => canvas.drawPath(
      Path()
        ..moveTo(center.dx, center.dy - radius)
        ..lineTo(center.dx + radius, center.dy)
        ..lineTo(center.dx, center.dy + radius)
        ..lineTo(center.dx - radius, center.dy)
        ..close(),
      line
        ..color = color
        ..strokeWidth = width,
    );
    diamond(size.width / 2 - 0.5, style.lineStrong, 1);
    diamond(size.width / 2 - 4.5, style.accent, 1.4);
  }

  @override
  bool shouldRepaint(_EmblemPainter oldDelegate) => oldDelegate.style != style;
}
