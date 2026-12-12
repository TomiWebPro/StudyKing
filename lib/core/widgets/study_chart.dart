import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/utils/study_chart.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// The table is always available, including to keyboard and screen reader users.
class StudyChart extends StatelessWidget {
  const StudyChart({super.key, required this.data});
  final StudyChartData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final locale = l10n?.localeName ?? 'en';
    final format = NumberFormat.decimalPattern(locale)
      ..maximumFractionDigits = 12;
    final sci = NumberFormat('0.###E0', locale);
    String number(double n) => n.abs() >= 1e6 || (n != 0 && n.abs() < .0001)
        ? sci.format(n)
        : format.format(n);
    final colors = [cs.primary, cs.tertiary, cs.secondary, cs.error];
    final table = [
      data.headers,
      for (final (i, row) in data.rows.indexed)
        [
          data.xValues == null ? data.labels[i] : number(data.xValues![i]),
          ...row.map(number),
        ],
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (data.title.isNotEmpty)
              Semantics(
                header: true,
                child: Text(data.title, style: theme.textTheme.titleMedium),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                for (final (i, name) in data.headers.skip(1).indexed)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, size: 10, color: colors[i]),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          name,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: cs.onSurface,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 210,
              child: CustomPaint(
                painter: _PlotPainter(
                  data,
                  colors,
                  cs.outlineVariant,
                  theme.textTheme.labelSmall!.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                  MediaQuery.textScalerOf(context),
                  locale,
                ),
              ),
            ),
            Text(
              data.headers.first,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                color: cs.onSurface,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              leading: const Icon(Icons.table_chart_outlined),
              title: Text(
                l10n?.chartData ?? 'View data',
                style: theme.textTheme.labelLarge,
              ),
              children: [StudyTable(rows: table)],
            ),
          ],
        ),
      ),
    );
  }
}

class StudyTable extends StatelessWidget {
  const StudyTable({super.key, required this.rows, this.cellBuilder});
  final List<List<String>> rows;
  final Widget Function(String, TextStyle)? cellBuilder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final width = rows.fold(0, (n, row) => math.max(n, row.length));
    if (width == 0) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: AppRadius.circularSm,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          border: TableBorder(
            horizontalInside: BorderSide(color: cs.outlineVariant),
          ),
          children: [
            for (final (i, row) in rows.indexed)
              TableRow(
                decoration: BoxDecoration(
                  color: i == 0
                      ? cs.primaryContainer
                      : i.isEven
                      ? cs.surfaceContainerLow
                      : cs.surface,
                ),
                children: [
                  for (var j = 0; j < width; j++)
                    Semantics(
                      header: i == 0,
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 76,
                          maxWidth: 240,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: _cell(
                          j < row.length ? row[j] : '',
                          i == 0
                              ? theme.textTheme.labelLarge!.copyWith(
                                  color: cs.onPrimaryContainer,
                                  fontWeight: FontWeight.w700,
                                )
                              : theme.textTheme.bodyMedium!.copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _cell(String text, TextStyle style) =>
      cellBuilder?.call(text, style) ?? Text(text, style: style);
}

class _PlotPainter extends CustomPainter {
  _PlotPainter(
    this.data,
    this.colors,
    this.grid,
    this.style,
    this.scaler,
    this.locale,
  );
  final StudyChartData data;
  final List<Color> colors;
  final Color grid;
  final TextStyle style;
  final TextScaler scaler;
  final String locale;

  @override
  void paint(Canvas canvas, Size size) {
    final count = data.rows.length;
    final values = data.rows.expand((row) => row);
    var low = values.reduce(math.min);
    var high = values.reduce(math.max);
    final bars = data.kind == PlotKind.bar;
    if (bars || data.kind == PlotKind.area) {
      low = math.min(low, 0);
      high = math.max(high, 0);
    }
    if (high == low) {
      final margin = math.max(1.0, low.abs() * .1);
      high += margin;
      low -= margin;
    }
    final x = data.xValues;
    final first = x?.reduce(math.min) ?? 0;
    final last = x?.reduce(math.max) ?? count - 1.0;
    final font = scaler.clamp(maxScaleFactor: 1.6);
    final ticks = NumberFormat.decimalPattern(locale)
      ..maximumFractionDigits = 3;
    final sci = NumberFormat('0.##E0', locale);
    String tick(double value) =>
        (value.abs() >= 10000 || (value.abs() < .001 && value != 0))
        ? sci.format(value)
        : ticks.format(value);
    final label = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: font,
      maxLines: 1,
      ellipsis: '…',
    );
    void measure(String text, double width) {
      label.text = TextSpan(text: text, style: style);
      label.layout(maxWidth: width);
    }

    final gutter = math.min(size.width * .35, font.scale(62));
    final plot = Rect.fromLTRB(gutter, 12, size.width - 8, size.height - 32);
    if (plot.width <= 8) {
      label.dispose();
      return;
    }
    final slot = plot.width / count;
    double px(int i) {
      if (bars) return plot.left + (i + .5) * slot;
      if (first == last) return plot.center.dx;
      return plot.left +
          ((x?[i] ?? i.toDouble()) - first) / (last - first) * plot.width;
    }

    double py(double y) => plot.bottom - (y - low) / (high - low) * plot.height;
    final rule = Paint()..color = grid;
    for (var i = 0; i <= 4; i++) {
      final y = plot.bottom - i * plot.height / 4;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), rule);
      measure(tick(low + (high - low) * i / 4), gutter - 6);
      label.paint(
        canvas,
        Offset(gutter - label.width - 6, y - label.height / 2),
      );
    }
    if (low < 0 && high > 0) {
      canvas.drawLine(
        Offset(plot.left, py(0)),
        Offset(plot.right, py(0)),
        Paint()..color = style.color!,
      );
    }
    final positions = List.generate(count, (i) => i)
      ..sort((a, b) => px(a).compareTo(px(b)));
    double previous = plot.left - 6;
    for (final i in positions) {
      measure(
        x == null ? data.labels[i] : tick(x[i]),
        math.min(80, plot.width / 2),
      );
      final left = (px(i) - label.width / 2).clamp(
        plot.left,
        plot.right - label.width,
      );
      if (left < previous + 5) continue;
      label.paint(canvas, Offset(left, plot.bottom + 6));
      previous = left + label.width;
    }
    label.dispose();
    final seriesCount = data.headers.length - 1;
    for (var j = 0; j < seriesCount; j++) {
      final paint = Paint()..color = colors[j];
      final points = [
        for (var i = 0; i < count; i++) Offset(px(i), py(data.rows[i][j])),
      ];
      if (bars) {
        final width = slot * .78 / seriesCount;
        for (final p in points) {
          final left = p.dx - slot * .39 + j * width;
          canvas.drawRect(
            Rect.fromPoints(
              Offset(left, py(0)),
              Offset(left + width * .93, p.dy),
            ),
            paint,
          );
        }
        continue;
      }
      if (data.kind != PlotKind.scatter) {
        final line = Path()..moveTo(points.first.dx, points.first.dy);
        for (var i = 1; i < count; i++) {
          if (data.kind == PlotKind.step) {
            line.lineTo(points[i].dx, points[i - 1].dy);
          }
          line.lineTo(points[i].dx, points[i].dy);
        }
        if (data.kind == PlotKind.area) {
          final area = Path.from(line)
            ..lineTo(points.last.dx, py(0))
            ..lineTo(points.first.dx, py(0))
            ..close();
          canvas.drawPath(
            area,
            Paint()..color = colors[j].withValues(alpha: .14),
          );
        }
        canvas.drawPath(
          line,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 2.5
            ..color = colors[j],
        );
      }
      if (data.kind == PlotKind.scatter || count < 40) {
        for (final p in points) {
          canvas.drawCircle(p, 3.8, paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_PlotPainter old) =>
      data != old.data ||
      style != old.style ||
      grid != old.grid ||
      scaler != old.scaler ||
      locale != old.locale ||
      colors != old.colors;
}
