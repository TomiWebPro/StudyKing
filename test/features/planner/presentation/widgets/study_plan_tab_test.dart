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
import 'package:studyking/features/planner/presentation/widgets/study_plan_tab.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/locale_switch_harness.dart';

class _FakePlannerService extends PlannerService {
  _FakePlannerService() : super(lessonAgentService: null, localeName: 'en');

  int generateCalls = 0;

  @override
  Future<Result<PersonalLearningPlan?>> generatePlan({
    required String course,
    required int daysValue,
    required int hoursValue,
    String? name,
  }) async {
    generateCalls++;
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
      if (subjects != null)
        subjectRepositoryProvider.overrideWithValue(subjects),
      if (topics != null)
        topicRepositoryProvider.overrideWithValue(topics),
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

/// Scripted topic reads: returns [results] in order (repeating the last one)
/// and counts calls, so a test can prove a failed read is retried.
class _ScriptedTopicRepository extends TopicRepository {
  _ScriptedTopicRepository(this.results);

  final List<Result<List<Topic>>> results;
  int calls = 0;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async {
    final result = results[calls.clamp(0, results.length - 1)];
    calls++;
    return result;
  }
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

  group('StudyPlanTab topic reads (#2130)', () {
    Future<void> fillFormAndGenerate(WidgetTester tester) async {
      final fields = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.number,
      );
      await tester.enterText(fields.first, '7');
      await tester.enterText(fields.last, '2');
      await tester.tap(find.text('Generate Plan'));
      await tester.pumpAndSettle();
    }

    testWidgets('a failed topic read shows an error with retry, not no-topics',
        (tester) async {
      final topics =
          _ScriptedTopicRepository([Result.failure('hive read interrupted')]);
      await tester.pumpWidget(
        buildApp(const StudyPlanTab(), subjects: _SubjectList(), topics: topics),
      );
      await tester.pumpAndSettle();

      await fillFormAndGenerate(tester);

      expect(find.text('Failed to load topics'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      // A failed read must never be presented as an empty subject.
      expect(find.textContaining('has no topics'), findsNothing);
      expect(find.text('Add Topic'), findsNothing);
    });

    testWidgets('a successful empty read still shows the no-topics flow',
        (tester) async {
      final topics = _ScriptedTopicRepository([Result.success(<Topic>[])]);
      await tester.pumpWidget(
        buildApp(const StudyPlanTab(), subjects: _SubjectList(), topics: topics),
      );
      await tester.pumpAndSettle();

      await fillFormAndGenerate(tester);

      expect(find.textContaining('Algebra has no topics'), findsOneWidget);
      expect(find.text('Add Topic'), findsOneWidget);
      expect(find.text('Failed to load topics'), findsNothing);
    });

    testWidgets('retry after a failed read re-reads topics and generates',
        (tester) async {
      final planner = _FakePlannerService();
      final topics = _ScriptedTopicRepository([
        Result.failure('hive read interrupted'),
        Result.success([
          Topic(
            id: 't1',
            subjectId: 's',
            title: 'Linear equations',
            description: '',
            syllabusText: '',
          ),
        ]),
      ]);
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: _SubjectList(),
          topics: topics,
          planner: planner,
        ),
      );
      await tester.pumpAndSettle();

      await fillFormAndGenerate(tester);
      expect(find.text('Failed to load topics'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(topics.calls, 2);
      expect(planner.generateCalls, 1);
      expect(find.text('Failed to load topics'), findsNothing);
    });
  });

  group('StudyPlanTab - locale switch', () {    testWidgets('a failed subject lookup can be retried', (tester) async {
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
