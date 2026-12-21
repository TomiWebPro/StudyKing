import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart' show settingsProvider, SettingsController;
import 'package:studyking/core/widgets/animated_bar_chart.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/weekly_chart.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakeSettingsRepository extends SettingsRepository {
  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(SettingsBox());
}

WeeklyTrendEntry _week(DateTime start, {int attempts = 0, bool isGap = false}) =>
    WeeklyTrendEntry(weekStart: start, attempts: attempts, isGap: isGap);

/// Labels of the bars in the order the chart renders them (left to right).
List<String> _chartLabels(WidgetTester tester) =>
    tester.widget<AnimatedBarChart>(find.byType(AnimatedBarChart)).data.keys.toList();

Widget _buildTestApp(Widget child) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => SettingsController(_FakeSettingsRepository()),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  group('WeeklyChart', () {
    testWidgets('renders with empty trend data', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const WeeklyChart(weeklyTrend: []),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.show_chart), findsOneWidget);
      expect(find.byType(AnimatedBarChart), findsOneWidget);
    });

    testWidgets('labels bars from their week dates, newest first', (tester) async {
      // The tracker emits most-recent-first and the chart keeps that
      // order: the first bar is the current week, the rest are labelled
      // by how many calendar weeks before it they are.
      await tester.pumpWidget(_buildTestApp(
        WeeklyChart(weeklyTrend: [
          _week(DateTime(2026, 11, 2), attempts: 3),
          _week(DateTime(2026, 10, 26), attempts: 10),
          _week(DateTime(2026, 10, 19), attempts: 5),
        ]),
      ));
      await tester.pumpAndSettle();

      expect(_chartLabels(tester), ['This Week', 'Week 1', 'Week 2']);
      expect(find.text('Week 2'), findsOneWidget);
      expect(find.text('Week 1'), findsOneWidget);
      expect(find.text('This Week'), findsOneWidget);
    });

    testWidgets('labels each bar from its own date regardless of list position',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeeklyChart(weeklyTrend: [
          _week(DateTime(2026, 10, 26), attempts: 10),
          _week(DateTime(2026, 11, 2), attempts: 3),
          _week(DateTime(2026, 10, 19), attempts: 5),
        ]),
      ));
      await tester.pumpAndSettle();

      // No index-based reversal: the middle entry is the newest week.
      expect(_chartLabels(tester), ['Week 1', 'This Week', 'Week 2']);
    });

    testWidgets('legacy entries without week starts assume newest-first',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeeklyChart(weeklyTrend: [
          WeeklyTrendEntry(attempts: 5),
          WeeklyTrendEntry(attempts: 10),
          WeeklyTrendEntry(attempts: 3),
        ]),
      ));
      await tester.pumpAndSettle();

      expect(_chartLabels(tester), ['This Week', 'Week 1', 'Week 2']);
    });

    testWidgets('limits to the 7 most recent weeks', (tester) async {
      final trend = List.generate(
        10,
        (i) => _week(DateTime(2026, 11, 2).subtract(Duration(days: 7 * i)),
            attempts: i),
      );
      await tester.pumpWidget(_buildTestApp(
        WeeklyChart(weeklyTrend: trend),
      ));
      await tester.pumpAndSettle();

      final labels = _chartLabels(tester);
      expect(labels, hasLength(7));
      expect(labels.first, 'This Week');
      expect(labels.last, 'Week 6');
      expect(find.text('Week 7'), findsNothing);
    });

    testWidgets('shows default day labels when trend is empty', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const WeeklyChart(weeklyTrend: []),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(AnimatedBarChart), findsOneWidget);
      expect(find.text('Mon'), findsOneWidget);
      expect(find.text('Tue'), findsOneWidget);
      expect(find.text('Wed'), findsOneWidget);
      expect(find.text('Thu'), findsOneWidget);
      expect(find.text('Fri'), findsOneWidget);
      expect(find.text('Sat'), findsOneWidget);
      expect(find.text('Sun'), findsOneWidget);
    });

    testWidgets(
        'fallback day labels stay on their calendar day across a spring-forward',
        (tester) async {
      // Europe/Berlin springs forward on Sunday 2026-03-29, so that
      // calendar day is only 23h long. Anchored at Monday 2026-03-23
      // 23:30, the pre-fix elapsed-time arithmetic
      // (`startOfWeek.add(Duration(days: 6))`) spanned an absolute
      // 24h×6 and landed at 2026-03-30 00:30 — one hour past midnight
      // into Monday — so the Sunday slot rendered "Mon", Monday
      // collided in the label map and Sunday was missing. Calendar-day
      // construction keeps slot 6 on Sunday 2026-03-29 in every
      // timezone; in a zone without DST this is a contract test (the
      // same seven labels must hold).
      await tester.pumpWidget(_buildTestApp(
        WeeklyChart(
          weeklyTrend: const [],
          asOf: DateTime(2026, 3, 23, 23, 30),
        ),
      ));
      await tester.pumpAndSettle();

      const weekdayPrefixes = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      for (final prefix in weekdayPrefixes) {
        expect(find.text(prefix), findsOneWidget,
            reason: 'fallback chart label $prefix');
      }
    });

    testWidgets('renders weekly activity header with semantics', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const WeeklyChart(weeklyTrend: []),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Weekly Activity'), findsOneWidget);
      expect(find.byType(Semantics), findsAtLeast(1));
    });

    testWidgets('single trend entry renders as This Week', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeeklyChart(weeklyTrend: [
          _week(DateTime(2026, 11, 2), attempts: 42),
        ]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('This Week'), findsOneWidget);
      expect(find.byType(AnimatedBarChart), findsOneWidget);
    });

    testWidgets('shows no activity label for gap weeks', (tester) async {
      final trend = [
        _week(DateTime(2026, 11, 2), attempts: 5),
        _week(DateTime(2026, 10, 26), attempts: 0, isGap: true),
      ];

      await tester.pumpWidget(_buildTestApp(WeeklyChart(weeklyTrend: trend)));
      await tester.pumpAndSettle();

      expect(find.text('No activity — you were away this week.'), findsWidgets);
    });

    testWidgets('shows chart without gap legend when no gaps', (tester) async {
      final trend = List.generate(
        3,
        (i) => _week(DateTime(2026, 11, 2).subtract(Duration(days: 7 * i)),
            attempts: 5 + i),
      );

      await tester.pumpWidget(_buildTestApp(WeeklyChart(weeklyTrend: trend)));
      await tester.pumpAndSettle();

      expect(find.text('Weekly Activity'), findsOneWidget);
    });
  });
}
