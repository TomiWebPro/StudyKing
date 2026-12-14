import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show badgeServiceProvider, planOrchestratorProvider;
import 'package:studyking/core/providers/shared_providers.dart'
    show settingsRepositoryProvider;
import 'package:studyking/core/services/badge_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:studyking/features/focus_mode/presentation/focus_timer_screen.dart';
import 'package:studyking/features/focus_mode/providers/focus_mode_providers.dart'
    show focusSessionRepositoryProvider, studyTimerServiceProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakeSessionRepo extends SessionRepository {}

class _FakeSubjectRepo extends SubjectRepository {
  @override
  Future<Result<List<Subject>>> getAll() async => Result.success(const []);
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

class _FakeFocusSessionRepo extends FocusSessionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<FocusSession?>> getLatest() async => Result.success(null);

  @override
  Future<Result<void>> save(FocusSession session) async {
    return Result.success(null);
  }
}

class _FakeSettingsRepository extends SettingsRepository {
  final SettingsBox _box;
  _FakeSettingsRepository({SettingsBox? box}) : _box = box ?? SettingsBox();

  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(_box);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async =>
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
  }) async {
    recordCalls++;
    return Result.success(null);
  }
}

class _CountingBadgeService extends BadgeService {
  _CountingBadgeService() : super();
  int checkCalls = 0;

  @override
  Future<Result<List<BadgeModel>>> checkAndUnlockBadges(
      String studentId) async {
    checkCalls++;
    return Result.success([]);
  }
}

/// Simulates the post-fix service contract: [reconcileElapsedMs] reports
/// whether it already started completion, while the session still looks
/// active (its async save has not finished yet).
class _ResumeFakeTimerService extends StudyTimerService {
  _ResumeFakeTimerService({required this.reconcileReportsCompletion})
      : super(repository: _FakeSessionRepo());

  final bool reconcileReportsCompletion;
  int reconcileCalls = 0;
  int completeCalls = 0;
  final List<void Function(Session)> _completeCallbacks = [];
  final List<void Function(int elapsedMs)> _tickCallbacks = [];

  void fireTick() {
    for (final cb in List.of(_tickCallbacks)) {
      cb(elapsedMs);
    }
  }

  @override
  bool get hasActiveSession => true;

  @override
  bool get isPaused => false;

  @override
  int get elapsedMs => 25 * 60 * 1000;

  @override
  int get elapsedSeconds => 25 * 60;

  @override
  Session? get currentSession => Session(
        id: 'resume_session',
        studentId: '',
        type: SessionType.focus,
        startTime: DateTime.now(),
        plannedDurationMinutes: 25,
      );

  @override
  void addOnSessionComplete(void Function(Session) callback) {
    _completeCallbacks.add(callback);
  }

  @override
  void removeOnSessionComplete(void Function(Session) callback) {
    _completeCallbacks.remove(callback);
  }

  @override
  void addOnTick(void Function(int elapsedMs) callback) {
    _tickCallbacks.add(callback);
  }

  @override
  void removeOnTick(void Function(int elapsedMs) callback) {
    _tickCallbacks.remove(callback);
  }

  @override
  Result<bool> reconcileElapsedMs(int expectedMs) {
    reconcileCalls++;
    return Result.success(reconcileReportsCompletion);
  }

  @override
  Future<Result<Session>> completeSession() async {
    completeCalls++;
    final session = Session(
      id: 'resume_session',
      studentId: '',
      type: SessionType.focus,
      startTime: DateTime.now(),
      endTime: DateTime.now(),
      plannedDurationMinutes: 25,
      actualDurationMs: elapsedMs,
      completed: true,
    );
    for (final cb in List.of(_completeCallbacks)) {
      cb(session);
    }
    return Result.success(session);
  }

  @override
  Future<Result<Session>> cancelSession() async =>
      Result.failure('No_active_session');

  @override
  Result<void> pauseSession() => Result.success(null);

  @override
  Result<void> resumeSession() => Result.success(null);

  @override
  Future<Result<int>> getDailyCapMinutes() async => Result.success(0);

  @override
  Future<Result<bool>> isDailyCapReached(int additionalMinutes) async =>
      Result.success(false);

  @override
  Future<Result<bool>> isDailyCapExceededMidSession() async =>
      Result.success(false);

  @override
  Future<Result<int>> getRemainingDailyCapMinutes() async =>
      Result.success(-1);

  @override
  Future<Result<Map<String, dynamic>>> getTodayStats() async =>
      Result.success({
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
  Future<Result<int>> getWeeklyDurationMs() async => Result.success(0);

  @override
  Future<Result<List<Session>>> getRecentSessions({int limit = 10}) async =>
      Result.success([]);

  @override
  Future<Result<void>> dispose() async => Result.success(null);
}

Widget _wrapApp({
  required StudyTimerService timerService,
  required PlanAdherenceOrchestrator planOrchestrator,
  required BadgeService badgeService,
}) {
  return ProviderScope(
    overrides: [
      sessionRepositoryProvider.overrideWithValue(_FakeSessionRepo()),
      studyTimerServiceProvider.overrideWithValue(timerService),
      subjectsRepositoryProvider.overrideWith(
        () => _TestSubjectsNotifier(_FakeSubjectRepo()),
      ),
      focusSessionRepositoryProvider
          .overrideWith((ref) async => _FakeFocusSessionRepo()),
      badgeServiceProvider.overrideWithValue(badgeService),
      settingsRepositoryProvider.overrideWithValue(
        _FakeSettingsRepository(box: SettingsBox(firstFocusVisit: false)),
      ),
      planOrchestratorProvider.overrideWith((ref) => planOrchestrator),
    ],
    child: MediaQuery(
      data: const MediaQueryData(size: Size(800, 2000)),
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const FocusTimerScreen(),
      ),
    ),
  );
}

/// Drives the screen through a background/resume cycle whose gap exceeds
/// the 2 s reconcile threshold. The gap is real wall-clock time (the
/// screen compares [DateTime.now] values), so the wait runs via
/// [WidgetTester.runAsync]: a plain [Future.delayed] would deadlock in
/// the fake async zone that hosts widget tests.
Future<void> _resumeAfterBackground(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 2200)),
  );
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  group('FocusTimerScreen resume past planned duration', () {
    testWidgets('does not complete again when reconcile already did',
        (tester) async {
      final timerService =
          _ResumeFakeTimerService(reconcileReportsCompletion: true);
      final planOrchestrator = _CountingPlanOrchestrator();
      final badgeService = _CountingBadgeService();
      await tester.pumpWidget(_wrapApp(
        timerService: timerService,
        planOrchestrator: planOrchestrator,
        badgeService: badgeService,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      timerService.fireTick();
      await tester.pump();
      await _resumeAfterBackground(tester);

      expect(timerService.reconcileCalls, 1);
      expect(timerService.completeCalls, 0);
      expect(planOrchestrator.recordCalls, 0);
      expect(badgeService.checkCalls, 0);
    });

    testWidgets('completes exactly once when reconcile did not',
        (tester) async {
      final timerService =
          _ResumeFakeTimerService(reconcileReportsCompletion: false);
      final planOrchestrator = _CountingPlanOrchestrator();
      final badgeService = _CountingBadgeService();
      await tester.pumpWidget(_wrapApp(
        timerService: timerService,
        planOrchestrator: planOrchestrator,
        badgeService: badgeService,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      timerService.fireTick();
      await tester.pump();
      await _resumeAfterBackground(tester);

      expect(timerService.reconcileCalls, 1);
      expect(timerService.completeCalls, 1);
      expect(planOrchestrator.recordCalls, 1);
      expect(badgeService.checkCalls, 1);
    });
  });
}
