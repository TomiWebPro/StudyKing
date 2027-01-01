import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/utils/color_utils.dart';

const double _labelGap = 6;

TextStyle? _labelStyle(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.labelMedium?.copyWith(
    color: theme.colorScheme.onSurfaceVariant,
  );
}

class ChartLegendEntry extends StatelessWidget {
  const ChartLegendEntry({
    super.key,
    required this.label,
    required this.color,
    this.outlined = false,
    this.series,
    this.mark = ChartMarkKind.line,
  }) : _compact = false;

  const ChartLegendEntry.compact({
    super.key,
    required this.label,
    required this.color,
  }) : _compact = true,
       outlined = false,
       series = null,
       mark = ChartMarkKind.line;

  final String label;
  final Color color;
  final bool outlined;

  /// The index of a chart series. When given, the swatch repeats the series'
  /// line pattern, point shape or bar fill, so color is not the only key.
  final int? series;
  final ChartMarkKind mark;
  final bool _compact;

  @override
  Widget build(BuildContext context) {
    final base = _compact ? 8.0 : 10.0;
    // The swatch grows with the words beside it, up to twice its size.
    final scale = (MediaQuery.textScalerOf(context).scale(base) / base).clamp(
      1.0,
      2.0,
    );
    final size = base * scale;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: _labelGap,
      children: [
        if (series case final index?)
          CustomPaint(
            size: Size(mark == ChartMarkKind.line ? size * 2.4 : size, size),
            painter: _SeriesSwatch(index, color, mark, scale),
          )
        else
          SizedBox.square(
            dimension: size,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: outlined ? null : color,
                border: outlined
                    ? Border.all(color: color, width: scale)
                    : null,
                borderRadius: BorderRadius.circular(AppRadius.mark),
              ),
            ),
          ),
        Flexible(child: Text(label, style: _labelStyle(context))),
      ],
    );
  }
}

/// What a series is drawn with in the plot.
enum ChartMarkKind { line, point, bar }

/// The marks that tell series apart without color, shared by plot and legend.
abstract final class ChartSeriesMark {
  static const _dashes = <List<double>>[
    [],
    [8, 5],
    [2, 4],
    [10, 4, 2, 4],
  ];

  /// [path] in the dash pattern of series [index]; the first one is solid.
  static Path dashed(Path path, int index) {
    final pattern = _dashes[index % _dashes.length];
    if (pattern.isEmpty) return path;
    final result = Path();
    for (final metric in path.computeMetrics()) {
      var at = 0.0;
      for (var i = 0; at < metric.length; i++) {
        final length = pattern[i % pattern.length];
        if (i.isEven) {
          result.addPath(metric.extractPath(at, at + length), Offset.zero);
        }
        at += length;
      }
    }
    return result;
  }

  /// Circle, square, triangle, diamond.
  static void point(
    Canvas canvas,
    Offset center,
    int index,
    Paint paint, [
    double radius = 4,
  ]) {
    Path polygon(List<Offset> corners) =>
        Path()
          ..addPolygon([for (final c in corners) center + c * radius], true);
    switch (index % 4) {
      case 0:
        canvas.drawCircle(center, radius, paint);
      case 1:
        canvas.drawRect(
          Rect.fromCircle(center: center, radius: radius * .9),
          paint,
        );
      case 2:
        canvas.drawPath(
          polygon(const [Offset(0, -1.3), Offset(1.2, .9), Offset(-1.2, .9)]),
          paint,
        );
      default:
        canvas.drawPath(
          polygon(const [
            Offset(0, -1.35),
            Offset(1.35, 0),
            Offset(0, 1.35),
            Offset(-1.35, 0),
          ]),
          paint,
        );
    }
  }

  /// Solid, slanted stripes, outline only, level stripes.
  static void bar(Canvas canvas, Rect rect, int index, Color color) {
    final style = index % 4;
    if (style == 0) {
      canvas.drawRect(rect, Paint()..color = color);
      return;
    }
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(rect, Paint()..color = color.withValues(alpha: .22));
    if (style == 1) {
      for (var x = rect.left - rect.height; x < rect.right; x += 6) {
        canvas.drawLine(
          Offset(x, rect.bottom),
          Offset(x + rect.height, rect.top),
          line,
        );
      }
    } else if (style == 3) {
      for (var y = rect.bottom; y > rect.top; y -= 5) {
        canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), line);
      }
    }
    canvas.drawRect(rect.deflate(1), line);
    canvas.restore();
  }
}

class _SeriesSwatch extends CustomPainter {
  const _SeriesSwatch(this.index, this.color, this.mark, this.scale);

  final int index;
  final Color color;
  final ChartMarkKind mark;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final fill = Paint()..color = color;
    if (mark == ChartMarkKind.bar) {
      ChartSeriesMark.bar(canvas, Offset.zero & size, index, color);
      return;
    }
    if (mark == ChartMarkKind.line) {
      final line = Path()
        ..moveTo(0, center.dy)
        ..lineTo(size.width, center.dy);
      canvas.drawPath(
        ChartSeriesMark.dashed(line, index),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 * scale,
      );
    }
    ChartSeriesMark.point(canvas, center, index, fill, 3.5 * scale);
  }

  @override
  bool shouldRepaint(_SeriesSwatch old) =>
      index != old.index ||
      color != old.color ||
      mark != old.mark ||
      scale != old.scale;
}

class ChartLegendRamp extends StatelessWidget {
  static const double _swatchGap = 2;

  const ChartLegendRamp({
    super.key,
    required this.lowLabel,
    required this.highLabel,
    required this.colors,
    required this.cellSize,
  });

  final String lowLabel;
  final String highLabel;
  final List<Color> colors;
  final double cellSize;

  @override
  Widget build(BuildContext context) {
    final labelStyle = _labelStyle(context);
    // Figures read in the order of the language, also in a mirrored layout.
    final reading = WidgetsLocalizations.of(context).textDirection;
    return Wrap(
      spacing: _labelGap,
      runSpacing: _labelGap,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(lowLabel, style: labelStyle, textDirection: reading),
        Wrap(
          spacing: _swatchGap,
          runSpacing: _swatchGap,
          children: [
            for (final (level, color) in colors.indexed)
              ChartRampSwatch(color: color, size: cellSize, level: level),
          ],
        ),
        Text(highLabel, style: labelStyle, textDirection: reading),
      ],
    );
  }
}

/// Shared by the heatmap grid and its legend so their marks match.
class ChartRampSwatch extends StatelessWidget {
  const ChartRampSwatch({
    super.key,
    required this.color,
    required this.size,
    required this.level,
    this.selected = false,
  });

  final Color color;
  final double size;
  final int level;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ink = ColorUtils.contrastingTextColor(color);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.bottomCenter,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppRadius.mark),
        // The outline distinguishes an empty day from its background.
        border: selected
            ? Border.all(color: ink, width: 2)
            : level == 0
            ? Border.all(color: ink.withValues(alpha: .28))
            : null,
      ),
      child: level == 0
          ? null
          : Container(
              width: size * 0.35,
              height: size * level / 5,
              margin: const EdgeInsets.only(bottom: 1),
              color: ink,
            ),
    );
  }
}
