import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/study_chart.dart';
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
}
