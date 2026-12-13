import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/metric_card.dart';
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
  group('SummaryRow', () {
    testWidgets('one shared inset for header and metric icons', (tester) async {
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
        // The gradient adds a one-pixel border.
        expect(tester.getTopLeft(find.byIcon(Icons.check_circle)).dx, row + 1);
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

      expect(find.text('0%'), findsOneWidget);
      expect(find.text('0.0h'), findsOneWidget);
      expect(find.text('0'), findsAtLeast(1));
    });

    testWidgets('renders with empty stats', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(const SummaryRow(overallStats: OverallStats())),
      );
      await tester.pumpAndSettle();

      expect(find.text('0%'), findsOneWidget);
    });

    testWidgets('displays accuracy percentage', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(SummaryRow(overallStats: OverallStats(accuracy: 85))),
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
    });

    testWidgets('displays weekly activity count', (tester) async {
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

    testWidgets('displays metric card for total questions', (tester) async {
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

      expect(find.byIcon(Icons.quiz_outlined), findsOneWidget);
    });
  });
}
