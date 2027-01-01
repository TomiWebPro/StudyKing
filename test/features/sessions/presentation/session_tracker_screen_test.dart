import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart' show Box;
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/mastery_improvement_metric_model.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import 'package:studyking/features/planner/providers/plan_repository_provider.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show planOrchestratorProvider, settingsProvider, SettingsController;
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show
        instrumentationServiceProvider,
        masteryImprovementTrackerProvider,
        studentIdServiceProvider;
import 'package:studyking/core/services/instrumentation_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider;
import 'package:studyking/features/sessions/presentation/session_tracker_screen.dart';
import 'package:studyking/features/sessions/presentation/widgets/session_analytics.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/locale_switch_harness.dart';
import '../../../helpers/navigator_observer_helper.dart';

class _FixedClock implements Clock {
  _FixedClock(this.fixed);

  final DateTime fixed;

  @override
  DateTime now() => fixed;
}

class _FakeSessionRepository extends SessionRepository {
  _FakeSessionRepository({
    List<Session>? seed,
    super.clock,
    this.throwOnSave = false,
    this.failOnSave = false,
    this.throwOnGetAll = false,
    this.failOnGetAll = false,
  }) : sessions = List<Session>.from(seed ?? []);

  final List<Session> sessions;
  final bool throwOnSave;
  final bool failOnSave;
  final bool throwOnGetAll;
  bool failOnGetAll;

  @override
  Future<Result<List<Session>>> getAll() async {
    if (throwOnGetAll) throw Exception('load failed');
    if (failOnGetAll) return Result.failure('load failed');
    return Result.success(List<Session>.from(sessions));
  }

  @override
  Future<Result<void>> save(String key, Session session) async {
    if (throwOnSave) {
      throw Exception('save failed');
    }
    // Mirrors the real Repository.save, which catches Hive errors
    // internally and returns Result.failure instead of throwing.
    if (failOnSave) {
      return Result.failure('Hive write failed');
    }
    sessions.removeWhere((s) => s.id == session.id);
    sessions.add(session);
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    sessions.removeWhere((s) => s.id == key);
    return Result.success(null);
  }
}

/// Hand-written fake whose [save] future only completes when the test
/// releases [saveGate], so a test can tap End twice while the session
/// write is still in flight.
class _GatedSaveSessionRepository extends _FakeSessionRepository {
  int saveCalls = 0;
  Completer<void>? saveGate;

  @override
  Future<Result<void>> save(String key, Session session) async {
    saveCalls++;
    final gate = saveGate;
    if (gate != null) await gate.future;
    return super.save(key, session);
  }
}

/// Lets the initial screen load read sessions, then fails the streak
/// read that [SessionRepository.getConsecutiveStudyDays] performs.
class _FailSecondGetAllSessionRepository extends _FakeSessionRepository {
  int getAllCalls = 0;

  @override
  Future<Result<List<Session>>> getAll() async {
    getAllCalls++;
    if (getAllCalls > 1) return Result.failure('streak read failed');
    return super.getAll();
  }
}

class _FakeSubjectRepository extends SubjectRepository {
  _FakeSubjectRepository({List<Subject>? subjects}) : _subjects = subjects ?? [];

  final List<Subject> _subjects;

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success(List<Subject>.from(_subjects));
  @override
  Future<Result<void>> save(String key, Subject subject) async {
    _subjects.add(subject);
    return Result.success(null);
  }

  @override
  Future<Result<Subject?>> get(String id) async =>
      Result.success(_subjects.where((s) => s.id == id).firstOrNull);

  @override
  Future<Result<void>> delete(String id) async {
    _subjects.removeWhere((s) => s.id == id);
    return Result.success(null);
  }

  Future<Result<void>> clearAll() async {
    _subjects.clear();
    return Result.success(null);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);
}

/// Reports the first [failures] reads as Result.failure (box error), then
/// succeeds with [subjectsAfterRetry] - the real repository never throws for
/// box errors, it returns a failed Result (#1664).
class _FailingSubjectRepository extends SubjectRepository {
  int failures = 1;
  static final List<Subject> subjectsAfterRetry = [Subject(id: 's1', name: 'Math')];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Subject>>> getAll() async {
    if (failures > 0) {
      failures--;
      return Result.failure('subjects box unavailable');
    }
    return Result.success(List<Subject>.from(subjectsAfterRetry));
  }
}

class _FakeStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('test-student');

  @override
  Future<Result<void>> init() async => Result.success(null);
}

/// In-memory Hive box for the mastery-improvement tracker: records every
/// persisted metric without needing Hive adapters or disk I/O.
class _RecordingBox implements Box<dynamic> {
  final List<dynamic> added = [];

  @override
  Iterable<dynamic> get values => added;

  @override
  Future<int> add(dynamic value) async {
    added.add(value);
    return added.length - 1;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Mastery repository whose accuracy changes between reads, simulating a
/// student whose accuracy changed while practising between two sessions.
class _ChangingAccuracyMasteryRepository extends MasteryGraphRepository {
  int calls = 0;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<MasteryState>> getMasteryState(String studentId, String topicId,
      {String? subjectId}) async {
    calls++;
    final accuracy = calls == 1 ? 0.5 : 0.8;
    final state = MasteryState.initial(studentId: studentId, topicId: topicId)
        .copyWith(accuracy: accuracy, readinessScore: accuracy);
    return Result.success(state);
  }
}

/// Mastery service exposing one weak topic, so the end-of-session path has
/// something to instrument. Optional errors let a test force the failure
/// Results the completion path must log instead of dropping (#1662).
class _FakeMasteryGraphService extends MasteryGraphService {
  _FakeMasteryGraphService({this.initError, this.weakTopicsError});

  final String? initError;
  final String? weakTopicsError;

  @override
  Future<Result<void>> init() async =>
      initError == null ? Result.success(null) : Result.failure(initError!);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId,
      {String? subjectId}) async {
    if (weakTopicsError != null) return Result.failure(weakTopicsError!);
    return Result.success([
      MasteryState.initial(studentId: studentId, topicId: 'topic1'),
    ]);
  }
}

/// In-memory plan storage: the tracker's end-of-session adherence block
/// reads it, so a widget test never opens the real Hive box. Optional
/// errors force the failure Results the completion path must log (#1662).
class _FakePlanRepository extends PlanRepository {
  _FakePlanRepository({this.initError, this.loadError});

  final String? initError;
  final String? loadError;

  @override
  Future<Result<void>> init() async =>
      initError == null ? Result.success(null) : Result.failure(initError!);

  @override
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async =>
      loadError == null ? Result.success(null) : Result.failure(loadError!);
}

/// Plan storage that reports a plan with one daily plan for today, so the
/// completion path's adherence bookkeeping runs.
class _TodayPlanRepository extends _FakePlanRepository {
  _TodayPlanRepository({required this.dailyPlan});

  final DailyPlan dailyPlan;

  @override
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async {
    return Result.success(PersonalLearningPlan(
      studentId: studentId,
      generatedAt: DateTime.now(),
      dailyPlans: [dailyPlan],
      summary: PlanSummary(
        totalQuestions: dailyPlan.targetQuestions,
        totalMinutes: dailyPlan.targetMinutes,
        newTopics: 1,
        reviewTopics: 0,
        estimatedCoverage: 0.5,
        focusAreas: const [],
      ),
      recommendations: const [],
    ));
  }
}

/// Student id service whose read fails (box error): the tracker must
/// surface this instead of persisting the session under an empty id.
class _FailingStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.failure('student id box unavailable');

  @override
  Future<Result<void>> init() async => Result.success(null);
}

/// In-memory adherence store mirroring Hive `put`/`delete` semantics, so
/// the canonical day-merge path (read today's rows, delete superseded,
/// upsert the merged row) can run without Hive.
class _RecordingAdherenceRepository extends PlanAdherenceRepository {
  final Map<String, PlanAdherenceModel> rows = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(PlanAdherenceModel model) async {
    rows[model.id] = model;
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    rows.remove(key);
    return Result.success(null);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getByStudent(String studentId) async {
    final matching = rows.values.where((m) => m.studentId == studentId).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return Result.success(matching);
  }
}

/// Records the mastery bookkeeping reads so a test can prove the path ran.
class _RecordingMasteryGraphService extends MasteryGraphService {
  int weakTopicReads = 0;
  final List<String> studentIds = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId,
      {String? subjectId}) async {
    weakTopicReads++;
    studentIds.add(studentId);
    return Result.success([
      MasteryState.initial(studentId: studentId, topicId: 'topic1'),
    ]);
  }
}

/// Instrumentation fake for the post-session tracking (#1662): records the
/// adherence/mastery writes without touching Hive.
class _FakeInstrumentationService extends InstrumentationService {
  final List<String> adherenceRecords = [];
  final List<String> trackedMastery = [];

  @override
  Future<void> init() async {}

  @override
  Future<Result<void>> recordPlanAdherence({
    required String studentId,
    required int plannedQuestions,
    required int actualQuestions,
    required int plannedMinutes,
    required int actualMinutes,
    DateTime? date,
  }) async {
    adherenceRecords.add(
        '$studentId:$plannedQuestions:$actualQuestions:$plannedMinutes:$actualMinutes');
    return Result.success(null);
  }

  @override
  Future<Result<void>> trackMasteryImprovement(
      String studentId, String topicId) async {
    trackedMastery.add('$studentId/$topicId');
    return Result.success(null);
  }
}

class _FakeSettingsRepository extends SettingsRepository {
  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(SettingsBox());

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async => Result.success(null);

  @override
  Future<Result<SettingsBox>> updateStats({int? sessionCount, int? studyTimeMs, int? questions}) async =>
      Result.success(SettingsBox());

  @override
  Future<Result<void>> saveApiKey({required String service, required String key}) async =>
      Result.success(null);
}

/// Plan orchestrator over in-memory fakes.
///
/// The real one opens the encrypted Hive boxes on first use, and that open
/// never completes in a widget test (no plugin bindings), which would leave
/// the shared adherence write queue stuck for every later test in this file.
PlanAdherenceOrchestrator _fakePlanOrchestrator({
  PlanRepository? planRepository,
  PlanAdherenceRepository? adherenceRepository,
}) {
  final planRepo = planRepository ?? _FakePlanRepository();
  final adherenceRepo = adherenceRepository ?? _RecordingAdherenceRepository();
  return PlanAdherenceOrchestrator(
    planRepository: planRepo,
    adherenceRepository: adherenceRepo,
    planService: PersonalLearningPlanService(
      planRepository: planRepo,
      adherenceRepository: adherenceRepo,
    ),
  );
}

Widget _buildTestApp(
  _FakeSessionRepository repository, {
  TestNavigatorObserver? navigatorObserver,
  SubjectRepository? subjectRepository,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => SettingsController(_FakeSettingsRepository())),
      subjectRepositoryProvider.overrideWithValue(subjectRepository ?? _FakeSubjectRepository()),
      studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
      planRepositoryProvider.overrideWithValue(_FakePlanRepository()),
      planOrchestratorProvider.overrideWith((ref) => _fakePlanOrchestrator()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: SessionTrackerScreen(sessionRepository: repository, fixedStudentId: 'test-student'),
      routes: {
        '/session-history': (_) => const Scaffold(body: Center(child: Text('Session History'))),
      },
    ),
  );
}

/// Drives a background/return cycle through the binding so the tracker's
/// [WidgetsBindingObserver] receives [didChangeAppLifecycleState]. The full
/// valid transition sequence is dispatched directly (rather than via a
/// platform message) so the timers it creates stay inside the fake-async
/// zone and a leaked one fails the test at teardown.
void _backgroundAndReturn(WidgetTester tester) {
  for (final state in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    // ignore: invalid_use_of_protected_member
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void main() {
  group('SessionTrackerScreen', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('shows loading indicator initially', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('renders empty state after repository load', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Study Session Tracker'), findsOneWidget);
      expect(find.text('No Active Session'), findsOneWidget);
      expect(find.text('Tap start to begin tracking'), findsOneWidget);
      expect(find.text('No sessions yet'), findsOneWidget);
    });

    testWidgets('read failure (Result.failure) shows error/retry, not empty history (#1013)', (tester) async {
      final repo = _FakeSessionRepository(failOnGetAll: true);
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // getAll() reports failures as a Result, not a throw: the tracker
      // must show its error/retry state instead of an empty history
      // with a 0 streak.
      expect(find.text('An error occurred. Please try again.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
      expect(find.text('No sessions yet'), findsNothing);
      expect(find.text('No Active Session'), findsNothing);

      repo.failOnGetAll = false;
      await tester.tap(find.widgetWithText(FilledButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(find.text('An error occurred. Please try again.'), findsNothing);
      expect(find.text('No sessions yet'), findsOneWidget);
    });

    testWidgets('streak read failure shows error/retry, not a 0-day streak '
        '(architect-marker: failure-as-empty)', (tester) async {
      final repo = _FailSecondGetAllSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // The initial session load succeeded; only the streak read failed.
      // It must surface the retry state instead of rendering streak 0.
      expect(find.text('An error occurred. Please try again.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
    });

    testWidgets('failed subject read shows retry message instead of hiding the picker (#1664)', (tester) async {
      final repo = _FakeSessionRepository();
      final subjectRepo = _FailingSubjectRepository();
      await tester.pumpWidget(_buildTestApp(repo, subjectRepository: subjectRepo));
      await tester.pumpAndSettle();

      // SubjectRepository.getAll reports box errors as Result.failure,
      // not a throw: the retry snackbar must appear for that path too.
      expect(find.text('Failed to load subjects'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // Retrying after the transient failure brings the picker back.
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Failed to load subjects'), findsNothing);
      expect(find.text('Math'), findsOneWidget);
    });

    testWidgets(
      'duplicate subject ids do not trip the dropdown value assertion (#209)',
      (tester) async {
        final repo = _FakeSessionRepository();
        final subjectRepo = _FakeSubjectRepository(
          subjects: [
            Subject(id: 'dup', name: 'Math'),
            Subject(id: 'dup', name: 'Math duplicate'),
          ],
        );

        await tester.pumpWidget(
          _buildTestApp(repo, subjectRepository: subjectRepo),
        );
        await tester.pumpAndSettle();

        // The screen auto-selects the first subject id. With two subjects
        // sharing that id the raw items list had two entries matching the
        // selected value, which trips DropdownButton's "exactly one item
        // with this value" assertion; safeDropdown de-duplicates them.
        expect(tester.takeException(), isNull);
        final dropdown = tester.widget<DropdownButton<String>>(
          find.byType(DropdownButton<String>),
        );
        expect(dropdown.value, 'dup');
        expect(dropdown.items, hasLength(1));
      },
    );

    testWidgets('loads sessions and shows recent entries', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'a',
          studentId: 'test-student',
          subjectId: 'math',
          startTime: now.subtract(const Duration(hours: 2)),
          actualDurationMs: 1800000,
        ),
        Session(
          id: 'b',
          studentId: 'test-student',
          subjectId: 'science',
          startTime: now.subtract(const Duration(hours: 1)),
          actualDurationMs: 3600000,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('2 of 2'), findsOneWidget);
      expect(find.text('Session 1'), findsOneWidget);
      expect(find.text('Session 2'), findsOneWidget);
    });

    testWidgets('renders analytics and actions in default state', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('0s'), findsOneWidget);
      expect(find.text('0 days'), findsOneWidget);
      expect(find.text('Recent Sessions'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
      expect(find.text('Start your first session!'), findsOneWidget);
      expect(find.byIcon(Icons.timer_off), findsOneWidget);
      expect(find.byIcon(Icons.access_time), findsOneWidget);
    });

    testWidgets('start button begins tracking session', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      expect(find.text('Current Session'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'End'), findsOneWidget);
    });

    testWidgets('tracked elapsed label is readable but not a live region (#3349)', (tester) async {
      final handle = tester.ensureSemantics();

      List<String> liveLabels() {
        final labels = <String>[];
        void visit(SemanticsNode node) {
          if (node.flagsCollection.isLiveRegion) labels.add(node.label);
          node.visitChildren((child) {
            visit(child);
            return true;
          });
        }
        visit(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
        return labels;
      }

      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      final initialLive = liveLabels();
      final elapsedFinder = find.bySemanticsLabel(RegExp('Current Session: '));
      expect(elapsedFinder, findsOneWidget);
      expect(tester.getSemantics(elapsedFinder).flagsCollection.isLiveRegion, isFalse);
      final before = tester.getSemantics(elapsedFinder).label;

      // Real time has to pass: the elapsed seconds come from DateTime.now(),
      // not from the fake tick count.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1200)));
      await tester.pump(const Duration(seconds: 1));

      final after = tester.getSemantics(find.bySemanticsLabel(RegExp('Current Session: ')));
      expect(after.label, isNot(before), reason: 'the visible elapsed value still updates');
      expect(after.label, isNot(contains('\n')), reason: 'the elapsed value is read once, not duplicated');
      expect(after.flagsCollection.isLiveRegion, isFalse);
      expect(liveLabels(), initialLive, reason: 'no per-tick live-region announcement');

      handle.dispose();
    });

    testWidgets('end button shows session complete dialog', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();

      expect(find.text('Session Complete'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Questions Answered'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Correct Answers'), findsOneWidget);
    });

    testWidgets('start and end session saves entered stats', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));

      expect(find.text('Current Session'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'End'), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();

      expect(find.text('Session Complete'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Questions Answered'), '12');
      await tester.enterText(find.widgetWithText(TextField, 'Correct Answers'), '9');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.sessions.length, 1);
      expect(repo.sessions.single.questionsAnswered, 12);
      expect(repo.sessions.single.correctAnswers, 9);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(SessionAnalyticsWidget), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
    });

    testWidgets('shows snackbar when save fails', (tester) async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        final repo = _FakeSessionRepository(throwOnSave: true);
        await tester.pumpWidget(_buildTestApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
        await tester.pump();
        await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Failed to save session'), findsOneWidget);
        expect(
          logs.where((l) =>
              l.contains('[W]') && l.contains('Failed to save manual session')),
          isNotEmpty,
        );
      } finally {
        debugPrint = original;
      }
    });

    testWidgets('shows snackbar when save returns failure result',
        (tester) async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        final repo = _FakeSessionRepository(failOnSave: true);
        await tester.pumpWidget(_buildTestApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
        await tester.pump();

        await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
        await tester.pumpAndSettle();

        await tester.enterText(
            find.widgetWithText(TextField, 'Questions Answered'), '5');
        await tester.enterText(
            find.widgetWithText(TextField, 'Correct Answers'), '2');
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        // Repository.save reports write failures as Result.failure (it
        // does not throw), so the error SnackBar must be driven by the
        // checked save result — not by the unreachable catch block.
        expect(find.textContaining('Failed to save session'), findsOneWidget);
        expect(find.textContaining('Hive write failed'), findsOneWidget);
        expect(
          logs.where((l) =>
              l.contains('[W]') && l.contains('Failed to save manual session')),
          isNotEmpty,
        );
        // The failed session must not be counted as persisted.
        expect(repo.sessions, isEmpty);
      } finally {
        debugPrint = original;
      }
    });

    testWidgets('view all navigates to history screen', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => SettingsController(_FakeSettingsRepository())),
          subjectRepositoryProvider.overrideWithValue(_FakeSubjectRepository()),
          studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: SessionTrackerScreen(sessionRepository: repo, fixedStudentId: 'test-student'),
          routes: {
            '/session-history': (_) => const Scaffold(body: Center(child: Text('Session History'))),
          },
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'View All'));
      await tester.pumpAndSettle();

      expect(find.text('Session History'), findsOneWidget);
    });

    testWidgets('navigator pushes session history on view all tap', (tester) async {
      final observer = TestNavigatorObserver();
      final repo = _FakeSessionRepository();

      await tester.pumpWidget(_buildTestApp(repo, navigatorObserver: observer));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'View All'));
      await tester.pumpAndSettle();

      expect(
        observer.pushedRoutes.any((r) => r.settings.name == '/session-history'),
        isTrue,
      );
    });

    testWidgets('navigator pops history on system back', (tester) async {
      final observer = TestNavigatorObserver();
      final repo = _FakeSessionRepository();

      await tester.pumpWidget(_buildTestApp(repo, navigatorObserver: observer));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'View All'));
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(observer.poppedRoutes, hasLength(1));
    });

    testWidgets('reloads sessions when returning from history (#1205)',
        (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'a', studentId: 'test-student', subjectId: 'math',
          startTime: now.subtract(const Duration(hours: 2)),
          actualDurationMs: 600000,
        ),
        Session(
          id: 'b', studentId: 'test-student', subjectId: 'science',
          startTime: now.subtract(const Duration(hours: 1)),
          actualDurationMs: 600000,
        ),
      ]);
      final observer = TestNavigatorObserver();

      await tester.pumpWidget(_buildTestApp(repo, navigatorObserver: observer));
      await tester.pumpAndSettle();
      expect(find.text('2 of 2'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'View All'));
      await tester.pumpAndSettle();
      expect(
        observer.pushedRoutes.any((r) => r.settings.name == '/session-history'),
        isTrue,
      );

      // A session deleted in history is gone from the repository on return.
      repo.sessions.removeWhere((s) => s.id == 'a');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // The tracker used to keep the stale rows until it was re-entered.
      expect(find.text('1 of 1'), findsOneWidget);
      expect(find.text('2 of 2'), findsNothing);
    });
  });

  group('SessionTrackerScreen - Streak calculation', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('calculates streak for consecutive days', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'a', studentId: 'test-student', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
        ),
        Session(
          id: 'b', studentId: 'test-student', subjectId: 'science',
          startTime: now.subtract(const Duration(days: 1)), actualDurationMs: 600000,
        ),
        Session(
          id: 'c', studentId: 'test-student', subjectId: 'math',
          startTime: now.subtract(const Duration(days: 2)), actualDurationMs: 600000,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('3 days'), findsOneWidget);
    });

    testWidgets('calculates streak of 1 when only today has sessions', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'a', studentId: 'test-student', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('1 day'), findsOneWidget);
    });

    testWidgets('calculates streak of 0 when no sessions exist', (tester) async {
      final repo = _FakeSessionRepository();

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('0 days'), findsOneWidget);
    });

    testWidgets('breaks streak when a day is skipped', (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'a', studentId: 'test-student', subjectId: 'math',
          startTime: now, actualDurationMs: 600000,
        ),
        Session(
          id: 'b', studentId: 'test-student', subjectId: 'science',
          startTime: now.subtract(const Duration(days: 2)), actualDurationMs: 600000,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('1 day'), findsOneWidget);
    });

    testWidgets('planned zero-duration session does not extend the streak',
        (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 10);
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'today', studentId: 'test-student', subjectId: 'math',
          startTime: today, actualDurationMs: 600000, completed: true,
          status: SessionStatus.completed,
        ),
        // Planned/booked lesson: not completed, zero duration.
        Session(
          id: 'yesterday-planned', studentId: 'test-student', subjectId: 'math',
          startTime: DateTime(today.year, today.month, today.day - 1, 10),
          actualDurationMs: 0, completed: false,
          status: SessionStatus.planned,
        ),
        Session(
          id: 'two-days-ago', studentId: 'test-student', subjectId: 'science',
          startTime: DateTime(today.year, today.month, today.day - 2, 10),
          actualDurationMs: 600000, completed: true,
          status: SessionStatus.completed,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('1 day'), findsOneWidget);
    });

    testWidgets('only a planned session today preserves yesterday\'s '
        'streak (#351 canonical today-or-yesterday anchor)',
        (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 10);
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'today-planned', studentId: 'test-student', subjectId: 'math',
          startTime: today, actualDurationMs: 0, completed: false,
          status: SessionStatus.planned,
        ),
        Session(
          id: 'yesterday', studentId: 'test-student', subjectId: 'science',
          startTime: DateTime(today.year, today.month, today.day - 1, 10),
          actualDurationMs: 600000, completed: true,
          status: SessionStatus.completed,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // The planned lesson today is not study, but yesterday's real
      // session still anchors a live 1-day streak under the grace rule.
      expect(find.text('1 day'), findsOneWidget);
    });

    testWidgets('streak survives the DST spring-forward transition',
        (tester) async {
      // 2026-03-29 is the EU spring-forward day (23h long in
      // DST-observing zones). A 24h-subtraction streak anchored at
      // 00:30 on 2026-03-30 lands on the evening of 2026-03-28 and
      // skips the transition day; calendar-day stepping counts all
      // three days. The repository clock is pinned so the case is
      // deterministic in any host timezone.
      final repo = _FakeSessionRepository(
        clock: _FixedClock(DateTime(2026, 3, 30, 0, 30)),
        seed: [
          Session(
            id: 'd-2', studentId: 'test-student', subjectId: 'math',
            startTime: DateTime(2026, 3, 28, 10), actualDurationMs: 600000,
            completed: true, status: SessionStatus.completed,
          ),
          Session(
            id: 'transition', studentId: 'test-student', subjectId: 'math',
            startTime: DateTime(2026, 3, 29, 10), actualDurationMs: 600000,
            completed: true, status: SessionStatus.completed,
          ),
          Session(
            id: 'today', studentId: 'test-student', subjectId: 'science',
            startTime: DateTime(2026, 3, 30, 0, 15), actualDurationMs: 600000,
            completed: true, status: SessionStatus.completed,
          ),
        ],
      );

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('3 days'), findsOneWidget);
    });
  });

  group('SessionTrackerScreen - End session skip', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('skip creates session with zero stats', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'Skip'));
      await tester.pumpAndSettle();

      expect(repo.sessions.length, 1);
      expect(repo.sessions.single.questionsAnswered, 0);
      expect(repo.sessions.single.correctAnswers, 0);
      // #759: a finished manual session must not persist with the model
      // defaults (planned / incomplete).
      expect(repo.sessions.single.completed, isTrue);
      expect(repo.sessions.single.status, SessionStatus.completed);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
    });
  });

  group('SessionTrackerScreen - Shared instrumentation (#2448)', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets(
        'two ended sessions with changed accuracy persist one improvement metric',
        (tester) async {
      final repo = _FakeSessionRepository();
      final recordingBox = _RecordingBox();
      final tracker = MasteryImprovementTracker(box: recordingBox);

      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => SettingsController(_FakeSettingsRepository())),
          subjectRepositoryProvider.overrideWithValue(_FakeSubjectRepository()),
          studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
          planRepositoryProvider.overrideWithValue(_FakePlanRepository()),
          planOrchestratorProvider.overrideWith((ref) => _fakePlanOrchestrator()),
          masteryImprovementTrackerProvider.overrideWithValue(tracker),
          masteryGraphServiceProvider.overrideWithValue(_FakeMasteryGraphService()),
          instrumentationServiceProvider.overrideWith((ref) => InstrumentationService(
                repository: _ChangingAccuracyMasteryRepository(),
                improvementTracker: ref.watch(masteryImprovementTrackerProvider),
              )),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SessionTrackerScreen(
            sessionRepository: repo,
            fixedStudentId: 'test-student',
          ),
        ),
      ));
      await tester.pumpAndSettle();

      Future<void> endSession() async {
        await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
        await tester.pump();
        expect(find.widgetWithText(ElevatedButton, 'End'), findsOneWidget,
            reason: 'session must be tracking before End is tapped');
        await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
        await tester.pumpAndSettle();
        expect(find.text('Session Complete'), findsOneWidget,
            reason: 'End must open the session complete dialog');
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
      }

      await endSession();
      expect(recordingBox.added, isEmpty,
          reason: 'the first state is only remembered, not persisted');

      await endSession();
      expect(recordingBox.added, hasLength(1),
          reason: 'the second session must compare against the shared tracker state');
      expect(
        (recordingBox.added.single as MasteryImprovementMetric).studentId,
        'test-student',
      );
    });
  });

  group('SessionTrackerScreen - Analytics subject breakdown (#1890)', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('shows subject names for the per-subject study time',
        (tester) async {
      final now = DateTime.now();
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'a',
          studentId: 'test-student',
          subjectId: 'math',
          startTime: now,
          actualDurationMs: 1200000,
          completed: true,
          status: SessionStatus.completed,
        ),
      ]);
      final subjects = _FakeSubjectRepository(subjects: [
        Subject(id: 'math', name: 'Mathematics'),
      ]);

      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => SettingsController(_FakeSettingsRepository())),
          subjectRepositoryProvider.overrideWithValue(subjects),
          studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SessionTrackerScreen(
            sessionRepository: repo,
            fixedStudentId: 'test-student',
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Study Time by Subject'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SessionAnalyticsWidget),
          matching: find.text('Mathematics'),
        ),
        findsOneWidget,
      );
      expect(find.text('20m 0s'), findsAtLeastNWidgets(1));
    });
  });

  group('SessionTrackerScreen - Timer display', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('shows current session after start', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      expect(find.text('Current Session'), findsOneWidget);
      expect(find.text('No Active Session'), findsNothing);
    });
  });

  group('SessionTrackerScreen - Dispose', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('disposes without error', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pump();

      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    testWidgets('disposes without error while tracking session', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });

  group('SessionTrackerScreen - Session end with plan errors', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('end session does not crash when plan/mastery services unavailable', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.sessions.length, 1);
      await tester.pump();
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
    });
  });

  group('SessionTrackerScreen - Invalid dialog input', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('shows validation error for non-numeric input', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Questions Answered'), 'abc');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      // Only the in-progress placeholder persisted at Start (#2570); the
      // invalid dialog input finalized nothing.
      expect(repo.sessions, hasLength(1));
      expect(repo.sessions.single.status, SessionStatus.inProgress);
      expect(repo.sessions.single.completed, isFalse);
      expect(find.text('Session Complete'), findsOneWidget);
    });

    testWidgets('valid input saves session correctly', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Questions Answered'), '5');
      await tester.enterText(find.widgetWithText(TextField, 'Correct Answers'), '3');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.sessions.length, 1);
      expect(repo.sessions.single.questionsAnswered, 5);
      expect(repo.sessions.single.correctAnswers, 3);
      await tester.pump();
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
    });
  });

  group('Keyboard accessibility', () {
    testWidgets('renders FocusTraversalGroup for keyboard navigation', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(1));
    });

    testWidgets('all interactive elements are reachable', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'View All'), findsOneWidget);
      expect(find.byType(SessionAnalyticsWidget), findsOneWidget);
    });
  });

  group('SessionTrackerScreen - locale switch', () {
    testWidgets('error state text follows locale switch', (tester) async {
      final repo = _FakeSessionRepository(throwOnGetAll: true);
      final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
      await tester.pumpWidget(LocaleSwitchHarness(
        key: harnessKey,
        child: ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => SettingsController(_FakeSettingsRepository())),
            subjectRepositoryProvider.overrideWithValue(_FakeSubjectRepository()),
            studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
          ],
          child: SessionTrackerScreen(sessionRepository: repo, fixedStudentId: 'test-student'),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('An error occurred. Please try again.'), findsOneWidget);

      harnessKey.currentState!.switchLocale(const Locale('es'));
      await tester.pumpAndSettle();

      expect(find.text('Ocurrió un error. Intente de nuevo.'), findsOneWidget);
      expect(find.text('An error occurred. Please try again.'), findsNothing);
    });
  });

  group('SessionTrackerScreen - end session idempotency (#454)', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('double tap on End persists exactly one session', (tester) async {
      final repo = _GatedSaveSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();
      expect(find.text('Session Complete'), findsOneWidget);

      // Hold the save open: while it is in flight End is disabled.
      repo.saveGate = Completer<void>();
      await tester.enterText(
          find.widgetWithText(TextField, 'Questions Answered'), '5');
      await tester.enterText(
          find.widgetWithText(TextField, 'Correct Answers'), '2');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final endButton =
          tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'End'));
      expect(endButton.onPressed, isNull);

      // A second tap while saving does nothing: no new dialog, no new save.
      // (Call 1 is the Start placeholder, call 2 the gated final save.)
      await tester.tap(find.widgetWithText(ElevatedButton, 'End'),
          warnIfMissed: false);
      await tester.pump();
      expect(find.text('Session Complete'), findsNothing);
      expect(repo.saveCalls, 2);

      repo.saveGate!.complete();
      await tester.pumpAndSettle();

      expect(repo.saveCalls, 2);
      expect(repo.sessions, hasLength(1));
      expect(repo.sessions.single.questionsAnswered, 5);
      expect(repo.sessions.single.correctAnswers, 2);
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
    });

    testWidgets('dismissing the end dialog re-enables End without saving',
        (tester) async {
      final repo = _GatedSaveSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();
      expect(find.text('Session Complete'), findsOneWidget);

      // Dismiss via the modal barrier: nothing is persisted and End is
      // enabled again with tracking still active.
      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Session Complete'), findsNothing);
      // Only the Start placeholder (#2570) exists; dismissing saved nothing
      // final and tracking continues.
      expect(repo.sessions, hasLength(1));
      expect(repo.sessions.single.status, SessionStatus.inProgress);
      expect(repo.saveCalls, 1);
      expect(find.text('Current Session'), findsOneWidget);
      final endButton =
          tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'End'));
      expect(endButton.onPressed, isNotNull);

      // The re-enabled End still completes the session normally.
      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.sessions, hasLength(1));
      expect(find.widgetWithText(ElevatedButton, 'Start'), findsOneWidget);
    });
  });

  group('SessionTrackerScreen - Back during tracking (#1753)', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
    });

    Widget pushedApp(_FakeSessionRepository repository) {
      return ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => SettingsController(_FakeSettingsRepository())),
          subjectRepositoryProvider.overrideWithValue(_FakeSubjectRepository()),
          studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
          // The back-save path now runs the same completion routine as
          // End, which reads the plan for adherence and the mastery
          // services for bookkeeping: stub them so the widget test never
          // opens the real Hive boxes.
          planRepositoryProvider.overrideWithValue(_FakePlanRepository()),
          planOrchestratorProvider.overrideWith((ref) => _fakePlanOrchestrator()),
          masteryGraphServiceProvider.overrideWithValue(_FakeMasteryGraphService()),
          masteryImprovementTrackerProvider
              .overrideWithValue(MasteryImprovementTracker(box: _RecordingBox())),
          instrumentationServiceProvider.overrideWith((ref) => InstrumentationService(
                repository: _ChangingAccuracyMasteryRepository(),
                improvementTracker: ref.watch(masteryImprovementTrackerProvider),
              )),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SessionTrackerScreen(
                        sessionRepository: repository,
                        fixedStudentId: 'test-student',
                      ),
                    ),
                  ),
                  child: const Text('Open Tracker'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Future<void> openAndStart(WidgetTester tester, _FakeSessionRepository repo) async {
      await tester.pumpWidget(pushedApp(repo));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Tracker'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump(const Duration(seconds: 2));
    }

    testWidgets('back during tracking offers Stay and keeps timer running', (tester) async {
      final repo = _FakeSessionRepository();
      await openAndStart(tester, repo);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('Unsaved Changes'), findsOneWidget);
      expect(find.text('Save and Exit'), findsOneWidget);
      expect(find.text('Discard and Exit'), findsOneWidget);
      expect(find.text('Stay'), findsOneWidget);
      // Only the Start placeholder (#2570); nothing finalized yet.
      expect(repo.sessions, hasLength(1));
      expect(repo.sessions.single.status, SessionStatus.inProgress);

      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();

      // Stay leaves the route and the timer running; only the running
      // placeholder exists, still unfinalized.
      expect(find.text('Open Tracker'), findsNothing);
      expect(find.text('Current Session'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'End'), findsOneWidget);
      expect(repo.sessions, hasLength(1));
      expect(repo.sessions.single.status, SessionStatus.inProgress);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Current Session'), findsOneWidget);
    });

    testWidgets('save on back persists exactly one session matching elapsed', (tester) async {
      final repo = _FakeSessionRepository();
      await openAndStart(tester, repo);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save and Exit'));
      await tester.pumpAndSettle();

      expect(find.text('Open Tracker'), findsOneWidget);
      expect(repo.sessions, hasLength(1));
      final saved = repo.sessions.single;
      expect(saved.completed, isTrue);
      expect(saved.status, SessionStatus.completed);
      expect(saved.endTime, isNotNull);
      expect(saved.actualDurationMs, greaterThan(0));
      expect(
        saved.endTime!.difference(saved.startTime).inMilliseconds,
        saved.actualDurationMs,
      );
    });

    testWidgets('discard on back leaves repository unchanged', (tester) async {
      final repo = _FakeSessionRepository();
      await openAndStart(tester, repo);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard and Exit'));
      await tester.pumpAndSettle();

      expect(find.text('Open Tracker'), findsOneWidget);
      expect(repo.sessions, isEmpty);
    });
  });

  group('SessionTrackerScreen - one completion path (#1753)', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    Widget pushedApp(
      _FakeSessionRepository repository, {
      StudentIdService? studentIdService,
      PlanRepository? planRepository,
      PlanAdherenceRepository? adherenceRepository,
      MasteryGraphService? masteryGraphService,
      MasteryImprovementTracker? improvementTracker,
      InstrumentationService? instrumentationService,
      String? fixedStudentId = 'test-student',
    }) {
      return ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => SettingsController(_FakeSettingsRepository())),
          subjectRepositoryProvider.overrideWithValue(_FakeSubjectRepository()),
          studentIdServiceProvider.overrideWithValue(studentIdService ?? _FakeStudentIdService()),
          planRepositoryProvider.overrideWithValue(
              planRepository ?? _FakePlanRepository()),
          if (planRepository != null || adherenceRepository != null)
            planOrchestratorProvider.overrideWith((ref) => _fakePlanOrchestrator(
                  planRepository: planRepository,
                  adherenceRepository: adherenceRepository,
                )),
          if (masteryGraphService != null)
            masteryGraphServiceProvider.overrideWithValue(masteryGraphService),
          if (improvementTracker != null) ...[
            masteryImprovementTrackerProvider.overrideWithValue(improvementTracker),
            instrumentationServiceProvider.overrideWith((ref) => InstrumentationService(
                  repository: _ChangingAccuracyMasteryRepository(),
                  improvementTracker: ref.watch(masteryImprovementTrackerProvider),
                )),
          ],
          if (instrumentationService != null)
            instrumentationServiceProvider.overrideWithValue(instrumentationService),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SessionTrackerScreen(
                        sessionRepository: repository,
                        fixedStudentId: fixedStudentId,
                      ),
                    ),
                  ),
                  child: const Text('Open Tracker'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Future<void> openAndStart(WidgetTester tester, Widget app) async {
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Tracker'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump(const Duration(seconds: 2));
    }

    testWidgets('back-save and End run the same completion bookkeeping',
        (tester) async {
      final repo = _FakeSessionRepository();
      final adherence = _RecordingAdherenceRepository();
      final mastery = _RecordingMasteryGraphService();
      final recordingBox = _RecordingBox();

      await openAndStart(
        tester,
        pushedApp(
          repo,
          planRepository: _TodayPlanRepository(
            dailyPlan: DailyPlan(
              date: DateTime.now(),
              dayNumber: 1,
              priorityTopics: const [],
              reviewQuestionIds: const [],
              stretchGoalQuestionIds: const [],
              targetQuestions: 10,
              targetMinutes: 30,
            ),
          ),
          adherenceRepository: adherence,
          masteryGraphService: mastery,
          improvementTracker: MasteryImprovementTracker(box: recordingBox),
        ),
      );

      // Back-save path.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save and Exit'));
      await tester.pumpAndSettle();

      expect(repo.sessions, hasLength(1));
      expect(adherence.rows, hasLength(1),
          reason: 'back-save must record plan adherence like End');
      expect(adherence.rows.values.single.studentId, 'test-student');
      expect(adherence.rows.values.single.actualQuestions, 0);
      expect(mastery.weakTopicReads, 1,
          reason: 'back-save must run mastery bookkeeping like End');

      // End path, with the stats captured by its dialog.
      await tester.tap(find.text('Open Tracker'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Questions Answered'), '4');
      await tester.enterText(find.widgetWithText(TextField, 'Correct Answers'), '3');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      // Second session on the same day merges into the first row (summed
      // actuals) instead of writing a second row (#3419).
      expect(adherence.rows, hasLength(1),
          reason: 'two sessions on one day must produce one merged row');
      expect(adherence.rows.values.single.actualQuestions, 4);
      expect(mastery.weakTopicReads, 2);
      // The second completion compares against the first one's mastery
      // state through the shared tracker, so exactly one improvement is
      // persisted only when both paths ran the mastery bookkeeping.
      expect(recordingBox.added, hasLength(1));
      final ended = repo.sessions.firstWhere((s) => s.questionsAnswered == 4);
      expect(ended.correctAnswers, 3);
    });

    testWidgets('a tracked session on a rest day writes no adherence row',
        (tester) async {
      final repo = _FakeSessionRepository();
      final adherence = _RecordingAdherenceRepository();
      final mastery = _RecordingMasteryGraphService();

      await openAndStart(
        tester,
        pushedApp(
          repo,
          planRepository: _TodayPlanRepository(
            dailyPlan: DailyPlan(
              date: DateTime.now(),
              dayNumber: 1,
              priorityTopics: const [],
              reviewQuestionIds: const [],
              stretchGoalQuestionIds: const [],
              targetQuestions: 0,
              targetMinutes: 0,
              focus: 'Rest and review',
              isRestDay: true,
            ),
          ),
          adherenceRepository: adherence,
          masteryGraphService: mastery,
          improvementTracker: MasteryImprovementTracker(box: _RecordingBox()),
        ),
      );

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextField, 'Questions Answered'), '4');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.sessions, hasLength(1));
      expect(adherence.rows, isEmpty,
          reason: 'a rest day has no planned workload, so nothing is recorded');
    });

    testWidgets('student id read failure surfaces and persists nothing (End)',
        (tester) async {
      final repo = _FakeSessionRepository();
      await openAndStart(
        tester,
        pushedApp(
          repo,
          studentIdService: _FailingStudentIdService(),
          fixedStudentId: null,
        ),
      );

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      // No session is written under an empty student id; the failure is
      // surfaced and the tracked period is kept for a retry.
      expect(repo.sessions, isEmpty);
      expect(find.text('An error occurred. Please try again.'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'End'), findsOneWidget);
    });

    testWidgets('student id read failure on back-save keeps the route',
        (tester) async {
      final repo = _FakeSessionRepository();
      await openAndStart(
        tester,
        pushedApp(
          repo,
          studentIdService: _FailingStudentIdService(),
          fixedStudentId: null,
        ),
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save and Exit'));
      await tester.pumpAndSettle();

      expect(find.text('Open Tracker'), findsNothing);
      expect(find.text('Current Session'), findsOneWidget);
      expect(repo.sessions, isEmpty);
      expect(find.text('An error occurred. Please try again.'), findsOneWidget);
    });

    testWidgets('resumed timer is cancelled after saving (#1663)',
        (tester) async {
      final repo = _FakeSessionRepository();
      await openAndStart(
        tester,
        pushedApp(
          repo,
          planRepository: _FakePlanRepository(),
          masteryGraphService: _FakeMasteryGraphService(),
          instrumentationService: _FakeInstrumentationService(),
        ),
      );

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();
      expect(find.text('Session Complete'), findsOneWidget);

      // Backgrounding and returning while the End dialog is open restarts
      // the periodic timer in didChangeAppLifecycleState.
      _backgroundAndReturn(tester);
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(repo.sessions, hasLength(1));
      expect(find.text('Current Session'), findsNothing);

      // If the resumed timer survived the save, this Start overwrites the
      // only reference to it and the test fails at teardown with
      // "A Timer is still pending even after the widget tree was disposed."
      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();
      expect(find.text('Current Session'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('logs tracking init and read failures instead of dropping them (#1662)',
        (tester) async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        final repo = _FakeSessionRepository();
        await openAndStart(
          tester,
          pushedApp(
            repo,
            planRepository: _FakePlanRepository(
              initError: 'plan box unavailable',
              loadError: 'plan read failed',
            ),
            masteryGraphService: _FakeMasteryGraphService(
              initError: 'mastery box unavailable',
              weakTopicsError: 'mastery read failed',
            ),
            instrumentationService: _FakeInstrumentationService(),
          ),
        );

        await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        expect(repo.sessions, hasLength(1));
        bool logged(String text) =>
            logs.any((l) => l.contains('[W]') && l.contains(text));
        // The canonical adherence service stops on initialization failure;
        // its separate load-failure test covers the subsequent read path.
        expect(logged('Failed to init plan repository for adherence record'), isTrue);
        expect(logged('Failed to record plan adherence'), isTrue);
        expect(logged('Failed to initialize mastery service'), isTrue);
        expect(
          logged(
            'Failed to load weak topics for '
            '${redactIdentifier('test-student')}',
          ),
          isTrue,
        );
      } finally {
        debugPrint = original;
      }
    });
  });
  group('SessionTrackerScreen - crash recovery (#2570)', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(1080, 2400);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets('start persists an in-progress placeholder', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();

      expect(repo.sessions, hasLength(1));
      final running = repo.sessions.single;
      expect(running.type, SessionType.manual);
      expect(running.status, SessionStatus.inProgress);
      expect(running.completed, isFalse);
      expect(running.endTime, isNull);
    });

    testWidgets('relaunch recovers an interrupted session into history',
        (tester) async {
      final start = DateTime.now().subtract(const Duration(minutes: 3));
      final repo = _FakeSessionRepository(seed: [
        Session(
          id: 'interrupted-1',
          studentId: 'test-student',
          type: SessionType.manual,
          startTime: start,
          actualDurationMs: 120000,
          status: SessionStatus.inProgress,
        ),
      ]);
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      // The killed process' row is finalized with the checkpointed time
      // instead of lingering as a phantom live session.
      final recovered = repo.sessions.single;
      expect(recovered.id, 'interrupted-1');
      expect(recovered.status, SessionStatus.completed);
      expect(recovered.completed, isTrue);
      expect(recovered.actualDurationMs, 120000);
      expect(recovered.endTime, start.add(const Duration(minutes: 2)));
      // It is shown by the history list on relaunch.
      expect(find.text('No sessions yet'), findsNothing);
    });

    testWidgets('ending normally keeps exactly one record', (tester) async {
      final repo = _FakeSessionRepository();
      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start'));
      await tester.pump();
      final trackingId = repo.sessions.single.id;

      await tester.tap(find.widgetWithText(ElevatedButton, 'End'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      // End finalizes the placeholder (same id) instead of adding a
      // second record for the same study period.
      expect(repo.sessions, hasLength(1));
      expect(repo.sessions.single.id, trackingId);
      expect(repo.sessions.single.completed, isTrue);
      expect(repo.sessions.single.status, SessionStatus.completed);
    });
  });
}
