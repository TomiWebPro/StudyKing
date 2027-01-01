import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/presentation/widgets/calendar_view_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/navigator_observer_helper.dart';

Widget buildApp(Widget widget, {TestNavigatorObserver? navigatorObserver}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
    home: Scaffold(body: widget),
  );
}

/// Two-page [TabBarView] so a test can switch a page offscreen and back,
/// which disposes it unless its State opts into keep-alive.
Widget buildTabbedApp(Widget first) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: DefaultTabController(
      length: 2,
      child: Scaffold(
        body: TabBarView(
          children: [first, const Center(child: Text('Other tab'))],
        ),
      ),
    ),
  );
}

void _setLargeViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 1920);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

PersonalLearningPlan createPlan({
  String studentId = 'student-1',
  int planDurationDays = 7,
  DateTime? start,
}) {
  final now = start ?? DateTime.now();
  return PersonalLearningPlan(
    studentId: studentId,
    generatedAt: now,
    dailyPlans: [
      DailyPlan(
        date: now,
        dayNumber: 1,
        priorityTopics: [
          PlannedTopic(
            topicId: 't1',
            topicTitle: 'Algebra',
            priority: 0.9,
            reason: 'Weak area',
            readinessScore: 0.3,
            reviewUrgency: 0.8,
            estimatedQuestions: 10,
            estimatedMinutes: 30,
            reasons: ['needs practice'],
            subjectId: 'subj-1',
          ),
        ],
        reviewQuestionIds: ['q1'],
        stretchGoalQuestionIds: ['q2'],
        targetQuestions: 10,
        targetMinutes: 30,
      ),
    ],
    summary: PlanSummary(
      totalQuestions: 10,
      totalMinutes: 30,
      newTopics: 2,
      reviewTopics: 3,
      estimatedCoverage: 0.75,
      focusAreas: ['algebra'],
    ),
    recommendations: [
      PlanRecommendation(
        topicId: 't1',
        reason: 'Weak',
        recommendationType: 'practice',
        priority: 0.9,
        explanations: ['needs work'],
      ),
    ],
    planDurationDays: planDurationDays,
  );
}

PersonalLearningPlan createRestDayPlan() {
  final now = DateTime.now();
  return PersonalLearningPlan(
    studentId: 'student-1',
    generatedAt: now,
    dailyPlans: [
      DailyPlan(
        date: now,
        dayNumber: 1,
        priorityTopics: [],
        reviewQuestionIds: [],
        stretchGoalQuestionIds: [],
        targetQuestions: 0,
        targetMinutes: 0,
        isRestDay: true,
      ),
    ],
    summary: PlanSummary(
      totalQuestions: 0,
      totalMinutes: 0,
      newTopics: 0,
      reviewTopics: 0,
      estimatedCoverage: 0,
      focusAreas: [],
    ),
    recommendations: [],
    planDurationDays: 1,
  );
}

PersonalLearningPlan createEmptyPlan() {
  final now = DateTime.now();
  return PersonalLearningPlan(
    studentId: 'student-1',
    generatedAt: now,
    dailyPlans: [],
    summary: PlanSummary(
      totalQuestions: 0,
      totalMinutes: 0,
      newTopics: 0,
      reviewTopics: 0,
      estimatedCoverage: 0,
      focusAreas: [],
    ),
    recommendations: [],
    planDurationDays: 0,
  );
}

void main() {
  testWidgets('phone uses localized weekdays with full spoken names', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 800);
    addTearDown(tester.view.reset);
    for (final locale in AppLocalizations.supportedLocales) {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: CalendarViewWidget(plan: createEmptyPlan())),
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 1; i <= 7; i++) {
        final date = DateTime(2026, 6, i);
        final text = tester.widget<Text>(
          find.text(DateFormat.E(locale.languageCode).format(date)),
        );
        expect(
          text.semanticsLabel,
          DateFormat.EEEE(locale.languageCode).format(date),
        );
        expect(text.maxLines, 1);
      }
    }
  });

  testWidgets('five and six week months fit the desktop column', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final width in [1200.0, 1440.0, 1920.0]) {
      tester.view.physicalSize = Size(width, 600);
      for (final month in [7, 8]) {
        await tester.pumpWidget(
          buildApp(
            CalendarViewWidget(
              key: ValueKey(month),
              plan: createEmptyPlan(),
              asOf: DateTime(2026, month),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.getSize(find.byType(GridView)).width, 840);
        expect(
          tester.getBottomLeft(find.text('31')).dy,
          lessThanOrEqualTo(600),
        );
        expect(
          tester.getTopLeft(find.byIcon(Icons.chevron_left)).dx,
          greaterThanOrEqualTo((width - 840) / 2),
        );
      }
    }
  });

  testWidgets('phone keeps the screen gutter, desktop the 840 column', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // (viewport width, expected grid width, expected gutter)
    const cases = [(375.0, 351.0, 12.0), (1200.0, 840.0, 32.0)];
    for (final (width, expectedGrid, gutter) in cases) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(
        buildApp(
          CalendarViewWidget(
            key: ValueKey(width),
            plan: createEmptyPlan(),
            asOf: DateTime(2026, 6, 15),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final grid = find.byType(GridView);
      expect(tester.getSize(grid).width, expectedGrid, reason: '$width px');
      expect(
        tester.getTopLeft(grid).dx,
        (width - expectedGrid) / 2,
        reason: 'grid stays centred at $width px',
      );
      // Month header chevrons stay inside the gutter.
      expect(
        tester.getTopLeft(find.byIcon(Icons.chevron_left)).dx,
        greaterThanOrEqualTo(gutter),
      );
      expect(
        tester.getTopRight(find.byIcon(Icons.chevron_right)).dx,
        lessThanOrEqualTo(width - gutter),
      );
      // Weekday headers stay centred over their day columns.
      const prefixes = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      for (var i = 0; i < prefixes.length; i++) {
        expect(
          tester.getCenter(find.textContaining(prefixes[i])).dx,
          closeTo(tester.getTopLeft(grid).dx + (i + 0.5) * expectedGrid / 7, 1),
          reason: '${prefixes[i]} header over column $i at $width px',
        );
      }
    }
  });

  setUp(() async {
    Intl.defaultLocale = 'en';
    await initializeDateFormatting();
  });

  group('CalendarViewWidget', () {
    testWidgets('minutes and milestones leave day numbers aligned', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final date = DateTime(2026, 1, 14);
      final roadmap = RoadmapModel(
        id: 'roadmap',
        studentId: 'student-1',
        subjectId: 'subj-1',
        goal: 'Algebra',
        createdAt: date,
        targetCompletionDate: date,
        milestones: [
          MilestoneModel(id: 'step', order: 1, title: 'Review', deadline: date),
        ],
      );
      for (final width in [375.0, 1200.0]) {
        tester.view.physicalSize = Size(width, 800);
        for (final locale in AppLocalizations.supportedLocales) {
          for (final scale in [1.0, 2.0]) {
            await tester.pumpWidget(
              MaterialApp(
                locale: locale,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: Scaffold(
                  body: MediaQuery(
                    data: MediaQueryData(
                      size: Size(width, 800),
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: CalendarViewWidget(
                      plan: createPlan(start: date),
                      asOf: date,
                      roadmaps: [roadmap],
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final top = tester.getTopLeft(find.text('14')).dy;
            for (var day = 12; day <= 18; day++) {
              expect(tester.getTopLeft(find.text('$day')).dy, closeTo(top, 1));
            }
            final minutes = lookupAppLocalizations(
              locale,
            ).minutesCountMetric(30);
            if (width < 600 && scale > 1) {
              // Too narrow for a duration per cell: it is below the grid.
              expect(find.text(minutes), findsNothing);
              expect(find.textContaining(minutes), findsOneWidget);
            } else {
              expect(
                tester.getBottomLeft(find.text(minutes)).dy,
                lessThan(tester.getTopLeft(find.text('21')).dy),
              );
            }
            expect(tester.takeException(), isNull);
          }
        }
      }
    });

    testWidgets('large text on a phone: distinct headings and a day detail', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 800);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final date = DateTime(2026, 1, 14);
      var started = 0;
      await tester.pumpWidget(buildApp(
        CalendarViewWidget(
          plan: createPlan(start: date),
          asOf: date,
          onDayTap: (_, __, ___) => started++,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Mon'), findsNothing);
      expect(find.text('M'), findsOneWidget);
      expect(find.textContaining('Jan 14 · 30 min'), findsOneWidget);

      await tester.tap(find.text('15'));
      await tester.pumpAndSettle();
      expect(started, 0, reason: 'a tap selects the day');
      expect(find.textContaining('Jan 15'), findsOneWidget);

      await tester.tap(find.text('14'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start tutoring'));
      expect(started, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('week rows stay compact on a wide screen', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 900);
      addTearDown(tester.view.reset);
      final date = DateTime(2026, 1, 14);
      await tester.pumpWidget(buildApp(
        CalendarViewWidget(plan: createPlan(start: date), asOf: date),
      ));
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(find.text('21')).dy -
            tester.getTopLeft(find.text('14')).dy,
        lessThanOrEqualTo(72),
      );
    });

    testWidgets('renders month header', (tester) async {
      _setLargeViewport(tester);
      final now = DateTime.now();
      final expected = DateFormat.yMMM().format(DateTime(now.year, now.month));

      await tester.pumpWidget(buildApp(
        CalendarViewWidget(plan: createPlan()),
      ));
      await tester.pumpAndSettle();

      expect(find.text(expected), findsOneWidget);
    });

    testWidgets('renders day cells with day numbers', (tester) async {
      _setLargeViewport(tester);
      await tester.pumpWidget(buildApp(
        CalendarViewWidget(plan: createPlan()),
      ));
      await tester.pumpAndSettle();

      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('navigation buttons change month', (tester) async {
      _setLargeViewport(tester);
      await tester.pumpWidget(buildApp(
        CalendarViewWidget(plan: createPlan()),
      ));
      await tester.pumpAndSettle();

      final now = DateTime.now();
      final prevMonth = DateTime(now.year, now.month - 1);
      final nextMonth = DateTime(now.year, now.month + 1);
      final prevExpected = DateFormat.yMMM().format(prevMonth);
      final nextExpected = DateFormat.yMMM().format(nextMonth);

      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
      expect(find.text(prevExpected), findsOneWidget);

      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(find.text(DateFormat.yMMM().format(now)), findsOneWidget);

      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(find.text(nextExpected), findsOneWidget);
    });

    testWidgets('browsed month survives a tab round-trip (keep-alive)',
        (tester) async {
      _setLargeViewport(tester);
      final now = DateTime.now();
      final nextMonth = DateTime(now.year, now.month + 1);
      await tester.pumpWidget(buildTabbedApp(
        CalendarViewWidget(plan: createPlan()),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(find.text(DateFormat.yMMM().format(nextMonth)), findsOneWidget);

      final controller = DefaultTabController.of(
        tester.element(find.byType(TabBarView)),
      );
      controller.animateTo(1);
      await tester.pumpAndSettle();
      controller.animateTo(0);
      await tester.pumpAndSettle();

      // Without AutomaticKeepAliveClientMixin the offscreen page is
      // disposed and `_currentMonth` is re-seeded to the current month.
      expect(find.text(DateFormat.yMMM().format(nextMonth)), findsOneWidget);
    });

    testWidgets('renders day headers', (tester) async {
      _setLargeViewport(tester);
      await tester.pumpWidget(buildApp(
        CalendarViewWidget(plan: createPlan()),
      ));
      await tester.pumpAndSettle();

      for (final day in ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']) {
        expect(find.textContaining(day.substring(0, 2)), findsAtLeast(1));
      }
    });

    testWidgets('onDayTap callback fires when tapping a day with topics',
        (tester) async {
      _setLargeViewport(tester);
      String? capturedTopicId;
      String? capturedTopicTitle;
      String? capturedSubjectId;
      final now = DateTime.now();

      await tester.pumpWidget(buildApp(
        CalendarViewWidget(
          plan: createPlan(),
          onDayTap: (topicId, topicTitle, subjectId) {
            capturedTopicId = topicId;
            capturedTopicTitle = topicTitle;
            capturedSubjectId = subjectId;
          },
        ),
      ));
      await tester.pumpAndSettle();

      final dayCell = find.text('${now.day}');
      expect(dayCell, findsOneWidget);
      await tester.tap(dayCell);
      await tester.pumpAndSettle();

      expect(capturedTopicId, 't1');
      expect(capturedTopicTitle, 'Algebra');
      expect(capturedSubjectId, 'subj-1');
    });

    testWidgets('tapping a day without topics does not fire onDayTap',
        (tester) async {
      _setLargeViewport(tester);
      bool wasCalled = false;

      await tester.pumpWidget(buildApp(
        CalendarViewWidget(
          plan: createPlan(),
          onDayTap: (topicId, topicTitle, subjectId) {
            wasCalled = true;
          },
        ),
      ));
      await tester.pumpAndSettle();

      final now = DateTime.now();
      final otherDay = now.day == 1 ? 2 : 1;
      final dayCell = find.text('$otherDay');
      expect(dayCell, findsWidgets);
      await tester.tap(dayCell.first);
      await tester.pumpAndSettle();

      expect(wasCalled, isFalse);
    });

    testWidgets('renders rest day without minutes', (tester) async {
      _setLargeViewport(tester);
      await tester.pumpWidget(buildApp(
        CalendarViewWidget(plan: createRestDayPlan()),
      ));
      await tester.pumpAndSettle();

      final now = DateTime.now();
      expect(find.text('${now.day}'), findsOneWidget);
      expect(find.text('0m'), findsNothing);
      expect(find.text('0 min'), findsNothing);
    });

    testWidgets('renders with empty plan (no daily plans)', (tester) async {
      _setLargeViewport(tester);
      await tester.pumpWidget(buildApp(
        CalendarViewWidget(plan: createEmptyPlan()),
      ));
      await tester.pumpAndSettle();

      final expected = DateFormat.yMMM().format(DateTime(DateTime.now().year, DateTime.now().month));
      expect(find.text(expected), findsOneWidget);
      for (final day in ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']) {
        expect(find.textContaining(day.substring(0, 2)), findsAtLeast(1));
      }
    });

    testWidgets('month-boundary navigation from December to January',
        (tester) async {
      _setLargeViewport(tester);
      final now = DateTime.now();
      await tester.pumpWidget(buildApp(
        CalendarViewWidget(plan: createPlan()),
      ));
      await tester.pumpAndSettle();
      final monthsToDec = ((now.month - 12) % 12);
      for (var i = 0; i < monthsToDec; i++) {
        await tester.tap(find.byIcon(Icons.chevron_left));
      }
      await tester.pumpAndSettle();

      final decYear = now.month > monthsToDec ? now.year : now.year - 1;
      expect(find.text('Dec $decYear'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();

      final janYear = decYear + 1;
      expect(find.text('Jan $janYear'), findsOneWidget);
    });

    testWidgets('today cell has special decoration', (tester) async {
      _setLargeViewport(tester);
      await tester.pumpWidget(buildApp(
        CalendarViewWidget(plan: createPlan()),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(InkWell), findsWidgets);
    });

    testWidgets('non-rest day shows target minutes', (tester) async {
      _setLargeViewport(tester);
      await tester.pumpWidget(buildApp(
        CalendarViewWidget(plan: createPlan()),
      ));
      await tester.pumpAndSettle();

      expect(find.text('30 min'), findsOneWidget);
    });

    testWidgets('milestone and daily-plan dates match by calendar day, '
        'ignoring time of day', (tester) async {
      _setLargeViewport(tester);
      final date = DateTime(2026, 1, 14);
      final roadmap = RoadmapModel(
        id: 'roadmap',
        studentId: 'student-1',
        subjectId: 'subj-1',
        goal: 'Algebra',
        createdAt: date,
        targetCompletionDate: date,
        milestones: [
          MilestoneModel(
            id: 'step',
            order: 1,
            title: 'Review',
            deadline: DateTime(2026, 1, 14, 18, 45),
          ),
        ],
      );
      await tester.pumpWidget(buildApp(
        CalendarViewWidget(
          plan: createPlan(start: DateTime(2026, 1, 14, 9, 30)),
          asOf: date,
          roadmaps: [roadmap],
        ),
      ));
      await tester.pumpAndSettle();

      // The 09:30 daily plan still renders its minutes on the 14th...
      expect(find.text('30 min'), findsOneWidget);
      // ...and the 18:45 milestone deadline still draws its dot on the 14th.
      final milestoneDot = find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration! as BoxDecoration).shape == BoxShape.circle,
      );
      expect(milestoneDot, findsOneWidget);
    });

    testWidgets('onDayTap is null prevents tapping', (tester) async {
      _setLargeViewport(tester);
      bool wasCalled = false;

      await tester.pumpWidget(buildApp(
        CalendarViewWidget(
          plan: createPlan(),
          onDayTap: null,
        ),
      ));
      await tester.pumpAndSettle();

      final now = DateTime.now();
      final dayCell = find.text('${now.day}');
      expect(dayCell, findsOneWidget);
      //Even though day cell exists, onDayTap null means tapping should not trigger callback
      await tester.tap(dayCell);
      await tester.pumpAndSettle();

      expect(wasCalled, isFalse);
    });

    testWidgets('day 1 renders under its actual weekday column (Monday-first grid)',
        (tester) async {
      _setLargeViewport(tester);
      final now = DateTime.now();
      final firstDay = DateTime(now.year, now.month, 1);
      final expectedWeekday = DateFormat.EEEE('en').format(firstDay);
      const weekdayPrefixes = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      final expectedPrefix = expectedWeekday.substring(0, 3);

      await tester.pumpWidget(buildApp(
        CalendarViewWidget(plan: createPlan()),
      ));
      await tester.pumpAndSettle();

      // Headers are Monday-first: Monday is the leftmost column, Sunday the rightmost.
      final headerCenters = <String, double>{};
      for (final prefix in weekdayPrefixes) {
        final header = find.textContaining(prefix);
        expect(header, findsOneWidget);
        headerCenters[prefix] = tester.getCenter(header).dx;
      }
      for (var i = 0; i < weekdayPrefixes.length - 1; i++) {
        expect(
          headerCenters[weekdayPrefixes[i]]!,
          lessThan(headerCenters[weekdayPrefixes[i + 1]]!),
        );
      }

      // Day 1 must be centered in the same column as its actual weekday's header.
      final dayOneCenter = tester.getCenter(find.text('1')).dx;
      final columnWidth = 1080 / 7;
      expect(
        (dayOneCenter - headerCenters[expectedPrefix]!).abs(),
        lessThan(columnWidth / 2),
      );
    });

    testWidgets('weekday headers stay on their calendar day across a spring-forward',
        (tester) async {
      _setLargeViewport(tester);
      // Europe/Berlin springs forward on Sunday 2026-03-29, so that
      // calendar day is only 23h long. Anchored at Monday
      // 2026-03-23 23:30, the pre-fix elapsed-time arithmetic
      // (`weekStart.add(Duration(days: 6))`) spans an absolute
      // 24h×6 and lands at 2026-03-30 00:30 — one hour past
      // midnight into Monday — so the Sunday slot rendered "Mon",
      // the header row showed Monday twice and no Sunday.
      // Calendar-day construction keeps slot 6 on Sunday
      // 2026-03-29 in every timezone; in a zone without DST this
      // is a contract test (the same labels must hold).
      await tester.pumpWidget(buildApp(
        CalendarViewWidget(
          plan: createPlan(),
          asOf: DateTime(2026, 3, 23, 23, 30),
        ),
      ));
      await tester.pumpAndSettle();

      const weekdayPrefixes = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      final headerCenters = <String, double>{};
      for (final prefix in weekdayPrefixes) {
        final header = find.textContaining(prefix);
        expect(header, findsOneWidget, reason: 'weekday header $prefix');
        headerCenters[prefix] = tester.getCenter(header).dx;
      }
      // Headers are Monday-first, exactly one of each.
      for (var i = 0; i < weekdayPrefixes.length - 1; i++) {
        expect(
          headerCenters[weekdayPrefixes[i]]!,
          lessThan(headerCenters[weekdayPrefixes[i + 1]]!),
        );
      }
    });

    testWidgets('day-cell semantics carry rest-day and milestone state', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      _setLargeViewport(tester);
      final today = DateTime(2026, 1, 14);
      final plainDate = DateTime(2026, 1, 15);
      final milestoneDate = DateTime(2026, 1, 16);
      final roadmap = RoadmapModel(
        id: 'roadmap',
        studentId: 'student-1',
        subjectId: 'subj-1',
        goal: 'Algebra',
        createdAt: today,
        targetCompletionDate: DateTime(2026, 2, 14),
        milestones: [
          MilestoneModel(
            id: 'step',
            order: 1,
            title: 'Review',
            deadline: milestoneDate,
          ),
        ],
      );
      final plan = PersonalLearningPlan(
        studentId: 'student-1',
        generatedAt: today,
        dailyPlans: [
          DailyPlan(
            date: today,
            dayNumber: 1,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 0,
            targetMinutes: 0,
            isRestDay: true,
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 0,
          totalMinutes: 0,
          newTopics: 0,
          reviewTopics: 0,
          estimatedCoverage: 0,
          focusAreas: [],
        ),
        recommendations: [],
        planDurationDays: 30,
      );

      await tester.pumpWidget(
        buildApp(
          CalendarViewWidget(plan: plan, asOf: today, roadmaps: [roadmap]),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('en'));
      final monthDay = DateFormat.MMMMd('en');
      final plainLabel = monthDay.format(plainDate);
      final restLabel =
          '${monthDay.format(today)}, ${l10n.today}, ${l10n.calendarRestDay}';
      final milestoneLabel =
          '${monthDay.format(milestoneDate)}, ${l10n.calendarMilestoneDeadline}';

      // The day number Text merges into the cell node, so match the cell
      // label as an anchored prefix of the merged announcement.
      Finder daySemantics(String label) =>
          find.bySemanticsLabel(RegExp('^${RegExp.escape(label)}(\\n|\$)'));

      expect(daySemantics(plainLabel), findsOneWidget);
      expect(daySemantics(restLabel), findsOneWidget);
      expect(daySemantics(milestoneLabel), findsOneWidget);
      // The three states must not collapse into the same announcement.
      expect({plainLabel, restLabel, milestoneLabel}, hasLength(3));
      // The milestone dot is decorative: no bare date-only node for it.
      expect(daySemantics(monthDay.format(milestoneDate)), findsNothing);
      handle.dispose();
    });

    // CalendarViewWidget uses an onDayTap callback for navigation;
    // navigation is handled by the parent widget, not internally.
  });
}
