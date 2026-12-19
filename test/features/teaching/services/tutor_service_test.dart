// ignore_for_file: discarded_futures, unawaited_futures
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_recap_repository.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';
import 'package:studyking/features/teaching/services/lesson_recap_service.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/learning_method_analytics_service.dart';
import 'package:studyking/core/data/models/learning_preference_model.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/long_term_memory.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/services/conversation_manager.dart';
import 'package:studyking/features/teaching/services/conversation_phase.dart';
import 'package:studyking/features/teaching/services/exercise_evaluator.dart';
import 'package:studyking/features/teaching/services/tutor_service.dart';
import 'package:studyking/features/teaching/data/models/evaluation_result.dart';
import 'package:uuid/uuid.dart';
import 'package:studyking/features/mentor/services/tools/pre_generate_lesson_tool.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/core/services/llm_agent/agent_loop.dart';
import 'package:studyking/core/services/llm_agent/agent_memory.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_agent/llm_agent.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/prep_budget.dart' show PrepCategory;
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/core/utils/study_utils.dart';

final _logger = Logger('TutorServiceTest');

class FakeConversationRepository extends ConversationRepository {
  final List<ConversationMessage> _messages = [];

  @override
  Future<Result<void>> saveMessage(ConversationMessage message) async {
    _messages.add(message);
    return Result.success(null);
  }

  @override
  Future<Result<List<ConversationMessage>>> getSessionMessages(String sessionId) async {
    return Result.success(_messages.where((m) => m.sessionId == sessionId).toList());
  }
}

class FakeTutorSessionRepository extends TutorSessionRepository {
  final List<TutorSession> _sessions = [];

  /// Every save call in order (the real Hive repository overwrites by id,
  /// so the last entry for a session id is its persisted status).
  List<TutorSession> get savedSessions => List.unmodifiable(_sessions);

  @override
  Future<Result<void>> saveSession(TutorSession session) async {
    _sessions.add(session);
    return Result.success(null);
  }

  bool shouldFailGetStudentSessions = false;

  @override
  Future<Result<List<TutorSession>>> getStudentSessions(String studentId) async {
    if (shouldFailGetStudentSessions) {
      return Result.failure('Simulated lesson history read failure');
    }
    return Result.success(_sessions.where((s) => s.studentId == studentId).toList());
  }

  @override
  Future<Result<Map<String, dynamic>>> getSessionStats(String studentId) async {
    final sessionsResult = await getStudentSessions(studentId);
    final sessions = sessionsResult.data!;
    final completed = sessions.where((s) => s.status == SessionStatus.completed);
    return Result.success({
      'totalSessions': sessions.length,
      'completedSessions': completed.length,
      'totalHours': completed.fold<double>(0, (sum, s) => sum + (s.startTime.difference(s.startTime).inMinutes / 60.0)),
      'totalQuestions': completed.fold<int>(0, (sum, s) => sum + s.questionsAsked),
      'averageAccuracy': completed.isEmpty
          ? 0.0
          : completed.fold<double>(0, (sum, s) => sum + s.accuracy) / completed.length,
    });
  }

  @override
  Future<Result<List<TutorSession>>> getActiveSessions(String studentId) async {
    return Result.success(_sessions
        .where((s) =>
            s.studentId == studentId && s.status == SessionStatus.inProgress)
        .toList());
  }

  /// Mirrors the real repository's overwrite-by-id semantics: the last saved
  /// copy of a session is the persisted one.
  @override
  Future<Result<TutorSession?>> getSession(String id) async {
    TutorSession? latest;
    for (final session in _sessions) {
      if (session.id == id) latest = session;
    }
    return Result.success(latest);
  }
}

/// [FakeTutorSessionRepository] whose completed-session save can be held
/// open, so overlapping `endLesson` calls can be started deterministically
/// while the first one is still persisting (#643).
class GatedTutorSessionRepository extends FakeTutorSessionRepository {
  /// When set, completed-session saves wait for it before writing.
  Completer<void>? gate;

  /// Number of completed-session saves that reached [saveSession].
  int completedSaveCalls = 0;

  @override
  Future<Result<void>> saveSession(TutorSession session) async {
    if (session.status == SessionStatus.completed) {
      completedSaveCalls++;
      final pending = gate;
      if (pending != null) await pending.future;
    }
    return super.saveSession(session);
  }
}

class FakeLlmService extends LlmService {
  bool _shouldThrowOnChat = false;
  int chatCalls = 0;

  FakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: '',
          ),
        );

  void setThrowOnChat() => _shouldThrowOnChat = true;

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
    chatCalls++;
    if (_shouldThrowOnChat) throw Exception('LLM failure');
    return Result.success('{"goals":["Learn"],"sections":[{"title":"Intro","duration":10,"type":"explanation"}],"checkpoints":["ck"],"estimatedDifficulty":2}');
  }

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
    yield 'Tutor response';
  }
}

class FakeExerciseEvaluator extends ExerciseEvaluator {
  double score;

  /// When true the evaluator reports a failure, which the manager records as
  /// an unevaluable placeholder (score 0.5, `evaluable: false`); such
  /// placeholders must never enter aggregates (#1010).
  bool shouldFail = false;

  FakeExerciseEvaluator({this.score = 0.8})
      : super(
          llmService: FakeLlmService(),
          modelId: 'test-model',
          localeName: 'en',
        );

  @override
  Future<Result<EvaluationResult>> evaluate({
    required String question,
    required String studentAnswer,
    required String subjectId,
    required String topicTitle,
    String? systemPrompt,
    String? userPrompt,
  }) async {
    if (shouldFail) return Result.failure('Simulated evaluator failure');
    return Result.success(EvaluationResult(score: score, explanation: 'Good job.'));
  }
}

class FakePlanAdherenceOrchestrator extends PlanAdherenceOrchestrator {
  bool recordActivityCalled = false;
  String? lastStudentId;
  int? lastActualMinutes;
  int? lastActualQuestions;
  int checkAdherenceCallCount = 0;
  String? lastCheckAdherenceStudentId;

  FakePlanAdherenceOrchestrator() : super();

  @override
  Future<Result<void>> recordActivity({
    required String studentId,
    required int actualMinutes,
    int actualQuestions = 0,
    String? planId,
  
  Set<AdherenceDimension>? reportedDimensions,
    }) async {
    recordActivityCalled = true;
    lastStudentId = studentId;
    lastActualMinutes = actualMinutes;
    lastActualQuestions = actualQuestions;
    return Result.success(null);
  }

  @override
  Future<Result<AdherenceDeviation>> checkAdherence(String studentId) async {
    checkAdherenceCallCount++;
    lastCheckAdherenceStudentId = studentId;
    return Result.success(const AdherenceDeviation());
  }
}

class FakeMasteryGraphService extends MasteryGraphService {
  final List<Map<String, dynamic>> recordedAttempts = [];
  List<MasteryState> weakTopicsToReturn = [];
  int getWeakTopicsCallCount = 0;
  String? lastGetWeakTopicsStudentId;
  bool shouldFailRecordAttempt = false;
  bool shouldFailWeakTopics = false;

  FakeMasteryGraphService();

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async {
    getWeakTopicsCallCount++;
    lastGetWeakTopicsStudentId = studentId;
    if (shouldFailWeakTopics) {
      return Result.failure('Simulated weak topics read failure');
    }
    return Result.success(List<MasteryState>.from(weakTopicsToReturn));
  }

  @override
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String topicId,
    required String questionId,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    String? subjectId,
    String? subtopicId,
    DateTime? sm2NextReview,
    DateTime? now,
  }) async {
    recordedAttempts.add({
      'studentId': studentId,
      'topicId': topicId,
      'questionId': questionId,
      'isCorrect': isCorrect,
      'confidence': confidence,
      'timeSpentMs': timeSpentMs,
    });
    if (shouldFailRecordAttempt) {
      return Result.failure('Simulated mastery write failure');
    }
    return Result.success(null);
  }
}

/// Fake [LongTermMemory] whose summary generation always fails, to prove
/// lesson end logs the failure without failing the end itself.
class FakeFailingLongTermMemory extends LongTermMemory {
  int summaryCalls = 0;

  FakeFailingLongTermMemory() : super();

  @override
  Future<Result<void>> init() async => Result.success(null);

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
  }) async {
    summaryCalls++;
    return Result.failure('summary unavailable');
  }
}

/// Hand-written fake of [MasteryRecorder] that records the calls lesson end
/// makes for each in-class exercise answer without touching Hive boxes.
class RecordedLessonAttempt {
  final String studentId;
  final String questionId;
  final String subjectId;
  final String topicId;
  final bool isCorrect;
  final int confidence;
  final int timeSpentMs;
  final String userAnswer;
  final DateTime? timestamp;

  const RecordedLessonAttempt({
    required this.studentId,
    required this.questionId,
    required this.subjectId,
    required this.topicId,
    required this.isCorrect,
    required this.confidence,
    required this.timeSpentMs,
    required this.userAnswer,
    required this.timestamp,
  });
}

class FakeMasteryRecorder extends MasteryRecorder {
  FakeMasteryRecorder()
      : super(
          masteryGraphService: MasteryGraphService(),
          srEngine: SpacedRepetitionEngine(),
          attemptRepo: AttemptRepository(),
          questionRepo: QuestionRepository(),
        );

  final List<RecordedLessonAttempt> recordedAttempts = [];

  /// When true, [recordAttempt] fails without recording, simulating a
  /// mastery/SM-2 write failure so retry behaviour can be asserted.
  bool shouldFailRecordAttempt = false;

  @override
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String questionId,
    required String subjectId,
    required String topicId,
    required bool isCorrect,
    required int timeSpentMs,
    required int confidence,
    required String userAnswer,
    DateTime? timestamp,
  }) async {
    if (shouldFailRecordAttempt) {
      return Result.failure('Simulated mastery write failure');
    }
    recordedAttempts.add(RecordedLessonAttempt(
      studentId: studentId,
      questionId: questionId,
      subjectId: subjectId,
      topicId: topicId,
      isCorrect: isCorrect,
      confidence: confidence,
      timeSpentMs: timeSpentMs,
      userAnswer: userAnswer,
      timestamp: timestamp,
    ));
    return Result.success(null);
  }
}

/// Hand-written fake [MasteryRecorder] whose attempt writes always fail, so
/// TutorService's orphan-question compensation can be asserted (#2109).
class FailingMasteryRecorder extends FakeMasteryRecorder {
  @override
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String questionId,
    required String subjectId,
    required String topicId,
    required bool isCorrect,
    required int timeSpentMs,
    required int confidence,
    required String userAnswer,
    DateTime? timestamp,
  }) async {
    return Result.failure('Simulated attempt write failure');
  }
}

/// Hand-written fake [LearningMethodAnalyticsService] that captures method
/// recordings in memory so TutorService's lesson-end learning-method loop can
/// be asserted without Hive (agent_must_read.md §7).
class FakeLearningMethodAnalyticsService
    extends LearningMethodAnalyticsService {
  LearningPreference? preference;
  int initCalls = 0;
  final List<Map<String, dynamic>> blockEngagements = [];
  final List<Map<String, dynamic>> visualPreferences = [];

  @override
  Future<void> init() async {
    initCalls++;
  }

  @override
  Future<Result<LearningPreference>> getPreference(String studentId) async {
    return Result.success(preference ?? LearningPreference.empty(studentId));
  }

  @override
  Future<Result<void>> recordBlockTypeEngagement({
    required String studentId,
    required String blockType,
    required double quizScore,
  }) async {
    blockEngagements.add({
      'studentId': studentId,
      'blockType': blockType,
      'quizScore': quizScore,
    });
    return Result.success(null);
  }

  @override
  Future<Result<void>> recordVisualPreference({
    required String studentId,
    required bool usedSlides,
    required double quizScore,
  }) async {
    visualPreferences.add({
      'studentId': studentId,
      'usedSlides': usedSlides,
      'quizScore': quizScore,
    });
    return Result.success(null);
  }
}

/// Hand-written fake of [PlannerService] that returns a fixed plan from
/// [loadExistingPlan] without touching Hive. Used to assert that
/// [TutorService.startLesson] forwards the student's syllabus goals to the
/// [ConversationManager] (teaching-syllabus-context solidification).
class FakePlannerService extends PlannerService {
  PersonalLearningPlan? plan;
  bool shouldFailLoadExistingPlan = false;

  FakePlannerService([this.plan])
      : super(
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          fixedStudentId: 'student-1',
        );

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    if (shouldFailLoadExistingPlan) {
      return Result.failure('Simulated plan read failure');
    }
    return Result.success(plan);
  }
}

/// [FakePlannerService] that records lesson-reminder cancellations so the
/// lesson-completion path can be asserted without OS notifications.
class RecordingPlannerService extends FakePlannerService {
  RecordingPlannerService([super.plan]);

  final List<String> cancelledReminders = [];

  @override
  Future<Result<bool>> cancelLessonReminderFor(String sessionId) async {
    cancelledReminders.add(sessionId);
    return Result.success(true);
  }
}

class FixedClock extends Clock {
  final DateTime fixedTime;
  FixedClock(this.fixedTime);

  @override
  DateTime now() => fixedTime;
}

/// [TutorService] that captures the [TutorSession] rebuilt by the restored
/// prep-task reconstructor instead of running real prep, so the rebuilt
/// session's id and start time can be asserted (#2257).
class CapturingTutorService extends TutorService {
  CapturingTutorService({
    required super.database,
    required super.llmService,
    required super.masteryService,
    required super.spacedRepetitionService,
    required super.modelId,
    required super.exerciseEvaluator,
    required super.conversationRepository,
    super.clock,
  });

  final List<TutorSession> reconstructedSessions = [];

  @override
  Future<Map<String, dynamic>> generateNextTopicLesson(
    TutorSession session,
  ) async {
    reconstructedSessions.add(session);
    return {'success': true};
  }
}

/// Clock whose [now] can be moved forward, so a test lesson can take time
/// without waiting for it.
class MutableClock extends Clock {
  MutableClock(this._now);

  DateTime _now;

  void advance(Duration duration) => _now = _now.add(duration);

  @override
  DateTime now() => _now;
}

class FakeQuestionRepository extends QuestionRepository {
  final List<Question> _createdQuestions = [];
  final List<String> deletedQuestionIds = [];

  List<Question> get createdQuestions => List.unmodifiable(_createdQuestions);

  @override
  Future<Result<void>> create(Question question) async {
    _createdQuestions.add(question);
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    deletedQuestionIds.add(key);
    _createdQuestions.removeWhere((q) => q.id == key);
    return Result.success(null);
  }
}

class FakeFailingLessonRepository extends LessonRepository {
  @override
  Future<Result<void>> create(Lesson lesson) async {
    return Result.failure('lesson box unavailable');
  }
}

/// Hand-written fake [ExerciseEvaluator] that always fails, simulating an
/// evaluator/LLM infrastructure outage so the unevaluable-exercise path
/// (no mastery write-through) can be asserted.
class FailingExerciseEvaluator extends ExerciseEvaluator {
  FailingExerciseEvaluator()
      : super(
          llmService: FakeLlmService(),
          modelId: 'test-model',
          localeName: 'en',
        );

  @override
  Future<Result<EvaluationResult>> evaluate({
    required String question,
    required String studentAnswer,
    required String subjectId,
    required String topicTitle,
    String? systemPrompt,
    String? userPrompt,
  }) async {
    return Result.failure('Simulated evaluator failure');
  }
}

/// Hand-written fake [TutorSessionRepository] whose writes always fail, so the
/// endLesson final-save failure path can be asserted without Hive I/O.
class FailingTutorSessionRepository extends TutorSessionRepository {
  @override
  Future<Result<void>> saveSession(TutorSession session) async {
    return Result.failure('Simulated session persistence failure');
  }

  @override
  Future<Result<List<TutorSession>>> getStudentSessions(
      String studentId) async {
    return Result.success(const []);
  }

  @override
  Future<Result<Map<String, dynamic>>> getSessionStats(
      String studentId) async {
    return Result.success(const <String, dynamic>{});
  }

  @override
  Future<Result<List<TutorSession>>> getActiveSessions(String studentId) async {
    return Result.success(const []);
  }
}

/// Hand-written fake [TutorSessionRepository] whose writes fail while
/// [shouldFail] is set, so a failed final save can be repaired and the
/// same lesson retried (#1008).
class ToggleTutorSessionRepository extends TutorSessionRepository {
  ToggleTutorSessionRepository({this.shouldFail = true});

  bool shouldFail;
  final List<TutorSession> _saved = [];

  List<TutorSession> get savedSessions => List.unmodifiable(_saved);

  @override
  Future<Result<void>> saveSession(TutorSession session) async {
    if (shouldFail) {
      return Result.failure('Simulated session persistence failure');
    }
    _saved.add(session);
    return Result.success(null);
  }

  @override
  Future<Result<List<TutorSession>>> getStudentSessions(
      String studentId) async {
    return Result.success(
        _saved.where((s) => s.studentId == studentId).toList());
  }

  @override
  Future<Result<Map<String, dynamic>>> getSessionStats(
      String studentId) async {
    return Result.success(const <String, dynamic>{});
  }

  @override
  Future<Result<List<TutorSession>>> getActiveSessions(String studentId) async {
    return Result.success(_saved
        .where((s) =>
            s.studentId == studentId && s.status == SessionStatus.inProgress)
        .toList());
  }
}

/// Hand-written fake [LessonRecapRepository] whose writes always fail, so a
/// failing recap store can be asserted to not break lesson end.
class FailingLessonRecapRepository extends LessonRecapRepository {
  @override
  Future<Result<void>> saveRecap(LessonRecapModel recap) async {
    return Result.failure('Simulated recap persistence failure');
  }
}

/// Hand-written fake [TutorSessionRepository] whose writes fail a fixed
/// number of times before succeeding, recording every attempt so the
/// startLesson fail-closed path (#4077) can be asserted without Hive I/O.
class FlakyTutorSessionRepository extends TutorSessionRepository {
  FlakyTutorSessionRepository({this.failuresRemaining = 2});

  int failuresRemaining;
  final List<TutorSession> attempts = [];
  final List<TutorSession> persisted = [];

  @override
  Future<Result<void>> saveSession(TutorSession session) async {
    attempts.add(session);
    if (failuresRemaining > 0) {
      failuresRemaining--;
      return Result.failure('Simulated session persistence failure');
    }
    persisted.add(session);
    return Result.success(null);
  }

  @override
  Future<Result<List<TutorSession>>> getStudentSessions(
      String studentId) async {
    return Result.success(
        persisted.where((s) => s.studentId == studentId).toList());
  }

  @override
  Future<Result<Map<String, dynamic>>> getSessionStats(
      String studentId) async {
    return Result.success(const <String, dynamic>{});
  }

  @override
  Future<Result<List<TutorSession>>> getActiveSessions(
      String studentId) async {
    return Result.success(persisted
        .where((s) =>
            s.studentId == studentId && s.status == SessionStatus.inProgress)
        .toList());
  }
}

/// Hand-written fake [LessonRecapRepository] that captures saved recaps so
/// tests can assert which lesson id a recap was stored under (#1853).
class CapturingLessonRecapRepository extends LessonRecapRepository {
  final List<LessonRecapModel> saved = [];

  @override
  Future<Result<void>> saveRecap(LessonRecapModel recap) async {
    saved.add(recap);
    return Result.success(null);
  }
}

class FakeSessionRepository extends SessionRepository {
  final List<Session> _savedSessions = [];

  /// When true, [save] reports a failure without persisting, so a failed
  /// lesson-link write can be asserted (#2101).
  bool shouldFailSave = false;

  /// Keys whose [save] fails, so a test can fail only the merged booked-row
  /// write while the standalone tutor-session save still succeeds (#3358).
  final Set<String> failSaveKeys = {};

  List<Session> get savedSessions => List.unmodifiable(_savedSessions);

  @override
  Future<Result<void>> save(String key, Session session) async {
    if (shouldFailSave) {
      return Result.failure('Simulated session save failure');
    }
    if (failSaveKeys.contains(key)) {
      return Result.failure('Simulated session save failure for $key');
    }
    _savedSessions.add(session);
    return Result.success(null);
  }

  @override
  Future<Result<Session?>> get(String key) async {
    final matches = _savedSessions.where((s) => s.id == key);
    // Latest write wins, mirroring the Hive-backed repository's `put`.
    return Result.success(matches.isNotEmpty ? matches.last : null);
  }

  @override
  Future<Result<List<Session>>> getAll() async {
    // Hive `put` overwrites by key: serve the latest write per session id so
    // real repository projections (e.g. getTodayDurationMs) never see the
    // same session twice.
    final latest = <String, Session>{};
    for (final s in _savedSessions) {
      latest[s.id] = s;
    }
    return Result.success(latest.values.toList());
  }

  /// Serves scheduled (planned) sessions from the in-memory store so prep
  /// tests never touch a Hive box (the fake does not open one).
  @override
  Future<Result<List<Session>>> getScheduledLessons(String studentId) async {
    return Result.success(
      _savedSessions
          .where((s) => s.status == SessionStatus.planned)
          .toList(),
    );
  }
}

class FakeSpacedRepetitionService extends SpacedRepetitionService {
  FakeSpacedRepetitionService()
      : super(
          questionRepo: QuestionRepository(),
          attemptRepo: AttemptRepository(),
        );

  @override
  Future<Result<List<Question>>> getTopicTimeDue(String topicId) async {
    return Result.success([]);
  }
}

/// Hand-written in-memory [QuestionRepository] that serves created questions
/// from a map so priority-review tests can seed and inspect `nextReview`
/// without Hive I/O.
class InMemoryPriorityQuestionRepository extends QuestionRepository {
  final Map<String, Question> store = {};

  @override
  Future<Result<void>> create(Question question) async {
    store[question.id] = question;
    return Result.success(null);
  }

  @override
  Future<Result<void>> save(String key, Question item) async {
    store[key] = item;
    return Result.success(null);
  }
}

/// Hand-written [SpacedRepetitionService] that serves topic questions from an
/// in-memory store — mirroring production, where the SM-2 service and the
/// question repository read the same Hive box.
class StoreBackedSpacedRepetitionService extends SpacedRepetitionService {
  StoreBackedSpacedRepetitionService(this.store)
      : super(
          questionRepo: QuestionRepository(),
          attemptRepo: AttemptRepository(),
        );

  final Map<String, Question> store;

  @override
  Future<Result<List<Question>>> getTopicTimeDue(String topicId) async {
    return Result.success(
      store.values.where((q) => q.topicId == topicId).toList(),
    );
  }
}

/// Hand-written [FakeMasteryRecorder] that mimics the real SM-2
/// write-through: every recorded attempt reschedules its question a day out,
/// so tests can prove priority review preserves fresh schedules and
/// re-marks only the missed exercises.
class Sm2LikeMasteryRecorder extends FakeMasteryRecorder {
  Sm2LikeMasteryRecorder(this.store);

  final Map<String, Question> store;

  @override
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String questionId,
    required String subjectId,
    required String topicId,
    required bool isCorrect,
    required int timeSpentMs,
    required int confidence,
    required String userAnswer,
    DateTime? timestamp,
  }) async {
    await super.recordAttempt(
      studentId: studentId,
      questionId: questionId,
      subjectId: subjectId,
      topicId: topicId,
      isCorrect: isCorrect,
      timeSpentMs: timeSpentMs,
      confidence: confidence,
      userAnswer: userAnswer,
      timestamp: timestamp,
    );
    final existing = store[questionId];
    if (existing != null) {
      store[questionId] = existing.copyWith(
        nextReview: DateTime.now().add(const Duration(days: 1)),
      );
    }
    return Result.success(null);
  }
}

class _TestLessonAdapter extends TypeAdapter<Lesson> {
  @override
  final int typeId = 7;

  @override
  Lesson read(BinaryReader reader) {
    final raw = reader.read() as Map;
    final map = <String, dynamic>{};
    for (final entry in raw.entries) {
      map['${entry.key}'] = entry.value;
    }
    return Lesson.fromJson(map);
  }

  @override
  void write(BinaryWriter writer, Lesson obj) {
    writer.write(obj.toJson());
  }
}

class _TestLessonBlockAdapter extends TypeAdapter<LessonBlock> {
  @override
  final int typeId = 6;

  @override
  LessonBlock read(BinaryReader reader) {
    final raw = reader.read() as Map;
    final map = <String, dynamic>{};
    for (final entry in raw.entries) {
      map['${entry.key}'] = entry.value;
    }
    return LessonBlock.fromJson(map);
  }

  @override
  void write(BinaryWriter writer, LessonBlock obj) {
    writer.write(obj.toJson());
  }
}

/// Mutable fake [LessonRepository] that captures created lessons for
/// inspection in tests — overrides persist calls instead of touching Hive.
class FakeLessonRepository extends LessonRepository {
  final List<Lesson> _created = [];

  List<Lesson> get createdLessons => List.unmodifiable(_created);

  /// When true, [init] reports a storage failure - the box could not open.
  bool failInit = false;

  @override
  Future<Result<void>> init() async => failInit
      ? Result.failure('lesson box unavailable')
      : Result.success(null);

  @override
  Future<Result<void>> create(Lesson lesson) async {
    _created.add(lesson);
    return Result.success(null);
  }

  @override
  Future<Result<Lesson?>> get(String id) async {
    final matches = _created.where((l) => l.id == id);
    return Result.success(matches.isNotEmpty ? matches.first : null);
  }

  @override
  Future<Result<List<Lesson>>> getAll() async =>
      Result.success(List.from(_created));
}

/// Hand-written fake [TopicRepository] that returns topics from an in-memory
/// map without touching Hive — used to verify TutorService resolves a
/// human-readable topic title before pre-generating lessons.
class FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> _topics = {};

  void setTopic(Topic topic) {
    _topics[topic.id] = topic;
  }

  @override
  Future<Result<Topic?>> get(String key) async {
    return Result.success(_topics[key]);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);
}

/// Minimal LessonAgentService needed only to satisfy the
/// [PreGenerateLessonTool] constructor requirement — never invoked because
/// [FakePreGenerateLessonTool] overrides [execute].
class _FakeLessonAgentService extends LessonAgentService {
  _FakeLessonAgentService()
      : super(
          llmService: LlmService(
            config: const LlmConfiguration(
              provider: LlmProvider.openAI,
              apiKey: 'test',
            ),
          ),
          modelId: 'test',
          lessonRepository: LessonRepository(),
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: QuestionRepository(),
            attemptRepository: AttemptRepository(),
            lessonRepository: LessonRepository(),
            sessionRepository: SessionRepository(),
            subjectRepository: SubjectRepository(),
            conversationRepository: ConversationRepository(),
            tutorSessionRepository: TutorSessionRepository(),
          ),
        );
}

/// Fake [PreGenerateLessonTool] that overrides [execute] to produce a real
/// lesson with multiple block types (slides, examples, exercises, quizzes,
/// summary) and persist it to the provided [FakeLessonRepository].
///
/// Mirrors the contract of the real tool — returns a result map with
/// `success`, `lessonId`, `blockCount`, and `title` — but without any LLM
/// calls, budget checks, or task-manager involvement.
class FakePreGenerateLessonTool extends PreGenerateLessonTool {
  final FakeLessonRepository lessonRepository;
  final List<Map<String, dynamic>> executedArgs = [];

  FakePreGenerateLessonTool({
    required this.lessonRepository,
  }) : super(lessonAgentService: _FakeLessonAgentService());

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    executedArgs.add(Map<String, dynamic>.from(args));

    final subjectId = args['subjectId'] as String? ?? '';
    final topicId = args['topicId'] as String? ?? '';
    final topicTitle = args['topicTitle'] as String? ?? '';

    final lesson = Lesson(
      id: const Uuid().v4(),
      subjectId: subjectId,
      title: topicTitle,
      topicId: topicId,
      blocks: [
        LessonBlock(
          id: const Uuid().v4(),
          subjectId: subjectId,
          lessonId: '',
          type: LessonBlockType.text,
          content: 'Introduction to $topicTitle',
          order: 0,
        ),
        LessonBlock(
          id: const Uuid().v4(),
          subjectId: subjectId,
          lessonId: '',
          type: LessonBlockType.slide,
          content: 'Key concepts: $topicTitle',
          order: 1,
        ),
        LessonBlock(
          id: const Uuid().v4(),
          subjectId: subjectId,
          lessonId: '',
          type: LessonBlockType.example,
          content: 'Worked example for $topicTitle',
          order: 2,
        ),
        LessonBlock(
          id: const Uuid().v4(),
          subjectId: subjectId,
          lessonId: '',
          type: LessonBlockType.exercise,
          content: 'Practice problem on $topicTitle',
          answerKey: 'Correct answer',
          order: 3,
        ),
        LessonBlock(
          id: const Uuid().v4(),
          subjectId: subjectId,
          lessonId: '',
          type: LessonBlockType.quiz,
          content: 'Quiz: what is $topicTitle?',
          order: 4,
        ),
        LessonBlock(
          id: const Uuid().v4(),
          subjectId: subjectId,
          lessonId: '',
          type: LessonBlockType.summary,
          content: 'Recap of $topicTitle',
          order: 5,
        ),
      ],
      generatedBy: GeneratedBy.ai,
      createdAt: DateTime.now(),
    );

    await lessonRepository.init();
    await lessonRepository.create(lesson);

    return {
      'success': true,
      'lessonId': lesson.id,
      'blockCount': lesson.blocks.length,
      'title': lesson.title,
    };
  }
}

/// [FakePreGenerateLessonTool] that runs [onExecute] before generating, so a
/// test can simulate the student starting or finishing the booked lesson
/// while the (long) prep generation call is still running (#4003).
class RacingPreGenerateLessonTool extends FakePreGenerateLessonTool {
  RacingPreGenerateLessonTool({
    required super.lessonRepository,
    required this.onExecute,
  });

  final Future<void> Function() onExecute;

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    await onExecute();
    return super.execute(args);
  }
}

/// Captures a single `enqueuePrepTool` invocation so tests can assert on the
/// exact `feature`/`taskType`/`subjectId` attribution that TutorService hands
/// to the IdleExecutor.
class PrepTaskCapture {
  final String description;
  final bool requiresHeavy;
  final String feature;
  final String taskType;
  final String? subjectId;
  final int estimatedInputTokens;
  final int estimatedOutputTokens;

  PrepTaskCapture({
    required this.description,
    required this.requiresHeavy,
    required this.feature,
    required this.taskType,
    this.subjectId,
    this.estimatedInputTokens = 0,
    this.estimatedOutputTokens = 0,
  });
}

/// Hand-written fake [IdleExecutor] that records every `enqueuePrepTool` and
/// `enqueue` call in a list (mirroring [FakeIdleExecutor] from
/// `llm_agent_test.dart`) without executing any tasks. This lets TutorService
/// tests prove that `endLesson` → `_enqueueBackgroundTasks` → `LlmAgent.enqueuePrepTask`
/// lands three correctly-attributed prep tasks on the executor.
class CapturingIdleExecutor extends IdleExecutor {
  final List<PrepTaskCapture> capturedPrepTasks = [];
  final List<String> capturedEnqueuedDescriptions = [];
  bool disposed = false;

  @override
  Future<Result<void>> enqueuePrepTool(
    String description,
    Future<Map<String, dynamic>> Function() task, {
    required bool requiresHeavy,
    required String feature,
    required String taskType,
    String? subjectId,
    int estimatedInputTokens = 0,
    int estimatedOutputTokens = 0,
    String? jobId,
    String? payload,
  }) async {
    capturedPrepTasks.add(PrepTaskCapture(
      description: description,
      requiresHeavy: requiresHeavy,
      feature: feature,
      taskType: taskType,
      subjectId: subjectId,
      estimatedInputTokens: estimatedInputTokens,
      estimatedOutputTokens: estimatedOutputTokens,
    ));
    return Result.success(null);
  }

  @override
  Future<Result<void>> enqueue(
    String description,
    Future<void> Function() task, {
    bool requiresHeavy = false,
    String? jobId,
    String? payload,
  }) async {
    capturedEnqueuedDescriptions.add(description);
    return Result.success(null);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

/// Hand-written fake [SystemMonitorService] with a mutable
/// `canRunHeavyPrepNow` flag, copied from `idle_executor_test.dart` so that
/// TutorService deferral tests can toggle CPU pressure at runtime.
class MutableFakeSystemMonitorService extends SystemMonitorService {
  bool canRunHeavyPrepNowValue;
  final int batteryLevelValue;
  final bool isChargingValue;
  final double cpuLoadValue;
  final bool isBatterySaverValue;
  final String? networkTypeValue;

  MutableFakeSystemMonitorService({
    this.canRunHeavyPrepNowValue = true,
    this.batteryLevelValue = -1,
    this.isChargingValue = false,
    this.cpuLoadValue = -1,
    this.isBatterySaverValue = false,
    this.networkTypeValue,
  });

  set canRunHeavyPrepNow(bool value) => canRunHeavyPrepNowValue = value;

  @override
  bool get canRunHeavyPrepNow => canRunHeavyPrepNowValue;

  @override
  int get batteryLevel => batteryLevelValue;

  @override
  bool get isCharging => isChargingValue;

  @override
  double get cpuLoad => cpuLoadValue;

  @override
  bool get isBatterySaver => isBatterySaverValue;

  @override
  String? get networkType => networkTypeValue;
}

/// Minimal [AgentLoop] stub that returns a canned [AgentResponse] without any
/// LLM calls — only needed here to satisfy [LlmAgent]'s constructor in
/// endLesson tests (the loop is never invoked; only `enqueuePrepTask` is).
class FakeAgentLoop extends AgentLoop {
  FakeAgentLoop()
      : super(
          llmService: FakeLlmService(),
          modelId: 'test-model',
          toolRegistry: ToolRegistry(),
        );

  @override
  Future<AgentResponse> run({
    required String userMessage,
    required String studentId,
    required String systemPrompt,
    String feature = 'agent',
    List<Map<String, String>>? history,
    String? sessionId,
  }) async {
    return AgentResponse(content: 'AI response', toolCalls: []);
  }
}

/// In-memory [AgentMemoryStore] for [LlmAgent] construction — mirrors
/// `FakeAgentMemoryStore` from `llm_agent_test.dart`.
class FakeAgentMemoryStore extends AgentMemoryStore {
  final Map<String, String> _facts = {};

  @override
  String? recallFact(String studentId, String key) => _facts['${studentId}_$key'];

  @override
  Future<Result<void>> rememberFact(String studentId, String key, String value) async {
    _facts['${studentId}_$key'] = value;
    return Result.success(null);
  }
}

void main() {
  setUpAll(() {
    if (!Hive.isAdapterRegistered(7)) {
      Hive.registerAdapter(_TestLessonAdapter());
    }
    if (!Hive.isAdapterRegistered(6)) {
      Hive.registerAdapter(_TestLessonBlockAdapter());
    }
  });

  group('TutorService', () {
    late String hivePath;
    late FakeConversationRepository conversationRepo;
    late FakeTutorSessionRepository tutorSessionRepo;
    late FakeQuestionRepository fakeQuestionRepo;
    late FakeSessionRepository fakeSessionRepo;
    late DatabaseService database;
    late FakeLlmService llmService;
    late FakeMasteryGraphService masteryService;
    late FakeMasteryRecorder masteryRecorder;
    late FakeExerciseEvaluator exerciseEvaluator;
    late FakeLearningMethodAnalyticsService learningAnalytics;
    late TutorService tutorService;

    setUp(() async {
      hivePath = (await Directory.systemTemp.createTemp('tutor_svc_test_')).path;
      Hive.init(hivePath);
      conversationRepo = FakeConversationRepository();
      tutorSessionRepo = FakeTutorSessionRepository();
      fakeQuestionRepo = FakeQuestionRepository();
      fakeSessionRepo = FakeSessionRepository();
      database = DatabaseService(
        topicRepository: TopicRepository(),
        questionRepository: fakeQuestionRepo,
        attemptRepository: AttemptRepository(),
        lessonRepository: LessonRepository(),
        sessionRepository: fakeSessionRepo,
        subjectRepository: SubjectRepository(),
        conversationRepository: conversationRepo,
        tutorSessionRepository: tutorSessionRepo,
      );
      llmService = FakeLlmService();
      masteryService = FakeMasteryGraphService();
      masteryRecorder = FakeMasteryRecorder();
      exerciseEvaluator = FakeExerciseEvaluator();
      learningAnalytics = FakeLearningMethodAnalyticsService();
      final srService = FakeSpacedRepetitionService();
      tutorService = TutorService(
        database: database,
        llmService: llmService,
        masteryService: masteryService,
        spacedRepetitionService: srService,
        modelId: 'test-model',
        exerciseEvaluator: exerciseEvaluator,
        conversationRepository: conversationRepo,
        planOrchestrator: FakePlanAdherenceOrchestrator(),
        masteryRecorder: masteryRecorder,
        learningAnalytics: learningAnalytics,
      );
    });

    tearDown(() async {
      try {
        await Hive.close();
      } catch (e, st) {
        _logger.w('Cleanup failed on Hive.close: $e', e, st);
      }
      if (hivePath.isNotEmpty) {
        try {
          await Directory(hivePath).delete(recursive: true);
        } catch (e, st) {
          _logger.w('Cleanup failed on Directory.delete: $e', e, st);
        }
      }
    });

    group('initial state', () {
      test('currentManager is null initially', () {
        expect(tutorService.currentManager, isNull);
      });
    });

    group('startLesson', () {
      test('creates a ConversationManager and saves session', () async {
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 45,
          localeName: 'en',
        )).data!;

        expect(tutorService.currentManager, equals(manager));
        expect(manager.sessionId, startsWith('tutor_'));
        expect(manager.studentId, equals('student-1'));
      });

      test(
        'starting a second lesson cancels the previous in-progress '
        'session instead of orphaning it (#1011)',
        () async {
          final first = (await tutorService.startLesson(
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            topicTitle: 'Algebra',
            durationMinutes: 45,
            localeName: 'en',
          )).data!;
          // Session ids are timestamp-based; keep the two starts apart.
          await Future<void>.delayed(const Duration(milliseconds: 2));
          final second = (await tutorService.startLesson(
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            topicTitle: 'Algebra',
            durationMinutes: 45,
            localeName: 'en',
          )).data!;

          expect(second.sessionId, isNot(first.sessionId));
          expect(tutorService.currentManager, same(second));
          // The latest persisted state for the first session is cancelled,
          // not left inProgress.
          final firstSaves = tutorSessionRepo.savedSessions
              .where((s) => s.id == first.sessionId)
              .toList();
          expect(firstSaves, isNotEmpty);
          expect(firstSaves.last.status, SessionStatus.cancelled);
        },
      );

      test('injects persisted learning preference into the tutor prompt', () async {
        learningAnalytics.preference = LearningPreference(
          studentId: 'student-1',
          preferredBlockType: 'visual',
          prefersVisualExplanations: true,
          methodEffectivenessScores: const {'visual': 0.9, 'text': 0.4},
          methodObservationCounts: const {'visual': 1, 'text': 1},
          lastUpdated: DateTime.now(),
        );

        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 45,
          localeName: 'en',
        )).data!;

        expect(learningAnalytics.initCalls, greaterThan(0));
        expect(manager.learningPreferences, isNotNull);
        expect(manager.learningPreferences!.preferredBlockType, equals('visual'));
        expect(manager.learningPreferences!.methodEffectivenessScores['visual'],
            equals(0.9));
      });

      test('saves session to repository', () async {
        await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 30,
          localeName: 'en',
        );

        expect(tutorSessionRepo._sessions.length, greaterThan(0));
        final saved = tutorSessionRepo._sessions.first;
        expect(saved.studentId, equals('student-1'));
        expect(saved.subjectId, equals('math'));
        expect(saved.topicId, equals('topic-1'));
        expect(saved.topicTitle, equals('Algebra'));
        expect(saved.status, equals(SessionStatus.inProgress));
        expect(saved.plannedDurationMinutes, equals(30));
      });

      test(
        'links the booked planner session to the starting tutor session (#3662)',
        () async {
          await fakeSessionRepo.save(
            'scheduled-link',
            Session(
              id: 'scheduled-link',
              studentId: 'student-1',
              subjectId: 'math',
              topicId: 'topic-1',
              type: SessionType.tutoring,
              startTime: DateTime.now(),
              plannedDurationMinutes: 45,
            ),
          );

          final manager = (await tutorService.startLesson(
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            topicTitle: 'Algebra',
            scheduledSessionId: 'scheduled-link',
            localeName: 'en',
          )).data!;

          final booked = (await fakeSessionRepo.get('scheduled-link')).data!;
          expect(booked.status, SessionStatus.inProgress);
          expect(booked.tutorSessionId, manager.sessionId);
        },
      );

      test('updates session with lesson plan after generation', () async {
        await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        );

        final sessions = tutorSessionRepo._sessions;
        expect(sessions.length, greaterThanOrEqualTo(2));
        final updated = sessions.last;
        expect(updated.lessonPlanJson, contains('goals'));
      });

      test('returns failure when LLM chat fails', () async {
        llmService.setThrowOnChat();
        final result = await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, isNotNull);
      });

      test('rolls back session to cancelled and returns failure when LLM chat fails', () async {
        llmService.setThrowOnChat();
        final result = await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 30,
          localeName: 'en',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, isNotNull);
        // A failed lesson start must roll back: the last persisted
        // tutor session state is cancelled, not left inProgress.
        expect(
          tutorSessionRepo._sessions.last.status,
          equals(SessionStatus.cancelled),
        );
      });

      test('rolls back and returns failure when lesson persistence fails', () async {
        final failingService = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: FakeFailingLessonRepository(),
          planOrchestrator: FakePlanAdherenceOrchestrator(),
        );

        final result = await failingService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 30,
          localeName: 'en',
        );
        expect(result.isFailure, isTrue);
        expect(result.error, contains('lesson box unavailable'));
        // A failed lesson write must not be masked as success: the
        // session is rolled back to cancelled, not left inProgress,
        // and no lesson/manager is adopted.
        expect(
          tutorSessionRepo._sessions.last.status,
          equals(SessionStatus.cancelled),
        );
        expect(failingService.currentManager, isNull);
      });

      test('fails the start when the initial session save keeps failing (#4077)', () async {
        final flakyRepo = FlakyTutorSessionRepository(failuresRemaining: 2);
        final flakyDatabase = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: fakeQuestionRepo,
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: fakeSessionRepo,
          subjectRepository: SubjectRepository(),
          conversationRepository: conversationRepo,
          tutorSessionRepository: flakyRepo,
        );
        final service = TutorService(
          database: flakyDatabase,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
        );
        await fakeSessionRepo.save(
          'scheduled-1',
          Session(
            id: 'scheduled-1',
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            type: SessionType.tutoring,
            startTime: DateTime.now(),
            completed: false,
          ),
        );

        final result = await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 30,
          scheduledSessionId: 'scheduled-1',
          localeName: 'en',
        );

        expect(result.isFailure, isTrue);
        expect(result.error, isNotNull);
        expect(service.currentManager, isNull);
        // One retry, then fail closed: no in-progress row was persisted and
        // no manager was adopted.
        expect(flakyRepo.attempts, hasLength(2));
        expect(flakyRepo.persisted, isEmpty);
        expect(
          (await flakyRepo.getActiveSessions('student-1')).data,
          isEmpty,
        );
        // The scheduled-session flip only runs after the durable row exists:
        // the seeded planned session is the only write it ever saw.
        expect(fakeSessionRepo.savedSessions, hasLength(1));
        final scheduled = await fakeSessionRepo.get('scheduled-1');
        expect(scheduled.data!.status, equals(SessionStatus.planned));
      });

      test('starts the lesson when the retried initial session save succeeds (#4077)', () async {
        final flakyRepo = FlakyTutorSessionRepository(failuresRemaining: 1);
        final flakyDatabase = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: fakeQuestionRepo,
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: fakeSessionRepo,
          subjectRepository: SubjectRepository(),
          conversationRepository: conversationRepo,
          tutorSessionRepository: flakyRepo,
        );
        final service = TutorService(
          database: flakyDatabase,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
        );

        final result = await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 30,
          localeName: 'en',
        );

        expect(result.isSuccess, isTrue);
        expect(service.currentManager, isNotNull);
        // The retry re-saves the same session id and the first persisted row
        // is the bare initial save (no lesson plan yet) - proving the start
        // came from the retry, not from a later write.
        expect(flakyRepo.attempts[0].id, equals(flakyRepo.attempts[1].id));
        expect(flakyRepo.persisted.first.status,
            equals(SessionStatus.inProgress));
        // The retried row is the bare initial save, not the later plan save.
        expect(flakyRepo.persisted.first.lessonPlanJson, isNot(contains('goals')));
      });

      test('injects mastery context when student has weak topics and history',
          () async {
        masteryService.weakTopicsToReturn = [
          MasteryState(
            studentId: 'student-1',
            topicId: 'weak_topic_id',
            accuracy: 0.4,
            totalAttempts: 6,
            lastAttempt: DateTime(2024, 1, 2),
            lastUpdated: DateTime(2024, 1, 2),
            weakSubtopics: ['decimals'],
            subjectId: 'math',
          ),
        ];
        tutorSessionRepo._sessions.add(
          TutorSession(
            id: 'prev-1',
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            topicTitle: 'Previous Lesson',
            status: SessionStatus.completed,
            startTime: DateTime(2024, 1, 1),
            endTime: DateTime(2024, 1, 1, 0, 45),
            questionsAsked: 4,
            questionsCorrect: 1,
          ),
        );

        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 45,
          localeName: 'en',
        )).data!;

        expect(manager.masteryContext, isNotNull);
        expect(manager.masteryContext!, contains('weak areas to watch'));
        expect(manager.masteryContext!, contains('weak_topic_id'));
        expect(manager.masteryContext!, contains('Recent lesson history'));
        expect(manager.masteryContext!, contains('Previous Lesson'));
      });

      test('does not set masteryContext when student has no mastery data',
          () async {
        // Fresh student: empty weak topics, no history. Lesson must still start.
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 45,
          localeName: 'en',
        )).data!;

        expect(manager.masteryContext, isNull);
      });

      group('context read failures are logged, not masked (#1747)', () {
        TutorService serviceWithPlanner(FakePlannerService planner) {
          return TutorService(
            database: database,
            llmService: llmService,
            masteryService: masteryService,
            spacedRepetitionService: FakeSpacedRepetitionService(),
            modelId: 'test-model',
            exerciseEvaluator: exerciseEvaluator,
            conversationRepository: conversationRepo,
            planOrchestrator: FakePlanAdherenceOrchestrator(),
            plannerService: planner,
          );
        }

        Future<({List<String> logs, dynamic manager})> startCapturingLogs(
          TutorService service,
        ) async {
          final logs = <String>[];
          final originalDebugPrint = debugPrint;
          debugPrint = (String? message, {int? wrapWidth}) {
            if (message != null) logs.add(message);
          };
          try {
            final manager = (await service.startLesson(
              studentId: 'student-1',
              subjectId: 'math',
              topicId: 'topic-1',
              topicTitle: 'Algebra',
              durationMinutes: 45,
              localeName: 'en',
            )).data;
            return (logs: logs, manager: manager);
          } finally {
            debugPrint = originalDebugPrint;
          }
        }

        test('failing getWeakTopics read is logged and degrades to no context',
            () async {
          masteryService.shouldFailWeakTopics = true;
          final result = await startCapturingLogs(
            serviceWithPlanner(FakePlannerService()),
          );
          expect(
            result.logs.join('\n'),
            contains('Failed to load weak topics for mastery context'),
          );
          expect(result.manager.masteryContext, isNull);
        });

        test('failing lesson history read is logged', () async {
          tutorSessionRepo.shouldFailGetStudentSessions = true;
          final result = await startCapturingLogs(
            serviceWithPlanner(FakePlannerService()),
          );
          final joined = result.logs.join('\n');
          expect(
            joined,
            contains('Failed to load lesson history for mastery context'),
          );
          expect(result.manager.masteryContext, isNull);
        });

        test('failing loadExistingPlan is logged and syllabi degrade to empty',
            () async {
          final planner = FakePlannerService()..shouldFailLoadExistingPlan = true;
          final result = await startCapturingLogs(serviceWithPlanner(planner));
          expect(
            result.logs.join('\n'),
            contains('Failed to load existing plan for syllabus switching'),
          );
          expect(result.manager.availableSyllabi, isEmpty);
        });

        test('success with empty data produces no context and no failure log',
            () async {
          final result = await startCapturingLogs(tutorService);
          final joined = result.logs.join('\n');
          expect(joined, isNot(contains('Failed to load weak topics')));
          expect(joined, isNot(contains('Failed to load lesson history')));
          expect(result.manager.masteryContext, isNull);
        });
      });

      test('forwards planner syllabus goals to ConversationManager', () async {
        // Solidification for teaching-syllabus-context: TutorService.startLesson
        // must fetch the student's SyllabusGoal[] from PlannerService and pass
        // them as availableSyllabi so SyllabusSwitchParser receives a non-empty
        // title list (agent_must_read.md §100: "Student can dynamically switch
        // syllabi"). Previously the argument was omitted and defaulted to [].
        final plan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime(2024, 1, 1),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 0,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0.0,
            focusAreas: [],
          ),
          recommendations: [],
          metadata: {
            'syllabus_goals': [
              SyllabusGoal(subjectId: 'chem', subjectTitle: 'Chemistry').toJson(),
              SyllabusGoal(subjectId: 'phys', subjectTitle: 'Physics').toJson(),
            ],
          },
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          plannerService: FakePlannerService(plan),
        );

        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'chem',
          topicId: 'topic-1',
          topicTitle: 'Atoms',
          durationMinutes: 45,
          localeName: 'en',
        )).data!;

        // availableSyllabi is exactly the list the parser reads as
        // availableTitles (conversation_manager.dart:208). Non-empty here
        // means the previously-dead switch path is now reachable.
        expect(manager.availableSyllabi, isNotEmpty);
        expect(
          manager.availableSyllabi.map((g) => g.subjectTitle),
          containsAll(['Chemistry', 'Physics']),
        );
        expect(
          manager.availableSyllabi
              .firstWhere((g) => g.subjectTitle == 'Physics')
              .subjectId,
          equals('phys'),
        );
      });

      test('switches syllabus mid-lesson when planner provides goals', () async {
        // End-to-end solidification: with syllabi forwarded by TutorService,
        // a student syllabus-switch utterance is recognised by the parser and
        // the manager re-scopes — the behaviour that was dead when the title
        // list was always const [].
        final plan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime(2024, 1, 1),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 0,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0.0,
            focusAreas: [],
          ),
          recommendations: [],
          metadata: {
            'syllabus_goals': [
              SyllabusGoal(subjectId: 'chem', subjectTitle: 'Chemistry').toJson(),
              SyllabusGoal(subjectId: 'phys', subjectTitle: 'Physics').toJson(),
            ],
          },
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          plannerService: FakePlannerService(plan),
        );

        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'chem',
          topicId: 'topic-1',
          topicTitle: 'Atoms',
          durationMinutes: 45,
          localeName: 'en',
        )).data!;

        final responses = <String>[];
        await for (final chunk in manager.sendMessage('/syllabus Physics')) {
          responses.add(chunk);
        }
        expect(responses.join(), contains('Physics'));
        expect(manager.currentSyllabusId, equals('phys'));
        expect(manager.currentSyllabusTitle, equals('Physics'));
      });
    });

    group('cancelActiveSession', () {
      test(
        'cancels the active session and restores the scheduled session to '
        'planned (#1449)',
        () async {
          await fakeSessionRepo.save(
            'scheduled-1',
            Session(
              id: 'scheduled-1',
              studentId: 'student-1',
              subjectId: 'math',
              topicId: 'topic-1',
              type: SessionType.tutoring,
              startTime: DateTime.now(),
              completed: false,
            ),
          );
          final manager = (await tutorService.startLesson(
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            topicTitle: 'Algebra',
            scheduledSessionId: 'scheduled-1',
            localeName: 'en',
          )).data!;

          await tutorService.cancelActiveSession(sessionId: manager.sessionId);

          expect(tutorService.currentManager, isNull);
          final tutorSaves = tutorSessionRepo.savedSessions
              .where((s) => s.id == manager.sessionId)
              .toList();
          expect(tutorSaves, isNotEmpty);
          expect(tutorSaves.last.status, SessionStatus.cancelled);
          expect(
            fakeSessionRepo.savedSessions
                .where((s) => s.id == 'scheduled-1')
                .last
                .status,
            SessionStatus.planned,
          );
        },
      );

      test(
        'does not cancel a newer lesson when scoped to a stale session id '
        '(#1449)',
        () async {
          final first = (await tutorService.startLesson(
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            topicTitle: 'Algebra',
            durationMinutes: 45,
            localeName: 'en',
          )).data!;
          // Session ids are timestamp-based; keep the two starts apart.
          await Future<void>.delayed(const Duration(milliseconds: 2));
          final second = (await tutorService.startLesson(
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            topicTitle: 'Algebra',
            durationMinutes: 45,
            localeName: 'en',
          )).data!;

          // A late cancel from the abandoned first start must not touch the
          // lesson that replaced it.
          await tutorService.cancelActiveSession(
            sessionId: first.sessionId,
          );

          expect(tutorService.currentManager, same(second));
          final secondSaves = tutorSessionRepo.savedSessions
              .where((s) => s.id == second.sessionId)
              .toList();
          expect(secondSaves, isNotEmpty);
          expect(
            secondSaves.every((s) => s.status != SessionStatus.cancelled),
            isTrue,
          );
        },
      );
    });

    group('startLesson with pre-generated lesson', () {
      /// A pre-generated lesson with multiple block types, persisted by the
      /// planner / PreGenerateLessonTool ahead of the scheduled time.
      Lesson buildPreGeneratedLesson() {
        const lessonId = 'pregen-lesson-1';
        return Lesson(
          id: lessonId,
          subjectId: 'math',
          title: 'Algebra',
          topicId: 'topic-1',
          blocks: [
            LessonBlock(
              id: 'b1',
              subjectId: 'math',
              lessonId: lessonId,
              type: LessonBlockType.slide,
              content: 'Pre-built slide: atoms',
              order: 0,
            ),
            LessonBlock(
              id: 'b2',
              subjectId: 'math',
              lessonId: lessonId,
              type: LessonBlockType.exercise,
              content: 'Pre-built exercise: solve',
              answerKey: 'x = 2',
              order: 1,
            ),
            LessonBlock(
              id: 'b3',
              subjectId: 'math',
              lessonId: lessonId,
              type: LessonBlockType.summary,
              content: 'Pre-built recap: key points',
              order: 2,
            ),
          ],
          difficulty: 3,
          generatedBy: GeneratedBy.ai,
          createdAt: DateTime.now(),
          validationStatus: ValidationStatus.pending,
        );
      }

      TutorService serviceWithFakeRepo(FakeLessonRepository fakeLessonRepo) {
        return TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
        );
      }

      test('reuses pre-generated lesson blocks and skips live LLM plan generation',
          () async {
        final fakeLessonRepo = FakeLessonRepository();
        final preLesson = buildPreGeneratedLesson();
        await fakeLessonRepo.create(preLesson);

        // Scheduled session carries the pre-generated lesson, marked ready.
        fakeSessionRepo.save(
          'scheduled-session-1',
          Session(
            id: 'scheduled-session-1',
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            type: SessionType.tutoring,
            startTime: DateTime.now().subtract(const Duration(hours: 1)),
            completed: false,
            lessonReady: true,
            lessonIds: [preLesson.id],
            tutorMetadata: TutorMetadata(topicTitle: 'Algebra'),
          ),
        );

        final service = serviceWithFakeRepo(fakeLessonRepo);

        final callsBefore = llmService.chatCalls;
        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 45,
          scheduledSessionId: 'scheduled-session-1',
          localeName: 'en',
        )).data!;

        // The pre-generated lesson's blocks are adopted verbatim (same ids),
        // not re-generated blocks with fresh uuids.
        expect(service.currentLessonBlocks, isNotNull);
        expect(service.currentLessonBlocks!.length, equals(3));
        expect(
          service.currentLessonBlocks!.map((b) => b.id),
          containsAll(['b1', 'b2', 'b3']),
        );
        expect(
          service.currentLessonBlocks!.map((b) => b.content),
          containsAll([
            'Pre-built slide: atoms',
            'Pre-built exercise: solve',
            'Pre-built recap: key points',
          ]),
        );

        // Vision Next-Term section 4.3: the pre-built blocks are serialised into
        // a "Current lesson plan" context on the manager so they reach the tutor
        // LLM prompt -- the prep tokens spent off-period are not wasted and a
        // student asking "show me the example from my lesson" gets the pre-built
        // artefact, not a fresh hallucination.
        expect(manager.lessonPlanContext, isNotNull);
        expect(manager.lessonPlanContext, contains('Current lesson plan'));
        expect(manager.lessonPlanContext, contains('Type: slide'));
        expect(manager.lessonPlanContext, contains('Type: exercise'));
        expect(manager.lessonPlanContext, contains('Type: summary'));
        expect(manager.lessonPlanContext, contains('Pre-built slide: atoms'));
        expect(manager.lessonPlanContext, contains('Pre-built exercise: solve'));

        // The live plan-generation LLM call was skipped: no LessonPlan is set
        // on the manager and the fake LLM chat was not invoked for it
        // (Vision Next-Term section 4.3 prep-vs-live token economy).
        expect(manager.lessonPlan, isNull);
        expect(llmService.chatCalls - callsBefore, equals(0));
        expect(service.currentManager, same(manager));
      });

      test('exposes the active lesson id and clears it after endLesson',
          () async {
        final fakeLessonRepo = FakeLessonRepository();
        final preLesson = buildPreGeneratedLesson();
        await fakeLessonRepo.create(preLesson);

        await fakeSessionRepo.save(
          'scheduled-session-lesson-id',
          Session(
            id: 'scheduled-session-lesson-id',
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            type: SessionType.tutoring,
            startTime: DateTime.now().subtract(const Duration(hours: 1)),
            completed: false,
            lessonReady: true,
            lessonIds: [preLesson.id],
            tutorMetadata: TutorMetadata(topicTitle: 'Algebra'),
          ),
        );

        final service = serviceWithFakeRepo(fakeLessonRepo);
        await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 45,
          scheduledSessionId: 'scheduled-session-lesson-id',
          localeName: 'en',
        );

        // The summary dialog needs this id after endLesson, which resets the
        // active lesson (#2446).
        expect(service.currentLessonId, 'pregen-lesson-1');

        await service.endLesson();

        expect(service.currentLessonId, isNull);
      });

      test('falls back to live generation when lessonReady is false', () async {
        final fakeLessonRepo = FakeLessonRepository();
        final preLesson = buildPreGeneratedLesson();
        await fakeLessonRepo.create(preLesson);

        // Scheduled session is NOT lesson-ready → must generate live.
        fakeSessionRepo.save(
          'scheduled-session-not-ready',
          Session(
            id: 'scheduled-session-not-ready',
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            type: SessionType.tutoring,
            startTime: DateTime.now().subtract(const Duration(hours: 1)),
            completed: false,
            lessonReady: false,
            lessonIds: [],
            tutorMetadata: TutorMetadata(topicTitle: 'Algebra'),
          ),
        );

        final service = serviceWithFakeRepo(fakeLessonRepo);
        final callsBefore = llmService.chatCalls;
        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 45,
          scheduledSessionId: 'scheduled-session-not-ready',
          localeName: 'en',
        )).data!;

        // Live path generated a plan via the LLM.
        expect(manager.lessonPlan, isNotNull);
        expect(llmService.chatCalls - callsBefore, greaterThan(0));
        // Even on the live path the adopted blocks are serialised into the
        // tutor prompt context (Vision Next-Term section 4.3).
        expect(manager.lessonPlanContext, isNotNull);
        expect(manager.lessonPlanContext, contains('Current lesson plan'));
        // The adopted blocks come from the freshly-generated live lesson
        // (new uuid ids), not the pre-generated lesson's original 'b1..' blocks.
        expect(
          service.currentLessonBlocks!.any((b) => b.id == 'b1'),
          isFalse,
        );
      });

      test('falls back to live generation when pre-generated lesson is missing',
          () async {
        final fakeLessonRepo = FakeLessonRepository();

        // Scheduled session is ready but references a lesson id that was
        // never persisted (e.g. cleared between prep and start). Must not
        // crash — gracefully fall back to live generation.
        fakeSessionRepo.save(
          'scheduled-session-missing',
          Session(
            id: 'scheduled-session-missing',
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            type: SessionType.tutoring,
            startTime: DateTime.now().subtract(const Duration(hours: 1)),
            completed: false,
            lessonReady: true,
            lessonIds: ['does-not-exist'],
            tutorMetadata: TutorMetadata(topicTitle: 'Algebra'),
          ),
        );

        final service = serviceWithFakeRepo(fakeLessonRepo);
        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 45,
          scheduledSessionId: 'scheduled-session-missing',
          localeName: 'en',
        )).data!;

        expect(manager.lessonPlan, isNotNull);
        expect(service.currentLessonBlocks, isNotNull);
        expect(service.currentLessonBlocks, isNotEmpty);
      });

      test('fails the prep instead of regenerating when the lesson box cannot open',
          () async {
        final fakeLessonRepo = FakeLessonRepository()..failInit = true;

        // A ready scheduled session whose lesson repository cannot even be
        // opened: silently falling back to live generation would pay for a
        // lesson the persisted prep was supposed to avoid.
        await fakeSessionRepo.save(
          'scheduled-session-broken-box',
          Session(
            id: 'scheduled-session-broken-box',
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            type: SessionType.tutoring,
            startTime: DateTime.now().subtract(const Duration(hours: 1)),
            completed: false,
            lessonReady: true,
            lessonIds: ['pregen-lesson-1'],
            tutorMetadata: TutorMetadata(topicTitle: 'Algebra'),
          ),
        );

        final service = serviceWithFakeRepo(fakeLessonRepo);
        final result = await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 45,
          scheduledSessionId: 'scheduled-session-broken-box',
          localeName: 'en',
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('lesson box unavailable'));
        // No live lesson was generated or persisted behind the failure.
        expect(fakeLessonRepo.createdLessons, isEmpty);
      });
    });

    // #1853: starting the tutor from a lesson detail screen must reuse the
    // opened lesson (never create a duplicate), so the recap endLesson stores
    // is keyed to the id the detail screen reads back.
    group('startLesson with opened lesson (#1853)', () {
      Lesson buildOpenedLesson({String id = 'opened-lesson-1'}) {
        return Lesson(
          id: id,
          subjectId: 'math',
          title: 'Algebra',
          topicId: 'topic-1',
          blocks: [
            LessonBlock(
              id: 'ob1',
              subjectId: 'math',
              lessonId: id,
              type: LessonBlockType.text,
              content: 'Opened lesson content',
              order: 0,
            ),
            LessonBlock(
              id: 'ob2',
              subjectId: 'math',
              lessonId: id,
              type: LessonBlockType.exercise,
              content: 'Opened lesson exercise',
              answerKey: 'x = 2',
              order: 1,
            ),
          ],
          difficulty: 3,
          generatedBy: GeneratedBy.manual,
          createdAt: DateTime.now(),
        );
      }

      TutorService serviceWithFakeRepo(
        FakeLessonRepository fakeLessonRepo, {
        LessonRecapService? recapService,
      }) {
        return TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          lessonRecapService: recapService,
        );
      }

      test('reuses the opened lesson and creates no duplicate', () async {
        final fakeLessonRepo = FakeLessonRepository();
        final opened = buildOpenedLesson();
        await fakeLessonRepo.create(opened);
        final service = serviceWithFakeRepo(fakeLessonRepo);

        final callsBefore = llmService.chatCalls;
        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          openedLessonId: opened.id,
          localeName: 'en',
        )).data!;

        expect(service.currentLessonBlocks, isNotNull);
        expect(
          service.currentLessonBlocks!.map((b) => b.id),
          orderedEquals(['ob1', 'ob2']),
        );
        expect(manager.lessonPlan, isNull);
        expect(llmService.chatCalls - callsBefore, equals(0));
        // Only the lesson that already existed: no duplicate row created.
        expect(fakeLessonRepo.createdLessons, hasLength(1));
      });

      test('falls back to live generation when the opened lesson is missing',
          () async {
        final fakeLessonRepo = FakeLessonRepository();
        final service = serviceWithFakeRepo(fakeLessonRepo);

        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          openedLessonId: 'does-not-exist',
          localeName: 'en',
        )).data!;

        expect(manager.lessonPlan, isNotNull);
        expect(service.currentLessonBlocks, isNotNull);
        expect(service.currentLessonBlocks, isNotEmpty);
      });

      test('endLesson stores the recap under the opened lesson id', () async {
        final fakeLessonRepo = FakeLessonRepository();
        final opened = buildOpenedLesson();
        await fakeLessonRepo.create(opened);
        final recapRepo = CapturingLessonRecapRepository();
        final service = serviceWithFakeRepo(
          fakeLessonRepo,
          recapService: LessonRecapService(
            llmService: llmService,
            modelId: 'test-model',
            repository: recapRepo,
            localeName: 'en',
          ),
        );

        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          openedLessonId: opened.id,
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        final result = await service.endLesson();

        expect(result.isSuccess, isTrue);
        expect(recapRepo.saved, hasLength(1));
        expect(recapRepo.saved.single.lessonId, opened.id);
      });
    });

    group('endLesson', () {
      test('does nothing when no active lesson', () async {
        await tutorService.endLesson();
        expect(tutorService.currentManager, isNull);
      });

      test('saves messages to conversation repository', () async {
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        await tutorService.endLesson();

        expect(conversationRepo._messages.length, equals(2));
      });

      test('saves final session to repository', () async {
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        await tutorService.endLesson();

        final completedSessions = tutorSessionRepo._sessions
            .where((s) => s.status == SessionStatus.completed);
        expect(completedSessions.isNotEmpty, isTrue);
      });

      test('records no mastery for a session without graded exercises', () async {
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();
        manager.recordCorrectAnswer();
        manager.recordCorrectAnswer();
        manager.recordIncorrectAnswer();

        await tutorService.endLesson();

        // 2 of 3 is an accuracy, not a verdict (AGENTS.md, #3589).
        expect(masteryService.recordedAttempts, isEmpty);
      });

      test('unregisters the token-usage listener when the lesson ends (#2182)',
          () async {
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        final tokensBefore = manager.totalTokensUsed;
        llmService.dispatchTokenUsage(
          10,
          5,
          'test-model',
          sessionId: manager.sessionId,
        );
        expect(manager.totalTokensUsed, equals(tokensBefore + 15));

        await tutorService.endLesson();

        // The ended lesson's manager no longer listens on the shared service.
        llmService.dispatchTokenUsage(
          100,
          100,
          'test-model',
          sessionId: manager.sessionId,
        );
        expect(manager.totalTokensUsed, equals(tokensBefore + 15));
      });

      test(
          'overlapping end calls persist and record the lesson exactly once '
          '(#643)', () async {
        final gatedRepo = GatedTutorSessionRepository();
        final recapRepo = CapturingLessonRecapRepository();
        final service = TutorService(
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: fakeQuestionRepo,
            attemptRepository: AttemptRepository(),
            lessonRepository: LessonRepository(),
            sessionRepository: fakeSessionRepo,
            subjectRepository: SubjectRepository(),
            conversationRepository: conversationRepo,
            tutorSessionRepository: gatedRepo,
          ),
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: masteryRecorder,
          learningAnalytics: learningAnalytics,
          lessonRecapService: LessonRecapService(
            llmService: llmService,
            modelId: 'test-model',
            repository: recapRepo,
            localeName: 'en',
          ),
        );

        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();
        manager.transitionToExercise();
        await manager.sendMessage('2x = 4').toList();
        manager.transitionToExercise();
        await manager.sendMessage('x = 3').toList();
        expect(manager.evaluatedExercises, hasLength(2));
        final questionsBefore = fakeQuestionRepo.createdQuestions.length;

        // Hold the final session save open so the second end call enters
        // while the first one is still persisting.
        gatedRepo.gate = Completer<void>();
        final first = service.endLesson();
        final second = service.endLesson();

        // The second call shares the first run instead of re-entering it.
        expect(gatedRepo.completedSaveCalls, 1);
        expect(identical(first, second), isTrue);

        gatedRepo.gate!.complete();
        final results = await Future.wait([first, second]);

        expect(results.every((result) => result.isSuccess), isTrue);
        expect(gatedRepo.completedSaveCalls, 1);
        // One bank question and one mastery attempt per exercise, not two.
        expect(fakeQuestionRepo.createdQuestions.length, questionsBefore + 2);
        expect(masteryRecorder.recordedAttempts, hasLength(2));
        // One recap for the lesson.
        expect(recapRepo.saved, hasLength(1));
        expect(service.currentManager, isNull);
      });

      test(
          'priority review preserves future nextReview and marks only due questions',
          () async {
        final questionStore = InMemoryPriorityQuestionRepository();
        final service = TutorService(
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: questionStore,
            attemptRepository: AttemptRepository(),
            lessonRepository: LessonRepository(),
            sessionRepository: fakeSessionRepo,
            subjectRepository: SubjectRepository(),
            conversationRepository: conversationRepo,
            tutorSessionRepository: tutorSessionRepo,
          ),
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService:
              StoreBackedSpacedRepetitionService(questionStore.store),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: FakeMasteryRecorder(),
          learningAnalytics: learningAnalytics,
        );

        final now = DateTime.now();
        final futureReview = now.add(const Duration(days: 30));
        questionStore.store['future-q'] = Question(
          id: 'future-q',
          text: 'Scheduled weeks out',
          type: QuestionType.typedAnswer,
          subjectId: 'math',
          topicId: 'topic-1',
          createdAt: now,
          updatedAt: now,
          nextReview: futureReview,
        );
        questionStore.store['due-q'] = Question(
          id: 'due-q',
          text: 'Long overdue',
          type: QuestionType.typedAnswer,
          subjectId: 'math',
          topicId: 'topic-1',
          createdAt: now,
          updatedAt: now,
          nextReview: now.subtract(const Duration(days: 2)),
        );

        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        await service.endLesson();

        // A question scheduled weeks out keeps its SM-2 schedule untouched.
        expect(
          questionStore.store['future-q']!.nextReview,
          equals(futureReview),
        );
        // Only the actually-due question is pulled back for priority review.
        expect(
          questionStore.store['due-q']!.nextReview!.isBefore(now),
          isTrue,
        );
      });

      test(
          'priority review marks missed lesson exercises but preserves correct ones',
          () async {
        final questionStore = InMemoryPriorityQuestionRepository();
        final recorder = Sm2LikeMasteryRecorder(questionStore.store);
        final service = TutorService(
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: questionStore,
            attemptRepository: AttemptRepository(),
            lessonRepository: LessonRepository(),
            sessionRepository: fakeSessionRepo,
            subjectRepository: SubjectRepository(),
            conversationRepository: conversationRepo,
            tutorSessionRepository: tutorSessionRepo,
          ),
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService:
              StoreBackedSpacedRepetitionService(questionStore.store),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: recorder,
          learningAnalytics: learningAnalytics,
        );

        exerciseEvaluator.score = 0.9;
        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();
        manager.transitionToExercise();
        await manager.sendMessage('2x = 4').toList();
        exerciseEvaluator.score = 0.2;
        manager.transitionToExercise();
        await manager.sendMessage('x = 3').toList();

        expect(manager.evaluatedExercises, hasLength(2));

        await service.endLesson();

        final attempts = recorder.recordedAttempts;
        expect(attempts, hasLength(2));
        final missedId =
            attempts.firstWhere((a) => !a.isCorrect).questionId;
        final correctId = attempts.firstWhere((a) => a.isCorrect).questionId;
        // The missed exercise is pulled back for priority review even though
        // the SM-2 engine rescheduled it a day out.
        expect(
          questionStore.store[missedId]!.nextReview!
              .isBefore(DateTime.now()),
          isTrue,
        );
        // The correctly answered exercise keeps its fresh SM-2 schedule.
        expect(
          questionStore.store[correctId]!.nextReview!
              .isAfter(DateTime.now()),
          isTrue,
        );
      });

      test(
          'records one attempt per lesson exercise instead of one aggregate',
          () async {
        exerciseEvaluator.score = 0.9;
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();
        final questionsBefore = fakeQuestionRepo.createdQuestions.length;

        manager.transitionToExercise();
        await manager.sendMessage('2x = 4').toList();
        exerciseEvaluator.score = 0.2;
        manager.transitionToExercise();
        await manager.sendMessage('x = 3').toList();

        expect(manager.evaluatedExercises, hasLength(2));

        await tutorService.endLesson();

        // Both in-class answers persist as real questions, not just the last.
        expect(fakeQuestionRepo.createdQuestions.length, questionsBefore + 2);
        // Both answers record real attempts through the shared recorder.
        expect(masteryRecorder.recordedAttempts, hasLength(2));
        final attempts = masteryRecorder.recordedAttempts;
        expect(attempts[0].isCorrect, isTrue);
        expect(attempts[0].userAnswer, equals('2x = 4'));
        // The first answer had no posed question before it, so its interval
        // is unmeasured (0); the second is measured from the captured
        // question and must be a real duration.
        expect(attempts[0].timeSpentMs, equals(0));
        expect(attempts[1].isCorrect, isFalse);
        expect(attempts[1].timeSpentMs, greaterThan(0));
        expect(attempts[1].userAnswer, equals('x = 3'));
        // The synthetic `tutor_<sessionId>` mastery record must not be written
        // when per-exercise attempts exist: it pointed at a question that does
        // not exist in the bank.
        expect(
          masteryService.recordedAttempts.where(
            (attempt) =>
                (attempt['questionId'] as String).startsWith('tutor_'),
          ),
          isEmpty,
        );
      });

      test('records measured exercise intervals, not equal class-time shares',
          () async {
        final clock = MutableClock(DateTime.now());
        final timedService = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: masteryRecorder,
          learningAnalytics: learningAnalytics,
          clock: clock,
        );
        exerciseEvaluator.score = 0.9;
        final manager = (await timedService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        manager.transitionToExercise();
        await manager.sendMessage('first answer').toList();
        clock.advance(const Duration(minutes: 2));
        await manager.sendMessage('second answer').toList();
        clock.advance(const Duration(minutes: 9));
        await manager.sendMessage('third answer').toList();

        await timedService.endLesson();

        final attempts = masteryRecorder.recordedAttempts;
        expect(attempts, hasLength(3));
        // Nothing was posed before the first answer: unmeasured is recorded
        // as an explicit 0, never as a guessed share of the class hour.
        expect(attempts[0].timeSpentMs, equals(0));
        expect(attempts[1].timeSpentMs, equals(120000));
        expect(attempts[2].timeSpentMs, equals(540000));
      });

      test('records confidence independently of the correctness score',
          () async {
        exerciseEvaluator.score = 1.0;
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();
        manager.transitionToExercise();
        await manager.sendMessage('perfect answer').toList();
        exerciseEvaluator.score = 0.0;
        await manager.sendMessage('wrong answer').toList();

        await tutorService.endLesson();

        final attempts = masteryRecorder.recordedAttempts;
        expect(attempts, hasLength(2));
        expect(attempts[0].isCorrect, isTrue);
        expect(attempts[1].isCorrect, isFalse);
        // Teaching collects no per-attempt self-report: confidence is a
        // missing observation for both, never `score * 5` (old code: 5 for
        // the correct answer, 1 for the wrong one).
        expect(attempts[0].confidence, equals(0));
        expect(attempts[1].confidence, equals(0));
      });


      test(
          'flushes answers evicted by the history cap so all 61 reach '
          'attempts (#2572)', () async {
        exerciseEvaluator.score = 0.9;
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();
        final questionsBefore = fakeQuestionRepo.createdQuestions.length;

        for (var i = 0; i < 61; i++) {
          manager.transitionToExercise();
          await manager.sendMessage('answer $i').toList();
        }

        // The in-memory buffer stays bounded...
        expect(manager.evaluatedExercises, hasLength(60));

        await tutorService.endLesson();

        // ...but no answer was lost before the write-through: the one evicted
        // mid-lesson was flushed then, the other 60 at lesson end.
        expect(fakeQuestionRepo.createdQuestions.length, questionsBefore + 61);
        expect(masteryRecorder.recordedAttempts, hasLength(61));
        expect(
          masteryRecorder.recordedAttempts.map((a) => a.userAnswer).toSet(),
          hasLength(61),
        );
      });

      test(
          'keeps an evicted answer buffered when its attempt write fails '
          '(#2572)', () async {
        exerciseEvaluator.score = 0.9;
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        masteryRecorder.shouldFailRecordAttempt = true;
        for (var i = 0; i < 61; i++) {
          manager.transitionToExercise();
          await manager.sendMessage('answer $i').toList();
        }

        // A failed write is never trimmed: the cap holds 60 plus the evicted
        // answer, still first in line for a retry.
        expect(masteryRecorder.recordedAttempts, isEmpty);
        expect(manager.evaluatedExercises, hasLength(61));
        expect(
          manager.evaluatedExercises.first.studentAnswer,
          equals('answer 0'),
        );

        // Once the recorder recovers, the retry persists both pending entries.
        masteryRecorder.shouldFailRecordAttempt = false;
        manager.transitionToExercise();
        await manager.sendMessage('answer 61').toList();

        expect(manager.evaluatedExercises, hasLength(60));
        expect(masteryRecorder.recordedAttempts, hasLength(2));
      });

      test('persists tutor exercise with default difficulty independent of eval score', () async {
        // Perfect answer: the old bug stored difficulty 5 (hardest).
        exerciseEvaluator.score = 1.0;
        var manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        manager.transitionToExercise();
        await manager.sendMessage('Solve: x + 1 = 2').toList();
        await tutorService.endLesson();

        // Struggling answer: the old bug stored difficulty 1 (easiest).
        exerciseEvaluator.score = 0.0;
        manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        manager.transitionToExercise();
        await manager.sendMessage('Solve: x + 2 = 3').toList();
        await tutorService.endLesson();

        expect(fakeQuestionRepo.createdQuestions.length, equals(2));
        for (final question in fakeQuestionRepo.createdQuestions) {
          expect(question.model, isNotEmpty);
          // Difficulty is a property of the question itself, not of the
          // student's performance, so it must not vary with the eval score.
          expect(question.difficulty, equals(3));
        }
      });

      test('records learning-method effectiveness for a lesson with exercises',
          () async {
        exerciseEvaluator.score = 0.8;
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        manager.transitionToExercise();
        await manager.sendMessage('2x = 4').toList();

        await tutorService.endLesson();

        expect(learningAnalytics.blockEngagements, hasLength(1));
        final engagement = learningAnalytics.blockEngagements.single;
        expect(engagement['studentId'], equals('student-1'));
        // No slide deck was opened, so the session is attributed to text.
        expect(engagement['blockType'], equals('text'));
        expect(engagement['quizScore'], closeTo(0.8, 0.0001));

        expect(learningAnalytics.visualPreferences, hasLength(1));
        final visual = learningAnalytics.visualPreferences.single;
        expect(visual['usedSlides'], isFalse);
        expect(visual['quizScore'], closeTo(0.8, 0.0001));
      });

      test('attributes a slides lesson to the visual modality', () async {
        exerciseEvaluator.score = 0.9;
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        manager.markSlidesUsed();
        manager.transitionToExercise();
        await manager.sendMessage('2x = 4').toList();

        await tutorService.endLesson();

        expect(learningAnalytics.blockEngagements, hasLength(1));
        expect(learningAnalytics.blockEngagements.single['blockType'],
            equals('visual'));
        expect(learningAnalytics.visualPreferences.single['usedSlides'],
            isTrue);
      });

      test('records the mean graded score, not pass/fail accuracy', () async {
        exerciseEvaluator.score = 0.9;
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        manager.transitionToExercise();
        await manager.sendMessage('2x = 4').toList();
        exerciseEvaluator.score = 0.3;
        manager.transitionToExercise();
        await manager.sendMessage('x = 3').toList();

        await tutorService.endLesson();

        // Binary accuracy would be 0.5 (one correct answer); the graded mean is
        // 0.6, which is the signal that can actually tell teaching methods apart.
        expect(
          learningAnalytics.blockEngagements.single['quizScore'],
          closeTo(0.6, 0.0001),
        );
      });

      test(
          'unevaluable exercises do not lower the recorded learning-method '
          'outcome (#1010, #2183)', () async {
        exerciseEvaluator.score = 0.9;
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        manager.transitionToExercise();
        await manager.sendMessage('2x = 4').toList();
        // The second answer's evaluator fails: it is recorded with the neutral
        // 0.5 placeholder and evaluable:false, which must not be averaged into
        // the learning-method outcome (0.9, not 0.7).
        exerciseEvaluator.shouldFail = true;
        manager.transitionToExercise();
        await manager.sendMessage('x = 2').toList();

        expect(manager.evaluatedExercises, hasLength(2));
        expect(manager.evaluatedExercises.first.evaluable, isTrue);
        expect(manager.evaluatedExercises.last.evaluable, isFalse);
        expect(manager.evaluatedExercises.last.result.score, closeTo(0.5, 0.0001));

        await tutorService.endLesson();

        expect(learningAnalytics.blockEngagements, hasLength(1));
        expect(
          learningAnalytics.blockEngagements.single['quizScore'],
          closeTo(0.9, 0.0001),
        );
        expect(
          learningAnalytics.visualPreferences.single['quizScore'],
          closeTo(0.9, 0.0001),
        );
      });

      test(
          'falls back to session accuracy when no exercise is evaluable '
          'for the learning-method outcome (#1010)', () async {
        exerciseEvaluator.shouldFail = true;
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        manager.transitionToExercise();
        await manager.sendMessage('2x = 4').toList();

        expect(manager.evaluatedExercises.single.evaluable, isFalse);

        await tutorService.endLesson();

        // Session accuracy: the unevaluable placeholder 0.5 counts as
        // incorrect in-lesson (below the 0.7 mastery threshold), so the
        // recorded outcome falls back to 0 correct / 1 asked = 0.0 rather
        // than the 0.5 placeholder.
        expect(
          learningAnalytics.blockEngagements.single['quizScore'],
          closeTo(0.0, 0.0001),
        );
      });

      test('does not record learning method when no exercises were answered',
          () async {
        await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        );

        await tutorService.endLesson();

        expect(learningAnalytics.blockEngagements, isEmpty);
        expect(learningAnalytics.visualPreferences, isEmpty);
      });

      test('clears current manager', () async {
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        await tutorService.endLesson();

        expect(tutorService.currentManager, isNull);
      });

      test('does not record attempt when no questions were asked', () async {
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        await tutorService.endLesson();

        expect(masteryService.recordedAttempts, isEmpty);
      });

      test('forwards questionsAsked to adherence recordActivity', () async {
        // Solidification for tutor-lesson-questions-not-recorded-in-adherence:
        // vision requires all study activities (tutoring, practice, review) to
        // feed daily adherence totals. The tutor endLesson path was passing
        // only actualMinutes to recordActivity, leaving actualQuestions at 0.
        final fakePlan = FakePlanAdherenceOrchestrator();
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: fakePlan,
        );
        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();
        manager.recordCorrectAnswer();
        manager.recordCorrectAnswer();
        manager.recordCorrectAnswer();

        await service.endLesson();

        expect(fakePlan.recordActivityCalled, isTrue);
        expect(fakePlan.lastStudentId, equals('student-1'));
        // actualQuestions must equal session.questionsAsked (== 3 correct
        // answers recorded), not the default 0 — matching the practice path.
        expect(fakePlan.lastActualQuestions, equals(3));
        expect(fakePlan.lastActualMinutes, greaterThan(0));
      });

      test('pause/resume lifecycle: background time is not lesson time',
          () async {
        // Same scenario in focus, practice and tutor (#2451):
        // 5 active + 30 background + 5 active = 10 study minutes.
        final clock = MutableClock(DateTime(2026, 1, 1, 10));
        final fakePlan = FakePlanAdherenceOrchestrator();
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: fakePlan,
          clock: clock,
        );
        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        clock.advance(const Duration(minutes: 5));
        expect(service.lessonElapsedMinutes, 5);

        // App leaves the foreground: the screen pauses the lesson clock.
        service.pauseLessonTimer();
        clock.advance(const Duration(minutes: 30));
        expect(
          service.lessonElapsedMinutes,
          5,
          reason: 'suspended app time must never count as lesson time',
        );

        // App returns: resume and study five more minutes.
        service.resumeLessonTimer();
        clock.advance(const Duration(minutes: 5));

        await service.endLesson();

        expect(fakePlan.lastActualMinutes, equals(10),
            reason: 'adherence gets active lesson minutes, not wall clock');
      });

      // ─────────────────────────────────────────────────────────────
      // Post-lesson off-period prep deferral (Vision Next-Term §4.1/§4.3).
      // These tests prove that ending a tutoring lesson enqueues three
      // heavy prep tasks onto the IdleExecutor via LlmAgent.enqueuePrepTask,
      // and that the CPU-pressure gate defers them until the device is idle.
      // ─────────────────────────────────────────────────────────────

      test(
          'endLesson enqueues three prep tasks to IdleExecutor with '
          'correct feature/taskType/subjectId', () async {
        // LlmAgent backed by a capturing executor that records every
        // enqueuePrepTool call instead of executing.
        final capturingExecutor = CapturingIdleExecutor();
        final llmAgent = LlmAgent(
          loop: FakeAgentLoop(),
          toolRegistry: ToolRegistry(),
          memoryStore: FakeAgentMemoryStore(),
          idleExecutor: capturingExecutor,
          studentId: 'student-1',
        );

        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          llmAgent: llmAgent,
        );

        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();
        await service.endLesson();

        // _enqueueBackgroundTasks must land exactly three prep tasks.
        expect(capturingExecutor.capturedPrepTasks.length, equals(3));

        // Task 1 — post-lesson adherence check → background bucket.
        final adherenceTask = capturingExecutor.capturedPrepTasks[0];
        expect(
          adherenceTask.description,
          equals('Post-lesson adherence update'),
        );
        expect(
          adherenceTask.taskType,
          equals(PrepCategory.background.taskTypeKey),
          reason: 'adherence check must be attributed to the background bucket',
        );
        expect(
          adherenceTask.feature,
          equals(PrepCategory.background.taskTypeKey),
        );
        expect(adherenceTask.requiresHeavy, isTrue);
        expect(adherenceTask.subjectId, isNull);

        // Task 2 — weak-topic reanalysis → background bucket.
        final weakTopicTask = capturingExecutor.capturedPrepTasks[1];
        expect(
          weakTopicTask.description,
          equals('Post-lesson weak topic reanalysis'),
        );
        expect(
          weakTopicTask.taskType,
          equals(PrepCategory.background.taskTypeKey),
          reason: 'weak-topic reanalysis must be attributed to background',
        );
        expect(
          weakTopicTask.feature,
          equals(PrepCategory.background.taskTypeKey),
        );
        expect(weakTopicTask.requiresHeavy, isTrue);
        expect(weakTopicTask.subjectId, isNull);

        // Task 3 — next-topic lesson prep → lesson_prep bucket, bound to
        // the lesson's subject so the IdleExecutor can skip it when the
        // student paused that syllabus (Vision §4.2 per-subject opt-in).
        final nextTopicTask = capturingExecutor.capturedPrepTasks[2];
        expect(
          nextTopicTask.description,
          equals('Next topic lesson prep'),
        );
        expect(
          nextTopicTask.taskType,
          equals(PrepCategory.lessonPrep.taskTypeKey),
          reason: 'next-topic prep must be attributed to lesson_prep, '
              'not the generic background bucket',
        );
        expect(
          nextTopicTask.feature,
          equals(PrepCategory.lessonPrep.taskTypeKey),
        );
        expect(nextTopicTask.requiresHeavy, isTrue);
        expect(
          nextTopicTask.subjectId,
          equals('math'),
          reason: 'next-topic prep must carry the lesson subjectId',
        );
        expect(
          nextTopicTask.estimatedInputTokens,
          equals(8000),
          reason: 'next-topic lesson prep must carry a token estimate so '
              'the lesson_prep cap can be checked before it spends (#884)',
        );
        expect(nextTopicTask.estimatedOutputTokens, equals(3000));

        // No background (non-prep) enqueue calls should also be made —
        // the three tasks are all prep tasks.
        expect(capturingExecutor.capturedEnqueuedDescriptions, isEmpty);
      });

      test(
          'endLesson defers heavy prep under CPU pressure and resumes '
          'on recovery', () async {
        // System starts under heavy load → heavy prep must defer.
        final monitor = MutableFakeSystemMonitorService(
          canRunHeavyPrepNowValue: false,
        );
        final taskManager = LlmTaskManager();
        final realExecutor = IdleExecutor(
          llmTaskManager: taskManager,
          systemMonitor: monitor,
        );

        final llmAgent = LlmAgent(
          loop: FakeAgentLoop(),
          toolRegistry: ToolRegistry(),
          memoryStore: FakeAgentMemoryStore(),
          idleExecutor: realExecutor,
          studentId: 'student-1',
        );

        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          llmAgent: llmAgent,
        );

        final sessionManager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await sessionManager.sendMessage('Hello').toList();
        await service.endLesson();

        // Fire-and-forget enqueue calls from _enqueueBackgroundTasks
        // schedule _tryExecuteNext on the event loop; flush microtasks so
        // the deferral decision has been applied.
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        // Under CPU pressure: all three tasks queued, none started.
        expect(realExecutor.hasPendingTasks, isTrue);
        expect(realExecutor.queue.length, equals(3));
        for (final task in realExecutor.queue) {
          expect(
            task.isCompleted,
            isFalse,
            reason: '${task.description} must not run under CPU pressure',
          );
          expect(
            task.isRunning,
            isFalse,
            reason: '${task.description} must not be running under CPU pressure',
          );
        }

        // System recovers — drain the deferred queue.
        monitor.canRunHeavyPrepNow = true;
        while (realExecutor.hasPendingTasks) {
          await realExecutor.processNext();
          // Allow post-task aggregation microtasks to settle.
          await Future.delayed(Duration.zero);
        }

        // All three tasks were attempted (completed or failed, not merely
        // deferred).
        expect(realExecutor.queue.length, equals(3));
        for (final task in realExecutor.queue) {
          expect(
            task.isRunning,
            isFalse,
            reason: '${task.description} should not still be running',
          );
          expect(
            task.isCompleted || task.error != null,
            isTrue,
            reason: '${task.description} should have been attempted, '
                'not left pending',
          );
        }

        realExecutor.dispose();
      });

      test(
          'records exercise attempts against the switched syllabus while the '
          'TutorSession keeps the original identity (#1651)', () async {
        final plan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime(2024, 1, 1),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 0,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0.0,
            focusAreas: [],
          ),
          recommendations: [],
          metadata: {
            'syllabus_goals': [
              SyllabusGoal(subjectId: 'math', subjectTitle: 'Math').toJson(),
              SyllabusGoal(subjectId: 'phys', subjectTitle: 'Physics').toJson(),
            ],
          },
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: masteryRecorder,
          learningAnalytics: learningAnalytics,
          plannerService: FakePlannerService(plan),
        );

        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Fractions',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();
        await manager.sendMessage('/syllabus Physics').toList();
        expect(manager.currentSyllabusId, equals('phys'));

        manager.transitionToExercise();
        await manager.sendMessage('2x = 4').toList();
        expect(manager.evaluatedExercises, hasLength(1));

        await service.endLesson();

        // The mastery attempt and the persisted exercise question are
        // attributed to the switched syllabus, not the original topic.
        final attempts = masteryRecorder.recordedAttempts;
        expect(attempts, hasLength(1));
        expect(attempts.single.subjectId, equals('phys'));
        expect(attempts.single.topicId, equals('phys'));
        expect(fakeQuestionRepo.createdQuestions.single.subjectId, equals('phys'));
        expect(fakeQuestionRepo.createdQuestions.single.topicId, equals('phys'));

        // The TutorSession row still records the original lesson identity.
        final completed = tutorSessionRepo.savedSessions
            .where((s) => s.status == SessionStatus.completed)
            .last;
        expect(completed.subjectId, equals('math'));
        expect(completed.topicId, equals('topic-1'));
      });

      test(
          'attributes each answer to the syllabus active when it was answered '
          '(#3307)', () async {
        final plan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime(2024, 1, 1),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 0,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0.0,
            focusAreas: [],
          ),
          recommendations: [],
          metadata: {
            'syllabus_goals': [
              SyllabusGoal(subjectId: 'math', subjectTitle: 'Math').toJson(),
              SyllabusGoal(subjectId: 'phys', subjectTitle: 'Physics').toJson(),
            ],
          },
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: masteryRecorder,
          learningAnalytics: learningAnalytics,
          plannerService: FakePlannerService(plan),
        );

        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Fractions',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        manager.transitionToExercise();
        await manager.sendMessage('2x = 4').toList();
        await manager.sendMessage('/syllabus Physics').toList();
        expect(manager.currentSyllabusId, equals('phys'));
        manager.transitionToExercise();
        await manager.sendMessage('F = ma').toList();
        expect(manager.evaluatedExercises, hasLength(2));

        await service.endLesson();

        final attempts = masteryRecorder.recordedAttempts;
        expect(attempts, hasLength(2));
        // The Math answer keeps the scope it was answered in...
        expect(attempts[0].subjectId, equals('math'));
        expect(attempts[0].topicId, equals('topic-1'));
        // ...and only the Physics answer gets the switched syllabus.
        expect(attempts[1].subjectId, equals('phys'));
        expect(attempts[1].topicId, equals('phys'));

        final questions = fakeQuestionRepo.createdQuestions;
        expect(questions, hasLength(2));
        expect(questions[0].subjectId, equals('math'));
        expect(questions[0].topicId, equals('topic-1'));
        expect(questions[1].subjectId, equals('phys'));
        expect(questions[1].topicId, equals('phys'));
      });

      test(
          'switching syllabus without answering another question never moves '
          'prior answers (#3307)', () async {
        final plan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime(2024, 1, 1),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 0,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0.0,
            focusAreas: [],
          ),
          recommendations: [],
          metadata: {
            'syllabus_goals': [
              SyllabusGoal(subjectId: 'math', subjectTitle: 'Math').toJson(),
              SyllabusGoal(subjectId: 'phys', subjectTitle: 'Physics').toJson(),
            ],
          },
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: masteryRecorder,
          learningAnalytics: learningAnalytics,
          plannerService: FakePlannerService(plan),
        );

        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Fractions',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        manager.transitionToExercise();
        await manager.sendMessage('2x = 4').toList();
        await manager.sendMessage('/syllabus Physics').toList();
        expect(manager.currentSyllabusId, equals('phys'));
        // No exercise is answered after the switch.
        await service.endLesson();

        final attempts = masteryRecorder.recordedAttempts;
        expect(attempts, hasLength(1));
        expect(attempts.single.subjectId, equals('math'));
        expect(attempts.single.topicId, equals('topic-1'));
        expect(fakeQuestionRepo.createdQuestions.single.subjectId,
            equals('math'));
        expect(fakeQuestionRepo.createdQuestions.single.topicId,
            equals('topic-1'));
      });

      test(
          'priority review promotes a missed exercise from the topic the '
          'lesson left via a syllabus switch (#3307)', () async {
        final plan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime(2024, 1, 1),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 0,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0.0,
            focusAreas: [],
          ),
          recommendations: [],
          metadata: {
            'syllabus_goals': [
              SyllabusGoal(subjectId: 'math', subjectTitle: 'Math').toJson(),
              SyllabusGoal(subjectId: 'phys', subjectTitle: 'Physics').toJson(),
            ],
          },
        );
        final questionStore = InMemoryPriorityQuestionRepository();
        final recorder = Sm2LikeMasteryRecorder(questionStore.store);
        final service = TutorService(
          database: DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: questionStore,
            attemptRepository: AttemptRepository(),
            lessonRepository: LessonRepository(),
            sessionRepository: fakeSessionRepo,
            subjectRepository: SubjectRepository(),
            conversationRepository: conversationRepo,
            tutorSessionRepository: tutorSessionRepo,
          ),
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService:
              StoreBackedSpacedRepetitionService(questionStore.store),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: recorder,
          learningAnalytics: learningAnalytics,
          plannerService: FakePlannerService(plan),
        );

        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Fractions',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        exerciseEvaluator.score = 0.2;
        manager.transitionToExercise();
        await manager.sendMessage('wrong answer').toList();

        await manager.sendMessage('/syllabus Physics').toList();
        exerciseEvaluator.score = 0.9;
        manager.transitionToExercise();
        await manager.sendMessage('right answer').toList();

        await service.endLesson();

        final attempts = recorder.recordedAttempts;
        expect(attempts, hasLength(2));
        final missed = attempts.firstWhere((a) => !a.isCorrect);
        final correct = attempts.firstWhere((a) => a.isCorrect);
        // The missed Math answer is filed under its own topic...
        expect(missed.topicId, equals('topic-1'));
        // ...and that topic is still scanned for priority review even though
        // the lesson ended on Physics, so the missed question is pulled back.
        expect(
          questionStore.store[missed.questionId]!.nextReview!
              .isBefore(DateTime.now()),
          isTrue,
        );
        // The correctly answered Physics exercise keeps its fresh schedule.
        expect(
          questionStore.store[correct.questionId]!.nextReview!
              .isAfter(DateTime.now()),
          isTrue,
        );
      });

      test(
          'completing a booked lesson clears reminderScheduled and cancels its '
          'OS reminder (#2175)', () async {
        final planner = RecordingPlannerService();
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: masteryRecorder,
          learningAnalytics: learningAnalytics,
          plannerService: planner,
        );
        await fakeSessionRepo.save(
          'scheduled-1',
          Session(
            id: 'scheduled-1',
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            type: SessionType.tutoring,
            startTime: DateTime.now(),
            completed: false,
            reminderScheduled: true,
            tutorMetadata: TutorMetadata(topicTitle: 'Fractions'),
          ),
        );

        await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Fractions',
          scheduledSessionId: 'scheduled-1',
          localeName: 'en',
        );
        await service.endLesson();

        final saved = fakeSessionRepo.savedSessions
            .where((s) => s.id == 'scheduled-1')
            .last;
        expect(saved.status, equals(SessionStatus.completed));
        expect(saved.completed, isTrue);
        // Flag cleared so the engagement scheduler no longer skips it, and
        // the armed one-shot OS reminder was cancelled.
        expect(saved.reminderScheduled, isFalse);
        expect(planner.cancelledReminders, equals(['scheduled-1']));
      });

      test(
          'booked lesson leaves one completed Session and counts its '
          'duration once (#1445)', () async {
        // Pin to mid-day of the current local day: getTodayDurationMs() uses
        // the repository's real clock for the day bounds, so the lesson must
        // stay inside today - a now()-anchored clock advanced by 30 minutes
        // crosses local midnight when the suite runs in the last 30 minutes
        // of the day and the day-overlap split then reports only a fraction
        // of the duration (#3410).
        final now = DateTime.now();
        final clock =
            MutableClock(DateTime(now.year, now.month, now.day, 12));
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: masteryRecorder,
          learningAnalytics: learningAnalytics,
          clock: clock,
        );
        await fakeSessionRepo.save(
          'scheduled-1',
          Session(
            id: 'scheduled-1',
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            type: SessionType.tutoring,
            startTime: clock.now().subtract(const Duration(minutes: 40)),
            plannedDurationMinutes: 30,
            completed: false,
            tutorMetadata: TutorMetadata(topicTitle: 'Fractions'),
          ),
        );

        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Fractions',
          durationMinutes: 30,
          scheduledSessionId: 'scheduled-1',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        clock.advance(const Duration(minutes: 30));
        await service.endLesson();

        // Latest write per id, mirroring the Hive-backed repository.
        final latest = <String, Session>{};
        for (final s in fakeSessionRepo.savedSessions) {
          latest[s.id] = s;
        }
        // Exactly one Session row for the lesson: the booked record merged
        // with the tutor outcome, not a second tutoring row keyed by the
        // tutor session id.
        expect(latest, hasLength(1));
        final lessonRow = latest['scheduled-1']!;
        expect(lessonRow.status, SessionStatus.completed);
        expect(lessonRow.completed, isTrue);
        expect(lessonRow.tutorSessionId, isNotNull);
        expect(
          lessonRow.actualDurationMs,
          const Duration(minutes: 30).inMilliseconds,
        );

        // Today's study time grows by the lesson duration once, not by the
        // booked wall-clock interval on top of it.
        final today =
            (await fakeSessionRepo.getTodayDurationMs('student-1')).data!;
        expect(today, const Duration(minutes: 30).inMilliseconds);
      });

      test(
          'failed merge into the booked session still persists the tutor '
          'outcome and never completes the booked row (#3358)', () async {
        final planner = RecordingPlannerService();
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: masteryRecorder,
          learningAnalytics: learningAnalytics,
          plannerService: planner,
        );
        await fakeSessionRepo.save(
          'scheduled-1',
          Session(
            id: 'scheduled-1',
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            type: SessionType.tutoring,
            startTime: DateTime.now(),
            completed: false,
            reminderScheduled: true,
            tutorMetadata: TutorMetadata(topicTitle: 'Fractions'),
          ),
        );
        // Only the merged booked-row write fails; the standalone tutor
        // session save must still go through.
        fakeSessionRepo.failSaveKeys.add('scheduled-1');

        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Fractions',
          scheduledSessionId: 'scheduled-1',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();
        await service.endLesson();

        // The lesson outcome survives in a standalone Session row...
        final standalone = fakeSessionRepo.savedSessions
            .where((s) => s.id != 'scheduled-1')
            .toList();
        expect(standalone, hasLength(1));
        expect(
          standalone.single.tutorMetadata?.topicTitle,
          equals('Fractions'),
        );

        // ...the booked row is not completed without it, and its reminder
        // stays armed because no lesson outcome was recorded there.
        final booked = fakeSessionRepo.savedSessions
            .where((s) => s.id == 'scheduled-1')
            .last;
        expect(booked.completed, isFalse);
        expect(booked.status, isNot(SessionStatus.completed));
        expect(booked.reminderScheduled, isTrue);
        expect(planner.cancelledReminders, isEmpty);
      });
    });

    // ─────────────────────────────────────────────────────────────
    // Task reconstruction after restore (Vision Next-Term §4.1/§4.2).
    // When the app restarts, idle tasks restored from the Hive box arrive
    // with taskFn == null (closures can't be serialised). The TutorService's
    // TaskReconstructor — registered when llmAgent is attached — must rebuild
    // the executable closure from the task's payload (kind + studentId) so
    // the task actually runs instead of being silently drained as a no-op.
    // ─────────────────────────────────────────────────────────────
    group('task reconstruction after restore', () {
      test(
          're-attaching llmAgent does not grow the reconstructor registry '
          'and dispose releases it (#2214)', () {
        final executor = IdleExecutor();
        final llmAgent = LlmAgent(
          loop: FakeAgentLoop(),
          toolRegistry: ToolRegistry(),
          memoryStore: FakeAgentMemoryStore(),
          idleExecutor: executor,
          studentId: 'student-1',
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
        );

        service.llmAgent = llmAgent;
        expect(executor.taskReconstructorCount, equals(1));

        // TutorScreen re-attaches the agent on every visit: re-registering
        // must replace the owner's entry, not append another closure.
        service.llmAgent = llmAgent;
        expect(executor.taskReconstructorCount, equals(1),
            reason: 're-attaching must not grow the registry');

        service.dispose();
        expect(executor.taskReconstructorCount, equals(0),
            reason: 'a disposed TutorService must never reconstruct again');

        executor.dispose();
      });

      test(
          'set llmAgent registers a TaskReconstructor that rebuilds '
          'lesson_prep closures instead of draining them as no-ops', () async {
        var shouldDefer = true;
        final taskManager = LlmTaskManager();
        final executor = IdleExecutor(
          llmTaskManager: taskManager,
          shouldDeferForQuietHours: (_) => shouldDefer,
        );

        final llmAgent = LlmAgent(
          loop: FakeAgentLoop(),
          toolRegistry: ToolRegistry(),
          memoryStore: FakeAgentMemoryStore(),
          idleExecutor: executor,
          studentId: 'student-1',
        );

        // TutorService with a fake prep tool so we can verify the reconstructed
        // closure actually calls through to PreGenerateLessonTool.execute.
        final fakeLessonRepo = FakeLessonRepository();
        final fakeTool = FakePreGenerateLessonTool(
          lessonRepository: fakeLessonRepo,
        );
        final fakeTopicRepo = FakeTopicRepository();
        fakeTopicRepo.setTopic(Topic(
          id: 'weak_topic',
          subjectId: 'math',
          title: 'Weak Topic',
          description: '',
          syllabusText: '',
        ));

        masteryService.weakTopicsToReturn = [
          MasteryState(
            studentId: 'student-1',
            topicId: 'weak_topic',
            subjectId: 'math',
            lastAttempt: DateTime.now(),
            lastUpdated: DateTime.now(),
          ),
        ];

        // The app locale is the source of truth at use time; the lesson below
        // starts in `en`, then the student switches to `es` while the restored
        // prep task is still pending (#2098).
        var appLocale = 'en';
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          topicRepository: fakeTopicRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          preGenerateLessonTool: fakeTool,
          localeNameResolver: () => appLocale,
        );

        // Setting llmAgent must register the TaskReconstructor.
        service.llmAgent = llmAgent;

        // Start + end a lesson so _enqueueBackgroundTasks enqueues three tasks,
        // all deferred by quiet-hours (shouldDefer = true).
        final mgr = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await mgr.sendMessage('Hello').toList();
        await service.endLesson();

        // Flush fire-and-forget enqueue calls.
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        expect(executor.queue.length, equals(3));

        // Simulate process restart: closures are not serialised, so null them
        // out — the TaskReconstructor must rebuild them at execution time.
        for (final task in executor.queue) {
          task.taskFn = null;
        }

        // Release quiet-hours so deferred tasks can run, and switch the app
        // locale after the lesson started: the restored prep task must use
        // the current locale, not the `en` captured at startLesson.
        shouldDefer = false;
        appLocale = 'es';

        // Drain the queue — each task should be reconstructed by the
        // TaskReconstructor, NOT drained as a no-op.
        while (executor.hasPendingTasks) {
          await executor.processNext();
          await Future.delayed(Duration.zero);
        }

        final nextTopicTask = executor.queue.firstWhere(
          (t) => t.description == 'Next topic lesson prep',
        );
        // The task was reconstructed and executed, not silently drained.
        expect(nextTopicTask.isCompleted, isTrue);
        expect(nextTopicTask.error, isNull,
            reason: 'Reconstructed lesson_prep task should succeed');
        // The pre-generate tool was actually invoked by the reconstructed
        // closure — proving the closure was rebuilt, not drained.
        expect(fakeTool.executedArgs, isNotEmpty);
        expect(fakeTool.executedArgs.first['topicId'], equals('weak_topic'));
        expect(fakeTool.executedArgs.first['subjectId'], equals('math'));
        // The restored task ran with the current app locale (`es`), not the
        // stale `en` from the earlier startLesson (#2098).
        expect(fakeTool.executedArgs.first['localeName'], equals('es'));

        executor.dispose();
      });

      test(
          'restored background task (adherence check) is reconstructed and '
          'executed — not drained as a no-op', () async {
        var shouldDefer = true;
        final taskManager = LlmTaskManager();
        final executor = IdleExecutor(
          llmTaskManager: taskManager,
          shouldDeferForQuietHours: (_) => shouldDefer,
        );

        final llmAgent = LlmAgent(
          loop: FakeAgentLoop(),
          toolRegistry: ToolRegistry(),
          memoryStore: FakeAgentMemoryStore(),
          idleExecutor: executor,
          studentId: 'student-1',
        );

        final fakePlan = FakePlanAdherenceOrchestrator();
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: fakePlan,
        );

        service.llmAgent = llmAgent;

        final mgr = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await mgr.sendMessage('Hello').toList();
        await service.endLesson();

        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        expect(executor.queue.length, equals(3));

        // Simulate process restart: null out all closures.
        for (final task in executor.queue) {
          task.taskFn = null;
        }

        shouldDefer = false;

        while (executor.hasPendingTasks) {
          await executor.processNext();
          await Future.delayed(Duration.zero);
        }

        // The adherence check task was reconstructed and checkAdherence was
        // actually called on the plan orchestrator — not silently drained.
        final adherenceTask = executor.queue.firstWhere(
          (t) => t.description == 'Post-lesson adherence update',
        );
        expect(adherenceTask.isCompleted, isTrue);
        expect(adherenceTask.error, isNull);
        expect(fakePlan.checkAdherenceCallCount, equals(1));
        expect(fakePlan.lastCheckAdherenceStudentId, equals('student-1'));

        executor.dispose();
      });

      test(
          'restored background task (weak topic reanalysis) is reconstructed '
          'and executed — not drained as a no-op', () async {
        var shouldDefer = true;
        final taskManager = LlmTaskManager();
        final executor = IdleExecutor(
          llmTaskManager: taskManager,
          shouldDeferForQuietHours: (_) => shouldDefer,
        );

        final llmAgent = LlmAgent(
          loop: FakeAgentLoop(),
          toolRegistry: ToolRegistry(),
          memoryStore: FakeAgentMemoryStore(),
          idleExecutor: executor,
          studentId: 'student-1',
        );

        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
        );

        service.llmAgent = llmAgent;

        final mgr = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await mgr.sendMessage('Hello').toList();
        await service.endLesson();

        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        expect(executor.queue.length, equals(3));

        // Simulate process restart: null out all closures.
        for (final task in executor.queue) {
          task.taskFn = null;
        }

        shouldDefer = false;

        while (executor.hasPendingTasks) {
          await executor.processNext();
          await Future.delayed(Duration.zero);
        }

        final weakTopicTask = executor.queue.firstWhere(
          (t) => t.description == 'Post-lesson weak topic reanalysis',
        );
        expect(weakTopicTask.isCompleted, isTrue);
        expect(weakTopicTask.error, isNull);
        // The reconstructor called getWeakTopics on the mastery service.
        expect(masteryService.getWeakTopicsCallCount, greaterThan(0));

        executor.dispose();
      });

      test(
          'restored task with no recognisable payload is left queued '
          '(no silent completion)', () async {
        var shouldDefer = true;
        final taskManager = LlmTaskManager();
        final executor = IdleExecutor(
          llmTaskManager: taskManager,
          shouldDeferForQuietHours: (_) => shouldDefer,
        );

        final llmAgent = LlmAgent(
          loop: FakeAgentLoop(),
          toolRegistry: ToolRegistry(),
          memoryStore: FakeAgentMemoryStore(),
          idleExecutor: executor,
          studentId: 'student-1',
        );

        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
        );

        service.llmAgent = llmAgent;

        // Enqueue a task with NO payload — simulating a task type the
        // reconstructor doesn't recognise (e.g. from an older app version).
        await service.llmAgent!.enqueuePrepTask(
          'Unknown prep task',
          () async => {'success': true},
          requiresHeavy: false,
          feature: PrepCategory.background.taskTypeKey,
          taskType: PrepCategory.background.taskTypeKey,
        );

        await Future.delayed(Duration.zero);
        expect(executor.queue.length, equals(1));

        // Simulate restart: null out the closure.
        executor.queue.first.taskFn = null;

        shouldDefer = false;
        await executor.processNext();
        await Future.delayed(Duration.zero);

        // Unknown task → no reconstructor matches → left queued (not
        // silently marked completed) so a later-registered owner can still
        // resume it (issue #573).
        final task = executor.queue.first;
        expect(task.isCompleted, isFalse);
        expect(task.error, isNull);
        expect(executor.hasPendingTasks, isTrue);

        executor.dispose();
      });

      test(
        'two restored prep sessions get distinct ids (#2257 rework)',
        () async {
          final fixed = DateTime(2026, 1, 2, 3, 4, 5, 678);
          var shouldDefer = true; // keep enqueued tasks from running eagerly
          final executor = IdleExecutor(
            llmTaskManager: LlmTaskManager(),
            shouldDeferForQuietHours: (_) => shouldDefer,
          );
          final llmAgent = LlmAgent(
            loop: FakeAgentLoop(),
            toolRegistry: ToolRegistry(),
            memoryStore: FakeAgentMemoryStore(),
            idleExecutor: executor,
            studentId: 'student-1',
          );
          final service = CapturingTutorService(
            database: database,
            llmService: llmService,
            masteryService: masteryService,
            spacedRepetitionService: FakeSpacedRepetitionService(),
            modelId: 'test-model',
            exerciseEvaluator: exerciseEvaluator,
            conversationRepository: conversationRepo,
            clock: FixedClock(fixed),
          );
          service.llmAgent = llmAgent;

          // Two restored lesson-prep tasks: rebuilt sessions must not collide
          // even under a fixed clock - a timestamp-derived id would hand both
          // the same id (#2257 architect rework).
          for (var i = 0; i < 2; i++) {
            await service.llmAgent!.enqueuePrepTask(
              'Next topic lesson prep',
              () async => {'success': true},
              requiresHeavy: true,
              feature: PrepCategory.lessonPrep.taskTypeKey,
              taskType: PrepCategory.lessonPrep.taskTypeKey,
              subjectId: 'math',
              payload: jsonEncode({
                'kind': 'next_topic_lesson_prep',
                'studentId': 'student-1',
              }),
            );
          }
          await Future.delayed(Duration.zero);
          expect(executor.queue.length, equals(2));

          // Simulate process restart: closures are not serialised.
          for (final task in executor.queue) {
            task.taskFn = null;
          }
          shouldDefer = false;
          while (executor.hasPendingTasks) {
            await executor.processNext();
            await Future.delayed(Duration.zero);
          }

          expect(service.reconstructedSessions, hasLength(2));
          final ids = service.reconstructedSessions.map((s) => s.id).toSet();
          expect(
            ids,
            hasLength(2),
            reason: 'restored session ids must be unique',
          );
          for (final session in service.reconstructedSessions) {
            expect(session.startTime, equals(fixed));
          }

          executor.dispose();
        },
      );
    });

    group('getLessonHistory', () {
      test('returns empty list when no sessions exist', () async {
        final history = await tutorService.getLessonHistory('nonexistent');
        expect(history.isSuccess, isTrue);
        expect(history.data, isEmpty);
      });

      test('returns sessions for the given student', () async {
        await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        );

        final history = await tutorService.getLessonHistory('student-1');
        expect(history.data!.isNotEmpty, isTrue);
        expect(history.data!.first.studentId, equals('student-1'));
      });
    });

    group('getSessionMessages', () {
      test('returns empty list when no messages exist', () async {
        final messages = await tutorService.getSessionMessages('session-1');
        expect(messages.isSuccess, isTrue);
        expect(messages.data, isEmpty);
      });
    });

    group('getStats', () {
      test('returns stats from repository', () async {
        await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        );

        final stats = await tutorService.getStats('student-1');
        expect(stats.data!['totalSessions'], greaterThan(0));
        expect(stats.data, containsPair('completedSessions', 0));
      });
    });

    group('saveMessage', () {
      test('saves message to conversation repository', () async {
        final message = ConversationMessage(
          id: 'msg-1',
          sessionId: 'session-1',
          role: MessageRole.student,
          type: MessageType.text,
          content: 'Hello',
          timestamp: DateTime.now(),
        );

        final saveResult = await tutorService.saveMessage(message);
        expect(saveResult.isSuccess, isTrue);

        expect(conversationRepo._messages.length, equals(1));
        expect(conversationRepo._messages.first.id, equals('msg-1'));
      });
    });

    group('getActiveSession', () {
      test('returns null when no active sessions', () async {
        final session = await tutorService.getActiveSession('student-1');
        expect(session.isSuccess, isTrue);
        expect(session.data, isNull);
      });

      test('returns active session when one exists', () async {
        await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        );

        final session = await tutorService.getActiveSession('student-1');
        expect(session.data, isNotNull);
        expect(session.data!.status, equals(SessionStatus.inProgress));
      });
    });

    group('mid-lesson checkpoint and resume (#3495)', () {
      // A fresh service sharing the same storage simulates a process death:
      // nothing lives in memory, only the persisted TutorSession row does.
      TutorService freshService() => TutorService(
            database: database,
            llmService: llmService,
            masteryService: masteryService,
            spacedRepetitionService: FakeSpacedRepetitionService(),
            modelId: 'test-model',
            exerciseEvaluator: exerciseEvaluator,
            conversationRepository: conversationRepo,
            planOrchestrator: FakePlanAdherenceOrchestrator(),
            masteryRecorder: masteryRecorder,
            learningAnalytics: learningAnalytics,
          );

      Future<ConversationManager> startWithTwoExercises() async {
        exerciseEvaluator.score = 0.9;
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();
        manager.transitionToExercise();
        await manager.sendMessage('2x = 4').toList();
        exerciseEvaluator.score = 0.2;
        manager.transitionToExercise();
        await manager.sendMessage('x = 3').toList();
        return manager;
      }

      test('checkpoint persists answered exercises on the in-progress row',
          () async {
        final manager = await startWithTwoExercises();
        expect(manager.evaluatedExercises, hasLength(2));

        final result = await tutorService.checkpointSession();

        expect(result.isSuccess, isTrue);
        final stored = await tutorSessionRepo.getSession(manager.sessionId);
        expect(stored.data, isNotNull);
        expect(stored.data!.status, SessionStatus.inProgress);
        expect(stored.data!.endTime, isNull);
        expect(stored.data!.evaluatedExercisesJson, isNot('[]'));
      });

      test('a resumed lesson after a restart records each answer exactly once',
          () async {
        final manager = await startWithTwoExercises();
        await tutorService.checkpointSession();

        final restarted = freshService();
        final resumed = await restarted.resumeLesson(
          sessionId: manager.sessionId,
          localeName: 'en',
        );

        expect(resumed.isSuccess, isTrue);
        expect(resumed.data!.evaluatedExercises, hasLength(2));
        expect(resumed.data!.exerciseCount, 2);
        expect(resumed.data!.evaluatedExercises.first.studentAnswer, '2x = 4');
        expect(resumed.data!.evaluatedExercises.last.studentAnswer, 'x = 3');

        await restarted.endLesson();

        // Exactly one attempt per pre-restart answer, not zero and not four.
        expect(masteryRecorder.recordedAttempts, hasLength(2));
        final stored = await tutorSessionRepo.getSession(manager.sessionId);
        expect(stored.data!.status, SessionStatus.completed);
        // Cleared after recording: a stale copy can never write through twice.
        expect(stored.data!.evaluatedExercisesJson, '[]');
      });

      test('refuses to resume a completed session and does not re-record',
          () async {
        final manager = await startWithTwoExercises();
        await tutorService.endLesson();
        expect(masteryRecorder.recordedAttempts, hasLength(2));

        final restarted = freshService();
        final resumed = await restarted.resumeLesson(
          sessionId: manager.sessionId,
          localeName: 'en',
        );

        expect(resumed.isFailure, isTrue);
        expect(masteryRecorder.recordedAttempts, hasLength(2));
      });

      test('a corrupt checkpoint entry is skipped, the rest still resume',
          () async {
        final manager = await startWithTwoExercises();
        await tutorService.checkpointSession();
        final stored = await tutorSessionRepo.getSession(manager.sessionId);
        final encoded = jsonDecode(stored.data!.evaluatedExercisesJson) as List;
        await tutorSessionRepo.saveSession(stored.data!.copyWith(
          evaluatedExercisesJson: jsonEncode([
            encoded.first,
            {'studentAnswer': 'cannot be graded'},
          ]),
        ));

        final restarted = freshService();
        final resumed = await restarted.resumeLesson(
          sessionId: manager.sessionId,
          localeName: 'en',
        );

        expect(resumed.isSuccess, isTrue);
        expect(resumed.data!.evaluatedExercises, hasLength(1));
      });
    });

    group('recordAttempt accuracy threshold', () {
      test('records isCorrect=false when accuracy is <= 0.5', () async {
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        manager.recordCorrectAnswer();
        manager.recordIncorrectAnswer();

        await tutorService.endLesson();

        expect(masteryService.recordedAttempts.length, equals(1));
        expect(masteryService.recordedAttempts.first['isCorrect'], isFalse);
      });

      test('logs a warning when the lesson mastery write fails', () async {
        masteryService.shouldFailRecordAttempt = true;
        final logs = <String>[];
        final originalDebugPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        try {
          final manager = (await tutorService.startLesson(
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            topicTitle: 'Algebra',
            localeName: 'en',
          )).data!;
          await manager.sendMessage('Hello').toList();

          manager.recordCorrectAnswer();

          final result = await tutorService.endLesson();

          // Best-effort teardown: lesson end still succeeds, but the failed
          // mastery write must be logged rather than silently discarded.
          expect(result.isSuccess, isTrue);
          expect(masteryService.recordedAttempts.length, equals(1));
          final joined = logs.join('\n');
          expect(joined,
              contains('Failed to record lesson mastery attempt'));
          expect(joined, contains('Simulated mastery write failure'));
        } finally {
          debugPrint = originalDebugPrint;
        }
      });
    });

    group('_persistExercisesAsQuestions', () {
      test('persists exercise as question when exercises and evaluation exist', () async {
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('correct').toList();

        await tutorService.endLesson();

        expect(fakeQuestionRepo.createdQuestions.length, equals(1));
        final question = fakeQuestionRepo.createdQuestions.first;
        expect(question.text, isNotEmpty);
        expect(question.subjectId, equals('math'));
        expect(question.topicId, equals('topic-1'));
        expect(question.type, equals(QuestionType.typedAnswer));
        expect(question.explanation, contains('Good job'));
      });

      test('does not persist question when no exercises done', () async {
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        await tutorService.endLesson();

        expect(fakeQuestionRepo.createdQuestions, isEmpty);
      });

      test('does not persist question when exerciseCount is 0', () async {
        await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        );

        await tutorService.endLesson();

        expect(fakeQuestionRepo.createdQuestions, isEmpty);
      });
    });

    group('lessonPlanToBlocks derives blocks from the generated plan', () {
      test('live path persists section blocks, not the fallback placeholder',
          () async {
        await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          durationMinutes: 45,
          localeName: 'en',
        );

        // The fake LLM plan carries goals ["Learn"] and one "Intro" section.
        final blocks = tutorService.currentLessonBlocks!;
        expect(blocks, hasLength(2));

        final goalsBlock = blocks.first;
        expect(goalsBlock.type, equals(LessonBlockType.text));
        expect(goalsBlock.content, contains('Learn'));

        final sectionBlock = blocks.last;
        expect(sectionBlock.type, equals(LessonBlockType.text));
        expect(sectionBlock.content, contains('Intro'));
        expect(sectionBlock.sectionTitle, equals('Intro'));
        expect(sectionBlock.order, equals(1));

        for (final block in blocks) {
          expect(block.content, isNot('Lesson plan for this session'));
        }

        // The tutor prompt consumes the generated blocks, not the placeholder.
        expect(
          tutorService.currentManager!.lessonPlanContext,
          contains('Intro'),
        );
      });

      test('blocks carry sequential order and stable lesson identity', () async {
        await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        );

        final blocks = tutorService.currentLessonBlocks!;
        final orders = blocks.map((b) => b.order).toList();
        expect(orders, orderedEquals([0, 1]));
        for (final block in blocks) {
          expect(block.subjectId, equals('math'));
          expect(block.lessonId, equals('topic-1'));
          expect(block.id, isNotEmpty);
        }
      });
    });

    group('endLesson surfaces persistence failures', () {
      TutorService serviceWithSessionRepo(TutorSessionRepository repo) {
        final failingDb = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: fakeQuestionRepo,
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: fakeSessionRepo,
          subjectRepository: SubjectRepository(),
          conversationRepository: conversationRepo,
          tutorSessionRepository: repo,
        );
        return TutorService(
          database: failingDb,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: masteryRecorder,
          learningAnalytics: learningAnalytics,
        );
      }

      test('startLesson fails closed when the initial save cannot be retried',
          () async {
        final service = serviceWithSessionRepo(FailingTutorSessionRepository());

        final result = await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        );

        expect(result.isFailure, isTrue);
        expect(service.currentManager, isNull);
      });

      test('endLesson returns failure when the final session save fails',
          () async {
        final toggleRepo = ToggleTutorSessionRepository(shouldFail: false);
        final service = serviceWithSessionRepo(toggleRepo);
        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        toggleRepo.shouldFail = true;
        final result = await service.endLesson();

        expect(result.isFailure, isTrue);
      });

      test(
          'endLesson succeeds when session summary generation fails '
          '(failure is logged, not propagated)', () async {
        final fakeLtm = FakeFailingLongTermMemory();
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: masteryRecorder,
          learningAnalytics: learningAnalytics,
          longTermMemory: fakeLtm,
        );
        final managerResult = await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        );
        expect(managerResult.isSuccess, isTrue);
        final manager = managerResult.data!;
        await manager.sendMessage('Hello').toList();

        final result = await service.endLesson();

        expect(result.isSuccess, isTrue);
        expect(fakeLtm.summaryCalls, 1);
      });

      test(
        'failed final save skips downstream completion writes and keeps '
        'the manager so endLesson can be retried (#1008)',
        () async {
          final toggleRepo = ToggleTutorSessionRepository(shouldFail: false);
          final toggleDb = DatabaseService(
            topicRepository: TopicRepository(),
            questionRepository: fakeQuestionRepo,
            attemptRepository: AttemptRepository(),
            lessonRepository: LessonRepository(),
            sessionRepository: fakeSessionRepo,
            subjectRepository: SubjectRepository(),
            conversationRepository: conversationRepo,
            tutorSessionRepository: toggleRepo,
          );
          final service = TutorService(
            database: toggleDb,
            llmService: llmService,
            masteryService: masteryService,
            spacedRepetitionService: FakeSpacedRepetitionService(),
            modelId: 'test-model',
            exerciseEvaluator: exerciseEvaluator,
            conversationRepository: conversationRepo,
            planOrchestrator: FakePlanAdherenceOrchestrator(),
            masteryRecorder: masteryRecorder,
            learningAnalytics: learningAnalytics,
          );
          final manager = (await service.startLesson(
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            topicTitle: 'Algebra',
            localeName: 'en',
          )).data!;
          await manager.sendMessage('Hello').toList();

          final savesBeforeEnd = toggleRepo.savedSessions.length;
          toggleRepo.shouldFail = true;
          final failed = await service.endLesson();

          expect(failed.isFailure, isTrue);
          // No downstream Session record is marked complete for a lesson
          // whose primary tutor-session save did not persist.
          expect(fakeSessionRepo.savedSessions, isEmpty);
          expect(toggleRepo.savedSessions, hasLength(savesBeforeEnd));
          // Manager retained so the caller can retry the save.
          expect(service.currentManager, same(manager));

          toggleRepo.shouldFail = false;
          final retried = await service.endLesson();

          expect(retried.isSuccess, isTrue);
          expect(service.currentManager, isNull);
          // Downstream completion now runs exactly once.
          expect(fakeSessionRepo.savedSessions, hasLength(1));
          expect(
            toggleRepo.savedSessions.last.status,
            SessionStatus.completed,
          );
        },
      );

      test('endLesson succeeds when only the recap store fails', () async {
        final recapService = LessonRecapService(
          llmService: llmService,
          modelId: 'test-model',
          repository: FailingLessonRecapRepository(),
          localeName: 'en',
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: masteryRecorder,
          learningAnalytics: learningAnalytics,
          lessonRecapService: recapService,
        );
        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        final result = await service.endLesson();

        expect(result.isSuccess, isTrue);
      });
    });

    group('cancelActiveSession surfaces persistence failures', () {
      TutorService serviceWith(TutorSessionRepository tutorSessionRepo) {
        final db = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: fakeQuestionRepo,
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: fakeSessionRepo,
          subjectRepository: SubjectRepository(),
          conversationRepository: conversationRepo,
          tutorSessionRepository: tutorSessionRepo,
        );
        return TutorService(
          database: db,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
        );
      }

      test(
          'failed cancelled-status save returns failure, keeps the manager, '
          'and a retry persists the cancelled status (#1583, #2398)', () async {
        final toggleRepo = ToggleTutorSessionRepository(shouldFail: false);
        final service = serviceWith(toggleRepo);
        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;

        final savesBeforeCancel = toggleRepo.savedSessions.length;
        toggleRepo.shouldFail = true;
        final failed = await service.cancelActiveSession();

        expect(failed.isFailure, isTrue);
        expect(failed.error, isNotNull);
        // State retained: the caller can still retry the discard.
        expect(service.currentManager, same(manager));
        expect(toggleRepo.savedSessions, hasLength(savesBeforeCancel));

        toggleRepo.shouldFail = false;
        final retried = await service.cancelActiveSession();

        expect(retried.isSuccess, isTrue);
        expect(service.currentManager, isNull);
        expect(toggleRepo.savedSessions.last.status, SessionStatus.cancelled);
      });

      test(
          'successful cancel restores a booked scheduled session to planned '
          'and clears the state', () async {
        await fakeSessionRepo.save(
          'scheduled-session-1',
          Session(
            id: 'scheduled-session-1',
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            type: SessionType.tutoring,
            startTime: DateTime.now(),
            completed: false,
          ),
        );
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          scheduledSessionId: 'scheduled-session-1',
          localeName: 'en',
        )).data!;
        expect(
          fakeSessionRepo.savedSessions.last.status,
          SessionStatus.inProgress,
        );

        final result = await tutorService.cancelActiveSession();

        expect(result.isSuccess, isTrue);
        expect(tutorService.currentManager, isNull);
        expect(fakeSessionRepo.savedSessions.last.status, SessionStatus.planned);
        expect(fakeSessionRepo.savedSessions.last.completed, isFalse);
        expect(manager.sessionId, isNotEmpty);
      });

      test(
          'startLesson returns failure and keeps the previous manager when '
          'the previous session cannot be cancelled', () async {
        final toggleRepo = ToggleTutorSessionRepository(shouldFail: false);
        final service = serviceWith(toggleRepo);
        final first = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;

        toggleRepo.shouldFail = true;
        final second = await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        );

        expect(second.isFailure, isTrue);
        // The uncancellable session is not orphaned by overwriting the handle.
        expect(service.currentManager, same(first));
      });
    });

    group('unevaluable exercises skip mastery write-through', () {
      test('evaluator failure creates no question and no attempt', () async {
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: FailingExerciseEvaluator(),
          conversationRepository: conversationRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          masteryRecorder: masteryRecorder,
          learningAnalytics: learningAnalytics,
        );
        final manager = (await service.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('some answer').toList();

        expect(manager.evaluatedExercises, hasLength(1));
        expect(manager.evaluatedExercises.last.evaluable, isFalse);

        final result = await service.endLesson();

        expect(result.isSuccess, isTrue);
        expect(fakeQuestionRepo.createdQuestions, isEmpty);
        expect(masteryRecorder.recordedAttempts, isEmpty);
        expect(masteryService.recordedAttempts, isEmpty);
      });

      test('gradable exercises still record attempts alongside failures',
          () async {
        // Sanity: the shared FakeExerciseEvaluator grades normally, so the
        // skip logic only filters unevaluable entries, not all of them.
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('correct').toList();

        expect(manager.evaluatedExercises.last.evaluable, isTrue);

        await tutorService.endLesson();

        expect(masteryRecorder.recordedAttempts, hasLength(1));
        expect(masteryRecorder.recordedAttempts.first.isCorrect, isTrue);
      });
    });

    group('failed exercise attempt compensation', () {
      test(
        'deletes the persisted question when recording the attempt fails',
        () async {
          final service = TutorService(
            database: database,
            llmService: llmService,
            masteryService: masteryService,
            spacedRepetitionService: FakeSpacedRepetitionService(),
            modelId: 'test-model',
            exerciseEvaluator: exerciseEvaluator,
            conversationRepository: conversationRepo,
            planOrchestrator: FakePlanAdherenceOrchestrator(),
            masteryRecorder: FailingMasteryRecorder(),
            learningAnalytics: learningAnalytics,
          );
          final manager = (await service.startLesson(
            studentId: 'student-1',
            subjectId: 'math',
            topicId: 'topic-1',
            topicTitle: 'Algebra',
            localeName: 'en',
          )).data!;
          await manager.sendMessage('Hello').toList();
          manager.phase = ConversationPhase.exercise;
          await manager.sendMessage('correct').toList();

          expect(manager.evaluatedExercises.last.evaluable, isTrue);

          // endLesson's Result tracks the session save (#1008), not the
          // mastery write-through, so no success assertion here.
          await service.endLesson();

          // The question had to exist while the recorder ran, so it was
          // persisted first and compensated away on failure: no orphan bank
          // question without an attempt/SM-2/mastery state remains (#2109).
          expect(fakeQuestionRepo.deletedQuestionIds, hasLength(1));
          expect(fakeQuestionRepo.createdQuestions, isEmpty);
        },
      );
    });

    group('endLesson session repository', () {
      test('creates a Session entry in session repository', () async {
        final manager = (await tutorService.startLesson(
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'topic-1',
          topicTitle: 'Algebra',
          localeName: 'en',
        )).data!;
        await manager.sendMessage('Hello').toList();

        await tutorService.endLesson();

        expect(fakeSessionRepo.savedSessions.length, equals(1));
        final session = fakeSessionRepo.savedSessions.first;
        expect(session.studentId, equals('student-1'));
        expect(session.subjectId, equals('math'));
        expect(session.topicId, equals('topic-1'));
        expect(session.type, equals(SessionType.tutoring));
        expect(session.completed, isTrue);
        expect(session.sourceId, startsWith('tutor_'));
      });
    });

    group('generateNextTopicLesson', () {
      late FakeLessonRepository fakeLessonRepo;

      setUp(() {
        fakeLessonRepo = FakeLessonRepository();
      });

      test(
          'produces lesson with blocks beyond LessonBlockType.text '
          'when tool is wired', () async {
        masteryService.weakTopicsToReturn = [
          MasteryState(
            studentId: 'student-1',
            topicId: 'weak_topic_id',
            lastAttempt: DateTime.now(),
            lastUpdated: DateTime.now(),
            subjectId: 'math',
          ),
        ];

        final fakeTool = FakePreGenerateLessonTool(
          lessonRepository: fakeLessonRepo,
        );

        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          preGenerateLessonTool: fakeTool,
        );

        final session = TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        );

        final result = await service.generateNextTopicLesson(session);

        // The tool's execute() was invoked with the weak topic info.
        expect(fakeTool.executedArgs, isNotEmpty);
        expect(fakeTool.executedArgs.first['topicId'], equals('weak_topic_id'));
        expect(fakeTool.executedArgs.first['subjectId'], equals('math'));

        // Result map indicates success with block count.
        expect(result['success'], isTrue);
        expect(result['blockCount'], greaterThan(1));

        // The lesson persisted by the tool has blocks beyond text.
        final createdLessons = fakeLessonRepo.createdLessons;
        expect(createdLessons, isNotEmpty);
        final lesson = createdLessons.first;

        final blockTypes = lesson.blocks.map((b) => b.type).toSet();
        expect(blockTypes, contains(LessonBlockType.text));
        expect(blockTypes.any((t) => t != LessonBlockType.text), isTrue);
      });

      test(
        'scans past a topic-less booking and preps the next eligible one',
        () async {
          // A booking without a topicId must not end the scan (#2192 rework):
          // the later booking with a topic is still prepared.
          await fakeSessionRepo.save(
            'sched-no-topic',
            Session(
              id: 'sched-no-topic',
              studentId: 'student-1',
              subjectId: 'chem',
              type: SessionType.tutoring,
              startTime: DateTime.now().add(const Duration(days: 1)),
            ),
          );
          await fakeSessionRepo.save(
            'sched-with-topic',
            Session(
              id: 'sched-with-topic',
              studentId: 'student-1',
              subjectId: 'math',
              topicId: 'sched-topic',
              type: SessionType.tutoring,
              startTime: DateTime.now().add(const Duration(days: 1, hours: 1)),
            ),
          );
          masteryService.weakTopicsToReturn = [
            MasteryState(
              studentId: 'student-1',
              topicId: 'weak_topic_id',
              lastAttempt: DateTime.now(),
              lastUpdated: DateTime.now(),
              subjectId: 'math',
            ),
          ];
          final fakeTool = FakePreGenerateLessonTool(
            lessonRepository: fakeLessonRepo,
          );
          final service = TutorService(
            database: database,
            llmService: llmService,
            masteryService: masteryService,
            spacedRepetitionService: FakeSpacedRepetitionService(),
            modelId: 'test-model',
            exerciseEvaluator: exerciseEvaluator,
            conversationRepository: conversationRepo,
            lessonRepository: fakeLessonRepo,
            planOrchestrator: FakePlanAdherenceOrchestrator(),
            preGenerateLessonTool: fakeTool,
          );

          final result = await service.generateNextTopicLesson(
            TutorSession(
              id: 'session-1',
              studentId: 'student-1',
              subjectId: 'math',
              topicId: 'current-topic',
              topicTitle: 'Current Topic',
              startTime: DateTime.now(),
            ),
          );

          expect(result['success'], isTrue);
          expect(fakeTool.executedArgs, isNotEmpty);
          expect(fakeTool.executedArgs.first['topicId'], equals('sched-topic'));
        },
      );

      test(
        'falls back to the weak topic when every booking lacks a topicId',
        () async {
          // No eligible booking remains -> return null so the weak-topic
          // fallback runs, instead of reporting a fabricated handled skip.
          await fakeSessionRepo.save(
            'sched-no-topic',
            Session(
              id: 'sched-no-topic',
              studentId: 'student-1',
              subjectId: 'chem',
              type: SessionType.tutoring,
              startTime: DateTime.now().add(const Duration(days: 1)),
            ),
          );
          masteryService.weakTopicsToReturn = [
            MasteryState(
              studentId: 'student-1',
              topicId: 'weak_topic_id',
              lastAttempt: DateTime.now(),
              lastUpdated: DateTime.now(),
              subjectId: 'math',
            ),
          ];
          final fakeTool = FakePreGenerateLessonTool(
            lessonRepository: fakeLessonRepo,
          );
          final service = TutorService(
            database: database,
            llmService: llmService,
            masteryService: masteryService,
            spacedRepetitionService: FakeSpacedRepetitionService(),
            modelId: 'test-model',
            exerciseEvaluator: exerciseEvaluator,
            conversationRepository: conversationRepo,
            lessonRepository: fakeLessonRepo,
            planOrchestrator: FakePlanAdherenceOrchestrator(),
            preGenerateLessonTool: fakeTool,
          );

          await service.generateNextTopicLesson(
            TutorSession(
              id: 'session-1',
              studentId: 'student-1',
              subjectId: 'math',
              topicId: 'current-topic',
              topicTitle: 'Current Topic',
              startTime: DateTime.now(),
            ),
          );

          expect(fakeTool.executedArgs, isNotEmpty);
          expect(
            fakeTool.executedArgs.first['topicId'],
            equals('weak_topic_id'),
          );
        },
      );

      test('falls back to placeholder when tool is null', () async {
        masteryService.weakTopicsToReturn = [
          MasteryState(
            studentId: 'student-1',
            topicId: 'weak_topic_id',
            lastAttempt: DateTime.now(),
            lastUpdated: DateTime.now(),
            subjectId: 'math',
          ),
        ];

        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
        );

        final session = TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        );

        final result = await service.generateNextTopicLesson(session);

        expect(result['success'], isTrue);
        expect(result['lessonId'], isNotEmpty);

        final createdLessons = fakeLessonRepo.createdLessons;
        expect(createdLessons, isNotEmpty);
        final lesson = createdLessons.first;

        final blockTypes = lesson.blocks.map((b) => b.type).toSet();
        expect(blockTypes, equals({LessonBlockType.text}));
      });

      test(
          'reports failure without a lesson id when the placeholder lesson '
          'cannot be persisted (#1582)', () async {
        masteryService.weakTopicsToReturn = [
          MasteryState(
            studentId: 'student-1',
            topicId: 'weak_topic_id',
            lastAttempt: DateTime.now(),
            lastUpdated: DateTime.now(),
            subjectId: 'math',
          ),
        ];

        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: FakeFailingLessonRepository(),
          planOrchestrator: FakePlanAdherenceOrchestrator(),
        );

        final session = TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        );

        final result = await service.generateNextTopicLesson(session);

        // An unpersisted lesson must never be announced as prepared: the
        // idle prep would record success and startLesson would find nothing.
        expect(result['success'], isFalse);
        expect(result.containsKey('lessonId'), isFalse);
        expect(result['error'], contains('lesson box unavailable'));
      });
      test(
          'placeholder lesson is stored under the weak topic subject, not the session subject',
          () async {
        // The weakest topic belongs to science while the tutoring session is
        // math: the placeholder must be filed under science so
        // getBySubject/getBySubjectAndTopic find it (#2573).
        masteryService.weakTopicsToReturn = [
          MasteryState(
            studentId: 'student-1',
            topicId: 'cell-structure',
            lastAttempt: DateTime.now(),
            lastUpdated: DateTime.now(),
            subjectId: 'science',
          ),
        ];

        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
        );

        final session = TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        );

        await service.generateNextTopicLesson(session);

        final lesson = fakeLessonRepo.createdLessons.single;
        expect(lesson.subjectId, 'science');
        expect(lesson.subjectId, isNot('math'));
        expect(lesson.topicId, 'cell-structure');
        expect(lesson.blocks, isNotEmpty);
        for (final block in lesson.blocks) {
          expect(block.lessonId, lesson.id);
          expect(block.subjectId, 'science');
        }
      });

      test('returns success without creating lesson when no weak topics',
          () async {
        masteryService.weakTopicsToReturn = [];

        final fakeTool = FakePreGenerateLessonTool(
          lessonRepository: fakeLessonRepo,
        );

        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          preGenerateLessonTool: fakeTool,
        );

        final session = TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        );

        final result = await service.generateNextTopicLesson(session);

        expect(result['success'], isTrue);
        expect(fakeLessonRepo.createdLessons, isEmpty);
        expect(fakeTool.executedArgs, isEmpty);
      });

      test('passes resolved human-readable topicTitle to the prep tool',
          () async {
        // Solidification for teaching-pregen-topic-title-is-topic-id:
        // generateNextTopicLesson must resolve a human-readable title from the
        // TopicRepository (not the bare topicId) before invoking the prep tool,
        // so pre-generated lessons surface with a real label like "Cell
        // Structure" instead of "weak_topic_id".
        masteryService.weakTopicsToReturn = [
          MasteryState(
            studentId: 'student-1',
            topicId: 'weak_topic_id',
            lastAttempt: DateTime.now(),
            lastUpdated: DateTime.now(),
            subjectId: 'math',
          ),
        ];

        final fakeTopicRepo = FakeTopicRepository();
        fakeTopicRepo.setTopic(Topic(
          id: 'weak_topic_id',
          subjectId: 'math',
          title: 'Cell Structure',
          description: '',
          syllabusText: '',
        ));

        final fakeTool = FakePreGenerateLessonTool(
          lessonRepository: fakeLessonRepo,
        );

        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          preGenerateLessonTool: fakeTool,
          topicRepository: fakeTopicRepo,
        );

        final session = TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        );

        await service.generateNextTopicLesson(session);

        expect(fakeTool.executedArgs, isNotEmpty);
        // topicTitle must be the resolved human-readable title, not the bare
        // topicId that was previously passed (tutor_service.dart:547 bug).
        expect(fakeTool.executedArgs.first['topicTitle'],
            equals('Cell Structure'));
        // The persisted lesson's title is also human-readable (the tool
        // stores topicTitle as Lesson.title — lesson_agent_service.dart:62).
        expect(fakeLessonRepo.createdLessons.first.title,
            equals('Cell Structure'));
      });

      test(
          'falls back to labeled topicId when topic title cannot be resolved',
          () async {
        // When the topic is absent from the repository (e.g. not yet
        // catalogued), the title falls back to a clear subject/topic label
        // rather than silently using the bare opaque ID.
        masteryService.weakTopicsToReturn = [
          MasteryState(
            studentId: 'student-1',
            topicId: 'weak_topic_id',
            lastAttempt: DateTime.now(),
            lastUpdated: DateTime.now(),
            subjectId: 'math',
          ),
        ];

        final fakeTopicRepo = FakeTopicRepository(); // empty store

        final fakeTool = FakePreGenerateLessonTool(
          lessonRepository: fakeLessonRepo,
        );

        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          preGenerateLessonTool: fakeTool,
          topicRepository: fakeTopicRepo,
        );

        final session = TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        );

        await service.generateNextTopicLesson(session);

        // Fallback label carries subject context: "math/weak_topic_id".
        expect(fakeTool.executedArgs.first['topicTitle'],
            equals('math/weak_topic_id'));
      });

      test(
          'placeholder lesson uses resolved topic title when tool is null',
          () async {
        // The no-tool placeholder path must also resolve the title (not just
        // the wired-tool path) so degraded environments degrade gracefully
        // without opaque IDs.
        masteryService.weakTopicsToReturn = [
          MasteryState(
            studentId: 'student-1',
            topicId: 'weak_topic_id',
            lastAttempt: DateTime.now(),
            lastUpdated: DateTime.now(),
            subjectId: 'math',
          ),
        ];

        final fakeTopicRepo = FakeTopicRepository();
        fakeTopicRepo.setTopic(Topic(
          id: 'weak_topic_id',
          subjectId: 'math',
          title: 'Cell Structure',
          description: '',
          syllabusText: '',
        ));

        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          topicRepository: fakeTopicRepo,
        );

        final session = TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        );

        final result = await service.generateNextTopicLesson(session);

        expect(result['success'], isTrue);
        final lesson = fakeLessonRepo.createdLessons.first;
        expect(lesson.title, equals('Cell Structure'));
        expect(lesson.blocks.first.content, contains('Cell Structure'));
      });

      test('prepares the soonest upcoming scheduled lesson and links it ready',
          () async {
        // Vision Next-Term §4.1: off-period prep must target the lesson that
        // is actually booked, not an unrelated weak topic, and it must write
        // the result back to the session so startLesson can consume it.
        masteryService.weakTopicsToReturn = [
          MasteryState(
            studentId: 'student-1',
            topicId: 'weak_topic_id',
            lastAttempt: DateTime.now(),
            lastUpdated: DateTime.now(),
            subjectId: 'math',
          ),
        ];
        await fakeSessionRepo.save(
          'sched-next',
          Session(
            id: 'sched-next',
            studentId: 'student-1',
            subjectId: 'chem',
            topicId: 'sched-topic',
            type: SessionType.tutoring,
            startTime: DateTime.now().add(const Duration(days: 1)),
            plannedDurationMinutes: 45,
            tutorMetadata: const TutorMetadata(topicTitle: 'Electrolysis'),
          ),
        );

        final fakeTool = FakePreGenerateLessonTool(
          lessonRepository: fakeLessonRepo,
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          preGenerateLessonTool: fakeTool,
        );

        final session = TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        );

        final result = await service.generateNextTopicLesson(session);

        expect(result['success'], isTrue);
        // The scheduled lesson's topic wins over the weak-topic fallback.
        expect(fakeTool.executedArgs.first['topicId'], equals('sched-topic'));
        expect(fakeTool.executedArgs.first['subjectId'], equals('chem'));
        expect(
          fakeTool.executedArgs.first['topicTitle'],
          equals('Electrolysis'),
        );

        // The session is now lesson-ready with the generated lesson id.
        final linked = (await fakeSessionRepo.get('sched-next')).data!;
        expect(linked.lessonReady, isTrue);
        expect(linked.lessonIds, contains(result['lessonId']));
      });

      test('reports failure and leaves the booking not-ready when linking the '
          'prepared lesson fails (#2101)', () async {
        // #2101 acceptance: "Unit test with a failing repository". The lesson
        // is generated but the booking link cannot be persisted: the prep task
        // must fail (never report success), carry the orphan lesson id so the
        // retry/portal can see it, and leave the booking not lesson-ready.
        await fakeSessionRepo.save(
          'sched-fail',
          Session(
            id: 'sched-fail',
            studentId: 'student-1',
            subjectId: 'chem',
            topicId: 'sched-topic',
            type: SessionType.tutoring,
            startTime: DateTime.now().add(const Duration(days: 1)),
            plannedDurationMinutes: 45,
            lessonReady: false,
            tutorMetadata: const TutorMetadata(topicTitle: 'Electrolysis'),
          ),
        );
        fakeSessionRepo.shouldFailSave = true;
        addTearDown(() => fakeSessionRepo.shouldFailSave = false);

        final fakeTool = FakePreGenerateLessonTool(
          lessonRepository: fakeLessonRepo,
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          preGenerateLessonTool: fakeTool,
        );

        final session = TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        );

        final result = await service.generateNextTopicLesson(session);

        expect(result['success'], isFalse);
        final lessonId = result['lessonId'];
        expect(lessonId, isA<String>());
        // The orphan id is the lesson that really was generated.
        expect(
          fakeLessonRepo.createdLessons.map((lesson) => lesson.id),
          contains(lessonId),
        );
        // The failed link write persisted nothing: the booking stays planned
        // and not lesson-ready.
        final stored = (await fakeSessionRepo.get('sched-fail')).data!;
        expect(stored.lessonReady, isFalse);
        expect(stored.lessonIds, isNot(contains(lessonId)));
      });

      test(
          'startLesson consumes the prepared scheduled lesson without live '
          'plan generation', () async {
        await fakeSessionRepo.save(
          'sched-next',
          Session(
            id: 'sched-next',
            studentId: 'student-1',
            subjectId: 'chem',
            topicId: 'sched-topic',
            type: SessionType.tutoring,
            startTime: DateTime.now().add(const Duration(days: 1)),
            plannedDurationMinutes: 45,
            tutorMetadata: const TutorMetadata(topicTitle: 'Electrolysis'),
          ),
        );
        final fakeTool = FakePreGenerateLessonTool(
          lessonRepository: fakeLessonRepo,
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          preGenerateLessonTool: fakeTool,
        );
        await service.generateNextTopicLesson(TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'chem',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        ));

        final callsBefore = llmService.chatCalls;
        await service.startLesson(
          studentId: 'student-1',
          subjectId: 'chem',
          topicId: 'sched-topic',
          topicTitle: 'Electrolysis',
          durationMinutes: 45,
          scheduledSessionId: 'sched-next',
          localeName: 'en',
        );

        // The pre-built blocks are adopted verbatim and the live lesson-plan
        // LLM call is skipped — off-period tokens are actually consumed.
        expect(service.currentLessonBlocks, isNotNull);
        expect(
          service.currentLessonBlocks!.map((b) => b.content),
          contains('Key concepts: Electrolysis'),
        );
        expect(llmService.chatCalls - callsBefore, equals(0));
      });

      test(
          'skips prep when the soonest scheduled lesson is already prepared',
          () async {
        // Already prepared ahead of time — do not spend duplicate tokens.
        masteryService.weakTopicsToReturn = [
          MasteryState(
            studentId: 'student-1',
            topicId: 'weak_topic_id',
            lastAttempt: DateTime.now(),
            lastUpdated: DateTime.now(),
            subjectId: 'math',
          ),
        ];
        await fakeSessionRepo.save(
          'sched-ready',
          Session(
            id: 'sched-ready',
            studentId: 'student-1',
            subjectId: 'chem',
            topicId: 'sched-topic',
            type: SessionType.tutoring,
            startTime: DateTime.now().add(const Duration(days: 1)),
            lessonIds: const ['already-prepared'],
            lessonReady: true,
          ),
        );
        final fakeTool = FakePreGenerateLessonTool(
          lessonRepository: fakeLessonRepo,
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          preGenerateLessonTool: fakeTool,
        );

        final result = await service.generateNextTopicLesson(TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'chem',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        ));

        expect(result['success'], isTrue);
        expect(result['skipped'], isTrue);
        expect(fakeTool.executedArgs, isEmpty);
        expect(fakeLessonRepo.createdLessons, isEmpty);
      });

      test('ignores past scheduled lessons and falls back to weak topic prep',
          () async {
        masteryService.weakTopicsToReturn = [
          MasteryState(
            studentId: 'student-1',
            topicId: 'weak_topic_id',
            lastAttempt: DateTime.now(),
            lastUpdated: DateTime.now(),
            subjectId: 'math',
          ),
        ];
        await fakeSessionRepo.save(
          'sched-past',
          Session(
            id: 'sched-past',
            studentId: 'student-1',
            subjectId: 'chem',
            topicId: 'past-topic',
            type: SessionType.tutoring,
            startTime: DateTime.now().subtract(const Duration(days: 1)),
          ),
        );
        final fakeTool = FakePreGenerateLessonTool(
          lessonRepository: fakeLessonRepo,
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          preGenerateLessonTool: fakeTool,
        );

        await service.generateNextTopicLesson(TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'math',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        ));

        expect(
          fakeTool.executedArgs.first['topicId'],
          equals('weak_topic_id'),
        );
      });

      test(
          'does not clobber a scheduled lesson the student started during prep',
          () async {
        // #4003: the prep generation call can outlive the student tapping
        // start. The pre-call snapshot (planned, no endTime) must never be
        // saved back over the live row.
        final planned = Session(
          id: 'sched-race',
          studentId: 'student-1',
          subjectId: 'chem',
          topicId: 'sched-topic',
          type: SessionType.tutoring,
          startTime: DateTime.now().add(const Duration(hours: 1)),
          plannedDurationMinutes: 45,
          lessonReady: false,
          tutorMetadata: const TutorMetadata(topicTitle: 'Electrolysis'),
        );
        await fakeSessionRepo.save('sched-race', planned);
        final startedAt = DateTime.now();
        final inProgress = planned.copyWith(
          status: SessionStatus.inProgress,
          endTime: startedAt,
          actualDurationMs: 90000,
        );
        final fakeTool = RacingPreGenerateLessonTool(
          lessonRepository: fakeLessonRepo,
          onExecute: () async {
            await fakeSessionRepo.save('sched-race', inProgress);
          },
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          preGenerateLessonTool: fakeTool,
        );

        final result = await service.generateNextTopicLesson(TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'chem',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        ));

        expect(result['success'], isTrue);
        final stored = (await fakeSessionRepo.get('sched-race')).data!;
        expect(stored.status, SessionStatus.inProgress);
        expect(stored.endTime, equals(startedAt));
        expect(stored.actualDurationMs, equals(90000));
        expect(stored.lessonReady, isFalse);
      });

      test(
          'does not clobber a scheduled lesson the student finished during prep',
          () async {
        final planned = Session(
          id: 'sched-race-done',
          studentId: 'student-1',
          subjectId: 'chem',
          topicId: 'sched-topic',
          type: SessionType.tutoring,
          startTime: DateTime.now().add(const Duration(hours: 1)),
          plannedDurationMinutes: 45,
          lessonReady: false,
          tutorMetadata: const TutorMetadata(topicTitle: 'Electrolysis'),
        );
        await fakeSessionRepo.save('sched-race-done', planned);
        final finishedAt = DateTime.now();
        final finished = planned.copyWith(
          status: SessionStatus.completed,
          completed: true,
          endTime: finishedAt,
          actualDurationMs: 2400000,
        );
        final fakeTool = RacingPreGenerateLessonTool(
          lessonRepository: fakeLessonRepo,
          onExecute: () async {
            await fakeSessionRepo.save('sched-race-done', finished);
          },
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          preGenerateLessonTool: fakeTool,
        );

        final result = await service.generateNextTopicLesson(TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'chem',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        ));

        expect(result['success'], isTrue);
        final stored = (await fakeSessionRepo.get('sched-race-done')).data!;
        expect(stored.status, SessionStatus.completed);
        expect(stored.completed, isTrue);
        expect(stored.endTime, equals(finishedAt));
        expect(stored.actualDurationMs, equals(2400000));
        expect(stored.lessonReady, isFalse);
      });

      test('links onto the freshly read planned row, keeping a reschedule',
          () async {
        // Even when the row is still planned, the link must merge into the
        // current row so a concurrent reschedule is not reverted (#4003).
        final planned = Session(
          id: 'sched-moved',
          studentId: 'student-1',
          subjectId: 'chem',
          topicId: 'sched-topic',
          type: SessionType.tutoring,
          startTime: DateTime.now().add(const Duration(hours: 1)),
          plannedDurationMinutes: 45,
          lessonReady: false,
          tutorMetadata: const TutorMetadata(topicTitle: 'Electrolysis'),
        );
        await fakeSessionRepo.save('sched-moved', planned);
        final moved = planned.copyWith(
          startTime: DateTime.now().add(const Duration(hours: 3)),
          plannedDurationMinutes: 60,
        );
        final fakeTool = RacingPreGenerateLessonTool(
          lessonRepository: fakeLessonRepo,
          onExecute: () async {
            await fakeSessionRepo.save('sched-moved', moved);
          },
        );
        final service = TutorService(
          database: database,
          llmService: llmService,
          masteryService: masteryService,
          spacedRepetitionService: FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: exerciseEvaluator,
          conversationRepository: conversationRepo,
          lessonRepository: fakeLessonRepo,
          planOrchestrator: FakePlanAdherenceOrchestrator(),
          preGenerateLessonTool: fakeTool,
        );

        final result = await service.generateNextTopicLesson(TutorSession(
          id: 'session-1',
          studentId: 'student-1',
          subjectId: 'chem',
          topicId: 'current-topic',
          topicTitle: 'Current Topic',
          startTime: DateTime.now(),
        ));

        expect(result['success'], isTrue);
        final stored = (await fakeSessionRepo.get('sched-moved')).data!;
        expect(stored.lessonReady, isTrue);
        expect(stored.lessonIds, contains(result['lessonId']));
        expect(stored.startTime, equals(moved.startTime));
        expect(stored.plannedDurationMinutes, equals(60));
      });
    });
  });
}
