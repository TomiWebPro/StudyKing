import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/countdown.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show badgeServiceProvider, notificationServiceProvider, planOrchestratorProvider, settingsProvider;
import 'package:studyking/core/providers/service_providers.dart'
    show StudentIdResolverRef;
import 'package:studyking/features/focus_mode/services/focus_completion_effects.dart';
import 'package:studyking/features/focus_mode/services/focus_practice_service.dart';
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart' show masteryGraphServiceProvider;
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider;

final _focusModeLogger = const Logger('FocusModeProviders');

/// Raised when [FocusSessionRepository.init] fails. Consumers receive this
/// instead of a repository whose box never opened, so the cause is visible
/// once, at init, rather than as a generic failure on every later call.
class FocusSessionRepositoryInitException implements Exception {
  final String? error;

  const FocusSessionRepositoryInitException(this.error);

  @override
  String toString() =>
      'FocusSessionRepositoryInitException: ${error ?? 'unknown error'}';
}

/// Factory override permits lifecycle verification with a test service.
final studyTimerServiceFactoryProvider = Provider<StudyTimerService Function()>((ref) {
  final repository = ref.watch(sessionRepositoryProvider);
  final notificationService = ref.watch(notificationServiceProvider);
  return () => StudyTimerService(
    repository: repository,
    notificationService: notificationService,
    dailyCapMinutes: () => ref.read(settingsProvider).dailyCapMinutes,
  );
});

final studyTimerServiceProvider = Provider<StudyTimerService>((ref) {
  final service = ref.watch(studyTimerServiceFactoryProvider)();
  ref.onDispose(service.dispose);
  return service;
});

/// What is left of the running session, for what shows it outside its page:
/// the navigation, and the sand in the glass.
final focusCountdownProvider = Provider<Countdown>((ref) {
  final service = ref.watch(studyTimerServiceProvider);
  final time = Countdown();
  void update() {
    final session = service.currentSession;
    if (session == null) {
      time.stop();
      return;
    }
    final whole = Duration(minutes: session.plannedDurationMinutes ?? 25);
    time.run(
      whole - Duration(seconds: service.elapsedSeconds),
      whole: whole,
      resting: service.isPaused,
    );
  }

  void onTick(int elapsedMs) => update();
  service
    ..addOnTick(onTick)
    ..addOnChange(update);
  update();
  ref.onDispose(() {
    service
      ..removeOnTick(onTick)
      ..removeOnChange(update);
    time.dispose();
  });
  return time;
});

/// The break that ended last, by the session it followed.
///
/// The Focus tab and a Focus page opened on top of it both show the break of
/// one session; whichever ends it ends it for both (#2279).
final endedFocusBreakProvider =
    StateProvider<({String sessionId, bool expired})?>((ref) => null);

/// Root-scoped completion side effects for the shared timer (issue #2197).
///
/// Non-autoDispose on purpose: once the Focus screen has read it, the
/// listener it registered on [studyTimerServiceProvider] stays alive for the
/// app lifetime, so a session completing while the Focus tab is unmounted
/// still records plan adherence and checks badges. Each completed session is
/// handled exactly once by [FocusCompletionEffects].
final focusCompletionEffectsProvider = Provider<FocusCompletionEffects>((ref) {
  final timerService = ref.watch(studyTimerServiceProvider);
  final effects = FocusCompletionEffects(
    addOnSessionComplete: timerService.addOnSessionComplete,
    removeOnSessionComplete: timerService.removeOnSessionComplete,
    recordAdherence: (session) => _recordFocusAdherence(ref, session),
    checkBadges: () => _checkFocusBadges(ref),
  );
  ref.onDispose(effects.dispose);
  return effects;
});

Future<void> _recordFocusAdherence(Ref ref, Session session) async {
  // Read every dependency before the first await: a container disposed
  // mid-flight must not be touched afterwards.
  final planOrchestrator = ref.read(planOrchestratorProvider);
  final elapsedSeconds = session.actualDurationMs ~/ msPerSecond;
  final actualMinutes = (elapsedSeconds / 60).ceil().clamp(1, 480);
  final studentId = await ref.requireStudentId();
  final result = await planOrchestrator.recordActivity(
    studentId: studentId,
    actualMinutes: actualMinutes,
  );
  if (result.isFailure) {
    _focusModeLogger.w('Failed to record focus-mode adherence: ${result.error}');
  }
}

Future<void> _checkFocusBadges(Ref ref) async {
  final badgeService = ref.read(badgeServiceProvider);
  final studentId = await ref.requireStudentId();
  if (studentId.isEmpty) {
    _focusModeLogger.w('Badge check skipped: student id not resolved');
    return;
  }
  final result = await badgeService.checkAndUnlockBadges(studentId);
  if (result.isFailure) {
    _focusModeLogger.w('Badge check failed: ${result.error}');
  }
}

final focusPracticeServiceProvider = Provider<FocusPracticeService>((ref) {
  return FocusPracticeService(
    masteryGraphService: ref.watch(masteryGraphServiceProvider),
    questionRepository: ref.watch(questionRepositoryProvider),
  );
});

/// Seam so tests can inject a repository whose `init()` fails (#1075).
final focusSessionRepositoryFactoryProvider =
    Provider<FocusSessionRepository Function()>(
  (ref) => () => FocusSessionRepository(),
);

final focusSessionRepositoryProvider = FutureProvider<FocusSessionRepository>((ref) async {
  final repository = ref.watch(focusSessionRepositoryFactoryProvider)();
  final initResult = await repository.init();
  if (initResult.isFailure) {
    _focusModeLogger.w(
      'Failed to initialize FocusSessionRepository: ${initResult.error}',
    );
    // Surface the failure as an AsyncError (retriable via invalidate)
    // instead of handing out a repository whose box is null and whose
    // every method then fails with a generic "call init() first" error.
    throw FocusSessionRepositoryInitException(initResult.error);
  }
  return repository;
});
