import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/n77_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/n77/n77_carry.dart';

/// The head of a section: what it is, and a line that runs to the end of it
/// and steps down there at 45 degrees.
class N77Heading extends StatelessWidget {
  const N77Heading({
    super.key,
    required this.style,
    required this.title,
    this.icon,
    this.trailing,
    this.headingLevel = 2,
  });

  final N77Style style;
  final String title;
  final IconData? icon;
  final Widget? trailing;
  final int headingLevel;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(
      context,
    ).textTheme.titleMedium!.copyWith(color: style.text, fontSize: 18);
    return Row(
      spacing: 10,
      children: [
        if (icon case final icon?)
          Icon(icon, size: 20, color: style.signalText),
        Expanded(
          child: Semantics(
            headingLevel: headingLevel,
            child: CustomPaint(
              painter: _RunPainter(
                style,
                TextSpan(text: title, style: type),
                MediaQuery.textScalerOf(context),
                Directionality.of(context),
              ),
              child: Text(title, style: type),
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Draws the line behind the words, from where they end.
class _RunPainter extends CustomPainter {
  const _RunPainter(this.style, this.words, this.scaler, this.direction);

  final N77Style style;
  final TextSpan words;
  final TextScaler scaler;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final text = TextPainter(
      text: words,
      textScaler: scaler,
      textDirection: direction,
    )..layout(maxWidth: size.width);
    final last = text.computeLineMetrics().last;
    final from = last.width + 12;
    final y = last.baseline - last.ascent * 0.34;
    text.dispose();
    if (size.width - from < 24) return;
    canvas.save();
    if (direction == TextDirection.rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    canvas
      ..drawPath(
        Path()
          ..moveTo(from, y)
          ..lineTo(size.width - 16, y)
          ..lineTo(size.width - 10, y + 6)
          ..lineTo(size.width, y + 6),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = style.line,
      )
      ..drawRect(
        Rect.fromLTWH(from, y - 1, math.min(28, (size.width - from) / 3), 2),
        Paint()..color = style.signal,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_RunPainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.words != words ||
      oldDelegate.scaler != scaler ||
      oldDelegate.direction != direction;
}

/// One figure with its name over it, on a plate with a cut corner.
class N77Figure extends StatelessWidget {
  const N77Figure({
    super.key,
    required this.style,
    required this.value,
    required this.label,
    this.unit,
    this.icon,
    this.color,
    this.scale,
    this.minLabelHeight = 0,
    this.padding,
    this.framed = true,
  });

  final N77Style style;
  final String value, label;
  final String? unit;
  final IconData? icon;

  /// Only where the figure is good or bad news.
  final Color? color;

  /// Shared by figures that stand side by side. Without it the figure gets
  /// smaller until it fits.
  final double? scale;
  final double minLabelHeight;
  final EdgeInsetsGeometry? padding;
  final bool framed;

  /// How much larger the figures are than in the standard interface, where
  /// there is room for it.
  static const double _large = 1.36;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final figure = AppTheme.kpiStyle(context, color: color ?? style.text);
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      // Beside a longer label the figures still stand on one line.
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: minLabelHeight),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: text.bodySmall?.copyWith(color: style.textSoft),
                ),
              ),
              if (icon case final icon?)
                Icon(icon, size: 18, color: style.textFaint),
            ],
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text.rich(
            TextSpan(
              text: value,
              style: figure?.apply(
                fontSizeFactor: scale == null || scale! >= 1
                    ? (scale ?? 1) * _large
                    : scale!,
              ),
              children: [
                if (unit case final unit?)
                  TextSpan(
                    text: ' $unit',
                    style: text.labelLarge?.copyWith(color: style.textSoft),
                  ),
              ],
            ),
            maxLines: 1,
            softWrap: false,
          ),
        ),
      ],
    );
    if (!framed) return body;
    return N77Panel(
      style: style,
      padding: padding ?? const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: body,
    );
  }
}

/// Gives the key of a page its place: as wide as a phone, and at the start of
/// the line where there is more room.
class N77Key extends StatelessWidget {
  const N77Key({super.key, required this.child});

  static const double width = 280;

  final Widget child;

  /// The same where there is a room of 2077, and as wide as the page in every
  /// other interface.
  static Widget or(BuildContext context, Widget child) =>
      N77Style.maybeOf(context) == null
      ? SizedBox(width: double.infinity, child: child)
      : N77Key(child: child);

  @override
  Widget build(BuildContext context) =>
      ResponsiveUtils.breakpointOf(context).isXs
      ? SizedBox(width: double.infinity, child: child)
      : Align(
          alignment: AlignmentDirectional.centerStart,
          heightFactor: 1,
          child: SizedBox(width: width, child: child),
        );
}

/// How far something has got, on the lower edge of the bar of a page.
class N77Bar extends StatelessWidget {
  const N77Bar({super.key, required this.child});

  final Widget child;

  /// Between the margins of the page where there is a room of 2077, and from
  /// edge to edge in every other interface.
  static Widget or(BuildContext context, Widget child) =>
      N77Style.maybeOf(context) == null ? child : N77Bar(child: child);

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: ResponsiveUtils.screenPadding(context).left,
    ),
    child: child,
  );
}

/// Small figures that belong together, in one line where they fit.
class N77Strip extends StatelessWidget {
  const N77Strip({super.key, required this.style, required this.items});

  final N77Style style;

  /// What each is called, and what it is.
  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return N77Panel(
      style: style,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Wrap(
        spacing: 28,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (name, value) in items)
            MergeSemantics(
              child: Text.rich(
                TextSpan(
                  text: name,
                  style: text.bodySmall?.copyWith(color: style.textSoft),
                  children: [
                    const TextSpan(text: '  '),
                    TextSpan(
                      text: value,
                      style: text.titleSmall?.copyWith(color: style.text),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A plate that lies on the page: a thin edge, and one corner cut off.
class N77Panel extends StatelessWidget {
  const N77Panel({
    super.key,
    required this.style,
    required this.child,
    this.padding,
    this.cuts = const N77Cuts.end(12),
    this.color,
    this.edge,
  });

  final N77Style style;
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final N77Cuts cuts;
  final Color? color, edge;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: ShapeDecoration(
      color: color ?? style.panel,
      shape: N77CutBorder(
        side: BorderSide(color: edge ?? style.line),
        cuts: cuts,
      ),
    ),
    child: child,
  );
}

/// A line of a list that opens something: a key as wide as the page.
class N77Row extends StatefulWidget {
  const N77Row({
    super.key,
    required this.style,
    required this.title,
    this.leading,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.margin = const EdgeInsets.only(bottom: 8),
    this.action,
    this.dense = false,
  });

  final N77Style style;

  /// Whether it is one of many small things to choose from, in the face for
  /// reading.
  final bool dense;

  /// What the key says that it has if this is the one thing the page is for.
  /// The key is yellow, as nothing else on the page is.
  final String? action;
  final String title;
  final Widget? leading, subtitle, trailing;
  final VoidCallback? onTap;

  /// Whether it does what it says. If not, a tap may still tell why.
  final bool enabled;
  final EdgeInsetsGeometry margin;

  @override
  State<N77Row> createState() => _N77RowState();
}

class _N77RowState extends State<N77Row> {
  bool _hovered = false, _focused = false;

  @override
  Widget build(BuildContext context) {
    final N77Row(:style, :enabled, :leading, :subtitle, :trailing) = widget;
    final text = Theme.of(context).textTheme;
    final action = enabled ? widget.action : null;
    Widget row(Widget? key) => Row(
      spacing: 14,
      children: [
        ?leading,
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(
                widget.title,
                style: (widget.dense ? text.bodyLarge : text.titleMedium)
                    ?.copyWith(
                      color: enabled ? style.text : style.textSoft,
                      height: 1.25,
                    ),
              ),
              if (subtitle != null)
                DefaultTextStyle.merge(
                  style: text.bodySmall?.copyWith(color: style.textSoft),
                  child: subtitle,
                ),
            ],
          ),
        ),
        ?trailing,
        ?key,
        if (widget.onTap != null && enabled && action == null)
          Icon(
            Directionality.of(context) == TextDirection.rtl
                ? Icons.chevron_left
                : Icons.chevron_right,
            textDirection: TextDirection.ltr,
            size: 20,
            color: _hovered ? style.signalText : style.textFaint,
          ),
      ],
    );
    return Padding(
      padding: widget.margin,
      child: Material(
        color: _hovered ? style.raised : style.panel,
        clipBehavior: Clip.antiAlias,
        animationDuration: N77Motion.fast,
        shape: N77CutBorder(
          cuts: const N77Cuts.end(14),
          side: BorderSide(
            color: _focused
                ? style.focus
                : _hovered || action != null
                ? style.signal
                : style.line,
            width: _focused ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: widget.onTap,
          onHover: (value) => setState(() => _hovered = value),
          onFocusChange: (value) => setState(() => _focused = value),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: widget.dense ? 48 : 68),
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                14,
                widget.dense ? 8 : 12,
                widget.dense ? 12 : 16,
                widget.dense ? 8 : 12,
              ),
              child: action == null ? row(null) : _acting(action, row),
            ),
          ),
        ),
      ),
    );
  }

  /// With its key at the end, or below where there is no room beside it.
  Widget _acting(String action, Widget Function(Widget?) row) => LayoutBuilder(
    builder: (context, constraints) {
      final beside =
          constraints.maxWidth >=
          MediaQuery.textScalerOf(context).scale(1) * 480;
      final key = N77Token(
        tag: 'act',
        // It does what the whole row does.
        child: ExcludeFocus(
          child: FilledButton(
            onPressed: widget.onTap,
            style: const ButtonStyle(
              minimumSize: WidgetStatePropertyAll(Size(176, 48)),
            ),
            child: Text(action, textAlign: TextAlign.center),
          ),
        ),
      );
      if (beside) return row(key);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [row(null), key],
      );
    },
  );
}

/// A small count at the end of a row, such as what is due.
class N77Count extends StatelessWidget {
  const N77Count({super.key, required this.style, required this.value});

  final N77Style style;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 34, minHeight: 28),
    padding: const EdgeInsets.symmetric(horizontal: 9),
    decoration: ShapeDecoration(
      color: style.signal,
      shape: const N77CutBorder(cuts: N77Cuts.across(7)),
    ),
    child: Align(
      widthFactor: 1,
      heightFactor: 1,
      child: Text(
        value,
        style: N77Type.style(size: 15, color: style.onSignal, height: 1.1),
      ),
    ),
  );
}

/// The picture at the start of a row.
class N77Tile extends StatelessWidget {
  const N77Tile({
    super.key,
    required this.style,
    required this.icon,
    this.color,
    this.fill,
    this.size = 44,
  });

  final N77Style style;
  final IconData icon;

  /// Of the icon, and of what is behind it.
  final Color? color, fill;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? style.signalText;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: fill ?? ink.withValues(alpha: 0.12),
        shape: N77CutBorder(
          cuts: N77Cuts.across(size * 0.22),
          side: fill == null
              ? BorderSide(color: ink.withValues(alpha: 0.4))
              : BorderSide.none,
        ),
      ),
      child: Icon(icon, size: size * 0.5, color: ink),
    );
  }
}

/// A square with cut corners in front of an answer, full when it is chosen.
class N77Choice extends StatelessWidget {
  const N77Choice({super.key, required this.selected, required this.color});

  final bool selected;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 22,
    child: CustomPaint(painter: _ChoicePainter(color, selected: selected)),
  );
}

class _ChoicePainter extends CustomPainter {
  const _ChoicePainter(this.color, {required this.selected});

  final Color color;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(1);
    canvas.drawPath(
      const N77Cuts.across(6).path(box),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = color,
    );
    if (selected) {
      canvas.drawPath(
        const N77Cuts.across(4).path(box.deflate(4.5)),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_ChoicePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.selected != selected;
}

/// Waiting: four slanted bars, and a light that goes from one to the next.
class N77Pulse extends StatefulWidget {
  const N77Pulse({super.key, required this.color, this.size = 36});

  final Color color;
  final double size;

  @override
  State<N77Pulse> createState() => _N77PulseState();
}

class _N77PulseState extends State<N77Pulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _light = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _light.stop();
    } else if (!_light.isAnimating) {
      _light.repeat();
    }
  }

  @override
  void dispose() {
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(widget.size, widget.size * 0.5),
    painter: _PulsePainter(widget.color, _light),
  );
}

class _PulsePainter extends CustomPainter {
  _PulsePainter(this.color, this.light) : super(repaint: light);

  final Color color;
  final AnimationController light;

  static const int _bars = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / (_bars + 0.6), lean = size.height * 0.4;
    for (var i = 0; i < _bars; i++) {
      final away = ((light.value * _bars - i - 0.5) % _bars);
      final near = math.min(away, _bars - away) / (_bars / 2);
      final shown = light.isAnimating ? 0.25 + 0.75 * (1 - near) : 0.8;
      final left = i * step;
      canvas.drawPath(
        Path()..addPolygon([
          Offset(left + lean, 0),
          Offset(left + lean + step * 0.55, 0),
          Offset(left + step * 0.55, size.height),
          Offset(left, size.height),
        ], true),
        Paint()..color = color.withValues(alpha: color.a * shown),
      );
    }
  }

  @override
  bool shouldRepaint(_PulsePainter oldDelegate) => oldDelegate.color != color;
}

/// What is left of a time, as sixty marks around a frame with cut corners.
class N77CountFrame extends StatelessWidget {
  const N77CountFrame({
    super.key,
    required this.style,
    required this.progress,
    required this.color,
  });

  final N77Style style;

  /// How much of the time has passed, from 0 to 1.
  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _CountPainter(style, progress.clamp(0.0, 1.0), color),
  );
}

class _CountPainter extends CustomPainter {
  const _CountPainter(this.style, this.progress, this.color);

  final N77Style style;
  final double progress;
  final Color color;

  static const int marks = 60;

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(8);
    final cut = box.width * 0.24;
    // From the middle of the upper edge, the way a clock goes.
    final outline = Path()
      ..moveTo(box.center.dx, box.top)
      ..lineTo(box.right - cut, box.top)
      ..lineTo(box.right, box.top + cut)
      ..lineTo(box.right, box.bottom - cut)
      ..lineTo(box.right - cut, box.bottom)
      ..lineTo(box.left + cut, box.bottom)
      ..lineTo(box.left, box.bottom - cut)
      ..lineTo(box.left, box.top + cut)
      ..lineTo(box.left + cut, box.top)
      ..close();
    final way = outline.computeMetrics().single;
    final step = way.length / marks;
    final passed = progress * marks;
    Paint ink(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color;
    final gone = ink(style.line, 4), left = ink(color, 10);
    for (var i = 0; i < marks; i++) {
      final from = i * step + step * 0.13, to = (i + 1) * step - step * 0.13;
      // The mark of the running minute gets shorter from its beginning.
      final cutAt = from + (to - from) * (passed - i).clamp(0.0, 1.0);
      if (cutAt > from) canvas.drawPath(way.extractPath(from, cutAt), gone);
      if (cutAt < to) canvas.drawPath(way.extractPath(cutAt, to), left);
    }
  }

  @override
  bool shouldRepaint(_CountPainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.progress != progress ||
      oldDelegate.color != color;
}

/// One mark for each of [count] answers; the first [filled] of them are lit.
class N77Tally extends StatelessWidget {
  const N77Tally({
    super.key,
    required this.style,
    required this.filled,
    required this.count,
  });

  final N77Style style;
  final int filled, count;

  /// With more than this they could not be told apart.
  static const int most = 60;

  @override
  Widget build(BuildContext context) => count <= 0
      ? const SizedBox.shrink()
      : ExcludeSemantics(
          child: SizedBox(
            height: 22,
            width: math.min(count, most) * 22,
            child: CustomPaint(
              painter: _TallyPainter(
                style,
                filled / count,
                math.min(count, most),
                rtl: Directionality.of(context) == TextDirection.rtl,
              ),
            ),
          ),
        );
}

class _TallyPainter extends CustomPainter {
  const _TallyPainter(this.style, this.share, this.count, {required this.rtl});

  final N77Style style;
  final double share;
  final int count;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final step = size.width / count, lean = math.min(8.0, step * 0.4);
    final lit = (share * count).round();
    for (var i = 0; i < count; i++) {
      final left = i * step;
      canvas.drawPath(
        Path()..addPolygon([
          Offset(left + lean, 0),
          Offset(left + step - 3, 0),
          Offset(left + step - 3 - lean, size.height),
          Offset(left, size.height),
        ], true),
        i < lit
            ? (Paint()..color = style.signal)
            : (Paint()
                ..style = PaintingStyle.stroke
                ..color = style.lineStrong),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TallyPainter oldDelegate) =>
      oldDelegate.style != style ||
      oldDelegate.share != share ||
      oldDelegate.count != count ||
      oldDelegate.rtl != rtl;
}
