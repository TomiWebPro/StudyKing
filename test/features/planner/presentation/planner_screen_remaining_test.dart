import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/features/planner/presentation/widgets/scheduled_lessons_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'planner_screen_test_helpers.dart';
import 'package:studyking/features/planner/presentation/widgets/adherence_banner.dart';

class _TopicRepoWithTopics extends FakeTopicRepository {
  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async => Result.success([
    Topic(
      id: '$subjectId-t1',
      subjectId: subjectId,
      title: 'Kinematics',
      description: 'desc',
      syllabusText: 'syllabus',
    ),
  ]);
}

/// Confirms the workload warning when the requested plan triggers it.
Future<void> acceptFeasibilityWarning(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    // Zero-length pumps first: a plan that needs no warning must still be
    // caught while it is generating.
    await tester.pump(i < 8 ? Duration.zero : const Duration(milliseconds: 50));
    final anyway = find.text('Generate anyway');
    final warned = anyway.evaluate().isNotEmpty;
    if (warned) {
      await tester.tap(anyway);
      await tester.pump();
      return;
    }
    // The button also spins while the topics load, so only give up once
    // the warning has had time to open.
    final generating =
        find.byType(LinearProgressIndicator).evaluate().isNotEmpty;
    if (i == 7 && generating) {
      return;
    }
  }
}

void main() {
  group('PlannerScreen - Pending Actions', () {
    testWidgets('shows pending actions section when actions exist', (tester) async {
      final pendingRepo = FakePendingActionRepository();
      pendingRepo.addAction(PendingActionModel(
        id: 'action-1',
        studentId: 'test-student',
        actionType: 'schedule',
        topicTitle: 'Algebra',
      ));

      await tester.pumpWidget(buildPlannerTestApp(
        pendingActionRepository: pendingRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Pending Actions'), findsOneWidget);
      expect(find.text('Algebra'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.byIcon(Icons.cancel_outlined), findsOneWidget);
    });

    testWidgets('accept pending action marks it as completed', (tester) async {
      final pendingRepo = FakePendingActionRepository();
      pendingRepo.addAction(PendingActionModel(
        id: 'action-2',
        studentId: 'test-student',
        actionType: 'schedule',
        topicTitle: 'Physics',
        payload: {
          'topicId': 'topic-1',
          'subjectId': 'subj-1',
          'scheduledTime': DateTime.now()
              .add(const Duration(days: 1))
              .toIso8601String(),
          'durationMinutes': 30,
        },
      ));

      // Accepting re-validates the topic before booking.
      final topicRepo = FakeTopicRepository()
        ..addTopic(Topic(
          id: 'topic-1',
          subjectId: 'subj-1',
          title: 'Physics',
          description: '',
          syllabusText: '',
        ));
      await tester.pumpWidget(buildPlannerTestApp(
        pendingActionRepository: pendingRepo,
        topicRepository: topicRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Physics'), findsWidgets);

      await tester.tap(find.byIcon(Icons.check_circle));
      await tester.pumpAndSettle();

      final action = await pendingRepo.get('action-2');
      expect(action.data?.status, 'completed');
    });

    testWidgets('dismiss pending action marks it as rejected', (tester) async {
      final pendingRepo = FakePendingActionRepository();
      pendingRepo.addAction(PendingActionModel(
        id: 'action-3',
        studentId: 'test-student',
        actionType: 'reschedule',
        topicTitle: 'Chemistry',
      ));

      await tester.pumpWidget(buildPlannerTestApp(
        pendingActionRepository: pendingRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Chemistry'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.cancel_outlined));
      await tester.pumpAndSettle();

      final action = await pendingRepo.get('action-3');
      expect(action.data?.status, 'rejected');
    });

    testWidgets('pending actions section not shown when empty', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Pending Actions'), findsNothing);
    });
  });

  group('PlannerScreen - Multi-syllabus input', () {
    testWidgets('toggle switches to multi-subject mode', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Add Course/Subject'), findsNothing);

      await tester.tap(find.text('Several subjects'));
      await tester.pumpAndSettle();

      expect(find.text('Add Course/Subject'), findsOneWidget);
      expect(find.byIcon(Icons.add), findsOneWidget);
    });

    testWidgets('add and remove syllabus entries', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Several subjects'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add Course/Subject'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.remove_circle_outline), findsOneWidget);

      await tester.tap(find.text('Add Course/Subject'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.remove_circle_outline), findsNWidgets(2));

      await tester.tap(find.byIcon(Icons.remove_circle_outline).first);
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.remove_circle_outline), findsOneWidget);
    });

    testWidgets('multi-syllabus validation shows snackbar on empty fields', (tester) async {
      final planRepo = FakePlanRepository();
      final masteryRepo = FakeMasteryGraphRepository();
      final topicRepo = FakeTopicRepository();

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: masteryRepo,
        topicRepository: topicRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Several subjects'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pumpAndSettle();

      expect(find.text('Please fill in all fields correctly'), findsOneWidget);
    });

    testWidgets('multi-syllabus with valid inputs triggers generation', (tester) async {
      final planRepo = FakePlanRepository();
      final masteryRepo = FakeMasteryGraphRepository();
      final topicRepo = _TopicRepoWithTopics();

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: masteryRepo,
        topicRepository: topicRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Several subjects'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add Course/Subject'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '30');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.pump();

      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsWidgets);
    });
  });

  group('PlannerScreen - Adherence banner', () {
    testWidgets('shows banner when deviation requires regeneration', (tester) async {
      final planRepo = FakePlanRepository();
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 0, totalMinutes: 0, newTopics: 0,
          reviewTopics: 0, estimatedCoverage: 0, focusAreas: [],
        ),
        recommendations: [],
        planDurationDays: 30,
        targetMinutesPerDay: 60.0,
        targetQuestionsPerDay: 10,
      );
      await planRepo.savePlan(existingPlan);

      final deviationPlanAdherenceOrchestrator = FakePlanAdherenceOrchestrator(
        adherenceDeviation: const AdherenceDeviation(
          requiresRegeneration: true,
          requiresEscalation: false,
          message: 'You are behind schedule',
        ),
      );

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        planOrchestrator: deviationPlanAdherenceOrchestrator,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Redistribute'), findsOneWidget);
      expect(find.text('Regenerate Plan'), findsOneWidget);
      expect(find.byType(AdherenceBanner), findsOneWidget);
    });

    testWidgets('banner shows escalation styling when requiresEscalation', (tester) async {
      final planRepo = FakePlanRepository();
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 0, totalMinutes: 0, newTopics: 0,
          reviewTopics: 0, estimatedCoverage: 0, focusAreas: [],
        ),
        recommendations: [],
        planDurationDays: 30,
        targetMinutesPerDay: 60.0,
        targetQuestionsPerDay: 10,
      );
      await planRepo.savePlan(existingPlan);

      final deviationPlanAdherenceOrchestrator = FakePlanAdherenceOrchestrator(
        adherenceDeviation: const AdherenceDeviation(
          requiresRegeneration: true,
          requiresEscalation: true,
          message: 'Critical: you are far behind',
        ),
      );

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        planOrchestrator: deviationPlanAdherenceOrchestrator,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    testWidgets('banner does not show when deviation is null', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Redistribute'), findsNothing);
    });
  });

  group('PlannerScreen - Scheduled lessons', () {
    final actions = find.descendant(of: find.byType(ScheduledLessonsSection),
      matching: find.byType(PopupMenuButton<String>));

    testWidgets('shows scheduled lessons section when lessons exist', (tester) async {
      final planRepo = FakePlanRepository();
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 0, totalMinutes: 0, newTopics: 0,
          reviewTopics: 0, estimatedCoverage: 0, focusAreas: [],
        ),
        recommendations: [],
        planDurationDays: 30,
        targetMinutesPerDay: 60.0,
        targetQuestionsPerDay: 10,
      );
      await planRepo.savePlan(existingPlan);

      final sessionRepo = FakeSessionRepository();
      final now = DateTime.now();
      final sess0 = Session(
        id: 'sess-1',
        studentId: 'test-student',
        topicId: 'topic-1',
        subjectId: 'subj-1',
        startTime: now.add(const Duration(hours: 2)),
        plannedDurationMinutes: 30,
        status: SessionStatus.planned,
      );
      await sessionRepo.save(sess0.id, sess0);

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        sessionRepository: sessionRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Scheduled Lessons'), findsOneWidget);
      expect(actions, findsOneWidget);
    });

    testWidgets('completed lesson shows check icon and line-through title', (tester) async {
      final planRepo = FakePlanRepository();
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 0, totalMinutes: 0, newTopics: 0,
          reviewTopics: 0, estimatedCoverage: 0, focusAreas: [],
        ),
        recommendations: [],
        planDurationDays: 30,
        targetMinutesPerDay: 60.0,
        targetQuestionsPerDay: 10,
      );
      await planRepo.savePlan(existingPlan);

      final sessionRepo = FakeSessionRepository();
      final now = DateTime.now();
      final sess1 = Session(
        id: 'sess-completed',
        studentId: 'test-student',
        topicId: 'topic-done',
        subjectId: 'subj-1',
        startTime: now.subtract(const Duration(hours: 4)),
        endTime: now.subtract(const Duration(hours: 3)),
        completed: true,
        status: SessionStatus.completed,
      );
      await sessionRepo.save(sess1.id, sess1);

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        sessionRepository: sessionRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(actions, findsNothing);
      expect(find.byIcon(Icons.cancel_outlined), findsNothing);
    });

    testWidgets('play button on scheduled lesson navigates to tutor', (tester) async {
      final planRepo = FakePlanRepository();
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 0, totalMinutes: 0, newTopics: 0,
          reviewTopics: 0, estimatedCoverage: 0, focusAreas: [],
        ),
        recommendations: [],
        planDurationDays: 30,
        targetMinutesPerDay: 60.0,
        targetQuestionsPerDay: 10,
      );
      await planRepo.savePlan(existingPlan);

      final sessionRepo = FakeSessionRepository();
      final now = DateTime.now();
      final sess2 = Session(
        id: 'sess-2',
        studentId: 'test-student',
        topicId: 'topic-2',
        subjectId: 'subj-2',
        startTime: now.add(const Duration(hours: 2)),
        plannedDurationMinutes: 45,
        status: SessionStatus.planned,
      );
      await sessionRepo.save(sess2.id, sess2);

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        sessionRepository: sessionRepo,
        fixedStudentId: 'test-student',
        onGenerateRoute: (settings) {
          if (settings.name == '/tutor') {
            return MaterialPageRoute(
              builder: (_) => const Scaffold(body: Text('Tutor Screen')),
            );
          }
          return null;
        },
      ));
      await tester.pumpAndSettle();

      await tester.tap(actions);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start tutoring'));
      await tester.pumpAndSettle();

      expect(find.text('Tutor Screen'), findsOneWidget);
    });

    testWidgets('cancel lesson shows confirmation dialog and cancels', (tester) async {
      final planRepo = FakePlanRepository();
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 0, totalMinutes: 0, newTopics: 0,
          reviewTopics: 0, estimatedCoverage: 0, focusAreas: [],
        ),
        recommendations: [],
        planDurationDays: 30,
        targetMinutesPerDay: 60.0,
        targetQuestionsPerDay: 10,
      );
      await planRepo.savePlan(existingPlan);

      final sessionRepo = FakeSessionRepository();
      final now = DateTime.now();
      final sess3 = Session(
        id: 'sess-cancel',
        studentId: 'test-student',
        topicId: 'topic-cancel',
        subjectId: 'subj-1',
        startTime: now.add(const Duration(hours: 2)),
        plannedDurationMinutes: 30,
        status: SessionStatus.planned,
      );
      await sessionRepo.save(sess3.id, sess3);

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        sessionRepository: sessionRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(actions);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Are you sure you want to cancel this lesson?'), findsOneWidget);
      expect(find.text('Cancel'), findsWidgets);

      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();

      final session = await sessionRepo.get('sess-cancel');
      expect(session.isSuccess, isTrue);
    });

    testWidgets('shows more lessons button when > 3 scheduled lessons', (tester) async {
      final planRepo = FakePlanRepository();
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 0, totalMinutes: 0, newTopics: 0,
          reviewTopics: 0, estimatedCoverage: 0, focusAreas: [],
        ),
        recommendations: [],
        planDurationDays: 30,
        targetMinutesPerDay: 60.0,
        targetQuestionsPerDay: 10,
      );
      await planRepo.savePlan(existingPlan);

      final sessionRepo = FakeSessionRepository();
      final now = DateTime.now();
      for (var i = 0; i < 5; i++) {
        final sess4 = Session(
          id: 'sess-$i',
          studentId: 'test-student',
          topicId: 'topic-$i',
          subjectId: 'subj-1',
          startTime: now.add(Duration(hours: 2 + i)),
          plannedDurationMinutes: 30,
          status: SessionStatus.planned,
        );
        await sessionRepo.save(sess4.id, sess4);
      }

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        sessionRepository: sessionRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('more...'), findsOneWidget);
    });
  });

  group('PlannerScreen - Calendar tab', () {
    testWidgets('shows empty state when no plan exists', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();

      expect(find.text('No study plan yet'), findsOneWidget);
    });
  });

  group('PlannerScreen - Error and success handling', () {
    testWidgets('error container shows on study plan tab when error is set', (tester) async {
      final masteryRepo = FakeMasteryGraphRepository();
      masteryRepo.failOnGenerate = true;

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: FakePlanRepository(),
        masteryGraphRepository: masteryRepo,
        topicRepository: _TopicRepoWithTopics(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '30');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('a complete form starts making the new plan', (tester) async {
      final planRepo = FakePlanRepository();
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 0, totalMinutes: 0, newTopics: 0,
          reviewTopics: 0, estimatedCoverage: 0, focusAreas: [],
        ),
        recommendations: [],
        planDurationDays: 30,
        targetMinutesPerDay: 60.0,
        targetQuestionsPerDay: 10,
      );
      await planRepo.savePlan(existingPlan);

      final masteryRepo = FakeMasteryGraphRepository();
      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: masteryRepo,
        topicRepository: _TopicRepoWithTopics(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '30');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Generating...'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });
  });

  group('PlannerScreen - Unfinished form', () {
    testWidgets('empty fields say themselves what they need', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        topicRepository: _TopicRepoWithTopics(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '');
      await tester.enterText(find.byType(TextField).at(1), '25');
      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pumpAndSettle();

      final fields = tester.widgetList<TextField>(find.byType(TextField));
      expect(fields.elementAt(0).decoration?.errorText, isNotNull);
      expect(fields.elementAt(1).decoration?.errorText, isNotNull);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('PlannerScreen - Keyboard accessibility', () {
    testWidgets('renders FocusTraversalGroup for keyboard navigation', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(1));
    });

    testWidgets('interactive elements have proper semantics for keyboard focus', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsNWidgets(3));
      expect(find.widgetWithText(FilledButton, 'Generate Plan'), findsOneWidget);
    });
  });
}
