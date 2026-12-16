import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/presentation/widgets/progress_overlay_widget.dart';
import 'package:studyking/features/planner/presentation/widgets/study_plan_tab.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/locale_switch_harness.dart';

class _FakePlannerService extends PlannerService {
  _FakePlannerService() : super(lessonAgentService: null, localeName: 'en');

  PersonalLearningPlan? plan;
  bool failMetrics = false;

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    return Result.success(plan);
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
    return Result.success([]);
  }

  @override
  Future<Result<Map<String, int>>> getAdherenceMetrics() async {
    if (failMetrics) return Result.failure('adherence read failed');
    return Result.success({});
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecords() async {
    return Result.success([]);
  }
}

Widget buildApp(
  Widget widget, {
  SubjectRepository? subjects,
  PlannerService? plannerService,
  PlannerNotifier? plannerNotifier,
}) {
  return ProviderScope(
    overrides: [
      plannerServiceProvider.overrideWithValue(
        plannerService ?? _FakePlannerService(),
      ),
      if (plannerNotifier != null)
        plannerProvider.overrideWith((ref) => plannerNotifier),
      if (subjects != null)
        subjectRepositoryProvider.overrideWithValue(subjects),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: widget),
    ),
  );
}

class _SubjectList extends SubjectRepository {
  @override
  Future<void> init() async {}

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success([
    Subject(id: 's', name: 'Algebra', topicIds: [], createdAt: DateTime(2026)),
  ]);
}

class _RecoveringSubjectRepository extends SubjectRepository {
  int calls = 0;
  @override
  Future<void> init() async {}

  @override
  Future<Result<List<Subject>>> getAll() async {
    if (++calls == 1) return Result.failure('connection interrupted');
    return Result.success([]);
  }
}

class _ThrowingSubjectRepository extends SubjectRepository {
  @override
  Future<void> init() async {}

  @override
  Future<Result<List<Subject>>> getAll() async {
    throw Exception('Failed to load subjects');
  }
}

PersonalLearningPlan _singleDayPlan() => PersonalLearningPlan(
      studentId: 'test-student',
      generatedAt: DateTime(2026, 3, 30, 12, 0),
      dailyPlans: [
        DailyPlan(
          date: DateTime(2026, 3, 30, 10, 0),
          dayNumber: 1,
          priorityTopics: const [],
          reviewQuestionIds: const [],
          stretchGoalQuestionIds: const [],
          targetQuestions: 15,
          targetMinutes: 60,
        ),
      ],
      summary: PlanSummary(
        totalQuestions: 15,
        totalMinutes: 60,
        newTopics: 1,
        reviewTopics: 0,
        estimatedCoverage: 0.5,
        focusAreas: const [],
      ),
      recommendations: const [],
    );

void main() {
  testWidgets('subject selector stacks at double text on desktop', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    for (final scale in [1.0, 1.5, 2.0]) {
      await tester.pumpWidget(
        buildApp(
          MediaQuery(
            data: MediaQueryData(
              size: const Size(1200, 800),
              textScaler: TextScaler.linear(scale),
            ),
            child: const StudyPlanTab(),
          ),
        ),
      );
      final toggle = tester.widget<SegmentedButton<bool>>(
        find.byType(SegmentedButton<bool>),
      );
      expect(toggle.direction, scale == 2 ? Axis.vertical : Axis.horizontal);
    }
  });

  for (final width in [375.0, 1200.0, 1440.0]) {
    testWidgets('duration inputs fill the form at $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        buildApp(const StudyPlanTab(), subjects: _SubjectList()),
      );
      await tester.pumpAndSettle();
      final fields = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.number,
      );
      expect(fields, findsNWidgets(2));
      final days = tester.getRect(fields.first);
      final hours = tester.getRect(fields.last);
      final name = tester.getRect(find.byType(TextField).last);
      expect(days.width, hours.width);
      expect(days.left, name.left);
      expect(hours.right, name.right);
      if (width == 375) {
        expect(days.width, name.width);
        expect(hours.top, greaterThan(days.bottom));
      } else {
        expect(days.top, hours.top);
        expect(hours.left, greaterThan(days.right));
      }
    });
  }

  group('StudyPlanTab', () {
    testWidgets('shows create study plan title', (tester) async {
      await tester.pumpWidget(buildApp(const StudyPlanTab()));

      expect(find.text('Create Study Plan'), findsOneWidget);
    });

    testWidgets('shows generate plan button', (tester) async {
      await tester.pumpWidget(buildApp(const StudyPlanTab()));

      expect(find.text('Generate Plan'), findsOneWidget);
    });

    testWidgets('renders without error', (tester) async {
      await tester.pumpWidget(buildApp(const StudyPlanTab()));

      expect(tester.takeException(), isNull);
    });
  });

  group('StudyPlanTab - plan progress', () {
    testWidgets(
        'failed adherence metrics render the retry state, never a TypeError',
        (tester) async {
      final service = _FakePlannerService()
        ..plan = _singleDayPlan()
        ..failMetrics = true;
      final notifier = PlannerNotifier(service)
        ..currentState = PlannerState(plan: _singleDayPlan());

      await tester.pumpWidget(buildApp(
        const StudyPlanTab(),
        subjects: _SubjectList(),
        plannerService: service,
        plannerNotifier: notifier,
      ));
      await tester.pumpAndSettle();

      // Pre-fix the failed read was flattened to an empty map and then
      // re-read as `null as int`, so the provider errored with a
      // TypeError; the section must instead render the explicit retry
      // state, never zeros that look like a genuinely empty day.
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorRetryWidget), findsOneWidget);
      expect(find.text('Could not load the planner.'), findsOneWidget);

      service.failMetrics = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorRetryWidget), findsNothing);
      expect(find.byType(ProgressOverlayWidget), findsOneWidget);
    });
  });

  group('StudyPlanTab - locale switch', () {
    testWidgets('a failed subject lookup can be retried', (tester) async {
      final subjects = _RecoveringSubjectRepository();
      await tester.pumpWidget(
        buildApp(const StudyPlanTab(), subjects: subjects),
      );
      await tester.pumpAndSettle();
      expect(find.text('Failed to load subjects'), findsOneWidget);
      expect(find.textContaining('connection interrupted'), findsNothing);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(subjects.calls, 2);
      expect(find.text('Failed to load subjects'), findsNothing);
    });

    testWidgets('subjects error banner follows locale switch', (tester) async {
      final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
      await tester.pumpWidget(
        LocaleSwitchHarness(
          key: harnessKey,
          child: ProviderScope(
            overrides: [
              plannerServiceProvider.overrideWithValue(_FakePlannerService()),
              subjectRepositoryProvider.overrideWithValue(
                _ThrowingSubjectRepository(),
              ),
            ],
            child: Scaffold(body: const StudyPlanTab()),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('Failed to load subjects'), findsOneWidget);

      harnessKey.currentState!.switchLocale(const Locale('es'));
      await tester.pumpAndSettle();

      expect(find.text('Error al cargar las materias'), findsOneWidget);
      expect(find.text('Failed to load subjects'), findsNothing);
    });
  });
}
