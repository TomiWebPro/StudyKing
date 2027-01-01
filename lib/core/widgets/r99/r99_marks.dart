import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/r99_shapes.dart';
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

/// Section title of the 1999 interface: camel letters, and a hairline only
/// where the section has none of its own above it.
class R99Heading extends StatelessWidget {
  const R99Heading({
    super.key,
    required this.style,
    required this.title,
    this.leading,
    this.trailing,
    this.headingLevel = 2,
    this.ruled = false,
  });

  final R99Style style;
  final String title;
  final Widget? leading;
  final Widget? trailing;
  final int headingLevel;
  final bool ruled;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.titleMedium;
    final row = Row(
      spacing: 10,
      children: [
        ?leading,
        Expanded(
          child: Semantics(
            headingLevel: headingLevel,
            child: Text(
              title,
              style: base?.copyWith(
                color: style.camel,
                letterSpacing: 0.4,
                height: 1.3,
              ),
            ),
          ),
        ),
        ?trailing,
      ],
    );
    // Without a line of its own it needs air to part it from what is above.
    if (!ruled) {
      return Padding(padding: const EdgeInsets.only(top: 8), child: row);
    }
    return CustomPaint(
      foregroundPainter: _RulePainter(
        color: style.lineStrong,
        rtl: Directionality.of(context) == TextDirection.rtl,
      ),
      child: Padding(padding: const EdgeInsets.only(bottom: 9), child: row),
    );
  }
}

class _RulePainter extends CustomPainter {
  const _RulePainter({required this.color, required this.rtl});

  final Color color;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) => paintBrokenRule(
    canvas,
    Offset(0, size.height - 0.5),
    size.width,
    Paint()
      ..color = color
      ..strokeWidth = 1,
    rtl: rtl,
  );

  @override
  bool shouldRepaint(_RulePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.rtl != rtl;
}

/// Something is on its way: a diamond that is lit and goes out again. Only
/// its light changes, and it stands still when motion is not wanted.
class R99Pulse extends StatefulWidget {
  const R99Pulse({super.key, required this.color, this.size = 30});

  final Color color;
  final double size;

  @override
  State<R99Pulse> createState() => _R99PulseState();
}

class _R99PulseState extends State<R99Pulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _light = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    value: 1,
    lowerBound: 0.2,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _light
        ..stop()
        ..value = 1;
    } else if (!_light.isAnimating) {
      _light.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.size,
    child: Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(painter: _PulsePainter(widget.color, core: false)),
        FadeTransition(
          opacity: _light,
          child: CustomPaint(painter: _PulsePainter(widget.color, core: true)),
        ),
      ],
    ),
  );
}

class _PulsePainter extends CustomPainter {
  const _PulsePainter(this.color, {required this.core});

  final Color color;
  final bool core;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2;
    canvas.drawPath(
      r99Diamond(size.center(Offset.zero), core ? radius * 0.5 : radius * 0.92),
      core
          ? (Paint()..color = color)
          : (Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = radius < 9 ? 1.2 : 1.6
              ..color = color),
    );
  }

  @override
  bool shouldRepaint(_PulsePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.core != core;
}

/// The name of the app over a short hairline, one letter printed the wrong
/// way round.
class R99Wordmark extends StatelessWidget {
  const R99Wordmark({super.key, required this.style, this.size = 23});

  final R99Style style;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letters = R99Type.style(
      size: size,
      color: style.text,
      weight: FontWeight.w600,
      height: 1.0,
      spacing: size * 0.01,
    );
    // The compositor's error: the first K of the second line is turned over.
    Widget line(List<Widget> parts) => Row(
      mainAxisSize: MainAxisSize.min,
      textBaseline: TextBaseline.alphabetic,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      children: parts,
    );
    Widget plain(String text) =>
        Text(text, textScaler: TextScaler.noScaling, style: letters);
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          plain('Study'),
          line([Transform.flip(flipX: true, child: plain('K')), plain('ing')]),
          const SizedBox(height: 8),
          SizedBox(
            width: 46,
            height: 1,
            child: ColoredBox(color: style.lineStrong),
          ),
        ],
      ),
    );
  }
}
