import 'dart:math' as math;

import 'package:intl/intl.dart' show NumberFormat;

/// Shared instructions for live replies and JSON lesson block content.
const studyVisualGuide = r'''
Use visuals when they clarify a relationship. Use $...$ for inline math,
$$...$$ for display math (including aligned equations and matrices), Markdown
pipe tables for comparisons and fenced mermaid for flowcharts or pie charts.
For trends or graphs use a fenced line, area, step, scatter or bar block.
After the fence name write the title. Use a pipe table inside, with x then
1-4 numeric series. Include units in headers, use decimal points and order x.
A line "y: quantity (unit)" above the table labels the vertical axis.
Example:
```line Distance over time
y: Distance (m)
| Time (s) | A (m) | B (m) |
| --- | --- | --- |
| 0 | 0 | 0 |
| 1 | 2 | 1 |
| 2 | 4 | 4 |
```
Explain the takeaway. Label illustrative data. Localize titles and labels.
In JSON, keep all markup inside content strings and escape newlines and backslashes.
''';

enum PlotKind { line, area, step, scatter, bar }

/// Keep empty cells in place so missing data never shifts into another series.
List<String> tableCells(String line) {
  var row = line.trim();
  if (row.startsWith('|')) row = row.substring(1);
  if (row.endsWith('|') && !row.endsWith(r'\|')) {
    row = row.substring(0, row.length - 1);
  }
  return row
      .split(RegExp(r'(?<!\\)\|'))
      .map((cell) => cell.trim().replaceAll(r'\|', '|'))
      .toList();
}

bool tableDivider(List<String> cells) =>
    cells.length > 1 &&
    cells.every((cell) => RegExp(r'^:?-+:?$').hasMatch(cell));

/// A value axis with evenly spaced, readable ticks that contain the data.
class ChartAxis {
  const ChartAxis._(this.low, this.high, this.step, this.ticks);

  final double low;
  final double high;
  final double step;
  final List<double> ticks;

  /// Ticks at multiples of 1, 2, 2.5 or 5 times a power of ten, in at most
  /// about [intervals] steps. A constant range gets room on both sides.
  factory ChartAxis.nice(double low, double high, [int intervals = 4]) {
    if (high == low) {
      final margin = math.max(1.0, low.abs() * .1);
      high += margin;
      low -= margin;
    }
    final raw = (high - low) / intervals;
    final power = math
        .pow(10.0, (math.log(raw) / math.ln10).floor())
        .toDouble();
    final step =
        power *
        const [
          1.0,
          2.0,
          2.5,
          5.0,
          10.0,
        ].firstWhere((m) => m * power >= raw * (1 - 1e-9), orElse: () => 10.0);
    // The tolerance keeps 0.3 / 0.1 from rounding to a further tick.
    final first = (low / step + 1e-9).floor();
    final count = (high / step - 1e-9).ceil() - first;
    final ticks = [for (var i = 0; i <= count; i++) (first + i) * step];
    return ChartAxis._(
      math.min(ticks.first, low),
      math.max(ticks.last, high),
      step,
      ticks,
    );
  }

  /// [value] with no more decimals than the step needs, in [locale].
  String format(double value, String locale) {
    final largest = math.max(low.abs(), high.abs());
    if (value != 0 && (largest >= 10000 || step < .001)) {
      return NumberFormat('0.##E0', locale).format(value);
    }
    var decimals = 0;
    while (decimals < 4) {
      final scaled = step * math.pow(10, decimals);
      if ((scaled - scaled.roundToDouble()).abs() < 1e-6) break;
      decimals++;
    }
    return (NumberFormat.decimalPattern(
      locale,
    )..maximumFractionDigits = decimals).format(value);
  }
}

class StudyChartData {
  final PlotKind kind;

  /// What the vertical axis measures, when the author said so.
  final String? yLabel;
  final String title;
  final List<String> headers;
  final List<String> labels;
  final List<List<double>> rows;
  final List<double>? xValues;

  StudyChartData._(
    this.kind,
    this.title,
    this.headers,
    this.labels,
    this.rows,
    this.xValues,
    this.yLabel,
  );

  /// Returns null for incomplete or ambiguous series. The caller displays
  /// the source table instead of inventing or dropping samples.
  static StudyChartData? parse(
    PlotKind kind,
    String title,
    List<List<String>> table, {
    String? yLabel,
  }) {
    if (table.length < 2 || table.length > 501) return null;
    final headers = table.first;
    if (headers.length < 2 || headers.length > 20) return null;
    final labels = <String>[];
    final rows = <List<double>>[];
    final x = <double>[];
    for (final row in table.skip(1)) {
      if (row.length != headers.length || row.first.isEmpty) return null;
      final values = <double>[];
      for (final cell in row.skip(1)) {
        final n = double.tryParse(cell);
        if (n == null || !n.isFinite || n.abs() > 1e100) return null;
        values.add(n);
      }
      final number = double.tryParse(row.first);
      if (number != null && number.isFinite && number.abs() <= 1e100) {
        x.add(number);
      }
      labels.add(row.first);
      rows.add(values);
    }
    return StudyChartData._(
      kind,
      title,
      headers,
      labels,
      rows,
      kind != PlotKind.bar && x.length == labels.length ? x : null,
      yLabel,
    );
  }
}
