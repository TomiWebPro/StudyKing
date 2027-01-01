import 'dart:ui' show SemanticsRole;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/study_chart.dart';
import 'package:studyking/core/widgets/chart_legend.dart';
import 'package:studyking/core/widgets/rich_content_renderer.dart';
import 'package:studyking/core/widgets/study_chart.dart';
import '../../helpers/visual_goldens.dart';

const example = r'''## Comparing two walks
The **slope** tells us the speed. Which walker is faster after 2 seconds?
```line Distance over time
| Time (s) | Alex (m) | Sam (m) |
| --- | --- | --- |
| 0 | 0 | 0 |
| 1 | 2 | 1 |
| 2 | 4 | 2 |
| 3 | 6 | 5 |
| 4 | 8 | 8 |
```
For Alex, the speed stays constant.
\[
v = \frac{\Delta d}{\Delta t} = \frac{8}{4} = 2\,\text{m/s}
\]
| Walker | Speed at $t=3$ |
| :--- | ---: |
| Alex | $2$ m/s |
| Sam | $3$ m/s |''';

Widget lesson(String source, {double scale = 1}) => visualApp(
  SingleChildScrollView(
    padding: const EdgeInsets.all(14),
    child: RichContentRenderer(content: source),
  ),
  const Locale('es'),
  ThemeMode.light,
  scale,
);

void main() {
  testWidgets("a y line labels the vertical axis, also at 2x (#4302)", (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phone;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      lesson(
        example.replaceFirst("| Time (s)", "y: Distance (m)\n| Time (s)"),
        scale: 2,
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text("Distance (m)"), findsOneWidget);
    expect(
      tester.widget<StudyChart>(find.byType(StudyChart)).data.yLabel,
      "Distance (m)",
    );
  });

  testWidgets("legend keys differ by more than color (#4261)", (tester) async {
    await tester.pumpWidget(lesson(example));
    await tester.pumpAndSettle();

    expect(
      tester
          .widgetList<ChartLegendEntry>(find.byType(ChartLegendEntry))
          .map((e) => e.series),
      [0, 1],
    );
  });

  testWidgets('large chart titles can wrap above the legend', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phone;
    addTearDown(tester.view.reset);
    const longTitle = 'Distance over time for both walkers';
    await tester.pumpWidget(
      lesson(example.replaceFirst('Distance over time', longTitle), scale: 2),
    );
    await tester.pumpAndSettle();
    final title = tester.getRect(find.text(longTitle));
    expect(title.height, greaterThan(60));
    expect(title.bottom, lessThan(tester.getTopLeft(find.text('Alex (m)')).dy));
    await tester.ensureVisible(find.text('Ver datos'));
    expect(find.text('Ver datos').hitTestable(), findsOneWidget);
  });

  testWidgets('caption follows the plot center and aspect at all widths', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final size in [phone, desktop]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(lesson(example));
      await tester.pumpAndSettle();
      final plot = tester.getRect(
        find.byKey(const ValueKey('study-chart-plot')),
      );
      expect(plot.width, lessThanOrEqualTo(480));
      // The caption is centred under the plot area, right of the tick gutter.
      final gutter =
          (tester.getCenter(find.text('Time (s)')).dx - plot.center.dx) * 2 +
          8;
      expect(gutter, inInclusiveRange(16, 62));
      expect(
        (plot.width - gutter - 8) / (plot.height - 44),
        closeTo(1.5, .01),
      );
    }
  });

  testWidgets('large series sets cycle the same non-error palette', (
    tester,
  ) async {
    for (final count in [5, 7]) {
      final chart = StudyChartData.parse(PlotKind.area, 'Trends', [
        ['x', for (var i = 0; i < count; i++) 'Series $i'],
        ['0', for (var i = 0; i < count; i++) '$i'],
        ['1', for (var i = 0; i < count; i++) '${i + 1}'],
      ])!;
      await tester.pumpWidget(
        visualApp(
          SingleChildScrollView(child: StudyChart(data: chart)),
          const Locale('en'),
          ThemeMode.light,
          1,
        ),
      );
      await tester.pumpAndSettle();
      final entries = find.byType(ChartLegendEntry);
      final error = Theme.of(tester.element(entries.first)).colorScheme.error;
      final colors = tester
          .widgetList<ChartLegendEntry>(entries)
          .map((entry) => entry.color)
          .toList();
      expect(colors, hasLength(count));
      expect(colors, isNot(contains(error)));
      if (count == 7) expect(colors.last, colors.first);
      expect(tester.takeException(), isNull);
    }
  });

  setUpAll(loadScreenshotFonts);
  testWidgets('inspect chart data and render display and table math at 2x', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(lesson(example, scale: 2));
    await tester.pumpAndSettle();
    expect(find.byType(StudyChart), findsOneWidget);
    expect(find.byType(Math), findsNWidgets(4));
    await tester.ensureVisible(find.text('Ver datos'));
    await tester.tap(find.text('Ver datos'));
    await tester.pumpAndSettle();
    expect(find.byType(StudyTable), findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byType(StudyTable),
        matching: find.text('Sam (m)'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('all five plots support negative values and constant series', (
    tester,
  ) async {
    for (final kind in PlotKind.values) {
      await tester.pumpWidget(
        lesson('```${kind.name} Sample\nx | y | z\n1 | -2 | 0\n4 | 3 | 0\n```'),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<StudyChart>(find.byType(StudyChart)).data.kind,
        kind,
      );
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('unfinished and malformed output stays readable', (tester) async {
    await tester.pumpWidget(lesson('```area\nx | y\n1 | 3'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 | 3'), findsOneWidget);
    await tester.pumpWidget(lesson('```area\nx | y\n1 | 3\n2\n```'));
    await tester.pumpAndSettle();
    expect(find.byType(StudyChart), findsNothing);
    expect(find.text('2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('legacy line charts use the line plot', (tester) async {
    await tester.pumpWidget(
      lesson('```mermaid\nlineChart Rain\nQ1 4\nQ2 8\n```'),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<StudyChart>(find.byType(StudyChart)).data.kind,
      PlotKind.line,
    );
  });

  testWidgets('table exposes table, row and columnHeader semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(lesson('| a | b |\n|---|---|\n| 1 | 2 |'));
    await tester.pumpAndSettle();

    final tableNode = tester.getSemantics(find.byType(Table));
    expect(tableNode.getSemanticsData().role, SemanticsRole.table);

    final rowRoles = <SemanticsRole>[];
    final headerCellRoles = <SemanticsRole>[];
    final dataCellRoles = <SemanticsRole>[];
    var rowIndex = 0;
    tableNode.visitChildren((row) {
      rowRoles.add(row.getSemanticsData().role);
      final isHeaderRow = rowIndex == 0;
      row.visitChildren((cell) {
        (isHeaderRow ? headerCellRoles : dataCellRoles).add(
          cell.getSemanticsData().role,
        );
        return true;
      });
      rowIndex++;
      return true;
    });
    expect(rowRoles, isNotEmpty);
    expect(rowRoles, everyElement(SemanticsRole.row));
    expect(headerCellRoles, isNotEmpty);
    expect(headerCellRoles, everyElement(SemanticsRole.columnHeader));
    expect(dataCellRoles, isNotEmpty);
    expect(dataCellRoles, everyElement(SemanticsRole.cell));
    handle.dispose();
  });
}
