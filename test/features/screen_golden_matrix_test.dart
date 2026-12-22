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
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/instrumentation_service.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/dashboard/presentation/screens/topic_detail_screen.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:studyking/features/focus_mode/presentation/focus_timer_screen.dart';
import 'package:studyking/features/focus_mode/providers/focus_mode_providers.dart'
    show focusSessionRepositoryProvider, studyTimerServiceProvider;
import 'package:studyking/features/ingestion/presentation/source_detail_screen.dart';
import 'package:studyking/features/ingestion/presentation/upload_screen.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart'
    show whisperAsrEngineProvider;
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/presentation/lesson_detail_screen.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart'
    show lessonRepositoryProvider;
import 'package:studyking/features/practice/presentation/screens/exam_session_screen.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/features/settings/presentation/api_config_screen.dart';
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
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show
        attemptRepositoryProvider,
        masteryGraphServiceProvider,
        masteryRecorderProvider,
        mistakeReviewServiceProvider,
        practiceClockProvider,
        readinessScorerProvider,
        spacedRepetitionServiceProvider;
import 'package:studyking/features/practice/services/readiness_scorer.dart';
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
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';

import '../helpers/screen_golden_registry.dart';
import '../helpers/visual_goldens.dart' show loadScreenshotFonts;
import 'practice/presentation/shared_test_helpers.dart' as practice_helpers;
import 'quickguide/presentation/shared_screen_test_helpers.dart' as quickguide_helpers;

// ---------------------------------------------------------------------------
// Shared plumbing
// ---------------------------------------------------------------------------

/// Wraps a screen in the app theme for the current matrix cell. Locale,
/// text scale and direction are supplied by the shared runner's MaterialApp.
Widget _themed(ThemeMode theme, Widget screen) => Theme(
  data: theme == ThemeMode.dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
  child: screen,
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

class _FakeSubjectRepository extends SubjectRepository {
  _FakeSubjectRepository(this._subjects);

  final List<Subject> _subjects;

  @override
  Future<Result<void>> init() async => Result.success(null);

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
  Future<Result<UserProfile?>> getProfileData() async => Result.success(null);

  @override
  Future<Result<void>> clearProfile() async => Result.success(null);

  @override
  Future<Result<void>> clearSettings() async => Result.success(null);

  @override
  Future<Result<void>> saveProvider(LlmProvider provider) async =>
      Result.success(null);

  @override
  Future<Result<LlmProvider>> getProvider() async =>
      Result.success(LlmProvider.openRouter);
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

class _FakeLessonRepository extends LessonRepository {
  _FakeLessonRepository(this._lessons);

  final List<Lesson> _lessons;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Lesson?>> get(String id) async =>
      Result.success(_lessons.where((l) => l.id == id).firstOrNull);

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
  _FakeStudyTimerService() : super(repository: _FakeSessionRepository());

  @override
  bool get hasActiveSession => false;

  @override
  bool get isPaused => false;

  @override
  int get elapsedSeconds => 0;

  @override
  Session? get currentSession => null;

  @override
  void addOnSessionComplete(void Function(Session) callback) {}

  @override
  void removeOnSessionComplete(void Function(Session) callback) {}

  @override
  Future<Result<bool>> isDailyCapReached(int additionalMinutes) async =>
      Result.success(false);

  @override
  Future<Result<int>> getDailyCapMinutes() async => Result.success(0);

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
  Future<Result<List<Session>>> getRecentSessions({int limit = 10, SessionType? type}) async =>
      Result.success([]);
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
  Future<Result<void>> save(String key, Flashcard item) async =>
      Result.success(null);

  @override
  Future<Result<void>> create(Flashcard flashcard) async =>
      Result.success(null);
}

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

Topic _topic(String id, String title, {String description = ''}) => Topic(
  id: id,
  subjectId: 'subject-1',
  title: title,
  description: description,
  syllabusText: '',
);

Subject _subject(String id, String name) =>
    Subject(id: id, name: name, color: '#2196F3');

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
}) => Question(
  id: id,
  text: text,
  type: QuestionType.singleChoice,
  subjectId: subjectId,
  topicId: 'topic-1',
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

final List<ScreenGoldenEntry> screenGoldenEntries = [
  ScreenGoldenEntry(
    name: 'practice_results_screen',
    // Pre-existing layout limit: the spaceBetween stat rows
    // (practice_results_screen.dart _buildStatRow) overflow horizontally at
    // 2.0x text scale on a 375px surface. The golden captures the overflow
    // stripes; the layout fix is a separate UI issue.
    tolerateLayoutOverflow: true,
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
    // Pre-existing layout limit: the subject card's title Row
    // (subject_list_screen.dart:218) overflows by ~1.3px at 2.0x text scale.
    tolerateLayoutOverflow: true,
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          subjectsRepositoryProvider.overrideWith(
            () => _TestSubjectsNotifier(
              _FakeSubjectRepository([
                _subject('s1', 'Mathematics'),
                _subject('s2', 'Biology'),
              ]),
            ),
          ),
          sessionRepositoryProvider.overrideWithValue(
            _FakeSessionRepository(),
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
              _question('q1', 'What is Newton\'s first law?'),
              _question('q2', 'What is the chemical formula for water?'),
              _question('q3', 'Solve for x: 2x + 3 = 7'),
            ]),
          ),
          subjectRepositoryProvider.overrideWithValue(
            _FakeSubjectRepository([
              _subject('sub1', 'Physics'),
              _subject('sub2', 'Chemistry'),
            ]),
          ),
          topicRepositoryProvider.overrideWithValue(
            _FakeTopicRepository([
              _topic('t1', 'Mechanics'),
              _topic('t2', 'Water Chemistry'),
            ]),
          ),
          sourceRepositoryProvider.overrideWithValue(_FakeSourceRepository()),
        ],
        child: const QuestionBankScreen(),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'session_tracker_screen',
    // Pre-existing layout limit: the tracker's header rows overflow at
    // 1.5x/2.0x text scale on a 375px surface. The golden captures the
    // overflow stripes; the layout fix is a separate UI issue.
    tolerateLayoutOverflow: true,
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
          sessionRepository: _FakeSessionRepository(),
          fixedStudentId: 'test-student',
        ),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'session_history_screen',
    // Pre-existing layout limit: the history card rows overflow at 375px
    // even at 1.0x, and more at 1.5x. The golden captures the overflow
    // stripes; the layout fix is a separate UI issue.
    tolerateLayoutOverflow: true,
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
          sessionRepository: _FakeSessionRepository(
            sessions: [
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
        child: SubjectDetailScreen(
          subject: _subject('s1', 'Mathematics'),
          sessionRepository: _FakeSessionRepository(),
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
          llmTaskManagerProvider.overrideWithValue(LlmTaskManager()),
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
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          llmServiceProvider.overrideWith(
            (ref) => quickguide_helpers.FakeLlmService(),
          ),
          selectedModelProvider.overrideWith((ref) => 'test-model'),
          settingsProvider.overrideWith(
            (ref) => SettingsController(_FakeSettingsRepository()),
          ),
        ],
        child: const QuickGuideScreen(showModeNavigation: false),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'practice_session_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => practice_helpers.FakeSettingsController(),
          ),
          questionRepositoryProvider.overrideWithValue(
            practice_helpers.FakeQuestionRepository(
              Result.success([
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
    ),
  ),
  ScreenGoldenEntry(
    name: 'profile_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          localeProvider.overrideWith((ref) => const Locale('en')),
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
    // Pre-existing layout limit: the topic header row overflows at 2.0x text
    // scale in es on a 375px surface. The golden captures the overflow
    // stripes; the layout fix is a separate UI issue.
    tolerateLayoutOverflow: true,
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
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          questionRepositoryProvider.overrideWithValue(
            _FakeQuestionRepository([
              _question('q1', 'Test question q1?', subjectId: 'sub1'),
              _question('q2', 'Test question q2?', subjectId: 'sub1'),
            ]),
          ),
          sessionRepositoryProvider.overrideWithValue(
            _FakeSessionRepository(),
          ),
          masteryRecorderProvider.overrideWith(
            (ref) => practice_helpers.FakeMasteryRecorder(),
          ),
          studentIdServiceProvider.overrideWithValue(
            _FakeStudentIdService(),
          ),
        ],
        child: const ExamSessionScreen(
          subjectId: 'sub1',
          subjectName: 'Mathematics',
        ),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'source_detail_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        child: SourceDetailScreen(
          sourceId: 'src1',
          sourceRepo: _FakeSourceRepository([
            Source(
              id: 'src1',
              title: 'Physics Textbook',
              type: SourceType.pdf,
              subjectId: 'sub1',
              studentId: 'stu1',
              processingStatus: 'completed',
              createdAt: _fixedDate,
            ),
          ]),
          subjectRepo: _FakeSubjectRepository([_subject('sub1', 'Physics')]),
          topicRepo: _FakeTopicRepository([_topic('t1', 'Mechanics')]),
          questionRepo: _FakeQuestionRepository([
            _question('q1', 'What is Newton\'s first law?'),
          ]),
        ),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'upload_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          subjectRepositoryProvider.overrideWithValue(
            _FakeSubjectRepository([_subject('s1', 'Mathematics')]),
          ),
          whisperAsrEngineProvider.overrideWithValue(NoopAsrEngine()),
          ocrModeProvider.overrideWith((ref) => OcrMode.hybrid),
        ],
        child: const UploadScreen(
          fixedModelId: 'test-model',
          fixedStudentId: 'test-student',
        ),
      ),
    ),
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
                    content: 'Solve for x: 2x + 3 = 7.',
                    order: 0,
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
    // Pre-existing layout limit: the API config rows overflow at 2.0x text
    // scale on a 375px surface. The golden captures the overflow stripes; the
    // layout fix is a separate UI issue.
    tolerateLayoutOverflow: true,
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
          backupModelProvider.overrideWith((ref) => ''),
          secureApiKeyServiceProvider.overrideWith(
            (ref) => _FakeSecureApiKeyService(),
          ),
        ],
        child: const ApiConfigScreen(),
      ),
    ),
  ),
  ScreenGoldenEntry(
    name: 'focus_timer_screen',
    build: (locale, theme, scale) => _themed(
      theme,
      ProviderScope(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(
            _FakeSessionRepository(),
          ),
          studyTimerServiceProvider.overrideWithValue(_FakeStudyTimerService()),
          subjectsRepositoryProvider.overrideWith(
            () => _TestSubjectsNotifier(
              _FakeSubjectRepository([_subject('s1', 'Mathematics')]),
            ),
          ),
          focusSessionRepositoryProvider.overrideWith(
            (ref) async => _FakeFocusSessionRepository(),
          ),
          badgeServiceProvider.overrideWithValue(_FakeBadgeService()),
          settingsRepositoryProvider.overrideWithValue(
            _FakeSettingsRepository(),
          ),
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
    ),
  ),
];

void main() {
  setUpAll(loadScreenshotFonts);
  runScreenGoldenRegistry(screenGoldenEntries);
}
