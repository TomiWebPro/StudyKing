import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/features/sessions/data/adapters/session_adapter.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/providers/app_providers.dart' show settingsProvider, notificationServiceProvider, planOrchestratorProvider, SettingsController, badgeServiceProvider;
import 'package:studyking/core/services/badge_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/providers/service_providers.dart' show studentIdValueProvider;
import 'package:studyking/features/focus_mode/presentation/focus_timer_screen.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/inline_practice_widget.dart';
import 'package:studyking/core/routes/app_router.dart' show AppRoutes, PracticeSessionArgs;
import 'package:studyking/features/focus_mode/presentation/widgets/focus_timer_widget.dart';
import 'package:studyking/features/focus_mode/providers/focus_mode_providers.dart';
import 'package:studyking/features/focus_mode/services/focus_practice_service.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_type.dart';
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/widgets/practice_performance_card.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart' show llmAnswerEvaluatorProvider, masteryGraphServiceProvider, spacedRepetitionServiceProvider;
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider;
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subjects_revision_provider.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import '../../../helpers/model_grader.dart';
import '../../../helpers/navigator_observer_helper.dart';
import 'package:studyking/core/utils/study_utils.dart';

// ── Fake SubjectRepository ──────────────────────────────────────────────

class _FakeSubjectRepository extends SubjectRepository {
  final List<Subject> _subjects;

  _FakeSubjectRepository(this._subjects);

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success(List.from(_subjects));
}

// ── Override Notifier for subjectsRepositoryProvider ───────────────────

class _TestSubjectsNotifier extends SubjectsRepositoryNotifier {
  final SubjectRepository repo;
  _TestSubjectsNotifier(this.repo);

  @override
  Future<SubjectRepository> build() async {
    state = AsyncValue.data(repo);
    return repo;
  }
}

/// Subjects provider whose repository init stays pending until the
/// test completes [completer] — models the first Focus visit racing
/// `SubjectRepository.init()` (#853).
class _DelayedSubjectsNotifier extends SubjectsRepositoryNotifier {
  final Completer<SubjectRepository> completer;
  _DelayedSubjectsNotifier(this.completer);

  @override
  Future<SubjectRepository> build() => completer.future;
}

/// Subjects provider whose repository init always fails (#853).
class _FailingSubjectsNotifier extends SubjectsRepositoryNotifier {
  @override
  Future<SubjectRepository> build() async {
    throw Exception('SubjectRepository init failed');
  }
}

// ── Fake SpacedRepetitionService ────────────────────────────────────

class _FakeSpacedRepetitionService extends SpacedRepetitionService {
  final List<Question> _dueQuestions;
  _FakeSpacedRepetitionService(this._dueQuestions)
      : super(
          questionRepo: _FakeQuestionRepository(_dueQuestions),
          attemptRepo: _FakeAttemptRepo(),
        );

  @override
  Future<Result<List<Question>>> getPracticeQuestions(String subjectId) async {
    return Result.success(List.from(_dueQuestions));
  }

  @override
  Future<Result<Map<String, int>>> getPracticeCountsBySubject(
      List<String> subjectIds) async {
    return Result.success({
      for (final subjectId in subjectIds)
        subjectId:
            _dueQuestions.where((q) => q.subjectId == subjectId).length,
    });
  }
}

/// Keeps `getPracticeQuestions` pending until [gate] completes, so a
/// test can double-tap Spaced Repetition while the read is in flight
/// (#2386).
class _GatedSpacedRepetitionService extends _FakeSpacedRepetitionService {
  final Completer<void> gate;
  final List<Question> _questions;
  int practiceCallCount = 0;

  _GatedSpacedRepetitionService(this.gate, this._questions) : super(_questions);

  @override
  Future<Result<Map<String, int>>> getPracticeCountsBySubject(
      List<String> subjectIds) async {
    // The SR button must render enabled for the double-tap guard to be
    // exercised; the #2708 error path is covered by
    // `_ThrowingSpacedRepetitionService` instead.
    return Result.success({for (final id in subjectIds) id: 1});
  }

  @override
  Future<Result<List<Question>>> getPracticeQuestions(String subjectId) async {
    practiceCallCount++;
    await gate.future;
    return Result.success(List.from(_questions));
  }
}

/// SR load always throws, driving `_loadDueCounts` into its error
/// branch (#2708). `_loadDueCounts` reads the grouped counts (#2673),
/// so the failure must be injected there.
class _ThrowingSpacedRepetitionService extends _FakeSpacedRepetitionService {
  _ThrowingSpacedRepetitionService() : super(const []);

  // #2673 moved `_loadDueCounts` to the single-pass grouped query, so the
  // error-path test (#2708) must inject the failure here.
  @override
  Future<Result<Map<String, int>>> getPracticeCountsBySubject(
      List<String> subjectIds) async {
    throw Exception('SR unavailable');
  }
}

/// Grouped due-count read fails with a `Result.failure` (not a throw).
class _FailingCountsSpacedRepetitionService extends _FakeSpacedRepetitionService {
  _FailingCountsSpacedRepetitionService() : super(const []);

  @override
  Future<Result<Map<String, int>>> getPracticeCountsBySubject(
      List<String> subjectIds) async {
    return Result.failure('counts unavailable');
  }
}

class _FakeAttemptRepo extends AttemptRepository {
  @override
  Future<Result<List<StudentAttempt>>> getAll() async => Result.success([]);

  @override
  Future<Result<StudentAttempt?>> get(String key) async => Result.success(null);

  @override
  Future<Result<void>> save(String key, StudentAttempt item) async =>
      Result.success(null);

  @override
  Future<Result<void>> delete(String key) async => Result.success(null);

  @override
  Future<Result<void>> init() async => Result.success(null);
}

// ── Fake MasteryGraphService ───────────────────────────────────────────

class _FakeMasteryGraphService extends MasteryGraphService {
  final List<MasteryState> _weakTopics;
  _FakeMasteryGraphService(this._weakTopics);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    return Result.success(List.from(_weakTopics));
  }

  // Baseline/delta snapshots read all topics (#1619); serve the same
  // fixture list so existing delta tests keep their before/after values.
  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    return Result.success(List.from(_weakTopics));
  }
}

/// The pre-practice baseline capture fails (first all-topic read); later
/// all-topic reads still serve [allTopics] so a test can prove the delta is
/// skipped and the after-state never read without a baseline (#2645).
class _FailingBaselineMasteryGraphService extends MasteryGraphService {
  final List<MasteryState> allTopics;
  int allTopicReads = 0;

  _FailingBaselineMasteryGraphService(this.allTopics);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    return Result.success(const <MasteryState>[]);
  }

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    allTopicReads++;
    if (allTopicReads == 1) {
      return Result.failure('mastery unavailable');
    }
    return Result.success(List.from(allTopics));
  }
}

// ── Fake QuestionRepository ────────────────────────────────────────────

class _FakeQuestionRepository extends QuestionRepository {
  final List<Question> _questions;
  _FakeQuestionRepository(this._questions);

  @override
  Future<Result<List<Question>>> getAll() async => Result.success(List.from(_questions));
}

// ── Fake FocusPracticeService ────────────────────────────────────

class _FakeFocusPracticeService extends FocusPracticeService {
  final List<Question> _questions;
  String? lastTopicId;
  List<String>? lastSubjectIds;
  FocusSessionType? lastSessionType;
  _FakeFocusPracticeService(this._questions)
      : super(
          masteryGraphService: _FakeMasteryGraphService([]),
          questionRepository: _FakeQuestionRepository([]),
        );

  @override
  Future<Result<List<Question>>> getQuestionsForSessionType({
    required FocusSessionType sessionType,
    required String studentId,
    List<String>? subjectIds,
    String? topicId,
    int limit = 20,
  }) async {
    lastTopicId = topicId;
    lastSubjectIds = subjectIds;
    lastSessionType = sessionType;
    return Result.success(List.from(_questions));
  }
}

// ── Fake MutableMasteryGraphService (stateful weak topics) ─────

class _MutableMasteryGraphService extends MasteryGraphService {
  List<MasteryState> weakTopics;

  /// When set, the all-topic read returns this instead of [weakTopics]:
  /// lets a test model a topic that improved out of the weak list.
  List<MasteryState>? allTopics;

  _MutableMasteryGraphService(this.weakTopics);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async =>
      Result.success(List.from(weakTopics));

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async =>
      Result.success(List.from(allTopics ?? weakTopics));
}

/// Throws on the first [getAllTopicMastery] call (the pre-practice
/// baseline capture) and serves [topics] afterwards, simulating a
/// transient capture failure (#1619).
class _FailFirstCaptureMasteryGraphService extends MasteryGraphService {
  final List<MasteryState> topics;
  bool _failedOnce = false;
  _FailFirstCaptureMasteryGraphService(this.topics);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async =>
      Result.success(const <MasteryState>[]);

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    if (!_failedOnce) {
      _failedOnce = true;
      throw Exception('Mastery capture unavailable');
    }
    return Result.success(List.from(topics));
  }
}

/// Keeps `getWeakTopics` pending until [gate] completes, so a test can
/// double-tap Weak Areas while the read is in flight (#2386).
class _GatedMasteryGraphService extends MasteryGraphService {
  final Completer<void> gate;
  final List<MasteryState> weakTopics;
  int callCount = 0;

  _GatedMasteryGraphService(this.gate, this.weakTopics);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    callCount++;
    await gate.future;
    return Result.success(List.from(weakTopics));
  }

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async =>
      Result.success(List.from(weakTopics));
}

/// Returns immediately on the first mastery read (the pre-practice
/// snapshot) and blocks every later read until [gate] completes, so a
/// test can pop the screen while inline-practice completion is in
/// flight (#1620). The screen snapshots via [getAllTopicMastery].
class _SecondCallGatedMasteryGraphService extends MasteryGraphService {
  final Completer<void> gate = Completer<void>();
  final List<MasteryState> weakTopics;
  int callCount = 0;

  _SecondCallGatedMasteryGraphService(this.weakTopics);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    callCount++;
    return Result.success(List.from(weakTopics));
  }

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    callCount++;
    if (callCount > 1) {
      await gate.future;
    }
    return Result.success(List.from(weakTopics));
  }
}

/// Returns the scripted responses in order (the last one repeats), so a
/// test can drive capture/completion calls independently (#619).
class _ScriptedMasteryGraphService extends MasteryGraphService {
  final List<Result<List<MasteryState>>> _responses;
  int callCount = 0;

  _ScriptedMasteryGraphService(this._responses);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    final index = callCount < _responses.length ? callCount : _responses.length - 1;
    callCount++;
    return _responses[index];
  }

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    final index = callCount < _responses.length ? callCount : _responses.length - 1;
    callCount++;
    return _responses[index];
  }
}

// ── Fake PlanAdherenceOrchestrator ───────────────────────────────────────────────────

class _FakePlanAdherenceOrchestrator extends PlanAdherenceOrchestrator {
  bool recordActivityCalled = false;
  int recordActivityCalls = 0;
  int? lastActualMinutes;
  int? lastActualQuestions;
  String? lastStudentId;

  @override
  Future<Result<void>> recordActivity({required String studentId, required int actualMinutes, int actualQuestions = 0, String? planId, Set<AdherenceDimension>? reportedDimensions }) async {
    recordActivityCalled = true;
    recordActivityCalls++;
    lastStudentId = studentId;
    lastActualMinutes = actualMinutes;
    lastActualQuestions = actualQuestions;
    return Result.success(null);
  }
}

// ── Fake SessionRepository ─────────────────────────────────────────────

class _FakeSessionRepo extends SessionRepository {
  @override
  Future<Result<void>> save(String key, Session session) async => Result.success(null);
  @override
  Future<Result<List<Session>>> getAll() async => Result.success([]);
  @override
  Future<Result<Map<String, dynamic>>> getTodayStats({required String studentId, required SessionType? type}) async => Result.success({
    'totalMs': 0, 'totalSeconds': 0, 'completedSessions': 0, 'totalSessions': 0,
  });
}

// ── Fake StudyTimerService with daily cap support ──────────────────────

class _FakeStudyTimerService extends StudyTimerService {
  bool _hasActiveSession = false;
  bool _isPaused = false;
  int _elapsedSeconds = 0;
  Session? _fakeCurrentSession;
  final List<void Function(Session)> _sessionCompleteCallbacks = [];
  final int _dailyCapMin;
  final int _remainingCap;

  /// Counts summary-stat reads so tests can assert a route return
  /// refreshes them (#622).
  int todayStatsCalls = 0;

  _FakeStudyTimerService({
    int dailyCapMinutes = 0,
    int remainingCapMinutes = 0,
  }) : _dailyCapMin = dailyCapMinutes,
       _remainingCap = remainingCapMinutes,
       super(repository: _FakeSessionRepo());

  @override
  bool get hasActiveSession => _hasActiveSession;
  @override
  bool get isPaused => _isPaused;
  @override
  int get elapsedSeconds => _elapsedSeconds;
  @override
  Session? get currentSession => _fakeCurrentSession;

  @override
  void addOnSessionComplete(void Function(Session) callback) {
    _sessionCompleteCallbacks.add(callback);
  }

  @override
  void removeOnSessionComplete(void Function(Session) callback) {
    _sessionCompleteCallbacks.remove(callback);
  }

  @override
  Future<Result<int>> getDailyCapMinutes() async => Result.success(_dailyCapMin);

  @override
  Future<Result<int?>> getRemainingDailyCapMinutes() async => Result.success(_remainingCap);

  @override
  Future<Result<Map<String, dynamic>>> getTodayStats({required SessionType? type}) async {
    todayStatsCalls++;
    return Result.success({
    'totalMs': 0, 'totalSeconds': 0, 'completedSessions': 0, 'totalSessions': 0,
  });
  }

  @override
  Future<Result<int>> getTodayDurationMs() async => Result.success(0);

  @override
  Future<Result<int>> getWeeklyDurationMs({required SessionType? type}) async =>
      Result.success(0);

  @override
  Future<Result<List<Session>>> getRecentSessions({int limit = 10, SessionType? type}) async => Result.success([]);

  @override
  Future<Result<Session>> startSession({
    required int plannedDurationMinutes,
    SessionType type = SessionType.focus,
    String? studentId,
    String? subjectId,
    String? topicId,
  }) async {
    _hasActiveSession = true;
    _isPaused = false;
    _elapsedSeconds = 0;
    _fakeCurrentSession = Session(
      id: 'test_session',
      studentId: studentId ?? '',
      subjectId: subjectId,
      topicId: topicId,
      type: type,
      startTime: DateTime.now(),
      plannedDurationMinutes: plannedDurationMinutes,
    );
    return Result.success(_fakeCurrentSession!);
  }

  @override
  Result<void> pauseSession() { _isPaused = true; return Result.success(null); }

  @override
  Result<void> resumeSession() { _isPaused = false; return Result.success(null); }

  @override
  Future<Result<Session>> completeSession() async {
    _hasActiveSession = false;
    _isPaused = false;
    _fakeCurrentSession = null;
    final session = Session(
      id: 'test_session', studentId: '', type: SessionType.focus,
      startTime: DateTime.now(), endTime: DateTime.now(),
      plannedDurationMinutes: 25, actualDurationMs: 1500000, completed: true,
    );
    for (final cb in _sessionCompleteCallbacks) { cb(session); }
    return Result.success(session);
  }

  @override
  Future<Result<Session>> cancelSession() async {
    _hasActiveSession = false;
    _isPaused = false;
    _fakeCurrentSession = null;
    return Result.success(Session(
      id: 'test_session', studentId: '', type: SessionType.focus,
      startTime: DateTime.now(), endTime: DateTime.now(),
      plannedDurationMinutes: 25, actualDurationMs: 0, completed: false,
    ));
  }

  @override
  Future<Result<void>> dispose() async => Result.success(null);
}

// ── Fake SettingsRepository ────────────────────────────────────────────

class _FakeSettingsRepo extends SettingsRepository {
  final SettingsBox _settings;
  _FakeSettingsRepo(this._settings);

  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(_settings);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async => Result.success(null);
}

// ── Factories ──────────────────────────────────────────────────────────

final _now = DateTime.now();

Question _makeQuestion({required String id, required String subjectId, required String topicId}) {
  return Question(
    id: id, text: 'Question $id', type: QuestionType.singleChoice,
    subjectId: subjectId, topicId: topicId, createdAt: _now, updatedAt: _now,
  );
}

MasteryState _makeWeakState({required String topicId}) {
  return MasteryState(
    studentId: 'test-student', topicId: topicId,
    lastAttempt: _now, lastUpdated: _now,
  );
}

Widget _buildApp({
  required Widget child,
  required SubjectRepository subjectRepo,
  SubjectsRepositoryNotifier? subjectsNotifier,
  SubjectsRepositoryNotifier Function()? subjectsNotifierFactory,
  SpacedRepetitionService? srService,
  MasteryGraphService? masteryGraphService,
  QuestionRepository? questionRepo,
  FocusPracticeService? focusPracticeService,
  PlanAdherenceOrchestrator? planOrchestrator,
  StudyTimerService? timerService,
  SettingsBox? settings,
  FocusSessionRepository? focusSessionRepo,
  FocusSessionRepository Function()? focusSessionFactory,
  TestNavigatorObserver? navigatorObserver,
  ThemeData? theme,
}) {
  return ProviderScope(
    overrides: [
      sessionRepositoryProvider.overrideWithValue(_FakeSessionRepo()),
      studyTimerServiceProvider.overrideWithValue(timerService ?? _FakeStudyTimerService()),
      subjectsRepositoryProvider.overrideWith(
          subjectsNotifierFactory ?? () => subjectsNotifier ?? _TestSubjectsNotifier(subjectRepo)),
      spacedRepetitionServiceProvider.overrideWithValue(srService ?? _FakeSpacedRepetitionService([])),
      questionRepositoryProvider.overrideWithValue(questionRepo ?? _FakeQuestionRepository([])),
      if (focusPracticeService != null)
        focusPracticeServiceProvider.overrideWithValue(focusPracticeService),
      studentIdValueProvider.overrideWithValue('test-student'),
      planOrchestratorProvider.overrideWithValue(planOrchestrator ?? _FakePlanAdherenceOrchestrator()),
      settingsProvider.overrideWith((ref) => SettingsController(_FakeSettingsRepo(settings ?? SettingsBox(sessionDurationMinutes: 25)))),
      notificationServiceProvider.overrideWithValue(NotificationService()),
      if (focusSessionFactory != null)
        focusSessionRepositoryFactoryProvider.overrideWithValue(focusSessionFactory)
      else
        focusSessionRepositoryProvider.overrideWith((ref) async => focusSessionRepo ?? _FakeFocusSessionRepository()),
      badgeServiceProvider.overrideWithValue(_FakeBadgeService()),
      llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
      if (masteryGraphService != null)
        masteryGraphServiceProvider.overrideWithValue(masteryGraphService),
    ],
    child: MaterialApp(
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.subjectSelection || settings.name == AppRoutes.practiceSession) {
          return MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Routed')),
            settings: settings,
          );
        }
        return null;
      },
      home: child,
    ),
  );
}

Future<void> pumpScreen(WidgetTester tester, Widget app) async {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

class _FakePathProvider extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  @override
  Future<String> getApplicationDocumentsPath() async => '/tmp/test';
}

class _FakeFocusSessionRepository extends FocusSessionRepository {
  FocusSession? _latest;
  int saveCount = 0;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<PartialResult<FocusSession?>>> getLatest(
    String studentId,
  ) async =>
      Result.success(
        PartialResult(_latest?.studentId == studentId ? _latest : null),
      );

  @override
  Future<Result<void>> save(FocusSession session) async {
    saveCount++;
    _latest = session;
    return Result.success(null);
  }
}

// Delayed-save fake for the #2700/#1153 double-tap tests: save() blocks on
// [saveGate] (optionally supplied as `gate`) so the completion flow stays
// in flight while a second Close tap is issued.
class _DelayedFocusSessionRepository extends FocusSessionRepository {
  _DelayedFocusSessionRepository({Completer<void>? gate})
      : saveGate = gate ?? Completer<void>();

  int saveAttempts = 0;
  final List<FocusSession> saved = [];
  final Completer<void> saveGate;
  FocusSession? _latest;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<PartialResult<FocusSession?>>> getLatest(
    String studentId,
  ) async =>
      Result.success(
        PartialResult(_latest?.studentId == studentId ? _latest : null),
      );

  @override
  Future<Result<void>> save(FocusSession session) async {
    saveAttempts++;
    await saveGate.future;
    saved.add(session);
    _latest = session;
    return Result.success(null);
  }
}

class _FailingFocusSessionRepository extends FocusSessionRepository {
  int saveAttempts = 0;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<PartialResult<FocusSession?>>> getLatest(
    String studentId,
  ) async =>
      Result.success(const PartialResult(null));

  @override
  Future<Result<void>> save(FocusSession session) async {
    saveAttempts++;
    return Result.failure('Hive write failed');
  }
}

/// Fails the first [init] (box unavailable) and succeeds afterwards.
class _FlakyInitFocusSessionRepository extends FocusSessionRepository {
  int initCalls = 0;

  @override
  Future<Result<void>> init() async {
    initCalls++;
    return initCalls == 1 ? Result.failure('box unavailable') : Result.success(null);
  }

  @override
  Future<Result<PartialResult<FocusSession?>>> getLatest(String studentId) async =>
      Result.success(const PartialResult(null));

  @override
  Future<Result<void>> save(FocusSession session) async => Result.success(null);
}

/// Fails the first save and succeeds on retry (#1165).
class _RetryOnceFocusSessionRepository extends FocusSessionRepository {
  int saveAttempts = 0;
  FocusSession? saved;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<PartialResult<FocusSession?>>> getLatest(
    String studentId,
  ) async =>
      Result.success(const PartialResult(null));

  @override
  Future<Result<void>> save(FocusSession session) async {
    saveAttempts++;
    if (saveAttempts == 1) return Result.failure('Hive write failed');
    saved = session;
    return Result.success(null);
  }
}

class _FakeBadgeService extends BadgeService {
  _FakeBadgeService() : super();

  @override
  Future<Result<List<BadgeModel>>> checkAndUnlockBadges(String studentId) async {
    return Result.success([]);
  }
}

class _FailingCompleteTimerService extends _FakeStudyTimerService {
  @override
  Future<Result<Session>> completeSession() async =>
      Result.failure('Disk full');
}

class _FailingCancelTimerService extends _FakeStudyTimerService {
  @override
  Future<Result<Session>> cancelSession() async =>
      Result.failure('Disk full');
}

class _FailingStatsTimerService extends _FakeStudyTimerService {
  @override
  Future<Result<Map<String, dynamic>>> getTodayStats({
    required SessionType? type,
  }) async => Result.failure('box closed');
}

class _GrowingSubjectRepository extends SubjectRepository {
  final List<Subject> _subjects = [];

  void add(Subject subject) => _subjects.add(subject);

  @override
  Future<Result<List<Subject>>> getAll() async =>
      Result.success(List.from(_subjects));
}

/// Subjects notifier whose build() waits on the next gate in [gates].
/// Used to keep subjectsRepositoryProvider in AsyncLoading while the Study
/// Hub renders, reproducing the first-read race (#1701).
class _GatedSubjectsNotifier extends SubjectsRepositoryNotifier {
  _GatedSubjectsNotifier(this.repoFactory, this.gates);

  final SubjectRepository Function() repoFactory;
  final List<Completer<void>> gates;

  @override
  Future<SubjectRepository> build() async {
    if (gates.isNotEmpty) {
      await gates.removeAt(0).future;
    }
    return repoFactory();
  }
}

class _FailingSubjectRepository extends SubjectRepository {
  @override
  Future<Result<List<Subject>>> getAll() async =>
      Result.failure('hive read failed');
}

/// Fails the first subject read, then succeeds: exercises error → retry.
class _FlakySubjectRepository extends SubjectRepository {
  final List<Subject> subjects;
  int calls = 0;

  _FlakySubjectRepository(this.subjects);

  @override
  Future<Result<List<Subject>>> getAll() async {
    calls++;
    if (calls == 1) return Result.failure('subjects unavailable');
    return Result.success(List.from(subjects));
  }
}
/// Text theme with a distinct sentinel size per style, so a label using the
/// theme style (#1443) is distinguishable from one with a hardcoded size.
ThemeData _sentinelTextTheme() {
  final base = ThemeData.light();
  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      labelSmall: base.textTheme.labelSmall!.copyWith(fontSize: 21),
      labelMedium: base.textTheme.labelMedium!.copyWith(fontSize: 22),
      titleMedium: base.textTheme.titleMedium!.copyWith(fontSize: 23),
      bodySmall: base.textTheme.bodySmall!.copyWith(fontSize: 24),
    ),
  );
}

Finder _labelWithFontSize(String label, double fontSize) =>
    find.byWidgetPredicate(
      (w) => w is Text && w.data == label && w.style?.fontSize == fontSize,
    );

void main() {
  setUp(() async {
    _now;
    PathProviderPlatform.instance = _FakePathProvider();
  });

  group('FocusTimerScreen - Study Hub & Mode Toggle', () {
    testWidgets('shows study hub mode by default with mode toggle', (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
      ));

      expect(find.text('Practice'), findsOneWidget);
      expect(find.byType(Switch), findsOneWidget);
    });

    testWidgets('mode switch announces the visible mode (#2161)', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
      ));

      // The toggle card merges header text, switch announcement and
      // subtitle into one semantics node. Study hub: the header shows
      // Practice, so the switch must announce Practice, not Study.
      expect(find.text('Practice'), findsOneWidget);
      var lines = tester.getSemantics(find.byType(Switch)).label.split('\n');
      expect(lines[0], 'Practice', reason: 'visible header');
      expect(lines[1], 'Practice',
          reason: 'switch announcement must match the visible mode');

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Timer mode: header and announcement both read Study.
      lines = tester.getSemantics(find.byType(Switch)).label.split('\n');
      expect(lines[0], 'Study', reason: 'visible header');
      expect(lines[1], 'Study',
          reason: 'switch announcement must match the visible mode');

      handle.dispose();
    });

    testWidgets('displays no subjects state in study hub', (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
      ));

      expect(find.text('No subjects yet'), findsOneWidget);
      expect(find.text('Add Subject'), findsOneWidget);
    });

    testWidgets('add subject button navigates to subject selection', (tester) async {
      final observer = TestNavigatorObserver();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        navigatorObserver: observer,
      ));

      await tester.tap(find.text('Add Subject'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.pushedRoutes.length, greaterThanOrEqualTo(2));
    });

    testWidgets('mode toggle switches to focus timer mode', (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('New Focus Session'), findsOneWidget);
    });

    testWidgets('mode toggle switches back to study hub', (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('New Focus Session'), findsOneWidget);

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('No subjects yet'), findsOneWidget);
    });

    testWidgets('mode toggle is disabled during active session', (tester) async {
      final timerService = _FakeStudyTimerService();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        timerService: timerService,
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final switchWidget = tester.widget<Switch>(find.byType(Switch));
      expect(switchWidget.onChanged, isNull);
    });

    testWidgets('mode toggle is disabled during break', (tester) async {
      final timerService = _FakeStudyTimerService();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        timerService: timerService,
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Mark Complete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final switchWidget = tester.widget<Switch>(find.byType(Switch));
      expect(switchWidget.onChanged, isNull);
    });

    testWidgets('mode toggle is disabled during inline practice (#2160)', (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        focusPracticeService: _FakeFocusPracticeService([]),
      ));

      // The toggle is usable from the hub...
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNotNull);

      // ...but inline practice wins over both body modes, so flipping the
      // toggle while practice is active would change nothing visible.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(InlinePracticeWidget), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
    });

    testWidgets('shows subject cards when subjects are loaded', (tester) async {
      final subjects = [
        Subject(id: 's1', name: 'Mathematics'),
        Subject(id: 's2', name: 'Physics'),
      ];
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository(subjects),
      ));

      expect(find.text('Your Subjects'), findsOneWidget);
      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('Physics'), findsOneWidget);
    });

    testWidgets('shows due question count total', (tester) async {
      final subjects = [Subject(id: 's1', name: 'Math')];
      final srService = _FakeSpacedRepetitionService([
        _makeQuestion(id: 'q1', subjectId: 's1', topicId: 't1'),
      ]);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository(subjects),
        srService: srService,
      ));

      expect(find.text('Due for Review'), findsOneWidget);
    });

    testWidgets('stat items show subject count', (tester) async {
      final subjects = [
        Subject(id: 's1', name: 'Math'),
        Subject(id: 's2', name: 'Physics'),
      ];
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository(subjects),
      ));

      expect(find.text('2'), findsAtLeast(1));
    });

    testWidgets('spaced repetition button is disabled when no subjects or due questions', (tester) async {
      final subjects = [Subject(id: 's1', name: 'Math')];
      final srService = _FakeSpacedRepetitionService([]);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository(subjects),
        srService: srService,
      ));

      final srButton = find.widgetWithText(OutlinedButton, 'Spaced Repetition');
      expect(srButton, findsOneWidget);
      final button = tester.widget<OutlinedButton>(srButton);
      expect(button.onPressed, isNull);
    });

    testWidgets('a subject without questions is not called ready', (tester) async {
      final l10n = lookupAppLocalizations(const Locale('en'));
      final subjects = [Subject(id: 's1', name: 'Math'), Subject(id: 's2', name: 'Art')];
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository(subjects),
        questionRepo: _FakeQuestionRepository([
          _makeQuestion(id: 'q1', subjectId: 's1', topicId: 't1'),
        ]),
      ));

      expect(find.text(l10n.readyForPractice), findsOneWidget);
      expect(find.text(l10n.noQuestions), findsOneWidget);
    });

    testWidgets('1999: a subject without questions offers material, not an empty page', (tester) async {
      final l10n = lookupAppLocalizations(const Locale('en'));
      final questions = _FakeQuestionRepository([]);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        questionRepo: questions,
        theme: AppTheme.archive1999Theme(brightness: Brightness.dark),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.practice));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Math'));
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsNothing);
      expect(find.widgetWithText(SnackBarAction, l10n.uploadMaterials), findsOneWidget);

      // One that was made elsewhere in the meantime counts: reopening now
      // offers the practice options (the spaced-repetition tile replaced
      // the old full-practice destination in #3166).
      questions._questions.add(_makeQuestion(id: 'q1', subjectId: 's1', topicId: 't1'));
      await tester.tap(find.text('Math'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, l10n.dueForReviewSubtitle), findsOneWidget);
    });

    testWidgets('weak areas button asks for answers before it praises', (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FakeMasteryGraphService([]),
      ));

      await tester.tap(find.widgetWithText(OutlinedButton, 'Weak Areas'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.noAnswersForWeakAreas), findsOneWidget);
      expect(find.text(l10n.noWeakAreasFound), findsNothing);
    });

    testWidgets('weak areas button shows no areas snackbar when empty', (tester) async {
      final subjects = [Subject(id: 's1', name: 'Math')];
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository(subjects),
        masteryGraphService: _MutableMasteryGraphService([])
          ..allTopics = [_makeWeakState(topicId: 'known')],
      ));

      await tester.tap(find.widgetWithText(OutlinedButton, 'Weak Areas'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('No weak areas found. Keep up the great work!'), findsOneWidget);
    });

    testWidgets('weak areas shows no questions snackbar when weak topics have no questions', (tester) async {
      final subjects = [Subject(id: 's1', name: 'Math')];
      final masteryGraph = _FakeMasteryGraphService([
        _makeWeakState(topicId: 't1'),
      ]);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository(subjects),
        masteryGraphService: masteryGraph,
      ));

      await tester.tap(find.widgetWithText(OutlinedButton, 'Weak Areas'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('No questions available for your weak areas.'), findsOneWidget);
    });

    testWidgets('weak areas button navigates when weak questions found', (tester) async {
      final subjects = [Subject(id: 's1', name: 'Math')];
      final masteryGraph = _FakeMasteryGraphService([
        _makeWeakState(topicId: 't1'),
      ]);
      final questionRepo = _FakeQuestionRepository([
        _makeQuestion(id: 'q1', subjectId: 's1', topicId: 't1'),
      ]);
      final observer = TestNavigatorObserver();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository(subjects),
        masteryGraphService: masteryGraph,
        questionRepo: questionRepo,
        navigatorObserver: observer,
      ));

      await tester.tap(find.widgetWithText(OutlinedButton, 'Weak Areas'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(observer.pushedRoutes.length, greaterThanOrEqualTo(2));
    });

    testWidgets('weak areas practice is scoped to weak questions per subject (#1069)', (tester) async {
      final subjects = [
        Subject(id: 's1', name: 'Math'),
        Subject(id: 's2', name: 'Physics'),
      ];
      final masteryGraph = _FakeMasteryGraphService([
        _makeWeakState(topicId: 't1'),
        _makeWeakState(topicId: 't2'),
      ]);
      final questionRepo = _FakeQuestionRepository([
        _makeQuestion(id: 'q1', subjectId: 's1', topicId: 't1'),
        _makeQuestion(id: 'q-not-weak', subjectId: 's1', topicId: 't-other'),
        _makeQuestion(id: 'q2', subjectId: 's2', topicId: 't2'),
        _makeQuestion(id: 'q3', subjectId: 's2', topicId: 't2'),
      ]);
      final observer = TestNavigatorObserver();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository(subjects),
        masteryGraphService: masteryGraph,
        questionRepo: questionRepo,
        navigatorObserver: observer,
      ));
      observer.reset();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Weak Areas'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      List<PracticeSessionArgs> practiceArgs() => observer.pushedRoutes
          .where((r) => r.settings.name == AppRoutes.practiceSession)
          .map((r) => r.settings.arguments! as PracticeSessionArgs)
          .toList();

      // First subject session contains exactly its weak questions.
      expect(practiceArgs(), hasLength(1));
      expect(practiceArgs()[0].subjectId, 's1');
      expect(practiceArgs()[0].orderedQuestionIds, ['q1']);
      expect(practiceArgs()[0].questionCount, 1);

      // Finishing it opens the next subject's weak questions.
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(practiceArgs(), hasLength(2));
      expect(practiceArgs()[1].subjectId, 's2');
      expect(practiceArgs()[1].orderedQuestionIds, ['q2', 'q3']);
      expect(practiceArgs()[1].questionCount, 2);
      expect(practiceArgs()[1].orderedQuestionIds, isNot(contains('q-not-weak')));
    });

    testWidgets('quick practice navigates to practice session', (tester) async {
      final subjects = [Subject(id: 's1', name: 'Math')];
      final observer = TestNavigatorObserver();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository(subjects),
        navigatorObserver: observer,
      ));

      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(observer.pushedRoutes.length, greaterThanOrEqualTo(2));
    });
  });

  group('FocusTimerScreen - Hub launch guards (#2386)', () {
    testWidgets('double tap on Weak Areas pushes exactly one practice route',
        (tester) async {
      final gate = Completer<void>();
      final observer = TestNavigatorObserver();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService:
            _GatedMasteryGraphService(gate, [_makeWeakState(topicId: 't1')]),
        questionRepo: _FakeQuestionRepository([
          _makeQuestion(id: 'q1', subjectId: 's1', topicId: 't1'),
        ]),
        navigatorObserver: observer,
      ));
      observer.reset();

      final weakAreas = find.widgetWithText(OutlinedButton, 'Weak Areas');
      // Two taps before any rebuild: only the in-flight latch can stop
      // the second launch from stacking another route.
      await tester.tap(weakAreas);
      await tester.tap(weakAreas);
      await tester.pump();

      expect(tester.widget<OutlinedButton>(weakAreas).onPressed, isNull);

      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        observer.pushedRoutes
            .where((r) => r.settings.name == AppRoutes.practiceSession),
        hasLength(1),
      );
    });

    testWidgets('a failed stats read shows the error card, not zeros (#4007)',
        (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        timerService: _FailingStatsTimerService(),
      ));

      expect(find.text('Something went wrong'), findsOneWidget);
    });

    testWidgets('double tap on Spaced Repetition pushes exactly one practice route',
        (tester) async {
      final gate = Completer<void>();
      final observer = TestNavigatorObserver();
      final srService = _GatedSpacedRepetitionService(gate, [
        _makeQuestion(id: 'q1', subjectId: 's1', topicId: 't1'),
      ]);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        srService: srService,
        navigatorObserver: observer,
      ));
      observer.reset();

      final srButton = find.widgetWithText(OutlinedButton, 'Spaced Repetition');
      await tester.ensureVisible(srButton);
      await tester.tap(srButton);
      await tester.tap(srButton);
      await tester.pump();

      expect(tester.widget<OutlinedButton>(srButton).onPressed, isNull);

      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(srService.practiceCallCount, 1);
      expect(
        observer.pushedRoutes
            .where((r) => r.settings.name == AppRoutes.practiceSession),
        hasLength(1),
      );
    });
  });

  group('FocusTimerScreen - Practice route returns (#622, #1281)', () {
    testWidgets('returning from a practice route reloads the summary stats (#622)',
        (tester) async {
      final timerService = _FakeStudyTimerService();
      final question = _makeQuestion(id: 'q1', subjectId: 's1', topicId: 't1');
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        srService: _FakeSpacedRepetitionService([question]),
        timerService: timerService,
      ));
      final statsCallsBefore = timerService.todayStatsCalls;
      expect(statsCallsBefore, greaterThan(0));

      final srButton = find.widgetWithText(OutlinedButton, 'Spaced Repetition');
      await tester.ensureVisible(srButton);
      await tester.tap(srButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Routed'), findsOneWidget);

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(timerService.todayStatsCalls, greaterThan(statsCallsBefore));
    });

    testWidgets('spaced repetition tile and button both open spaced repetition sessions (#1281)',
        (tester) async {
      final observer = TestNavigatorObserver();
      final question = _makeQuestion(id: 'q1', subjectId: 's1', topicId: 't1');
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        srService: _FakeSpacedRepetitionService([question]),
        navigatorObserver: observer,
      ));
      observer.reset();

      List<PracticeSessionArgs> practiceArgs() => observer.pushedRoutes
          .map((route) => route.settings.arguments)
          .whereType<PracticeSessionArgs>()
          .toList();

      // Subject sheet tile.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final srTile = find.widgetWithText(ListTile, 'Spaced Repetition');
      await tester.ensureVisible(srTile);
      await tester.tap(srTile);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(practiceArgs(), hasLength(1));
      expect(practiceArgs().single.isSpacedRepetition, isTrue);

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      // Bottom button.
      final srButton = find.widgetWithText(OutlinedButton, 'Spaced Repetition');
      await tester.ensureVisible(srButton);
      await tester.tap(srButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(practiceArgs(), hasLength(2));
      expect(practiceArgs()[1].isSpacedRepetition, isTrue);
    });
  });

  group('FocusTimerScreen - Daily Cap', () {
    testWidgets('shows daily cap warning with cancel and continue', (tester) async {
      final timerService = _FakeStudyTimerService(
        dailyCapMinutes: 120,
        remainingCapMinutes: 10,
      );
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        timerService: timerService,
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Daily Cap Warning'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Continue Anyway'), findsOneWidget);

      // Cancel stays on setup
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Focus for 25 minutes'), findsOneWidget);
      expect(timerService.hasActiveSession, isFalse);
    });

    testWidgets('daily cap continue anyway starts session', (tester) async {
      final timerService = _FakeStudyTimerService(
        dailyCapMinutes: 120,
        remainingCapMinutes: 10,
      );
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        timerService: timerService,
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Continue Anyway'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(FocusTimerWidget), findsOneWidget);
      expect(timerService.hasActiveSession, isTrue);
    });

    testWidgets('warns when the student is already over the cap', (tester) async {
      // Cap 60 with 70 min already studied/planned: remaining is
      // negative, and the warning must still show (#1457).
      final timerService = _FakeStudyTimerService(
        dailyCapMinutes: 60,
        remainingCapMinutes: -10,
      );
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        timerService: timerService,
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Daily Cap Warning'), findsOneWidget);
      expect(timerService.hasActiveSession, isFalse);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('shows no warning when no cap is configured', (tester) async {
      final timerService = _FakeStudyTimerService(dailyCapMinutes: 0);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        timerService: timerService,
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Daily Cap Warning'), findsNothing);
      expect(timerService.hasActiveSession, isTrue);
    });
  });

  group('FocusTimerScreen - Subject Picker', () {
    testWidgets('shows subject picker dropdown when subjects loaded', (tester) async {
      final subjects = [
        Subject(id: 's1', name: 'Math'),
        Subject(id: 's2', name: 'Physics'),
      ];
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository(subjects),
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Select Subject'), findsOneWidget);
    });

    testWidgets('shows hint text when no subjects', (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Add a subject to track focus by subject.'), findsOneWidget);
    });
  });

  group('FocusTimerScreen - Preselected Parameters', () {
    testWidgets('preselectedSubjectId is passed to session start', (tester) async {
      final timerService = _FakeStudyTimerService();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(preselectedSubjectId: 'subj-1'),
        subjectRepo: _FakeSubjectRepository([]),
        timerService: timerService,
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(timerService.currentSession?.subjectId, 'subj-1');
    });

    testWidgets('preselected topic is kept while the subject is unchanged (#2385)',
        (tester) async {
      final timerService = _FakeStudyTimerService();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(
          preselectedSubjectId: 's1',
          preselectedTopicId: 't1',
        ),
        subjectRepo: _FakeSubjectRepository([
          Subject(id: 's1', name: 'Math'),
          Subject(id: 's2', name: 'Physics'),
        ]),
        timerService: timerService,
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(timerService.currentSession?.subjectId, 's1');
      expect(timerService.currentSession?.topicId, 't1');
    });

    testWidgets('switching subject drops the preselected topic from the started session (#2385)',
        (tester) async {
      final timerService = _FakeStudyTimerService();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(
          preselectedSubjectId: 's1',
          preselectedTopicId: 't1',
        ),
        subjectRepo: _FakeSubjectRepository([
          Subject(id: 's1', name: 'Math'),
          Subject(id: 's2', name: 'Physics'),
        ]),
        timerService: timerService,
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Pick another subject than the one the lesson preselected.
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Physics').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(timerService.currentSession?.subjectId, 's2');
      expect(timerService.currentSession?.topicId, isNull);
    });
  });

  group('FocusTimerScreen - subjects init race & student id (#853, #855)', () {
    testWidgets('#853 subjects load on first Focus visit once repository init completes', (tester) async {
      final completer = Completer<SubjectRepository>();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        subjectsNotifier: _DelayedSubjectsNotifier(completer),
      ));
      // Repository still initializing: subjects are not there yet.
      expect(find.text('Mathematics'), findsNothing);

      completer.complete(_FakeSubjectRepository([
        Subject(id: 's1', name: 'Mathematics'),
      ]));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('No subjects yet'), findsNothing);
    });

    testWidgets('#853 repository init failure shows error/retry, not the empty state', (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        subjectsNotifier: _FailingSubjectsNotifier(),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No subjects yet'), findsNothing);
    });

    testWidgets('#855 focus session is started with the current student id', (tester) async {
      final timerService = _FakeStudyTimerService();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        timerService: timerService,
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(timerService.currentSession, isNotNull);
      expect(timerService.currentSession!.studentId, 'test-student');
      expect(timerService.currentSession!.studentId, isNotEmpty);
    });
  });

  group('FocusTimerScreen - Break View', () {
    testWidgets('break view appears after session complete', (tester) async {
      final timerService = _FakeStudyTimerService();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        timerService: timerService,
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Mark Complete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Break Time!'), findsOneWidget);
      expect(find.byIcon(Icons.self_improvement), findsOneWidget);
    });
  });

  group('FocusTimerScreen - Lesson practice topic (#2638)', () {
    Future<void> startQuickPractice(WidgetTester tester) async {
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);
    }

    testWidgets('inline practice receives the preselected topic when the subject matches',
        (tester) async {
      final focusPracticeService = _FakeFocusPracticeService([]);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(
          preselectedSubjectId: 's1',
          preselectedTopicId: 't1',
          preselectedTopicTitle: 'Algebra',
        ),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        focusPracticeService: focusPracticeService,
      ));

      expect(find.text('Lesson Practice: Algebra'), findsOneWidget);
      await startQuickPractice(tester);

      // The topic filter is no longer dead: the preselected topic reaches
      // the service that filters before applying its limit.
      expect(focusPracticeService.lastTopicId, 't1');
      expect(focusPracticeService.lastSubjectIds, ['s1']);
    });

    testWidgets('inline practice does not receive the topic for a different subject',
        (tester) async {
      final focusPracticeService = _FakeFocusPracticeService([]);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(
          preselectedSubjectId: 's2',
          preselectedTopicId: 't2',
          preselectedTopicTitle: 'Geometry',
        ),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        focusPracticeService: focusPracticeService,
      ));

      await startQuickPractice(tester);

      // The topic belongs to the lesson subject, not to the practiced one.
      expect(focusPracticeService.lastTopicId, isNull);
      expect(focusPracticeService.lastSubjectIds, ['s1']);
    });
  });

  group('FocusTimerScreen - Inline Practice Mastery Delta', () {
    Question singleChoiceQuestion() {
      return Question(
        id: 'q1',
        text: 'What is 2 + 2?',
        type: QuestionType.singleChoice,
        subjectId: 's1',
        topicId: 't1',
        options: const ['Four', 'Five'],
        markscheme: Markscheme(questionId: 'q1', correctAnswer: 'Four'),
        createdAt: _now,
        updatedAt: _now,
      );
    }

    MasteryState halfAccuracyTopic() {
      return MasteryState(
        studentId: 'test-student',
        topicId: 't1',
        accuracy: 0.5,
        lastAttempt: _now,
        lastUpdated: _now,
      );
    }

    Future<void> answerAndCompleteInlinePractice(WidgetTester tester) async {
      // Answer the single question, then finish and close the practice.
      await tester.tap(find.text('Four'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.widgetWithText(FilledButton, 'Close'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('per-subject inline practice reports a real mastery delta, not absolute accuracy',
        (tester) async {
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FakeMasteryGraphService([halfAccuracyTopic()]),
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      // Open the subject options sheet and start inline (quick) practice.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // The session-type selector also renders a "Quick Practice" chip,
      // so target the sheet's ListTile specifically.
      final quickPracticeTile = find.widgetWithText(ListTile, 'Quick Practice');
      expect(quickPracticeTile, findsOneWidget);

      await tester.tap(quickPracticeTile);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(InlinePracticeWidget), findsOneWidget);
      await answerAndCompleteInlinePractice(tester);

      // The topic stayed at 0.5 accuracy: the delta must be ~0, not +50%.
      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data?.data, isNotNull);
      expect(latest.data!.data!.masteryChanges['t1'], closeTo(0.0, 1e-9));

      expect(find.text('Mastery Change'), findsOneWidget);
      expect(find.text('t1: +0.0%'), findsOneWidget);
      expect(find.text('t1: +50.0%'), findsNothing);
    });

    testWidgets('inline practice mastery delta reflects the accuracy change during practice',
        (tester) async {
      final weakTopics = [halfAccuracyTopic()];
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _MutableMasteryGraphService(weakTopics),
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      // Start inline practice: the pre-practice snapshot captures 0.5.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      await tester.tap(find.text('Four'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      // The practice improved the topic's accuracy from 0.5 to 0.8.
      weakTopics
        ..clear()
        ..add(MasteryState(
          studentId: 'test-student',
          topicId: 't1',
          accuracy: 0.8,
          lastAttempt: _now,
          lastUpdated: _now,
        ));

      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      // The delta must be the 0.3 improvement, not the 0.8 absolute accuracy.
      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data?.data, isNotNull);
      expect(latest.data!.data!.masteryChanges['t1'], closeTo(0.3, 1e-9));

      expect(find.text('t1: +30.0%'), findsOneWidget);
      expect(find.text('t1: +80.0%'), findsNothing);
    });

    testWidgets('mastery deltas cover improved, regressed and newly weak topics (#1619)',
        (tester) async {
      MasteryState stateFor(String topicId, double accuracy) => MasteryState(
            studentId: 'test-student',
            topicId: topicId,
            accuracy: accuracy,
            lastAttempt: _now,
            lastUpdated: _now,
          );
      // Before practice: t1 weak (0.5), t2 strong (0.85).
      final topics = [stateFor('t1', 0.5), stateFor('t2', 0.85)];
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _MutableMasteryGraphService(topics),
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      await tester.tap(find.text('Four'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      // After practice: t1 improved past the weak threshold (0.5 -> 0.8),
      // t2 regressed into weak territory (0.85 -> 0.6), and t3 became
      // weak with no pre-practice baseline (0.4, newly present).
      topics
        ..clear()
        ..addAll([stateFor('t1', 0.8), stateFor('t2', 0.6), stateFor('t3', 0.4)]);

      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data, isNotNull);
      final changes = latest.data!.data!.masteryChanges;
      // Improved past 0.7: positive delta is kept, not lost.
      expect(changes['t1'], closeTo(0.3, 1e-9));
      // Regressed from above the weak threshold: negative delta.
      expect(changes['t2'], closeTo(-0.25, 1e-9));
      // Newly weak with no baseline: no fabricated +0.4 "improvement".
      expect(changes.containsKey('t3'), isFalse);
    });

    testWidgets('failed mastery capture emits no deltas from stale baselines (#1619)',
        (tester) async {
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FailFirstCaptureMasteryGraphService([halfAccuracyTopic()]),
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      await answerAndCompleteInlinePractice(tester);

      // Non-silent unknown state (#1152): a failed capture is surfaced to
      // the student, not turned into an empty success.
      expect(find.text('Mastery changes unavailable for this session'),
          findsOneWidget);
      // The pre-practice capture failed, so there is no baseline: the
      // saved session must not report t1's absolute 0.5 accuracy (or a
      // delta against a previous session's snapshot) as a change.
      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data, isNotNull);
      expect(latest.data!.data!.masteryChanges.containsKey('t1'), isFalse);
    });

    testWidgets('double tap on Close persists exactly one focus session (#1153)',
        (tester) async {
      final gate = Completer<void>();
      final focusSessionRepo = _DelayedFocusSessionRepository(gate: gate);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FakeMasteryGraphService([halfAccuracyTopic()]),
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      await tester.tap(find.text('Four'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      final closeButton = find.widgetWithText(FilledButton, 'Close');
      expect(closeButton, findsOneWidget);
      await tester.tap(closeButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      // First save is now in flight behind the gate.
      expect(focusSessionRepo.saveAttempts, 1);

      // Second tap while the save is in flight must not save again.
      await tester.tap(closeButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(focusSessionRepo.saveAttempts, 1);

      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(focusSessionRepo.saveAttempts, 1);
      expect(focusSessionRepo.saved, isNotNull);
    });

    testWidgets('a topic that only appears after practice produces no mastery delta (#619)',
        (tester) async {
      final weakTopics = <MasteryState>[];
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _MutableMasteryGraphService(weakTopics),
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      // Nothing is weak when practice starts: the before-snapshot is empty.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      await tester.tap(find.text('Four'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      // The topic becomes weak during the session: it was never measured
      // before, so its absolute accuracy must not be reported as a gain.
      weakTopics.add(MasteryState(
        studentId: 'test-student',
        topicId: 't1',
        accuracy: 0.65,
        lastAttempt: _now,
        lastUpdated: _now,
      ));

      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data?.data, isNotNull);
      expect(latest.data!.data!.masteryChanges.containsKey('t1'), isFalse);
      expect(find.textContaining('t1: '), findsNothing);
    });

    testWidgets('closing inline practice early drops the captured baseline (#619)',
        (tester) async {
      final focusSessionRepo = _FakeFocusSessionRepository();
      final mastery = _ScriptedMasteryGraphService([
        // Baseline capture for the first practice.
        Result.success([halfAccuracyTopic()]),
        // Baseline capture for the second practice fails: the stale
        // baseline from the first must not be reused.
        Result.failure('mastery unavailable'),
        // Completion of the second practice.
        Result.success([
          MasteryState(
            studentId: 'test-student',
            topicId: 't1',
            accuracy: 0.2,
            lastAttempt: _now,
            lastUpdated: _now,
          ),
        ]),
      ]);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: mastery,
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
        // No onboarding card: its close button would make the inline
        // practice close ambiguous.
        settings: SettingsBox(sessionDurationMinutes: 25, firstFocusVisit: false),
      ));

      // First practice captures 0.5, then is closed early.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(find.byType(InlinePracticeWidget), findsNothing);

      // Second practice: capture fails, completion sees 0.2. The dropped
      // baseline means no delta, not 0.2 - 0.5.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);
      await answerAndCompleteInlinePractice(tester);

      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data?.data, isNotNull);
      expect(latest.data!.data!.masteryChanges.containsKey('t1'), isFalse);
    });

    testWidgets('inline practice completion surfaces session save failure',
        (tester) async {
      final focusSessionRepo = _FailingFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FakeMasteryGraphService([halfAccuracyTopic()]),
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      // Start inline practice.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      await answerAndCompleteInlinePractice(tester);

      // The save was attempted but failed; the user is told instead of
      // the session being silently lost.
      expect(focusSessionRepo.saveAttempts, 1);
      expect(find.text('Something went wrong'), findsOneWidget);
      // A failed save must never be published as the latest practice in
      // the summary card (#2018).
      expect(find.byType(PracticePerformanceCard), findsNothing);
    });

    testWidgets('failed save offers a retry that publishes the session once it persists (#1165)',
        (tester) async {
      final focusSessionRepo = _RetryOnceFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FakeMasteryGraphService([halfAccuracyTopic()]),
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      // Start inline practice and complete it: the first save fails.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      await answerAndCompleteInlinePractice(tester);

      expect(focusSessionRepo.saveAttempts, 1);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.byType(PracticePerformanceCard), findsNothing);

      // The failure is retryable; a successful retry publishes it.
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(focusSessionRepo.saveAttempts, 2);
      expect(focusSessionRepo.saved, isNotNull);
      expect(find.byType(PracticePerformanceCard), findsOneWidget);
    });

    testWidgets('inline practice completion saves the real elapsed window and subject ids',
        (tester) async {
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FakeMasteryGraphService([halfAccuracyTopic()]),
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      // Start inline practice.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      // Keep the real wall-clock window the practice ran in.
      final started = DateTime.now();
      await answerAndCompleteInlinePractice(tester);
      final finished = DateTime.now();

      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data?.data, isNotNull);
      final session = latest.data!.data!;
      // The persisted window must be the actual practice window, not a
      // hardcoded 5 minutes: startTime is recent and durationMinutes is
      // derived from it.
      expect(
        session.startTime.isAfter(started.subtract(const Duration(seconds: 1))),
        isTrue,
      );
      expect(
        finished.difference(session.startTime) < const Duration(minutes: 1),
        isTrue,
      );
      expect(
        session.durationMinutes,
        session.endTime!.difference(session.startTime).inMinutes,
      );
      // The subject field holds the practiced subject id, never the
      // per-topic ids the breakdown was built from.
      expect(session.subjectIds, ['s1']);
      expect(session.subjectIds, isNot(contains('t1')));
      // A successful save is published in the summary card (#2018).
      expect(find.byType(PracticePerformanceCard), findsOneWidget);
    });

    testWidgets('inline practice completion records plan activity once with answered count (#2158)',
        (tester) async {
      final orchestrator = _FakePlanAdherenceOrchestrator();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FakeMasteryGraphService([halfAccuracyTopic()]),
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        planOrchestrator: orchestrator,
      ));

      // Start inline practice and answer the single question.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      await answerAndCompleteInlinePractice(tester);

      // Exactly one adherence record, carrying the answered question count
      // and a non-zero elapsed window.
      expect(orchestrator.recordActivityCalls, 1);
      expect(orchestrator.lastActualQuestions, 1);
      expect(orchestrator.lastActualMinutes, greaterThanOrEqualTo(1));
      expect(orchestrator.lastStudentId, 'test-student');
    });

    testWidgets('double tap on Close during delayed save persists exactly one session (#2700)',
        (tester) async {
      final focusSessionRepo = _DelayedFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FakeMasteryGraphService([halfAccuracyTopic()]),
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      // Start inline practice.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      // Answer and finish — but do not close yet, the save must be
      // blocked in flight when the second tap lands.
      await tester.tap(find.text('Four'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      final closeFinder = find.widgetWithText(FilledButton, 'Close');
      expect(closeFinder, findsOneWidget);

      // First tap starts the (gated) save.
      await tester.tap(closeFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(focusSessionRepo.saveAttempts, 1);
      expect(tester.widget<FilledButton>(closeFinder).onPressed, isNull);

      // Second tap while the save is still in flight must be a no-op.
      await tester.tap(closeFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(focusSessionRepo.saveAttempts, 1);

      // Let the save finish: exactly one session, with the mastery
      // delta computed from the real pre-practice baseline (0.5 -> 0.5).
      focusSessionRepo.saveGate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(focusSessionRepo.saveAttempts, 1);
      expect(focusSessionRepo.saved, hasLength(1));
      expect(focusSessionRepo.saved.single.masteryChanges['t1'], closeTo(0.0, 1e-9));
    });

    testWidgets('popping the screen during completion still persists the session once (#1620)',
        (tester) async {
      final mastery = _SecondCallGatedMasteryGraphService([halfAccuracyTopic()]);
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: mastery,
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      // Start inline practice: the first getAllTopicMastery call (baseline
      // snapshot) resolves immediately.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      await tester.tap(find.text('Four'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      // Close starts the completion, which blocks on the second
      // getAllTopicMastery call.
      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pump();
      expect(mastery.callCount, 2);

      // The screen is popped while the completion is still in flight.
      await tester.pumpWidget(const SizedBox());

      mastery.gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      // The completed practice was persisted exactly once even though
      // the widget was gone before the save ran.
      expect(tester.takeException(), isNull);
      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data?.data, isNotNull);
      expect(latest.data!.data!.questionsAnswered, 1);
    });

    testWidgets('completion snapshots subject and start time before its awaits (#1620)',
        (tester) async {
      final mastery = _SecondCallGatedMasteryGraphService([halfAccuracyTopic()]);
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: mastery,
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
        settings: SettingsBox(firstFocusVisit: false, sessionDurationMinutes: 25),
      ));

      // Start inline practice.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      await tester.tap(find.text('Four'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      // Close starts the completion, which blocks on the second
      // getAllTopicMastery call.
      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pump();
      expect(mastery.callCount, 2);

      // The X clears the live practice state while the completion is
      // still in flight; the persisted session must keep the snapshot
      // taken at Close instead of a subject-less, 0-minute session.
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();

      mastery.gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data?.data, isNotNull);
      expect(latest.data!.data!.subjectIds, ['s1']);
    });

    testWidgets('inline header and saved session use the selected session type, not Quick Practice (#1879)',
        (tester) async {
      final focusSessionRepo = _FakeFocusSessionRepository();
      final focusPracticeService = _FakeFocusPracticeService([singleChoiceQuestion()]);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FakeMasteryGraphService([halfAccuracyTopic()]),
        focusPracticeService: focusPracticeService,
        focusSessionRepo: focusSessionRepo,
      ));

      // Select the Weak Areas strategy in the Study Hub before starting
      // inline practice from the subject sheet: that strategy is what
      // loads the questions and what the saved session records.
      final weakAreasChip = find.widgetWithText(ChoiceChip, 'Weak Areas');
      await tester.ensureVisible(weakAreasChip);
      await tester.pumpAndSettle();
      await tester.tap(weakAreasChip);
      await tester.pump();

      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      // The header names the strategy that actually loaded the questions
      // instead of a hardcoded Quick Practice.
      expect(find.text('Weak Areas — Math'), findsOneWidget);
      expect(find.text('Quick Practice'), findsNothing);
      expect(focusPracticeService.lastSessionType, FocusSessionType.weakAreaAttack);

      await answerAndCompleteInlinePractice(tester);

      // The persisted FocusSession records the same strategy.
      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data?.data, isNotNull);
      expect(latest.data!.data!.sessionType, FocusSessionType.weakAreaAttack);
    });

    MasteryState stateFor(String topicId, double accuracy) => MasteryState(
          studentId: 'test-student',
          topicId: topicId,
          accuracy: accuracy,
          lastAttempt: _now,
          lastUpdated: _now,
        );

    Future<void> startInlinePractice(WidgetTester tester) async {
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);
    }

    Future<void> finishInlinePractice(WidgetTester tester) async {
      await tester.tap(find.text('Four'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('topic breakdown attaches each topic mastery delta (#1432)',
        (tester) async {
      Question optionQuestion({
        required String id,
        required String topicId,
        required List<String> options,
      }) {
        return Question(
          id: id,
          text: 'Question $id',
          type: QuestionType.singleChoice,
          subjectId: 's1',
          topicId: topicId,
          options: options,
          markscheme: Markscheme(questionId: id, correctAnswer: options.first),
          createdAt: _now,
          updatedAt: _now,
        );
      }

      final weakTopics = [
        MasteryState(
          studentId: 'test-student',
          topicId: 't1',
          accuracy: 0.5,
          lastAttempt: _now,
          lastUpdated: _now,
        ),
        MasteryState(
          studentId: 'test-student',
          topicId: 't2',
          accuracy: 0.4,
          lastAttempt: _now,
          lastUpdated: _now,
        ),
      ];
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _MutableMasteryGraphService(weakTopics),
        focusPracticeService: _FakeFocusPracticeService([
          optionQuestion(id: 'q1', topicId: 't1', options: const ['Four', 'Five']),
          optionQuestion(id: 'q2', topicId: 't2', options: const ['Paris', 'Rome']),
        ]),
        focusSessionRepo: focusSessionRepo,
      ));

      // Start inline practice from the subject sheet.
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(InlinePracticeWidget), findsOneWidget);

      // First question belongs to t1, then advance.
      await tester.tap(find.text('Four'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Next'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Second question belongs to t2, then finish.
      await tester.tap(find.text('Paris'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      // After practice t1 improved 0.5 -> 0.8; t2 is unchanged at 0.4.
      weakTopics
        ..clear()
        ..add(MasteryState(
          studentId: 'test-student',
          topicId: 't1',
          accuracy: 0.8,
          lastAttempt: _now,
          lastUpdated: _now,
        ))
        ..add(MasteryState(
          studentId: 'test-student',
          topicId: 't2',
          accuracy: 0.4,
          lastAttempt: _now,
          lastUpdated: _now,
        ));

      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      final latest = await focusSessionRepo.getLatest('test-student');
      final session = latest.data!.data!;
      expect(session.topicBreakdown['t1']!.masteryDelta, closeTo(0.3, 1e-9));
      expect(session.topicBreakdown['t2']!.masteryDelta, closeTo(0.0, 1e-9));

      // The card renders the delta for the changed topic only.
      expect(find.text('+30.0%'), findsOneWidget);
      expect(find.text('+0.0%'), findsNothing);
    });

    testWidgets('mastery delta includes a topic that improved out of the weak list (#2645)',
        (tester) async {
      final masteryGraph = _MutableMasteryGraphService([halfAccuracyTopic()]);
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: masteryGraph,
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      await startInlinePractice(tester);
      await finishInlinePractice(tester);

      // The topic improved from 0.5 to 0.8 and is no longer weak, so the
      // weak list no longer contains it.
      masteryGraph.weakTopics.clear();
      masteryGraph.allTopics = [stateFor('t1', 0.8)];

      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data, isNotNull);
      // The real 0.3 improvement is reported even though the topic left
      // the weak list.
      expect(latest.data!.data!.masteryChanges['t1'], closeTo(0.3, 1e-9));
      expect(find.text('t1: +30.0%'), findsOneWidget);
    });

    testWidgets('no mastery delta is fabricated for a topic without a captured baseline (#2645)',
        (tester) async {
      // The topic was not weak before practice, so no baseline exists.
      final masteryGraph = _MutableMasteryGraphService([]);
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: masteryGraph,
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      await startInlinePractice(tester);
      await finishInlinePractice(tester);

      // After practice it is weak at 0.8; without a baseline its absolute
      // accuracy must not be reported as a delta from an invented 0.0.
      masteryGraph.weakTopics.add(stateFor('t1', 0.8));

      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data, isNotNull);
      expect(latest.data!.data!.masteryChanges, isEmpty);
      expect(find.text('Mastery Change'), findsNothing);
      expect(find.text('t1: +80.0%'), findsNothing);
    });

    testWidgets('failed baseline capture leaves masteryChanges empty (#2645)',
        (tester) async {
      final masteryGraph =
          _FailingBaselineMasteryGraphService([stateFor('t1', 0.8)]);
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: masteryGraph,
        focusPracticeService: _FakeFocusPracticeService([singleChoiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
      ));

      await startInlinePractice(tester);
      await finishInlinePractice(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data, isNotNull);
      expect(latest.data!.data!.masteryChanges, isEmpty);
      // Without a baseline the after-state is never even read: only the
      // failed baseline capture hit the all-topic read.
      expect(masteryGraph.allTopicReads, 1);
      expect(find.text('Mastery Change'), findsNothing);
    });
  });

  group('FocusTimerScreen - Review due session type and inline close (#2196, #2198)', () {
    Question practiceQuestion() {
      return Question(
        id: 'q1',
        text: 'What is 2 + 2?',
        type: QuestionType.singleChoice,
        subjectId: 's1',
        topicId: 't1',
        options: const ['Four', 'Five'],
        // Inline practice grades through LlmAnswerEvaluator.gradeQuestion,
        // which returns null (ungraded) without a markscheme - the tests
        // then never reach the summary they exercise.
        markscheme: Markscheme(questionId: 'q1', correctAnswer: 'Four'),
        createdAt: _now,
        updatedAt: _now,
      );
    }

    Future<void> startInlinePractice(WidgetTester tester) async {
      await tester.tap(find.text('Math'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ListTile, 'Quick Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<void> answerOnlyQuestion(WidgetTester tester) async {
      await tester.tap(find.text('Four'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Submit Answer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('Review due questions serves spaced repetition regardless of the chip (#2196)',
        (tester) async {
      final focusPractice = _FakeFocusPracticeService([practiceQuestion()]);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        srService: _FakeSpacedRepetitionService([
          _makeQuestion(id: 'due1', subjectId: 's1', topicId: 't1'),
        ]),
        focusPracticeService: focusPractice,
        masteryGraphService: _FakeMasteryGraphService([]),
        settings: SettingsBox(firstFocusVisit: false, sessionDurationMinutes: 25),
      ));

      // Quick Practice selected in the chips: the due-questions button
      // must not inherit it.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Quick Practice'));
      await tester.pump();

      await tester.tap(find.text('Review due questions'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      final practice =
          tester.widget<InlinePracticeWidget>(find.byType(InlinePracticeWidget));
      expect(practice.sessionType, FocusSessionType.spacedRepetition);
      expect(focusPractice.lastSessionType, FocusSessionType.spacedRepetition);

      // The chip selection itself is untouched for the normal flow.
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      final quickChip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, 'Quick Practice'));
      expect(quickChip.selected, isTrue);
    });

    testWidgets('subject practice keeps the chip session type (#2196)',
        (tester) async {
      final focusPractice = _FakeFocusPracticeService([practiceQuestion()]);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        focusPracticeService: focusPractice,
        masteryGraphService: _FakeMasteryGraphService([]),
        settings: SettingsBox(firstFocusVisit: false, sessionDurationMinutes: 25),
      ));

      await tester.tap(find.widgetWithText(ChoiceChip, 'Weak Areas'));
      await tester.pump();

      await startInlinePractice(tester);

      final practice =
          tester.widget<InlinePracticeWidget>(find.byType(InlinePracticeWidget));
      expect(practice.sessionType, FocusSessionType.weakAreaAttack);
      expect(focusPractice.lastSessionType, FocusSessionType.weakAreaAttack);
    });

    testWidgets('X on the completed practice summary persists the FocusSession once (#2198)',
        (tester) async {
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FakeMasteryGraphService([]),
        focusPracticeService: _FakeFocusPracticeService([practiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
        settings: SettingsBox(firstFocusVisit: false, sessionDurationMinutes: 25),
      ));

      await startInlinePractice(tester);
      await answerOnlyQuestion(tester);
      expect(find.widgetWithText(FilledButton, 'Close'), findsOneWidget);

      // The header X is the always-visible close: after the summary it
      // must persist what Close would.
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(focusSessionRepo.saveCount, 1);
      final latest = await focusSessionRepo.getLatest('test-student');
      expect(latest.data?.data, isNotNull);
      expect(latest.data!.data!.questionsAnswered, 1);
      expect(find.byType(InlinePracticeWidget), findsNothing);
    });

    testWidgets('a saved inline practice is in the study history at once '
        '(#1724)', (tester) async {
      if (!Hive.isAdapterRegistered(SessionAdapter().typeId)) {
        Hive.registerAdapter(SessionAdapter());
      }
      // Boxes in memory: no file IO inside the fake clock.
      final rows = await Hive.openBox<String>(
        HiveBoxNames.focusSessions,
        bytes: Uint8List(0),
      );
      final sessions = await Hive.openBox<Session>(
        HiveBoxNames.sessionsTyped,
        bytes: Uint8List(0),
      );
      await Hive.openBox<int>(HiveBoxNames.dbVersion, bytes: Uint8List(0));
      addTearDown(Hive.close);
      final timerService = _FakeStudyTimerService();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FakeMasteryGraphService([]),
        focusPracticeService: _FakeFocusPracticeService([practiceQuestion()]),
        focusSessionRepo: FocusSessionRepository()..attachBox(rows),
        timerService: timerService,
        settings: SettingsBox(firstFocusVisit: false, sessionDurationMinutes: 25),
      ));
      await startInlinePractice(tester);
      await answerOnlyQuestion(tester);
      final statsBefore = timerService.todayStatsCalls;

      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(rows, hasLength(1));
      expect(sessions.values.map((s) => s.questionsAnswered), [1]);
      expect(timerService.todayStatsCalls, greaterThan(statsBefore));
    });

    testWidgets('Close on the summary persists exactly one FocusSession (#2198)',
        (tester) async {
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FakeMasteryGraphService([]),
        focusPracticeService: _FakeFocusPracticeService([practiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
        settings: SettingsBox(firstFocusVisit: false, sessionDurationMinutes: 25),
      ));

      await startInlinePractice(tester);
      await answerOnlyQuestion(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(focusSessionRepo.saveCount, 1);
    });

    testWidgets('X before the summary still discards without a FocusSession (#2198)',
        (tester) async {
      final focusSessionRepo = _FakeFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        masteryGraphService: _FakeMasteryGraphService([]),
        focusPracticeService: _FakeFocusPracticeService([practiceQuestion()]),
        focusSessionRepo: focusSessionRepo,
        settings: SettingsBox(firstFocusVisit: false, sessionDurationMinutes: 25),
      ));

      await startInlinePractice(tester);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(focusSessionRepo.saveCount, 0);
      expect(find.byType(InlinePracticeWidget), findsNothing);
    });
  });

  group('FocusTimerScreen - timer load/cap/teardown/list (#425, #427, #429, #430)', () {
    testWidgets('#425 due counts load on first open without interaction',
        (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        srService: _FakeSpacedRepetitionService(
            [_makeQuestion(id: 'q1', subjectId: 's1', topicId: 't1')]),
      ));

      final srButton = find.widgetWithText(OutlinedButton, 'Spaced Repetition');
      expect(srButton, findsOneWidget);
      expect(tester.widget<OutlinedButton>(srButton).onPressed, isNotNull);
      expect(find.text('Review due questions'), findsOneWidget);
    });

    testWidgets('#427 daily-cap warning shows exactly at the cap',
        (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        timerService: _FakeStudyTimerService(
            dailyCapMinutes: 120, remainingCapMinutes: 0),
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Daily Cap Warning'), findsOneWidget);
    });

    testWidgets('#427 no warning dialog when no cap is set', (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Daily Cap Warning'), findsNothing);
      expect(find.text('Mark Complete'), findsOneWidget);
    });

    testWidgets('#429 failed completion shows error and keeps active view',
        (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        timerService: _FailingCompleteTimerService(),
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Mark Complete'), findsOneWidget);

      await tester.tap(find.text('Mark Complete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Failed to save session: Disk full'), findsOneWidget);
      expect(find.text('Mark Complete'), findsOneWidget);
    });

    testWidgets('#429 failed cancel keeps the route on back navigation',
        (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        timerService: _FailingCancelTimerService(),
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Mark Complete'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('End focus session?'), findsOneWidget);

      await tester.tap(find.text('End Session'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Failed to save session: Disk full'), findsOneWidget);
      expect(find.text('Mark Complete'), findsOneWidget);
    });

    testWidgets('#430 subject created from hub appears after returning',
        (tester) async {
      final repo = _GrowingSubjectRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: repo,
      ));
      expect(find.text('No subjects yet'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Add Subject'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Routed'), findsOneWidget);

      repo.add(Subject(id: 's1', name: 'Biology'));
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Biology'), findsOneWidget);
      expect(find.text('No subjects yet'), findsNothing);
    });

    testWidgets('shows a subject that was added on another tab', (tester) async {
      final repo = _GrowingSubjectRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: repo,
      ));

      repo.add(Subject(id: 's1', name: 'Biology'));
      ProviderScope.containerOf(tester.element(find.byType(FocusTimerScreen)))
          .read(subjectsRevisionProvider.notifier)
          .state++;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Biology'), findsOneWidget);
    });

    testWidgets('in 1999 the timer comes first and both modes have a name',
        (tester) async {
      final theme = AppTheme.archive1999Theme(brightness: Brightness.dark);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Biology')]),
        theme: theme,
      ));
      expect(find.text('Focus for 25 minutes'), findsOneWidget);
      expect(find.byType(Switch), findsNothing);

      final modes = find.byType(SegmentedButton<bool>);
      await tester.tap(find.descendant(of: modes, matching: find.text('Practice')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Focus for 25 minutes'), findsNothing);
      expect(find.text('Biology'), findsOneWidget);
    });

    testWidgets('a lesson that sends the student to practice opens practice',
        (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(
          preselectedSubjectId: 's1',
          preselectedTopicId: 't1',
        ),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Biology')]),
        theme: AppTheme.archive1999Theme(brightness: Brightness.dark),
      ));
      expect(find.text('Focus for 25 minutes'), findsNothing);
    });

    testWidgets('due-counts error row keeps Retry visible at 2x text scale on 360dp (#2708)',
        (tester) async {
      tester.view.physicalSize = const Size(360, 1200);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(() {
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // pumpScreen() forces an 800dp-wide surface, so pump manually
      // here to keep the 360dp viewport set above.
      await tester.pumpWidget(_buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        srService: _ThrowingSpacedRepetitionService(),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      // No RenderFlex overflow anywhere on the narrow, large-text layout.
      expect(tester.takeException(), isNull);

      expect(find.text('An error occurred. Please try again.'), findsOneWidget);
      final retry = find.widgetWithText(TextButton, 'Retry');
      expect(retry, findsOneWidget);
      final retryCenter = tester.getCenter(retry);
      expect(retryCenter.dx, lessThanOrEqualTo(360));
      expect(retryCenter.dy, greaterThanOrEqualTo(0));

      // Retry stays tappable / visible.
      await tester.ensureVisible(retry);
      await tester.pump();
      expect(tester.getRect(retry).right, lessThanOrEqualTo(360));
      expect(tester.takeException(), isNull);
    });
  });

  group('FocusTimerScreen - subjects provider async (#1701)', () {
    testWidgets('lists persisted subjects when the provider resolves after first open',
        (tester) async {
      final gate = Completer<void>();
      final repo =
          _FakeSubjectRepository([Subject(id: 's1', name: 'Mathematics')]);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: repo,
        subjectsNotifierFactory: () => _GatedSubjectsNotifier(() => repo, [gate]),
      ));

      // subjectsRepositoryProvider is still AsyncLoading on first read.
      expect(find.text('Mathematics'), findsNothing);

      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Once it resolves, the persisted subject is listed - the hub must
      // not stay on "No subjects yet" forever.
      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('No subjects yet'), findsNothing);
    });

    testWidgets('shows subjects again after the provider is invalidated',
        (tester) async {
      // The real notifier creates a new SubjectRepository on every build,
      // so the rebuild after invalidate must resolve a fresh instance
      // instead of reusing the stale one.
      final firstRepo = _FakeSubjectRepository([]);
      final rebuildRepo =
          _FakeSubjectRepository([Subject(id: 's1', name: 'Biology')]);
      var builds = 0;
      final gates = <Completer<void>>[Completer<void>()..complete()];
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: firstRepo,
        subjectsNotifierFactory: () => _GatedSubjectsNotifier(
          () => builds++ == 0 ? firstRepo : rebuildRepo,
          gates,
        ),
      ));
      expect(find.text('No subjects yet'), findsOneWidget);

      // The provider was invalidated (subject_list_screen retry/mutation
      // paths) and its rebuild is gated.
      final rebuildGate = Completer<void>();
      gates.add(rebuildGate);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FocusTimerScreen)),
        listen: false,
      );
      container.invalidate(subjectsRepositoryProvider);

      // Returning from subject selection reloads the hub.
      await tester.tap(find.widgetWithText(FilledButton, 'Add Subject'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      rebuildGate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Biology'), findsOneWidget);
      expect(find.text('No subjects yet'), findsNothing);
    });

    testWidgets('failed getAll shows the error state instead of the empty state',
        (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FailingSubjectRepository(),
      ));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
      // A failed read must never masquerade as "you have no subjects".
      expect(find.text('No subjects yet'), findsNothing);
    });
  });

  group('FocusTimerScreen - failed loaders render errors, not empty success (#2637)', () {
    testWidgets('failed subject read renders the error card, not the empty state',
        (tester) async {
      final repo = _FlakySubjectRepository([Subject(id: 's1', name: 'Math')]);
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: repo,
      ));

      expect(find.text('No subjects yet'), findsNothing);
      expect(find.text('Something went wrong'), findsOneWidget);
      final retry = find.widgetWithText(FilledButton, 'Retry');
      expect(retry, findsOneWidget);

      // Retry after the repository recovers shows the real subjects.
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(repo.calls, 2);
      expect(find.text('Something went wrong'), findsNothing);
      expect(find.text('Math'), findsOneWidget);
    });

    testWidgets('failed due-count read shows the error row, not zero due',
        (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        srService: _FailingCountsSpacedRepetitionService(),
      ));

      expect(find.text('An error occurred. Please try again.'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);
    });

    testWidgets('failed stats read renders the stats error card, not zeroed stats',
        (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        timerService: _FailingStatsTimerService(),
      ));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);
    });
  });

  group('FocusTimerScreen - focus storage init failure (#2701)', () {
    testWidgets('failed focus storage init shows a specific retryable error and recovers',
        (tester) async {
      final flaky = _FlakyInitFocusSessionRepository();
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        focusSessionFactory: () => flaky,
      ));

      expect(find.text('Focus session storage is unavailable'), findsOneWidget);
      expect(find.text('Something went wrong'), findsNothing);

      final retry = find.widgetWithText(TextButton, 'Retry');
      expect(retry, findsOneWidget);
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(flaky.initCalls, 2);
      expect(find.text('Focus session storage is unavailable'), findsNothing);
    });
  });
  group('FocusTimerScreen - labels follow the theme text styles (#1443)', () {
    testWidgets('hub action labels scale with the theme', (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        srService: _FakeSpacedRepetitionService([
          _makeQuestion(id: 'q1', subjectId: 's1', topicId: 't1'),
        ]),
        theme: _sentinelTextTheme(),
      ));

      // A hardcoded TextStyle(fontSize: 13) would not pick up the theme size.
      expect(_labelWithFontSize('Spaced Repetition', 22), findsOneWidget);
      expect(_labelWithFontSize('Weak Areas', 22), findsOneWidget);
      expect(_labelWithFontSize('Review due questions', 22), findsOneWidget);
    });

    testWidgets('due-counts retry label scales with the theme', (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([Subject(id: 's1', name: 'Math')]),
        srService: _ThrowingSpacedRepetitionService(),
        theme: _sentinelTextTheme(),
      ));

      expect(_labelWithFontSize('Retry', 21), findsOneWidget);
    });

    testWidgets('timer labels scale with the theme', (tester) async {
      await pumpScreen(tester, _buildApp(
        child: const FocusTimerScreen(),
        subjectRepo: _FakeSubjectRepository([]),
        theme: _sentinelTextTheme(),
      ));

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(_labelWithFontSize('Focus for 25 minutes', 23), findsOneWidget);
      expect(
        _labelWithFontSize(
            'Add a subject to track focus by subject.', 24),
        findsOneWidget,
      );
    });
  });
}
