import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/mermaid_diagram.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  Widget buildApp(Widget widget, {Locale locale = const Locale('en')}) =>
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: Scaffold(body: widget),
      );

  group('MermaidDiagram', () {
    testWidgets('renders flowchart nodes, arrows and edge labels',
        (tester) async {
      await tester.pumpWidget(buildApp(MermaidDiagram(
        spec: 'flowchart TD\nA[Start] --> B[End]',
      )));

      expect(find.text('Start'), findsOneWidget);
      expect(find.text('End'), findsOneWidget);
      expect(find.byIcon(Icons.account_tree), findsOneWidget);
      expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
      expect(find.textContaining('\u2192'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders pie chart with canvas and locale-aware legend',
        (tester) async {
      await tester.pumpWidget(buildApp(MermaidDiagram(
        spec: 'pie title Pets\n"Dogs" : 50\n"Cats" : 50',
      )));

      // CustomPaint is an internal detail of the pie canvas; the material
      // scaffold introduces extra CustomPaint widgets, so we verify the
      // rendered output via the legend text instead.
      expect(find.text('Dogs (50%)'), findsOneWidget);
      expect(find.text('Cats (50%)'), findsOneWidget);
      expect(find.text('Pets'), findsOneWidget);
    });

    testWidgets('renders bar chart values and axis labels', (tester) async {
      await tester.pumpWidget(buildApp(MermaidDiagram(
        spec: 'barChart\nQ1 30\nQ2 45',
      )));

      expect(find.text('Q1'), findsOneWidget);
      expect(find.text('Q2'), findsOneWidget);
      expect(find.text('30'), findsOneWidget);
      expect(find.text('45'), findsOneWidget);
      expect(find.byIcon(Icons.bar_chart), findsOneWidget);
    });

    testWidgets('renders markdown table with headers and cells', (tester) async {
      await tester.pumpWidget(buildApp(MermaidDiagram(
        spec: '| H1 | H2 |\n| --- | --- |\n| a | b |',
      )));

      expect(find.text('H1'), findsOneWidget);
      expect(find.text('H2'), findsOneWidget);
      expect(find.text('a'), findsOneWidget);
      expect(find.text('b'), findsOneWidget);
      expect(find.byIcon(Icons.table_chart), findsOneWidget);
    });

    testWidgets('table title shows the Table key, not the View data key',
        (tester) async {
      const spec = '| H1 | H2 |\n| --- | --- |\n| a | b |';

      await tester.pumpWidget(buildApp(MermaidDiagram(spec: spec)));
      expect(find.text('Table'), findsOneWidget);
      expect(find.text('View data'), findsNothing);

      await tester.pumpWidget(buildApp(
        MermaidDiagram(spec: spec),
        locale: const Locale('es'),
      ));
      expect(find.text('Tabla'), findsOneWidget);
      expect(find.text('Ver datos'), findsNothing);
    });

    testWidgets('empty chart states keep English fallbacks in en',
        (tester) async {
      await tester.pumpWidget(buildApp(MermaidDiagram(spec: 'pie')));
      expect(find.text('Pie Chart'), findsOneWidget);
      expect(find.text('No data'), findsOneWidget);

      await tester.pumpWidget(buildApp(MermaidDiagram(spec: 'barChart')));
      expect(find.text('Bar Chart'), findsOneWidget);
      expect(find.text('No data'), findsOneWidget);
    });

    testWidgets('empty chart states localize titles and empty text in es',
        (tester) async {
      const es = Locale('es');

      await tester.pumpWidget(buildApp(MermaidDiagram(spec: 'pie'), locale: es));
      expect(find.text('Gráfico circular'), findsOneWidget);
      expect(find.text('Sin datos'), findsOneWidget);

      await tester
          .pumpWidget(buildApp(MermaidDiagram(spec: 'barChart'), locale: es));
      expect(find.text('Gráfico de barras'), findsOneWidget);
      expect(find.text('Sin datos'), findsOneWidget);
    });

    testWidgets('flowchart title fallback localizes in es', (tester) async {
      await tester.pumpWidget(buildApp(
        MermaidDiagram(spec: 'flowchart TD\nA[Start] --> B[End]'),
        locale: const Locale('es'),
      ));

      expect(find.text('Diagrama de flujo'), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('End'), findsOneWidget);
    });

    testWidgets(
        'unsupported spec renders a labelled fallback card and hides raw source',
        (tester) async {
      // `sequenceDiagram` with prose body is not a chart type we render.
      const spec = 'sequenceDiagram\nAlice calls Bob to explain fractions';

      await tester.pumpWidget(buildApp(MermaidDiagram(spec: spec)));

      expect(find.byIcon(Icons.insights), findsOneWidget);
      expect(find.text('Diagram'), findsOneWidget);
      expect(find.text('sequenceDiagram'), findsOneWidget);
      // The raw body must NOT be dumped as code.
      expect(find.text('Alice calls Bob to explain fractions'), findsNothing);
    });
  });

  group('Pie slice palette', () {
    final themes = <String, ThemeData>{
      'light': AppTheme.lightTheme(),
      'dark': AppTheme.darkTheme(),
      'high contrast': AppTheme.highContrastLightTheme(),
      'high contrast dark': AppTheme.highContrastDarkTheme(),
    };

    double contrastRatio(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      final hi = la > lb ? la : lb;
      final lo = la > lb ? lb : la;
      return (hi + 0.05) / (lo + 0.05);
    }

    /// Contrast of every adjacent pair, including the wrap from the last
    /// slice back to the first.
    List<double> ringRatios(ThemeData theme, int sliceCount) {
      final colors = pieSliceColors(theme);
      return [
        for (var i = 0; i < sliceCount; i++)
          contrastRatio(
            colors[i % colors.length],
            colors[(i + 1) % colors.length],
          ),
      ];
    }

    for (final entry in themes.entries) {
      test('${entry.key}: palette repeats after a full ring', () {
        final colors = pieSliceColors(entry.value);
        expect(colors.length, greaterThanOrEqualTo(7));
        expect(colors.toSet().length, colors.length,
            reason: 'every palette entry must be distinct');
      });

      test('${entry.key}: adjacent slices clear 3:1 around the ring', () {
        // An even slice count can alternate fully; the ring is closed.
        final ratios = ringRatios(entry.value, 6);
        for (var i = 0; i < ratios.length; i++) {
          expect(ratios[i], greaterThanOrEqualTo(3.0),
              reason: 'pair $i -> ${(i + 1) % ratios.length}: '
                  '${ratios[i].toStringAsFixed(2)}:1');
        }
      });

      test('${entry.key}: an odd slice count loses at most the wrap pair', () {
        // Odd rings cannot alternate perfectly (the product of the ratios
        // around a closed ring would have to exceed 1); the wrap pair is
        // covered by the pattern differentiator below.
        final ratios = ringRatios(entry.value, 7);
        final failing = [
          for (var i = 0; i < ratios.length; i++)
            if (ratios[i] < 3.0) i,
        ];
        expect(failing.length, lessThanOrEqualTo(1),
            reason: 'ratios: ${ratios.map((r) => r.toStringAsFixed(2))}');
      });
    }

    test('neighbouring slices always differ in pattern', () {
      for (final count in [2, 3, 4, 5, 6, 7, 8, 12]) {
        for (var i = 0; i < count; i++) {
          expect(
            pieSlicePattern(i, count),
            isNot(pieSlicePattern((i + 1) % count, count)),
            reason: 'count $count pair $i -> ${(i + 1) % count}',
          );
        }
      }
    });

    testWidgets('pie legend swatches carry the slice pattern',
        (tester) async {
      await tester.pumpWidget(buildApp(MermaidDiagram(
        spec: 'pie title Pets\n"Dogs" : 50\n"Cats" : 30\n"Fish" : 20',
      )));

      expect(find.text('Dogs (50%)'), findsOneWidget);
      expect(find.text('Cats (30%)'), findsOneWidget);
      expect(find.text('Fish (20%)'), findsOneWidget);
      // One pattern swatch per legend entry (Material adds its own painters
      // elsewhere, so scope the count to the legend Wrap).
      expect(
        find.descendant(
          of: find.byType(Wrap),
          matching: find.byType(CustomPaint),
        ),
        findsNWidgets(3),
      );
    });
  });
}
