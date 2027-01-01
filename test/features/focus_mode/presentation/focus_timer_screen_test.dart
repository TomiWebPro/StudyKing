import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_type.dart';
import 'package:studyking/features/focus_mode/presentation/focus_timer_screen.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/focus_timer_widget.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/inline_practice_widget.dart';
import 'package:studyking/features/focus_mode/providers/focus_mode_providers.dart' show focusPracticeServiceProvider, focusSessionRepositoryProvider, studyTimerServiceProvider;
import 'package:studyking/features/focus_mode/services/focus_practice_service.dart';
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/core/providers/app_providers.dart' show badgeServiceProvider, planOrchestratorProvider;
import 'package:studyking/core/providers/shared_providers.dart' show settingsProvider, settingsRepositoryProvider;
import 'package:studyking/core/services/badge_service.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/widgets/metric_card.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart' show MasteryState;
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/fakes.dart' show FakeStudentIdService;
import '../../../helpers/navigator_observer_helper.dart';
import 'package:studyking/core/providers/service_providers.dart' show studentIdServiceProvider, studentIdValueProvider;
import 'package:studyking/core/utils/study_utils.dart';

final _today = DateTime.now();

final List<String> _capturedLogs = [];
DebugPrintCallback? _originalDebugPrint;
void _installLogCapture() {
  _capturedLogs.clear();
  _originalDebugPrint = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) _capturedLogs.add(message);
  };
}

void _uninstallLogCapture() {
  debugPrint = _originalDebugPrint ?? debugPrintThrottled;
}

class _FakeSubjectRepo extends SubjectRepository {
  final List<Subject> subjects;
  _FakeSubjectRepo({this.subjects = const []});
  int loads = 0;

  @override
  Future<Result<List<Subject>>> getAll() async {
    loads++;
    return Result.success(subjects);
  }
}

class _TestSubjectsNotifier extends SubjectsRepositoryNotifier {
  final SubjectRepository repo;
  _TestSubjectsNotifier(this.repo);

  @override
  Future<SubjectRepository> build() async {
    state = AsyncValue.data(repo);
    return repo;
  }
}
final _todayStart = DateTime(_today.year, _today.month, _today.day);

class FakeSessionRepository extends SessionRepository {
  final List<Session> _sessions = [];

  @override
  Future<Result<void>> save(String key, Session session) async {
    _sessions.add(session);
    return Result.success(null);
  }

  @override
  Future<Result<List<Session>>> getAll() async => Result.success(List.from(_sessions));

  @override
  Future<Result<Map<String, dynamic>>> getTodayStats({required String studentId, required SessionType? type}) async => Result.success({
    'totalMs': 0,
    'totalSeconds': 0,
    'completedSessions': 0,
    'totalSessions': 0,
    'plannedMinutes': 0,
    'hours': '0.0',
  });
}

class FakeStudyTimerService extends StudyTimerService {
  bool _hasActiveSession = false;
  bool _isPaused = false;
  bool _lifecyclePaused = false;
  int _elapsedSeconds = 0;
  int pauseCalls = 0;
  int resumeCalls = 0;
  int pauseForLifecycleCalls = 0;
  int resumeFromLifecycleCalls = 0;
  Session? _fakeCurrentSession;
  final List<void Function(Session)> _sessionCompleteCallbacks = [];

  FakeStudyTimerService() : super(repository: FakeSessionRepository());

  @override
  bool get hasActiveSession => _hasActiveSession;

  @override
  bool get isPaused => _isPaused || _lifecyclePaused;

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
  Future<Result<bool>> isDailyCapReached(int additionalMinutes) async => Result.success(false);

  @override
  Future<Result<int>> getDailyCapMinutes() async => Result.success(0);

  @override
  Future<Result<Map<String, dynamic>>> getTodayStats({required SessionType? type}) async => Result.success({
    'totalMs': 0,
    'totalSeconds': 0,
    'completedSessions': 0,
    'totalSessions': 0,
    'plannedMinutes': 0,
    'hours': '0.0',
  });

  @override
  Future<Result<int>> getTodayDurationMs() async => Result.success(0);

  @override
  Future<Result<int>> getWeeklyDurationMs({required SessionType? type}) async => Result.success(0);

  @override
  Future<Result<List<Session>>> getRecentSessions({int limit = 10, SessionType? type}) async => Result.success([]);

  @override
  Future<Result<Session?>> getRestorableSession() async => Result.success(null);

  @override
  Future<Result<Session>> adoptSession(Session session) async {
    _hasActiveSession = true;
    _isPaused = false;
    final planned = (session.plannedDurationMinutes ?? 25) * 60;
    final elapsed = DateTime.now().difference(session.startTime).inSeconds;
    _elapsedSeconds = elapsed < 0 ? 0 : (elapsed > planned ? planned : elapsed);
    _fakeCurrentSession = session;
    return Result.success(session);
  }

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
    _lifecyclePaused = false;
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
  Result<void> pauseSession() {
    pauseCalls++;
    _isPaused = true;
    return Result.success(null);
  }

  @override
  Result<void> resumeSession() {
    resumeCalls++;
    _isPaused = false;
    return Result.success(null);
  }

  @override
  Result<void> pauseForLifecycle() {
    pauseForLifecycleCalls++;
    _lifecyclePaused = true;
    return Result.success(null);
  }

  @override
  Result<void> resumeFromLifecycle() {
    resumeFromLifecycleCalls++;
    _lifecyclePaused = false;
    return Result.success(null);
  }

  @override
  Future<Result<Session>> completeSession() async {
    _hasActiveSession = false;
    _isPaused = false;
    _fakeCurrentSession = null;
    final session = Session(
      id: 'test_session',
      studentId: '',
      type: SessionType.focus,
      startTime: DateTime.now(),
      endTime: DateTime.now(),
      plannedDurationMinutes: 25,
      actualDurationMs: 1500000,
      completed: true,
    );
    for (final cb in _sessionCompleteCallbacks) {
      cb(session);
    }
    return Result.success(session);
  }

  @override
  Future<Result<Session>> cancelSession() async {
    _hasActiveSession = false;
    _isPaused = false;
    _fakeCurrentSession = null;
    return Result.success(Session(
      id: 'test_session',
      studentId: '',
      type: SessionType.focus,
      startTime: DateTime.now(),
      endTime: DateTime.now(),
      plannedDurationMinutes: 25,
      actualDurationMs: 0,
      completed: false,
    ));
  }

  @override
  Future<Result<void>> dispose() async => Result.success(null);
}

/// Offers one persisted running session for restore and counts the
/// completion of the dismiss path.
class _RestorableSessionService extends FakeStudyTimerService {
  _RestorableSessionService(this.restorable);
  final Session restorable;
  int completeCalls = 0;

  @override
  Future<Result<Session?>> getRestorableSession() async =>
      Result.success(restorable);

  @override
  Future<Result<Session>> completeSession() async {
    completeCalls++;
    return super.completeSession();
  }
}

/// Keeps the cancelSession future pending until the test completes it,
/// so tests can dispose the screen while the cancellation is in flight.
class _DelayedCancelService extends FakeStudyTimerService {
  final Completer<Result<Session>> cancelCompleter;
  int cancelCallCount = 0;
  _DelayedCancelService({required this.cancelCompleter});

  @override
  bool get hasActiveSession => true;

  @override
  Session? get currentSession => Session(
        id: 'delayed_session',
        studentId: '',
        type: SessionType.focus,
        startTime: DateTime.now(),
        plannedDurationMinutes: 25,
      );

  @override
  Future<Result<Session>> cancelSession() {
    cancelCallCount++;
    return cancelCompleter.future;
  }
}

/// Counts cancel attempts and can simulate the ticker auto-completing
/// the session (clearing the active session) while the exit dialog is
/// open (#2670). Cancelling with no active session fails exactly like
/// the real service.
class _AutoCompletingCancelService extends FakeStudyTimerService {
  int cancelCallCount = 0;

  void simulateAutoComplete() {
    _hasActiveSession = false;
    _fakeCurrentSession = null;
  }

  @override
  Future<Result<Session>> cancelSession() async {
    cancelCallCount++;
    if (!_hasActiveSession) return Result.failure('No_active_session');
    return super.cancelSession();
  }
}

class _FakeCapReachedService extends FakeStudyTimerService {
  @override
  Future<Result<int>> getDailyCapMinutes() async => Result.success(30);

  @override
  Future<Result<int?>> getRemainingDailyCapMinutes() async => Result.success(10);

  @override
  Future<Result<bool>> isDailyCapReached(int additionalMinutes) async => Result.success(true);
}

class _DelayedStartService extends FakeStudyTimerService {
  final Completer<Result<int>> capCompleter;
  int startCallCount = 0;
  _DelayedStartService({required this.capCompleter});

  @override
  Future<Result<int>> getDailyCapMinutes() => capCompleter.future;

  @override
  Future<Result<Session>> startSession({
    required int plannedDurationMinutes,
    SessionType type = SessionType.focus,
    String? studentId,
    String? subjectId,
    String? topicId,
  }) {
    startCallCount++;
    return super.startSession(
      plannedDurationMinutes: plannedDurationMinutes,
      type: type,
      studentId: studentId,
      subjectId: subjectId,
      topicId: topicId,
    );
  }
}

/// Lets `startSession` take ownership of a session, then keeps its
/// future pending until [gate] completes, so a test can unmount the
/// screen while the start is in flight (#2377).
class _GatedStartSessionService extends FakeStudyTimerService {
  final Completer<void> gate = Completer<void>();
  int cancelCallCount = 0;

  @override
  Future<Result<Session>> startSession({
    required int plannedDurationMinutes,
    SessionType type = SessionType.focus,
    String? studentId,
    String? subjectId,
    String? topicId,
  }) async {
    final result = await super.startSession(
      plannedDurationMinutes: plannedDurationMinutes,
      type: type,
      studentId: studentId,
      subjectId: subjectId,
      topicId: topicId,
    );
    await gate.future;
    return result;
  }

  @override
  Future<Result<Session>> cancelSession() async {
    cancelCallCount++;
    return super.cancelSession();
  }
}

class _MidSessionCapService extends FakeStudyTimerService {
  final List<void Function(int elapsedMs)> tickCallbacks = [];

  @override
  void addOnTick(void Function(int elapsedMs) callback) {
    tickCallbacks.add(callback);
  }

  void emitTick(int elapsedMs) {
    for (final cb in List.of(tickCallbacks)) {
      cb(elapsedMs);
    }
  }

  @override
  Future<Result<bool>> isDailyCapExceededMidSession() async =>
      Result.success(true);
}

/// Mid-session cap read fails (#1288): the screen must fail closed
/// instead of treating the failure as "no cap".
class _FailingMidSessionCapService extends FakeStudyTimerService {
  final List<void Function(int elapsedMs)> tickCallbacks = [];
  bool failRead = true;
  bool exceeded = false;
  int midSessionReadCount = 0;

  @override
  void addOnTick(void Function(int elapsedMs) callback) {
    tickCallbacks.add(callback);
  }

  void emitTick(int elapsedMs) {
    for (final cb in List.of(tickCallbacks)) {
      cb(elapsedMs);
    }
  }

  @override
  Future<Result<bool>> isDailyCapExceededMidSession() async {
    midSessionReadCount++;
    if (failRead) return Result.failure('mid cap read failed');
    return Result.success(exceeded);
  }
}

/// Mid-session cap check stays in flight until [capCompleter] completes,
/// so a test can end the session while the check is pending (#1076).
class _DelayedMidSessionCapService extends FakeStudyTimerService {
  final Completer<Result<bool>> capCompleter;
  final List<void Function(int elapsedMs)> tickCallbacks = [];
  int completeCallCount = 0;

  _DelayedMidSessionCapService({required this.capCompleter});

  @override
  void addOnTick(void Function(int elapsedMs) callback) {
    tickCallbacks.add(callback);
  }

  void emitTick(int elapsedMs) {
    for (final cb in List.of(tickCallbacks)) {
      cb(elapsedMs);
    }
  }

  @override
  Future<Result<bool>> isDailyCapExceededMidSession() => capCompleter.future;

  @override
  Future<Result<Session>> completeSession() {
    completeCallCount++;
    return super.completeSession();
  }
}

/// Cap read fails (#1795); the isDailyCapReached fallback decides.
class _FakeCapFailureService extends FakeStudyTimerService {
  final bool fallbackFails;
  int startCallCount = 0;
  _FakeCapFailureService({this.fallbackFails = false});

  @override
  Future<Result<int>> getDailyCapMinutes() async =>
      Result.failure('cap read failed');

  @override
  Future<Result<bool>> isDailyCapReached(int additionalMinutes) async =>
      fallbackFails
          ? Result.failure('cap check failed')
          : Result.success(false);

  @override
  Future<Result<Session>> startSession({
    required int plannedDurationMinutes,
    SessionType type = SessionType.focus,
    String? studentId,
    String? subjectId,
    String? topicId,
  }) {
    startCallCount++;
    return super.startSession(
      plannedDurationMinutes: plannedDurationMinutes,
      type: type,
      studentId: studentId,
      subjectId: subjectId,
      topicId: topicId,
    );
  }
}

/// Remaining-cap read fails (#1288): start must be blocked when the
/// isDailyCapReached fallback fails too.
class _FakeRemainingCapFailureService extends FakeStudyTimerService {
  int startCallCount = 0;

  @override
  Future<Result<int>> getDailyCapMinutes() async => Result.success(60);

  @override
  Future<Result<int?>> getRemainingDailyCapMinutes() async =>
      Result.failure('remaining read failed');

  @override
  Future<Result<bool>> isDailyCapReached(int additionalMinutes) async =>
      Result.failure('cap check failed');

  @override
  Future<Result<Session>> startSession({
    required int plannedDurationMinutes,
    SessionType type = SessionType.focus,
    String? studentId,
    String? subjectId,
    String? topicId,
  }) {
    startCallCount++;
    return super.startSession(
      plannedDurationMinutes: plannedDurationMinutes,
      type: type,
      studentId: studentId,
      subjectId: subjectId,
      topicId: topicId,
    );
  }
}

class _FakeStartErrorService extends FakeStudyTimerService {
  @override
  Future<Result<Session>> startSession({
    required int plannedDurationMinutes,
    SessionType type = SessionType.focus,
    String? studentId,
    String? subjectId,
    String? topicId,
  }) async {
    return Result.failure('Start failed');
  }
}

class _FakeStatsService extends FakeStudyTimerService {
  SessionType? lastRecentType;
  bool failRecent = false;

  @override
  Future<Result<Map<String, dynamic>>> getTodayStats({required SessionType? type}) async {
    return Result.success({
      'totalMs': 3600000,
      'totalSeconds': 3600,
      'completedSessions': 2,
      'totalSessions': 3,
      'plannedMinutes': 75,
      'hours': '1.0',
    });
  }

  @override
  Future<Result<int>> getTodayDurationMs() async => Result.success(7200000);

  @override
  Future<Result<int>> getWeeklyDurationMs({required SessionType? type}) async => Result.success(9000000);

  @override
  Future<Result<List<Session>>> getRecentSessions({int limit = 10, SessionType? type}) async {
    lastRecentType = type;
    if (failRecent) return Result.failure('recent sessions failed');
    return Result.success([
      Session(
        id: 's1',
        studentId: '',
        subjectId: null,
        type: SessionType.focus,
        startTime: _todayStart.add(const Duration(hours: 9)),
        endTime: _todayStart.add(const Duration(hours: 9, minutes: 25)),
        plannedDurationMinutes: 25,
        actualDurationMs: 1500000,
        completed: true,
        questionsAnswered: 0,
        correctAnswers: 0,
      ),
      Session(
        id: 's2',
        studentId: '',
        subjectId: null,
        type: SessionType.focus,
        startTime: _todayStart.add(const Duration(hours: 11)),
        endTime: _todayStart.add(const Duration(hours: 11, minutes: 20)),
        plannedDurationMinutes: 30,
        actualDurationMs: 1200000,
        completed: true,
        questionsAnswered: 0,
        correctAnswers: 0,
      ),
      Session(
        id: 's3',
        studentId: '',
        subjectId: null,
        type: SessionType.focus,
        startTime: _todayStart.add(const Duration(hours: 14)),
        endTime: _todayStart.add(const Duration(hours: 14, minutes: 5)),
        plannedDurationMinutes: 25,
        actualDurationMs: 300000,
        completed: false,
        questionsAnswered: 0,
        correctAnswers: 0,
      ),
    ]);
  }
}


class _FakeBadgeService extends BadgeService {
  _FakeBadgeService() : super();

  @override
  Future<Result<List<BadgeModel>>> checkAndUnlockBadges(String studentId) async {
    return Result.success([]);
  }
}

class _FakeFocusSessionRepo extends FocusSessionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<PartialResult<FocusSession?>>> getLatest(
    String studentId,
  ) async =>
      Result.success(const PartialResult(null));

  @override
  Future<Result<void>> save(FocusSession session) async {
    return Result.success(null);
  }
}

/// A last-session read that fails as a [Result] instead of throwing, so
/// the failure branch of `_initService` is the one exercised (#2086).
class _FailingLatestFocusSessionRepo extends FocusSessionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<PartialResult<FocusSession?>>> getLatest(
    String studentId,
  ) async =>
      Result.failure('Hive read failed');

  @override
  Future<Result<void>> save(FocusSession session) async =>
      Result.success(null);
}

class _FakeSettingsRepository extends SettingsRepository {
  final SettingsBox _box;
  int reads = 0;
  int visits = 0;
  _FakeSettingsRepository({SettingsBox? box}) : _box = box ?? SettingsBox(sessionDurationMinutes: 25);

  @override
  Future<Result<SettingsBox>> getSettings() async {
    reads++;
    return Result.success(_box);
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    if (update.firstFocusVisit == false) visits++;
    return Result.success(null);
  }
}

/// Settings repository whose writes always fail, either as a failed
/// [Result] or as an async throw, for the first-focus-visit tests
/// (#1571, #2020).
class _FailingSettingsRepository extends SettingsRepository {
  final SettingsBox _box;
  final bool throwOnUpdate;
  int updateAttempts = 0;

  _FailingSettingsRepository({SettingsBox? box, this.throwOnUpdate = false})
      : _box = box ?? SettingsBox(firstFocusVisit: true);

  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(_box);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    updateAttempts++;
    if (throwOnUpdate) {
      throw Exception('settings write failed');
    }
    return Result.failure('settings write failed');
  }
}

class _FakeMasteryGraphService extends MasteryGraphService {
  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async => Result.success(<MasteryState>[]);

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async => Result.success(<MasteryState>[]);
}

class _ThrowingMasteryGraphService extends MasteryGraphService {
  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async =>
      throw Exception('Mastery service unavailable');

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async =>
      throw Exception('Mastery service unavailable');
}

/// Mounts [FocusTimerScreen] only after the subjects repository has
/// finished loading, so the screen's one-shot subject read observes
/// the fake subjects instead of an still-loading provider state.
class _SubjectsGate extends ConsumerWidget {
  const _SubjectsGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subjects = ref.watch(subjectsRepositoryProvider);
    if (subjects.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    return const FocusTimerScreen();
  }
}

class _FakePlanOrchestrator extends PlanAdherenceOrchestrator {
  @override
  Future<Result<void>> recordActivity({
    required String studentId,
    required int actualMinutes,
    int actualQuestions = 0,
    String? planId,
  
  Set<AdherenceDimension>? reportedDimensions,
    }) async =>
      Result.success(null);
}

class _CountingPlanOrchestrator extends PlanAdherenceOrchestrator {
  int recordCalls = 0;

  @override
  Future<Result<void>> recordActivity({
    required String studentId,
    required int actualMinutes,
    int actualQuestions = 0,
    String? planId,
    Set<AdherenceDimension>? reportedDimensions,
  }) async {
    recordCalls++;
    return Result.success(null);
  }
}

class _CountingBadgeService extends BadgeService {
  _CountingBadgeService() : super();

  int checkCalls = 0;

  @override
  Future<Result<List<BadgeModel>>> checkAndUnlockBadges(String studentId) async {
    checkCalls++;
    return Result.success([]);
  }
}

/// Reports a fixed due count per requested subject so the study hub renders
/// the all-subjects review button (#1624).
class _DueCountsSpacedRepetitionService extends SpacedRepetitionService {
  _DueCountsSpacedRepetitionService()
      : super(
          questionRepo: QuestionRepository(),
          attemptRepo: AttemptRepository(),
        );

  @override
  Future<Result<Map<String, int>>> getPracticeCountsBySubject(
    List<String> subjectIds,
  ) async {
    return Result.success({for (final id in subjectIds) id: 3});
  }
}

class _EmptyFocusPracticeService extends FocusPracticeService {
  _EmptyFocusPracticeService(
    SpacedRepetitionService srService,
    MasteryGraphService masteryGraphService,
  ) : super(
          masteryGraphService: masteryGraphService,
          questionRepository: QuestionRepository(),
        );

  @override
  Future<Result<List<Question>>> getQuestionsForSessionType({
    required FocusSessionType sessionType,
    required String studentId,
    List<String>? subjectIds,
    String? topicId,
    int limit = 20,
  }) async =>
      Result.success(const []);
}

class _FakeMasteryRecorder extends MasteryRecorder {
  _FakeMasteryRecorder(MasteryGraphService masteryGraphService)
      : super(
          masteryGraphService: masteryGraphService,
          srEngine: SpacedRepetitionEngine(),
          attemptRepo: AttemptRepository(),
          questionRepo: QuestionRepository(),
        );
}

Future<void> _scrollTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(finder);
}

/// Dispatches an app lifecycle state through the same platform channel
/// the engine uses, so the widget observer sees it as in production.
void _pushLifecycleState(WidgetTester tester, AppLifecycleState state) {
  tester.binding.channelBuffers.push(
    SystemChannels.lifecycle.name,
    SystemChannels.lifecycle.codec.encodeMessage(state.toString()),
    (_) {},
  );
}

Finder _breakTimerText() => find.byWidgetPredicate(
      (w) =>
          w is Text &&
          w.data != null &&
          w.data!.length == 5 &&
          (w.data!.contains(':') || w.data!.contains(' ')),
    );

int _timerSeconds(String text) {
  final parts = text.split(RegExp(r'[: ]'));
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}

/// Hosts [top] as a second route inside a nested [Navigator], so a pop
/// actually removes it (unlike the single-route `home:` of [_wrapApp]).
Widget _stackedNavigator(Widget top) {
  return Navigator(
    onGenerateInitialRoutes: (navigator, initialRoute) => [
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('root'))),
      MaterialPageRoute<void>(builder: (_) => top),
    ],
  );
}

Widget _wrapApp(Widget widget, {StudyTimerService? serviceOverride, TestNavigatorObserver? navigatorObserver, Future<FocusSessionRepository>? focusSessionRepoFuture, String studentIdValue = 'test-student', PlanAdherenceOrchestrator? planOrchestrator, BadgeService? badgeService}) {
  return ProviderScope(
    overrides: [
      sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
      if (serviceOverride != null)
        studyTimerServiceProvider.overrideWithValue(serviceOverride)
      else
        studyTimerServiceProvider.overrideWithValue(FakeStudyTimerService()),
      subjectsRepositoryProvider.overrideWith(() => _TestSubjectsNotifier(_FakeSubjectRepo())),
      if (focusSessionRepoFuture != null)
        focusSessionRepositoryProvider.overrideWith((ref) => focusSessionRepoFuture)
      else
        focusSessionRepositoryProvider.overrideWith((ref) async => _FakeFocusSessionRepo()),
      badgeServiceProvider.overrideWithValue(badgeService ?? _FakeBadgeService()),
      settingsRepositoryProvider.overrideWithValue(_FakeSettingsRepository()),
      masteryGraphServiceProvider.overrideWith((ref) => _FakeMasteryGraphService()),
      planOrchestratorProvider.overrideWith((ref) => planOrchestrator ?? _FakePlanOrchestrator()),
      // Async callbacks resolve the real id via studentIdProvider.future
      // when the synchronous value is empty (#765); the fake service
      // resolves immediately so timer flows never touch real Hive.
      studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
      studentIdValueProvider.overrideWithValue(studentIdValue),
    ],
    child: MediaQuery(
      data: const MediaQueryData(size: Size(800, 2000)),
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
        home: widget,
      ),
    ),
  );
}

/// Host route that pushes [FocusTimerScreen] so a test can dispose its route
/// while initialization is still awaiting dependencies (#2652).
class _PushFocusHost extends StatelessWidget {
  const _PushFocusHost();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const FocusTimerScreen()),
          ),
          child: const Text('open-focus'),
        ),
      ),
    );
  }
}

/// Like [_wrapApp], but hosts the screen inside a per-tab nested
/// [Navigator] (as in production, `lib/core/routes/tab_navigator.dart`),
/// so nearest-navigator pops differ from root-navigator pops (#2691).
Widget _wrapNestedApp({StudyTimerService? serviceOverride}) {
  return ProviderScope(
    overrides: [
      sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
      if (serviceOverride != null)
        studyTimerServiceProvider.overrideWithValue(serviceOverride)
      else
        studyTimerServiceProvider.overrideWithValue(FakeStudyTimerService()),
      subjectsRepositoryProvider.overrideWith(() => _TestSubjectsNotifier(_FakeSubjectRepo())),
      focusSessionRepositoryProvider.overrideWith((ref) async => _FakeFocusSessionRepo()),
      badgeServiceProvider.overrideWithValue(_FakeBadgeService()),
      settingsRepositoryProvider.overrideWithValue(_FakeSettingsRepository()),
      masteryGraphServiceProvider.overrideWith((ref) => _FakeMasteryGraphService()),
      planOrchestratorProvider.overrideWith((ref) => _FakePlanOrchestrator()),
      studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
      studentIdValueProvider.overrideWithValue('test-student'),
    ],
    child: MediaQuery(
      data: const MediaQueryData(size: Size(800, 2000)),
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Navigator(
          onGenerateInitialRoutes: (navigator, initialRoute) => [
            MaterialPageRoute<void>(
              builder: (_) => const FocusTimerScreen(),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _buildTestApp(
  Widget widget, {
  TestNavigatorObserver? navigatorObserver,
  SubjectRepository? subjectRepo,
  MasteryGraphService? masteryOverride,
  SettingsRepository? settingsRepo,
  FocusSessionRepository? focusSessionRepo,
  MediaQueryData? mediaQueryData,
  Locale? locale,
  ThemeData? theme,
  SpacedRepetitionService? srService,
  MasteryRecorder? masteryRecorder,
  FocusPracticeService? focusPracticeService,
}) {
  return ProviderScope(
    overrides: [
      sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
      studyTimerServiceProvider.overrideWithValue(FakeStudyTimerService()),
      subjectsRepositoryProvider.overrideWith(() => _TestSubjectsNotifier(subjectRepo ?? _FakeSubjectRepo())),
      focusSessionRepositoryProvider.overrideWith((ref) async => focusSessionRepo ?? _FakeFocusSessionRepo()),
      badgeServiceProvider.overrideWithValue(_FakeBadgeService()),
      settingsRepositoryProvider.overrideWithValue(settingsRepo ?? _FakeSettingsRepository()),
      masteryGraphServiceProvider.overrideWith((ref) => masteryOverride ?? _FakeMasteryGraphService()),
      planOrchestratorProvider.overrideWith((ref) => _FakePlanOrchestrator()),
      if (srService != null)
        spacedRepetitionServiceProvider.overrideWithValue(srService),
      if (masteryRecorder != null)
        masteryRecorderProvider.overrideWithValue(masteryRecorder),
      if (focusPracticeService != null)
        focusPracticeServiceProvider.overrideWithValue(focusPracticeService),
      studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
      studentIdValueProvider.overrideWithValue('test-student'),
    ],
    child: MediaQuery(
      data: mediaQueryData ?? const MediaQueryData(size: Size(800, 2000)),
      child: MaterialApp(
        theme: theme,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
        home: widget,
      ),
    ),
  );
}

Future<void> _pumpAndSwitchToTimer(WidgetTester tester, Widget widget, {TestNavigatorObserver? navigatorObserver, SettingsRepository? settingsRepo, MediaQueryData? mediaQueryData}) async {
  await tester.pumpWidget(_buildTestApp(widget, navigatorObserver: navigatorObserver, settingsRepo: settingsRepo, mediaQueryData: mediaQueryData));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  // The screen defaults to study hub mode; switch to timer mode
  await _scrollTap(tester, find.byType(Switch));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  group('FocusTimerScreen', () {
    testWidgets('shows loading indicator initially', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerScreen(),
      ));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Study'), findsOneWidget);
    });

    testWidgets('weak-areas practice failure logs warning',
        (tester) async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        final repo = _FakeSubjectRepo(subjects: [
          Subject(id: '1', name: 'Mathematics'),
        ]);

        await tester.pumpWidget(_buildTestApp(
          const _SubjectsGate(),
          subjectRepo: repo,
          masteryOverride: _ThrowingMasteryGraphService(),
          settingsRepo: _FakeSettingsRepository(
            box: SettingsBox(firstFocusVisit: false),
          ),
        ));
        await tester.pumpAndSettle();

        final weakAreasButton =
            find.widgetWithText(OutlinedButton, 'Weak Areas');
        await tester.ensureVisible(weakAreasButton);
        await tester.pumpAndSettle();
        await tester.tap(weakAreasButton);
        await tester.pump();
        await tester.pumpAndSettle();

        expect(
          logs.where((l) =>
              l.contains('[W]') &&
              l.contains('Failed to start weak-areas practice')),
          isNotEmpty,
        );
      } finally {
        debugPrint = original;
      }
    });

    testWidgets(
      'all-subjects review does not overwrite the question-count chip (#1624)',
      (tester) async {
        final srService = _DueCountsSpacedRepetitionService();
        final masteryGraph = _FakeMasteryGraphService();
        await tester.pumpWidget(
          _buildTestApp(
            const FocusTimerScreen(),
            subjectRepo: _FakeSubjectRepo(
              subjects: [Subject(id: 'sub-1', name: 'Mathematics')],
            ),
            srService: srService,
            masteryRecorder: _FakeMasteryRecorder(masteryGraph),
            focusPracticeService: _EmptyFocusPracticeService(
              srService,
              masteryGraph,
            ),
            settingsRepo: _FakeSettingsRepository(
              box: SettingsBox(
                sessionDurationMinutes: 25,
                firstFocusVisit: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // The student picks 15 questions for their next practice.
        await _scrollTap(tester, find.widgetWithText(ChoiceChip, '15'));
        await tester.pumpAndSettle();

        // An all-subjects review run asks for at least 50 questions...
        await _scrollTap(
          tester,
          find.widgetWithText(OutlinedButton, 'Review due questions'),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<InlinePracticeWidget>(find.byType(InlinePracticeWidget))
              .questionCount,
          50,
        );

        // ...but closing it leaves the student's chip choice untouched.
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();

        expect(
          tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '15')).selected,
          isTrue,
          reason: 'the all-subjects run must not overwrite the chip selection',
        );
        expect(
          tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '50')).selected,
          isFalse,
        );
      },
    );

    testWidgets('shows setup view after initialization', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      expect(find.text('New Focus Session'), findsOneWidget);
      expect(find.text('Duration'), findsOneWidget);
    });

    testWidgets('shows duration preset chips', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      expect(find.text('10m'), findsOneWidget);
      expect(find.text('15m'), findsOneWidget);
      expect(find.text('25m'), findsOneWidget);
      expect(find.text('30m'), findsOneWidget);
      expect(find.text('45m'), findsOneWidget);
      expect(find.text('60m'), findsOneWidget);
    });

    testWidgets('shows focus button with default duration', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      expect(find.text('Focus for 25 minutes'), findsOneWidget);
    });

    testWidgets('uses configured session duration as the default duration', (tester) async {
      await _pumpAndSwitchToTimer(
        tester,
        const FocusTimerScreen(),
        settingsRepo: _FakeSettingsRepository(
          box: SettingsBox(sessionDurationMinutes: 45, firstFocusVisit: false),
        ),
      );

      expect(find.text('Focus for 45 minutes'), findsOneWidget);
      expect(find.text('Focus for 25 minutes'), findsNothing);
    });

    testWidgets('route defaultDurationMinutes overrides configured session duration', (tester) async {
      await _pumpAndSwitchToTimer(
        tester,
        const FocusTimerScreen(defaultDurationMinutes: 60),
        settingsRepo: _FakeSettingsRepository(
          box: SettingsBox(sessionDurationMinutes: 45, firstFocusVisit: false),
        ),
      );

      expect(find.text('Focus for 60 minutes'), findsOneWidget);
    });

    testWidgets('route duration above 180 is clamped to the slider max (#2672)',
        (tester) async {
      await _pumpAndSwitchToTimer(
        tester,
        const FocusTimerScreen(defaultDurationMinutes: 240),
        mediaQueryData: const MediaQueryData(size: Size(900, 800)),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Focus for 180 minutes'), findsOneWidget);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.value, 180);
      expect(slider.max, 180);
    });

    testWidgets('restored duration above 180 is clamped to the slider max (#2672)',
        (tester) async {
      await _pumpAndSwitchToTimer(
        tester,
        const FocusTimerScreen(),
        mediaQueryData: const MediaQueryData(size: Size(900, 800)),
        settingsRepo: _FakeSettingsRepository(
          box: SettingsBox(sessionDurationMinutes: 240, firstFocusVisit: false),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Focus for 180 minutes'), findsOneWidget);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.value, 180);
    });

    testWidgets('setup header wraps at 2x text scale on 360dp, en and es (#2707)',
        (tester) async {
      const expectations = {
        'en': 'New Focus Session',
        'es': 'Nueva sesión de enfoque',
      };
      for (final entry in expectations.entries) {
        // Reset the tree so the next locale starts from the study hub
        // (pumpWidget would otherwise preserve the setup-mode state and
        // the Switch tap below would toggle back to the hub).
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          _buildTestApp(
            const FocusTimerScreen(),
            locale: Locale(entry.key),
            mediaQueryData: const MediaQueryData(
              size: Size(360, 1200),
              textScaler: TextScaler.linear(2.0),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await _scrollTap(tester, find.byType(Switch));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(tester.takeException(), isNull,
            reason: 'header overflowed for locale ${entry.key}');
        expect(find.text(entry.value), findsOneWidget);
        expect(
          find.ancestor(
            of: find.text(entry.value),
            matching: find.byType(Expanded),
          ),
          findsOneWidget,
        );
      }
    });

    testWidgets('start button grows with its 2x label instead of clipping it (#3459)',
        (tester) async {
      const expectations = {
        'en': 'Focus for 25 minutes',
        'es': 'Enfóquese por 25 minutos',
      };
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      for (final entry in expectations.entries) {
        // Reset the tree so the next locale starts from the study hub.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          _buildTestApp(
            // The text scaler sits below MaterialApp: an outer
            // MediaQuery override is shadowed by the app's own
            // view-based one.
            const MediaQuery(
              data: MediaQueryData(
                size: Size(360, 800),
                textScaler: TextScaler.linear(2.0),
              ),
              child: FocusTimerScreen(),
            ),
            locale: Locale(entry.key),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await _scrollTap(tester, find.byType(Switch));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final label = find.text(entry.value);
        expect(label, findsOneWidget, reason: 'locale ${entry.key}');
        await tester.ensureVisible(label);
        await tester.pump();
        expect(tester.takeException(), isNull,
            reason: 'start button overflowed for ${entry.key}');

        // The Text's own render box is clamped to the available height,
        // so containment of that rect cannot see the clipped lines. The
        // paragraph's line boxes carry the real painted extent.
        final paragraph = tester.renderObject<RenderParagraph>(label);
        final plain = (paragraph.text as TextSpan).toPlainText();
        final lineBoxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: plain.length),
        );
        expect(lineBoxes, isNotEmpty);
        final labelTop = tester.getTopLeft(label).dy;
        final paintedBottom = lineBoxes
                .map((box) => box.bottom)
                .reduce((a, b) => a > b ? a : b) +
            labelTop;
        final buttonRect = tester.getRect(
          find.ancestor(of: label, matching: find.byType(FilledButton)),
        );
        expect(paintedBottom, lessThanOrEqualTo(buttonRect.bottom + 0.01),
            reason: 'label paints below the button for ${entry.key}');
      }
    });

    testWidgets('changes selected duration when chip is tapped', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      await _scrollTap(tester, find.text('45m'));
      await tester.pump();

      expect(find.text('Focus for 45 minutes'), findsOneWidget);
    });

    testWidgets('shows SessionSummaryCard', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      expect(find.text('Focus Time'), findsOneWidget);
    });

    testWidgets('shows refresh button in app bar', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      expect(find.byIcon(Icons.refresh), findsOneWidget);
    });

    testWidgets('accepts preselectedSubjectId parameter', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen(preselectedSubjectId: 'subj-1'));

      expect(find.text('New Focus Session'), findsOneWidget);
    });

    testWidgets(
      'duplicate subject ids do not trip the dropdown assertion after selection (#209)',
      (tester) async {
        final subjectRepo = _FakeSubjectRepo(
          subjects: [
            Subject(id: 'dup', name: 'Math'),
            Subject(id: 'dup', name: 'Math duplicate'),
          ],
        );
        await tester.pumpWidget(
          _buildTestApp(const FocusTimerScreen(), subjectRepo: subjectRepo),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await _scrollTap(tester, find.byType(Switch));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Selecting the duplicated subject used to leave two items matching
        // the selected value, tripping DropdownButton's "exactly one item
        // with this value" assertion; safeDropdown de-duplicates them.
        await _scrollTap(tester, find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Math').last);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final dropdown = tester.widget<DropdownButton<String>>(
          find.byType(DropdownButton<String>),
        );
        expect(dropdown.value, 'dup');
        expect(
          dropdown.items!.where((item) => item.value == 'dup'),
          hasLength(1),
        );
      },
    );

    testWidgets('accepts preselectedTopicId parameter', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen(preselectedTopicId: 'topic-1'));

      expect(find.text('New Focus Session'), findsOneWidget);
    });

    testWidgets('lesson-practice chip shows topic title, never the id (#857)', (tester) async {
      await _pumpAndSwitchToTimer(
        tester,
        const FocusTimerScreen(
          preselectedTopicId: '3f2a9c1e-topic-uuid',
          preselectedTopicTitle: 'Photosynthesis',
        ),
      );

      expect(find.text('Lesson Practice: Photosynthesis'), findsOneWidget);
      expect(find.textContaining('3f2a9c1e-topic-uuid'), findsNothing);
    });

    testWidgets('lesson-practice chip falls back to plain label without title (#857)', (tester) async {
      await _pumpAndSwitchToTimer(
        tester,
        const FocusTimerScreen(preselectedTopicId: '3f2a9c1e-topic-uuid'),
      );

      expect(find.text('Lesson Practice'), findsOneWidget);
      expect(find.textContaining('3f2a9c1e-topic-uuid'), findsNothing);
    });

    testWidgets('accepts defaultDurationMinutes parameter', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen(defaultDurationMinutes: 45));

      expect(find.text('New Focus Session'), findsOneWidget);
    });

    testWidgets('25min chip is selected by default', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      final chip = tester.widget<ChoiceChip>(
        find.ancestor(
          of: find.text('25m'),
          matching: find.byType(ChoiceChip),
        ).first,
      );
      expect(chip.selected, isTrue);
    });

    testWidgets('non-default chips are not selected', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      final chip5 = tester.widget<ChoiceChip>(
        find.ancestor(
          of: find.text('10m'),
          matching: find.byType(ChoiceChip),
        ).first,
      );
      expect(chip5.selected, isFalse);
    });

    testWidgets('setup to active session flow renders correctly', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      expect(find.text('New Focus Session'), findsOneWidget);

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('25:00'), findsOneWidget);
      expect(find.text('Pause'), findsOneWidget);
      expect(find.text('End'), findsOneWidget);
    });

    testWidgets('pauses and resumes session correctly', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Pause'));
      await tester.pump();

      expect(find.text('PAUSED'), findsOneWidget);
      expect(find.text('Resume'), findsOneWidget);

      await _scrollTap(tester, find.text('Resume'));
      await tester.pump();

      expect(find.text('Pause'), findsOneWidget);
    });

    testWidgets('completes session and shows break view', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(FocusTimerWidget), findsOneWidget);

      await _scrollTap(tester, find.text('Mark Complete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Break Time!'), findsOneWidget);
    });

    testWidgets('break view shows icons and session info', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Mark Complete'));
      await tester.pump();

      expect(find.byIcon(Icons.self_improvement), findsOneWidget);
      expect(find.text('Break Time!'), findsOneWidget);
      expect(find.text('Session completed: 25m'), findsOneWidget);
    });

    testWidgets('break timer countdown updates after each tick', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Mark Complete'));
      await tester.pump();

      final timerFinder = find.byWidgetPredicate(
        (w) => w is Text && w.data != null && w.data!.length == 5 && (w.data!.contains(':') || w.data!.contains(' ')),
      );
      expect(timerFinder, findsOneWidget);

      final before = tester.widget<Text>(timerFinder).data!;
      await tester.pump(const Duration(seconds: 5));
      final after = tester.widget<Text>(timerFinder).data!;
      expect(after, isNot(equals(before)));
    });

    testWidgets('break countdown is not a live region; break time announces once (#3349)', (tester) async {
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

      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Mark Complete'));
      await tester.pump();

      expect(find.text('Break Time!'), findsOneWidget);
      final initialLive = liveLabels().where((l) => l.isNotEmpty).toList();
      expect(initialLive, ['Break Time!'], reason: 'exactly the static break announcement');

      final countdownFinder = find.bySemanticsLabel(RegExp('Break remaining'));
      expect(countdownFinder, findsOneWidget);
      expect(tester.getSemantics(countdownFinder).flagsCollection.isLiveRegion, isFalse);
      final before = tester.getSemantics(countdownFinder).label;

      await tester.pump(const Duration(seconds: 2));

      final after = tester.getSemantics(find.bySemanticsLabel(RegExp('Break remaining')));
      expect(after.label, isNot(before), reason: 'the readable countdown still updates');
      expect(after.label, contains('04:58'), reason: 'two fake ticks decrement the readable value');
      expect(after.flagsCollection.isLiveRegion, isFalse);
      expect(liveLabels().where((l) => l.isNotEmpty), initialLive,
          reason: 'the live label stays constant while the countdown ticks');

      handle.dispose();
    });

    testWidgets('break ends and returns to setup after timer expires', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Mark Complete'));
      await tester.pump();

      expect(find.text('Break Time!'), findsOneWidget);

      for (int i = 0; i < 305; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pump();

      expect(find.text('New Focus Session'), findsOneWidget);
      expect(find.text('Break Time!'), findsNothing);
    });

    testWidgets('a break that runs out says so, one ended by hand does not '
        '(#4130)', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());
      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.text('Mark Complete'));
      await tester.pump();
      await _scrollTap(tester, find.text('Skip'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Break Time!'), findsNothing);
      expect(find.text('Your break is over'), findsNothing);

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.text('Mark Complete'));
      await tester.pump();
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Break Time!'), findsNothing);
      expect(find.text('Your break is over'), findsOneWidget);
    });

    testWidgets('changed defaults reach the open tab, not a running session '
        '(#4057)', (tester) async {
      final settings = _FakeSettingsRepository();
      await _pumpAndSwitchToTimer(
        tester,
        const FocusTimerScreen(),
        settingsRepo: settings,
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FocusTimerScreen)),
      );
      SettingsBox changed(int minutes, int breakSeconds) => SettingsBox(
            sessionDurationMinutes: minutes,
            breakDurationSeconds: breakSeconds,
          );
      container
          .read(settingsProvider.notifier)
          .applyPreloadedSettings(changed(40, 600));
      await tester.pump();
      expect(find.text('Focus for 40 minutes'), findsOneWidget);

      await _scrollTap(tester, find.text('Focus for 40 minutes'));
      await tester.pump(const Duration(milliseconds: 100));
      // Changed during the session: the break uses the newest value, the
      // session itself runs on.
      container
          .read(settingsProvider.notifier)
          .applyPreloadedSettings(changed(15, 900));
      await tester.pump();
      expect(find.text('Mark Complete'), findsOneWidget);
      await _scrollTap(tester, find.text('Mark Complete'));
      await tester.pump();

      expect(
        _timerSeconds(tester.widget<Text>(_breakTimerText()).data!),
        900,
      );
      // A break that runs keeps its length.
      container
          .read(settingsProvider.notifier)
          .applyPreloadedSettings(changed(15, 300));
      await tester.pump(const Duration(seconds: 2));
      expect(
        _timerSeconds(tester.widget<Text>(_breakTimerText()).data!),
        898,
      );
    });

    testWidgets('two mounted Focus screens share one completion and one break '
        '(#2279)', (tester) async {
      final service = FakeStudyTimerService();
      final orchestrator = _CountingPlanOrchestrator();
      final badges = _CountingBadgeService();
      await tester.pumpWidget(_wrapApp(
        const Row(
          children: [
            Expanded(child: FocusTimerScreen(defaultDurationMinutes: 25)),
            Expanded(child: FocusTimerScreen(defaultDurationMinutes: 25)),
          ],
        ),
        serviceOverride: service,
        planOrchestrator: orchestrator,
        badgeService: badges,
      ));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      await service.startSession(plannedDurationMinutes: 25);
      await service.completeSession();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Break Time!'), findsNWidgets(2));
      expect(orchestrator.recordCalls, 1);
      expect(badges.checkCalls, 1);

      await _scrollTap(tester, find.text('Skip').first);
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Break Time!'), findsNothing);
    });

    testWidgets('shows exit confirmation dialog when back is pressed during active session', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Pause'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('End focus session?'), findsOneWidget);
      expect(find.text('You have an active focus session. Ending it early will save your progress so far.'), findsOneWidget);
      expect(find.text('Stay'), findsOneWidget);
      expect(find.text('End Session'), findsOneWidget);
    });

    testWidgets('stay button keeps session active', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Stay'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Pause'), findsOneWidget);
    });

    testWidgets('end session button cancels session and returns to setup', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('End Session'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('New Focus Session'), findsOneWidget);
      expect(find.byType(FocusTimerWidget), findsNothing);
    });

    testWidgets('exit dialog End after auto-complete exits without error (#2670)',
        (tester) async {
      final service = _AutoCompletingCancelService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Pause'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('End focus session?'), findsOneWidget);

      // Timer auto-completes while the exit dialog is open.
      service.simulateAutoComplete();
      await tester.pump();

      await _scrollTap(tester, find.widgetWithText(TextButton, 'End Session'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(SnackBar), findsNothing);
      // No active session means no cancel is attempted at all.
      expect(service.cancelCallCount, 0);
      expect(find.text('New Focus Session'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('help dialog Got it closes only dialog in nested navigator (#2691)',
        (tester) async {
      await tester.pumpWidget(_wrapNestedApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(FocusTimerScreen), findsOneWidget);
      expect(find.byIcon(Icons.help_outline), findsOneWidget);

      await tester.tap(find.byIcon(Icons.help_outline));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AlertDialog), findsOneWidget);
      // The onboarding card also has a 'Got it' button; scope to dialog.
      final gotIt = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Got it'),
      );
      expect(gotIt, findsOneWidget);

      await tester.tap(gotIt);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(AlertDialog), findsNothing);
      expect(gotIt, findsNothing);
      // The Focus route under the (root-pushed) dialog must survive.
      expect(find.byType(FocusTimerScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cancel session returns to setup view', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Pause'), findsOneWidget);

      await _scrollTap(tester, find.text('End'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('New Focus Session'), findsOneWidget);
      expect(find.byType(FocusTimerWidget), findsNothing);
    });

    // #2012: while the cancel save is in flight the End button is
    // disabled, so a double tap cannot re-enter cancelSession.
    testWidgets('rapid double tap on End cancels exactly once (#2012)', (tester) async {
      final cancelCompleter = Completer<Result<Session>>();
      final service = _DelayedCancelService(cancelCompleter: cancelCompleter);
      await tester.pumpWidget(
          _wrapApp(const FocusTimerScreen(), serviceOverride: service));
      // Active-session view runs a repeating pulse animation: discrete
      // pumps instead of pumpAndSettle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      final endButton = find.widgetWithText(OutlinedButton, 'End');
      await tester.ensureVisible(endButton);
      await tester.tap(endButton);
      await tester.pump();

      // In flight: the button is disabled and a second tap is a no-op.
      expect(tester.widget<OutlinedButton>(endButton).onPressed, isNull);
      await tester.tap(endButton, warnIfMissed: false);
      await tester.pump();

      cancelCompleter.complete(Result.success(service.currentSession!));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(service.cancelCallCount, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows daily cap dialog when cap reached', (tester) async {
      final capService = _FakeCapReachedService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: capService,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Daily Cap Warning'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      await _scrollTap(tester, find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Daily Cap Warning'), findsNothing);
    });

    testWidgets('rapid double tap on Start starts exactly one session (#767)',
        (tester) async {
      final capCompleter = Completer<Result<int>>();
      final service = _DelayedStartService(capCompleter: capCompleter);
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final startButton = find.ancestor(
        of: find.text('Focus for 25 minutes'),
        matching: find.byType(FilledButton),
      );
      await _scrollTap(tester, startButton);
      await tester.pump();

      // While the first start is in flight the button is disabled.
      expect(tester.widget<FilledButton>(startButton).onPressed, isNull);

      // A second tap must not invoke start again.
      await tester.tap(startButton);
      await tester.pump();

      capCompleter.complete(Result.success(0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(service.startCallCount, 1);
      expect(find.text('Daily Cap Warning'), findsNothing);
    });

    testWidgets('double tap on End cancels exactly once while in flight (#1151)',
        (tester) async {
      final cancelCompleter = Completer<Result<Session>>();
      final service =
          _DelayedCancelService(cancelCompleter: cancelCompleter);
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      final endButton = find.widgetWithText(OutlinedButton, 'End');
      expect(endButton, findsOneWidget);
      await tester.ensureVisible(endButton);
      await tester.pump();

      await tester.tap(endButton);
      await tester.pump();
      expect(service.cancelCallCount, 1);

      // Second tap while the cancel is in flight must not re-enter.
      await tester.tap(endButton);
      await tester.pump();
      expect(service.cancelCallCount, 1);

      cancelCompleter.complete(Result.success(service.currentSession!));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(service.cancelCallCount, 1);
      expect(tester.takeException(), isNull);
    });

    // #1548: per-student stats and exports key off Session.studentId; a
    // focus session persisted with '' is silently excluded from them.
    testWidgets('start persists the resolved student id (#1548)', (tester) async {
      final service = FakeStudyTimerService();
      await tester.pumpWidget(
          _wrapApp(const FocusTimerScreen(), serviceOverride: service));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(service.currentSession, isNotNull);
      expect(service.currentSession!.studentId, 'test-student');
    });

    testWidgets(
        'start awaits the async student id when the sync value is empty (#1548)',
        (tester) async {
      // Fresh launch: studentIdValueProvider is '' until the future
      // resolves, so a single sync read must not become the persisted id.
      final service = FakeStudyTimerService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
        studentIdValue: '',
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(service.currentSession, isNotNull);
      expect(service.currentSession!.studentId, 'test-student');
    });

    testWidgets('back during an in-flight start is blocked (#2377)',
        (tester) async {
      final capCompleter = Completer<Result<int>>();
      final service = _DelayedStartService(capCompleter: capCompleter);
      await tester.pumpWidget(_wrapApp(
        _stackedNavigator(const FocusTimerScreen()),
        serviceOverride: service,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      expect(service.startCallCount, 0);

      // Back while the cap read is still pending must not pop the route.
      final navigator =
          Navigator.of(tester.element(find.byType(FocusTimerScreen)));
      await navigator.maybePop();
      await tester.pump();
      // Give a possible pop transition time to finish, so a pop is not
      // mistaken for a still-animating route.
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(FocusTimerScreen), findsOneWidget);
      expect(find.text('End focus session?'), findsNothing);

      capCompleter.complete(Result.success(0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      // The start completed on the still-mounted screen instead of
      // ticking behind a popped route.
      expect(service.startCallCount, 1);
      expect(find.text('Pause'), findsOneWidget);
    });

    testWidgets(
        'no session starts when the screen is gone before the cap read returns (#2377)',
        (tester) async {
      final capCompleter = Completer<Result<int>>();
      final service = _DelayedStartService(capCompleter: capCompleter);
      await tester.pumpWidget(
          _wrapApp(const FocusTimerScreen(), serviceOverride: service));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();

      // The screen is torn down while the start still awaits the cap.
      await tester.pumpWidget(const SizedBox());

      capCompleter.complete(Result.success(0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(service.startCallCount, 0);
      expect(service.hasActiveSession, isFalse);
    });

    testWidgets('a session started while the screen is gone is cancelled (#2377)',
        (tester) async {
      final service = _GatedStartSessionService();
      await tester.pumpWidget(
          _wrapApp(const FocusTimerScreen(), serviceOverride: service));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      // startSession already owns a ticking session, its future is gated.
      expect(service.hasActiveSession, isTrue);

      await tester.pumpWidget(const SizedBox());
      service.gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(service.cancelCallCount, 1);
      expect(service.hasActiveSession, isFalse);
    });

    testWidgets('mid-session cap dialog does not stack on later ticks (#768)',
        (tester) async {
      final observer = TestNavigatorObserver();
      final service = _MidSessionCapService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
        navigatorObserver: observer,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Pause'), findsOneWidget);

      service.emitTick(60000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Daily Limit Reached'), findsOneWidget);

      // Several further minute ticks while the dialog is open must not
      // push a second dialog.
      service.emitTick(120000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      service.emitTick(180000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      service.emitTick(240000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Daily Limit Reached'), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);

      // Ending the session from the dialog still works.
      await tester.tap(find.widgetWithText(FilledButton, 'End Session'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Daily Limit Reached'), findsNothing);
      expect(service.hasActiveSession, isFalse);
    });

    testWidgets('mid-session cap dialog can fire in two consecutive sessions (#1561)',
        (tester) async {
      final service = _MidSessionCapService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // First session: the first minute tick opens the dialog.
      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      service.emitTick(60000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Daily Limit Reached'), findsOneWidget);

      // Dismiss, finish the session and skip the break.
      await tester.tap(find.text('Continue Anyway'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _scrollTap(tester, find.text('Mark Complete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.text('Skip'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Focus for 25 minutes'), findsOneWidget);

      // Second session: elapsed restarts at 0, so the stale checkpoint
      // from the first session must not swallow the guard's minute tick.
      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      service.emitTick(60000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Daily Limit Reached'), findsOneWidget);
    });

    testWidgets('no cap dialog when session ends while cap check is in flight (#1076)',
        (tester) async {
      final observer = TestNavigatorObserver();
      final capCompleter = Completer<Result<bool>>();
      final service = _DelayedMidSessionCapService(capCompleter: capCompleter);
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
        navigatorObserver: observer,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Pause'), findsOneWidget);

      // Cap check starts and stays in flight.
      service.emitTick(60000);
      await tester.pump();

      // The session ends (timer auto-complete) during the await.
      await _scrollTap(tester, find.text('Mark Complete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Break Time!'), findsOneWidget);
      expect(service.hasActiveSession, isFalse);

      capCompleter.complete(Result.success(true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Daily Limit Reached'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cap dialog End after session ended does not fail (#1076)',
        (tester) async {
      final capCompleter = Completer<Result<bool>>();
      final service = _DelayedMidSessionCapService(capCompleter: capCompleter);
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Pause'), findsOneWidget);

      service.emitTick(60000);
      await tester.pump();
      capCompleter.complete(Result.success(true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Daily Limit Reached'), findsOneWidget);

      // Session ends while the dialog is open (auto-complete).
      await service.completeSession();
      await tester.pump();
      expect(service.completeCallCount, 1);

      await tester.tap(find.widgetWithText(FilledButton, 'End Session'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Daily Limit Reached'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      // The stale End action must not complete() a second time.
      expect(service.completeCallCount, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'mid-session cap read failure fails closed with an error dialog (#1288)',
        (tester) async {
      _installLogCapture();
      final service = _FailingMidSessionCapService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Pause'), findsOneWidget);

      service.emitTick(60000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // The failure is surfaced, not flattened into "no cap".
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Daily Limit Reached'), findsNothing);

      // Ending the session from the failure dialog still works.
      await tester.tap(find.widgetWithText(TextButton, 'End Session'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Something went wrong'), findsNothing);
      expect(service.hasActiveSession, isFalse);
      expect(
        _capturedLogs.any((l) =>
            l.contains('[W]') &&
            l.contains('Failed to check mid-session daily cap')),
        isTrue,
        reason: 'captured logs: $_capturedLogs',
      );
      _uninstallLogCapture();
    });

    testWidgets('mid-session cap read failure retry re-runs the check (#1288)',
        (tester) async {
      final service = _FailingMidSessionCapService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      service.emitTick(60000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Something went wrong'), findsOneWidget);

      // The next read succeeds and reports the cap exceeded.
      service.failRead = false;
      service.exceeded = true;
      await tester.tap(find.widgetWithText(FilledButton, 'Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Something went wrong'), findsNothing);
      expect(find.text('Daily Limit Reached'), findsOneWidget);
      expect(service.midSessionReadCount, 2);
    });

    testWidgets(
'completion while the screen is unmounted still records adherence and badges once (#2197)',
        (tester) async {
      final service = FakeStudyTimerService();
      final orchestrator = _CountingPlanOrchestrator();
      final badgeService = _CountingBadgeService();
      final visible = ValueNotifier<bool>(true);
      addTearDown(visible.dispose);

      await tester.pumpWidget(_wrapApp(
        ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (_, show, __) =>
              show ? const FocusTimerScreen() : const SizedBox.shrink(),
        ),
        serviceOverride: service,
        planOrchestrator: orchestrator,
        badgeService: badgeService,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Switch to another tab: the Focus screen is unmounted, the root-scoped
      // timer service keeps running.
      visible.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await service.completeSession();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(orchestrator.recordCalls, 1);
      expect(badgeService.checkCalls, 1);

      // Re-entering the tab must not replay the side effects.
      visible.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(orchestrator.recordCalls, 1);
      expect(badgeService.checkCalls, 1);
    });

    testWidgets('shows error snackbar when start fails (#1759)', (tester) async {
      _installLogCapture();
      final errorService = _FakeStartErrorService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: errorService,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      _uninstallLogCapture();
      expect(find.text('New Focus Session'), findsOneWidget);
      // Snackbar carries the failure reason, not an empty placeholder.
      expect(find.text('Error starting session: Start failed'), findsOneWidget);
      expect(
        _capturedLogs.any((l) =>
            l.contains('[W]') &&
            l.contains('Failed to start focus session') &&
            l.contains('Start failed')),
        isTrue,
      );
    });

    testWidgets(
        'cap read failure falls back to isDailyCapReached and still starts (#1795)',
        (tester) async {
      _installLogCapture();
      final service = _FakeCapFailureService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      _uninstallLogCapture();
      expect(find.text('Daily Cap Warning'), findsNothing);
      expect(find.text('Pause'), findsOneWidget);
      expect(service.startCallCount, 1);
      expect(
        _capturedLogs.any((l) =>
            l.contains('[W]') &&
            l.contains('Failed to read daily cap') &&
            l.contains('cap read failed')),
        isTrue,
      );
    });

    testWidgets('cap failure with failing fallback blocks start (#1795)',
        (tester) async {
      _installLogCapture();
      final service = _FakeCapFailureService(fallbackFails: true);
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      _uninstallLogCapture();
      expect(service.startCallCount, 0);
      expect(find.text('New Focus Session'), findsOneWidget);
      expect(find.text('Pause'), findsNothing);
      expect(find.text('Error starting session: cap check failed'), findsOneWidget);
      expect(
        _capturedLogs.any((l) =>
            l.contains('[W]') &&
            l.contains('Failed to check daily cap') &&
            l.contains('cap check failed')),
        isTrue,
      );
    });

    testWidgets('remaining-cap failure with failing fallback blocks start (#1288)',
        (tester) async {
      _installLogCapture();
      final service = _FakeRemainingCapFailureService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      _uninstallLogCapture();
      expect(service.startCallCount, 0);
      expect(find.text('Pause'), findsNothing);
      expect(find.text('Error starting session: cap check failed'), findsOneWidget);
      expect(
        _capturedLogs.any((l) =>
            l.contains('[W]') &&
            l.contains('Failed to read remaining daily cap')),
        isTrue,
        reason: 'captured logs: $_capturedLogs',
      );
    });

    testWidgets('stat labels appear exactly once in semantics (#1757)',
        (tester) async {
      final repo = _FakeSubjectRepo(subjects: [
        Subject(id: '1', name: 'Mathematics'),
      ]);
      await tester.pumpWidget(_buildTestApp(
        const _SubjectsGate(),
        subjectRepo: repo,
        settingsRepo: _FakeSettingsRepository(
          box: SettingsBox(firstFocusVisit: false),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      for (final label in ['Due for Review', 'Subjects']) {
        final finder = find.text(label, skipOffstage: false);
        expect(finder, findsOneWidget);
        await tester.ensureVisible(finder);
        await tester.pump(const Duration(milliseconds: 100));
        final semanticsLabel = tester.getSemantics(find.text(label)).label;
        expect(
          label.allMatches(semanticsLabel).length,
          1,
          reason: '"$label" must be announced once, got: $semanticsLabel',
        );
      }
    });

    testWidgets('shows slider on tablet width', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          const FocusTimerScreen(),
          mediaQueryData: const MediaQueryData(size: Size(900, 800)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(Slider), findsOneWidget);
    });

    testWidgets('duration slider has an adjustable accessible name', (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());
      final slider = find.byType(Slider);
      await tester.ensureVisible(slider);
      await tester.pumpAndSettle();
      final data = tester.getSemantics(slider).getSemanticsData();
      expect(data.label, contains(AppLocalizations.of(tester.element(slider))!.duration));
      expect(data.hasAction(SemanticsAction.increase), isTrue);
    });

    testWidgets('shows slider on mobile width and dragging changes duration',
        (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      final sliderFinder = find.byType(Slider);
      expect(sliderFinder, findsOneWidget);

      final before = tester.widget<Slider>(sliderFinder).value;
      await tester.drag(sliderFinder, const Offset(80, 0));
      await tester.pump();
      final after = tester.widget<Slider>(sliderFinder).value;
      expect(after, isNot(before));
    });

    testWidgets('displays stats from service with data', (tester) async {
      final statsService = _FakeStatsService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: statsService,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('1h 0m 0s'), findsOneWidget);
      expect(find.text('2h 30m 0s'), findsOneWidget);
      // Today's raw duration (2h) must not leak into the "This week" card.
      expect(find.text('2h 0m 0s'), findsNothing);
      expect(find.text('2/3'), findsOneWidget);
      expect(find.text('Recent Sessions'), findsOneWidget);
    });

    testWidgets('asks the service for focus sessions and renders the newest',
        (tester) async {
      final statsService = _FakeStatsService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: statsService,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The type filter must happen in the service, before its row limit
      // (#3395); filtering in the screen after the limit hid older focus
      // sessions behind newer non-focus ones.
      expect(statsService.lastRecentType, SessionType.focus);
      // Newest focus row (14:00) is rendered on the tab.
      expect(find.textContaining('2:00'), findsOneWidget);
    });

    testWidgets('failed recent-sessions read shows the error card, not []',
        (tester) async {
      final statsService = _FakeStatsService()..failRecent = true;
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: statsService,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);
      expect(find.text('Recent Sessions'), findsNothing);
    });

    testWidgets(
        'This week metric sums the last 7 days, not only today',
        (tester) async {
      // Today: 1h (stats card), today duration API: 2h, weekly API: 2.5h.
      // Regression guard for the weekly metric being fed by getTodayDurationMs.
      final statsService = _FakeStatsService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: statsService,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final weekCard = find.widgetWithText(MetricCard, '2h 30m 0s');
      expect(weekCard, findsOneWidget);
      // The weekly value must be the 7-day sum, distinct from today's values.
      expect(find.text('1h 0m 0s'), findsOneWidget);
      expect(find.text('2h 0m 0s'), findsNothing);
    });

    testWidgets(
        'leaving the foreground pauses the active session instead of reconciling',
        (tester) async {
      final service = FakeStudyTimerService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await service.startSession(plannedDurationMinutes: 25);
      await tester.pump();

      // Inactive/paused/hidden all mean "not in the foreground": the clock
      // is paused at the lifecycle boundary, never reconciled afterwards.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(service.pauseForLifecycleCalls, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(service.pauseForLifecycleCalls, 2);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(service.resumeFromLifecycleCalls, 1);
    });

    testWidgets('a user pause survives a lifecycle resume', (tester) async {
      final service = FakeStudyTimerService();
      await tester.pumpWidget(_wrapApp(
        const FocusTimerScreen(),
        serviceOverride: service,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await service.startSession(plannedDurationMinutes: 25);
      await tester.pump();

      // The student taps Pause.
      service.pauseSession();
      await tester.pump();
      expect(service.isPaused, isTrue);

      // Background and return to the foreground.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      // Returning must lift only the lifecycle pause: the student's pause
      // still holds, so no study time is recorded behind their back (#204).
      expect(service.isPaused, isTrue);
      expect(service.pauseCalls, 1);
      // Pins the wiring: only the lifecycle pause was lifted.
      expect(service.resumeFromLifecycleCalls, 1);
      expect(service.resumeCalls, 0);
    });

    testWidgets('navigator observes no pops initially', (tester) async {
      final observer = TestNavigatorObserver();
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen(), navigatorObserver: observer);

      expect(observer.poppedRoutes, isEmpty);
    });

    testWidgets('navigator pops via system back', (tester) async {
      final observer = TestNavigatorObserver();
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen(), navigatorObserver: observer);

      // The FocusTimerScreen itself is the root route and can never pop, so
      // a bare handlePopRoute() proves nothing. Push a real route on top and
      // assert the system back gesture actually pops it.
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      navigator.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('pushed route')),
      ));
      await tester.pumpAndSettle();
      expect(find.text('pushed route'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(observer.poppedRoutes, hasLength(1));
      expect(find.text('pushed route'), findsNothing);
    });

    testWidgets('break countdown consumes time spent backgrounded on resume (#1431)',
        (tester) async {
      await _pumpAndSwitchToTimer(tester, const FocusTimerScreen());

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Mark Complete'));
      await tester.pump();

      expect(find.text('Break Time!'), findsOneWidget);
      final before = _timerSeconds(tester.widget<Text>(_breakTimerText()).data!);

      // Background the app: the break timer stops, the timestamp is kept.
      _pushLifecycleState(tester, AppLifecycleState.paused);
      // Real wall-clock time passes while the app is away.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2100)),
      );
      _pushLifecycleState(tester, AppLifecycleState.resumed);
      await tester.runAsync(() async {});
      await tester.pump();

      final after = _timerSeconds(tester.widget<Text>(_breakTimerText()).data!);
      expect(
        before - after,
        greaterThanOrEqualTo(1),
        reason: 'the backgrounded time must be consumed from the break',
      );
      expect(
        before - after,
        lessThan(10),
        reason: 'only the elapsed time, not more, may be consumed',
      );
    });

    testWidgets('a break that expired while backgrounded ends on resume (#1431)',
        (tester) async {
      await _pumpAndSwitchToTimer(
        tester,
        const FocusTimerScreen(),
        settingsRepo: _FakeSettingsRepository(
          box: SettingsBox(
            breakDurationSeconds: 2,
            sessionDurationMinutes: 25,
            firstFocusVisit: false,
          ),
        ),
      );

      await _scrollTap(tester, find.text('Focus for 25 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await _scrollTap(tester, find.text('Mark Complete'));
      await tester.pump();

      expect(find.text('Break Time!'), findsOneWidget);

      _pushLifecycleState(tester, AppLifecycleState.paused);
      // Longer than the 2-second break, so it expires in the background.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2100)),
      );
      _pushLifecycleState(tester, AppLifecycleState.resumed);
      await tester.runAsync(() async {});
      await tester.pump();

      // The expired break must not restart with stale remaining time.
      expect(find.text('Break Time!'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('failed last focus session read is logged (#2086)',
        (tester) async {
      _installLogCapture();
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerScreen(),
        focusSessionRepo: _FailingLatestFocusSessionRepo(),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      _uninstallLogCapture();

      expect(
        _capturedLogs.any((l) =>
            l.contains('[W]') &&
            l.contains('Failed to load last focus session') &&
            l.contains('Hive read failed')),
        isTrue,
        reason: 'captured logs: $_capturedLogs',
      );
    });
  });

  group('FocusTimerScreen - first focus visit flag (#1571, #2020)', () {
    testWidgets('hidden Focus tab waits for first activation (#3516)',
        (tester) async {
      final settings = _FakeSettingsRepository();
      final subjects = _FakeSubjectRepo();
      final visible = ValueNotifier(false);
      addTearDown(visible.dispose);
      await tester.pumpWidget(_buildTestApp(
        ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (_, enabled, child) => TickerMode(enabled: enabled, child: child!),
          child: const FocusTimerScreen(),
        ),
        settingsRepo: settings,
        subjectRepo: subjects,
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(settings.reads, 0);
      expect(settings.visits, 0);
      expect(subjects.loads, 0);

      visible.value = true;
      await tester.pumpAndSettle();
      expect(settings.reads, greaterThan(0));
      expect(settings.visits, 1);
      expect(find.text('Got it'), findsOneWidget);
      visible.value = false;
      await tester.pump();
      visible.value = true;
      await tester.pumpAndSettle();
      expect(settings.visits, 1);
    });

    testWidgets('failed flag write is logged and the onboarding card stays',
        (tester) async {
      _installLogCapture();
      final settingsRepo = _FailingSettingsRepository(
        box: SettingsBox(firstFocusVisit: true),
      );
      await tester.pumpWidget(
          _buildTestApp(const FocusTimerScreen(), settingsRepo: settingsRepo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      _uninstallLogCapture();

      // The write was attempted exactly once and its failure is visible:
      // the flag stays true (so it retries next launch) and the card is
      // still shown for this visit instead of the failure being silent.
      expect(settingsRepo.updateAttempts, 1);
      expect(find.text('Got it'), findsOneWidget);
      expect(
        _capturedLogs.any((l) =>
            l.contains('[W]') &&
            l.contains('first focus visit') &&
            l.contains('settings write failed')),
        isTrue,
        reason: 'captured logs: $_capturedLogs',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('throwing flag write leaks no unhandled async error',
        (tester) async {
      _installLogCapture();
      final settingsRepo = _FailingSettingsRepository(throwOnUpdate: true);
      await tester.pumpWidget(
          _buildTestApp(const FocusTimerScreen(), settingsRepo: settingsRepo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      _uninstallLogCapture();

      expect(tester.takeException(), isNull);
      expect(find.text('Got it'), findsOneWidget);
      expect(
        _capturedLogs.any((l) =>
            l.contains('[W]') && l.contains('first focus visit')),
        isTrue,
        reason: 'captured logs: $_capturedLogs',
      );
    });
  });

  group('FocusTimerScreen - post-await dispose guards', () {
    setUp(() {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = const Size(800, 2000);
      view.devicePixelRatio = 1.0;
      addTearDown(view.reset);
    });

    testWidgets(
      'end-session completion after the screen is disposed does not setState after dispose',
      (tester) async {
        final cancelCompleter = Completer<Result<Session>>();
        final service =
            _DelayedCancelService(cancelCompleter: cancelCompleter);
        await tester.pumpWidget(
            _wrapApp(const FocusTimerScreen(), serviceOverride: service));
        // The active-session view runs a repeating pulse animation, so
        // discrete pumps are used instead of pumpAndSettle.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));

        // The active-session view renders the End affordance.
        await tester.ensureVisible(find.widgetWithText(OutlinedButton, 'End'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'End'));
        await tester.pump();

        // The screen is popped (State disposed) while cancelSession is
        // still in flight.
        await tester.pumpWidget(const SizedBox());

        // The cancellation completes after disposal. Without the mounted
        // guard this throws "setState() called after dispose()".
        cancelCompleter.complete(Result.success(service.currentSession!));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'exit-confirmation completion after the screen is disposed does not setState after dispose',
      (tester) async {
        final cancelCompleter = Completer<Result<Session>>();
        final service =
            _DelayedCancelService(cancelCompleter: cancelCompleter);
        await tester.pumpWidget(
            _wrapApp(const FocusTimerScreen(), serviceOverride: service));
        // The active-session view runs a repeating pulse animation, so
        // discrete pumps are used instead of pumpAndSettle.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));

        // The back gesture consults PopScope: with an active session
        // _onWillPop raises the exit confirmation dialog.
        final navigator =
            Navigator.of(tester.element(find.byType(FocusTimerScreen)));
        await navigator.maybePop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('End focus session?'), findsOneWidget);

        // Confirming ends the session: the dialog completes while
        // cancelSession is still in flight.
        await tester.tap(find.widgetWithText(TextButton, 'End Session'));
        await tester.pump();

        await tester.pumpWidget(const SizedBox());
        cancelCompleter.complete(Result.success(service.currentSession!));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'popping the route while init awaits the focus repository does not use ref after dispose (#2652)',
      (tester) async {
        final logs = <String>[];
        final original = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        try {
          final repoCompleter = Completer<FocusSessionRepository>();
          await tester.pumpWidget(_wrapApp(
            const _PushFocusHost(),
            focusSessionRepoFuture: repoCompleter.future,
          ));
          await tester.pump();
          await tester.tap(find.text('open-focus'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.byType(FocusTimerScreen), findsOneWidget);

          // Remove the route while _initService is still awaiting the
          // repository future, disposing the State mid-load (the same
          // disposal a pop causes, without waiting for the pop animation).
          final screenContext =
              tester.element(find.byType(FocusTimerScreen));
          Navigator.of(screenContext)
              .removeRoute(ModalRoute.of(screenContext)!);
          await tester.pump();
          expect(find.byType(FocusTimerScreen), findsNothing);

          // The awaited dependency resolves after disposal. Without the
          // mounted guard the continuation reads ref and Riverpod throws
          // "Cannot use ref after the widget was disposed".
          repoCompleter.complete(_FakeFocusSessionRepo());
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));

          expect(tester.takeException(), isNull);
          expect(
            logs.where((l) =>
                l.contains('Cannot use "ref" after the widget was disposed')),
            isEmpty,
          );
        } finally {
          debugPrint = original;
        }
      },
    );
  });

  group('FocusTimerScreen - chip theme colors', () {
    testWidgets(
      'study hub Type and Questions choice chips use readable themed label and icon colors',
      (tester) async {
        final theme = AppTheme.lightTheme();
        await tester.pumpWidget(
          _buildTestApp(
            const FocusTimerScreen(),
            theme: theme,
            subjectRepo: _FakeSubjectRepo(
              subjects: [Subject(id: 's1', name: 'Math')],
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final selectedTypeChip =
            find.widgetWithText(ChoiceChip, 'Spaced Repetition');
        final unselectedTypeChip =
            find.widgetWithText(ChoiceChip, 'Quick Practice');

        // Selected session type defaults to Spaced Repetition; unselected includes Quick Practice.
        final selectedTypeStyle = DefaultTextStyle.of(
          tester.element(
            find.descendant(
              of: selectedTypeChip,
              matching: find.text('Spaced Repetition'),
            ),
          ),
        ).style;
        final unselectedTypeStyle = DefaultTextStyle.of(
          tester.element(
            find.descendant(
              of: unselectedTypeChip,
              matching: find.text('Quick Practice'),
            ),
          ),
        ).style;
        expect(selectedTypeStyle.color, theme.colorScheme.onSecondaryContainer);
        expect(unselectedTypeStyle.color, theme.colorScheme.onSurfaceVariant);

        final selectedIcon = tester.widget<Icon>(
          find.descendant(
            of: selectedTypeChip,
            matching: find.byIcon(Icons.replay),
          ),
        );
        final unselectedIcon = tester.widget<Icon>(
          find.descendant(
            of: unselectedTypeChip,
            matching: find.byIcon(Icons.quickreply),
          ),
        );
        expect(selectedIcon.color, theme.colorScheme.onSecondaryContainer);
        expect(unselectedIcon.color, theme.colorScheme.onSurfaceVariant);

        // Selected question count defaults to 10; unselected includes 5.
        final selectedCountStyle = DefaultTextStyle.of(
          tester.element(
            find.descendant(
              of: find.widgetWithText(ChoiceChip, '10'),
              matching: find.text('10'),
            ),
          ),
        ).style;
        final unselectedCountStyle = DefaultTextStyle.of(
          tester.element(
            find.descendant(
              of: find.widgetWithText(ChoiceChip, '5'),
              matching: find.text('5'),
            ),
          ),
        ).style;
        expect(selectedCountStyle.color, theme.colorScheme.onSecondaryContainer);
        expect(unselectedCountStyle.color, theme.colorScheme.onSurfaceVariant);
      },
    );
  });

  group('FocusTimerScreen - restore after restart (#3483)', () {
    Session killedSession() => Session(
          id: 'killed',
          studentId: 'test-student',
          type: SessionType.focus,
          startTime: DateTime.now().subtract(const Duration(minutes: 5)),
          plannedDurationMinutes: 25,
          status: SessionStatus.inProgress,
        );

    testWidgets('offers Resume and resumes with the reconciled elapsed time',
        (tester) async {
      final service = _RestorableSessionService(killedSession());
      await tester.pumpWidget(
        _wrapApp(const FocusTimerScreen(), serviceOverride: service),
      );
      await tester.pumpAndSettle();

      expect(find.text('Resume focus session?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Resume'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Resume focus session?'), findsNothing);
      expect(find.byType(FocusTimerWidget), findsOneWidget);
      // The reconciled ~5 minutes are what the timer displays (the exact
      // value drifts with real test execution time).
      expect(service.elapsedSeconds, closeTo(300, 5));
      expect(
        tester.widget<FocusTimerWidget>(find.byType(FocusTimerWidget)).elapsedSeconds,
        service.elapsedSeconds,
      );
    });

    testWidgets('Dismiss closes the row once with the credit and no break',
        (tester) async {
      final service = _RestorableSessionService(killedSession());
      await tester.pumpWidget(
        _wrapApp(const FocusTimerScreen(), serviceOverride: service),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Dismiss and keep time'));
      await tester.pumpAndSettle();

      expect(service.completeCalls, 1);
      // A reconciled session did not just finish: no break view.
      expect(find.text('Break Time!'), findsNothing);
    });
  });
}
