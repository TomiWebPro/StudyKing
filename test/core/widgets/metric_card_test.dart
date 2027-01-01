import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/stat_tile.dart';
import 'package:studyking/core/widgets/widgets.dart';

Widget wrapApp(Widget child) {
  return MaterialApp(
    home: Scaffold(
      body: Builder(builder: (context) => Center(child: child)),
    ),
  );
}

/// Bounding box of the painted KPI ink (icon, value and label) of [card].
Rect _inkBounds(WidgetTester tester, Finder card) {
  final rects = <Rect>[];
  void add(Finder finder) {
    for (final element in finder.evaluate()) {
      final box = element.renderObject! as RenderBox;
      rects.add(box.localToGlobal(Offset.zero) & box.size);
    }
  }

  add(find.descendant(of: card, matching: find.byType(Icon)));
  // The value Text lives in a FittedBox and reports its unscaled layout
  // rect, so measure the fitted box itself.
  add(find.descendant(of: card, matching: find.byType(FittedBox)));
  for (final element
      in find.descendant(of: card, matching: find.byType(Text)).evaluate()) {
    if (element.findAncestorWidgetOfExactType<FittedBox>() != null) continue;
    final box = element.renderObject! as RenderBox;
    rects.add(box.localToGlobal(Offset.zero) & box.size);
  }
  return rects.reduce((a, b) => a.expandToInclude(b));
}

Color _cardFill(WidgetTester tester) =>
    (tester
                .widget<Container>(
                  find
                      .descendant(
                        of: find.byType(MetricCard),
                        matching: find.byType(Container),
                      )
                      .first,
                )
                .decoration!
            as BoxDecoration)
        .color!;

void main() {
  group('MetricCard', () {
    for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
      testWidgets(
        'labels and figures meet contrast on the card in ${theme.brightness}',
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
            final background = _cardFill(tester);
            expect(background, theme.cardTheme.color);
            final figure = tester
                .widget<StatTile>(find.byType(StatTile))
                .valueColor!;
            for (final ink in [text, figure]) {
              final values = [
                ink.computeLuminance(),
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

    testWidgets('marks the figure with its accent on the badge only', (tester) async {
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

      final context = tester.element(find.byType(StatTile));
      expect(tester.widget<Icon>(find.byIcon(Icons.access_time)).color, Colors.blue);
      expect(
        tester.widget<StatTile>(find.byType(StatTile)).valueColor,
        Theme.of(context).colorScheme.onSurface,
      );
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

    testWidgets('sits on the surface of a card', (tester) async {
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
      final context = tester.element(find.byType(StatTile));
      expect(_cardFill(tester), Theme.of(context).colorScheme.surfaceContainerLow);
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

    // #227: wide cards may opt into centering instead of stranding the KPI
    // ink against the left edge.
    testWidgets('startAligned defaults to true and keeps ink at the start', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapApp(
          const SizedBox(
            width: 400,
            child: MetricCard(
              icon: Icons.star,
              value: '12',
              label: 'Topics',
              accent: Colors.amber,
            ),
          ),
        ),
      );

      expect(
        tester.widget<StatTile>(find.byType(StatTile)).startAligned,
        isTrue,
      );
      final card = tester.getRect(find.byType(MetricCard));
      for (final words in [find.text('12', findRichText: true), find.text('Topics')]) {
        expect(tester.getRect(words).left, lessThan(card.left + 32));
      }
    });

    testWidgets('startAligned: false centers the KPI ink in the card', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapApp(
          const SizedBox(
            width: 400,
            child: MetricCard(
              icon: Icons.star,
              value: '12',
              label: 'Topics',
              accent: Colors.amber,
              startAligned: false,
            ),
          ),
        ),
      );

      expect(
        tester.widget<StatTile>(find.byType(StatTile)).startAligned,
        isFalse,
      );
      final card = tester.getRect(find.byType(MetricCard));
      final ink = _inkBounds(tester, find.byType(MetricCard));
      expect(ink.center.dx, closeTo(card.center.dx, 1));
    });
  });
}
