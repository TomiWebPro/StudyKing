import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/core/providers/app_providers.dart' show notificationServiceProvider;
import 'package:studyking/features/focus_mode/services/focus_practice_service.dart';
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart' show spacedRepetitionServiceProvider, masteryGraphServiceProvider;
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider;

final _focusModeLogger = const Logger('FocusModeProviders');

/// Seam so tests can inject a fake service and observe its disposal (#1440).
final studyTimerServiceFactoryProvider =
    Provider<StudyTimerService Function()>((ref) {
  final repository = ref.watch(sessionRepositoryProvider);
  final notificationService = ref.watch(notificationServiceProvider);
  return () => StudyTimerService(
        repository: repository,
        notificationService: notificationService,
      );
});

final studyTimerServiceProvider = Provider<StudyTimerService>((ref) {
  final service = ref.watch(studyTimerServiceFactoryProvider)();
  // StudyTimerService owns a Timer.periodic; without this the timer
  // outlives the ProviderContainer (tests, hot restart) (#1440).
  ref.onDispose(() {
    service.dispose();
  });
  return service;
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
    throw StateError(
      'Failed to initialize FocusSessionRepository: ${initResult.error}',
    );
  }
  return repository;
});
