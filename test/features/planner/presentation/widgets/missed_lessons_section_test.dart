import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/presentation/widgets/missed_lessons_section.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/planner/services/syllabus_resolver.dart';
import '../../../../helpers/fakes.dart';

MasteryGraphService _fakeMasteryGraphService() => MasteryGraphService(
      masteryStateRepo: FakeMasteryStateRepository(),
      questionMasteryRepo: FakeQuestionMasteryStateRepository(),
      topicDependencyRepo: FakeTopicDependencyRepository(),
      questionEvaluationRepo: FakeQuestionEvaluationRepository(),
    );

SyllabusResolver _fakeSyllabusResolver() => SyllabusResolver(
      topicRepository: FakeTopicRepository(),
      masteryRepository: FakeMasteryGraphRepository(),
      questionRepository: FakeQuestionRepository(),
    );

class FakePlannerService extends PlannerService {
  FakePlannerService()
      : super(
          planRepo: FakePlanRepository(),
          masteryService: _fakeMasteryGraphService(),
          topicRepository: FakeTopicRepository(),
          roadmapRepo: FakeRoadmapRepository(),
          planService: PersonalLearningPlanService(
            masteryService: _fakeMasteryGraphService(),
            repository: FakeMasteryGraphRepository(),
            topicRepository: FakeTopicRepository(),
            planRepository: FakePlanRepository(),
            adherenceRepository: FakePlanAdherenceRepository(),
            roadmapRepository: FakeRoadmapRepository(),
            questionRepository: FakeQuestionRepository(),
            syllabusResolver: _fakeSyllabusResolver(),
          ),
          sessionRepo: FakeSessionRepository(),
          pendingActionRepo: FakePendingActionRepository(),
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          syllabusResolver: _fakeSyllabusResolver(),
          adherenceRepo: FakePlanAdherenceRepository(),
          planContextRepo: FakePlanContextRepository(),
          lessonAgentService: null,
          localeName: 'en',
        );

  /// Lessons the fake reports as missed; a successful dismiss removes one.
  List<Session> missed = [];
  final List<String> dismissed = [];
  bool failDismiss = false;

  int dismissAllMissedCalls = 0;

  @override
  Future<Result<void>> dismissAllMissed() async {
    dismissAllMissedCalls++;
    return Result.success(null);
  }

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    return Result.success(null);
  }

  @override
  Future<Result<List<RoadmapModel>>> loadRoadmaps() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<PendingActionModel>>> loadPendingActions() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Session>>> getScheduledLessons() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Session>>> getMissedLessons() async {
    return Result.success(List.of(missed));
  }

  @override
  Future<Result<void>> dismissMissed(String sessionId) async {
    dismissed.add(sessionId);
    if (failDismiss) return Result.failure('dismiss failure');
    missed.removeWhere((session) => session.id == sessionId);
    return Result.success(null);
  }

  @override
  Future<Result<Map<String, int>>> getAdherenceMetrics() async {
    return Result.success({});
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecords() async {
    return Result.success([]);
  }
}

Widget buildApp(Widget widget,
    {PlannerState? state, PlannerService? service}) {
  final plannerService = service ?? FakePlannerService();
  return ProviderScope(
    overrides: [
      if (state == null)
        plannerServiceProvider.overrideWithValue(plannerService)
      else
        plannerProvider.overrideWith(
            (ref) => _SeededPlannerNotifier(state, plannerService)),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: widget),
    ),
  );
}

class _SeededPlannerNotifier extends PlannerNotifier {
  _SeededPlannerNotifier(PlannerState initial, PlannerService service)
      : super(service) {
    state = initial;
  }
}

void main() {
  testWidgets('missed lesson count wraps at double text size', (tester) async {
    final lessons = List.generate(
      12,
      (i) => Session(
        id: 'missed-$i',
        studentId: 'student-1',
        topicId: 'topic-$i',
        startTime: DateTime(2026, 12, 10, 9),
      ),
    );
    await tester.pumpWidget(buildApp(
      const MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(2)),
        child: SizedBox(
          width: 351,
          child: SingleChildScrollView(child: MissedLessonsSection()),
        ),
      ),
      state: PlannerState(missedLessons: lessons),
    ));
    final header = find.textContaining('(12)');
    expect(tester.getSize(header).width, lessThan(351));
    expect(tester.takeException(), isNull);
  });

  group('MissedLessonsSection', () {
    testWidgets('shows all caught up when no missed lessons', (tester) async {
      await tester.pumpWidget(buildApp(const MissedLessonsSection()));

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('renders without error', (tester) async {
      await tester.pumpWidget(buildApp(const MissedLessonsSection()));

      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the date of each missed lesson, not only the time',
        (tester) async {
      final lessons = [
        Session(
          id: 'missed-a',
          studentId: 'student-1',
          topicId: 'topic-a',
          startTime: DateTime(2026, 12, 15, 9),
        ),
        Session(
          id: 'missed-b',
          studentId: 'student-1',
          topicId: 'topic-b',
          startTime: DateTime(2026, 12, 20, 9),
        ),
      ];
      await tester.pumpWidget(buildApp(
        const MissedLessonsSection(),
        state: PlannerState(missedLessons: lessons),
      ));

      final firstDate = DateFormat.MMMd('en').format(lessons[0].startTime);
      final secondDate = DateFormat.MMMd('en').format(lessons[1].startTime);
      final time = DateFormat.jm('en').format(lessons[0].startTime);
      expect(firstDate, isNot(secondDate));
      expect(find.textContaining(firstDate), findsOneWidget);
      expect(find.textContaining(secondDate), findsOneWidget);
      expect(find.textContaining(time), findsNWidgets(2));
    });

    testWidgets(
        'dismiss all asks first: cancel keeps the lessons, confirm dismisses',
        (tester) async {
      final service = FakePlannerService();
      final lessons = List.generate(
        4,
        (i) => Session(
          id: 'missed-$i',
          studentId: 'student-1',
          topicId: 'topic-$i',
          startTime: DateTime(2026, 12, 10, 9),
        ),
      );
      await tester.pumpWidget(buildApp(
        const MissedLessonsSection(),
        state: PlannerState(missedLessons: lessons),
        service: service,
      ));

      await tester.tap(find.widgetWithText(TextButton, 'Dismiss All Missed'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
          find.textContaining('Dismiss all missed lessons?'), findsOneWidget);
      expect(service.dismissAllMissedCalls, 0);

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(service.dismissAllMissedCalls, 0);

      await tester.tap(find.widgetWithText(TextButton, 'Dismiss All Missed'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(service.dismissAllMissedCalls, 1);
    });

    testWidgets('shows an error with retry, not all caught up, when the read '
        'failed', (tester) async {
      // #525: a failed session read must never render as "all caught up".
      await tester.pumpWidget(buildApp(
        const MissedLessonsSection(),
        state: const PlannerState(missedLessonsFailed: true),
      ));

      expect(find.byIcon(Icons.check_circle), findsNothing);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // Retry re-runs the read (the unawaited reload) and the section
      // recovers to the caught-up state once the fake succeeds.
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsNothing);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('each missed lesson card can be dismissed individually (#368)',
        (tester) async {
      final lessons = [
        Session(
          id: 'missed-a',
          studentId: 'student-1',
          topicId: 'topic-a',
          startTime: DateTime(2026, 12, 15, 9),
        ),
        Session(
          id: 'missed-b',
          studentId: 'student-1',
          topicId: 'topic-b',
          startTime: DateTime(2026, 12, 16, 9),
        ),
      ];
      final service = FakePlannerService()..missed = List.of(lessons);

      await tester.pumpWidget(buildApp(
        const MissedLessonsSection(),
        state: PlannerState(missedLessons: lessons),
        service: service,
      ));

      expect(find.byIcon(Icons.close), findsNWidgets(2));

      await tester.tap(find.byTooltip('Dismiss').first);
      await tester.pumpAndSettle();

      // Only the tapped lesson was dismissed and the list was refreshed:
      // its card is gone while the other lesson stays.
      expect(service.dismissed, ['missed-a']);
      expect(find.text('topic-a'), findsNothing);
      expect(find.text('topic-b'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsOneWidget);
    });

    testWidgets('a refused dismiss keeps the lesson and does not refresh the '
        'list (#368)', (tester) async {
      final lessons = [
        Session(
          id: 'missed-a',
          studentId: 'student-1',
          topicId: 'topic-a',
          startTime: DateTime(2026, 12, 15, 9),
        ),
      ];
      final service = FakePlannerService()
        ..missed = List.of(lessons)
        ..failDismiss = true;

      await tester.pumpWidget(buildApp(
        const MissedLessonsSection(),
        state: PlannerState(missedLessons: lessons),
        service: service,
      ));

      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();

      expect(service.dismissed, ['missed-a']);
      expect(find.text('topic-a'), findsOneWidget);
    });
  });
}
