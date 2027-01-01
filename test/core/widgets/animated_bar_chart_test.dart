import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/animated_bar_chart.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget wrapApp(Widget child) {
  return MaterialApp(
    home: Scaffold(
      body: child,
    ),
  );
}

Widget wrapAppLocalized(Locale locale, Widget child) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: child,
    ),
  );
}

void main() {
  group('AnimatedBarChart', () {
    testWidgets('renders bars for given data', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 10, 'Tue': 20, 'Wed': 15},
          accentColor: Colors.blue,
        ),
      ));

      expect(find.text('Mon'), findsOneWidget);
      expect(find.text('Tue'), findsOneWidget);
      expect(find.text('Wed'), findsOneWidget);
    });

    testWidgets('shows value tooltips by default', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 10, 'Tue': 20},
          accentColor: Colors.blue,
        ),
      ));

      expect(find.text('10'), findsOneWidget);
      expect(find.text('20'), findsOneWidget);
    });

    testWidgets('hides value tooltips when showValueTooltips is false', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 10},
          accentColor: Colors.blue,
          showValueTooltips: false,
        ),
      ));

      expect(find.text('10'), findsNothing);
      expect(find.text('Mon'), findsOneWidget);
    });

    testWidgets('does not show zero value tooltips', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 0},
          accentColor: Colors.blue,
        ),
      ));

      expect(find.text('0'), findsNothing);
      expect(find.text('Mon'), findsOneWidget);
    });

    testWidgets('shows yAxisLabel when provided', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 5},
          accentColor: Colors.blue,
          yAxisLabel: 'Sessions',
        ),
      ));

      expect(find.text('Sessions'), findsOneWidget);
    });

    testWidgets('hides yAxisLabel when not provided', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 5},
          accentColor: Colors.blue,
        ),
      ));

      expect(find.byType(AnimatedBarChart), findsOneWidget);
    });

    testWidgets('handles empty data map', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {},
          accentColor: Colors.blue,
        ),
      ));

      expect(find.byType(AnimatedBarChart), findsOneWidget);
      expect(find.byType(TweenAnimationBuilder), findsNothing);
    });

    testWidgets('renders with custom bar dimensions', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 10},
          accentColor: Colors.red,
          minBarHeight: 60,
          maxBarHeight: 200,
          barWidth: 48,
        ),
      ));

      expect(find.text('Mon'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
    });

    testWidgets('uses Tooltip widget for value tooltips', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 15},
          accentColor: Colors.blue,
        ),
      ));

      expect(find.byType(Tooltip), findsOneWidget);
      expect(find.text('15'), findsOneWidget);
    });

    testWidgets('handles single data entry', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Fri': 42},
          accentColor: Colors.green,
        ),
      ));

      expect(find.text('Fri'), findsOneWidget);
      expect(find.text('42'), findsOneWidget);
    });

    testWidgets('disapplies tooltip for zero value entry', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Sat': 0, 'Sun': 5},
          accentColor: Colors.blue,
        ),
      ));

      expect(find.text('5'), findsOneWidget);
      expect(find.byType(Tooltip), findsOneWidget);
    });

    testWidgets('renders bar containers with TweenAnimationBuilder', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 10},
          accentColor: Colors.blue,
        ),
      ));

      expect(find.byType(TweenAnimationBuilder<double>), findsOneWidget);
    });

    testWidgets('resets animation when data changes', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 10},
          accentColor: Colors.blue,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 20},
          accentColor: Colors.blue,
        ),
      ));

      await tester.pump();
      expect(find.text('Mon'), findsOneWidget);
    });

    testWidgets('uses custom borderRadius', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 10},
          accentColor: Colors.blue,
          borderRadius: 12,
        ),
      ));

      expect(find.text('Mon'), findsOneWidget);
    });

    testWidgets('reduceMotion renders Container instead of TweenAnimationBuilder', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 10, 'Tue': 20},
          accentColor: Colors.blue,
          reduceMotion: true,
        ),
      ));

      expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
      expect(find.text('Mon'), findsOneWidget);
      expect(find.text('Tue'), findsOneWidget);
    });

    testWidgets('reduceMotion shows value tooltips still', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 10},
          accentColor: Colors.blue,
          reduceMotion: true,
        ),
      ));

      expect(find.text('10'), findsOneWidget);
      expect(find.text('Mon'), findsOneWidget);
    });

    testWidgets('reduceMotion handles empty data', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {},
          accentColor: Colors.blue,
          reduceMotion: true,
        ),
      ));

      expect(find.byType(AnimatedBarChart), findsOneWidget);
      expect(find.byType(TweenAnimationBuilder), findsNothing);
    });

    testWidgets('reduceMotion renders bar container with correct decoration', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 10},
          accentColor: Colors.red,
          reduceMotion: true,
        ),
      ));

      final containers = tester.widgetList<Container>(find.byType(Container));
      expect(containers.length, greaterThanOrEqualTo(2));
    });

    testWidgets('reduceMotion renders bars with zero values', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 0, 'Tue': 5},
          accentColor: Colors.blue,
          reduceMotion: true,
        ),
      ));

      expect(find.text('Mon'), findsOneWidget);
      expect(find.text('Tue'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.byType(TweenAnimationBuilder), findsNothing);
    });

    testWidgets('bars have Semantics labels for screen readers', (tester) async {
      await tester.pumpWidget(wrapApp(
        const AnimatedBarChart(
          data: {'Mon': 10, 'Tue': 20, 'Wed': 15},
          accentColor: Colors.blue,
        ),
      ));

      final semanticsNodes = find.byWidgetPredicate(
        (w) => w is Semantics && (w.properties.label ?? '').contains('sessions'),
      );
      expect(semanticsNodes, findsAtLeast(2));

      final labels = semanticsNodes.evaluate().map((e) {
        final widget = e.widget as Semantics;
        return widget.properties.label;
      });

      expect(labels, contains('Mon: 10 sessions'));
      expect(labels, contains('Tue: 20 sessions'));
      expect(labels, contains('Wed: 15 sessions'));
    });

    testWidgets('localizes default Semantics label and value under a non-English locale', (tester) async {
      await tester.pumpWidget(wrapAppLocalized(
        const Locale('es'),
        const AnimatedBarChart(
          data: {'Mon': 10, 'Tue': 0},
          accentColor: Colors.blue,
          gapWeeks: {'Tue'},
        ),
      ));

      final semanticsNodes = find
          .byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').isNotEmpty)
          .evaluate()
          .map((e) => e.widget as Semantics)
          .toList();
      final labels = semanticsNodes.map((s) => s.properties.label).toList();
      final values = semanticsNodes.map((s) => s.properties.value).toList();

      expect(labels, contains('Mon: 10 Sesiones'));
      expect(labels, contains('Sin actividad — estuvo ausente esta semana.'));
      expect(values, contains('Sin actividad — estuvo ausente esta semana.'));
      expect(values, contains('10'));
    });

    testWidgets('localizes Semantics value for gap weeks even with a custom label builder', (tester) async {
      await tester.pumpWidget(wrapAppLocalized(
        const Locale('es'),
        AnimatedBarChart(
          data: {'Lun': 0},
          accentColor: Colors.blue,
          gapWeeks: {'Lun'},
          semanticsLabelBuilder: (day, count) => 'custom $day',
        ),
      ));

      final semantics = find
          .byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').isNotEmpty)
          .evaluate()
          .single
          .widget as Semantics;

      expect(semantics.properties.label, 'custom Lun');
      expect(semantics.properties.value, 'Sin actividad — estuvo ausente esta semana.');
    });

    testWidgets('bar columns stay within the computed bar width at 2x text (#3465)', (tester) async {
      const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      await tester.pumpWidget(wrapApp(
        MediaQuery(
          data: const MediaQueryData(size: Size(800, 600), textScaler: TextScaler.linear(2)),
          child: SizedBox(
            width: 303,
            child: AnimatedBarChart(
              data: {for (final day in days) day: 100},
              accentColor: Colors.blue,
              reduceMotion: true,
            ),
          ),
        ),
      ));

      expect(tester.takeException(), isNull);

      final chart = tester.widget<AnimatedBarChart>(find.byType(AnimatedBarChart));
      final context = tester.element(find.byType(AnimatedBarChart));
      final availableWidth = 303 - ResponsiveUtils.cardPadding(context).horizontal;
      final expectedBarWidth = ((availableWidth - 8 * (days.length - 1)) / days.length)
          .clamp(AnimatedBarChart.minBarWidth, chart.maxBarWidth);
      for (final day in days) {
        final columnWidth = tester.getSize(find.byKey(ValueKey('bar_$day'))).width;
        expect(
          columnWidth,
          lessThanOrEqualTo(expectedBarWidth + 0.01),
          reason: 'column $day is wider than the computed barWidth',
        );
      }

      final countText = tester.widget<Text>(find.text('100').first);
      expect(countText.maxLines, 1);
      expect(countText.overflow, TextOverflow.ellipsis);
    });

    testWidgets('formats values with the es locale in tooltip and semantics (#210)', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(wrapAppLocalized(
        const Locale('es'),
        const AnimatedBarChart(
          data: {'Mon': 1234},
          accentColor: Colors.blue,
          reduceMotion: true,
        ),
      ));

      // Raw `$int` would render 1234; es groups with a period.
      expect(find.byTooltip('1.234'), findsOneWidget);
      expect(find.text('1.234'), findsOneWidget);
      expect(find.text('1234'), findsNothing);
      expect(find.bySemanticsLabel(RegExp(r'Mon: 1\.234')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('formats values with the en locale in tooltip (#210)', (tester) async {
      await tester.pumpWidget(wrapAppLocalized(
        const Locale('en'),
        const AnimatedBarChart(
          data: {'Mon': 1234},
          accentColor: Colors.blue,
          reduceMotion: true,
        ),
      ));

      expect(find.byTooltip('1,234'), findsOneWidget);
    });

    for (final (style, theme) in [
      ("standard", AppTheme.lightTheme()),
      ("1999", AppTheme.archive1999Theme(brightness: Brightness.light)),
      ("2077", AppTheme.city2077Theme(brightness: Brightness.dark)),
    ]) {
      testWidgets("bar heights are proportional on a zero baseline in $style (#4267)", (tester) async {
        await tester.pumpWidget(wrapApp(
          Theme(
            data: theme,
            child: const AnimatedBarChart(
              data: {"a": 2, "b": 8, "c": 0},
              reduceMotion: true,
            ),
          ),
        ));

        double height(String day) =>
            tester.getSize(find.byKey(ValueKey("fill_$day"))).height;
        expect(height("b") / height("a"), closeTo(4, 0.01));
        expect(height("c"), lessThan(height("a")));
      });
    }

    testWidgets("adjacent bars are apart at phone and desktop widths (#4294)", (tester) async {
      for (final width in [320.0, 1200.0]) {
        await tester.pumpWidget(wrapApp(
          SizedBox(
            width: width,
            child: const AnimatedBarChart(
              data: {"a": 2, "b": 8, "c": 5},
              reduceMotion: true,
            ),
          ),
        ));

        final a = tester.getRect(find.byKey(const ValueKey("fill_a")));
        final b = tester.getRect(find.byKey(const ValueKey("fill_b")));
        expect(b.left - a.right, greaterThanOrEqualTo(8));
      }
    });

    testWidgets("a missing week has a tall mark that grows with the text (#4300)", (tester) async {
      Future<double> gapHeight(double scale) async {
        await tester.pumpWidget(wrapApp(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const AnimatedBarChart(
              data: {"a": 0, "b": 8},
              gapWeeks: {"a"},
              reduceMotion: true,
            ),
          ),
        ));
        return tester.getSize(find.byKey(const ValueKey("gap_a"))).height;
      }

      final normal = await gapHeight(1);
      expect(normal, greaterThanOrEqualTo(20));
      expect(await gapHeight(2), normal * 2);
    });
  });
}

