import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/constants/app_radius.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../utils/logger.dart';
import '../utils/study_chart.dart';
import 'mermaid_diagram.dart';
import 'study_chart.dart';

class RichContentRenderer extends StatelessWidget {
  static final Logger _logger = const Logger('RichContentRenderer');

  static Logger? testLogger;

  static Logger get _effectiveLogger => testLogger ?? _logger;
  final String content;
  final TextStyle? textStyle;
  final TextAlign textAlign;
  final bool displayMode;

  const RichContentRenderer({
    super.key,
    required this.content,
    this.textStyle,
    this.textAlign = TextAlign.start,
    this.displayMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = textStyle ?? DefaultTextStyle.of(context).style;
    final blocks = <Widget>[];
    final prose = <String>[];
    void flush() {
      if (prose.isEmpty) return;
      final text = prose.join('\n').replaceAll(RegExp(r'^\n+|\n+$'), '');
      prose.clear();
      if (text.isEmpty) return;
      var start = 0;
      for (final match in _display.allMatches(text)) {
        final before = text.substring(start, match.start).trimRight();
        if (before.isNotEmpty) blocks.add(_inline(context, before, style));
        final latex = match[1] ?? match[2]!;
        blocks.add(_formula(context, latex, true, style));
        start = match.end;
      }
      final rest = text.substring(start).replaceFirst(RegExp(r'^\n+'), '');
      if (rest.isNotEmpty) blocks.add(_inline(context, rest, style));
    }

    final lines = content.split('\n');
    for (var i = 0; i < lines.length;) {
      final line = lines[i];
      final fence = _fence.firstMatch(line.trim());
      if (fence != null) {
        flush();
        final start = i++;
        while (i < lines.length && lines[i].trim() != '```') {
          i++;
        }
        final raw = lines.sublist(start + 1, i).join('\n');
        if (i == lines.length) {
          // Streaming replies can end in the middle of a row or expression.
          blocks.add(Text(lines.sublist(start).join('\n'), style: style));
          break;
        }
        i++;
        final language = fence[1]!.toLowerCase();
        final title = fence[2]?.trim() ?? '';
        final kind = PlotKind.values.asNameMap()[language];
        if (language == 'mermaid') {
          blocks.add(MermaidDiagram(spec: raw, textStyle: textStyle));
        } else if (language == 'math' ||
            language == 'latex' ||
            language == 'tex') {
          blocks.add(_formula(context, raw, true, style));
        } else if (kind != null || language == 'table') {
          final source = raw.split('\n');
          // "y: Distance (m)" above the table labels the vertical axis.
          final axis = kind == null
              ? null
              : source.map(_yAxis.firstMatch).nonNulls.firstOrNull;
          final rows = source
              .where((s) => s.trim().isNotEmpty && !_yAxis.hasMatch(s))
              .map(tableCells)
              .where((cells) => !tableDivider(cells))
              .toList();
          final chart = kind == null
              ? null
              : StudyChartData.parse(kind, title, rows, yLabel: axis?[1]);
          if (chart != null) {
            blocks.add(StudyChart(data: chart));
          } else if (rows.isNotEmpty &&
              rows.length <= 501 &&
              rows.every((r) => r.length <= 20)) {
            if (title.isNotEmpty) {
              blocks.add(Text(title, style: theme.textTheme.titleSmall));
            }
            blocks.add(_table(context, rows));
          } else {
            blocks.add(Text(raw, style: style));
          }
        } else {
          blocks.add(
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(raw, style: style.copyWith(fontFamily: 'monospace')),
            ),
          );
        }
        continue;
      }
      if (line.contains('|') &&
          i + 1 < lines.length &&
          tableDivider(tableCells(lines[i + 1]))) {
        flush();
        final start = i;
        final rows = [tableCells(line)];
        i += 2;
        while (i < lines.length && lines[i].contains('|')) {
          rows.add(tableCells(lines[i++]));
        }
        blocks.add(
          rows.length <= 501 && rows.every((r) => r.length <= 20)
              ? _table(context, rows)
              : Text(lines.sublist(start, i).join('\n'), style: style),
        );
        continue;
      }
      final heading = _heading.firstMatch(line);
      if (heading != null) {
        flush();
        blocks.add(
          Semantics(
            header: true,
            child: _inline(context, heading[1]!, theme.textTheme.titleMedium!),
          ),
        );
      } else {
        prose.add(line);
      }
      i++;
    }
    flush();
    if (blocks.isEmpty) {
      return Text(content, style: style, textAlign: textAlign);
    }
    if (blocks.length == 1) return blocks.single;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: blocks,
    );
  }

  static final _fence = RegExp(r'^```\s*(\S*)\s*(.*)$');
  static final _yAxis = RegExp(r'^\s*y\s*:\s*([^|]*[^|\s])\s*$');
  static final _heading = RegExp(r'^#{1,4}\s+(.+)$');
  static final _display = RegExp(
    r'(?<!\\)\$\$(.+?)\$\$|\\\[(.+?)\\\]',
    dotAll: true,
  );
  static final _span = RegExp(
    r'(?<!\\)\$(?![\s$])([^\n$]+?)(?<![\\\s])\$|\\\((.+?)\\\)|\*\*(.+?)\*\*',
  );

  Widget _table(BuildContext context, List<List<String>> rows) => StudyTable(
    rows: rows,
    cellBuilder: (value, style) => _inline(context, value, style),
  );

  Widget _inline(BuildContext context, String text, TextStyle style) {
    String unescape(String value) => value.replaceAll(r'\$', r'$');
    final spans = <InlineSpan>[];
    var start = 0;
    for (final match in _span.allMatches(text)) {
      if (start < match.start) {
        spans.add(TextSpan(text: unescape(text.substring(start, match.start))));
      }
      if (match[3] != null) {
        spans.add(
          TextSpan(
            text: match[3],
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      } else {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: _formula(
              context,
              match[1] ?? match[2]!,
              displayMode,
              style,
              // The paragraph already enlarges what stands in its line, so
              // the formula must not do so a second time (#4265).
              scaled: false,
            ),
          ),
        );
      }
      start = match.end;
    }
    if (spans.isEmpty) {
      return Text(unescape(text), style: style, textAlign: textAlign);
    }
    if (start < text.length) {
      spans.add(TextSpan(text: unescape(text.substring(start))));
    }
    return Text.rich(
      TextSpan(children: spans),
      style: style,
      textAlign: textAlign,
    );
  }

  Widget _formula(
    BuildContext context,
    String latex,
    bool display,
    TextStyle style, {
    bool scaled = true,
  }) {
    final size = style.fontSize ?? 16;
    final math = _buildMathWidget(
      context,
      _MathSegment(latex.trim(), displayMode: display),
      style.copyWith(fontSize: display ? size.clamp(20, 32).toDouble() : size),
      scaled ? MediaQuery.textScalerOf(context).scale(16) / 16 : 1,
    );
    final scrolling = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Semantics(
        container: true,
        label: latex.trim(),
        excludeSemantics: true,
        child: math,
      ),
    );
    if (!display) return scrolling;
    return Container(
      padding: const EdgeInsets.all(14),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: AppRadius.circularMd,
      ),
      child: scrolling,
    );
  }

  Widget _buildMathWidget(
    BuildContext context,
    _MathSegment segment,
    TextStyle style,
    double textScale,
  ) {
    try {
      return Math.tex(
        segment.latex,
        mathStyle: segment.displayMode ? MathStyle.display : MathStyle.text,
        textStyle: style,
        textScaleFactor: textScale,
        onErrorFallback: (FlutterMathException e) {
          _effectiveLogger.w(
            'Failed to render LaTeX segment: ${segment.latex}',
            e,
          );
          return Text(
            segment.latex,
            style: TextStyle(
              fontFamily: 'monospace',
              color: Theme.of(context).colorScheme.error,
            ),
          );
        },
      );
    } catch (e, stackTrace) {
      _effectiveLogger.w(
        'Failed to render LaTeX segment: ${segment.latex}',
        e,
        stackTrace,
      );
      return Text(
        segment.latex,
        style: TextStyle(
          fontFamily: 'monospace',
          color: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }
}

class _MathSegment {
  final String latex;
  final bool displayMode;
  _MathSegment(this.latex, {this.displayMode = false});
}
