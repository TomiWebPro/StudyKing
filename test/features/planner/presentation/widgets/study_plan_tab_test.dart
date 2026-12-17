import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/data/models/student_availability_model.dart';
import 'package:studyking/features/planner/data/repositories/student_availability_repository.dart';
import 'package:studyking/features/planner/presentation/widgets/study_plan_tab.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/locale_switch_harness.dart';

class _FakePlannerService extends PlannerService {
  _FakePlannerService() : super(lessonAgentService: null, localeName: 'en');

  int generatePlanCallCount = 0;

  @override
  Future<Result<PersonalLearningPlan?>> generatePlan({
    required String course,
    required int daysValue,
    required int hoursValue,
    String? name,
  }) async {
    generatePlanCallCount++;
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
    return Result.success([]);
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

Widget buildApp(
  Widget widget, {
  SubjectRepository? subjects,
  TopicRepository? topics,
  PlannerService? planner,
}) {
  return ProviderScope(
    overrides: [
      plannerServiceProvider.overrideWithValue(planner ?? _FakePlannerService()),
      studentAvailabilityRepositoryProvider
          .overrideWithValue(_FakeAvailabilityRepository()),
      if (subjects != null)
        subjectRepositoryProvider.overrideWithValue(subjects),
      if (topics != null) topicRepositoryProvider.overrideWithValue(topics),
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

class _FakeAvailabilityRepository extends StudentAvailabilityRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<StudentAvailabilityModel?>> getByStudent(
    String studentId,
  ) async =>
      Result.success(null);
}

class _TopicList extends TopicRepository {  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async =>
      Result.success([
        Topic(
          id: 't1',
          subjectId: subjectId,
          title: 'Introduction',
          description: '',
          syllabusText: '',
        ),
        Topic(
          id: 't2',
          subjectId: subjectId,
          title: 'Advanced',
          description: '',
          syllabusText: '',
        ),
      ]);
}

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

  group('StudyPlanTab - workload feasibility', () {
    Future<void> fillForm(WidgetTester tester) async {
      final fields = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.number,
      );
      await tester.enterText(fields.first, '1'); // days
      await tester.enterText(fields.last, '1'); // hours per day
    }

    testWidgets('warns before generating an unrealistic plan', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1200);
      addTearDown(tester.view.reset);
      final planner = _FakePlannerService();
      await tester.pumpWidget(buildApp(
        const StudyPlanTab(),
        subjects: _SubjectList(),
        topics: _TopicList(),
        planner: planner,
      ));
      await tester.pumpAndSettle();

      await fillForm(tester);
      final generate = find.widgetWithText(FilledButton, 'Generate Plan');
      await tester.ensureVisible(generate);
      await tester.tap(generate);
      await tester.pumpAndSettle();

      expect(find.text('Check your plan'), findsOneWidget);
      expect(find.textContaining('too ambitious'), findsOneWidget);
      expect(planner.generatePlanCallCount, 0,
          reason: 'nothing is generated while the warning is open');
    });

    testWidgets('cancelling the warning does not generate a plan',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1200);
      addTearDown(tester.view.reset);
      final planner = _FakePlannerService();
      await tester.pumpWidget(buildApp(
        const StudyPlanTab(),
        subjects: _SubjectList(),
        topics: _TopicList(),
        planner: planner,
      ));
      await tester.pumpAndSettle();

      await fillForm(tester);
      final generate = find.widgetWithText(FilledButton, 'Generate Plan');
      await tester.ensureVisible(generate);
      await tester.tap(generate);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Let me adjust'));
      await tester.pumpAndSettle();

      expect(find.text('Check your plan'), findsNothing);
      expect(planner.generatePlanCallCount, 0);
    });

    testWidgets('confirming the warning generates the plan anyway',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1200);
      addTearDown(tester.view.reset);
      final planner = _FakePlannerService();
      await tester.pumpWidget(buildApp(
        const StudyPlanTab(),
        subjects: _SubjectList(),
        topics: _TopicList(),
        planner: planner,
      ));
      await tester.pumpAndSettle();

      await fillForm(tester);
      final generate = find.widgetWithText(FilledButton, 'Generate Plan');
      await tester.ensureVisible(generate);
      await tester.tap(generate);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Generate anyway'));
      await tester.pumpAndSettle();

      expect(planner.generatePlanCallCount, 1);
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
              studentAvailabilityRepositoryProvider
                  .overrideWithValue(_FakeAvailabilityRepository()),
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
