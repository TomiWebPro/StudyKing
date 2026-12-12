/// Shared instructions for live replies and JSON lesson block content.
const studyVisualGuide = r'''
Use visuals when they clarify a relationship. Use $...$ for inline math,
$$...$$ for display math (including aligned equations and matrices), Markdown
pipe tables for comparisons and fenced mermaid for flowcharts or pie charts.
For trends or graphs use a fenced line, area, step, scatter or bar block.
After the fence name write the title. Use a pipe table inside, with x then
1-4 numeric series. Include units in headers, use decimal points and order x.
Example:
```line Distance over time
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

class StudyChartData {
  final PlotKind kind;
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
  );

  /// Returns null for incomplete or ambiguous series. The caller displays
  /// the source table instead of inventing or dropping samples.
  static StudyChartData? parse(
    PlotKind kind,
    String title,
    List<List<String>> table,
  ) {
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
    );
  }
}
