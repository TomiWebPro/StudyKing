import 'dart:async';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'planner_screen_test_helpers.dart';
import '../../../helpers/navigator_observer_helper.dart';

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
  group('PlannerScreen - Study Plan tab', () {
    testWidgets('renders title and form fields', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Study Planner'), findsOneWidget);
      expect(find.text('Create Study Plan'), findsOneWidget);
      expect(find.text('Generate Plan'), findsOneWidget);
    });

    testWidgets('shows three input fields', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsNWidgets(3));
    });

    testWidgets('shows generate icon on generate button', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.auto_awesome), findsOneWidget);
    });

    testWidgets('generate button is enabled initially', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Generate Plan').first);
      expect(button.onPressed, isNotNull);
    });

    testWidgets('shows inline validation errors when fields are empty on generate', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pumpAndSettle();

      // Since the field-level validation rework, invalid inputs are marked
      // on the fields themselves instead of a blanket snackbar.
      expect(find.text('Enter at least one day'), findsOneWidget);
      expect(find.text('Enter 1 to 24 hours'), findsOneWidget);
    });

    testWidgets('days field uses number keyboard type', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      final textFields = tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(textFields.length, 3);

      final daysField = textFields[0];
      expect(daysField.keyboardType, TextInputType.number);

      final hoursField = textFields[1];
      expect(hoursField.keyboardType, TextInputType.number);
    });

    testWidgets('no schedule list shown initially', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Your Study Schedule'), findsNothing);
    });

    testWidgets('form fields accept user input', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: FakePlanRepository(),
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '30');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.enterText(find.byType(TextField).at(2), 'Test Plan');
      await tester.pump();

      final textFields = tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(textFields[0].controller?.text, '30');
      expect(textFields[1].controller?.text, '2');
      expect(textFields[2].controller?.text, 'Test Plan');
    });

    testWidgets('generate plan with valid data shows schedule and summary', (tester) async {
      final planRepo = FakePlanRepository();
      final masteryRepo = FakeMasteryGraphRepository();
      final topicRepo = FakeTopicRepository();

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: masteryRepo,
        topicRepository: topicRepo,
        questionRepository: _FakeQuestionRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Your Study Schedule'), findsNothing);
      expect(find.text('Plan Summary'), findsNothing);

      await tester.enterText(find.byType(TextField).at(0), '30');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.enterText(find.byType(TextField).at(2), 'Test Plan');
      await tester.pump();

      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.text('Plan Summary'), findsOneWidget);
      // The schedule section sits below the fold of the tall plan header.
      await tester.dragUntilVisible(
        find.text('Your Study Schedule'),
        find.byType(CustomScrollView),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      expect(find.text('Your Study Schedule'), findsOneWidget);

      final plan = await planRepo.getAllPlans();
      expect(plan.data, hasLength(1));
      expect(plan.data?.firstOrNull?.studentId, 'test-student');
    });

    testWidgets('plan summary displays plan stats while regenerating', (tester) async {
      final planRepo = FakePlanRepository(plan: _persistedPlan(withStats: true));
      final masteryRepo = FakeMasteryGraphRepository();
      masteryRepo.generateCompleter = Completer<Result<List<MasteryState>>>();
      final topicRepo = FakeTopicRepository();

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: masteryRepo,
        topicRepository: topicRepo,
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Plan Summary'), findsOneWidget);
      expect(find.text('50'), findsOneWidget);
      expect(find.text('1200 min'), findsOneWidget);
      expect(find.text('Total Time'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(0), '30');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.enterText(find.byType(TextField).at(2), 'Test Plan');
      await tester.pump();

      await tester.ensureVisible(find.text('Generate Plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pump();

      // The loaded plan's stats stay on screen while the next plan runs.
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('50'), findsOneWidget);
      expect(find.text('1200 min'), findsOneWidget);
      expect(find.text('Total Time'), findsOneWidget);

      masteryRepo.generateCompleter!.complete(
        Result.failure('Simulated generation error'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Generate Plan'), findsOneWidget);
    });

    testWidgets('shows error snackbar when plan generation fails', (tester) async {
      final masteryRepo = FakeMasteryGraphRepository();
      masteryRepo.failOnGenerate = true;

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: FakePlanRepository(),
        masteryGraphRepository: masteryRepo,
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '30');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.enterText(find.byType(TextField).at(2), 'Test Plan');
      await tester.pump();

      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

     await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsOneWidget);
      // #3847: the actionable service reason reaches the UI.
      expect(find.text('Simulated generation error'), findsOneWidget);
      expect(find.text('Failed to generate plan'), findsNothing);
    });

    testWidgets('generate button shows progress indicator during generation', (tester) async {
      final masteryRepo = FakeMasteryGraphRepository();
      masteryRepo.generateCompleter = Completer<Result<List<MasteryState>>>();

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: FakePlanRepository(plan: _persistedPlan()),
        masteryGraphRepository: masteryRepo,
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '30');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.enterText(find.byType(TextField).at(2), 'Test Plan');
      await tester.pump();

      await tester.ensureVisible(find.text('Generate Plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(FilledButton),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );

      masteryRepo.generateCompleter!.complete(
        Result.failure('Simulated generation error'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      // The previously loaded plan stays on screen after the failed run.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -800));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.calendar_today), findsOneWidget);
      expect(find.text('Your Study Schedule'), findsOneWidget);
    });

    testWidgets('generate button is disabled while generating', (tester) async {
      final masteryRepo = FakeMasteryGraphRepository();
      masteryRepo.generateCompleter = Completer<Result<List<MasteryState>>>();

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: FakePlanRepository(plan: _persistedPlan()),
        masteryGraphRepository: masteryRepo,
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '30');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.enterText(find.byType(TextField).at(2), 'Test Plan');
      await tester.pump();

      await tester.ensureVisible(find.text('Generate Plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pump();

      final generatingButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Generating...'),
      );
      expect(generatingButton.onPressed, isNull);

      masteryRepo.generateCompleter!.complete(
        Result.failure('Simulated generation error'),
      );
      await tester.pumpAndSettle();

      final idleButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Generate Plan'),
      );
      expect(idleButton.onPressed, isNotNull);
    });

    testWidgets('shows Generating text during generation', (tester) async {
      final masteryRepo = FakeMasteryGraphRepository();
      masteryRepo.generateCompleter = Completer<Result<List<MasteryState>>>();

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: FakePlanRepository(plan: _persistedPlan()),
        masteryGraphRepository: masteryRepo,
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '30');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.enterText(find.byType(TextField).at(2), 'Test Plan');
      await tester.pump();

      await tester.ensureVisible(find.text('Generate Plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pump();

      expect(find.text('Generating...'), findsOneWidget);
      expect(find.text('Generate Plan'), findsNothing);

      masteryRepo.generateCompleter!.complete(
        Result.failure('Simulated generation error'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Generating...'), findsNothing);
      expect(find.text('Generate Plan'), findsOneWidget);
    });

    testWidgets('loads existing plan from repository on init', (tester) async {
      final planRepo = FakePlanRepository();
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 50,
          totalMinutes: 1200,
          newTopics: 3,
          reviewTopics: 5,
          estimatedCoverage: 0.6,
          focusAreas: [],
        ),
        recommendations: [],
        planDurationDays: 30,
        targetMinutesPerDay: 120.0,
        targetQuestionsPerDay: 15,
      );
      await planRepo.savePlan(existingPlan);

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Plan Summary'), findsOneWidget);
      expect(find.text('50'), findsOneWidget);
      expect(find.text('1200 min'), findsOneWidget);
      expect(find.text('Total Time'), findsOneWidget);
      // The schedule section sits below the fold of the tall plan header.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -800));
      await tester.pumpAndSettle();
      expect(find.text('Your Study Schedule'), findsOneWidget);
    });

    testWidgets('shows no plan when loadPlan returns null', (tester) async {
      final planRepo = FakePlanRepository();

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Your Study Schedule'), findsNothing);
      expect(find.text('Plan Summary'), findsNothing);
    });

    testWidgets('loadExistingPlan silent catch does not crash when repository throws', (tester) async {
      final planRepo = FakePlanRepository();
      planRepo.failOnInit = true;

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Your Study Schedule'), findsNothing);
      expect(find.text('Create Study Plan'), findsOneWidget);
    });

    testWidgets('planRepo.init failure in initState does not crash the screen', (tester) async {
      final planRepo = FakePlanRepository();
      planRepo.failOnInit = true;

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Study Planner'), findsOneWidget);
      expect(find.text('Create Study Plan'), findsOneWidget);
    });

    testWidgets('generate plan validates zero days', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: FakePlanRepository(),
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '0');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.enterText(find.byType(TextField).at(2), 'Test Plan');
      await tester.pump();

      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pumpAndSettle();

      expect(find.text('Enter at least one day'), findsOneWidget);
      expect(find.text('Enter 1 to 24 hours'), findsNothing);
    });

    testWidgets('generate plan validates negative hours', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: FakePlanRepository(),
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '30');
      await tester.enterText(find.byType(TextField).at(1), '-1');
      await tester.enterText(find.byType(TextField).at(2), 'Test Plan');
      await tester.pump();

      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pumpAndSettle();

      expect(find.text('Enter 1 to 24 hours'), findsOneWidget);
      expect(find.text('Enter at least one day'), findsNothing);
    });

    testWidgets('generate plan validates empty days input', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: FakePlanRepository(),
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.enterText(find.byType(TextField).at(2), 'Test Plan');
      await tester.pump();

      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pumpAndSettle();

      expect(find.text('Enter at least one day'), findsOneWidget);
    });

    testWidgets('generate plan validates non-numeric input', (tester) async {
      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: FakePlanRepository(),
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), 'abc');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.enterText(find.byType(TextField).at(2), 'Test Plan');
      await tester.pump();

      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pumpAndSettle();

      expect(find.text('Enter at least one day'), findsOneWidget);
    });

    testWidgets('openTutorMode triggers navigation when topic ID is non-empty', (tester) async {
      final planRepo = FakePlanRepository();
      final observer = TestNavigatorObserver();
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [
          DailyPlan(
            dayNumber: 1,
            date: DateTime.now(),
            priorityTopics: [
              PlannedTopic(
                topicId: 'topic-1',
                topicTitle: 'Kinematics',
                priority: 1.0,
                reason: 'Weak area',
                readinessScore: 0.3,
                reviewUrgency: 0.8,
                estimatedQuestions: 10,
                estimatedMinutes: 60,
                reasons: ['Weak area'],
              ),
            ],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 10,
            targetMinutes: 60,
            focus: 'Study day',
            isRestDay: false,
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 10,
          totalMinutes: 60,
          newTopics: 1,
          reviewTopics: 0,
          estimatedCoverage: 0.1,
          focusAreas: [],
        ),
        recommendations: [],
        planDurationDays: 1,
        targetMinutesPerDay: 60.0,
        targetQuestionsPerDay: 10,
      );
      await planRepo.savePlan(existingPlan);

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
        navigatorObserver: observer,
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

      await tester.dragUntilVisible(
        find.byType(PopupMenuButton<bool>),
        find.byType(CustomScrollView),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();

      final menu = find.byType(PopupMenuButton<bool>).first;
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start tutoring'));
      await tester.pumpAndSettle();
      expect(find.text('Tutor Screen'), findsOneWidget);
    });

    testWidgets('responsive layout shows side-by-side fields on wide screens', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildPlannerTestApp(
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      final textFields = tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(textFields.length, 3);

      // On a wide screen the days and hours fields share one row.
      final daysTopLeft = tester.getTopLeft(find.byType(TextField).at(0));
      final hoursTopLeft = tester.getTopLeft(find.byType(TextField).at(1));
      expect(hoursTopLeft.dy, daysTopLeft.dy);
      expect(hoursTopLeft.dx, greaterThan(daysTopLeft.dx));
    });

    testWidgets('generate plan handles repository init failure during generation', (tester) async {
      final planRepo = FakePlanRepository();
      planRepo.failOnInit = true;

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      // Let the snackbar from the init-time load failure expire so the
      // generation failure is the one under assertion.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '30');
      await tester.enterText(find.byType(TextField).at(1), '2');
      await tester.enterText(find.byType(TextField).at(2), 'Test Plan');
      await tester.pump();

      await tester.tap(find.text('Generate Plan'));
      await acceptFeasibilityWarning(tester);
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Failed to generate plan'), findsNothing);
    });

    testWidgets('plan summary shows focus areas when present', (tester) async {
      final planRepo = FakePlanRepository();
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 0,
          totalMinutes: 0,
          newTopics: 0,
          reviewTopics: 0,
          estimatedCoverage: 0,
          focusAreas: ['Math', 'Physics'],
        ),
        recommendations: [],
        planDurationDays: 30,
        targetMinutesPerDay: 120.0,
        targetQuestionsPerDay: 15,
      );
      await planRepo.savePlan(existingPlan);

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Focus: Math, Physics'), findsOneWidget);
    });

    testWidgets('plan with rest day shows rest chip', (tester) async {
      final planRepo = FakePlanRepository();
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [
          DailyPlan(
            dayNumber: 1,
            date: DateTime.now(),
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
        targetMinutesPerDay: 0,
        targetQuestionsPerDay: 0,
      );
      await planRepo.savePlan(existingPlan);

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      // The daily plan card sits below the fold of the tall plan header.
      await tester.dragUntilVisible(
        find.text('Rest'),
        find.byType(CustomScrollView),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rest'), findsOneWidget);
    });

    testWidgets('planned topic with empty topicId does not show tutor button', (tester) async {
      final planRepo = FakePlanRepository();
      final existingPlan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime.now(),
        dailyPlans: [
          DailyPlan(
            dayNumber: 1,
            date: DateTime.now(),
            priorityTopics: [
              PlannedTopic(
                topicId: '',
                topicTitle: 'Empty Topic',
                priority: 1.0,
                reason: 'Test',
                readinessScore: 0.5,
                reviewUrgency: 0.3,
                estimatedQuestions: 5,
                estimatedMinutes: 30,
                reasons: ['Test'],
              ),
            ],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 5,
            targetMinutes: 30,
            isRestDay: false,
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 5,
          totalMinutes: 30,
          newTopics: 1,
          reviewTopics: 0,
          estimatedCoverage: 0.1,
          focusAreas: [],
        ),
        recommendations: [],
        planDurationDays: 1,
        targetMinutesPerDay: 30.0,
        targetQuestionsPerDay: 5,
      );
      await planRepo.savePlan(existingPlan);

      await tester.pumpWidget(buildPlannerTestApp(
        planRepository: planRepo,
        masteryGraphRepository: FakeMasteryGraphRepository(),
        topicRepository: FakeTopicRepository(),
        fixedStudentId: 'test-student',
      ));
      await tester.pumpAndSettle();

      // The daily plan card sits below the fold of the tall plan header.
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('daily_plan_1')),
        find.byType(CustomScrollView),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('daily_plan_1')), findsOneWidget);
      // The topic has no id, so no tutoring entry point is offered.
      expect(find.byIcon(Icons.smart_toy_outlined), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('daily_plan_1')),
          matching: find.byType(PopupMenuButton<bool>),
        ),
        findsNothing,
      );
    });
  });
}

/// Minimal persisted plan so plan-dependent UI (the generate button and its
/// label) stays mounted while a generation is in flight.
PersonalLearningPlan _persistedPlan({bool withStats = false}) => PersonalLearningPlan(
      studentId: 'test-student',
      generatedAt: DateTime.now(),
      dailyPlans: [],
      summary: PlanSummary(
        totalQuestions: withStats ? 50 : 0,
        totalMinutes: withStats ? 1200 : 0,
        newTopics: 0,
        reviewTopics: 0,
        estimatedCoverage: 0,
        focusAreas: [],
      ),
      recommendations: [],
      planDurationDays: 30,
      targetMinutesPerDay: 120.0,
      targetQuestionsPerDay: 15,
    );


/// In-memory question repository: lets plan generation run to completion in a
/// widget test instead of opening a real Hive box.
class _FakeQuestionRepository extends QuestionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async => Result.success([]);
}
