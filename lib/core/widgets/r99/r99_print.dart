import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_cloth.dart';
import 'package:studyking/core/widgets/r99/r99_conductor.dart';

/// Fades a line in and lifts it into place, a beat after the line above it.
/// The first one waits until there is light in the room.
class R99Enter extends StatefulWidget {
  const R99Enter({super.key, required this.order, required this.child});

  final int order;
  final Widget child;

  @override
  State<R99Enter> createState() => _R99EnterState();
}

class _R99EnterState extends State<R99Enter> {
  bool _lit = false;

  @override
  void initState() {
    super.initState();
    R99Conductor.wait(context, () {
      if (mounted) setState(() => _lit = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    final wait = R99Motion.stagger * widget.order;
    final total = R99Motion.enter.inMilliseconds + wait;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: _lit ? 1 : 0),
      duration: Duration(milliseconds: total),
      curve: Interval(wait / total, 1, curve: R99Motion.enterCurve),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, R99Motion.shift * (1 - t)),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// A poster title: Didone, lit from above, its article in the second voice,
/// and two thin slashes cut clean through it.
class R99PosterTitle extends StatelessWidget {
  const R99PosterTitle({
    super.key,
    required this.style,
    required this.text,
    required this.size,
    this.headingLevel,
  });

  final R99Style style;
  final String text;
  final double size;
  final int? headingLevel;

  /// Typesetting only: a short article may be set in italics.
  static final _article = RegExp(r'\b(the|la)\b');

  @override
  Widget build(BuildContext context) {
    final base = R99Type.style(
      size: size,
      color: Colors.white,
      weight: FontWeight.w600,
      height: 1.02,
      spacing: size * -0.005,
    );
    final article = _article.firstMatch(text);
    return LayoutBuilder(
      builder: (context, constraints) => _set(
        context,
        base,
        article,
        _scaler(context, base, constraints.maxWidth - size * 0.06),
      ),
    );
  }

  /// The student's own text size (#4218), as far as the longest word still
  /// stands on one line.
  TextScaler _scaler(BuildContext context, TextStyle type, double width) {
    final wanted = MediaQuery.textScalerOf(context);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      maxLines: 1,
    );
    var longest = 0.0;
    for (final word in text.split(' ')) {
      painter
        ..text = TextSpan(text: word, style: type)
        ..layout();
      longest = math.max(longest, painter.width);
    }
    painter.dispose();
    if (longest == 0) return wanted;
    // A pixel to spare: letters are set in whole ones.
    return wanted.clamp(maxScaleFactor: math.max(1, (width - 1) / longest));
  }

  Widget _set(
    BuildContext context,
    TextStyle base,
    RegExpMatch? article,
    TextScaler scaler,
  ) {
    final line = Text.rich(
      TextSpan(
        style: base,
        children: article == null
            ? [TextSpan(text: text)]
            : [
                TextSpan(text: text.substring(0, article.start)),
                TextSpan(
                  text: article[0],
                  style: R99Type.voice(
                    Colors.white,
                    size: size * 0.82,
                  ).copyWith(height: 1.02),
                ),
                TextSpan(text: text.substring(article.end)),
              ],
      ),
      semanticsLabel: text,
      textScaler: scaler,
    );
    return Semantics(
      headingLevel: headingLevel,
      child: ClipPath(
        clipper: _SlashClipper(size: size),
        child: ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [style.titleTop, style.titleFoot],
          ).createShader(bounds),
          child: Padding(
            // Room for the overhang of the italics inside the mask.
            padding: EdgeInsets.only(bottom: size * 0.22, right: size * 0.06),
            child: line,
          ),
        ),
      ),
    );
  }
}

/// Everything except two parallel slits through the upper line.
class _SlashClipper extends CustomClipper<Path> {
  const _SlashClipper({required this.size});

  final double size;

  @override
  Path getClip(Size box) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect((Offset.zero & box).inflate(size));
    final slit = math.max(1.6, size * 0.03);
    final lean = size * 0.42;
    for (final x in [size * 1.5, size * 1.5 + slit * 2.8]) {
      path.addPolygon([
        Offset(x + lean, -size * 0.05),
        Offset(x + lean + slit, -size * 0.05),
        Offset(x + slit, size * 1.12),
        Offset(x, size * 1.12),
      ], true);
    }
    return path;
  }

  @override
  bool shouldReclip(_SlashClipper oldClipper) => oldClipper.size != size;
}

class R99StarMark extends StatelessWidget {
  const R99StarMark({super.key, required this.color, this.size = 14});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _StarPainter(color));
}

class _StarPainter extends CustomPainter {
  const _StarPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    r99Star(size.center(Offset.zero), size.width / 2.4),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_StarPainter oldDelegate) => oldDelegate.color != color;
}

/// `✦ label ≫`, underlined to the end of the text and no further. Pointing at
/// it draws the line again in the accent.
class R99StarLink extends StatefulWidget {
  const R99StarLink({
    super.key,
    required this.style,
    required this.label,
    required this.onTap,
    this.size = 18,
  });

  final R99Style style;
  final String label;
  final VoidCallback onTap;
  final double size;

  @override
  State<R99StarLink> createState() => _R99StarLinkState();
}

class _R99StarLinkState extends State<R99StarLink> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  void _use() {
    // The pointer is gone when the page comes back, and nobody says so.
    setState(() => _hovered = false);
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final lit = _hovered || _focused;
    final still = MediaQuery.disableAnimationsOf(context);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: _use,
          onHover: (value) => setState(() => _hovered = value),
          onFocusChange: (value) => setState(() => _focused = value),
          onHighlightChanged: (value) => setState(() => _pressed = value),
          hoverColor: Colors.transparent,
          focusColor: style.text.withValues(alpha: 0.08),
          highlightColor: style.text.withValues(alpha: 0.06),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: lit ? 1 : 0),
              duration: still ? Duration.zero : R99Motion.hover,
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => CustomPaint(
                foregroundPainter: _UnderlinePainter(
                  base: style.lineStrong,
                  drawn: style.accentText,
                  t: t,
                  rtl: Directionality.of(context) == TextDirection.rtl,
                ),
                child: child,
              ),
              child: Padding(
                // The line gives way a little under a finger.
                padding: _pressed && !still
                    ? const EdgeInsets.fromLTRB(2, 9, 10, 7)
                    : const EdgeInsets.fromLTRB(2, 8, 10, 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    ExcludeSemantics(
                      child: R99StarMark(
                        color: lit ? style.accentText : style.star,
                      ),
                    ),
                    Flexible(
                      child: Text(
                        widget.label,
                        style: R99Type.body(
                          size: widget.size,
                          color: style.text,
                          weight: FontWeight.w500,
                          spacing: 0.3,
                          height: 1.35,
                        ),
                      ),
                    ),
                    R99Chevrons(color: style.accentText),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UnderlinePainter extends CustomPainter {
  const _UnderlinePainter({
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
    final y = size.height - 3.5;
    canvas.drawLine(
      Offset(0, y),
      Offset(size.width, y),
      Paint()
        ..color = base
        ..strokeWidth = 1,
    );
    if (t == 0) return;
    final reach = size.width * t;
    canvas.drawLine(
      Offset(rtl ? size.width : 0, y),
      Offset(rtl ? size.width - reach : reach, y),
      Paint()
        ..color = drawn
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(_UnderlinePainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.base != base ||
      oldDelegate.drawn != drawn ||
      oldDelegate.rtl != rtl;
}

/// The `≫` that ends a line one can follow. Mirrors in right-to-left text.
class R99Chevrons extends StatelessWidget {
  const R99Chevrons({super.key, required this.color, this.size = 9});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(size * 1.25, size),
      painter: _ChevronPainter(
        color,
        rtl: Directionality.of(context) == TextDirection.rtl,
      ),
    ),
  );
}

void _paintChevrons(Canvas canvas, Rect rect, Paint paint, {bool rtl = false}) {
  final depth = rect.height * 0.5;
  final step = rect.width - depth;
  for (final start in [0.0, step]) {
    double x(double v) => rtl ? rect.right - v : rect.left + v;
    canvas.drawPath(
      Path()
        ..moveTo(x(start), rect.top)
        ..lineTo(x(start + depth), rect.center.dy)
        ..lineTo(x(start), rect.bottom),
      paint,
    );
  }
}

class _ChevronPainter extends CustomPainter {
  const _ChevronPainter(this.color, {required this.rtl});

  final Color color;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) => _paintChevrons(
    canvas,
    Offset.zero & size,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = color,
    rtl: rtl,
  );

  @override
  bool shouldRepaint(_ChevronPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.rtl != rtl;
}

/// The primary action as a paper ticket with a rust stub. The stub starts to
/// tear away under the pointer and lies flat again when pressed.
class R99Ticket extends StatefulWidget {
  const R99Ticket({
    super.key,
    required this.style,
    required this.label,
    required this.onTap,
    required this.number,
    required this.stamp,
    this.note,
  });

  final R99Style style;
  final String label;
  final VoidCallback onTap;

  /// A line of real information under the action, such as what is due.
  final String? note;

  /// Printed ornaments: a serial number and a date, both hidden from
  /// assistive technology.
  final String number;
  final String stamp;

  @override
  State<R99Ticket> createState() => _R99TicketState();
}

class _R99TicketState extends State<R99Ticket>
    with SingleTickerProviderStateMixin {
  static const _tear = Duration(milliseconds: 160);

  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  /// The stub is torn off when the ticket is used, and grows back while
  /// nobody looks.
  late final AnimationController _torn =
      AnimationController(vsync: this, duration: _tear)
        ..addListener(() {
          if (_used && _torn.value > 0.7) _admit();
        })
        ..addStatusListener((status) {
          if (!status.isCompleted) return;
          _torn.animateBack(
            0,
            duration: _tear * 6,
            curve: const Interval(0.6, 1, curve: Curves.easeInOutCubic),
          );
        });

  /// Used, and the way is not open yet.
  bool _used = false;

  @override
  void dispose() {
    _torn.dispose();
    super.dispose();
  }

  void _use() {
    if (_used) return;
    _used = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _admit();
    } else {
      _torn.forward(from: 0);
    }
  }

  void _admit() {
    _used = false;
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final still = MediaQuery.disableAnimationsOf(context);
    final note = widget.note;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final print = R99Type.micro(style.ink, size: 10.5);
    final lifted = (_hovered || _focused) && !_pressed;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Transform.rotate(
          angle: rtl ? 0.014 : -0.014,
          child: InkWell(
            onTap: _use,
            onHover: (value) => setState(() => _hovered = value),
            onFocusChange: (value) => setState(() => _focused = value),
            onHighlightChanged: (value) => setState(() => _pressed = value),
            hoverColor: Colors.transparent,
            focusColor: Colors.transparent,
            highlightColor: Colors.transparent,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: lifted ? 1 : 0),
              duration: still
                  ? Duration.zero
                  : _pressed
                  ? R99Motion.press
                  : R99Motion.hover,
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => CustomPaint(
                painter: _TicketPainter(
                  style: style,
                  torn: _torn,
                  tear: t,
                  ring: _focused,
                  rtl: rtl,
                  pixelRatio: MediaQuery.devicePixelRatioOf(context),
                ),
                child: child,
              ),
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  30,
                  14,
                  _TicketPainter.stub + 20,
                  12,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'READING ROOM  ·  ADMIT ONE',
                          maxLines: 1,
                          softWrap: false,
                          textScaler: TextScaler.noScaling,
                          style: print,
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      widget.label,
                      style: R99Type.body(
                        size: 21,
                        color: style.ink,
                        weight: FontWeight.w700,
                        spacing: 0.2,
                        height: 1.25,
                      ),
                    ),
                    if (note != null)
                      Text(
                        note,
                        style: R99Type.body(
                          size: 14,
                          color: R99Style.rustOnPaper,
                          weight: FontWeight.w600,
                          height: 1.5,
                        ),
                      ),
                    const SizedBox(height: 7),
                    ExcludeSemantics(
                      child: Text(
                        'No. ${widget.number}    ${widget.stamp}',
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        softWrap: false,
                        textScaler: TextScaler.noScaling,
                        style: print,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TicketPainter extends CustomPainter {
  _TicketPainter({
    required this.style,
    required this.torn,
    required this.tear,
    required this.ring,
    required this.rtl,
    required this.pixelRatio,
  }) : super(repaint: Listenable.merge([torn, R99Weave.ready]));

  final R99Style style;
  final Animation<double> torn;
  final double tear;
  final bool ring;
  final bool rtl;
  final double pixelRatio;

  static const double stub = 74;
  static const double _notch = 6;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final fold = size.width - stub;
    final body = Path()
      ..moveTo(0, 0)
      ..lineTo(fold - _notch, 0)
      ..arcToPoint(
        Offset(fold, _notch),
        radius: const Radius.circular(_notch),
        clockwise: false,
      )
      ..lineTo(fold, size.height - _notch)
      ..arcToPoint(
        Offset(fold - _notch, size.height),
        radius: const Radius.circular(_notch),
        clockwise: false,
      )
      ..lineTo(0, size.height)
      ..close()
      ..fillType = PathFillType.evenOdd;
    // The perforation is cut through the paper.
    for (var y = _notch + 4; y < size.height - _notch - 3; y += 7) {
      body.addRect(Rect.fromLTWH(fold - 1.8, y, 1.2, 3));
    }
    final end = Path()
      ..moveTo(fold + _notch, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(fold + _notch, size.height)
      ..arcToPoint(
        Offset(fold, size.height - _notch),
        radius: const Radius.circular(_notch),
        clockwise: false,
      )
      ..lineTo(fold, _notch)
      ..arcToPoint(
        Offset(fold + _notch, 0),
        radius: const Radius.circular(_notch),
        clockwise: false,
      )
      ..close();

    // One lamp up on the left: the shadow falls down and to the right.
    final shade = Paint()
      ..color = const Color(
        0xFF0C0D0C,
      ).withValues(alpha: style.isDark ? 0.62 : 0.34)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);
    // The stub tears from the top: it turns about its lower end.
    final off = Curves.easeOutCubic.transform(torn.value);
    void turn() => canvas
      ..translate(fold + 24 * off, size.height + 5 * off)
      ..rotate(0.075 * tear * (1 - off) + 0.21 * off)
      ..translate(-fold + 3 * tear, -size.height);
    // Both shadows are under the paper: none of them falls on it.
    canvas.save();
    turn();
    canvas
      ..drawPath(end.shift(const Offset(6, 9)), shade)
      ..restore()
      ..drawPath(body.shift(const Offset(7, 10)), shade);

    canvas
      ..drawPath(
        body,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              style.paper,
              Color.lerp(style.paper, const Color(0xFFC9B48F), 0.45)!,
            ],
          ).createShader(Offset.zero & size),
      )
      ..drawPath(
        body,
        Paint()..shader = R99GroundPainter.grainShader(dark: false),
      );
    // The bound edge.
    paintCloth(
      canvas,
      Path()..addRect(Rect.fromLTWH(0, 0, 9, size.height)),
      Offset.zero & size,
      style.accent,
      pixelRatio: pixelRatio,
      dark: style.isDark,
    );
    canvas.drawRect(
      Rect.fromLTWH(13, 0, 1, size.height),
      Paint()..color = style.accent.withValues(alpha: 0.7),
    );
    _paintEdges(canvas, body, size);

    canvas.save();
    turn();
    paintCloth(
      canvas,
      end,
      Rect.fromLTRB(fold, 0, size.width, size.height),
      style.accent,
      pixelRatio: pixelRatio,
      dark: style.isDark,
    );
    _paintEdges(canvas, end, size);
    final mark = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = style.onAccent.withValues(alpha: 0.4);
    for (var i = 0; i < 3; i++) {
      canvas.drawRect(
        Rect.fromLTRB(
          fold + 14 + i * 4,
          12 + i * 4,
          size.width - 10 - i * 4,
          size.height - 12 - i * 4,
        ),
        mark..color = style.onAccent.withValues(alpha: 0.34 - i * 0.09),
      );
    }
    _paintChevrons(
      canvas,
      Rect.fromCenter(
        center: Offset(fold + stub / 2 + 2, size.height / 2),
        width: 22,
        height: 17,
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = style.onAccent,
    );
    canvas.restore();

    if (ring) {
      canvas.drawRect(
        (Offset.zero & size).inflate(5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = style.text,
      );
    }
    canvas.restore();
  }

  /// The thickness of the card: light on the edge towards the lamp, shade on
  /// the one below.
  void _paintEdges(Canvas canvas, Path part, Size size) {
    canvas
      ..save()
      ..clipPath(part)
      ..drawRect(
        Rect.fromLTWH(0, 0, size.width, 0.75),
        Paint()..color = const Color(0x8CFFF6E6),
      )
      ..drawRect(
        Rect.fromLTWH(0, size.height - 1, size.width, 1),
        Paint()..color = const Color(0x523A2412),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_TicketPainter oldDelegate) =>
      oldDelegate.pixelRatio != pixelRatio ||
      oldDelegate.style != style ||
      oldDelegate.tear != tear ||
      oldDelegate.ring != ring ||
      oldDelegate.rtl != rtl;
}

/// One day on the [R99WeekRuler].
@immutable
class R99RulerDay {
  const R99RulerDay({
    required this.label,
    this.initial,
    required this.number,
    required this.active,
  });

  final String label;

  /// Stands for [label] where large text leaves no room for it.
  final String? initial;
  final String number;

  /// The student did something that day: the day gets a star.
  final bool active;

  /// Whether every label of [days] fits into [width], set in [type].
  static bool labelsFit(
    BuildContext context,
    List<R99RulerDay> days,
    TextStyle type,
    double width,
  ) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    try {
      return days.every((day) {
        painter
          ..text = TextSpan(text: day.label, style: type)
          ..layout();
        return painter.width <= width;
      });
    } finally {
      painter.dispose();
    }
  }
}

/// The week as a ruler: what has passed is lit, what is to come is not.
/// Its marks are decoration for assistive technology: who shows it says in
/// words which days are lit.
///
/// The mark goes on with the day: it stands at the line of today's date at
/// midnight, and has come to the line of tomorrow when the day is over.
class R99WeekRuler extends StatelessWidget {
  const R99WeekRuler({
    super.key,
    required this.style,
    required this.days,
    required this.today,
    this.passed = 0,
  });

  final R99Style style;
  final List<R99RulerDay> days;

  /// Index of the current day in [days].
  final int today;

  /// How much of it is over, from 0 to 1.
  final double passed;

  /// The part of the day that is over at [time], on a clock that a change to or
  /// from summer time does not confuse.
  static double passedAt(DateTime time) =>
      (time.hour * 60 + time.minute + time.second / 60) / (24 * 60);

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TweenAnimationBuilder<double>(
          // In a new week it begins at the other end, and does not run there.
          key: ValueKey(days.firstOrNull?.number),
          tween: Tween(end: today + passed),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 900),
          curve: Curves.easeInOutCubic,
          builder: (context, now, _) => CustomPaint(
            size: const Size.fromHeight(26),
            painter: _RulerPainter(
              style: style,
              days: days,
              today: today,
              now: now,
              rtl: Directionality.of(context) == TextDirection.rtl,
            ),
          ),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            final whole = R99RulerDay.labelsFit(
              context,
              days,
              R99Type.body(size: 12, color: style.text, height: 1.4),
              constraints.maxWidth / days.length - 2,
            );
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, day) in days.indexed)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          day.number,
                          maxLines: 1,
                          softWrap: false,
                          style: R99Type.style(
                            size: 15,
                            color: _ink(index),
                            weight: FontWeight.w600,
                            height: 1.1,
                            features: R99Type.tabular,
                          ),
                        ),
                        Text(
                          whole ? day.label : day.initial ?? day.label,
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          softWrap: false,
                          style: R99Type.body(
                            size: 12,
                            color: _ink(index),
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );

  Color _ink(int index) => index == today
      ? style.accentText
      : index < today
      ? style.text
      : style.finePrint;
}

class _RulerPainter extends CustomPainter {
  const _RulerPainter({
    required this.style,
    required this.days,
    required this.today,
    required this.now,
    required this.rtl,
  });

  final R99Style style;
  final List<R99RulerDay> days;
  final int today;

  /// Where the mark stands, in days from the start.
  final double now;
  final bool rtl;

  static const int _parts = 8;

  @override
  void paint(Canvas canvas, Size size) {
    if (days.isEmpty) return;
    canvas.save();
    if (rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final y = size.height - 1;
    final step = size.width / days.length;
    final lit = Paint()
      ..color = style.camel
      ..strokeWidth = 1.2;
    final dim = Paint()
      ..color = style.lineStrong
      ..strokeWidth = 1;
    final now = step * this.now.clamp(0, days.length);
    canvas
      ..drawLine(Offset(0, y), Offset(now, y), lit)
      ..drawLine(Offset(now, y), Offset(size.width, y), dim);
    for (var i = 0; i <= days.length * _parts; i++) {
      final x = i * step / _parts;
      final whole = i % _parts == 0;
      final half = i % (_parts ~/ 2) == 0;
      canvas.drawLine(
        Offset(x, y),
        Offset(
          x,
          y -
              (whole
                  ? 11
                  : half
                  ? 7
                  : 4),
        ),
        x <= now ? lit : dim,
      );
    }
    final here = Offset(now.clamp(8.0, math.max(8.0, size.width - 8)), y - 18);
    for (final (index, day) in days.indexed) {
      if (!day.active) continue;
      // The star of today comes out when the mark has gone on.
      if ((index * step - here.dx).abs() < 15) continue;
      canvas.drawPath(
        r99Star(Offset(index * step, y - 18), 5.4),
        Paint()..color = style.star,
      );
    }
    final mark = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = style.accentText;
    canvas
      ..drawCircle(here, 6.6, mark)
      ..drawCircle(here, 2.6, Paint()..color = style.accentText);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RulerPainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.today != today ||
      oldDelegate.now != now ||
      oldDelegate.days != days ||
      oldDelegate.rtl != rtl;
}
