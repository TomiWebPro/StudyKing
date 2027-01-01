import 'package:studyking/core/services/learning_method_analytics_service.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show sourceRepositoryProvider;
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/core/providers/app_providers.dart' show settingsProvider, SettingsController;
import 'package:studyking/core/providers/llm_providers.dart' show llmServiceProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/mentor/presentation/mentor_screen.dart';
import 'package:studyking/features/mentor/providers/mentor_providers.dart' show mentorEngagementNudgeRepoProvider, mentorSessionRepositoryProvider, mentorProgressTrackerProvider, mentorServiceProvider;
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart' show plannerServiceProvider, plannerProvider, PlannerNotifier, studentAvailabilityRepositoryProvider;
import 'package:studyking/features/planner/data/repositories/student_availability_repository.dart';
import 'package:studyking/features/planner/data/models/student_availability_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart' show masteryGraphServiceProvider, readinessScorerProvider;
import 'package:studyking/features/practice/services/readiness_scorer.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/providers/shared_providers.dart' show databaseProvider;
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/core/providers/llm_agent_providers.dart' show llmAgentProvider, longTermMemoryProvider;
import 'package:studyking/core/services/long_term_memory.dart';
import 'package:studyking/core/services/voice_service.dart';
import '../../../helpers/navigator_observer_helper.dart';

class FakeSettingsRepo extends SettingsRepository {
  final Map<String, dynamic> _store = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    if (update.reduceMotion != null) _store['reduceMotion'] = update.reduceMotion;
    if (update.highContrastEnabled != null) _store['highContrastEnabled'] = update.highContrastEnabled;
    if (update.largeTouchTargets != null) _store['largeTouchTargets'] = update.largeTouchTargets;
    return Result.success(null);
  }

  @override
  Future<Result<SettingsBox>> getSettings() async {
    return Result.success(SettingsBox(
      reduceMotion: _store['reduceMotion'] as bool? ?? false,
      highContrastEnabled: _store['highContrastEnabled'] as bool? ?? false,
      largeTouchTargets: _store['largeTouchTargets'] as bool? ?? false,
    ));
  }
}

class FakePlannerService extends PlannerService {
  final List<Session> lessons;
  FakePlannerService({this.lessons = const [], super.clock})
      : super(planOrchestrator: _FakeAdherenceOrchestrator());

  @override
  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecords() async =>
      Result.success(const []);

  /// Last duration booked through [scheduleLesson], so schedule tests can
  /// assert what the confirmation dialog actually passed on (#3565).
  int? lastScheduledDurationMinutes;

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async => Result.success(null);
  @override
  Future<Result<List<RoadmapModel>>> loadRoadmaps() async => Result.success([]);
  @override
  Future<Result<List<PendingActionModel>>> loadPendingActions() async => Result.success([]);
  @override
  Future<Result<List<Session>>> getScheduledLessons() async => Result.success(lessons);
  @override
  Future<Result<List<Session>>> getMissedLessons() async => Result.success([]);
  @override
  Future<Result<bool>> hasSchedulingConflict({required DateTime startTime, required int durationMinutes, String? excludeSessionId}) async => Result.success(false);
  @override
  Future<Result<bool>> scheduleLesson({required String topicId, required String topicTitle, required String subjectId, required DateTime scheduledTime, int durationMinutes = 30}) async {
    lastScheduledDurationMinutes = durationMinutes;
    return Result.success(true);
  }
  @override
  Future<Result<RoadmapModel?>> createRoadmap({required String goal, required int days, required AppLocalizations l10n, String? subjectId}) async => Result.success(null);
}

class _FakeAdherenceOrchestrator extends PlanAdherenceOrchestrator {
  @override
  Future<Result<AdherenceDeviation>> checkAdherence(String studentId) async => Result.success(AdherenceDeviation());
}

class FakeNudgeRepo extends EngagementNudgeRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Future<Result<void>> create(EngagementNudgeModel nudge) async => Result.success(null);
  @override
  Future<Result<List<EngagementNudgeModel>>> getRecentByStudent(String studentId, {int limit = 10}) async => Result.success([]);
  @override
  Future<Result<List<EngagementNudgeModel>>> getUnactedByStudent(String studentId) async => Result.success([]);
  @override
  Future<Result<void>> markActedUpon(String id) async => Result.success(null);
  @override
  Future<Result<int>> getTodayCount(String studentId) async => Result.success(0);
}

class ControllableNudgeRepo extends EngagementNudgeRepository {
  final Completer<void> _initCompleter = Completer<void>();

  void completeInit() => _initCompleter.complete();

  @override
  Future<Result<void>> init() async {
    await _initCompleter.future;
    return Result.success(null);
  }

  @override
  Future<Result<void>> create(EngagementNudgeModel nudge) async => Result.success(null);

  @override
  Future<Result<List<EngagementNudgeModel>>> getRecentByStudent(String studentId, {int limit = 10}) async => Result.success([]);

  @override
  Future<Result<List<EngagementNudgeModel>>> getUnactedByStudent(String studentId) async => Result.success([]);

  @override
  Future<Result<void>> markActedUpon(String id) async => Result.success(null);

  @override
  Future<Result<int>> getTodayCount(String studentId) async => Result.success(0);
}

/// #1738: widget tests exercising the progress dialog need every
/// `getProgressReport` read to succeed — the real tutor-session repo fails
/// with an unopened Hive box, and that failure is (correctly) no longer
/// masked as zero completed lessons.
class FakeTutorSessionRepository extends TutorSessionRepository {
  @override
  Future<Result<List<TutorSession>>> getCompletedSessions(
          String studentId) async =>
      Result.success([]);
}

DatabaseService fakeMentorDatabaseService({TopicRepository? topicRepository}) => DatabaseService(
      // In-memory topic repo by default: the real Hive-backed repository can
      // never complete its box open under the widget-test fake-async zone.
      topicRepository: topicRepository ?? FakeTopicListRepo(const []),
      questionRepository: QuestionRepository(),
      attemptRepository: FakeAttemptRepo(),
      lessonRepository: LessonRepository(),
      sessionRepository: FakeSessionRepo(),
      subjectRepository: SubjectRepository(),
      conversationRepository: ConversationRepository(),
      tutorSessionRepository: FakeTutorSessionRepository(),
    );

class FakeSessionRepo extends SessionRepository {
  @override
  Future<Result<List<Session>>> getAll() async => Result.success([]);
  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async => Result.success([]);
  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async => Result.success(0);
}

/// Scripted planning-intent tool-call responses for [FakeLlmService.chat]
/// (#1468): the fake LLM's structured decision per scheduling test.
const noMatchIntentResponse = '{"intent":"no_match"}';
const scheduleAlgebraIntentResponse = '{"intent":"schedule","topicTitle":"algebra"}';
const scheduleCalculusIntentResponse = '{"intent":"schedule","topicTitle":"calculus"}';
const scheduleAlgebra240IntentResponse = '{"intent":"schedule","topicTitle":"algebra","durationMinutes":240}';
const scheduleAlgebra37IntentResponse = '{"intent":"schedule","topicTitle":"algebra","durationMinutes":37}';
const scheduleAlgebraResolvedIntentResponse = '{"intent":"schedule","topicId":"topic-algebra","durationMinutes":30}';
const scheduleAlgebra240ResolvedIntentResponse = '{"intent":"schedule","topicId":"topic-algebra","durationMinutes":240}';
const scheduleAlgebra1ResolvedIntentResponse = '{"intent":"schedule","topicId":"topic-algebra","durationMinutes":1}';
const planCalculus30IntentResponse = '{"intent":"plan","days":30,"goal":"learning calculus"}';

class FakeLlmService extends LlmService {
  final bool shouldThrow;
  final Duration? responseDelay;

  /// Last `systemPrompt` received by [chatStream], so tests can assert which
  /// locale/config the MentorScreen service was built with (#1469).
  String? lastSystemPrompt;

  /// Structured response returned from [chat] — consumed by
  /// MentorPlanningIntentResolver as the LLM tool-call decision. Defaults to
  /// no-match so ordinary chat tests flow through untouched.
  final String planningIntentResponse;

  final String reply;
  FakeLlmService({this.reply = 'Mentor response', this.shouldThrow = false, this.responseDelay, bool hasApiKey = true, this.planningIntentResponse = noMatchIntentResponse})
      : super(
          config: LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: hasApiKey ? 'test-key' : '',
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
    lastSystemPrompt = systemPrompt;
    if (shouldThrow) throw Exception('Simulated LLM error');
    if (responseDelay != null) await Future.delayed(responseDelay!);
    yield reply;
  }

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async {
    return Result.success(planningIntentResponse);
  }
}

class FakeAttemptRepo extends AttemptRepository {
  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async => Result.success([]);
}

class FakeTopicRepo extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Future<Result<Topic?>> get(String key) async {
    return Result.success(Topic(
      id: key,
      title: key,
      subjectId: 'subject-1',
      description: '',
      syllabusText: '',
    ));
  }
}

class FakeTopicRepoNoSubject extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Future<Result<Topic?>> get(String key) async {
    return Result.success(Topic(
      id: key,
      title: key,
      subjectId: '',
      description: '',
      syllabusText: '',
    ));
  }
}

class FakeTopicRepoThrowing extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Future<Result<Topic?>> get(String key) async {
    return Result.failure('DB error');
  }
}

class ThrowingNudgeRepo extends EngagementNudgeRepository {
  @override
  Future<Result<void>> init() async => Result.failure('Init simulation failure');
  @override
  Future<Result<void>> create(EngagementNudgeModel nudge) async => Result.success(null);
  @override
  Future<Result<List<EngagementNudgeModel>>> getRecentByStudent(String studentId, {int limit = 10}) async => Result.success([]);
  @override
  Future<Result<List<EngagementNudgeModel>>> getUnactedByStudent(String studentId) async => Result.failure('Nudge fetch failure');
  @override
  Future<Result<void>> markActedUpon(String id) async => Result.success(null);
  @override
  Future<Result<int>> getTodayCount(String studentId) async => Result.success(0);
}

class FakeVoiceService extends VoiceService {
  final bool _available;
  final bool _listening;

  FakeVoiceService({bool available = false, bool listening = false})
      : _available = available,
        _listening = listening;

  @override
  bool get isAvailable => _available;
  @override
  bool get isListening => _listening;
}

class NudgeReturningRepo extends EngagementNudgeRepository {
  NudgeReturningRepo()
      : nudges = [
          EngagementNudgeModel(
            id: 'nudge-1',
            studentId: 'student-1',
            nudgeType: 'reminder',
            message: 'Time to study!',
            sentAt: DateTime.now(),
            severity: 'low',
          ),
        ];

  final List<EngagementNudgeModel> nudges;

  /// IDs passed to [markActedUpon], so tests can assert a shown nudge is
  /// marked as acted upon (#1254).
  final List<String> markedIds = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(EngagementNudgeModel nudge) async => Result.success(null);

  @override
  Future<Result<List<EngagementNudgeModel>>> getRecentByStudent(String studentId, {int limit = 10}) async {
    return Result.success(nudges.take(limit).toList());
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getUnactedByStudent(String studentId) async {
    return Result.success(nudges.where((n) => !n.wasActedUpon).toList());
  }

  @override
  Future<Result<void>> markActedUpon(String id) async {
    markedIds.add(id);
    final idx = nudges.indexWhere((n) => n.id == id);
    if (idx >= 0) {
      nudges[idx] = nudges[idx].copyWith(
        wasActedUpon: true,
        actedUponAt: DateTime.now(),
      );
    }
    return Result.success(null);
  }

  @override
  Future<Result<int>> getTodayCount(String studentId) async => Result.success(0);
}

class ThrowingProgressTracker extends FakeProgressTracker {
  @override
  Future<Result<List<Map<String, dynamic>>>> getRecommendations(String studentId) async {
    throw Exception('Simulated recommendations failure');
  }
}

class FakeMasteryGraphService extends MasteryGraphService {
  List<MasteryState> _weakTopics = [];
  List<QuestionMasteryState> _atRiskQuestions = [];

  void setWeakTopics(List<MasteryState> topics) => _weakTopics = topics;
  void setAtRiskQuestions(List<QuestionMasteryState> questions) => _atRiskQuestions = questions;

  FakeMasteryGraphService() : super();

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    return Result.success(_weakTopics);
  }

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(
    String studentId, {
    double threshold = 0.5,
  }) async {
    return Result.success(_atRiskQuestions);
  }
}

class FakeMentorSourceRepository extends SourceRepository {
  @override
  Future<Result<List<Source>>> getByStudent(String studentId) async =>
      Result.success([]);
}

class FakeLongTermMemory extends LongTermMemory {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<String> buildMemoryContext(String studentId) async => '';

  @override
  Future<Result<String>> generateAndStoreSummary({
    required LlmService llmService,
    required String modelId,
    required String studentId,
    required String sessionId,
    required List<Map<String, String>> conversationMessages,
    String? topicTitle,
    int exerciseCount = 0,
    int correctCount = 0,
    double confidenceRating = 0.0,
  }) async => Result.success('');
}

class FakeProgressTracker extends StudyProgressTracker {
  Map<String, dynamic> _overallStats = const {
    'totalAttempts': 100,
    'correctAttempts': 85,
    'accuracy': 85,
    'topicsStudied': 12,
    'weeklyActivity': 25,
    'totalStudyTimeHours': 45.5,
  };
  List<Map<String, dynamic>> _recommendations = const [];
  List<Map<String, dynamic>> _badges = const [];
  bool _throwOnReport = false;

  void setOverallStats(Map<String, dynamic> stats) => _overallStats = stats;
  void setRecommendations(List<Map<String, dynamic>> recs) => _recommendations = recs;
  void setBadges(List<Map<String, dynamic>> badges) => _badges = badges;
  void setThrowOnReport(bool v) => _throwOnReport = v;

  FakeProgressTracker() : super(attemptRepo: FakeAttemptRepo(), l10n: lookupAppLocalizations(const Locale('en')));

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId, {DateTime? weekStart}) async {
    if (_throwOnReport) throw Exception('Simulated error');
    return Result.success(Map<String, dynamic>.from(_overallStats));
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getRecommendations(String studentId) async =>
      Result.success(List<Map<String, dynamic>>.from(_recommendations));

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async =>
      Result.success(List<Map<String, dynamic>>.from(_badges));
}

Widget buildMentorTestApp({
  LlmService? llmService,
  SettingsController? settingsController,
  PlannerNotifier? plannerNotifier,
  FakeMasteryGraphService? masteryGraph,
  FakeProgressTracker? progressTracker,
  EngagementNudgeRepository? nudgeRepo,
  SessionRepository? sessionRepository,
  TestNavigatorObserver? navigatorObserver,
  VoiceService? voiceService,
  TopicRepository? topicRepository,
  PlannerService? plannerService,
  MentorService? mentorService,
  Locale locale = const Locale('en'),
}) {
  return ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(
        fakeMentorDatabaseService(topicRepository: topicRepository),
      ),
      llmServiceProvider.overrideWithValue(
        llmService ?? FakeLlmService(),
      ),
      settingsProvider.overrideWith(
        (ref) => settingsController ?? SettingsController(FakeSettingsRepo()),
      ),
      plannerServiceProvider.overrideWithValue(
        plannerService ?? FakePlannerService(),
      ),
      studentAvailabilityRepositoryProvider.overrideWithValue(
        NoAvailabilityRepo(),
      ),
      if (mentorService != null)
        mentorServiceProvider.overrideWith((ref, studentId) => mentorService),
      if (plannerNotifier != null)
        plannerProvider.overrideWith((ref) => plannerNotifier),
      mentorEngagementNudgeRepoProvider.overrideWithValue(
        nudgeRepo ?? FakeNudgeRepo(),
      ),
      mentorSessionRepositoryProvider.overrideWithValue(
        sessionRepository ?? FakeSessionRepo(),
      ),
      masteryGraphServiceProvider.overrideWithValue(
        masteryGraph ?? FakeMasteryGraphService(),
      ),
      mentorProgressTrackerProvider.overrideWithValue(
        progressTracker ?? FakeProgressTracker(),
      ),
      llmAgentProvider.overrideWith((ref, studentId) => null),
      longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
      learningMethodAnalyticsServiceProvider.overrideWithValue(FakeMentorAnalytics()),
      sourceRepositoryProvider.overrideWithValue(FakeMentorSourceRepository()),
      readinessScorerProvider.overrideWithValue(ReadinessScorer(topicMasteryMap: {})),
      if (voiceService != null)
        voiceServiceProvider.overrideWithValue(voiceService),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: const MentorScreen(),
    ),
  );
}

class FakeTopicRepoNullData extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Future<Result<Topic?>> get(String key) async {
    return Result.success(null);
  }
}

/// Hand-written topic repository with an in-memory topic list, for tests that
/// need the schedule topic picker / LLM topic candidates to resolve (#2836).
class FakeTopicListRepo extends TopicRepository {
  final List<Topic> topics;

  FakeTopicListRepo(this.topics);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Topic?>> get(String key) async =>
      Result.success(topics.where((t) => t.id == key).firstOrNull);

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success(topics);
}

class FakeControllableVoiceService extends VoiceService {
  final bool _available;
  bool _listening = false;
  final _transcriptionStream = StreamController<String>.broadcast();

  FakeControllableVoiceService({bool available = true}) : _available = available;

  @override
  bool get isAvailable => _available;

  @override
  bool get isListening => _listening;

  @override
  Future<Result<void>> startListening({String? localeName}) async {
    _listening = true;
    return Result.success(null);
  }

  @override
  Future<void> stopListening() async {
    _listening = false;
  }

  @override
  Stream<String> get transcribedText => _transcriptionStream.stream;

  @override
  void dispose() {
    unawaited(_transcriptionStream.close());
    super.dispose();
  }
}

class NudgeThrowingRepo extends EngagementNudgeRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Future<Result<void>> create(EngagementNudgeModel nudge) async => Result.success(null);
  @override
  Future<Result<List<EngagementNudgeModel>>> getRecentByStudent(String studentId, {int limit = 10}) async {
    throw Exception('Nudge fetch failure');
  }
  @override
  Future<Result<List<EngagementNudgeModel>>> getUnactedByStudent(String studentId) async {
    throw Exception('Nudge fetch failure');
  }
  @override
  Future<Result<void>> markActedUpon(String id) async => Result.success(null);
  @override
  Future<Result<int>> getTodayCount(String studentId) async => Result.success(0);
}

class FakePlannerNotifier extends PlannerNotifier {
  bool didCreateRoadmap = false;
  String? createdGoal;
  int? createdDays;

  /// When set, [createRoadmap] returns this instead of a created roadmap
  /// (e.g. `Result.failure(...)` to exercise the mentor screen's error path).
  Result<RoadmapModel?>? roadmapResultOverride;

  FakePlannerNotifier() : super(FakePlannerService());

  @override
  Future<Result<RoadmapModel?>> createRoadmap({
    required String goal,
    required int days,
    required AppLocalizations l10n,
    String? subjectId,
  }) async {
    didCreateRoadmap = true;
    createdGoal = goal;
    createdDays = days;
    final override = roadmapResultOverride;
    if (override != null) return override;
    return Result.success(RoadmapModel(
      id: 'roadmap-test',
      studentId: 'student-1',
      goal: goal,
      createdAt: DateTime.now(),
    ));
  }
}

class FakeMentorAnalytics extends LearningMethodAnalyticsService {
  @override
  Future<void> init() async {}

  @override
  Future<Result<Map<String,dynamic>>> getLearningInsights(String studentId) async => Result.success({});
}

/// Pumps in bounded steps until [finder] matches, then asserts it did.
///
/// Bounded instead of `pumpAndSettle`: the mentor screens can keep an
/// animation running, which makes settling time out or advance fake time
/// too far. The final [expect] is unconditional, so a timeout fails the
/// test instead of silently continuing.
Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxPumps = 80,
  Duration step = const Duration(milliseconds: 100),
}) async {
  var remaining = maxPumps;
  while (remaining > 0 && finder.evaluate().isEmpty) {
    remaining--;
    await tester.pump(step);
  }
  expect(finder, findsWidgets, reason: 'never appeared after $maxPumps pumps');
}

/// A student who has not saved any availability.
class NoAvailabilityRepo extends StudentAvailabilityRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<StudentAvailabilityModel?>> getByStudent(String studentId) async =>
      Result.success(null);
}
