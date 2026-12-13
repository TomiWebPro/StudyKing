import 'dart:ui' show SemanticsAction;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/daily_activity_heatmap.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  group('DailyActivityHeatmap', () {
    testWidgets(
      'screen reader paging and day steps keep the selected week visible',
      (tester) async {
        final anchor = DateTime(2026, 10, 23);
        await tester.pumpWidget(
          _buildTestApp(
            SizedBox(
              width: 375,
              child: DailyActivityHeatmap(now: anchor, dailyTrend: const []),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final summary = find.bySemanticsLabel(RegExp('Activity on 0 days'));
        final node = tester.getSemantics(summary);
        final data = node.getSemanticsData();
        expect(data.hasAction(SemanticsAction.scrollLeft), isTrue);
        expect(data.hasAction(SemanticsAction.scrollRight), isTrue);
        final viewport = find.byType(SingleChildScrollView);
        final scroll = tester
            .widget<SingleChildScrollView>(viewport)
            .controller!;
        expect(scroll.offset, 0);
        for (final action in [
          SemanticsAction.scrollRight,
          SemanticsAction.scrollRight,
          SemanticsAction.decrease,
          SemanticsAction.increase,
        ]) {
          final current = tester.getSemantics(summary);
          current.owner!.performAction(current.id, action);
          await tester.pumpAndSettle();
          expect(scroll.offset, greaterThan(0));
          final announcement = tester.getSemantics(summary).value;
          final day = DateFormat.yMMMd(
            'en',
          ).parse(announcement.split(':').first);
          final rect = tester.getRect(find.byKey(ValueKey(day)));
          final view = tester.getRect(viewport);
          expect(rect.left, greaterThanOrEqualTo(view.left - 0.1));
          expect(rect.right, lessThanOrEqualTo(view.right + 0.1));
          expect(
            find.ancestor(
              of: find.text(announcement),
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.liveRegion == true,
              ),
            ),
            findsOneWidget,
          );
        }
      },
    );

    testWidgets(
      'whole weeks and month labels fit, legend tracks the final week',
      (tester) async {
        final anchor = DateTime(2026, 10, 23);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (final width in [375.0, 1200.0]) {
          tester.view.physicalSize = Size(width, 800);
          await tester.pumpWidget(
            _buildTestApp(
              DailyActivityHeatmap(now: anchor, dailyTrend: const []),
            ),
          );
          await tester.pumpAndSettle();
          final strip = tester.getRect(find.byType(SingleChildScrollView));
          final cell = tester.getSize(find.byKey(ValueKey(anchor)));
          final phone = width == 375;
          expect(cell.width, greaterThanOrEqualTo(phone ? 24 : 20));
          expect(cell.height, greaterThanOrEqualTo(24));
          final visibleWeeks = strip.width / cell.width;
          expect(visibleWeeks, closeTo(phone ? visibleWeeks.floor() : 53, .01));
          expect(
            tester.getRect(find.text('More')).right,
            closeTo(strip.right, 1),
          );
          expect(find.text('Oct 2026'), findsOneWidget);
          expect(find.text('Oct 2025'), phone ? findsNothing : findsOneWidget);
          expect(
            tester
                .widgetList<Scrollbar>(find.byType(Scrollbar))
                .any((bar) => bar.thumbVisibility == true),
            phone,
          );
          final scroll = tester
              .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
              .controller!;
          if (!phone) expect(scroll.position.maxScrollExtent, closeTo(0, .01));
          scroll.jumpTo(scroll.position.maxScrollExtent);
          await tester.pumpAndSettle();
          expect(find.text('Oct 2025'), findsOneWidget);
          expect(find.text('Nov'), findsOneWidget);
          for (final label
              in find
                  .textContaining(RegExp(r'^[A-Z][a-z]{2}( \d{4})?$'))
                  .evaluate()) {
            final rect = tester.getRect(find.byWidget(label.widget));
            expect(rect.left, greaterThanOrEqualTo(strip.left));
            expect(rect.right, lessThanOrEqualTo(strip.right));
          }
          scroll.jumpTo(0);
          await tester.pumpAndSettle();
        }
      },
    );
    for (final brightness in Brightness.values) {
      testWidgets('adjacent levels have 3:1 contrast in $brightness', (
        tester,
      ) async {
        final anchor = DateTime(2026, 10, 23);
        await tester.pumpWidget(
          _buildTestApp(
            Theme(
              data: ThemeData(brightness: brightness),
              child: DailyActivityHeatmap(
                now: anchor,
                dailyTrend: [
                  for (var level = 0; level < 5; level++)
                    DailyTrendEntry(
                      date: DateTime(2026, 10, 19 + level),
                      attempts: level,
                      compositeScore: level / 4,
                    ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        double? previous;
        for (var level = 0; level < 5; level++) {
          final day = find.byKey(ValueKey(DateTime(2026, 10, 19 + level)));
          expect(tester.getSize(day).height, greaterThanOrEqualTo(24));
          final box = tester.widget<Container>(
            find.descendant(of: day, matching: find.byType(Container)).first,
          );
          final luminance = (box.decoration as BoxDecoration).color!
              .computeLuminance();
          if (previous != null) {
            final levels = [previous, luminance]..sort();
            expect(
              (levels.last + .05) / (levels.first + .05),
              greaterThanOrEqualTo(3),
            );
          }
          previous = luminance;
        }
      });
    }

    testWidgets('renders header with heatmap title', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(const DailyActivityHeatmap(dailyTrend: [])),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.calendar_view_day), findsOneWidget);
      expect(find.text('Daily Activity'), findsOneWidget);
    });

    testWidgets('shows the low end of the ramp when trend is empty', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(const DailyActivityHeatmap(dailyTrend: [])),
      );
      await tester.pumpAndSettle();

      expect(find.text('Less'), findsOneWidget);
    });

    testWidgets('renders heatmap cells when trend data provided', (
      tester,
    ) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final trend = [
        DailyTrendEntry(
          date: today,
          attempts: 10,
          accuracy: 80,
          focusSeconds: 300,
          sessions: 2,
          compositeScore: 0.8,
        ),
        DailyTrendEntry(
          date: today.subtract(const Duration(days: 1)),
          attempts: 5,
          accuracy: 60,
          focusSeconds: 120,
          sessions: 1,
          compositeScore: 0.4,
        ),
      ];

      await tester.pumpWidget(
        _buildTestApp(DailyActivityHeatmap(dailyTrend: trend)),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.calendar_view_day), findsOneWidget);
      expect(find.byType(DailyActivityHeatmap), findsOneWidget);
      expect(find.byType(Semantics), findsWidgets);
    });

    testWidgets('semantic label announces rounded accuracy, not raw double', (
      tester,
    ) async {
      await initializeDateFormatting();
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final trend = [
        DailyTrendEntry(
          date: today,
          attempts: 10,
          accuracy: 85.0,
          focusSeconds: 300,
          sessions: 2,
          compositeScore: 0.8,
        ),
      ];

      await tester.pumpWidget(
        _buildTestApp(DailyActivityHeatmap(dailyTrend: trend)),
      );
      await tester.pumpAndSettle();

      final dateStr = DateFormat.yMMMd('en').format(today);
      final semantics = tester.getSemantics(
        find.bySemanticsLabel(RegExp('Activity on 1 day')),
      );
      expect(
        semantics.value,
        '$dateStr: 10 questions, 85% accuracy, 5m focus, 2 sessions',
      );
      // A single adjustable node replaces a separate focus stop per day.
      expect(semantics.hasChildren, isFalse);
      expect(
        semantics.getSemanticsData().hasAction(SemanticsAction.decrease),
        isTrue,
      );
      expect(
        semantics.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
      );
      final cell = find.byKey(ValueKey(today));
      await tester.tapAt(tester.getTopLeft(cell) + const Offset(0.5, 0.5));
      await tester.pumpAndSettle();
      expect(find.text(semantics.value), findsOneWidget);
    });

    testWidgets('renders legend with color squares', (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final trend = [
        DailyTrendEntry(date: today, attempts: 5, compositeScore: 0.5),
      ];

      await tester.pumpWidget(
        _buildTestApp(DailyActivityHeatmap(dailyTrend: trend)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DailyActivityHeatmap), findsOneWidget);
    });

    testWidgets('renders day-of-week labels', (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final trend = [
        DailyTrendEntry(date: today, attempts: 5, compositeScore: 0.5),
      ];

      await tester.pumpWidget(
        _buildTestApp(DailyActivityHeatmap(dailyTrend: trend)),
      );
      await tester.pumpAndSettle();

      expect(find.text('M'), findsWidgets);
      expect(find.text('W'), findsWidgets);
      expect(find.text('F'), findsWidgets);
    });

    group('weekday row alignment', () {
      setUpAll(() async {
        await initializeDateFormatting();
      });

      DateTime lastWeekdayBefore(int weekday) {
        final now = DateTime.now();
        var date = DateTime(now.year, now.month, now.day);
        while (date.weekday != weekday) {
          date = date.subtract(const Duration(days: 1));
        }
        // Keep the first activity strictly in the past so the grid
        // spans a full week even when today is that weekday.
        if (!date.isBefore(DateTime(now.year, now.month, now.day))) {
          date = date.subtract(const Duration(days: 7));
        }
        return date;
      }

      Future<void> pumpWithFirstActivity(
        WidgetTester tester,
        DateTime firstActivity,
      ) async {
        await tester.pumpWidget(
          _buildTestApp(
            DailyActivityHeatmap(
              dailyTrend: [
                DailyTrendEntry(
                  date: firstActivity,
                  attempts: 5,
                  accuracy: 80,
                  focusSeconds: 300,
                  sessions: 1,
                  compositeScore: 0.5,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      /// Top offset of the heatmap cell grid (the row of week columns)
      /// relative to the top of the rendered grid area.
      double gridTop(WidgetTester tester) {
        final weekRow = find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Row),
        );
        expect(weekRow, findsOneWidget);
        return tester.getTopLeft(weekRow).dy;
      }

      testWidgets('places first activity on a Thursday in the Thursday row', (
        tester,
      ) async {
        final thursday = lastWeekdayBefore(DateTime.thursday);
        await pumpWithFirstActivity(tester, thursday);

        final cell = find.byKey(ValueKey(thursday));
        expect(cell, findsOneWidget);
        expect(
          tester.getTopLeft(cell).dy - gridTop(tester),
          3 * tester.getSize(cell).height,
        );
      });

      testWidgets('places first activity on a Monday in the Monday row', (
        tester,
      ) async {
        final monday = lastWeekdayBefore(DateTime.monday);
        await pumpWithFirstActivity(tester, monday);

        final cell = find.byKey(ValueKey(monday));
        expect(cell, findsOneWidget);
        expect(tester.getTopLeft(cell).dy - gridTop(tester), 0.0);
      });
    });

    testWidgets(
      'renders a cell for every day from first activity through today',
      (tester) async {
        await initializeDateFormatting();
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final trend = <DailyTrendEntry>[];
        for (var i = 6; i >= 0; i--) {
          trend.add(
            DailyTrendEntry(
              date: DateTime(today.year, today.month, today.day - i),
              attempts: i + 1,
              accuracy: 50.0 + i,
              focusSeconds: 60 * (i + 1),
              sessions: 1,
              compositeScore: 0.1 * (i + 1),
            ),
          );
        }

        await tester.pumpWidget(
          _buildTestApp(DailyActivityHeatmap(dailyTrend: trend)),
        );
        await tester.pumpAndSettle();

        // Every one of the last 7 days must render a cell with its
        // own day key — no day in [firstActivity, today] may
        // be dropped from the grid (regression guard for the DST
        // day-dropping bug).
        for (var i = 0; i < 7; i++) {
          final day = DateTime(today.year, today.month, today.day - i);
          final dateStr = DateFormat.yMMMd('en').format(day);
          expect(
            find.byKey(ValueKey(day)),
            findsOneWidget,
            reason: 'day $dateStr must render a heatmap cell',
          );
        }
      },
    );

    testWidgets('renders every day across a spring-forward DST transition', (
      tester,
    ) async {
      await initializeDateFormatting();
      // US spring-forward 2026: Sunday Mar 8 -> Monday Mar 9 is a
      // 23-hour local day. With elapsed-time Duration arithmetic
      // (the pre-fix code) the Mar 9 cell is pushed out of the
      // grid and today's activity is dropped. Calendar-day
      // arithmetic keeps both days on midnight. In a timezone
      // without DST (e.g. UTC) this is a contract test: both
      // days must still render.
      final mar8 = DateTime(2026, 3, 8);
      final mar9 = DateTime(2026, 3, 9);
      final trend = [
        DailyTrendEntry(
          date: mar8,
          attempts: 4,
          accuracy: 75,
          focusSeconds: 240,
          sessions: 1,
          compositeScore: 0.4,
        ),
        DailyTrendEntry(
          date: mar9,
          attempts: 9,
          accuracy: 88,
          focusSeconds: 540,
          sessions: 2,
          compositeScore: 0.8,
        ),
      ];

      await tester.pumpWidget(
        _buildTestApp(DailyActivityHeatmap(dailyTrend: trend, now: mar9)),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(ValueKey(mar8)),
        findsOneWidget,
        reason: 'transition-day activity (Mar 8) must render',
      );
      expect(
        find.byKey(ValueKey(mar9)),
        findsOneWidget,
        reason: 'the day after the transition (Mar 9) must render',
      );
    });
  });
}
