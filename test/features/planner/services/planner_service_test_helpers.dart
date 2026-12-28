import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_context_repository.dart';
import 'package:studyking/features/planner/data/repositories/roadmap_repository.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/features/planner/services/syllabus_resolver.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/core/utils/study_utils.dart';

class FakeMasteryGraphRepository extends MasteryGraphRepository {
  final Map<String, MasteryState> _masteryStates = {};
  final List<TopicDependency> _dependencies = [];

  /// When set, mastery reads fail with [masteryFailureMessage] so tests can
  /// prove failures are propagated instead of masked as empty success.
  bool failOnGetAllMasteryStates = false;
  String masteryFailureMessage = 'mastery read failed';

  void addMasteryState(MasteryState state) {
    _masteryStates['${state.studentId}_${state.topicId}'] = state;
  }

  void addDependency(TopicDependency dep) => _dependencies.add(dep);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllMasteryStates(String studentId) async {
    if (failOnGetAllMasteryStates) {
      return Result.failure(masteryFailureMessage);
    }
    return Result.success(
      _masteryStates.values.where((s) => s.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<List<TopicDependency>>> getAllDependencies() async {
    return Result.success(_dependencies);
  }

  @override
  Future<Result<MasteryState>> getMasteryState(String studentId, String topicId, {String? subjectId}) async {
    final key = '${studentId}_$topicId';
    if (_masteryStates.containsKey(key)) {
      return Result.success(_masteryStates[key]!);
    }
    return Result.success(MasteryState.initial(studentId: studentId, topicId: topicId));
  }
}

class FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> _topics = {};
  final Set<String> failingTopicIds = {};
  bool failOnInit = false;
  int initCalls = 0;

  void addTopic(Topic topic) => _topics[topic.id] = topic;

  @override
  Future<Result<void>> init() async {
    initCalls++;
    if (failOnInit) return Result.failure('topics init failed');
    return Result.success(null);
  }

  @override
  Future<Result<Topic?>> get(String id) async {
    if (failingTopicIds.contains(id)) {
      return Result.failure('Box "topics" is not open');
    }
    return Result.success(_topics[id]);
  }

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async {
    return Result.success(_topics.values.where((t) => t.subjectId == subjectId).toList());
  }
}

class FakePlanRepository extends PlanRepository {
  final Map<String, PersonalLearningPlan> _plans = {};
  bool throwOnLoad = false;
  bool returnFailureOnLoad = false;
  bool returnFailureOnGetAll = false;
  bool throwOnSave = false;
  bool failOnInit = false;
  bool failOnSave = false;
  bool failOnDelete = false;

  @override
  Future<Result<void>> init() async {
    if (failOnInit) return Result.failure('plan init failed');
    return Result.success(null);
  }

  @override
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async {
    if (throwOnLoad) throw Exception('load plan error');
    if (returnFailureOnLoad) return Result.failure('load plan failure');
    final match = _plans.values.where((p) => p.studentId == studentId).firstOrNull;
    return Result.success(match);
  }

  @override
  Future<Result<PersonalLearningPlan?>> loadPlanById(String planId) async {
    if (throwOnLoad) throw Exception('load plan error');
    if (returnFailureOnLoad) return Result.failure('load plan failure');
    return Result.success(_plans[planId]);
  }

  @override
  Future<Result<void>> savePlan(PersonalLearningPlan plan) async {
    if (throwOnSave) throw Exception('save plan error');
    if (failOnSave) return Result.failure('save plan failure');
    _plans[plan.planId] = plan;
    return Result.success(null);
  }

  @override
  Future<Result<List<PersonalLearningPlan>>> getAllPlansForStudent(String studentId) async =>
      returnFailureOnGetAll
          ? Result.failure('get all plans failure')
          : Result.success(_plans.values.where((p) => p.studentId == studentId).toList());

  @override
  Future<Result<void>> deletePlanById(String planId) async {
    if (failOnDelete) return Result.failure('delete plan write failed');
    _plans.remove(planId);
    return Result.success(null);
  }

  @override
  Future<Result<bool>> hasPlan(String studentId) async =>
      Result.success(_plans.values.any((p) => p.studentId == studentId));

  @override
  Future<Result<List<PersonalLearningPlan>>> getAllPlans() async =>
      Result.success(_plans.values.toList());
}

class FakeRoadmapRepository extends RoadmapRepository {
  final Map<String, RoadmapModel> _roadmaps = {};
  bool failOnSave = false;

  @override
  Future<Result<void>> init() async {
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveRoadmap(RoadmapModel roadmap) async {
    if (failOnSave) return Result.failure('save roadmap failure');
    _roadmaps[roadmap.id] = roadmap;
    return Result.success(null);
  }

  @override
  Future<Result<RoadmapModel?>> loadRoadmap(String id) async => Result.success(_roadmaps[id]);

  @override
  Future<Result<List<RoadmapModel>>> getRoadmapsByStudent(String studentId) async {
    return Result.success(_roadmaps.values.where((r) => r.studentId == studentId).toList());
  }

  @override
  Future<Result<List<RoadmapModel>>> getAllRoadmaps() async => Result.success(_roadmaps.values.toList());

  @override
  Future<Result<void>> deleteRoadmap(String id) async {
    _roadmaps.remove(id);
    return Result.success(null);
  }
}

class FakeSessionRepository extends SessionRepository {
  final Map<String, Session> _sessions = {};
  bool failOnInit = false;
  bool throwOnGet = false;
  bool returnFailureOnGet = false;
  bool throwOnSave = false;
  bool throwOnGetAll = false;
  bool returnFailureOnGetAll = false;
  bool returnFailureOnSave = false;
  int failSaveFromCall = 0;
  int _saveCallCount = 0;

  @override
  Future<Result<void>> init() async => failOnInit
      ? Result.failure('session init failure')
      : Result.success(null);

  @override
  Future<Result<void>> save(String key, Session session) async {
    if (throwOnSave) throw Exception('save session error');
    _saveCallCount++;
    if (returnFailureOnSave ||
        (failSaveFromCall > 0 && _saveCallCount >= failSaveFromCall)) {
      return Result.failure('save session failure');
    }
    _sessions[session.id] = session;
    return Result.success(null);
  }

  @override
  Future<Result<Session?>> get(String id) async {
    if (throwOnGet) throw Exception('get session error');
    if (returnFailureOnGet) return Result.failure('get session failure');
    return Result.success(_sessions[id]);
  }

  @override
  Future<Result<List<Session>>> getAll() async {
    if (returnFailureOnGetAll) return Result.failure('get all failure');
    if (throwOnGetAll) throw Exception('get all sessions error');
    return Result.success(_sessions.values.toList());
  }

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async {
    if (returnFailureOnGetAll) return Result.failure('get by date failure');
    if (throwOnGetAll) throw Exception('get by date error');
    final start = date.dateOnly;
    final end = DateTime(start.year, start.month, start.day + 1);
    return Result.success(_sessions.values
        .where((s) =>
            s.studentId == studentId &&
            !s.startTime.isBefore(start) &&
            s.startTime.isBefore(end))
        .toList());
  }
}

class FakePendingActionRepository extends PendingActionRepository {
  final Map<String, PendingActionModel> _actions = {};
  bool throwOnMarkCompleted = false;
  bool throwOnMarkRejected = false;
  bool failOnMarkCompleted = false;
  bool failOnMarkRejected = false;
  bool failOnMarkExecuting = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<PendingActionModel>>> getPending(String studentId) async {
    return Result.success(_actions.values
        .where((a) => a.studentId == studentId && a.status == 'pending')
        .toList());
  }

  @override
  Future<Result<PendingActionModel?>> get(String id) async => Result.success(_actions[id]);

  static const Map<String, Set<String>> _legalTransitions = {
    'pending': {'executing', 'rejected'},
    'executing': {'pending', 'completed', 'executed-unconfirmed'},
    'executed-unconfirmed': {'rejected'},
  };

  Result<void> _transition(String id, String toStatus) {
    final action = _actions[id];
    if (action == null) {
      return Result.failure('Pending action $id not found');
    }
    final allowed = _legalTransitions[action.status] ?? const <String>{};
    if (!allowed.contains(toStatus)) {
      return Result.failure(
          'Pending action $id cannot go from ${action.status} to $toStatus');
    }
    _actions[id] = action.copyWith(status: toStatus);
    return Result.success(null);
  }

  @override
  Future<Result<void>> markCompleted(String id) async {
    if (throwOnMarkCompleted) throw Exception('mark completed error');
    if (failOnMarkCompleted) {
      return Result.failure('mark completed write failed');
    }
    return _transition(id, 'completed');
  }

  @override
  Future<Result<void>> markExecuting(String id) async {
    if (failOnMarkExecuting) {
      return Result.failure('mark executing write failed');
    }
    return _transition(id, 'executing');
  }

  @override
  Future<Result<void>> markPending(String id) async =>
      _transition(id, 'pending');

  @override
  Future<Result<void>> markExecutedUnconfirmed(String id) async {
    final action = _actions[id];
    if (action == null) {
      return Result.failure('Pending action $id not found');
    }
    if (action.status != 'executing') {
      return Result.failure(
          'Pending action $id is not executing (status: ${action.status})');
    }
    _actions[id] = action.copyWith(status: 'executed-unconfirmed');
    return Result.success(null);
  }

  @override
  Future<Result<void>> markRejected(String id) async {
    if (throwOnMarkRejected) throw Exception('mark rejected error');
    if (failOnMarkRejected) {
      return Result.failure('mark rejected write failed');
    }
    return _transition(id, 'rejected');
  }

  @override
  Future<Result<void>> create(PendingActionModel action) async {
    _actions[action.id] = action;
    return Result.success(null);
  }

  void addAction(PendingActionModel action) => _actions[action.id] = action;
}

class FakeAdherenceRepo extends PlanAdherenceRepository {
  final List<PlanAdherenceModel> _records = [];
  bool throwOnGetByStudent = false;
  bool returnFailureOnGetByStudent = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<PlanAdherenceModel>>> getByStudent(String studentId) async {
    if (throwOnGetByStudent) throw Exception('get by student error');
    if (returnFailureOnGetByStudent) {
      return Result.failure('get adherence records failure');
    }
    return Result.success(_records.where((r) => r.studentId == studentId).toList());
  }

  @override
  Future<Result<void>> create(PlanAdherenceModel model) async {
    _records.add(model);
    return Result.success(null);
  }
}

class FakePlanAdherenceOrchestrator extends PlanAdherenceOrchestrator {
  FakePlanAdherenceOrchestrator() : super();

  bool returnFailureForAdherence = false;
  bool returnFailureForCheck = false;
  AdherenceDeviation deviationValue = const AdherenceDeviation();
  PersonalLearningPlan? _regeneratedPlan;

  void setRegeneratedPlan(PersonalLearningPlan p) => _regeneratedPlan = p;

  @override
  Future<Result<AdherenceDeviation>> checkAdherence(String studentId) async {
    if (returnFailureForCheck) return Result.failure('adherence check failed');
    return Result.success(deviationValue);
  }

  @override
  Future<Result<Map<String, dynamic>>> getAdherenceReport(String studentId) async {
    if (returnFailureForAdherence) return Result.failure('report failed');
    return Result.success({'totalDays': 0, 'averageAdherence': 1.0, 'lowAdherenceDays': 0, 'weeklyTrend': <double>[]});
  }

  @override
  Future<Result<PersonalLearningPlan?>> suggestRegeneration({required String studentId, double? adjustmentFactor}) async {
    if (_regeneratedPlan != null) return Result.success(_regeneratedPlan);
    return Result.success(null);
  }

  @override
  Future<Result<void>> recordActivity({required String studentId, required int actualMinutes, int actualQuestions = 0, String? planId, Set<AdherenceDimension>? reportedDimensions }) async {
    return Result.success(null);
  }
}

class ThrowingInitPlanRepository extends PlanRepository {
  @override
  Future<Result<void>> init() async => throw Exception('init failed');

  @override
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async => Result.success(null);

  @override
  Future<Result<void>> savePlan(PersonalLearningPlan plan) async => Result.success(null);

  @override
  Future<Result<bool>> hasPlan(String studentId) async => Result.success(false);

  @override
  Future<Result<List<PersonalLearningPlan>>> getAllPlans() async => Result.success([]);
}

class StubLessonAgentService implements LessonAgentService {
  final Future<Result<Lesson>> Function(String subjectId, String topicId, String topicTitle, String localeName, String feature) _generate;

  StubLessonAgentService(this._generate);

  @override
  Future<Result<Lesson>> generateLesson({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    String localeName = 'en',
    String feature = 'lesson_agent',
    String? taskType,
    String sourceId = '',
  }) async {
    return _generate(subjectId, topicId, topicTitle, localeName, feature);
  }

  @override
  Future<Result<Lesson>> generateLessonFromSource({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    required String sourceContent,
    String localeName = 'en',
    String feature = 'lesson_agent',
    String? taskType,
    String sourceId = '',
  }) async =>
      Result.failure('Lesson generation from source not stubbed');}

class FakePlanContextRepository extends PlanContextRepository {
  final Map<String, String> _active = {};
  bool failOnInit = false;
  bool failOnGetActive = false;
  bool failOnSetActive = false;
  bool failOnClear = false;

  @override
  Future<Result<void>> init() async {
    if (failOnInit) return Result.failure('plan context init failed');
    return Result.success(null);
  }

  @override
  Future<Result<String?>> getActivePlanId(String studentId) async {
    if (failOnGetActive) return Result.failure('get active plan failed');
    return Result.success(_active[studentId]);
  }

  @override
  Future<Result<void>> setActivePlanId(String studentId, String planId) async {
    if (failOnSetActive) return Result.failure('set active plan failed');
    _active[studentId] = planId;
    return Result.success(null);
  }

  @override
  Future<Result<void>> clearActivePlanId(String studentId) async {
    if (failOnClear) return Result.failure('clear active plan failed');
    _active.remove(studentId);
    return Result.success(null);
  }
}

PlannerService createPlannerService({
  PlanRepository? planRepo,
  MasteryGraphService? masteryService,
  MasteryGraphRepository? repository,
  TopicRepository? topicRepository,
  RoadmapRepository? roadmapRepo,
  PersonalLearningPlanService? planService,
  SessionRepository? sessionRepo,
  PendingActionRepository? pendingActionRepo,
  PlanAdherenceOrchestrator? planOrchestrator,
  SyllabusResolver? syllabusResolver,
  PlanAdherenceRepository? adherenceRepo,
  PlanContextRepository? planContextRepo,
  LessonAgentService? lessonAgentService,
  IdleExecutor? idleExecutor,
  NotificationService? notificationService,
  String? fixedStudentId,
  Clock? clock,
  int Function()? dailyCapMinutesProvider,
  bool Function()? lessonRemindersEnabledProvider,
}) {
  return PlannerService(
    planRepo: planRepo,
    masteryService: masteryService,
    repository: repository,
    topicRepository: topicRepository,
    roadmapRepo: roadmapRepo,
    planService: planService,
    sessionRepo: sessionRepo,
    pendingActionRepo: pendingActionRepo,
    planOrchestrator: planOrchestrator,
    syllabusResolver: syllabusResolver,
    adherenceRepo: adherenceRepo,
    planContextRepo: planContextRepo,
    lessonAgentService: lessonAgentService,
    idleExecutor: idleExecutor,
    fixedStudentId: fixedStudentId ?? 'test-student',
    clock: clock,
    notificationService: notificationService,
    dailyCapMinutesProvider: dailyCapMinutesProvider,
    lessonRemindersEnabledProvider: lessonRemindersEnabledProvider,
  );
}

/// Hand-written [IdleExecutor] that records prep tasks instead of running them,
/// so scheduling tests can prove lesson generation was deferred off-period and
/// then execute the captured closure deterministically.
class RecordingIdleExecutor extends IdleExecutor {
  final List<RecordedPrepTask> prepTasks = [];

  RecordingIdleExecutor() : super();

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
    prepTasks.add(
      RecordedPrepTask(
        description: description,
        task: task,
        requiresHeavy: requiresHeavy,
        feature: feature,
        taskType: taskType,
        subjectId: subjectId,
        estimatedInputTokens: estimatedInputTokens,
        estimatedOutputTokens: estimatedOutputTokens,
        jobId: jobId,
        payload: payload,
      ),
    );
    return Result.success(null);
  }
}

class RecordedPrepTask {
  final String description;
  final Future<Map<String, dynamic>> Function() task;
  final bool requiresHeavy;
  final String feature;
  final String taskType;
  final String? subjectId;
  final int estimatedInputTokens;
  final int estimatedOutputTokens;
  final String? jobId;
  final String? payload;

  const RecordedPrepTask({
    required this.description,
    required this.task,
    required this.requiresHeavy,
    required this.feature,
    required this.taskType,
    this.subjectId,
    required this.estimatedInputTokens,
    required this.estimatedOutputTokens,
    this.jobId,
    this.payload,
  });

  Future<Map<String, dynamic>> run() => task();
}

/// Notification service stub that records lesson-reminder arm/cancel
/// calls instead of touching the platform channel.
class RecordingNotificationService extends NotificationService {
  final List<({String sessionId, String lessonTitle, DateTime startTime})>
      scheduled = [];
  final List<String> cancelled = [];
  bool failCancels = false;
  bool failSchedules = false;

  /// IDs the fake OS still holds, fed to [pendingNotificationIds].
  final Set<int> pendingIds = {};

  @override
  Future<Result<Set<int>>> pendingNotificationIds() async =>
      Result.success(Set.of(pendingIds));

  @override
  Future<Result<int?>> scheduleLessonReminder({
    required String sessionId,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    if (failSchedules) {
      return Result.failure('simulated lesson reminder schedule failure');
    }
    scheduled.add(
      (sessionId: sessionId, lessonTitle: lessonTitle, startTime: startTime),
    );
    return Result.success(NotificationService.lessonNotificationId(sessionId));
  }

  @override
  Future<Result<void>> cancelLessonReminder(String sessionId) async {
    if (failCancels) {
      return Result.failure('simulated lesson reminder cancel failure');
    }
    cancelled.add(sessionId);
    return Result.success(null);
  }
}
