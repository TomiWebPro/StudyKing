import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/providers/shared_providers.dart' show l10nProvider, databaseProvider;
import 'package:studyking/core/providers/llm_providers.dart' show llmServiceProvider, modelRouterProvider, systemMonitorServiceProvider;
import 'package:studyking/core/providers/service_providers.dart' show learningMethodAnalyticsServiceProvider;
import 'package:studyking/core/services/llm/model_router.dart' show LlmTaskType;
import 'package:studyking/core/providers/llm_agent_providers.dart' show llmAgentProvider, longTermMemoryProvider;
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/features/mentor/services/syllabus_focus_service.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_recap_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider, readinessScorerProvider;
import 'package:studyking/features/questions/providers/question_providers.dart'
    show sourceRepositoryProvider;
import 'package:studyking/features/planner/providers/planner_providers.dart' show plannerServiceProvider;
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

final _mentorProvidersLogger = const Logger('MentorProviders');

final mentorAttemptRepositoryProvider = Provider<AttemptRepository>((ref) {
  return AttemptRepository();
});

final mentorProgressTrackerProvider = Provider<StudyProgressTracker>((ref) {
  final l10n = ref.watch(l10nProvider);
  final defaultL10n = l10n ?? ((){
    _mentorProvidersLogger.w('l10nProvider returned null for mentorProgressTrackerProvider, using English fallback');
    return lookupAppLocalizations(const Locale('en'));
  })();
  final tracker = StudyProgressTracker(
    attemptRepo: ref.watch(mentorAttemptRepositoryProvider),
    masteryService: ref.watch(masteryGraphServiceProvider),
    sessionRepo: ref.watch(mentorSessionRepositoryProvider),
    questionRepo: ref.watch(databaseProvider).questionRepository,
    l10n: l10n ?? defaultL10n,
  );
  if (l10n != null) {
    tracker.updateLocalization(l10n);
  }
  ref.listen(l10nProvider, (_, next) {
    if (next != null) {
      tracker.updateLocalization(next);
    }
  });
  return tracker;
});

final mentorEngagementNudgeRepoProvider = Provider<EngagementNudgeRepository>((ref) {
  return EngagementNudgeRepository();
});

final mentorSessionRepositoryProvider = Provider<SessionRepository>((ref) {
  return SessionRepository();
});

/// Read-only access to persisted end-of-lesson recaps so the mentor's system
/// prompt can include how recent classes actually went (vision §Mentor
/// "persistent mentor that understands the student's history").
final mentorLessonRecapRepositoryProvider =
    Provider<LessonRecapRepository>((ref) {
  return LessonRecapRepository();
});

/// Persists the mentor conversation so the "persistent mentor" keeps its
/// history across app restarts (#665). Shares the app's opened
/// `DatabaseService.conversationRepository`; the mentor uses its own
/// `mentor_<studentId>` session id inside it.
final mentorConversationRepositoryProvider =
    Provider<ConversationRepository>((ref) {
  return ref.watch(databaseProvider).conversationRepository;
});

final mentorModelIdProvider = Provider<String>((ref) {
  return ref.watch(modelRouterProvider).resolve(LlmTaskType.mentor);
});

/// Shared, mutable holder for the student's explicit syllabus focus, set
/// mid-conversation by the [SwitchSyllabusFocusTool] and read by the
/// [MentorContextBuilder] on every context rebuild (Vision Next-Term §3.1).
final syllabusFocusServiceProvider = Provider<SyllabusFocusService>((ref) {
  return SyllabusFocusService();
});

final mentorServiceProvider = Provider.family<MentorService, String>((ref, studentId) {
  final l10n = ref.watch(l10nProvider);
  return MentorService(
    database: ref.watch(databaseProvider),
    llmService: ref.watch(llmServiceProvider),
    masteryService: ref.watch(masteryGraphServiceProvider),
    progressTracker: ref.watch(mentorProgressTrackerProvider),
    plannerService: ref.watch(plannerServiceProvider),
    nudgeRepo: ref.watch(mentorEngagementNudgeRepoProvider),
    sessionRepository: ref.watch(mentorSessionRepositoryProvider),
    conversationRepo: ref.watch(mentorConversationRepositoryProvider),
    sourceRepository: ref.watch(sourceRepositoryProvider),
    modelId: ref.watch(mentorModelIdProvider),
    studentId: studentId,
    localeName: l10n?.localeName ?? 'en',
    agent: ref.watch(llmAgentProvider(studentId)),
    longTermMemory: ref.watch(longTermMemoryProvider),
    systemMonitor: ref.watch(systemMonitorServiceProvider),
    focusService: ref.watch(syllabusFocusServiceProvider),
    readinessScorer: ref.watch(readinessScorerProvider),
    lessonRecapRepository: ref.watch(mentorLessonRecapRepositoryProvider),
    learningAnalyticsService: ref.watch(learningMethodAnalyticsServiceProvider),
  );
});
