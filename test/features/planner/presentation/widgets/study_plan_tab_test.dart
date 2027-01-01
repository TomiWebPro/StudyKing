import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/data/models/student_availability_model.dart';
import 'package:studyking/features/planner/data/repositories/student_availability_repository.dart';
import 'package:studyking/features/planner/presentation/widgets/study_plan_tab.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/locale_switch_harness.dart';

class _FakePlannerService extends PlannerService {
  _FakePlannerService() : super(lessonAgentService: null, localeName: 'en');

  int generateCalls = 0;
  int generatePlanCalls = 0;
  int generatePlanCallCount = 0;
  int? lastDaysValue;
  String? lastSubjectId;

  @override
  Future<Result<PersonalLearningPlan?>> generatePlan({
    required String course,
    required int daysValue,
    required int hoursValue,
    String? name,
    String? subjectId,
  }) async {
    generateCalls++;
    generatePlanCalls++;
    generatePlanCallCount++;
    lastDaysValue = daysValue;
    lastSubjectId = subjectId;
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

class _TopicList extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async =>
      Result.success([
        Topic(
          id: 't1',
          subjectId: subjectId,
          title: 'Topic 1',
          description: '',
          syllabusText: '',
        ),
      ]);
}

class _ManyTopicList extends TopicRepository {
  @override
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

/// Pumps until the workload-feasibility dialog (#1477) has had a chance to
/// appear, then optionally confirms it ("Generate anyway") so generation
/// proceeds. Dialog-pending pumps cannot use pumpAndSettle: the submitting
/// button shows a perpetual progress indicator while the dialog is open.
Future<void> _pumpForFeasibilityDialog(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (tester.any(find.text('Generate anyway'))) return;
  }
}

Future<void> _confirmFeasibilityDialogIfShown(WidgetTester tester) async {
  await _pumpForFeasibilityDialog(tester);
  if (tester.any(find.text('Generate anyway'))) {
    await tester.tap(find.text('Generate anyway'));
    await tester.pump();
  }
}

class _DismissFailingPlannerService extends _FakePlannerService {
  List<Session> remaining;
  int dismissCalls = 0;

  _DismissFailingPlannerService(this.remaining);

  @override
  Future<Result<List<Session>>> getMissedLessons() async {
    return Result.success(remaining);
  }

  @override
  Future<Result<void>> dismissAllMissed() async {
    dismissCalls++;
    // Partial dismissal: the first lesson persisted, the next save failed,
    // so the reload must show the remainder instead of a stale full list.
    if (remaining.isNotEmpty) remaining = remaining.sublist(1);
    return Result.failure('save failed');
  }
}

class _SeededPlannerNotifier extends PlannerNotifier {
  _SeededPlannerNotifier(PlannerState initial, PlannerService service)
    : super(service) {
    state = initial;
  }
}

class _ControlledTopicRepository extends TopicRepository {
  final Completer<Result<List<Topic>>> topicsResult =
      Completer<Result<List<Topic>>>();
  int getBySubjectCalls = 0;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) {
    getBySubjectCalls++;
    return topicsResult.future;
  }
}

class _RecoveringPlannerService extends _FakePlannerService {
  bool failLoadPlan = true;
  int loadCalls = 0;

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    loadCalls++;
    if (failLoadPlan) return Result.failure('plan read failed');
    return Result.success(null);
  }
}

Widget buildApp(
  Widget widget, {
  Future<List<Subject>> Function()? subjects,
  TopicRepository? topics,
  PlannerService? plannerService,
  PlannerNotifier? planner,
}) {
  return ProviderScope(
    overrides: [
      plannerServiceProvider.overrideWithValue(
        plannerService ?? _FakePlannerService(),
      ),
      if (planner != null) plannerProvider.overrideWith((ref) => planner),
      if (subjects != null)
        subjectListProvider.overrideWith((ref) => subjects()),
      studentAvailabilityRepositoryProvider.overrideWithValue(
        _FakeAvailabilityRepository(),
      ),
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

/// Two-page [TabBarView] so a test can switch a page offscreen and back,
/// which disposes it unless its State opts into keep-alive.
Widget buildTabbedApp(Widget first) {
  return ProviderScope(
    overrides: [
      plannerServiceProvider.overrideWithValue(_FakePlannerService()),
      subjectListProvider.overrideWith((ref) async => [_algebra]),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: DefaultTabController(
        length: 2,
        child: Scaffold(
          body: TabBarView(
            children: [
              first,
              const Center(child: Text('Other tab')),
            ],
          ),
        ),
      ),
    ),
  );
}

final _algebra = Subject(
  id: 's',
  name: 'Algebra',
  topicIds: [],
  createdAt: DateTime(2026),
);
final _biology = Subject(
  id: 'b',
  name: 'Biology',
  topicIds: [],
  createdAt: DateTime(2026),
);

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

class _FakeAvailabilityRepository extends StudentAvailabilityRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<StudentAvailabilityModel?>> getByStudent(
    String studentId,
  ) async => Result.success(null);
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
        buildApp(const StudyPlanTab(), subjects: () async => [_algebra]),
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

  testWidgets('the empty planner form starts under its tabs on desktop', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 1400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      buildApp(const StudyPlanTab(), subjects: () async => [_algebra]),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('Create Study Plan')).dy,
      lessThan(48),
    );
  });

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
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 2400);
      addTearDown(tester.view.reset);
      final service = _RecordingPlannerService();
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: () async => [
            Subject(
              id: 's1',
              name: 'Algebra',
              topicIds: [],
              createdAt: DateTime(2026),
            ),
            Subject(
              id: 's2',
              name: 'Biology',
              topicIds: [],
              createdAt: DateTime(2026),
            ),
          ],
          topics: _TopicList(),
          plannerService: service,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Several subjects'));
      await tester.pumpAndSettle();

      Future<void> addEntryWith(
          String subject, String days, String hours) async {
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
        await tester.enterText(
            numeric.at(numeric.evaluate().length - 2), days);
        await tester.enterText(
            numeric.at(numeric.evaluate().length - 1), hours);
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

    testWidgets('rejects plan lengths above the cap, accepts the boundary', (
      tester,
    ) async {
      final planner = _FakePlannerService();
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: () async => [_algebra],
          topics: _TopicList(),
          plannerService: planner,
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.number,
      );
      await tester.enterText(fields.first, '366');
      await tester.enterText(fields.last, '2');
      await tester.tap(find.text('Generate Plan'));
      await tester.pumpAndSettle();

      expect(planner.generatePlanCalls, 0);
      expect(find.text('Enter at most 365 days'), findsOneWidget);

      await tester.enterText(fields.first, '365');
      await tester.tap(find.text('Generate Plan'));
      await _confirmFeasibilityDialogIfShown(tester);
      await tester.pumpAndSettle();

      expect(planner.generatePlanCalls, 1);
      // The picked subject itself, not only its name (#4225).
      expect(planner.lastSubjectId, _algebra.id);
      expect(planner.lastDaysValue, 365);
    });

    testWidgets('duplicate subject ids are deduplicated in the dropdown', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: () async => [
            Subject(
              id: 'dup',
              name: 'Algebra',
              topicIds: [],
              createdAt: DateTime(2026),
            ),
            Subject(
              id: 'dup',
              name: 'Geometry',
              topicIds: [],
              createdAt: DateTime(2026),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final dropdown = tester.widget<DropdownButton<String>>(
        find.byType(DropdownButton<String>),
      );
      expect(dropdown.items, hasLength(1));
      expect(dropdown.value, 'dup');
    });

    testWidgets('the error banner can be dismissed (#3675)', (tester) async {
      // An error set while the tab was unmounted is never consumed by the
      // screen listener, so the banner itself must offer a dismiss action.
      final service = _FakePlannerService();
      final seeded = _SeededPlannerNotifier(
        const PlannerState(error: 'Something went wrong'),
        service,
      );

      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          plannerService: service,
          planner: seeded,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsOneWidget);
      // It was set before the tab opened, so nobody has heard it (#4165).
      expect(
        tester.getSemantics(find.text('Something went wrong')),
        isSemantics(isLiveRegion: true),
      );

      final dismissButton = find.widgetWithText(TextButton, 'Dismiss');
      await tester.ensureVisible(dismissButton);
      await tester.tap(dismissButton);
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsNothing);
      expect(seeded.currentState.error, isNull);
    });

    testWidgets(
      'a failed dismiss shows the error and refreshes the missed section',
      (tester) async {
        // #367: a failing save must not look like a successful dismissal and
        // the section must show what actually persisted.
        final lessons = List.generate(
          4,
          (i) => Session(
            id: 'missed-$i',
            studentId: 'student-1',
            topicId: 'topic-$i',
            startTime: DateTime(2026, 12, 15, 9 + i),
          ),
        );
        final service = _DismissFailingPlannerService(List.of(lessons));
        final seeded = _SeededPlannerNotifier(
          PlannerState(missedLessons: lessons),
          service,
        );

        await tester.pumpWidget(
          buildApp(
            const StudyPlanTab(),
            plannerService: service,
            planner: seeded,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Missed Lessons (4)'), findsOneWidget);

        await tester.ensureVisible(find.text('Dismiss All Missed'));
        await tester.tap(find.text('Dismiss All Missed'));
        await tester.pumpAndSettle();

        // Dismissing all missed lessons is destructive and asks first (#2134).
        await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
        await tester.pumpAndSettle();

        expect(service.dismissCalls, 1);
        // The failed Result is surfaced by the tab error banner ...
        expect(find.text('Failed to dismiss missed lessons'), findsOneWidget);
        // ... and the list was reloaded from the service instead of staying
        // stale at 4.
        expect(find.text('Missed Lessons (3)'), findsOneWidget);
        expect(find.text('Missed Lessons (4)'), findsNothing);
      },
    );
  });

  group('StudyPlanTab - disposal during generation', () {
    testWidgets('does not use ref after the tab is disposed', (tester) async {
      final topics = _ControlledTopicRepository();
      var showTab = true;
      late StateSetter setHarnessState;
      await tester.pumpWidget(
        buildApp(
          StatefulBuilder(
            builder: (context, setState) {
              setHarnessState = setState;
              return showTab ? const StudyPlanTab() : const SizedBox.shrink();
            },
          ),
          subjects: () async => [_algebra],
          topics: topics,
        ),
      );
      await tester.pumpAndSettle();

      final numberFields = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.number,
      );
      await tester.enterText(numberFields.at(0), '30');
      await tester.enterText(numberFields.at(1), '2');
      await tester.ensureVisible(find.text('Generate Plan'));
      await tester.tap(find.text('Generate Plan'));
      await tester.pump();

      // The topic lookup is still pending: switch away, disposing the tab.
      setHarnessState(() => showTab = false);
      await tester.pump();

      topics.topicsResult.complete(
        Result.success([
          Topic(
            id: 't1',
            subjectId: 's',
            title: 'Linear equations',
            description: '',
            syllabusText: '',
          ),
        ]),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('StudyPlanTab - generate re-entry (#3454)', () {
    testWidgets('a double tap during the topic lookup generates one plan', (
      tester,
    ) async {
      final topics = _ControlledTopicRepository();
      final service = _FakePlannerService();
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: () async => [_algebra],
          topics: topics,
          plannerService: service,
        ),
      );
      await tester.pumpAndSettle();

      final numberFields = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.number,
      );
      await tester.enterText(numberFields.at(0), '30');
      await tester.enterText(numberFields.at(1), '2');
      await tester.ensureVisible(find.text('Generate Plan'));
      await tester.tap(find.text('Generate Plan'));
      await tester.pump(const Duration(milliseconds: 100));

      // The topic read is still pending: the button is already disabled, and
      // a second tap must not start another generation.
      final button = find.byType(FilledButton);
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.tap(button);
      await tester.pump();

      topics.topicsResult.complete(
        Result.success([
          Topic(
            id: 't1',
            subjectId: 's',
            title: 'Linear equations',
            description: '',
            syllabusText: '',
          ),
        ]),
      );
      await _confirmFeasibilityDialogIfShown(tester);
      await tester.pumpAndSettle();

      // One topic lookup, one generation, one saved plan.
      expect(topics.getBySubjectCalls, 1);
      expect(service.generateCalls, 1);
      // The guard is released when the run finishes.
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    });
  });

  group('StudyPlanTab - keep-alive', () {
    testWidgets('form input survives a tab round-trip', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 900);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildTabbedApp(const StudyPlanTab()));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).last, 'My saved plan');
      expect(find.text('My saved plan'), findsOneWidget);

      final controller = DefaultTabController.of(
        tester.element(find.byType(TabBarView)),
      );
      controller.animateTo(1);
      await tester.pumpAndSettle();
      expect(find.text('Other tab'), findsOneWidget);

      controller.animateTo(0);
      await tester.pumpAndSettle();

      // Without AutomaticKeepAliveClientMixin the offscreen page is
      // disposed and the form comes back empty.
      expect(find.text('My saved plan'), findsOneWidget);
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

    testWidgets(
      'a failed topic read shows an error with retry, not no-topics',
      (tester) async {
        final topics = _ScriptedTopicRepository([
          Result.failure('hive read interrupted'),
        ]);
        await tester.pumpWidget(
          buildApp(
            const StudyPlanTab(),
            subjects: () async => [_algebra],
            topics: topics,
          ),
        );
        await tester.pumpAndSettle();

        await fillFormAndGenerate(tester);

        expect(find.text('Failed to load topics'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        // A failed read must never be presented as an empty subject.
        expect(find.textContaining('has no topics'), findsNothing);
        expect(find.text('Add Topic'), findsNothing);
      },
    );

    testWidgets('a successful empty read still shows the no-topics flow', (
      tester,
    ) async {
      final topics = _ScriptedTopicRepository([Result.success(<Topic>[])]);
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: () async => [_algebra],
          topics: topics,
        ),
      );
      await tester.pumpAndSettle();

      await fillFormAndGenerate(tester);

      expect(find.textContaining('Algebra has no topics'), findsOneWidget);
      expect(find.text('Add Topic'), findsOneWidget);
      expect(find.text('Failed to load topics'), findsNothing);
    });

    testWidgets('retry after a failed read re-reads topics and generates', (
      tester,
    ) async {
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
          subjects: () async => [_algebra],
          topics: topics,
          plannerService: planner,
        ),
      );
      await tester.pumpAndSettle();

      await fillFormAndGenerate(tester);
      expect(find.text('Failed to load topics'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await _confirmFeasibilityDialogIfShown(tester);
      await tester.pumpAndSettle();

      expect(topics.calls, 2);
      expect(planner.generateCalls, 1);
      expect(find.text('Failed to load topics'), findsNothing);
    });
    testWidgets('a failed plan load shows a retryable error', (tester) async {
      final service = _RecoveringPlannerService();
      await tester.pumpWidget(
        buildApp(const StudyPlanTab(), plannerService: service),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(StudyPlanTab)),
      );

      await container.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();
      expect(find.text('Could not load the planner.'), findsOneWidget);

      service.failLoadPlan = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Could not load the planner.'), findsNothing);
      expect(service.loadCalls, 2);
    });
  });

  group('StudyPlanTab - multi syllabus validation', () {
    testWidgets('one invalid row blocks generation and marks that row', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 2400);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        buildApp(const StudyPlanTab(), subjects: () async => [_algebra]),
      );
      await tester.pumpAndSettle();

      // Switch to the multi-subject form and add two rows.
      await tester.tap(find.text('Several subjects'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Course/Subject'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Course/Subject'));
      await tester.pumpAndSettle();

      final numberFields = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.number,
      );
      expect(numberFields, findsNWidgets(4));

      // Row 1 is fully valid.
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Algebra').last);
      await tester.pumpAndSettle();
      await tester.enterText(numberFields.at(0), '30');
      await tester.enterText(numberFields.at(1), '2');

      // Row 2 has a subject and days but an invalid hours value.
      await tester.tap(find.byType(DropdownButtonFormField<String>).at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Algebra').last);
      await tester.pumpAndSettle();
      await tester.enterText(numberFields.at(2), '15');
      await tester.enterText(numberFields.at(3), '0');
      await tester.pump();

      await tester.tap(find.text('Generate Plan'));
      await tester.pump();

      // Generation is blocked instead of silently dropping the bad row...
      expect(find.text('Please fill in all fields correctly'), findsOneWidget);
      // ...and the offending row is marked while the valid row is not.
      expect(find.text('Enter 1 to 24 hours'), findsOneWidget);
      expect(find.text('Enter at least one day'), findsNothing);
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
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: () async => [_algebra],
          topics: _ManyTopicList(),
          plannerService: planner,
        ),
      );
      await tester.pumpAndSettle();

      await fillForm(tester);
      final generate = find.widgetWithText(FilledButton, 'Generate Plan');
      await tester.ensureVisible(generate);
      await tester.tap(generate);
      await _pumpForFeasibilityDialog(tester);

      expect(find.text('Check your plan'), findsOneWidget);
      expect(find.textContaining('too ambitious'), findsOneWidget);
      expect(
        planner.generatePlanCallCount,
        0,
        reason: 'nothing is generated while the warning is open',
      );
    });

    testWidgets('cancelling the warning does not generate a plan', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1200);
      addTearDown(tester.view.reset);
      final planner = _FakePlannerService();
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: () async => [_algebra],
          topics: _ManyTopicList(),
          plannerService: planner,
        ),
      );
      await tester.pumpAndSettle();

      await fillForm(tester);
      final generate = find.widgetWithText(FilledButton, 'Generate Plan');
      await tester.ensureVisible(generate);
      await tester.tap(generate);
      await _pumpForFeasibilityDialog(tester);

      await tester.tap(find.text('Let me adjust'));
      await tester.pumpAndSettle();

      expect(find.text('Check your plan'), findsNothing);
      expect(planner.generatePlanCallCount, 0);
    });

    testWidgets('confirming the warning generates the plan anyway', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1200);
      addTearDown(tester.view.reset);
      final planner = _FakePlannerService();
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: () async => [_algebra],
          topics: _ManyTopicList(),
          plannerService: planner,
        ),
      );
      await tester.pumpAndSettle();

      await fillForm(tester);
      final generate = find.widgetWithText(FilledButton, 'Generate Plan');
      await tester.ensureVisible(generate);
      await tester.tap(generate);
      await _pumpForFeasibilityDialog(tester);

      await tester.tap(find.text('Generate anyway'));
      await tester.pumpAndSettle();

      expect(planner.generatePlanCallCount, 1);
    });
  });

  group('StudyPlanTab - locale switch', () {
    testWidgets('a failed subject lookup can be retried', (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: () async {
            if (++calls == 1) throw Exception('connection interrupted');
            return <Subject>[];
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Failed to load subjects'), findsOneWidget);
      expect(find.textContaining('connection interrupted'), findsNothing);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(calls, 2);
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
              subjectListProvider.overrideWith(
                (ref) async => throw Exception('subjects unavailable'),
              ),
              studentAvailabilityRepositoryProvider.overrideWithValue(
                _FakeAvailabilityRepository(),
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

  group('StudyPlanTab - subject load states', () {
    testWidgets('pending subjects show a loading hint, not the empty card', (
      tester,
    ) async {
      final pending = Completer<List<Subject>>();
      await tester.pumpWidget(
        buildApp(const StudyPlanTab(), subjects: () => pending.future),
      );
      await tester.pump();

      expect(find.text('Loading subjects...'), findsOneWidget);
      expect(find.text('No subjects yet'), findsNothing);
      expect(find.text('Create Subject'), findsNothing);

      pending.complete([]);
      await tester.pumpAndSettle();
      expect(find.text('No subjects yet'), findsOneWidget);
    });

    testWidgets('subject load failure shows only the retry surface', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: () async => throw Exception('offline'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Failed to load subjects'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No subjects yet'), findsNothing);
      expect(find.text('Create Subject'), findsNothing);
    });

    testWidgets('subjects are single-sourced from the shared provider', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: () async => [_algebra, _biology],
        ),
      );
      await tester.pumpAndSettle();

      // Effective selection defaults to the first loaded subject.
      expect(find.text('Algebra'), findsOneWidget);

      await tester.tap(find.text('Algebra'));
      await tester.pumpAndSettle();
      expect(find.text('Biology'), findsOneWidget);

      await tester.tap(find.text('Biology').last);
      await tester.pumpAndSettle();
      expect(find.text('Biology'), findsOneWidget);
      expect(find.text('Algebra'), findsNothing);
    });

    testWidgets('multi-syllabus rows receive the same provider list', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildApp(
          const StudyPlanTab(),
          subjects: () async => [_algebra, _biology],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Several subjects'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Course/Subject'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Biology'), findsOneWidget);
    });
  });
}
