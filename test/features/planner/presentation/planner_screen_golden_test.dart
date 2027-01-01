// Golden (visual) tests for `PlannerScreen` using the `flutter_to_image`
// package — the third top-level screen with golden coverage
// (per `docs/vision_next_term.md` §1.1: at least one golden test per
// top-level screen: dashboard, planner, teaching, mentor, practice, lessons).
//
// These goldens catch pixel-level regressions (layout overflow in the
// roadmap/roadmap-labels section at narrow widths, contrast regressions in
// dark mode, stale-l10n strings after locale switch, desktop-width truncation)
// that the structural widget tests in `planner_screen_test.dart` cannot.
//
// See: docs/development/visual-testing.md

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/data/models/student_availability_model.dart';
import 'package:studyking/features/planner/data/repositories/student_availability_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/presentation/planner_screen.dart';
import 'package:studyking/features/planner/presentation/widgets/calendar_view_widget.dart';
import 'package:studyking/features/planner/presentation/widgets/roadmap_card.dart';
import 'package:studyking/features/planner/presentation/widgets/progress_overlay_widget.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

import 'planner_screen_test_helpers.dart';
import '../../../helpers/fakes.dart' show InMemoryMasteryGraphService;
import '../../../helpers/visual_goldens.dart';

/// Fixed clock so golden renders are deterministic (no DST-dependent dates).
class _FixedClock implements Clock {
  const _FixedClock();
  @override
  DateTime now() => DateTime(2026, 1, 15, 12, 0, 0);
}

(PersonalLearningPlan, RoadmapModel) _physicsPlan(
  Locale locale,
  String studentId,
) {
  final es = locale.languageCode == 'es';
  final subject = es ? 'Física' : 'Physics';
  final topics = es
      ? ['Velocidad', 'Aceleración', 'Fuerzas']
      : ['Velocity', 'Acceleration', 'Forces'];
  final goal = SyllabusGoal(
    subjectId: 'subj-1',
    subjectTitle: subject,
    targetDays: topics.length,
  );
  final days = [
    for (final (index, topic) in topics.indexed)
      DailyPlan(
        date: DateTime(2026, 1, 14 + index),
        dayNumber: index + 1,
        priorityTopics: [
          PlannedTopic(
            topicId: 'topic-$index',
            subjectId: goal.subjectId,
            topicTitle: topic,
            priority: .8,
            reason: es ? 'Repaso' : 'Review',
            readinessScore: .65,
            reviewUrgency: .5,
            estimatedQuestions: 15,
            estimatedMinutes: 60,
            reasons: const [],
          ),
        ],
        reviewQuestionIds: const [],
        stretchGoalQuestionIds: const [],
        targetQuestions: 15,
        targetMinutes: 60,
      ),
  ];
  final plan = PersonalLearningPlan(
    studentId: studentId,
    name: subject,
    generatedAt: days.first.date,
    dailyPlans: days,
    planDurationDays: days.length,
    targetMinutesPerDay: 60,
    summary: PlanSummary(
      totalQuestions: 45,
      totalMinutes: 180,
      newTopics: 2,
      reviewTopics: 1,
      estimatedCoverage: .75,
      focusAreas: topics,
    ),
    recommendations: const [],
    metadata: {
      'syllabus_goals': [goal.toJson()],
      'subject_plans': {
        goal.subjectId: [for (final day in days) day.toJson()],
      },
    },
  );
  final roadmap = RoadmapModel(
    id: 'motion',
    studentId: studentId,
    subjectId: goal.subjectId,
    goal: es ? 'Entender el movimiento' : 'Understand motion',
    createdAt: days.first.date,
    targetCompletionDate: days.last.date,
    milestones: [
      for (final (index, topic) in topics.indexed)
        MilestoneModel(
          id: 'step-$index',
          order: index + 1,
          title: topic,
          deadline: days[index].date,
          isCompleted: index == 0,
        ),
    ],
  );
  return (plan, roadmap);
}

/// Builds `PlannerScreen` wrapped in `MaterialApp` + `ProviderScope` with
/// hand-written fakes — no Hive I/O, deterministic via [_FixedClock] and
/// `fixedStudentId: 'test-student'` per `AGENTS.md`.
///
/// `MaterialApp` is required because `PlannerScreen`'s `AppBar` contains a
/// `PopupMenuButton` / `Tooltip` that need an `Overlay` ancestor.
///
/// Since `MaterialApp` creates its own Theme/MediaQuery/Locale, we loop
/// manually instead of using `renderGoldenMatrixFull` — each matrix cell
/// gets its own `MaterialApp` widget tree. `pushed: true` mirrors production,
/// where the planner is reached through the app router, so the AppBar back
/// affordance and pushed title gutter are captured.
Widget buildPlannerGolden(
  Locale locale,
  ThemeMode theme,
  double textScale,
  String studentId, {
  int tab = 0,
  bool populated = false,
  bool scheduled = false,
}) {
  // Build a PlannerService with hand-written fakes (no Hive I/O), mirroring
  // the approach in `planner_screen_test_helpers.dart` `buildPlannerTestApp`.
  final fixture = populated ? _physicsPlan(locale, studentId) : null;
  final subjectRepo = FakeSubjectRepository(
    name: fixture?.$1.name ?? 'Physics',
  );
  final plans = FakePlanRepository(plan: fixture?.$1);
  final adherence = FakeAdherenceRepo();
  if (fixture != null) {
    adherence.addRecord(
      PlanAdherenceModel(
        id: 'day-one',
        studentId: studentId,
        date: fixture.$1.dailyPlans.first.date,
        plannedQuestions: 15,
        actualQuestions: 15,
        plannedMinutes: 60,
        actualMinutes: 60,
        adherenceScore: 1,
      ),
    );
  }
  final svc = PlannerService(
    planRepo: plans,
    masteryService: InMemoryMasteryGraphService(),
    repository: FakeMasteryGraphRepository(),
    topicRepository: FakeTopicRepository(),
    roadmapRepo: FakeRoadmapRepository(roadmap: fixture?.$2),
    sessionRepo: scheduled ? _ScheduledLesson() : FakeSessionRepository(),
    clock: const _FixedClock(),
    pendingActionRepo: FakePendingActionRepository(),
    planOrchestrator: FakePlanAdherenceOrchestrator(),
    adherenceRepo: adherence,
    planContextRepo: FakePlanContextRepository(),
    planService: PersonalLearningPlanService(
      repository: FakeMasteryGraphRepository(),
      topicRepository: FakeTopicRepository(),
      planRepository: plans,
      // QuestionRepository defaults to an in-memory instance that won't
      // init Hive until a method is called (and plan generation isn't
      // triggered during a static golden render).
      l10n: AppLocalizationsEn(),
      clock: const _FixedClock(),
    ),
    fixedStudentId: studentId,
  );

  return screenGoldenApp(
    ProviderScope(
      overrides: [
        plannerServiceProvider.overrideWithValue(svc),
        studentAvailabilityRepositoryProvider.overrideWithValue(
          _WeeklySchedule(),
        ),
        if (populated)
          syllabusProgressForCardsProvider(studentId).overrideWith(
            (_) async => {
              'subj-1': SyllabusProgressScope(
                masteryStates: [
                  MasteryState(
                    studentId: studentId,
                    subjectId: 'subj-1',
                    topicId: 'topic-0',
                    masteryLevel: MasteryLevel.proficient,
                    totalAttempts: 15,
                    lastAttempt: DateTime(2026, 1, 14),
                    lastUpdated: DateTime(2026, 1, 14),
                  ),
                ],
                totalTopics: 3,
              ),
            },
          ),
        subjectRepositoryProvider.overrideWith((ref) => subjectRepo),
        subjectListProvider.overrideWith(
          (ref) async => (await subjectRepo.getAll()).data ?? const [],
        ),
        topicRepositoryProvider.overrideWith((ref) => FakeTopicRepository()),
        clockProvider.overrideWithValue(const _FixedClock()),
      ],
      child: PlannerScreen(fixedStudentId: studentId, initialTab: tab),
    ),
    locale: locale,
    theme: theme,
    textScale: textScale,
    pushed: true,
  );
}

void main() {
  setUpAll(loadScreenshotFonts);
  testWidgets('the hours range stays on one line at large text sizes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in visualLocales) {
      final helper = lookupAppLocalizations(locale).hoursHelper;
      for (final size in [phone, desktop]) {
        tester.view.physicalSize = size;
        for (final scale in [1.5, 2.0]) {
          await tester.pumpWidget(
            buildPlannerGolden(locale, ThemeMode.light, scale, 'test-student'),
          );
          await tester.pumpAndSettle();
          final paragraph = tester.renderObject<RenderParagraph>(
            find.text(helper),
          );
          final boxes = paragraph.getBoxesForSelection(
            TextSelection(
              baseOffset: helper.indexOf('('),
              extentOffset: helper.length,
            ),
          );
          expect(boxes, isNotEmpty);
          expect(boxes.map((box) => box.top).toSet(), hasLength(1));
          expect(paragraph.didExceedMaxLines, isFalse);
          await tester.pumpWidget(const SizedBox());
        }
      }
    }
  });

  // Regression: the tab row used to turn scrollable purely because of text
  // scale, so on a wide desktop column the three tabs packed left with more
  // than half the row empty at 1.5x/2.0x. The width now decides.
  testWidgets('desktop tab row stays evenly spread at every text scale', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.view.physicalSize = desktop;
    for (final locale in visualLocales) {
      final l10n = lookupAppLocalizations(locale);
      for (final scale in [1.0, 1.5, 2.0]) {
        await tester.pumpWidget(
          buildPlannerGolden(locale, ThemeMode.light, scale, 'test-student'),
        );
        await tester.pumpAndSettle();
        final tabBar = find.byType(TabBar);
        final barBox = tester.renderObject<RenderBox>(tabBar);
        final padding = tester
            .widget<TabBar>(tabBar)
            .padding!
            .resolve(TextDirection.ltr);
        final contentLeft = barBox.localToGlobal(Offset(padding.left, 0)).dx;
        final contentWidth = barBox.size.width - padding.horizontal;
        final labels = [l10n.planTab, l10n.calendar, l10n.roadmaps];
        for (var i = 0; i < labels.length; i++) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: tabBar, matching: find.text(labels[i])),
          );
          expect(
            paragraph.didExceedMaxLines,
            isFalse,
            reason: '$locale ${scale}x tab "${labels[i]}" is ellipsized',
          );
          final center = paragraph
              .localToGlobal(Offset(paragraph.size.width / 2, 0))
              .dx;
          final expectedCenter = contentLeft + contentWidth * (2 * i + 1) / 6;
          expect(
            (center - expectedCenter).abs(),
            lessThan(contentWidth / 3 * 0.1),
            reason:
                '$locale ${scale}x tab "${labels[i]}" center $center is not in '
                'its third around $expectedCenter',
          );
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  // Preserved phone behaviour: keep the screen gutter and never ellipsize.
  testWidgets('phone tab row keeps the gutter and never ellipsizes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.view.physicalSize = phone;
    for (final locale in visualLocales) {
      final l10n = lookupAppLocalizations(locale);
      for (final scale in [1.0, 1.5, 2.0]) {
        await tester.pumpWidget(
          buildPlannerGolden(locale, ThemeMode.light, scale, 'test-student'),
        );
        await tester.pumpAndSettle();
        final tabBar = find.byType(TabBar);
        final padding = tester
            .widget<TabBar>(tabBar)
            .padding!
            .resolve(TextDirection.ltr);
        final labels = [l10n.planTab, l10n.calendar, l10n.roadmapsTab];
        for (final label in labels) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: tabBar, matching: find.text(label)),
          );
          expect(
            paragraph.didExceedMaxLines,
            isFalse,
            reason: '$locale ${scale}x phone tab "$label" is ellipsized',
          );
          expect(
            paragraph.localToGlobal(Offset.zero).dx,
            greaterThanOrEqualTo(padding.left),
            reason:
                '$locale ${scale}x phone tab "$label" starts left of the gutter',
          );
        }
        if (scale == 2.0) {
          expect(
            tester.widget<TabBar>(tabBar).isScrollable,
            isTrue,
            reason: '$locale 2.0x phone row must scroll, not squeeze',
          );
        }
        if (scale == 1.0) {
          expect(
            tester.widget<TabBar>(tabBar).isScrollable,
            isFalse,
            reason: '$locale 1.0x phone row fits and must stay spread',
          );
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  for (final (tab, state) in [
    (0, 'progress'),
    (0, 'summary'),
    (0, 'schedule'),
    (1, 'calendar'),
    (2, 'roadmaps'),
  ]) {
    interactiveGoldens(
      'planner_populated_$state',
      (locale, mode, scale) => buildPlannerGolden(
        locale,
        mode,
        scale,
        'test-student',
        tab: tab,
        populated: true,
      ),
      (tester, locale) async {
        final l10n = lookupAppLocalizations(locale);
        final target = switch (state) {
          'progress' => find.byType(ProgressOverlayWidget),
          'summary' => find.text(l10n.subjectProgress),
          'schedule' => find.text(l10n.yourStudySchedule),
          'calendar' => find.byType(CalendarViewWidget),
          _ => find.byType(RoadmapCard),
        };
        if (state == 'summary' || state == 'schedule') {
          await tester.scrollUntilVisible(
            target,
            300,
            scrollable: find
                .descendant(
                  of: find.byType(CustomScrollView).first,
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
        }
        expect(target, findsOneWidget);
        if (state == 'summary') {
          expect(find.text(l10n.planSummary), findsOneWidget);
        }
        if (state == 'schedule') {
          expect(find.byKey(const ValueKey('daily_plan_1')), findsOneWidget);
        }
        if (state == 'roadmaps') {
          final goal = tester.widget<RoadmapCard>(target).roadmap.goal;
          final title = tester.renderObject<RenderParagraph>(find.text(goal));
          expect(title.didExceedMaxLines, isFalse);
        }
      },
      kind: GoldenKind.screen,
      modes: const [ThemeMode.light, ThemeMode.dark],
      scales: const [1, 2],
      desktopModes: const [ThemeMode.light, ThemeMode.dark],
    );
  }
  visualMatrix(
    'planner_screen',
    (locale, mode, scale) =>
        buildPlannerGolden(locale, mode, scale, 'test-student'),
    kind: GoldenKind.screen,
  );
  for (final (tab, name) in [(1, 'calendar'), (2, 'roadmaps')]) {
    visualMatrix(
      'planner_$name',
      (locale, mode, scale) =>
          buildPlannerGolden(locale, mode, scale, 'test-student', tab: tab),
      kind: GoldenKind.screen,
      sizes: const [phone, tablet, desktop],
      sweep: const [],
    );
  }
}

class _ScheduledLesson extends FakeSessionRepository {
  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async =>
      Result.success([
        for (final (index, topic) in const [
          'Forces and motion',
          'Momentum',
          'Elastic collisions',
          'Potential energy',
        ].indexed)
          Session(
            id: 'physics-lesson-$index',
            studentId: studentId,
            type: SessionType.tutoring,
            subjectId: 'subj-1',
            topicId: 'motion',
            tutorMetadata: TutorMetadata(topicTitle: topic),
            status: SessionStatus.planned,
            startTime: DateTime(2026, 1, 16 + index * 2, 14, 30),
            plannedDurationMinutes: 45,
          ),
      ]);
}

class _WeeklySchedule extends StudentAvailabilityRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<StudentAvailabilityModel?>> getByStudent(
    String studentId,
  ) async => Result.success(
    StudentAvailabilityModel(
      studentId: studentId,
      preferredStudyDays: const [1, 3, 5],
      preferredStartHour: 14,
      preferredEndHour: 19,
      blackoutDates: [DateTime(2026, 1, 19)],
    ),
  );
}
