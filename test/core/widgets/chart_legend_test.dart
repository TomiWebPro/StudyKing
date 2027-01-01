import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/chart_legend.dart';

import '../../helpers/visual_goldens.dart';

void main() {
  testWidgets('series and compact labels share their spacing and style', (
    tester,
  ) async {
    await tester.pumpWidget(
      visualApp(
        const Column(
          children: [
            ChartLegendEntry(label: 'Series', color: Colors.blue),
            ChartLegendEntry(
              label: 'No activity',
              color: Colors.grey,
              outlined: true,
            ),
            ChartLegendEntry.compact(label: 'Topic', color: Colors.blue),
          ],
        ),
        const Locale('en'),
        ThemeMode.light,
        1,
      ),
    );
    await tester.pumpAndSettle();

    final style = tester.widget<Text>(find.text('Series')).style;
    for (final (label, size) in [
      ('Series', 10.0),
      ('No activity', 10.0),
      ('Topic', 8.0),
    ]) {
      final text = find.text(label);
      final entry = find.ancestor(
        of: text,
        matching: find.byType(ChartLegendEntry),
      );
      final swatch = find.descendant(
        of: entry,
        matching: find.byType(DecoratedBox),
      );
      expect(tester.getSize(swatch), Size.square(size));
      expect(tester.getRect(text).left - tester.getRect(swatch).right, 6);
      expect(tester.widget<Text>(text).style, style);
      final decoration =
          tester.widget<DecoratedBox>(swatch).decoration as BoxDecoration;
      if (label == 'No activity') {
        expect(decoration.border, Border.all(color: Colors.grey));
      } else {
        expect(decoration.color, Colors.blue);
      }
    }
  });

  testWidgets('legend labels wrap at phone and desktop widths', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const label = 'A long series name with values';
    const colors = [Colors.grey, Colors.green, Colors.teal];
    for (final size in [phone, desktop]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        visualApp(
          const Column(
            children: [
              Wrap(
                children: [
                  ChartLegendEntry(label: label, color: Colors.green),
                  ChartLegendEntry(label: 'Another series', color: Colors.teal),
                ],
              ),
              ChartLegendRamp(
                lowLabel: 'Less',
                highLabel: 'More',
                colors: colors,
                cellSize: 14,
              ),
            ],
          ),
          const Locale('en'),
          ThemeMode.light,
          2,
        ),
      );
      await tester.pumpAndSettle();

      final first = tester.getRect(find.text(label));
      final second = tester.getRect(find.text('Another series'));
      expect(first.right, lessThanOrEqualTo(size.width));
      expect(second.right, lessThanOrEqualTo(size.width));
      if (size == phone) {
        expect(second.top, greaterThanOrEqualTo(first.bottom));
      } else {
        expect(second.top, first.top);
      }
      final swatches = find.byType(ChartRampSwatch);
      expect(swatches, findsNWidgets(colors.length));
      for (final swatch in swatches.evaluate()) {
        expect(
          tester.getSize(find.byWidget(swatch.widget)),
          const Size.square(14),
        );
      }
      expect(
        tester.widget<Text>(find.text('Less')).style,
        tester.widget<Text>(find.text(label)).style,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets("swatches grow with the text and stop at twice (#4283)", (
    tester,
  ) async {
    for (final (scale, side) in [(1.0, 10.0), (1.5, 15.0), (3.0, 20.0)]) {
      await tester.pumpWidget(
        visualApp(
          const ChartLegendEntry(label: "Series", color: Colors.blue),
          const Locale("en"),
          ThemeMode.light,
          scale,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getSize(
          find.descendant(
            of: find.byType(ChartLegendEntry),
            matching: find.byType(DecoratedBox),
          ),
        ),
        Size.square(side),
      );
    }
  });
}
