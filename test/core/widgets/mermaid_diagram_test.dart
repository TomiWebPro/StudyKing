import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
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

    for (final scale in [1.0, 2.0]) {
      testWidgets('bar values fit above axis labels at ${scale}x (#3460)',
          (tester) async {
        await tester.pumpWidget(buildApp(MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: MermaidDiagram(spec: 'barChart\nQ1 30\nQ2 45'),
        )));

        expect(tester.takeException(), isNull);
        expect(find.text('Q1'), findsOneWidget);
        expect(find.text('Q2'), findsOneWidget);
        expect(find.text('30'), findsOneWidget);
        expect(find.text('45'), findsOneWidget);
        expect(find.byIcon(Icons.bar_chart), findsOneWidget);
        expect(tester.getBottomLeft(find.text('45')).dy,
            lessThan(tester.getTopLeft(find.text('Q2')).dy));
      });
    }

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

  group('text-scale overflow (#4167)', () {
    void usePhoneViewportAt2x(WidgetTester tester) {
      tester.view.physicalSize = const Size(375, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }

    testWidgets('long diagram title does not overflow at 2x on 375dp',
        (tester) async {
      usePhoneViewportAt2x(tester);

      const title =
          'Distribution of Study Time Across Every Subject This Term';
      await tester.pumpWidget(buildApp(MermaidDiagram(
        spec: 'pie title $title\n"Dogs" : 50\n"Cats" : 50',
      )));
      await tester.pumpAndSettle();

      expect(find.text(title), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('long pie legend label does not overflow at 2x on 375dp',
        (tester) async {
      usePhoneViewportAt2x(tester);

      const label = 'A Very Long Legend Label That Keeps Going And Going';
      await tester.pumpWidget(buildApp(MermaidDiagram(
        spec: 'pie title Pets\n"$label" : 50\n"Cats" : 50',
      )));
      await tester.pumpAndSettle();

      expect(find.text('$label (50%)'), findsOneWidget);
      expect(tester.takeException(), isNull);

    });
  });
}
