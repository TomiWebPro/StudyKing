import 'dart:async';

import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/features/planner/data/repositories/roadmap_repository.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_context_repository.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import 'package:studyking/features/practice/data/repositories/question_evaluation_repository.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/features/teaching/services/conversation_intent_resolver.dart';
import 'package:studyking/features/teaching/services/conversation_phase.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_feedback_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';

class FakePlanRepository extends PlanRepository {
  final Map<String, PersonalLearningPlan> _storage = {};
  bool failOnInit = false;

  void addPlan(PersonalLearningPlan plan) {
    _storage[plan.studentId] = plan;
  }

  @override
  Future<Result<void>> init() async {
    if (failOnInit) throw Exception('Init failed');
    return Result.success(null);
  }

  @override
  Future<Result<void>> savePlan(PersonalLearningPlan plan) async {
    _storage[plan.studentId] = plan;
    return Result.success(null);
  }

  @override
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async {
    return Result.success(_storage[studentId]);
  }

  @override
  Future<Result<bool>> hasPlan(String studentId) async {
    return Result.success(_storage.containsKey(studentId));
  }

  @override
  Future<Result<List<PersonalLearningPlan>>> getAllPlans() async {
    return Result.success(_storage.values.toList());
  }

  @override
  Future<Result<void>> deletePlan(String studentId) async {
    _storage.remove(studentId);
    return Result.success(null);
  }
}

class FakeMasteryGraphRepository extends MasteryGraphRepository {
  final Map<String, MasteryState> _masteryStates = {};
  bool failOnGenerate = false;
  Completer<Result<List<MasteryState>>>? generateCompleter;

  FakeMasteryGraphRepository()
      : super(
          masteryStateRepo: null,
          questionMasteryRepo: null,
          topicDependencyRepo: null,
          questionEvaluationRepo: null,
        );

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllMasteryStates(String studentId) async {
    if (generateCompleter != null) {
      return generateCompleter!.future;
    }
    if (failOnGenerate) {
      return Result.failure('Simulated generation error');
    }
    return Result.success(
      _masteryStates.values.where((s) => s.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<List<TopicDependency>>> getAllDependencies() async {
    return Result.success([]);
  }

  @override
  Future<Result<MasteryState>> getMasteryState(String studentId, String topicId, {String? subjectId}) async {
    final key = '${studentId}_$topicId';
    if (_masteryStates.containsKey(key)) {
      return Result.success(_masteryStates[key]!);
    }
    final state = MasteryState.initial(studentId: studentId, topicId: topicId);
    _masteryStates[key] = state;
    return Result.success(state);
  }
}

class FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> _topics = {};
  bool shouldThrow = false;

  void addTopic(Topic topic) => _topics[topic.id] = topic;

  void removeTopic(String id) => _topics.remove(id);

  @override
  Future<Result<void>> init() async {
    return Result.success(null);
  }

  @override
  Future<Result<Topic?>> get(String id) async {
    if (shouldThrow) throw Exception('Topic error');
    return Result.success(_topics[id]);
  }

  @override
  Future<Result<List<Topic>>> getAll() async =>
      Result.success(_topics.values.toList());
}

/// A [FakeTopicRepository] pre-seeded with `topicId -> subjectId` entries, so
/// tools that resolve LLM-supplied topic ids (e.g. ScheduleLessonTool) can be
/// wired in integration tests without repeating [Topic] boilerplate.
FakeTopicRepository seededTopicRepository(Map<String, String> topicToSubject) {
  final repo = FakeTopicRepository();
  topicToSubject.forEach((topicId, subjectId) {
    repo.addTopic(Topic(
      id: topicId,
      subjectId: subjectId,
      title: topicId,
      description: '',
      syllabusText: '',
    ));
  });
  return repo;
}

class FakeRoadmapRepository extends RoadmapRepository {
  final Map<String, RoadmapModel> _storage = {};
  bool failOnInit = false;
  bool failOnGet = false;
  bool failOnSave = false;
  Completer<void>? loadCompleter;

  @override
  Future<Result<void>> init() async {
    if (failOnInit) throw Exception('Init failed');
    if (loadCompleter != null) await loadCompleter!.future;
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveRoadmap(RoadmapModel roadmap) async {
    if (failOnSave) throw Exception('Save failed');
    _storage[roadmap.id] = roadmap;
    return Result.success(null);
  }

  @override
  Future<Result<RoadmapModel?>> loadRoadmap(String id) async {
    return Result.success(_storage[id]);
  }

  @override
  Future<Result<List<RoadmapModel>>> getRoadmapsByStudent(String studentId) async {
    if (loadCompleter != null) await loadCompleter!.future;
    if (failOnGet) throw Exception('Get failed');
    return Result.success(
      _storage.values
          .where((r) => r.studentId == studentId)
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
    );
  }

  @override
  Future<Result<List<RoadmapModel>>> getAllRoadmaps() async {
    return Result.success(_storage.values.toList());
  }

  @override
  Future<Result<void>> deleteRoadmap(String id) async {
    _storage.remove(id);
    return Result.success(null);
  }
}

class FakeTutorSessionRepository extends TutorSessionRepository {
  final Map<String, TutorSession> _storage = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> saveSession(TutorSession session) async {
    _storage[session.id] = session;
    return Result.success(null);
  }

  @override
  Future<Result<TutorSession?>> getSession(String id) async {
    return Result.success(_storage[id]);
  }

  @override
  Future<Result<List<TutorSession>>> getStudentSessions(String studentId) async {
    return Result.success(
      _storage.values
          .where((s) => s.studentId == studentId)
          .toList(),
    );
  }

  @override
  Future<Result<List<TutorSession>>> getActiveSessions(String studentId) async {
    return Result.success(
      _storage.values
          .where((s) => s.studentId == studentId)
          .toList(),
    );
  }
}

class FakePendingActionRepository extends PendingActionRepository {
  final Map<String, PendingActionModel> _storage = {};

  void addAction(PendingActionModel action) {
    _storage[action.id] = action;
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<PendingActionModel>>> getPending(String studentId) async {
    return Result.success(_storage.values
        .where((a) => a.studentId == studentId && a.status == 'pending')
        .toList());
  }

  @override
  Future<Result<PendingActionModel?>> get(String id) async {
    return Result.success(_storage[id]);
  }

  @override
  Future<Result<void>> markCompleted(String id) async {
    final action = _storage[id];
    if (action != null) {
      _storage[id] = action.copyWith(status: 'completed');
    }
    return Result.success(null);
  }

  @override
  Future<Result<void>> markExecuting(String id) async {
    final action = _storage[id];
    if (action == null) {
      return Result.failure('Pending action $id not found');
    }
    if (action.status != 'pending') {
      return Result.failure(
          'Pending action $id is not pending (status: ${action.status})');
    }
    _storage[id] = action.copyWith(status: 'executing');
    return Result.success(null);
  }

  @override
  Future<Result<void>> markPending(String id) async {
    final action = _storage[id];
    if (action == null) {
      return Result.failure('Pending action $id not found');
    }
    if (action.status != 'executing') {
      return Result.failure(
          'Pending action $id is not executing (status: ${action.status})');
    }
    _storage[id] = action.copyWith(status: 'pending');
    return Result.success(null);
  }

  @override
  Future<Result<void>> markExecutedUnconfirmed(String id) async {
    final action = _storage[id];
    if (action == null) {
      return Result.failure('Pending action $id not found');
    }
    if (action.status != 'executing') {
      return Result.failure(
          'Pending action $id is not executing (status: ${action.status})');
    }
    _storage[id] = action.copyWith(status: 'executed-unconfirmed');
    return Result.success(null);
  }

  @override
  Future<Result<void>> markRejected(String id) async {
    final action = _storage[id];
    if (action == null) {
      return Result.failure('Pending action $id not found');
    }
    if (action.status != 'pending') {
      return Result.failure(
          'Pending action $id is not pending (status: ${action.status})');
    }
    _storage[id] = action.copyWith(status: 'rejected');
    return Result.success(null);
  }
}

class FakePlanAdherenceOrchestrator extends PlanAdherenceOrchestrator {
  FakePlanAdherenceOrchestrator()
      : super(
          adherenceRepository: null,
          planRepository: null,
          planService: null,
          masteryService: null,
          l10n: null,
        );

  @override
  Future<Result<AdherenceDeviation>> checkAdherence(String studentId) async {
    return Result.success(const AdherenceDeviation());
  }

  @override
  Future<Result<Map<String, dynamic>>> getAdherenceReport(String studentId) async {
    return Result.success({'totalDays': 0, 'averageAdherence': 1.0, 'lowAdherenceDays': 0, 'weeklyTrend': <double>[]});
  }

  @override
  Future<Result<void>> recordActivity({required String studentId, required int actualMinutes, int actualQuestions = 0, String? planId, Set<AdherenceDimension>? reportedDimensions }) async {
    return Result.success(null);
  }

  @override
  Future<Result<PersonalLearningPlan?>> suggestRegeneration({required String studentId, double? adjustmentFactor}) async {
    return Result.success(null);
  }
}

class FakeSessionRepository extends SessionRepository {
  final List<Session> sessions = [];
  bool throwOnSave = false;
  bool throwOnDelete = false;

  FakeSessionRepository({List<Session>? seed}) {
    if (seed != null) {
      sessions.addAll(seed);
    }
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Session>>> getAll() async {
    return Result.success(List.from(sessions));
  }

  @override
  @override
  Future<Result<void>> save(String key, Session session) async {
    if (throwOnSave) throw Exception('save failed');
    sessions.removeWhere((s) => s.id == session.id);
    sessions.add(session);
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String id) async {
    if (throwOnDelete) throw Exception('delete failed');
    sessions.removeWhere((s) => s.id == id);
    return Result.success(null);
  }

  @override
  Future<Result<Session?>> get(String id) async {
    try {
      final session = sessions.where((s) => s.id == id).firstOrNull;
      return Result.success(session);
    } catch (_) {
      return Result.success(null);
    }
  }

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async {
    final allResult = await getAll();
    if (allResult.isFailure) return Result.failure(allResult.error);
    final start = DateTime(date.year, date.month, date.day);
    final end = start.add(const Duration(days: 1));
    return Result.success(allResult.data!
        .where((s) =>
            s.startTime.isAfter(start.subtract(const Duration(seconds: 1))) &&
            s.startTime.isBefore(end))
        .toList());
  }

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async {
    final allResult = await getAll();
    if (allResult.isFailure) return Result.failure(allResult.error);
    return Result.success(
      allResult.data!.where((s) => s.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async {
    final todayResult = await getByDate(studentId, DateTime.now());
    if (todayResult.isFailure) return Result.failure(todayResult.error);
    return Result.success(
      todayResult.data!.fold<int>(0, (sum, s) => sum + s.actualDurationMs),
    );
  }
}

class FakeAttemptRepository extends AttemptRepository {
  final List<StudentAttempt> _attempts = [];
  bool throwOnGet = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  void addAttempt(StudentAttempt attempt) {
    _attempts.add(attempt);
  }

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    if (throwOnGet) throw Exception('AttemptRepository error');
    return Result.success(_attempts.where((a) => a.studentId == studentId).toList());
  }

  @override
  Future<Result<List<StudentAttempt>>> getByStudentAndSubject(
    String studentId,
    String subjectId,
  ) async {
    return Result.success(
      _attempts
          .where((a) => a.studentId == studentId && a.subjectId == subjectId)
          .toList(),
    );
  }

  @override
  Future<Result<List<StudentAttempt>>> getByQuestion(String questionId) async {
    return Result.success(_attempts.where((a) => a.questionId == questionId).toList());
  }

  @override
  Future<Result<List<StudentAttempt>>> getBySubject(String subjectId) async {
    return Result.success(_attempts.where((a) => a.subjectId == subjectId).toList());
  }

  @override
  Future<Result<Map<String, dynamic>>> getSubjectStats(String subjectId) async {
    final attemptsResult = await getBySubject(subjectId);
    if (attemptsResult.isFailure) return Result.failure(attemptsResult.error);
    final attempts = attemptsResult.data!;
    final correct = attempts.where((a) => a.isCorrect).length;
    return Result.success({
      'total': attempts.length,
      'correct': correct,
      'incorrect': attempts.length - correct,
      'accuracy': attempts.isNotEmpty ? correct / attempts.length : 0.0,
    });
  }

  @override
  Future<Result<void>> create(StudentAttempt attempt) async {
    _attempts.add(attempt);
    return Result.success(null);
  }
}

class FakeEngagementNudgeRepository extends EngagementNudgeRepository {
  FakeEngagementNudgeRepository({DateTime Function()? now})
      : _now = now ?? DateTime.now;

  /// Clock used by date-filtered reads; defaults to the real clock like the
  /// repository it stands in for.
  final DateTime Function() _now;
  final List<EngagementNudgeModel> nudges = [];

  List<EngagementNudgeModel> _byStudentNewestFirst(String studentId) {
    return nudges.where((n) => n.studentId == studentId).toList()
      ..sort((a, b) => b.sentAt.compareTo(a.sentAt));
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(EngagementNudgeModel nudge) async {
    nudges.add(nudge);
    return Result.success(null);
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByStudent(String studentId) async {
    return Result.success(_byStudentNewestFirst(studentId));
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getRecentByStudent(
    String studentId, {
    int limit = 10,
  }) async {
    return Result.success(_byStudentNewestFirst(studentId).take(limit).toList());
  }

  @override
  Future<Result<int>> getTodayCount(String studentId) async {
    final today = _now();
    return Result.success(
      nudges
          .where((n) => n.studentId == studentId && n.sentAt.isSameDay(today))
          .length,
    );
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getUnactedByStudent(
      String studentId) async {
    return Result.success(
      _byStudentNewestFirst(studentId)
          .where((n) => !n.wasActedUpon)
          .toList(),
    );
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByType(
      String studentId, String nudgeType) async {
    return Result.success(
      _byStudentNewestFirst(studentId)
          .where((n) => n.nudgeType == nudgeType)
          .toList(),
    );
  }

  @override
  Future<Result<void>> markActedUpon(String id) async {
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
  Future<Result<void>> deleteOld(int daysOld) async {
    final cutoff = DateTime.now().subtract(Duration(days: daysOld));
    nudges.removeWhere((n) => n.sentAt.isBefore(cutoff));
    return Result.success(null);
  }
}

class FakeQuestionRepository extends QuestionRepository {
  final List<Question> _questions = [];

  FakeQuestionRepository({List<Question>? seed}) {
    if (seed != null) {
      _questions.addAll(seed);
    }
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async =>
      Result.success(List.from(_questions));

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    return Result.success(
      _questions.where((q) => q.subjectId == subjectId).toList(),
    );
  }

  @override
  Future<Result<List<Question>>> getByTopic(String topicId) async {
    return Result.success(
      _questions.where((q) => q.topicId == topicId).toList(),
    );
  }

  @override
  Future<Result<void>> create(Question question) async {
    _questions.add(question);
    return Result.success(null);
  }
}

class FakeLessonRepository extends LessonRepository {}

class FakeSubjectRepository extends SubjectRepository {}

class FakeConversationRepository extends ConversationRepository {}

class FakeFlashcardRepository extends FlashcardRepository {
  @override
  Future<Result<List<Flashcard>>> getAll() async => Result.success(const []);
}

class FakeLessonFeedbackRepository extends LessonFeedbackRepository {
  @override
  Future<Result<List<LessonFeedbackModel>>> getAll() async =>
      Result.success(const []);
}

/// [DatabaseService] wired to null-object fakes so widget tests never
/// construct real Hive-backed repositories (#1644).
DatabaseService fakeDatabaseService({
  TutorSessionRepository? tutorSessionRepository,
}) =>
    DatabaseService(
      topicRepository: FakeTopicRepository(),
      questionRepository: FakeQuestionRepository(),
      attemptRepository: FakeAttemptRepository(),
      lessonRepository: FakeLessonRepository(),
      sessionRepository: FakeSessionRepository(),
      subjectRepository: FakeSubjectRepository(),
      conversationRepository: FakeConversationRepository(),
      tutorSessionRepository:
          tutorSessionRepository ?? FakeTutorSessionRepository(),
    );

/// Null-object repositories so services with nullable constructor
/// parameters (e.g. [MasteryGraphService]) can be built in tests without
/// silently constructing real Hive-backed repositories (#1644).
class FakeMasteryStateRepository extends MasteryStateRepository {}

class FakeQuestionMasteryStateRepository extends QuestionMasteryStateRepository {}

class FakeTopicDependencyRepository extends TopicDependencyRepository {}

class FakeQuestionEvaluationRepository extends QuestionEvaluationRepository {}

class FakePlanAdherenceRepository extends PlanAdherenceRepository {}

class FakePlanContextRepository extends PlanContextRepository {}

/// Fake for PlannerService used across mentor and planner tests.
class FakeStudentIdService extends StudentIdService {
  String _studentId = 'test-student';
  bool initCalled = false;
  bool shouldFail = false;

  void setShouldFail(bool value) => shouldFail = value;

  @override
  Future<Result<void>> init() async {
    initCalled = true;
    return Result.success(null);
  }

  @override
  Result<String> getStudentId() => shouldFail
      ? Result.failure('student id unavailable')
      : Result.success(_studentId);

  /// Synchronous test seed for the fake identity; production callers must
  /// await the async [setStudentId] persistence path (#588).
  void seedStudentId(String id) => _studentId = id;

  @override
  Future<Result<void>> setStudentId(String id) async {
    _studentId = id;
    return Result.success(null);
  }
}

class FakePlannerService {
  bool loadExistingPlanCalled = false;
  bool loadRoadmapsCalled = false;
  bool loadPendingActionsCalled = false;
  bool getScheduledLessonsCalled = false;
  bool checkAdherenceCalled = false;
  bool hasSchedulingConflictCalled = false;
  bool scheduleLessonCalled = false;

  /// Lessons already on the calendar; conflict checks overlap against these.
  final List<Session> existingLessons = [];

  /// Payloads passed to [scheduleLesson], in call order.
  final List<Map<String, dynamic>> scheduledLessons = [];

  /// Last arguments seen by [hasSchedulingConflict] / [scheduleLesson].
  String? lastConflictStudentId;
  DateTime? lastConflictWindowStart;
  DateTime? lastConflictWindowEnd;
  String? lastScheduledStudentId;

  Future<Result<PersonalLearningPlan?>> loadExistingPlan(String studentId) async {
    loadExistingPlanCalled = true;
    return Result.success(null);
  }

  Future<Result<List<RoadmapModel>>> loadRoadmaps(String studentId) async {
    loadRoadmapsCalled = true;
    return Result.success([]);
  }

  Future<Result<List<PendingActionModel>>> loadPendingActions(String studentId) async {
    loadPendingActionsCalled = true;
    return Result.success([]);
  }

  Future<Result<List<Session>>> getScheduledLessons() async {
    getScheduledLessonsCalled = true;
    // The repository read is not student-scoped any more on master; the fake
    // returns everything seeded so callers filter by student when they care.
    return Result.success(existingLessons.toList());
  }

  Future<Result<AdherenceDeviation?>> checkAdherence(String studentId) async {
    checkAdherenceCalled = true;
    return Result.success(null);
  }

  /// Mirrors the real conflict gate: the [start]/[end] window is honoured
  /// (overlap is half-open, [start] inclusive, [end] exclusive) instead of
  /// being ignored.
  Future<Result<bool>> hasSchedulingConflict(String studentId, DateTime start, DateTime end) async {
    hasSchedulingConflictCalled = true;
    lastConflictStudentId = studentId;
    lastConflictWindowStart = start;
    lastConflictWindowEnd = end;
    final conflict = existingLessons.any((s) {
      if (s.studentId != studentId) return false;
      final lessonEnd = s.endTime ??
          s.startTime.add(s.plannedDuration ?? const Duration(minutes: 60));
      return s.startTime.isBefore(end) && lessonEnd.isAfter(start);
    });
    return Result.success(conflict);
  }

  /// Mirrors the real booking path: the payload and student are recorded,
  /// so tests can assert what was scheduled instead of the fake discarding it.
  Future<Result<bool>> scheduleLesson(String studentId, Map<String, dynamic> lesson) async {
    scheduleLessonCalled = true;
    lastScheduledStudentId = studentId;
    scheduledLessons.add(lesson);
    return Result.success(false);
  }
}

class FakeMasteryGraphService {
  bool getWeakTopicsCalled = false;
  bool getAtRiskQuestionsCalled = false;

  /// Seedable data; reads are scoped by student (and subject for weak topics)
  /// exactly like the real service.
  final List<MasteryState> masteryStates = [];
  final List<QuestionMasteryState> atRiskStates = [];

  String? lastWeakTopicsStudentId;
  String? lastWeakTopicsSubjectId;
  String? lastAtRiskQuestionsStudentId;

  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    getWeakTopicsCalled = true;
    lastWeakTopicsStudentId = studentId;
    lastWeakTopicsSubjectId = subjectId;
    return Result.success(
      masteryStates
          .where((s) =>
              s.studentId == studentId &&
              (subjectId == null || s.subjectId == subjectId))
          .toList(),
    );
  }

  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(String studentId) async {
    getAtRiskQuestionsCalled = true;
    lastAtRiskQuestionsStudentId = studentId;
    return Result.success(
      atRiskStates.where((s) => s.studentId == studentId).toList(),
    );
  }
}

class FakeProgressTracker {
  bool getOverallStatsCalled = false;
  bool getRecommendationsCalled = false;
  bool getBadgesCalled = false;

  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId, {DateTime? weekStart}) async {
    getOverallStatsCalled = true;
    return Result.success({'accuracy': 0.0, 'totalAttempts': 0});
  }

  Future<Result<List<Map<String, dynamic>>>> getRecommendations(String studentId) async {
    getRecommendationsCalled = true;
    return Result.success([]);
  }

  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async {
    getBadgesCalled = true;
    return Result.success([]);
  }
}

/// Hand-written fake [ConversationIntentResolver] returning scripted
/// structured decisions per call (#2792). The LLM judgement/JSON parsing is
/// exercised in conversation_intent_resolver_test.dart via a scripted fake
/// LLM; manager tests only need the structured outcome.
class FakeConversationIntentResolver implements ConversationIntentResolver {
  final List<ConversationIntentDecision> _studentDecisions = [];
  final List<ConversationIntentDecision> _tutorReplyDecisions = [];

  /// Every student message classified, in call order.
  final List<String> studentMessages = [];

  /// Every tutor reply classified, in call order.
  final List<String> tutorReplies = [];

  /// Every `previousTutorReply` passed to [classifyStudentMessage], in call
  /// order (null entries included), so tests can prove the folded reply was
  /// sent to the model (#3471).
  final List<String?> previousTutorReplies = [];

  int studentCallCount = 0;
  int tutorReplyCallCount = 0;
  ConversationPhase? lastPhase;
  String? lastPendingExerciseQuestion;
  String? lastCurrentSyllabusTitle;
  String lastLocaleName = 'en';

  /// When true, [classifyStudentMessage] throws instead of returning a
  /// decision, exercising the manager's defensive catch (#2792).
  bool throwOnStudentMessage = false;

  /// When true, [classifyTutorReply] throws instead of returning a decision.
  bool throwOnTutorReply = false;

  /// Number of upcoming [classifyTutorReply] calls that return a failure
  /// instead of a decision (#3473); decrements on each failed call.
  int failTutorReplyTimes = 0;

  /// Queues the decision the next student-message classification returns.
  void scriptStudent(ConversationIntentDecision decision) =>
      _studentDecisions.add(decision);

  /// Queues the decision the next tutor-reply classification returns.
  void scriptTutorReply(ConversationIntentDecision decision) =>
      _tutorReplyDecisions.add(decision);

  @override
  Future<Result<ConversationIntentDecision>> classifyStudentMessage({
    required String message,
    required ConversationPhase phase,
    String? pendingExerciseQuestion,
    String? previousTutorReply,
    String? currentSyllabusTitle,
    String localeName = 'en',
  }) async {
    studentCallCount++;
    studentMessages.add(message);
    previousTutorReplies.add(previousTutorReply);
    lastPhase = phase;
    lastPendingExerciseQuestion = pendingExerciseQuestion;
    lastCurrentSyllabusTitle = currentSyllabusTitle;
    lastLocaleName = localeName;
    if (throwOnStudentMessage) {
      throw StateError('student intent classification failed');
    }
    return Result.success(
      _studentDecisions.isEmpty
          ? ConversationIntentDecision.none
          : _studentDecisions.removeAt(0),
    );
  }

  @override
  Future<Result<ConversationIntentDecision>> classifyTutorReply({
    required String reply,
    String localeName = 'en',
  }) async {
    tutorReplyCallCount++;
    tutorReplies.add(reply);
    if (failTutorReplyTimes > 0) {
      failTutorReplyTimes--;
      return Result.failure('Simulated tutor reply intent failure');
    }
    if (throwOnTutorReply) {
      throw StateError('tutor reply intent classification failed');
    }
    return Result.success(
      _tutorReplyDecisions.isEmpty
          ? ConversationIntentDecision.none
          : _tutorReplyDecisions.removeAt(0),
    );
  }
}

/// [MasteryGraphService] wired to in-memory repository fakes, so a widget
/// test can construct and initialize it without opening any Hive box.
///
/// `MasteryGraphService()`'s nullable constructor parameters default to the
/// real Hive-backed repositories (#1330), which makes suites slow,
/// order-dependent and prone to box-type-mismatch failures (#154).
class InMemoryMasteryGraphService extends MasteryGraphService {
  InMemoryMasteryGraphService({
    List<MasteryState> weakTopics = const [],
    List<MasteryState> allTopicMastery = const [],
  })  : _weakTopics = weakTopics,
        _allTopicMastery = allTopicMastery,
        super(
          masteryStateRepo: _InMemoryMasteryStateRepository(),
          questionMasteryRepo: _InMemoryQuestionMasteryStateRepository(),
          topicDependencyRepo: _InMemoryTopicDependencyRepository(),
          questionEvaluationRepo: _InMemoryQuestionEvaluationRepository(),
        );

  final List<MasteryState> _weakTopics;
  final List<MasteryState> _allTopicMastery;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId,
          {String? subjectId}) async =>
      Result.success(_weakTopics);

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(
          String studentId) async =>
      Result.success(_allTopicMastery);
}

class _InMemoryMasteryStateRepository extends MasteryStateRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _InMemoryQuestionMasteryStateRepository
    extends QuestionMasteryStateRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _InMemoryTopicDependencyRepository extends TopicDependencyRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _InMemoryQuestionEvaluationRepository
    extends QuestionEvaluationRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}
