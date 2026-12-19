import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/widgets.dart';
import 'package:studyking/core/widgets/stat_tile.dart';

Widget wrapApp(Widget child) {
  return MaterialApp(
    home: Scaffold(
      body: Builder(builder: (context) => Center(child: child)),
    ),
  );
}

void main() {
  group('MetricCard', () {
    for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
      testWidgets(
        'labels meet contrast at both gradient stops in ${theme.brightness}',
        (tester) async {
          final colors = theme.colorScheme;
          for (final accent in [
            colors.primary,
            colors.secondary,
            colors.tertiary,
          ]) {
            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                home: Scaffold(
                  body: MetricCard(
                    icon: Icons.star,
                    value: '12',
                    label: 'Topics',
                    accent: accent,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final text = tester.widget<Text>(find.text('Topics')).style!.color!;
            expect(text, colors.onSurfaceVariant);
            final container = tester.widget<Container>(
              find
                  .descendant(
                    of: find.byType(GradientContainer),
                    matching: find.byType(Container),
                  )
                  .first,
            );
            final gradient = (container.decoration! as BoxDecoration).gradient!;
            for (final stop in gradient.colors) {
              final background = Color.alphaBlend(
                stop,
                theme.scaffoldBackgroundColor,
              );
              final values = [
                text.computeLuminance(),
                background.computeLuminance(),
              ]..sort();
              expect(
                (values.last + .05) / (values.first + .05),
                greaterThanOrEqualTo(4.5),
              );
            }
          }
        },
      );
    }

    testWidgets('renders icon, value, and label', (tester) async {
      await tester.pumpWidget(
        wrapApp(
          const MetricCard(
            icon: Icons.star,
            value: '95%',
            label: 'Accuracy',
            accent: Colors.amber,
          ),
        ),
      );

      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(find.text('95%'), findsOneWidget);
      expect(find.text('Accuracy'), findsOneWidget);
    });

    testWidgets('renders with different accent color', (tester) async {
      await tester.pumpWidget(
        wrapApp(
          const MetricCard(
            icon: Icons.check_circle,
            value: '42',
            label: 'Completed',
            accent: Colors.green,
          ),
        ),
      );

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.text('42'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
    });

    testWidgets('includes GradientContainer', (tester) async {
      await tester.pumpWidget(
        wrapApp(
          const MetricCard(
            icon: Icons.access_time,
            value: '10h',
            label: 'Study Time',
            accent: Colors.blue,
          ),
        ),
      );

      expect(find.byType(GradientContainer), findsOneWidget);
    });

    testWidgets('displays icon with accent color', (tester) async {
      await tester.pumpWidget(
        wrapApp(
          const MetricCard(
            icon: Icons.trending_up,
            value: '80%',
            label: 'Trend',
            accent: Colors.teal,
          ),
        ),
      );

      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.color, equals(Colors.teal));
    });

    testWidgets('displays value with accent color', (tester) async {
      await tester.pumpWidget(
        wrapApp(
          const MetricCard(
            icon: Icons.school,
            value: '100',
            label: 'Questions',
            accent: Colors.orange,
            valueColor: Colors.orange,
          ),
        ),
      );

      final valueText = tester.widget<Text>(find.text('100'));
      final style = valueText.textSpan?.style;
      expect(style?.color, equals(Colors.orange));
      expect(style?.fontWeight, equals(FontWeight.bold));
    });

    testWidgets('forwards the unit and includes it in the semantics label', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapApp(
          const MetricCard(
            icon: Icons.timer,
            value: '12.5',
            unit: 'h',
            label: 'Study Time',
            accent: Colors.blue,
          ),
        ),
      );

      expect(find.text('12.5h'), findsOneWidget);
      expect(find.bySemanticsLabel('Study Time 12.5h'), findsOneWidget);
      final tile = tester.widget<StatTile>(find.byType(StatTile));
      expect(tile.unit, 'h');
      expect(tile.value, '12.5');
    });

    testWidgets('renders label text with style', (tester) async {
      await tester.pumpWidget(
        wrapApp(
          const MetricCard(
            icon: Icons.star,
            value: '5',
            label: 'Rating',
            accent: Colors.amber,
          ),
        ),
      );

      final labelText = tester.widget<Text>(find.text('Rating'));
      expect(labelText.style, isNotNull);
      expect(labelText.style!.fontSize, greaterThan(0));
    });

    testWidgets('renders within GradientContainer', (tester) async {
      await tester.pumpWidget(
        wrapApp(
          const MetricCard(
            icon: Icons.check,
            value: '1',
            label: 'Test',
            accent: Colors.green,
          ),
        ),
      );

      expect(find.byType(MetricCard), findsOneWidget);
      expect(find.byType(GradientContainer), findsOneWidget);
    });

    testWidgets('has combined semantics label', (tester) async {
      await tester.pumpWidget(
        wrapApp(
          const MetricCard(
            icon: Icons.star,
            value: '95%',
            label: 'Accuracy',
            accent: Colors.amber,
          ),
        ),
      );

      final matchingSemantics = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Accuracy 95%',
      );
      expect(matchingSemantics, findsOneWidget);
      expect(find.bySemanticsLabel('Accuracy 95%'), findsOneWidget);
      expect(find.bySemanticsLabel('Accuracy'), findsNothing);
      expect(find.bySemanticsLabel('95%'), findsNothing);
    });

    testWidgets('forwards valueScale to the stat tile', (tester) async {
      await tester.pumpWidget(
        wrapApp(
          const MetricCard(
            icon: Icons.star,
            value: '12',
            label: 'Topics',
            accent: Colors.amber,
            valueScale: 0.5,
          ),
        ),
      );

      final tile = tester.widget<StatTile>(find.byType(StatTile));
      expect(tile.valueScale, 0.5);
    });
  });
}
