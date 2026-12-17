import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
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
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/locale_switch_harness.dart';

class _FakePlannerService extends PlannerService {
  _FakePlannerService() : super(lessonAgentService: null, localeName: 'en');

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
  PlannerService? plannerService,
}) {
  return ProviderScope(
    overrides: [
      plannerServiceProvider.overrideWithValue(
        plannerService ?? _FakePlannerService(),
      ),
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

class _TwoSubjects extends SubjectRepository {
  @override
  Future<void> init() async {}

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success([
    Subject(id: 's1', name: 'Algebra', topicIds: [], createdAt: DateTime(2026)),
    Subject(id: 's2', name: 'Biology', topicIds: [], createdAt: DateTime(2026)),
  ]);
}

class _TopicList extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async =>
      Result.success([
        Topic(
          id: '$subjectId-t1',
          subjectId: subjectId,
          title: 'Topic 1',
          description: '',
          syllabusText: '',
        ),
      ]);
}

/// Records the hours the UI hands to plan generation so a test can prove
/// the over-cap warning never falls through to a generation call.
class _RecordingPlannerService extends _FakePlannerService {
  final List<int> syllabusHours = [];

  @override
  Future<Result<PersonalLearningPlan?>> generatePlanFromSyllabus({
    required List<SyllabusGoal> syllabusGoals,
    required int daysValue,
    required int hoursValue,
    String? name,
    String? existingPlanId,
  }) async {
    syllabusHours.add(hoursValue);
    return Result.success(null);
  }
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

    testWidgets('over-cap multi-syllabus hours warn without generating',
        (tester) async {
      final service = _RecordingPlannerService();
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: _TwoSubjects(),
          topics: _TopicList(),
          plannerService: service,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Several subjects'));
      await tester.pumpAndSettle();

      Future<void> addEntryWith(String subject, String days, String hours) async {
        await tester.ensureVisible(find.text('Add Course/Subject'));
        await tester.tap(find.text('Add Course/Subject'));
        await tester.pumpAndSettle();
        final dropdowns = find.byType(DropdownButtonFormField<String>);
        await tester.tap(dropdowns.last);
        await tester.pumpAndSettle();
        await tester.tap(find.text(subject).last);
        await tester.pumpAndSettle();
        final numeric = find.byWidgetPredicate(
          (w) => w is TextField && w.keyboardType == TextInputType.number,
        );
        await tester.enterText(numeric.at(numeric.evaluate().length - 2), days);
        await tester.enterText(numeric.at(numeric.evaluate().length - 1), hours);
        await tester.pumpAndSettle();
      }

      // 13h + 12h = 25h summed, over the 24h daily cap.
      await addEntryWith('Algebra', '10', '13');
      await addEntryWith('Biology', '10', '12');

      await tester.ensureVisible(find.text('Generate Plan'));
      await tester.tap(find.text('Generate Plan'));
      await tester.pumpAndSettle();

      expect(find.textContaining('exceed the 24 hour limit'), findsOneWidget);
      expect(service.syllabusHours, isEmpty);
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
