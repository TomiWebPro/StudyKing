// Registry-driven golden matrix for the top-level presentation screens
// tracked by #2359. Every screen is one `ScreenGoldenEntry`; the shared
// runner in test/helpers/screen_golden_registry.dart renders the documented
// matrix (en/es × phone/desktop × light/dark × 1.0/1.5/2.0 text scale) and
// asserts the variants actually differ.
//
// See docs/development/visual-testing.md and AGENTS.md (hand-written fakes,
// ProviderScope overrides, no Hive I/O, fixed student id).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart' show NoopAsrEngine;
import 'package:studyking/core/data/extraction/ocr_engine.dart' show OcrMode;
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/llm_providers.dart'
    show
        backupApiKeyProvider,
        taskModelConfigProvider,
        backupBaseUrlProvider,
        backupLlmProviderProvider,
        backupModelProvider,
        llmServiceProvider,
        llmTaskManagerProvider;
import 'package:studyking/core/providers/ocr_provider.dart' show ocrModeProvider;
import 'package:studyking/core/providers/prep_budget_providers.dart' show prepBudgetServiceProvider;
import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdServiceProvider, studentIdValueProvider, voiceServiceProvider;
import 'package:studyking/core/providers/shared_providers.dart' show settingsProvider, SettingsController;
import 'package:studyking/core/providers/app_providers.dart'
    show
        apiBaseUrlProvider,
        apiKeyProvider,
        badgeServiceProvider,
        engagementAdherenceRepoProvider,
        localeProvider,
        llmProviderProvider,
        planOrchestratorProvider,
        selectedModelProvider,
        settingsRepositoryProvider;
import 'package:studyking/core/routes/app_router.dart'
    show LessonDetailArgs, PracticeSessionArgs;
import 'package:studyking/core/services/badge_service.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart' show LlmProvider;
import 'package:studyking/core/services/llm/model_router.dart'
    show TaskModelConfig;
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/instrumentation_service.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/dashboard/presentation/screens/topic_detail_screen.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/features/focus_mode/presentation/focus_timer_screen.dart';
import 'package:studyking/features/focus_mode/providers/focus_mode_providers.dart'
    show focusSessionRepositoryProvider, studyTimerServiceProvider;
import 'package:studyking/features/ingestion/presentation/source_detail_screen.dart';
import 'package:studyking/features/ingestion/presentation/upload_screen.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart'
    show whisperAsrEngineProvider, bulkIngestionServiceProvider;
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/presentation/lesson_detail_screen.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart'
    show lessonRepositoryProvider;
import 'package:studyking/features/practice/presentation/screens/exam_session_screen.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/features/settings/presentation/api_config_screen.dart';
import 'package:studyking/features/settings/presentation/task_models_screen.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_recap_repository.dart';
import 'package:studyking/features/teaching/providers/teaching_providers.dart'
    show lessonRecapServiceProvider;
import 'package:studyking/features/teaching/services/lesson_recap_service.dart';
import 'package:studyking/features/dashboard/providers/dashboard_data_providers.dart'
    show dashboardInitProvider;
import 'package:studyking/features/dashboard/providers/dashboard_providers.dart'
    show dashboardInstrumentationServiceProvider;
import 'package:studyking/features/practice/presentation/screens/practice_session_screen.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show
        examSessionServiceProvider,
        topicDependencyRepositoryProvider,
        attemptRepositoryProvider,
        masteryGraphServiceProvider,
        masteryRecorderProvider,
        mistakeReviewServiceProvider,
        practiceClockProvider,
        readinessScorerProvider,
        spacedRepetitionServiceProvider;
import 'package:studyking/features/practice/services/readiness_scorer.dart';
import 'package:studyking/features/practice/services/exam_session_service.dart';
import 'package:studyking/features/ingestion/services/content_pipeline.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart' show subjectListProvider;
import 'package:studyking/features/quickguide/presentation/quick_guide_screen.dart';
import 'package:studyking/features/settings/presentation/profile_screen.dart';
import 'package:studyking/features/settings/providers/settings_providers.dart'
    show dataBackupServiceProvider;
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/presentation/flashcard_review_screen.dart';
import 'package:studyking/features/flashcards/providers/flashcard_providers.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/presentation/content_library_screen.dart';
import 'package:studyking/features/lessons/presentation/topic_list_screen.dart';
import 'package:studyking/features/llm_tasks/presentation/llm_task_manager_screen.dart';
import 'package:studyking/features/practice/presentation/screens/practice_results_screen.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/presentation/question_bank_screen.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider, sourceRepositoryProvider, questionVariantServiceProvider;
import 'package:studyking/features/sessions/presentation/session_history_screen.dart';
import 'package:studyking/features/sessions/presentation/session_tracker_screen.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/presentation/subject_detail_screen.dart';
import 'package:studyking/features/subjects/presentation/widgets/subject_stats_tab.dart';
import 'package:studyking/features/subjects/presentation/subject_list_screen.dart';
import 'package:studyking/features/subjects/presentation/subject_selection_screen.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart'
    show subjectDigestProvider;
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';

import 'package:studyking/features/onboarding/presentation/onboarding_dialog.dart';
import 'package:studyking/features/onboarding/services/onboarding_service.dart';
import 'package:studyking/features/onboarding/services/onboarding_storage.dart';

import '../helpers/screen_golden_registry.dart';
import '../helpers/visual_goldens.dart' show goldenTheme, loadScreenshotFonts;
import 'practice/presentation/shared_test_helpers.dart' as practice_helpers;
import 'quickguide/presentation/shared_screen_test_helpers.dart' as quickguide_helpers;
import 'package:studyking/core/utils/study_utils.dart';

// ---------------------------------------------------------------------------
// Shared plumbing
// ---------------------------------------------------------------------------

/// Wraps a screen in the app theme for the current matrix cell. Locale,
/// text scale and direction are supplied by the shared runner's MaterialApp.
Widget _themed(ThemeMode theme, Widget screen) => Theme(
  data: goldenTheme(theme),
  // As on every page of the app, which has no theme of its own.
  child: N77Margin(child: screen),
);

/// Fixed timestamp so every fixture is independent of the wall clock.
final DateTime _fixedDate = DateTime(2025, 1, 1);

// ---------------------------------------------------------------------------
// Hand-written fakes (no mockito/mocktail, no Hive I/O)
// ---------------------------------------------------------------------------

class _FakeTopicRepository extends TopicRepository {
  _FakeTopicRepository(this._topics);

  final List<Topic> _topics;

  @override
  Future<Result<void>> saveAllWithHierarchy(List<Topic> topics) async {
    _topics.addAll(topics);
    return Result.success(null);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success(_topics);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async =>
      Result.success(_topics.where((t) => t.subjectId == subjectId).toList());

  @override
  Future<Result<Topic?>> get(String id) async =>
      Result.success(_topics.where((t) => t.id == id).firstOrNull);
}

class _FakeMasteryStateRepository extends MasteryStateRepository {
  _FakeMasteryStateRepository(this._states);

  final List<MasteryState> _states;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllMasteryStates(
    String studentId,
  ) async => Result.success(
    _states.where((s) => s.studentId == studentId).toList(),
  );
}

class _TaskHistory extends LlmTaskManager {
  @override
  final List<LlmTask> tasks = [
    LlmTask(
      id: 'notes',
      feature: 'Generate study guide',
      taskType: 'pdf_ingestion',
      description: 'Forces and motion · Chapter 4',
      modelId: 'gpt-4o-mini',
      startTime: DateTime(2025, 1, 1, 10, 15),
      endTime: DateTime(2025, 1, 1, 10, 16),
      status: LlmTaskStatus.done,
      tokensUsed: 1840,
      estimatedCost: 0.002,
    ),
    LlmTask(
      id: 'quiz',
      feature: 'Generate questions',
      taskType: 'tutor',
      description: 'Linear equations',
      modelId: 'gpt-4o-mini',
      startTime: DateTime(2025, 1, 1, 10, 5),
      endTime: DateTime(2025, 1, 1, 10, 6),
      status: LlmTaskStatus.failed,
      error: 'Connection timed out',
    ),
  ];
}

class _FakeSubjectRepository extends SubjectRepository {
  _FakeSubjectRepository(this._subjects);

  final List<Subject> _subjects;

  @override
  Future<Result<void>> create(Subject subject) async {
    _subjects.add(subject);
    return Result.success(null);
  }

  @override
  Future<Result<void>> put(String key, Subject item) async {
    _subjects.removeWhere((s) => s.id == key);
    return create(item);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<SubjectDependents>> getDependents(String subjectId) async =>
      Result.success(
        const SubjectDependents(topics: 3, questions: 12, sessions: 2),
      );

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success(_subjects);

  @override
  Future<Result<Subject?>> get(String id) async =>
      Result.success(_subjects.where((s) => s.id == id).firstOrNull);
}

class _TestSubjectsNotifier extends SubjectsRepositoryNotifier {
  _TestSubjectsNotifier(this.repo);

  final SubjectRepository repo;

  @override
  Future<SubjectRepository> build() async => repo;
}

class _FakeSessionRepository extends SessionRepository {
  _FakeSessionRepository({List<Session> sessions = const []})
    : _sessions = List.of(sessions);

  final List<Session> _sessions;

  @override
  Future<Result<Session?>> get(String key) async =>
      Result.success(_sessions.where((s) => s.id == key).firstOrNull);

  @override
  Future<Result<List<Session>>> getAll() async =>
      Result.success(List.of(_sessions));

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async =>
      Result.success(_sessions.where((s) => s.studentId == studentId).toList());

  @override
  Future<Result<List<Session>>> getBySubject(String subjectId) async =>
      Result.success(_sessions.where((s) => s.subjectId == subjectId).toList());

  @override
  Future<Result<void>> save(String key, Session session) async =>
      Result.success(null);
}

class _FakeQuestionRepository extends QuestionRepository {
  _FakeQuestionRepository([this._questions = const []]);

  final List<Question> _questions;

  @override
  Future<Result<bool>> createIfTextUnique(Question question) async {
    if (_questions.any((item) => item.text == question.text)) {
      return Result.success(false);
    }
    _questions.add(question);
    return Result.success(true);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async =>
      Result.success(List.of(_questions));

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async =>
      Result.success(_questions.where((q) => q.subjectId == subjectId).toList());

  @override
  Future<Result<Question?>> get(String key) async =>
      Result.success(_questions.where((q) => q.id == key).firstOrNull);
}

class _FakeSourceRepository extends SourceRepository {
  _FakeSourceRepository([this._sources = const []]);

  final List<Source> _sources;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Source>>> getAll() async => Result.success(_sources);

  @override
  Future<Result<List<Source>>> getBySubject(String subjectId) async =>
      Result.success(_sources.where((s) => s.subjectId == subjectId).toList());

  @override
  Future<Result<Source?>> get(String key) async =>
      Result.success(_sources.where((s) => s.id == key).firstOrNull);
}

class _FakeSettingsRepository extends SettingsRepository {
  @override
  void attachBoxes({Box<dynamic>? settings, Box<dynamic>? profile}) {}

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<SettingsBox>> getSettings() async =>
      Result.success(SettingsBox());

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async =>
      Result.success(null);

  @override
  Future<Result<SettingsBox>> updateStats({
    int? sessionCount,
    int? studyTimeMs,
    int? questions,
  }) async => Result.success(SettingsBox());

  @override
  Future<Result<void>> saveApiKey({
    required String service,
    required String key,
  }) async => Result.success(null);

  @override
  Future<Result<String?>> getApiKey({required String service}) async =>
      Result.success(null);

  @override
  Future<Result<void>> saveProfileData(UserProfile profile) async =>
      Result.success(null);

  @override
  Future<Result<UserProfile?>> getProfileData() async => Result.success(
    UserProfile(
      id: 's1',
      name: 'Alex Rivera',
      learningGoal: 'Prepare for the physics final',
    ),
  );

  @override
  Future<Result<void>> clearProfile() async => Result.success(null);

  @override
  Future<Result<void>> clearSettings() async => Result.success(null);

}

class _FakeStudentIdService extends StudentIdService {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Result<String> getStudentId() => Result.success('test-student');
}

class _FakeSecureApiKeyService extends SecureApiKeyService {
  @override
  Future<Result<String>> getApiKey() async => Result.success('test-api-key');

  @override
  Future<Result<void>> clearAll() async => Result.success(null);
}

class _FixedClock implements Clock {
  @override
  DateTime now() => _fixedDate;
}

class _FakeMasteryGraphService extends MasteryGraphService {
  _FakeMasteryGraphService({this.allMastery = const []});

  final List<MasteryState> allMastery;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async =>
      Result.success(allMastery);

  @override
  Future<Result<MasteryState>> getTopicMastery(
    String studentId,
    String topicId,
  ) async {
    final state = allMastery.where((s) => s.topicId == topicId).firstOrNull;
    if (state == null) return Result.failure('not found');
    return Result.success(state);
  }

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(
    String studentId,
  ) async => Result.success({});
}

class _FakeInstrumentationService extends InstrumentationService {
  _FakeInstrumentationService()
    : super(adherenceRepository: _FakeAdherenceRepository());

  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeAdherenceRepository extends PlanAdherenceRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<double>> getAverageAdherence(String studentId) async =>
      Result.success(0.0);

  @override
  Future<Result<List<PlanAdherenceModel>>> getWeekly(String studentId) async =>
      Result.success([]);
}

class _FakeReadinessScorer extends ReadinessScorer {
  _FakeReadinessScorer() : super(masteryService: null, studentIdService: null);

  @override
  Future<Result<List<ScoredQuestion>>> scoreQuestions(
    List<Question> questions,
  ) async =>
      Result.success(
        questions.map((q) => ScoredQuestion(question: q, score: 0.5)).toList(),
      );
}

class _FakeDataBackupService extends DataBackupService {
  @override
  Future<Result<void>> clearStudyData() async => Result.success(null);
}

class _FocusCounts extends practice_helpers.FakeSpacedRepetitionService {
  @override
  Future<Result<Map<String, int>>> getPracticeCountsBySubject(
    List<String> subjectIds,
  ) async => Result.success({for (final id in subjectIds) id: 1});
}

class _FakeLessonRepository extends LessonRepository {
  _FakeLessonRepository(this._lessons);

  final List<Lesson> _lessons;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Lesson?>> get(String id) async =>
      Result.success(_lessons.where((l) => l.id == id).firstOrNull);

  @override
  Future<Result<List<Lesson>>> getBySubject(String subjectId) async =>
      Result.success(_lessons.where((l) => l.subjectId == subjectId).toList());

  @override
  Future<Result<List<Lesson>>> getAll() async => Result.success(_lessons);

  @override
  Future<Result<void>> create(Lesson lesson) async => Result.success(null);

  @override
  Future<Result<void>> setValidationStatus(
    String lessonId,
    ValidationStatus status,
  ) async => Result.success(null);
}

class _FakeLessonRecapService extends LessonRecapService {
  _FakeLessonRecapService()
    : super(
        llmService: quickguide_helpers.FakeLlmService(),
        modelId: 'model-1',
        repository: LessonRecapRepository(),
        localeName: 'en',
      );

  @override
  Future<Result<LessonRecapModel?>> getRecapForLesson(String lessonId) async =>
      Result.success(null);
}

class _FakeStudyTimerService extends StudyTimerService {
  _FakeStudyTimerService({this.interrupted = false, this.cap})
    : super(repository: _FakeSessionRepository());

  final bool interrupted;
  final String? cap;
  void Function(int)? _tick;

  @override
  void addOnTick(void Function(int) callback) => _tick = callback;

  @override
  void removeOnTick(void Function(int) callback) => _tick = null;

  @override
  Future<Result<bool>> isDailyCapExceededMidSession() async =>
      cap == 'error' ? Result.failure('Unavailable') : Result.success(true);

  @override
  Future<Result<int?>> getRemainingDailyCapMinutes() async =>
      Result.success(10);

  @override
  Future<Result<Session?>> getRestorableSession() async => Result.success(
    interrupted
        ? Session(
            id: 'interrupted',
            studentId: 'test-student',
            subjectId: 's1',
            type: SessionType.focus,
            plannedDurationMinutes: 30,
            startTime: _fixedDate,
            actualDurationMs: 480000,
          )
        : null,
  );

  Session? _active;

  @override
  Future<Result<Session>> startSession({
    required int plannedDurationMinutes,
    SessionType type = SessionType.focus,
    String? studentId,
    String? subjectId,
    String? topicId,
  }) async {
    final session = Session(
      id: 'focus',
      type: type,
      studentId: studentId ?? 'student',
      subjectId: subjectId,
      topicId: topicId,
      plannedDurationMinutes: plannedDurationMinutes,
      startTime: _fixedDate,
    );
    _active = session;
    if (cap == 'error' || cap == 'mid') {
      WidgetsBinding.instance.addPostFrameCallback((_) => _tick?.call(60000));
    }
    return Result.success(session);
  }

  @override
  bool get hasActiveSession => _active != null;

  @override
  bool get isPaused => false;

  @override
  int get elapsedSeconds => 0;

  @override
  Session? get currentSession => _active;

  @override
  void addOnSessionComplete(void Function(Session) callback) {}

  @override
  void removeOnSessionComplete(void Function(Session) callback) {}

  @override
  Future<Result<bool>> isDailyCapReached(int additionalMinutes) async =>
      Result.success(false);

  @override
  Future<Result<int>> getDailyCapMinutes() async =>
      Result.success(cap == 'before' ? 60 : 0);

  @override
  Future<Result<Map<String, dynamic>>> getTodayStats({
    required SessionType? type,
  }) async => Result.success({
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
  Future<Result<int>> getWeeklyDurationMs({required SessionType? type}) async =>
      Result.success(0);

  @override
  Future<Result<List<Session>>> getRecentSessions({
    int limit = 10,
    SessionType? type,
  }) async => Result.success([]);
}

class _FakeFocusSessionRepository extends FocusSessionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<PartialResult<FocusSession?>>> getLatest(
    String studentId,
  ) async => Result.success(const PartialResult(null));

  @override
  Future<Result<void>> save(FocusSession session) async => Result.success(null);
}

class _FakeBadgeService extends BadgeService {
  @override
  Future<Result<List<BadgeModel>>> checkAndUnlockBadges(
    String studentId,
  ) async => Result.success([]);
}

class _FakePlanOrchestrator extends PlanAdherenceOrchestrator {
  @override
  Future<Result<void>> recordActivity({
    required String studentId,
    required int actualMinutes,
    int actualQuestions = 0,
    String? planId,
  
  Set<AdherenceDimension>? reportedDimensions,
    }) async => Result.success(null);
}

class _FakeFlashcardRepository extends FlashcardRepository {
  _FakeFlashcardRepository(this._cards);

  final List<Flashcard> _cards;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  bool get isOpen => true;

  @override
  Future<Result<List<Flashcard>>> getAll() async => Result.success(_cards);

  @override
  Future<Result<List<Flashcard>>> getDueForReview({
    required String studentId,
    String? subjectId,
    String? topicId,
    DateTime? asOf,
  }) async => Result.success(_cards);

  @override
  Future<Result<void>> save(String key, Flashcard item) async =>
      Result.success(null);

  @override
  Future<Result<void>> create(Flashcard flashcard) async =>
      Result.success(null);
}

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

Topic _topic(
  String id,
  String title, {
  String description = '',
  String subjectId = 'subject-1',
}) => Topic(
  id: id,
  subjectId: subjectId,
  title: title,
  description: description,
  syllabusText: '',
);

Subject _subject(String id, String name, {int topics = 0}) => Subject(
  id: id,
  name: name,
  color: '#2196F3',
  topicIds: [for (var i = 0; i < topics; i++) '$id-$i'],
);

Flashcard _flashcard(String id, String front, String back) => Flashcard(
  id: id,
  sourceId: 'source-1',
  topicId: 'topic-1',
  subjectId: 'subject-1',
  front: front,
  back: back,
  createdAt: _fixedDate,
  updatedAt: _fixedDate,
);

Question _question(
  String id,
  String text, {
  String? explanation,
  String subjectId = 'subject-1',
  String topicId = 'topic-1',
  List<String> sourceIds = const [],
}) => Question(
  id: id,
  text: text,
  type: QuestionType.singleChoice,
  subjectId: subjectId,
  topicId: topicId,
  sourceIds: sourceIds,
  options: const ['3', '4', '5'],
  markscheme: Markscheme(
    questionId: id,
    correctAnswer: '4',
    explanation: explanation,
  ),
  explanation: explanation,
  createdAt: _fixedDate,
  updatedAt: _fixedDate,
);

Source _mechanicsChapter() => Source(
  id: 'src1',
  title: 'Forces and motion',
  type: SourceType.pdf,
  subjectId: 'sub1',
  topicId: 't1',
  studentId: 'stu1',
  processingStatus: 'completed',
  summary:
      'Newton’s second law connects the net force on an object to its mass and acceleration.',
  extractedText:
      'A bicycle accelerates when the forward force at the wheels exceeds drag and rolling resistance. For a constant mass, doubling the net force doubles the acceleration.',
  generatedQuestionIds: const ['q1'],
  createdAt: _fixedDate,
);

final List<ScreenGoldenEntry> screenGoldenEntries = [
  ScreenGoldenEntry(
    name: 'onboarding_dialog',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => SettingsController(_FakeSettingsRepository()),
          ),
        ],
        child: OnboardingDialog(
          service: OnboardingService(storage: InMemoryOnboardingStorage()),
        ),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'practice_results_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      PracticeResultsScreen(
        totalQuestions: 10,
        correctAnswers: 7,
        onPracticeAgain: () {},
        topicBreakdown: const {'Algebra': 0.8, 'Geometry': 0.5},
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'topic_list_screen',
    directionSensitive: true,
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          topicRepositoryProvider.overrideWithValue(
            _FakeTopicRepository([
              _topic('t1', 'Algebra', description: 'Linear equations'),
              _topic('t2', 'Geometry', description: 'Shapes and angles'),
            ]),
          ),
        ],
        child: const TopicListScreen(),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'subject_list_screen',
    directionSensitive: true,
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          subjectsRepositoryProvider.overrideWith(
            () => _TestSubjectsNotifier(
              _FakeSubjectRepository([
                _subject('s1', 'Mathematics', topics: 14),
                _subject('s2', 'Biology', topics: 9),
              ]),
            ),
          ),
          sessionRepositoryProvider.overrideWithValue(
            _FakeSessionRepository(),
          ),
          subjectDigestProvider.overrideWith(
            (ref) => {
              's1': (due: 12, last: null),
              's2': (due: 0, last: null),
            },
          ),
        ],
        child: const SubjectListScreen(),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'flashcard_review_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => SettingsController(_FakeSettingsRepository()),
          ),
          studentIdValueProvider.overrideWithValue('u1'),
          flashcardRepoProvider.overrideWithValue(
            _FakeFlashcardRepository([
              _flashcard('fc1', 'Capital of France?', 'Paris'),
            ]),
          ),
        ],
        child: const FlashcardReviewScreen(),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'question_bank_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          questionRepositoryProvider.overrideWithValue(
            _FakeQuestionRepository([
              _question(
                'q1',
                'A 2 kg cart accelerates at 2 m/s². What is the net force in newtons?',
                subjectId: 'sub1',
                topicId: 't1',
                sourceIds: const ['src1'],
              ),
              _question(
                'q2',
                'How many hydrogen atoms are in two water molecules?',
                subjectId: 'sub2',
                topicId: 't2',
              ),
              _question(
                'q3',
                'Solve for x: 2x + 3 = 11',
                subjectId: 'sub3',
                topicId: 't3',
              ),
            ]),
          ),
          subjectRepositoryProvider.overrideWithValue(
            _FakeSubjectRepository([
              _subject('sub1', 'Physics'),
              _subject('sub2', 'Chemistry'),
              _subject('sub3', 'Mathematics'),
            ]),
          ),
          topicRepositoryProvider.overrideWithValue(
            _FakeTopicRepository([
              _topic('t1', 'Mechanics', subjectId: 'sub1'),
              _topic('t2', 'Water Chemistry', subjectId: 'sub2'),
              _topic('t3', 'Linear equations', subjectId: 'sub3'),
            ]),
          ),
          sourceRepositoryProvider.overrideWithValue(
            _FakeSourceRepository([_mechanicsChapter()]),
          ),
        ],
        child: const QuestionBankScreen(),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'session_tracker_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => SettingsController(_FakeSettingsRepository()),
          ),
          subjectRepositoryProvider.overrideWithValue(
            _FakeSubjectRepository([_subject('s1', 'Mathematics')]),
          ),
          studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
          topicRepositoryProvider.overrideWithValue(
            _FakeTopicRepository([_topic('t1', 'Algebra')]),
          ),
        ],
        child: SessionTrackerScreen(
          analyticsAsOf: _fixedDate,
          sessionRepository: _FakeSessionRepository(),
          fixedStudentId: 'test-student',
        ),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'session_history_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          topicRepositoryProvider.overrideWithValue(
            _FakeTopicRepository([_topic('t1', 'Algebra')]),
          ),
          lessonRepositoryProvider.overrideWithValue(
            _FakeLessonRepository([]),
          ),
        ],
        child: SessionHistoryScreen(
          subjectRepository: _FakeSubjectRepository([
            _subject('subject-1', 'Mathematics'),
          ]),
          calendarDate: _fixedDate,
          sessionRepository: _FakeSessionRepository(
            sessions: [
              Session(
                id: 'completed',
                studentId: 'u1',
                subjectId: 'subject-1',
                type: SessionType.practice,
                startTime: _fixedDate.subtract(const Duration(hours: 12)),
                endTime: _fixedDate.subtract(const Duration(hours: 11)),
                actualDurationMs: 3600000,
                completed: true,
                questionsAnswered: 15,
                correctAnswers: 13,
              ),
              Session(
                id: 'sess-1',
                studentId: 'u1',
                subjectId: 'subject-1',
                type: SessionType.practice,
                startTime: _fixedDate,
                actualDurationMs: 1800000,
                questionsAnswered: 10,
                correctAnswers: 8,
              ),
            ],
          ),
          fixedStudentId: 'u1',
        ),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'subject_selection_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          topicRepositoryProvider.overrideWithValue(_FakeTopicRepository([])),
          subjectsRepositoryProvider.overrideWith(
            () => _TestSubjectsNotifier(
              _FakeSubjectRepository([
                _subject('s1', 'Mathematics'),
                _subject('s2', 'Biology'),
              ]),
            ),
          ),
          secureApiKeyServiceProvider.overrideWith(
            (ref) => _FakeSecureApiKeyService(),
          ),
        ],
        child: const SubjectSelectionScreen(),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'subject_detail_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          subjectsRepositoryProvider.overrideWith(
            () => _TestSubjectsNotifier(
              _FakeSubjectRepository([_subject('s1', 'Mathematics')]),
            ),
          ),
          topicDependencyRepositoryProvider.overrideWithValue(_Dependencies()),
          topicRepositoryProvider.overrideWithValue(
            _FakeTopicRepository([
              _topic(
                't1',
                'Linear equations',
                subjectId: 's1',
                description: 'Isolate the unknown on one side.',
              ),
              _topic(
                't2',
                'Graphing a line',
                subjectId: 's1',
                description: 'Identify slope and intercept.',
              ),
            ]),
          ),
          lessonRepositoryProvider.overrideWithValue(
            _FakeLessonRepository([
              Lesson(
                id: 'linear',
                subjectId: 's1',
                topicId: 't1',
                title: 'Linear equations',
                createdAt: _fixedDate,
                blocks: [
                  LessonBlock(
                    id: 'b-linear',
                    subjectId: 's1',
                    lessonId: 'linear',
                    type: LessonBlockType.text,
                    content: 'Subtract 2 from both sides of 3x + 2 = 14.',
                    order: 0,
                  ),
                ],
              ),
              Lesson(
                id: 'slope',
                subjectId: 's1',
                topicId: 't2',
                title: 'Graphing a line',
                createdAt: _fixedDate,
                blocks: [
                  LessonBlock(
                    id: 'b-slope',
                    subjectId: 's1',
                    lessonId: 'slope',
                    type: LessonBlockType.text,
                    content: 'Plot the intercept, then use the slope.',
                    order: 0,
                  ),
                ],
              ),
            ]),
          ),
        ],
        child: SubjectDetailScreen(
          fixedStudentId: 'test-student',
          subject: _subject('s1', 'Mathematics'),
          sessionRepository: _FakeSessionRepository(
            sessions: [
              Session(
                id: 'practice',
                studentId: 'test-student',
                subjectId: 's1',
                type: SessionType.practice,
                startTime: _fixedDate,
                actualDurationMs: 1800000,
                questionsAnswered: 10,
                correctAnswers: 8,
              ),
            ],
          ),
          sourceRepository: _FakeSourceRepository(),
        ),
      ),
    ),
  ),
  // #3931: the Stats tab is only reachable by tapping a tab, so the
  // subject_detail_screen entry above never renders it. Stats-tab rows are
  // spaceBetween Text pairs that overflowed at 2.0x text scale.
  ScreenGoldenEntry(
    name: 'subject_stats_tab',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        child: Scaffold(
          body: SubjectStatsTab(
            subjectId: 'subject-1',
            fixedStudentId: 'test-student',
            sessionRepository: _FakeSessionRepository(
              sessions: [
                Session(
                  id: 'sess-1',
                  studentId: 'test-student',
                  subjectId: 'subject-1',
                  type: SessionType.practice,
                  startTime: _fixedDate,
                  actualDurationMs: 3600000,
                  questionsAnswered: 10,
                  correctAnswers: 8,
                ),
              ],
            ),
            topicRepository: _FakeTopicRepository([
              _topic('t1', 'Algebra'),
              _topic('t2', 'Geometry'),
              _topic('t3', 'Calculus'),
            ]),
            masteryStateRepository: _FakeMasteryStateRepository([
              MasteryState(
                studentId: 'test-student',
                topicId: 't1',
                masteryLevel: MasteryLevel.proficient,
                lastAttempt: _fixedDate,
                lastUpdated: _fixedDate,
              ),
            ]),
          ),
        ),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'llm_task_manager_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          llmTaskManagerProvider.overrideWithValue(_TaskHistory()),
          prepBudgetServiceProvider.overrideWithValue(
            PrepBudgetService(meter: LlmUsageMeter()),
          ),
        ],
        child: const LlmTaskManagerScreen(),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'content_library_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(
            _FakeSourceRepository([
              Source(
                id: 'src1',
                title: 'Physics Textbook',
                type: SourceType.pdf,
                subjectId: 'sub1',
                studentId: 'stu1',
                processingStatus: 'completed',
                createdAt: _fixedDate,
              ),
              Source(
                id: 'src2',
                title: 'Chemistry Notes',
                type: SourceType.document,
                subjectId: 'sub2',
                studentId: 'stu1',
                processingStatus: 'pending',
                createdAt: _fixedDate,
              ),
              // The longest status label (#4202).
              Source(
                id: 'src3',
                title: 'Optics Lecture',
                type: SourceType.video,
                subjectId: 'sub1',
                studentId: 'stu1',
                processingStatus: ProcessingStatus.generatingFlashcards.name,
                createdAt: _fixedDate,
              ),
            ]),
          ),
          questionRepositoryProvider.overrideWithValue(
            _FakeQuestionRepository(),
          ),
          subjectRepositoryProvider.overrideWithValue(
            _FakeSubjectRepository([
              _subject('sub1', 'Physics'),
              _subject('sub2', 'Chemistry'),
            ]),
          ),
        ],
        child: const ContentLibraryScreen(),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'quick_guide_screen',
    build: (locale, theme, scale) => buildGuideGolden(theme),
  ),
  ScreenGoldenEntry(
    name: 'practice_session_screen',
    build: (locale, theme, scale) => buildPracticeSessionGolden(theme),
  ),
  ScreenGoldenEntry(
    name: 'profile_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          localeProvider.overrideWith((ref) => Locale(locale.languageCode)),
          settingsRepositoryProvider.overrideWithValue(
            _FakeSettingsRepository(),
          ),
          dataBackupServiceProvider.overrideWithValue(
            _FakeDataBackupService(),
          ),
          secureApiKeyServiceProvider.overrideWith(
            (ref) => _FakeSecureApiKeyService(),
          ),
        ],
        child: const ProfileScreen(),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'topic_detail_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => SettingsController(_FakeSettingsRepository()),
          ),
          dashboardInitProvider.overrideWith((ref) => Future.value()),
          sessionRepositoryProvider.overrideWithValue(
            _FakeSessionRepository(),
          ),
          masteryGraphServiceProvider.overrideWithValue(
            _FakeMasteryGraphService(
              allMastery: [
                MasteryState(
                  studentId: 'student-1',
                  topicId: 'topic-1',
                  accuracy: 0.75,
                  totalAttempts: 10,
                  correctAttempts: 8,
                  masteryLevel: MasteryLevel.developing,
                  readinessScore: 0.6,
                  lastAttempt: _fixedDate,
                  lastUpdated: _fixedDate,
                ),
              ],
            ),
          ),
          dashboardInstrumentationServiceProvider.overrideWithValue(
            _FakeInstrumentationService(),
          ),
          topicRepositoryProvider.overrideWithValue(
            _FakeTopicRepository([_topic('topic-1', 'Algebra')]),
          ),
          engagementAdherenceRepoProvider.overrideWithValue(
            _FakeAdherenceRepository(),
          ),
          questionRepositoryProvider.overrideWithValue(
            _FakeQuestionRepository(),
          ),
          readinessScorerProvider.overrideWithValue(_FakeReadinessScorer()),
        ],
        child: const TopicDetailScreen(
          topicId: 'topic-1',
          studentId: 'student-1',
        ),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'exam_session_screen',
    build: (locale, theme, scale) => buildExamGolden(theme),
  ),
  ScreenGoldenEntry(
    name: 'source_detail_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        child: SourceDetailScreen(
          sourceId: 'src1',
          sourceRepo: _FakeSourceRepository([_mechanicsChapter()]),
          subjectRepo: _FakeSubjectRepository([_subject('sub1', 'Physics')]),
          topicRepo: _FakeTopicRepository([
            _topic('t1', 'Mechanics', subjectId: 'sub1'),
            _topic('t2', 'Momentum', subjectId: 'sub1'),
          ]),
          questionRepo: _FakeQuestionRepository([
            _question(
              'q1',
              'A 2 kg cart accelerates at 2 m/s². What is the net force in newtons?',
              subjectId: 'sub1',
              topicId: 't1',
              sourceIds: const ['src1'],
            ),
          ]),
        ),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'upload_screen',
    build: (locale, theme, scale) => buildUploadGolden(theme),
  ),
  ScreenGoldenEntry(
    name: 'lesson_detail_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          lessonRepositoryProvider.overrideWithValue(
            _FakeLessonRepository([
              Lesson(
                id: 'l1',
                subjectId: 's1',
                topicId: 't1',
                title: 'Algebra',
                blocks: [
                  LessonBlock(
                    id: 'b1',
                    subjectId: 's1',
                    lessonId: 'l1',
                    type: LessonBlockType.text,
                    content:
                        'To solve a linear equation, undo each operation in reverse order. Apply the same operation to both sides to keep them equal.',
                    order: 0,
                  ),
                  LessonBlock(
                    id: 'b2',
                    subjectId: 's1',
                    lessonId: 'l1',
                    type: LessonBlockType.example,
                    content:
                        'Solve 2x + 3 = 11. Subtract 3 from both sides to get 2x = 8. Divide by 2 to find x = 4.',
                    order: 1,
                  ),
                  LessonBlock(
                    id: 'b3',
                    subjectId: 's1',
                    lessonId: 'l1',
                    type: LessonBlockType.summary,
                    content:
                        'Check the result by substitution. Since 2 × 4 + 3 = 11, the solution is correct.',
                    order: 2,
                  ),
                ],
                createdAt: _fixedDate,
              ),
            ]),
          ),
          lessonRecapServiceProvider.overrideWithValue(
            _FakeLessonRecapService(),
          ),
        ],
        child: const LessonDetailScreen(
          args: LessonDetailArgs(
            lessonId: 'l1',
            topicId: 't1',
            topicTitle: 'Algebra',
          ),
        ),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'api_config_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => SettingsController(_FakeSettingsRepository()),
          ),
          apiKeyProvider.overrideWith((ref) => const ApiCredential('')),
          apiBaseUrlProvider.overrideWith(
            (ref) => 'https://openrouter.ai/api/v1',
          ),
          llmProviderProvider.overrideWith((ref) => LlmProvider.openRouter),
          selectedModelProvider.overrideWith((ref) => 'gpt-4o-mini'),
          backupLlmProviderProvider.overrideWith(
            (ref) => LlmProvider.openRouter,
          ),
          backupApiKeyProvider.overrideWith(
            (ref) => const ApiCredential(''),
          ),
          backupBaseUrlProvider.overrideWith((ref) => ''),
          backupModelProvider.overrideWith((ref) => 'gpt-4o-mini'),
          secureApiKeyServiceProvider.overrideWith(
            (ref) => _FakeSecureApiKeyService(),
          ),
        ],
        child: const ApiConfigScreen(),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'task_models_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          llmProviderProvider.overrideWith((ref) => LlmProvider.openRouter),
          selectedModelProvider.overrideWith((ref) => 'openai/gpt-4o'),
          taskModelConfigProvider.overrideWith(
            (ref) => const TaskModelConfig(
              evaluationModelId: 'openai/gpt-4o-mini',
              transcriptionModelId: 'vendor/text-only',
            ),
          ),
        ],
        child: TaskModelsScreen(pickModel: (_, _) async {}),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'focus_timer_screen',
    build: (locale, theme, scale) => buildFocusGolden(theme),
  ),
];

Widget buildFocusGolden(
  ThemeMode theme, {
  bool interrupted = false,
  String? cap,
}) => _themed(
  theme,
  ProviderScope(
    overrides: [
      spacedRepetitionServiceProvider.overrideWithValue(_FocusCounts()),
      questionRepositoryProvider.overrideWithValue(
        _FakeQuestionRepository([
          _question('q1', 'Solve for x: 2x + 3 = 11', subjectId: 's1'),
        ]),
      ),
      sessionRepositoryProvider.overrideWithValue(_FakeSessionRepository()),
      studyTimerServiceProvider.overrideWithValue(
        _FakeStudyTimerService(interrupted: interrupted, cap: cap),
      ),
      subjectsRepositoryProvider.overrideWith(
        () => _TestSubjectsNotifier(
          _FakeSubjectRepository([_subject('s1', 'Mathematics')]),
        ),
      ),
      focusSessionRepositoryProvider.overrideWith(
        (ref) async => _FakeFocusSessionRepository(),
      ),
      badgeServiceProvider.overrideWithValue(_FakeBadgeService()),
      settingsRepositoryProvider.overrideWithValue(_FakeSettingsRepository()),
      masteryGraphServiceProvider.overrideWith(
        (ref) => _FakeMasteryGraphService(),
      ),
      planOrchestratorProvider.overrideWith((ref) => _FakePlanOrchestrator()),
      studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
      studentIdValueProvider.overrideWithValue('test-student'),
      topicRepositoryProvider.overrideWithValue(
        _FakeTopicRepository([_topic('t1', 'Algebra')]),
      ),
    ],
    child: const FocusTimerScreen(),
  ),
);

void main() {
  setUpAll(loadScreenshotFonts);
  runScreenGoldenRegistry(screenGoldenEntries);
}

class _Dependencies extends TopicDependencyRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<TopicDependency>>> getAllDependencies() async =>
      Result.success([
        TopicDependency(topicId: 't1', downstreamTopics: const ['t2']),
        TopicDependency(topicId: 't2', prerequisites: const ['t1']),
      ]);
}

// Preserve the selected set but make the question behind the exit dialog
// independent of the random shuffle used for a real exam.
class _OrderedExam extends ExamSessionService {
  _OrderedExam()
    : super(
        sessionRepo: _FakeSessionRepository(),
        studentIdService: _FakeStudentIdService(),
        clock: _FixedClock(),
      );

  @override
  List<Question> selectQuestions({
    required List<Question> pool,
    required ExamConfig config,
  }) =>
      super.selectQuestions(pool: pool, config: config)
        ..sort((a, b) => a.id.compareTo(b.id));
}

Widget buildGuideGolden(ThemeMode theme, {bool navigation = false}) => _themed(
  theme,
  ProviderScope(
    overrides: [
      subjectListProvider.overrideWith((ref) async => const <Subject>[]),
      llmServiceProvider.overrideWith(
        (ref) => quickguide_helpers.FakeLlmService(),
      ),
      selectedModelProvider.overrideWith((ref) => 'test-model'),
      settingsProvider.overrideWith(
        (ref) => SettingsController(_FakeSettingsRepository()),
      ),
    ],
    child: QuickGuideScreen(showModeNavigation: navigation),
  ),
);

Widget buildUploadGolden(
  ThemeMode theme, {
  ContentPipeline? pipeline,
  bool foregroundOnly = false,
}) => _themed(
  theme,
  ProviderScope(
    overrides: [
      if (foregroundOnly)
        bulkIngestionServiceProvider.overrideWith(
          (ref) => throw StateError("bulk ingestion unavailable"),
        ),
      settingsProvider.overrideWith(
        (ref) => SettingsController(_FakeSettingsRepository()),
      ),
      subjectRepositoryProvider.overrideWithValue(
        _FakeSubjectRepository([_subject('s1', 'Mathematics')]),
      ),
      whisperAsrEngineProvider.overrideWithValue(NoopAsrEngine()),
      ocrModeProvider.overrideWith((ref) => OcrMode.hybrid),
    ],
    child: UploadScreen(
      pipeline: pipeline,
      fixedModelId: 'test-model',
      fixedStudentId: 'test-student',
    ),
  ),
);

Widget buildPracticeSessionGolden(
  ThemeMode theme, {
  bool empty = false,
  Question? prompt,
}) => _themed(
  theme,
  ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => practice_helpers.FakeSettingsController(),
      ),
      questionRepositoryProvider.overrideWithValue(
        practice_helpers.FakeQuestionRepository(
          Result.success([
            if (!empty)
              prompt ??
                  practice_helpers.question(
                    id: 'q1',
                    text: 'What is the capital of France?',
                    type: QuestionType.singleChoice,
                    markschemeText: 'Paris',
                    options: const ['London', 'Paris', 'Berlin', 'Madrid'],
                  ),
          ]),
        ),
      ),
      sourceRepositoryProvider.overrideWithValue(
        practice_helpers.FakeSourceRepository(),
      ),
      topicRepositoryProvider.overrideWithValue(
        practice_helpers.FakeTopicRepository(),
      ),
      studentIdServiceProvider.overrideWithValue(
        practice_helpers.FakeStudentIdService(),
      ),
      masteryRecorderProvider.overrideWithValue(
        practice_helpers.FakeMasteryRecorder(),
      ),
      mistakeReviewServiceProvider.overrideWithValue(
        practice_helpers.FakeMistakeReviewService(),
      ),
      questionVariantServiceProvider.overrideWithValue(
        practice_helpers.FakeQuestionVariantService(),
      ),
      voiceServiceProvider.overrideWithValue(
        practice_helpers.FakeVoiceService(),
      ),
      attemptRepositoryProvider.overrideWithValue(
        practice_helpers.FakeAttemptRepository(),
      ),
      sessionRepositoryProvider.overrideWithValue(
        practice_helpers.FakeSessionRepository(),
      ),
      spacedRepetitionServiceProvider.overrideWithValue(
        practice_helpers.FakeSpacedRepetitionService(),
      ),
      readinessScorerProvider.overrideWithValue(
        practice_helpers.FakeReadinessScorer(),
      ),
      practiceClockProvider.overrideWithValue(_FixedClock()),
    ],
    child: const PracticeSessionScreen(
      args: PracticeSessionArgs(subjectId: 'subject-a'),
    ),
  ),
);

Widget buildExamGolden(
  ThemeMode theme, {
  bool empty = false,
  bool failed = false,
}) => _themed(
  theme,
  ProviderScope(
    overrides: [
      examSessionServiceProvider.overrideWith((ref) => _OrderedExam()),
      settingsProvider.overrideWith(
        (ref) => SettingsController(_FakeSettingsRepository()),
      ),
      questionRepositoryProvider.overrideWithValue(
        failed
            ? practice_helpers.FakeQuestionRepository(
                Result.failure('Unavailable'),
              )
            : _FakeQuestionRepository(
                empty
                    ? []
                    : [
                        _question(
                          'q1',
                          'Solve for x: 2x + 3 = 11',
                          subjectId: 'sub1',
                        ),
                        _question(
                          'q2',
                          'How many sides does a square have?',
                          subjectId: 'sub1',
                        ),
                      ],
              ),
      ),
      sessionRepositoryProvider.overrideWithValue(_FakeSessionRepository()),
      masteryRecorderProvider.overrideWith(
        (ref) => practice_helpers.FakeMasteryRecorder(),
      ),
      studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
    ],
    child: const ExamSessionScreen(
      subjectId: 'sub1',
      subjectName: 'Mathematics',
    ),
  ),
);
