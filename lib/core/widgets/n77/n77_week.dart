import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';

/// The week as one bar of seven keys, cut from each other at 45 degrees. A day
/// on which something was done is lit, and today fills up as it goes by.
class N77Week extends StatelessWidget {
  const N77Week({
    super.key,
    required this.style,
    required this.days,
    required this.today,
    required this.passed,
  });

  final N77Style style;
  final List<R99RulerDay> days;

  /// Index of the current day in [days].
  final int today;

  /// How much of it is over, from 0 to 1.
  final double passed;

  /// Grows with the text of the student.
  static double heightIn(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(46).clamp(46.0, 92.0);

  /// Narrower than this a key has the day over the date.
  static const double _narrow = 76;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return ExcludeSemantics(
      child: SizedBox(
        height: heightIn(context),
        child: TweenAnimationBuilder<double>(
          key: ValueKey(days.firstOrNull?.number),
          tween: Tween(end: today + passed),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 500),
          curve: N77Motion.curve,
          builder: (context, now, child) => CustomPaint(
            painter: _WeekPainter(style, days, today, now, rtl: rtl),
            child: child,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth / days.length;
              final narrow =
                  width < MediaQuery.textScalerOf(context).scale(_narrow);
              final whole = R99RulerDay.labelsFit(
                context,
                days,
                _small(0, 11),
                width - 8,
              );
              return Row(
                children: [
                  for (final (index, day) in days.indexed)
                    Expanded(
                      child: narrow
                          ? _over(index, day, whole)
                          : _key(index, day),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _key(int index, R99RulerDay day) => Padding(
    padding: const EdgeInsetsDirectional.only(start: 17, end: 4),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text.rich(
        TextSpan(
          text: day.number,
          style: N77Type.style(size: 17, color: _ink(index)),
          children: [
            TextSpan(text: '  ${day.label}', style: _small(index, 13)),
          ],
        ),
        maxLines: 1,
        softWrap: false,
      ),
    ),
  );

  /// All of the same size, between the slanted sides.
  Widget _over(int index, R99RulerDay day, bool whole) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (final (text, type, aside) in [
        (whole ? day.label : day.initial ?? day.label, _small(index, 11), 3.0),
        (day.number, N77Type.style(size: 16, color: _ink(index)), -2.0),
      ])
        Transform.translate(
          // As the sides lean, the upper line stands further on.
          offset: Offset(aside, 0),
          child: Text(
            text,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: type.copyWith(height: 1.2),
          ),
        ),
    ],
  );

  TextStyle _small(int index, double size) => N77Type.style(
    size: size,
    color: _ink(index, soft: true),
    weight: FontWeight.w500,
  );

  Color _ink(int index, {bool soft = false}) {
    if (index < today && days[index].active) return style.onSignal;
    if (index == today) return style.text;
    return soft ? style.textSoft : style.text;
  }
}

class _WeekPainter extends CustomPainter {
  const _WeekPainter(
    this.style,
    this.days,
    this.today,
    this.now, {
    required this.rtl,
  });

  final N77Style style;
  final List<R99RulerDay> days;
  final int today;

  /// Where the light stands, in days from the start.
  final double now;
  final bool rtl;

  static const double _lean = 12, _gap = 3, _tick = 11;

  @override
  void paint(Canvas canvas, Size size) {
    if (days.isEmpty) return;
    canvas.save();
    if (rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final step = size.width / days.length;
    Path key(
      double from,
      double to, {
      required bool first,
      required bool last,
    }) {
      final foot = size.height;
      return Path()..addPolygon([
        Offset(from + (first ? 0 : _lean), 0),
        Offset(to + (last ? 0 : _lean) - (last ? 0 : _gap), 0),
        Offset(to - (last ? _lean : _gap), foot),
        Offset(from, foot),
      ], true);
    }

    for (final (index, day) in days.indexed) {
      final first = index == 0, last = index == days.length - 1;
      final outline = key(
        index * step,
        (index + 1) * step,
        first: first,
        last: last,
      );
      final done = index < today && day.active;
      canvas.drawPath(
        outline,
        Paint()
          ..color = done ? style.signal : style.panel.withValues(alpha: 0.88),
      );
      if (index == today) {
        final x = now.clamp(index, index + 1) * step;
        canvas
          ..save()
          ..clipPath(outline)
          ..drawPath(
            Path()..addPolygon([
              Offset(index * step - _lean, 0),
              Offset(x + _lean, 0),
              Offset(x, size.height),
              Offset(index * step - _lean, size.height),
            ], true),
            Paint()
              ..color = style.signal.withValues(alpha: day.active ? 0.34 : 0.2),
          )
          ..drawLine(
            // Only at the foot, where there are no words.
            Offset(x + _lean * _tick / size.height, size.height - _tick),
            Offset(x, size.height),
            Paint()
              ..strokeWidth = 3
              ..color = style.signal,
          )
          ..restore();
      }
      if (!done) {
        canvas.drawPath(
          outline,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = index == today ? 1.5 : 1
            ..color = index == today ? style.signal : style.lineStrong,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WeekPainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.days != days ||
      oldDelegate.today != today ||
      oldDelegate.now != now ||
      oldDelegate.rtl != rtl;
}
