import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/rendering.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/metric_card.dart';
import 'package:studyking/core/widgets/stat_tile.dart';
import 'package:studyking/features/dashboard/presentation/widgets/collapsible_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/summary_row.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets("figures keep their unit order in a right-to-left layout (#4301 #4288)", (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildTestApp(
        const Directionality(
          textDirection: TextDirection.rtl,
          child: SummaryRow(
            overallStats: OverallStats(accuracy: 85, totalAttempts: 3, totalStudyTimeHours: 12),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final values = tester
        .widgetList<RichText>(find.byType(RichText))
        .where((t) => t.text.toPlainText().contains(RegExp(r"[0-9]")));
    expect(values, isNotEmpty);
    expect(values.map((t) => t.textDirection).toSet(), {TextDirection.ltr});
  });

  group('SummaryRow', () {
    testWidgets('column count follows card width across window breakpoints', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final (window, available, columns) in [
        (375.0, 375.0, 2),
        (768.0, 700.0, 3),
        (900.0, 820.0, 3),
        (1100.0, 1000.0, 5),
        (1200.0, 700.0, 3),
        (1200.0, 1000.0, 5),
      ]) {
        tester.view.physicalSize = Size(window, 800);
        await tester.pumpWidget(
          _buildTestApp(SizedBox(width: available, child: const SummaryRow())),
        );
        await tester.pumpAndSettle();
        final cards = find.byType(MetricCard);
        final firstRow = tester.getTopLeft(cards.first).dy;
        final rowCount = [
          for (var i = 0; i < 5; i++)
            if (tester.getTopLeft(cards.at(i)).dy == firstRow) i,
        ].length;
        expect(rowCount, columns);
        expect(tester.getTopRight(cards.last).dx, closeTo(available, 0.01));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('reads the heading and each metric separately in order', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const stats = OverallStats(
        accuracy: 85,
        totalStudyTimeHours: 12.5,
        dailyActivity: 6,
        topicsStudied: 7,
        totalAttempts: 100,
      );
      const words = {
        'en': (today: 'Attempts Today', total: 'Total Attempts', unit: 'h'),
        'es': (today: 'Intentos hoy', total: 'Intentos totales', unit: '\u00a0h'),
        'de': (
          today: 'Versuche heute',
          total: 'Versuche insgesamt',
          unit: '\u00a0h',
        ),
        'zh': (today: '今日作答', total: '作答总次数', unit: '小时'),
      };
      for (final locale in AppLocalizations.supportedLocales) {
        final (:today, :total, :unit) = words[locale.languageCode]!;
        for (final width in [375.0, 1200.0]) {
          tester.view.physicalSize = Size(width, 1200);
          for (final scale in [1.0, 2.0]) {
            await tester.pumpWidget(
              MaterialApp(
                locale: locale,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: Scaffold(
                  body: MediaQuery(
                    data: MediaQueryData(
                      size: Size(width, 1200),
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: const SummaryRow(overallStats: stats),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final metrics = tester.widgetList<MetricCard>(
              find.byType(MetricCard),
            );
            expect(metrics, hasLength(5));
            expect(metrics.elementAt(2).label, today);
            expect(metrics.last.label, total);
            expect(metrics.elementAt(1).unit, unit);
            expect(
              metrics.elementAt(1).value,
              const {'es', 'de'}.contains(locale.languageCode)
                  ? '12,5'
                  : '12.5',
            );
            final labels = tester.semantics
                .simulatedAccessibilityTraversal()
                .map((node) => node.label)
                .where((label) => label.isNotEmpty);
            expect(labels, [
              lookupAppLocalizations(locale).summary,
              for (final metric in metrics)
                '${metric.label} ${metric.value}${metric.unit ?? ''}',
            ]);
          }
        }
      }
    });

    testWidgets('each metric has padding inside the dashboard card inset', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final (width, inset) in [(375.0, 12.0), (1200.0, 20.0)]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpWidget(
          _buildTestApp(const DashboardCard(body: SummaryRow())),
        );
        await tester.pumpAndSettle();
        final row = tester.getTopLeft(find.byType(SummaryRow)).dx;
        final material = find
            .descendant(of: find.byType(Card), matching: find.byType(Material))
            .first;
        expect(row - tester.getTopLeft(material).dx, inset);
        expect(tester.getTopLeft(find.byIcon(Icons.summarize)).dx, row);
        final cards = find.byType(MetricCard);
        for (var index = 0; index < 5; index++) {
          final card = cards.at(index);
          final icon = find.descendant(of: card, matching: find.byType(Icon));
          // Eight logical pixels inside the edge, then the badge.
          expect(
            tester.getTopLeft(icon).dx - tester.getTopLeft(card).dx,
            8 + StatTile.badgeInset,
          );
        }
      }
    });

    testWidgets(
      'Spanish summary cards share heights within each row at every scale',
      (tester) async {
        for (final scale in [1.0, 1.5, 2.0]) {
          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('es'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: MediaQuery(
                    data: MediaQueryData(
                      size: const Size(375, 800),
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: const SizedBox(width: 375, child: SummaryRow()),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final cards = find.byType(MetricCard);
          expect(cards, findsNWidgets(5));
          final heights = [
            for (var index = 0; index < 5; index++)
              tester.getSize(cards.at(index)).height,
          ];
          expect(heights[0], heights[1]);
          expect(heights[2], heights[3]);
          expect(heights.last, lessThanOrEqualTo(heights[0]));
          expect(tester.getSize(cards.last).width, 375);
        }
      },
    );

    testWidgets('renders with null stats gracefully', (tester) async {
      await tester.pumpWidget(_buildTestApp(const SummaryRow()));
      await tester.pumpAndSettle();

      expect(find.text('–'), findsOneWidget);
      expect(find.text('0%'), findsNothing);
      final studyTime = tester.widget<MetricCard>(
        find.byWidgetPredicate(
          (widget) => widget is MetricCard && widget.icon == Icons.timer,
        ),
      );
      expect(studyTime.value, '0.0');
      expect(studyTime.unit, 'h');
      expect(find.text('0.0h'), findsOneWidget);
      expect(find.text('0'), findsAtLeast(1));
    });

    testWidgets('renders with empty stats', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(const SummaryRow(overallStats: OverallStats())),
      );
      await tester.pumpAndSettle();

      expect(find.text('–'), findsOneWidget);
      expect(find.text('0%'), findsNothing);
    });

    testWidgets('only a measured zero uses the low accuracy color', (
      tester,
    ) async {
      for (final attempts in [0, 1]) {
        await tester.pumpWidget(
          _buildTestApp(
            SummaryRow(overallStats: OverallStats(totalAttempts: attempts)),
          ),
        );
        await tester.pumpAndSettle();
        final first = find.byType(MetricCard).first;
        final tile = tester.widget<MetricCard>(first);
        final context = tester.element(first);
        expect(tile.value, attempts == 0 ? '–' : '0%');
        expect(
          tile.accent,
          attempts == 0
              ? Theme.of(context).colorScheme.onSurfaceVariant
              : AppTheme.progressColor(0, context),
        );
        expect(tile.valueColor, tile.accent);
      }
    });

    testWidgets('displays accuracy percentage', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          SummaryRow(
            overallStats: OverallStats(accuracy: 85, totalAttempts: 100),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('85%'), findsOneWidget);
    });

    testWidgets('displays study time hours', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          SummaryRow(overallStats: OverallStats(totalStudyTimeHours: 12.5)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('12.5h'), findsOneWidget);
      final studyTime = tester.widget<MetricCard>(
        find.byWidgetPredicate(
          (widget) => widget is MetricCard && widget.icon == Icons.timer,
        ),
      );
      expect(studyTime.value, '12.5');
      expect(studyTime.unit, 'h');
      expect(find.bySemanticsLabel('Study Time 12.5h'), findsOneWidget);
    });

    testWidgets('displays today’s attempt count', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          SummaryRow(overallStats: OverallStats(dailyActivity: 15)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('15'), findsAtLeast(1));
    });

    testWidgets('displays topics studied count', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(SummaryRow(overallStats: OverallStats(topicsStudied: 7))),
      );
      await tester.pumpAndSettle();

      expect(find.text('7'), findsAtLeast(1));
    });

    testWidgets('renders MetricCard widgets for each stat', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          SummaryRow(
            overallStats: OverallStats(
              accuracy: 80,
              totalStudyTimeHours: 10,
              weeklyActivity: 20,
              topicsStudied: 5,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.byIcon(Icons.timer), findsOneWidget);
      expect(find.byIcon(Icons.trending_up), findsOneWidget);
      expect(find.byIcon(Icons.book), findsOneWidget);
    });

    testWidgets('displays total attempts metric icon', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          SummaryRow(
            overallStats: OverallStats(
              accuracy: 75,
              totalStudyTimeHours: 10,
              weeklyActivity: 5,
              topicsStudied: 3,
              totalAttempts: 1500,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.byIcon(Icons.timer), findsOneWidget);
      expect(find.byIcon(Icons.trending_up), findsOneWidget);
      expect(find.byIcon(Icons.book), findsOneWidget);
    });

    testWidgets('handles large stats values', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          SummaryRow(
            overallStats: OverallStats(
              accuracy: 100,
              totalStudyTimeHours: 999,
              weeklyActivity: 9999,
              topicsStudied: 500,
              totalAttempts: 99999,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.quiz_outlined), findsOneWidget);
    });

    testWidgets('displays total attempts with its count', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          SummaryRow(
            overallStats: OverallStats(
              accuracy: 50,
              totalStudyTimeHours: 5,
              weeklyActivity: 3,
              topicsStudied: 2,
              totalAttempts: 42,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Total Attempts 42'), findsOneWidget);
    });

    testWidgets('hours value never wraps at 375 in en/es at 1x and 2x', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.view.physicalSize = const Size(375, 800);
      for (final locale in [const Locale('en'), const Locale('es')]) {
        for (final scale in [1.0, 2.0]) {
          await tester.pumpWidget(
            MaterialApp(
              locale: locale,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(
                    size: const Size(375, 800),
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: const SingleChildScrollView(
                    child: SizedBox(
                      width: 375,
                      child: SummaryRow(
                        overallStats: OverallStats(totalStudyTimeHours: 12.5),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final tile = find.byWidgetPredicate(
            (widget) => widget is MetricCard && widget.icon == Icons.timer,
          );
          final value = tester.widget<Text>(
            find.descendant(
              of: tile,
              matching: find.byWidgetPredicate(
                (widget) => widget is Text && widget.textSpan != null,
              ),
            ),
          );
          expect(
            value.textSpan!.toPlainText(),
            locale.languageCode == 'es' ? '12,5\u00a0h' : '12.5h',
          );
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: tile, matching: find.byType(RichText)).first,
          );
          expect(paragraph.didExceedMaxLines, isFalse);
        }
      }
    });
  });
}
