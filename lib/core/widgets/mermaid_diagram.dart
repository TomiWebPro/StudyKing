import 'dart:math' as math;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/widgets/study_chart.dart';
import 'package:studyking/core/utils/study_chart.dart';
import 'package:studyking/core/utils/mermaid_parser.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Renders a parsed Mermaid diagram spec as a widget instead of dumping raw
/// Mermaid source on the student (vision agent_must_read.md §23: "rich
/// rendering for mathematical and scientific content, including graphs and
/// charts").
///
/// Only the chart families emitted by the mentor/tutor toolset are rendered
/// natively — flowcharts, pie charts, value-series bar charts, and markdown
/// tables. Anything the [MermaidParser] cannot classify is rendered as a
/// graceful fallback card (icon + hint) with **no raw source code visible**,
/// so a reconstruction the parser doesn't understand still fails safe.
class MermaidDiagram extends StatelessWidget {
  final String spec;
  final TextStyle? textStyle;
  final String? localeName;

  const MermaidDiagram({
    super.key,
    required this.spec,
    this.textStyle,
    this.localeName,
  });

  @override
  Widget build(BuildContext context) {
    final locale = localeName ??
        AppLocalizations.of(context)?.localeName ??
        'en';
    final parsed = MermaidParser().parse(spec);
    switch (parsed.family) {
      case MermaidDiagramFamily.flowchart:
        return _FlowchartRenderer(parsed, textStyle, locale);
      case MermaidDiagramFamily.pie:
        return _PieRenderer(parsed, textStyle, locale);
      case MermaidDiagramFamily.bar:
        final directive = spec.trimLeft().split(RegExp(r'\s+')).first.toLowerCase();
        final kind = switch(directive) {
          'linechart' => PlotKind.line,
          'areachart' => PlotKind.area,
          'stepchart' => PlotKind.step,
          'scatter' => PlotKind.scatter,
          _ => PlotKind.bar,
        };
        if(kind != PlotKind.bar || parsed.barData.any((d)=>d.value<0)) {
          final data = StudyChartData.parse(kind,parsed.title ?? '',[
            ['x','y'],
            for(final d in parsed.barData) [d.label,d.value.toString()],
          ]);
          if(data != null) return StudyChart(data:data);
        }
        return _BarRenderer(parsed, textStyle, locale);
      case MermaidDiagramFamily.table:
        return _TableRenderer(parsed, textStyle);
      case MermaidDiagramFamily.unsupported:
        return _UnsupportedDiagramCard(parsed);
    }
  }
}

class _DiagramCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget body;

  const _DiagramCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: theme.colorScheme.tertiary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            body,
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Flowchart
// ---------------------------------------------------------------------------

class _FlowchartRenderer extends StatelessWidget {
  final MermaidSpec spec;
  final TextStyle? textStyle;
  final String locale;

  const _FlowchartRenderer(this.spec, this.textStyle, this.locale);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final nodes = spec.nodes;

    Widget nodeBox(MermaidNode node) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: AppRadius.circularSm,
          ),
          child: Text(
            node.label,
            style: textStyle ?? theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
        );

    final nodeColumn = <Widget>[];
    for (var i = 0; i < nodes.length; i++) {
      nodeColumn.add(KeyedSubtree(
          key: ValueKey('node_${nodes[i].id}'), child: nodeBox(nodes[i])));
      if (i < nodes.length - 1) {
        nodeColumn.add(const Padding(
          padding: EdgeInsets.symmetric(vertical: 2),
          child: Icon(Icons.arrow_downward, size: 20),
        ));
      }
    }

    final edgeChips = <Widget>[
      for (final e in spec.edges)
        LabelCard(
          text: e.label == null
              ? '${e.fromLabel} \u2192 ${e.toLabel}'
              : '${e.fromLabel} \u2192 ${e.toLabel}: ${e.label}',
        ),
    ];

    return _DiagramCard(
      icon: Icons.account_tree,
      title: spec.title ?? l10n?.flowchart ?? 'Flowchart',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (nodeColumn.isNotEmpty)
            Column(crossAxisAlignment: CrossAxisAlignment.center, children: nodeColumn),
          if (edgeChips.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 12, runSpacing: 4, children: edgeChips),
          ],
        ],
      ),
    );
  }
}

class LabelCard extends StatelessWidget {
  final String text;
  const LabelCard({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(AppRadius.resolve(6)),
      ),
      child: Text(text, style: theme.textTheme.bodySmall),
    );
  }
}

// ---------------------------------------------------------------------------
// Pie chart
// ---------------------------------------------------------------------------

/// How a pie slice is textured on top of its fill colour.
///
/// Neighbouring slices alternate patterns so the chart stays readable when
/// hue alone cannot separate them (colour-vision deficiency); the legend
/// swatch repeats the same pattern.
enum PieSlicePattern { solid, hatch, dots }

/// Pie slice fills for [theme], in slice order.
///
/// The categorical chart accents ([AppTheme.chartSeriesColors]) are
/// interleaved with a lightness-shifted counterpart, so consecutive slices
/// alternate between a dark and a light step and clear the WCAG 3:1
/// non-text contrast threshold against each other in light, dark and
/// high-contrast themes. The sequence repeats after
/// `pieSliceColors(theme).length` slices.
///
/// A closed ring cannot clear 3:1 between *every* neighbour and also against
/// the card background for every slice: 3:1 against the card bounds each
/// slice into a narrow luminance band, and a ring of pairwise-contrasting
/// slices would need the product of the ratios around the ring to exceed 1.
/// Adjacency is therefore the priority (it is what the student compares);
/// the slice separator and [pieSlicePattern] carry the remaining identity.
List<Color> pieSliceColors(ThemeData theme) {
  final scheme = theme.colorScheme;
  final dark = scheme.brightness == Brightness.dark;
  final accents = AppTheme.chartSeriesColors(scheme);
  final colors = <Color>[];
  for (var i = 0; i < accents.length; i++) {
    colors
      ..add(accents[i])
      ..add(
        _pieCounterpart(
          accents[i],
          accents[(i + 1) % accents.length],
          dark: dark,
        ),
      );
  }
  return colors;
}

/// The lightness-shifted counterpart of [accent] used for the alternating
/// slice step.
///
/// The default shift moves the accent 0.45 towards the theme's extreme. That
/// is not always enough: high-contrast schemes already use near-white accents
/// in dark mode, so a mid-tone counterpart can nearly match them. If the
/// shifted colour does not clear [_minAdjacentContrast] against [accent] and
/// the [next] accent in the ring, its lightness keeps moving towards the
/// extreme until it does or the extreme is reached.
Color _pieCounterpart(Color accent, Color next, {required bool dark}) {
  final hsl = HSLColor.fromColor(accent);
  var lightness = dark
      ? math.max(hsl.lightness - 0.45, 0.15)
      : math.min(hsl.lightness + 0.45, 0.85);
  Color at(double l) =>
      HSLColor.fromAHSL(1, hsl.hue, hsl.saturation, l).toColor();
  bool clears(double l) =>
      _contrastRatio(at(l), accent) >= _minAdjacentContrast &&
      _contrastRatio(at(l), next) >= _minAdjacentContrast;
  final step = dark ? -0.05 : 0.05;
  while (!clears(lightness) && (dark ? lightness > 0.05 : lightness < 0.95)) {
    lightness += step;
  }
  return at(lightness);
}

/// Target adjacency contrast, above the WCAG 3:1 minimum for margin.
const double _minAdjacentContrast = 3.5;

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

/// Pattern for slice [index] of [count] slices.
///
/// Neighbours always differ: even slices are solid, odd slices hatched, and
/// the closing slice is dotted so the wrap-around pair still separates when
/// an odd slice count breaks the alternation.
PieSlicePattern pieSlicePattern(int index, int count) {
  if (count > 1 && index == count - 1) return PieSlicePattern.dots;
  return index.isEven ? PieSlicePattern.solid : PieSlicePattern.hatch;
}

class _PieRenderer extends StatelessWidget {
  final MermaidSpec spec;
  final TextStyle? textStyle;
  final String locale;

  const _PieRenderer(this.spec, this.textStyle, this.locale);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final slices = spec.slices;
    if (slices.isEmpty) {
      return _DiagramCard(
        icon: Icons.pie_chart,
        title: spec.title ?? l10n?.pieChart ?? 'Pie Chart',
        body: Text(l10n?.noData ?? 'No data', style: theme.textTheme.bodySmall),
      );
    }

    final colors = pieSliceColors(theme);
    final arcs = <_PieArc>[];
    var start = -math.pi / 2;
    for (var i = 0; i < slices.length; i++) {
      final s = slices[i];
      final sweep = s.fraction * 2 * math.pi;
      arcs.add(_PieArc(
        color: colors[i % colors.length],
        pattern: pieSlicePattern(i, slices.length),
        startAngle: start,
        sweepAngle: sweep,
      ));
      start += sweep;
    }

    final legend = <Widget>[
      for (var i = 0; i < slices.length; i++)
        _LegendDot(
          color: colors[i % colors.length],
          pattern: pieSlicePattern(i, slices.length),
          label: slices[i].label,
          fraction: slices[i].fraction,
          locale: locale,
        ),
    ];

    return _DiagramCard(
      icon: Icons.pie_chart,
      title: spec.title ?? l10n?.pieChart ?? 'Pie Chart',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 140,
            child: Center(
              child: CustomPaint(
                size: const Size.square(120),
                painter: _PiePainter(
                  arcs,
                  separatorColor:
                      theme.cardTheme.color ?? theme.colorScheme.surface,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 16, runSpacing: 6, children: legend),
        ],
      ),
    );
  }
}

class _PieArc {
  final Color color;
  final PieSlicePattern pattern;
  final double startAngle;
  final double sweepAngle;
  const _PieArc({
    required this.color,
    required this.pattern,
    required this.startAngle,
    required this.sweepAngle,
  });
}

/// Textures [path] (clipped to [bounds]) with [pattern] in an ink that stays
/// visible on both dark and light slice fills.
void _paintSlicePattern(
  Canvas canvas,
  Path path,
  Rect bounds,
  Color fill,
  PieSlicePattern pattern,
) {
  if (pattern == PieSlicePattern.solid) return;
  final ink =
      ThemeData.estimateBrightnessForColor(fill) == Brightness.dark
          ? Colors.white.withValues(alpha: 0.72)
          : Colors.black.withValues(alpha: 0.55);
  canvas.save();
  canvas.clipPath(path);
  switch (pattern) {
    case PieSlicePattern.solid:
      break;
    case PieSlicePattern.hatch:
      final paint = Paint()
        ..color = ink
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke;
      for (var x = bounds.left - bounds.height;
          x <= bounds.right;
          x += 7) {
        canvas.drawLine(
          Offset(x, bounds.bottom),
          Offset(x + bounds.height, bounds.top),
          paint,
        );
      }
    case PieSlicePattern.dots:
      final paint = Paint()..color = ink;
      for (var x = bounds.left; x <= bounds.right; x += 6) {
        for (var y = bounds.top; y <= bounds.bottom; y += 6) {
          canvas.drawCircle(Offset(x, y), 0.9, paint);
        }
      }
  }
  canvas.restore();
}

class _PiePainter extends CustomPainter {
  final List<_PieArc> arcs;
  final Color separatorColor;
  _PiePainter(this.arcs, {required this.separatorColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 4;
    if (radius <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);
    for (final a in arcs) {
      final path = Path()
        ..moveTo(center.dx, center.dy)
        ..arcTo(rect, a.startAngle, a.sweepAngle, false)
        ..close();
      canvas.drawPath(path, Paint()..color = a.color);
      _paintSlicePattern(canvas, path, rect, a.color, a.pattern);
      canvas.drawPath(
        path,
        Paint()
          ..color = separatorColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PiePainter old) =>
      old.arcs != arcs || old.separatorColor != separatorColor;
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final PieSlicePattern pattern;
  final String label;
  final double fraction;
  final String locale;
  const _LegendDot({
    required this.color,
    required this.pattern,
    required this.label,
    required this.fraction,
    required this.locale,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pct = formatPercent(fraction * 100, locale,
        minFractionDigits: 0, maxFractionDigits: 1);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: 10,
          child: CustomPaint(
            painter: _LegendSwatchPainter(color, pattern),
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            '$label ($pct)',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

class _LegendSwatchPainter extends CustomPainter {
  final Color color;
  final PieSlicePattern pattern;
  _LegendSwatchPainter(this.color, this.pattern);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final path = Path()..addOval(rect.deflate(0.5));
    canvas.drawPath(path, Paint()..color = color);
    _paintSlicePattern(canvas, path, rect, color, pattern);
  }

  @override
  bool shouldRepaint(covariant _LegendSwatchPainter old) =>
      old.color != color || old.pattern != pattern;
}

// ---------------------------------------------------------------------------
// Bar / value-series chart
// ---------------------------------------------------------------------------

class _BarRenderer extends StatelessWidget {
  final MermaidSpec spec;
  final TextStyle? textStyle;
  final String locale;

  const _BarRenderer(this.spec, this.textStyle, this.locale);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final data = spec.barData;
    if (data.isEmpty) {
      return _DiagramCard(
        icon: Icons.bar_chart,
        title: spec.title ?? l10n?.barChart ?? 'Chart',
        body: Text(l10n?.noData ?? 'No data', style: theme.textTheme.bodySmall),
      );
    }
    final maxVal = data.map((d) => d.value).reduce(math.max);
    final heightScale = maxVal > 0 ? (100.0 / maxVal) : 0.0;
    final accent = Theme.of(context).colorScheme.tertiary;

    final bars = <Widget>[
      for (final d in data)
        Semantics(
          label: '${d.label}: ${formatDecimal(d.value, locale, minFractionDigits: 0, maxFractionDigits: 1)}',
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (d.value > 0)
                Container(
                  width: 28,
                  height: d.value * heightScale,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(AppRadius.resolve(AppRadius.xs)),
                    ),
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                formatDecimal(d.value, locale,
                    minFractionDigits: 0, maxFractionDigits: 1),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
    ];

    final xLabels = <Widget>[
      for (final d in data) Text(d.label, style: theme.textTheme.bodySmall),
    ];

    return _DiagramCard(
      icon: Icons.bar_chart,
      title: spec.title ?? l10n?.barChart ?? 'Chart',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 120),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: bars,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(spacing: 16, runSpacing: 4, children: xLabels),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Table
// ---------------------------------------------------------------------------

class _TableRenderer extends StatelessWidget {
  final MermaidSpec spec;
  final TextStyle? textStyle;

  const _TableRenderer(this.spec, this.textStyle);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final headers = spec.tableHeaders;
    final rows = spec.tableRows;
    if (headers.isEmpty && rows.isEmpty) {
      return _DiagramCard(
        icon: Icons.table_chart,
        title: l10n?.tableChart ?? 'Table',
        body: Text(l10n?.noData ?? 'No data', style: theme.textTheme.bodySmall),
      );
    }

    return _DiagramCard(
      icon: Icons.table_chart,
      title: l10n?.tableChart ?? 'Table',
      body: StudyTable(rows: [if(headers.isNotEmpty) headers,...rows]),
    );
  }
}

// ---------------------------------------------------------------------------
// Unsupported fallback (no raw source visible)
// ---------------------------------------------------------------------------

class _UnsupportedDiagramCard extends StatelessWidget {
  final MermaidSpec spec;
  const _UnsupportedDiagramCard(this.spec);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appL10n = AppLocalizations.of(context);
    final label = appL10n?.diagram ?? 'Diagram';
    return _DiagramCard(
      icon: Icons.insights,
      title: label,
      body: Text(
        spec.hint.isEmpty ? 'Unable to render this diagram' : spec.hint,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
