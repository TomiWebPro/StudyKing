import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/mentor/providers/mentor_providers.dart';
import 'package:studyking/features/onboarding/providers/onboarding_providers.dart';
import 'package:studyking/features/onboarding/services/onboarding_service.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/services/syllabus_resolver.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/providers/question_providers.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart';
import 'package:studyking/features/teaching/providers/lesson_feedback_providers.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/main.dart' show MainScreen;
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/core/providers/app_providers.dart';

import 'fakes.dart';

/// Shared fakes for MainScreen widget tests, kept here so the pure widget
/// test ([main_screen_test.dart]) and the Hive-backed settings-box test
/// ([main_screen_hive_test.dart]) share one no-Hive harness (#1644).

class ShellFakeSubjectRepository extends SubjectRepository {
  @override
  Future<Result<List<Subject>>> getAll() async => Result.success([]);
}

class ShellFakeSubjectsRepositoryNotifier extends SubjectsRepositoryNotifier {
  final SubjectRepository repo;
  ShellFakeSubjectsRepositoryNotifier(this.repo);

  @override
  Future<SubjectRepository> build() async => repo;
}

class ShellFakeSpacedRepetitionService extends SpacedRepetitionService {
  ShellFakeSpacedRepetitionService()
    : super(
        questionRepo: FakeQuestionRepository(),
        attemptRepo: FakeAttemptRepository(),
      );

  @override
  Future<Result<int>> getSubjectDueCount(String subjectId) async {
    return Result.success(0);
  }

  @override
  Future<Result<List<Question>>> getPracticeQuestions(String subjectId) async {
    return Result.success([]);
  }
}

/// Mastery service shell whose repositories are all null-object fakes, so
/// constructing it never builds real Hive-backed repositories (#1644).
class ShellFakeMasteryGraphService extends MasteryGraphService {
  ShellFakeMasteryGraphService()
      : super(
          masteryStateRepo: FakeMasteryStateRepository(),
          questionMasteryRepo: FakeQuestionMasteryStateRepository(),
          topicDependencyRepo: FakeTopicDependencyRepository(),
          questionEvaluationRepo: FakeQuestionEvaluationRepository(),
        );

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(
    String studentId,
  ) async {
    return Result.success([]);
  }

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(
    String studentId,
  ) async {
    return Result.success({
      'totalTopics': 0,
      'masteredTopics': 0,
      'weakTopics': 0,
      'averageAccuracy': 0.0,
      'avgReadiness': 0.0,
    });
  }

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async {
    return Result.success([]);
  }
}

class ShellFakeLlmService extends LlmService {
  ShellFakeLlmService({String apiKey = ''})
    : super(
        config: LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: apiKey,
        ),
      );

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    yield 'Mock response';
  }
}

/// Tutor-session repository stub recording [getActiveSessions] calls, so
/// tests can prove the orphaned-session check ran (#2272).
class RecordingTutorSessionRepository extends TutorSessionRepository {
  int getActiveSessionsCalls = 0;

  String? lastActiveSessionsStudentId;

  @override
  Future<Result<List<TutorSession>>> getActiveSessions(String studentId) async {
    getActiveSessionsCalls++;
    lastActiveSessionsStudentId = studentId;
    return Result.success([]);
  }
}

/// Settings repository stub that never touches Hive, so the settings box
/// stays closed in tests that exercise the closed-box path (#2272).
class FakeSettingsRepository extends SettingsRepository {
  @override
  Future<Result<SettingsBox>> getSettings() async {
    return Result.success(SettingsBox());
  }
}

class ShellFakeStudyProgressTracker extends StudyProgressTracker {
  ShellFakeStudyProgressTracker()
    : super(
        attemptRepo: FakeAttemptRepository(),
        masteryService: ShellFakeMasteryGraphService(),
        l10n: lookupAppLocalizations(const Locale('en')),
      );

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId) async {
    return Result.success({});
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getWeeklyTrend(
    int weeks, {
    String? studentId,
    DateTime? now,
  }) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async {
    return Result.success([]);
  }
}

/// Student-id service stub: hands out a different id than the
/// [MainScreen.fixedStudentId] seam, so tests can prove the seam wins
/// (#2647), and a controllable absence length for the catch-up check
/// (#2649).
class StubStudentIdService extends StudentIdService {
  StubStudentIdService({this.daysSinceLastActivity = -1});

  final int daysSinceLastActivity;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Result<String> getStudentId() => Result.success('service-student');

  @override
  int getDaysSinceLastActivity() => daysSinceLastActivity;
}

/// Plan service stub recording catch-up extensions and returning
/// [extendResult], so tests can prove a failed extension is surfaced
/// instead of being discarded (#2649).
class FakePersonalLearningPlanService extends PersonalLearningPlanService {
  FakePersonalLearningPlanService(this.extendResult)
      : super(
          masteryService: ShellFakeMasteryGraphService(),
          repository: FakeMasteryGraphRepository(),
          topicRepository: FakeTopicRepository(),
          planRepository: FakePlanRepository(),
          adherenceRepository: FakePlanAdherenceRepository(),
          roadmapRepository: FakeRoadmapRepository(),
          questionRepository: FakeQuestionRepository(),
        );

  final Result<void> extendResult;
  int extendPlanCalls = 0;
  String? lastStudentId;
  int? lastExtraDays;

  @override
  Future<Result<void>> extendPlan(String studentId, int extraDays) async {
    extendPlanCalls++;
    lastStudentId = studentId;
    lastExtraDays = extraDays;
    return extendResult;
  }
}

/// Planner stub serving [planResult] through the injected [planService], so
/// MainScreen's catch-up flow can be driven without Hive (#2649).
class FakeShellPlannerService extends PlannerService {
  FakeShellPlannerService({
    required PersonalLearningPlanService planService,
    required this.planResult,
  }) : super(
          planRepo: FakePlanRepository(),
          masteryService: ShellFakeMasteryGraphService(),
          topicRepository: FakeTopicRepository(),
          roadmapRepo: FakeRoadmapRepository(),
          planService: planService,
          sessionRepo: FakeSessionRepository(),
          pendingActionRepo: FakePendingActionRepository(),
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          syllabusResolver: fakeSyllabusResolver(),
          adherenceRepo: FakePlanAdherenceRepository(),
          planContextRepo: FakePlanContextRepository(),
          fixedStudentId: 'test-student',
        );

  final Result<PersonalLearningPlan?> planResult;
  int loadExistingPlanCalls = 0;

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    loadExistingPlanCalls++;
    return planResult;
  }
}

SyllabusResolver fakeSyllabusResolver() => SyllabusResolver(
  topicRepository: FakeTopicRepository(),
  masteryRepository: FakeMasteryGraphRepository(),
  questionRepository: FakeQuestionRepository(),
);

/// Default planner stub for the shell: no plan, no catch-up dialog.
FakeShellPlannerService defaultShellPlannerService() => FakeShellPlannerService(
  planService: FakePersonalLearningPlanService(Result.success(null)),
  planResult: Result.success(null),
);

/// Pumps the [MainScreen] shell with every Hive-backed dependency faked.
Widget buildMainScreenApp({
  OnboardingService? onboardingService,
  DatabaseService? databaseService,
  SettingsRepository? settingsRepository,
  StudentIdService? studentIdService,
  PlannerService? plannerService,
}) {
  return ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(
        databaseService ?? fakeDatabaseService(),
      ),
      studentIdServiceProvider.overrideWithValue(
        studentIdService ?? StubStudentIdService(),
      ),
      plannerServiceProvider.overrideWithValue(
        plannerService ?? defaultShellPlannerService(),
      ),
      if (onboardingService != null)
        onboardingServiceProvider.overrideWithValue(onboardingService),
      subjectsRepositoryProvider.overrideWith(
        () => ShellFakeSubjectsRepositoryNotifier(
          ShellFakeSubjectRepository(),
        ),
      ),
      spacedRepetitionServiceProvider.overrideWithValue(
        ShellFakeSpacedRepetitionService(),
      ),
      questionRepositoryProvider.overrideWithValue(FakeQuestionRepository()),
      masteryGraphServiceProvider.overrideWithValue(
        ShellFakeMasteryGraphService(),
      ),
      llmServiceProvider.overrideWithValue(ShellFakeLlmService()),
      mentorProgressTrackerProvider.overrideWithValue(
        ShellFakeStudyProgressTracker(),
      ),
      mentorModelIdProvider.overrideWithValue('test-model'),
      settingsProvider.overrideWith(
        (ref) => SettingsController(
          settingsRepository ?? FakeSettingsRepository(),
        ),
      ),
      // Repositories constructed directly by providers (not via
      // databaseProvider) are faked too, so no tab touches a Hive box.
      subjectRepositoryProvider.overrideWithValue(
        ShellFakeSubjectRepository(),
      ),
      sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
      flashcardRepositoryProvider.overrideWithValue(FakeFlashcardRepository()),
      lessonFeedbackRepositoryProvider.overrideWithValue(
        FakeLessonFeedbackRepository(),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      routes: {AppRoutes.settings: (_) => const SettingsScreen()},
      home: const MainScreen(fixedStudentId: 'test-student'),
    ),
  );
}
