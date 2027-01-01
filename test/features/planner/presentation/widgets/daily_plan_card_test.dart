import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/plan_text.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/presentation/widgets/daily_plan_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/text_dimming.dart';

void main() {
  Widget buildApp(Widget widget) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: widget),
    );
  }

  DailyPlan plan({
    int dayNumber = 1,
    String? focus,
    bool isRestDay = false,
    DateTime? date,
    List<PlannedTopic> topics = const [],
    int targetQuestions = 10,
    int targetMinutes = 30,
  }) {
    return DailyPlan(
      date: date ?? DateTime.now(),
      dayNumber: dayNumber,
      priorityTopics: topics,
      reviewQuestionIds: const [],
      stretchGoalQuestionIds: const [],
      targetQuestions: targetQuestions,
      targetMinutes: targetMinutes,
      focus: focus,
      isRestDay: isRestDay,
    );
  }

  PlannedTopic topic({
    String id = 'topic-1',
    String title = 'Algebra',
    String subjectId = 'subj-1',
  }) {
    return PlannedTopic(
      topicId: id,
      topicTitle: title,
      priority: 1.0,
      reason: 'Needs practice',
      readinessScore: 0.5,
      reviewUrgency: 0.8,
      estimatedQuestions: 5,
      estimatedMinutes: 15,
      reasons: ['Needs practice'],
      subjectId: subjectId,
    );
  }

  group('DailyPlanCard', () {
    testWidgets('a single topic with the day totals shows them once', (
      tester,
    ) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(topics: [topic()], targetQuestions: 5, targetMinutes: 15),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(find.textContaining('15'), findsOneWidget);
    });

    testWidgets('topic numbers stay when they differ from the day', (
      tester,
    ) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(topics: [topic()]),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(find.textContaining('15'), findsOneWidget);
      expect(find.textContaining('30'), findsOneWidget);
    });

    testWidgets('at large text the title keeps a line of its own', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 800);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.textContaining('30')).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('Study Day')).dy),
      );
    });

    testWidgets('renders day number', (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(dayNumber: 3),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('renders completed state passed by the caller', (tester) async {
      // Completion comes from the planner's derived day lookup, not from the
      // day model (#566): the card only renders what it is given.
      await tester.pumpWidget(
        buildApp(
          DailyPlanCard(
            day: plan(dayNumber: 3),
            isCompleted: true,
            onStartTutoring: (_, __, ___) {},
          ),
        ),
      );

      expect(find.byIcon(Icons.check), findsOneWidget);
      // A completed day is no longer advertised as pending today work.
      expect(find.text('Today'), findsNothing);
    });


    testWidgets('shows rest day chip when isRestDay', (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(isRestDay: true),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(find.text('Rest'), findsOneWidget);
    });

    testWidgets('shows focus label when provided', (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(focus: 'Review key concepts'),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(find.text('Review key concepts'), findsOneWidget);
    });

    testWidgets('shows default study day when no focus', (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(find.text('Study Day'), findsOneWidget);
    });

    testWidgets('shows target questions and minutes', (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(targetQuestions: 15, targetMinutes: 45),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(find.textContaining('15'), findsOneWidget);
      expect(find.textContaining('45'), findsOneWidget);
    });

    testWidgets('renders priority topics with action buttons', (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(topics: [topic()]),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(find.text('Algebra'), findsOneWidget);
      expect(find.byIcon(Icons.smart_toy_outlined), findsOneWidget);
    });

    testWidgets('schedule lesson button shown when onScheduleLesson provided', (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(topics: [topic()]),
          onStartTutoring: (_, __, ___) {},
          onScheduleLesson: (_, __, ___) {},
        ),
      ));

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.event), findsOneWidget);
    });

    testWidgets('start tutoring button calls callback', (tester) async {
      String? capturedTopicId;
      String? capturedTopicTitle;
      String? capturedSubjectId;

      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(topics: [topic()]),
          onStartTutoring: (topicId, topicTitle, subjectId) {
            capturedTopicId = topicId;
            capturedTopicTitle = topicTitle;
            capturedSubjectId = subjectId;
          },
        ),
      ));

      await tester.tap(find.byIcon(Icons.smart_toy_outlined));
      expect(capturedTopicId, 'topic-1');
      expect(capturedTopicTitle, 'Algebra');
      expect(capturedSubjectId, 'subj-1');
    });

    testWidgets('no priority topics section for rest days', (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(isRestDay: true, topics: [topic()]),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(find.byIcon(Icons.smart_toy_outlined), findsNothing);
    });

    testWidgets('empty topicId hides trailing widget', (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(topics: [topic(id: '')]),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(find.byIcon(Icons.smart_toy_outlined), findsNothing);
      expect(find.byIcon(Icons.event), findsNothing);
    });

    testWidgets('shows topic subtitle with estimated questions and minutes', (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(topics: [topic()]),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(find.textContaining('5'), findsOneWidget);
      expect(find.textContaining('15'), findsOneWidget);
    });

    testWidgets('renders multiple topics', (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(topics: [
            topic(id: 't1', title: 'Algebra'),
            topic(id: 't2', title: 'Geometry'),
          ]),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Geometry'), findsOneWidget);
    });

    testWidgets('shows both schedule and tutoring buttons with onScheduleLesson', (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(topics: [topic()]),
          onStartTutoring: (_, __, ___) {},
          onScheduleLesson: (_, __, ___) {},
        ),
      ));

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.event), findsOneWidget);
      expect(find.byIcon(Icons.smart_toy_outlined), findsOneWidget);
    });

    testWidgets('schedule lesson button calls callback', (tester) async {
      String? capturedTopicId;
      String? capturedTopicTitle;
      String? capturedSubjectId;

      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(topics: [topic()]),
          onStartTutoring: (_, __, ___) {},
          onScheduleLesson: (topicId, topicTitle, subjectId) {
            capturedTopicId = topicId;
            capturedTopicTitle = topicTitle;
            capturedSubjectId = subjectId;
          },
        ),
      ));

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.event));
      expect(capturedTopicId, 'topic-1');
      expect(capturedTopicTitle, 'Algebra');
      expect(capturedSubjectId, 'subj-1');
    });

    testWidgets('no topics section when priorityTopics is empty', (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(topics: []),
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expect(find.byIcon(Icons.smart_toy_outlined), findsNothing);
      expect(find.byIcon(Icons.school), findsNothing);
    });

    testWidgets(
        'completed past day keeps its text at AA contrast instead of dimming it',
        (tester) async {
      await tester.pumpWidget(buildApp(
        DailyPlanCard(
          day: plan(
            date: DateTime.now().subtract(const Duration(days: 1)),
            topics: [topic()],
          ),
          isCompleted: true,
          onStartTutoring: (_, __, ___) {},
        ),
      ));

      expectNoDimmedText(tester);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  });

  group('DailyPlanCard topic row layout', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      required double textScale,
      double width = 375,
    }) async {
      tester.view.physicalSize = Size(width, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildApp(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: DailyPlanCard(
            day: plan(topics: [topic()]),
            onStartTutoring: (_, __, ___) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('topic row reserves the two-line tile height at 1x', (tester) async {
      await pumpCard(tester, textScale: 1.0);

      final tileFinder = find.byType(ListTile).first;
      expect(tester.getSize(tileFinder).height, greaterThanOrEqualTo(72));
    });

    testWidgets('topic row grows at 2x text instead of clamping to 48dp',
        (tester) async {
      await pumpCard(tester, textScale: 2.0, width: 800);

      final tileFinder = find.byType(ListTile).first;
      final tileRect = tester.getRect(tileFinder);
      final tile = tester.widget<ListTile>(tileFinder);
      final subtitleRect = tester.getRect(find.byWidget(tile.subtitle!));
      final trailingRect = tester.getRect(find.byWidget(tile.trailing!));

      expect(tileRect.height, greaterThan(48),
          reason: 'the row must grow with its content, not clamp to 48dp');
      expect(subtitleRect.bottom, lessThanOrEqualTo(tileRect.bottom + 0.5),
          reason: 'subtitle must paint inside the row bounds');
      expect(trailingRect.bottom, lessThanOrEqualTo(tileRect.bottom + 0.5),
          reason: 'trailing action must paint inside the row bounds');
      expect(trailingRect.top, greaterThanOrEqualTo(tileRect.top - 0.5),
          reason: 'trailing action must paint inside the row bounds');
    });
  });

  group('DailyPlanCard focus locale (#3930)', () {
    Widget buildWithLocale(Widget widget, Locale locale) {
      return MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: Scaffold(body: widget),
      );
    }

    testWidgets('a persisted focus descriptor renders in the active locale',
        (tester) async {
      await tester.pumpWidget(buildWithLocale(
        DailyPlanCard(
          day: plan(focus: PlanText.planRestAndReview(), isRestDay: true),
          onStartTutoring: (_, __, ___) {},
        ),
        const Locale('es'),
      ));

      expect(find.text('Descanso y repaso'), findsOneWidget);
    });

    testWidgets('a legacy stored focus string still renders as stored',
        (tester) async {
      await tester.pumpWidget(buildWithLocale(
        DailyPlanCard(
          day: plan(focus: 'Rest and review', isRestDay: true),
          onStartTutoring: (_, __, ___) {},
        ),
        const Locale('es'),
      ));

      expect(find.text('Rest and review'), findsOneWidget);
    });
  });
}
