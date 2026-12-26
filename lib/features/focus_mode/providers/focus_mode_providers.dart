import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/countdown.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show notificationServiceProvider, settingsProvider;
import 'package:studyking/features/focus_mode/services/focus_practice_service.dart';
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart' show spacedRepetitionServiceProvider, masteryGraphServiceProvider;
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
final focusPracticeServiceProvider = Provider<FocusPracticeService>((ref) {
  return FocusPracticeService(
    srService: ref.watch(spacedRepetitionServiceProvider),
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
