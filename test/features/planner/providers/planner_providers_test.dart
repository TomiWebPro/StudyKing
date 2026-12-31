import 'dart:ui' show Locale;
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/shared_providers.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_context_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/features/planner/data/repositories/roadmap_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/providers/plan_providers.dart';
import 'package:studyking/core/providers/app_providers.dart' show notificationServiceProvider;
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/planner/services/syllabus_resolver.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';
import 'package:studyking/core/utils/study_utils.dart';

class _FakePlanRepository extends PlanRepository {
  PersonalLearningPlan? _plan;
  bool _throwOnLoadPlan = false;
  bool _returnFailureOnLoadPlan = false;
  final bool _throwOnSavePlan = false;
  final Map<String, PersonalLearningPlan> _plansById = {};

  void setThrowOnLoadPlan() => _throwOnLoadPlan = true;
  void setReturnFailureOnLoadPlan() => _returnFailureOnLoadPlan = true;
  void setPlan(PersonalLearningPlan? p) => _plan = p;
  void addPlan(PersonalLearningPlan p) => _plansById[p.planId] = p;

  @override
  Future<Result<void>> init() async {
    return Result.success(null);
  }

  @override
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async {
    if (_throwOnLoadPlan) throw Exception('load plan error');
    if (_returnFailureOnLoadPlan) {
      return Result.failure('plan storage unavailable');
    }
    return Result.success(_plan);
  }

  @override
  Future<Result<PersonalLearningPlan?>> loadPlanById(String planId) async {
    return Result.success(_plansById[planId]);
  }

  @override
  Future<Result<List<PersonalLearningPlan>>> getAllPlansForStudent(
      String studentId) async {
    return Result.success(_plansById.values
        .where((p) => p.studentId == studentId)
        .toList());
  }

  @override
  Future<Result<void>> savePlan(PersonalLearningPlan plan) async {
    if (_throwOnSavePlan) throw Exception('save plan error');
    _plan = plan;
    return Result.success(null);
  }
}

class _FakePlanContextRepository extends PlanContextRepository {
  final Map<String, String> _active = {};
  bool _throwOnInit = false;

  void setThrowOnInit() => _throwOnInit = true;

  @override
  Future<Result<void>> init() async {
    if (_throwOnInit) throw Exception('plan context init error');
    return Result.success(null);
  }

  @override
  Future<Result<String?>> getActivePlanId(String studentId) async =>
      Result.success(_active[studentId]);

  @override
  Future<Result<void>> setActivePlanId(String studentId, String planId) async {
    _active[studentId] = planId;
    return Result.success(null);
  }

  @override
  Future<Result<void>> clearActivePlanId(String studentId) async {
    _active.remove(studentId);
    return Result.success(null);
  }
}

class _FakeMasteryRepository extends MasteryGraphRepository {
  bool _throwOnGetAllMasteryStates = false;
  bool _returnFailureOnGetAllMasteryStates = false;
  final Map<String, MasteryState> _masteryStates = {};
  final List<TopicDependency> _dependencies = [];

  void setThrowOnGetAllMasteryStates() =>
      _throwOnGetAllMasteryStates = true;
  void setReturnFailure() =>
      _returnFailureOnGetAllMasteryStates = true;
  void addMasteryState(MasteryState state) {
    _masteryStates['${state.studentId}_${state.topicId}'] = state;
  }
  void addDependency(TopicDependency dep) => _dependencies.add(dep);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllMasteryStates(String studentId) async {
    if (_throwOnGetAllMasteryStates) throw Exception('mastery error');
    if (_returnFailureOnGetAllMasteryStates) {
      return Result.failure('mastery repo failure');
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

class _FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> _topics = {};

  void addTopic(Topic topic) => _topics[topic.id] = topic;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Topic?>> get(String id) async => Result.success(_topics[id]);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async {
    return Result.success(_topics.values.where((t) => t.subjectId == subjectId).toList());
  }
}

class _FakeRoadmapRepository extends RoadmapRepository {
  final Map<String, RoadmapModel> _roadmaps = {};
  bool _throwOnGetRoadmaps = false;
  bool _throwOnSaveRoadmap = false;
  bool failWrites = false;
  bool _throwOnLoadRoadmap = false;

  void setThrowOnGetRoadmaps() => _throwOnGetRoadmaps = true;
  void setThrowOnSaveRoadmap() => _throwOnSaveRoadmap = true;
  void setThrowOnLoadRoadmap() => _throwOnLoadRoadmap = true;
  void addRoadmap(RoadmapModel r) => _roadmaps[r.id] = r;

  @override
  Future<Result<void>> init() async {
    return Result.success(null);
  }

  @override
  Future<Result<List<RoadmapModel>>> getRoadmapsByStudent(String studentId) async {
    if (_throwOnGetRoadmaps) throw Exception('get roadmaps error');
    return Result.success(_roadmaps.values.where((r) => r.studentId == studentId).toList());
  }

  @override
  Future<Result<void>> saveRoadmap(RoadmapModel roadmap) async {
    if (_throwOnSaveRoadmap) throw Exception('save roadmap error');
    if (failWrites) return Result.failure('write failed');
    _roadmaps[roadmap.id] = roadmap;
    return Result.success(null);
  }

  @override
  Future<Result<RoadmapModel?>> loadRoadmap(String id) async {
    if (_throwOnLoadRoadmap) throw Exception('load roadmap error');
    return Result.success(_roadmaps[id]);
  }

  @override
  Future<Result<List<RoadmapModel>>> getAllRoadmaps() async => Result.success(_roadmaps.values.toList());

  @override
  Future<Result<void>> deleteRoadmap(String id) async {
    if (failWrites) return Result.failure('delete failed');
    _roadmaps.remove(id);
    return Result.success(null);
  }
}

class _FakePlanService extends PersonalLearningPlanService {
  bool returnsNull = false;
  bool throwsOnGenerate = false;
  bool throwsOnSyllabus = false;
  bool throwsOnRedistribute = false;
  bool failsOnRedistribute = false;
  String? lastRedistributeStrategy;
  int? lastRedistributeMinutes;
  int? lastExtendDays;
  int generateCalls = 0;
  int syllabusCalls = 0;
  Completer<void>? generateGate;

  _FakePlanService({
    super.masteryService,
    super.repository,
    super.topicRepository,
    super.planRepository,
    super.roadmapRepository,
    this.throwsOnRedistribute = false,
  });

  PersonalLearningPlan _plan(
    String studentId, {
    List<SyllabusGoal>? syllabusGoals,
  }) {
    return PersonalLearningPlan(
      studentId: studentId,
      generatedAt: DateTime(2024, 1, 1),
      dailyPlans: const [],
      summary: PlanSummary(
        totalQuestions: 0,
        totalMinutes: 0,
        newTopics: 0,
        reviewTopics: 0,
        estimatedCoverage: 0,
        focusAreas: const [],
      ),
      recommendations: const [],
      metadata: syllabusGoals == null
          ? null
          : {
              'syllabus_goals': syllabusGoals.map((g) => g.toJson()).toList(),
            },
    );
  }

  @override
  Future<Result<PersonalLearningPlan>> generatePlan(
    String studentId, {
    String courseName = '',
    String? subjectId,
  }) async {
    generateCalls++;
    if (generateGate != null) await generateGate!.future;
    if (throwsOnGenerate) throw Exception('plan generation error');
    if (returnsNull) return Result.failure('no plan generated');
    return Result.success(_plan(studentId));
  }

  @override
  Future<Result<PersonalLearningPlan>> generatePlanFromSyllabus({
    required String studentId,
    required List<SyllabusGoal> syllabusGoals,
  }) async {
    syllabusCalls++;
    if (generateGate != null) await generateGate!.future;
    if (throwsOnSyllabus) throw Exception('syllabus generation error');
    if (returnsNull) return Result.failure('no plan generated');
    return Result.success(_plan(studentId, syllabusGoals: syllabusGoals));
  }

  @override
  Future<Result<void>> extendPlan(String studentId, int extraDays) async {
    lastExtendDays = extraDays;
    return Result.success(null);
  }

  @override
  Future<Result<void>> redistributeMissedWorkloadForStudent(
    String studentId,
    int missedMinutes, {
    String strategy = 'days:3',
  }) async {
    if (throwsOnRedistribute) throw Exception('redistribute error');
    if (failsOnRedistribute) return Result.failure('redistribute failed');
    lastRedistributeStrategy = strategy;
    lastRedistributeMinutes = missedMinutes;
    return Result.success(null);
  }
}

class _FakeSessionRepo extends SessionRepository {
  final Map<String, Session> _sessions = {};
  bool _throwOnGetSessions = false;
  bool returnFailureOnGetAll = false;
  bool returnFailureOnSave = false;
  String? failSaveForId;
  final List<String> savedIds = [];

  void setThrowOnGetSessions() => _throwOnGetSessions = true;
  void setFailSaveForId(String id) => failSaveForId = id;
  void addSession(Session s) => _sessions[s.id] = s;
  void clearSessions() => _sessions.clear();

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> save(String key, Session session) async {
    savedIds.add(session.id);
    if (returnFailureOnSave) return Result.failure('save session failure');
    if (session.id == failSaveForId) {
      return Result.failure('save failed for ${session.id}');
    }
    _sessions[session.id] = session;
    return Result.success(null);
  }

  @override
  Future<Result<Session?>> get(String id) async => Result.success(_sessions[id]);

  @override
  Future<Result<List<Session>>> getAll() async {
    if (returnFailureOnGetAll) return Result.failure('get all failure');
    if (_throwOnGetSessions) throw Exception('get sessions error');
    return Result.success(_sessions.values.toList());
  }
}

class _FakePendingActionRepo extends PendingActionRepository {
  final Map<String, PendingActionModel> _actions = {};
  bool _throwOnGetPending = false;
  int getPendingCalls = 0;

  void setThrowOnGetPending() => _throwOnGetPending = true;
  void addAction(PendingActionModel action) => _actions[action.id] = action;
  void clearActions() => _actions.clear();

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<PendingActionModel>>> getPending(String studentId) async {
    getPendingCalls++;
    if (_throwOnGetPending) throw Exception('get pending error');
    return Result.success(_actions.values
        .where((a) => a.studentId == studentId && a.status == 'pending')
        .toList());
  }

  @override
  Future<Result<List<PendingActionModel>>> getNeedsReview(
    String studentId,
  ) async =>
      Result.success(_actions.values
          .where((a) =>
              a.studentId == studentId && a.status == 'executed-unconfirmed')
          .toList());

  @override
  Future<Result<PendingActionModel?>> get(String id) async => Result.success(_actions[id]);

  @override
  Future<Result<void>> markCompleted(String id) async {
    final action = _actions[id];
    if (action != null) {
      _actions[id] = action.copyWith(status: 'completed');
    }
    return Result.success(null);
  }

  @override
  Future<Result<void>> markExecuting(String id) async {
    final action = _actions[id];
    if (action == null) {
      return Result.failure('Pending action $id not found');
    }
    if (action.status != 'pending') {
      return Result.failure(
          'Pending action $id is not pending (status: ${action.status})');
    }
    _actions[id] = action.copyWith(status: 'executing');
    return Result.success(null);
  }

  @override
  Future<Result<void>> markPending(String id) async {
    final action = _actions[id];
    if (action == null) {
      return Result.failure('Pending action $id not found');
    }
    if (action.status != 'executing') {
      return Result.failure(
          'Pending action $id is not executing (status: ${action.status})');
    }
    _actions[id] = action.copyWith(status: 'pending');
    return Result.success(null);
  }

  @override
  Future<Result<void>> markRejected(String id) async {
    final action = _actions[id];
    if (action == null) {
      return Result.failure('Pending action $id not found');
    }
    // The repository lets both be dismissed (_legalTransitions).
    if (action.status != 'pending' && action.status != 'executed-unconfirmed') {
      return Result.failure(
          'Pending action $id is not pending (status: ${action.status})');
    }
    _actions[id] = action.copyWith(status: 'rejected');
    return Result.success(null);
  }
}

class _FakeAdherenceRepo extends PlanAdherenceRepository {
  final List<PlanAdherenceModel> _records = [];
  bool _throwOnInit = false;
  bool _returnFailureOnGetByStudent = false;

  void addRecord(PlanAdherenceModel record) => _records.add(record);
  void setThrowOnInit() => _throwOnInit = true;
  void setReturnFailureOnGetByStudent() =>
      _returnFailureOnGetByStudent = true;

  @override
  Future<Result<void>> init() async {
    if (_throwOnInit) throw Exception('adherence init error');
    return Result.success(null);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getByStudent(String studentId) async {
    if (_returnFailureOnGetByStudent) {
      return Result.failure('adherence read failed');
    }
    return Result.success(_records.where((r) => r.studentId == studentId).toList());
  }
}

class _FakePlanAdherenceOrchestrator extends PlanAdherenceOrchestrator {
  _FakePlanAdherenceOrchestrator() : super();

  AdherenceDeviation? _deviation;
  PersonalLearningPlan? _regeneratedPlan;
  bool _throwOnCheckAdherence = false;
  bool _failOnCheckAdherence = false;
  bool _throwOnSuggestRegeneration = false;

  void setDeviation(AdherenceDeviation d) => _deviation = d;
  void setRegeneratedPlan(PersonalLearningPlan p) => _regeneratedPlan = p;
  void setThrowOnCheckAdherence() => _throwOnCheckAdherence = true;
  void setFailOnCheckAdherence() => _failOnCheckAdherence = true;
  void setThrowOnSuggestRegeneration() => _throwOnSuggestRegeneration = true;

  @override
  Future<Result<AdherenceDeviation>> checkAdherence(String studentId) async {
    if (_throwOnCheckAdherence) throw Exception('check adherence error');
    if (_failOnCheckAdherence) return Result.failure('check adherence failed');
    if (_deviation != null) return Result.success(_deviation!);
    return Result.success(const AdherenceDeviation());
  }

  @override
  Future<Result<Map<String, dynamic>>> getAdherenceReport(String studentId) async {
    return Result.success({'totalDays': 0, 'averageAdherence': 1.0, 'lowAdherenceDays': 0, 'weeklyTrend': <double>[]});
  }

  @override
  Future<Result<PersonalLearningPlan?>> suggestRegeneration({required String studentId, double? adjustmentFactor}) async {
    if (_throwOnSuggestRegeneration) throw Exception('suggest regeneration error');
    if (_regeneratedPlan != null) return Result.success(_regeneratedPlan);
    return Result.success(null);
  }

  @override
  Future<Result<void>> recordActivity({required String studentId, required int actualMinutes, int actualQuestions = 0, String? planId, Set<AdherenceDimension>? reportedDimensions }) async {
    return Result.success(null);
  }
}

class _FakeMasteryGraphService extends MasteryGraphService {
  _FakeMasteryGraphService()
      : super(
          masteryStateRepo: null,
          questionMasteryRepo: null,
          topicDependencyRepo: null,
          questionEvaluationRepo: null,
          calculationService: null,
        );

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    return Result.success([]);
  }

  @override
  Future<Result<double>> getReadinessScore(
      String studentId, String topicId) async {
    return Result.success(0.5);
  }

  @override
  Future<Result<double>> getReviewUrgency(
      String studentId, String topicId) async {
    return Result.success(0.0);
  }

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(
      String studentId) async {
    return Result.success([]);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(
    String studentId, {
    double threshold = 0.5,
  }) async {
    return Result.success([]);
  }

  @override
  Future<Result<MasteryState>> getTopicMastery(
      String studentId, String topicId) async {
    return Result.success(
      MasteryState.initial(studentId: studentId, topicId: topicId),
    );
  }

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(
      String studentId) async {
    return Result.success({});
  }

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(
      String studentId) async {
    return Result.success([]);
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
    return Result.success(null);
  }
}

class _FakeErrorPlannerService extends PlannerService {
  final bool throwOnScheduleLesson;
  final bool returnFalseOnScheduleLesson;
  final bool throwOnAcceptPendingAction;
  final bool throwOnDismissPendingAction;
  final bool failOnDismissPendingAction;
  final bool throwOnRedistribute;
  final bool throwOnAdjustPace;
  final bool throwOnUpdateSyllabusGoalHours;
  final String? acceptPendingActionFailure;
  final bool dismissAllMissedFailure;
  final bool throwOnDismissAllMissed;
  final bool updateRoadmapFailure;
  final bool dismissPendingActionFailure;
  int getMissedLessonsCalls = 0;

  _FakeErrorPlannerService({
    required PlanRepository super.planRepo,
    required MasteryGraphService super.masteryService,
    required TopicRepository super.topicRepository,
    required RoadmapRepository super.roadmapRepo,
    required SessionRepository super.sessionRepo,
    required PendingActionRepository super.pendingActionRepo,
    required PlanAdherenceOrchestrator super.planOrchestrator,
    super.planService,
    super.fixedStudentId,
    super.repository,
    super.planContextRepo,
    this.throwOnScheduleLesson = false,
    this.returnFalseOnScheduleLesson = false,
    this.throwOnAcceptPendingAction = false,
    this.throwOnDismissPendingAction = false,
    this.failOnDismissPendingAction = false,
    this.throwOnRedistribute = false,
    this.throwOnAdjustPace = false,
    this.throwOnUpdateSyllabusGoalHours = false,
    this.acceptPendingActionFailure,
    this.dismissAllMissedFailure = false,
    this.throwOnDismissAllMissed = false,
    this.updateRoadmapFailure = false,
    this.dismissPendingActionFailure = false,
  });

  @override
  Future<Result<List<Session>>> getMissedLessons() {
    getMissedLessonsCalls++;
    return super.getMissedLessons();
  }

  @override
  Future<Result<void>> dismissAllMissed() async {
    if (throwOnDismissAllMissed) throw Exception('dismiss all error');
    if (dismissAllMissedFailure) {
      return Result.failure('dismiss all failed');
    }
    return super.dismissAllMissed();
  }

  @override
  Future<Result<RoadmapModel?>> updateRoadmap({
    required String roadmapId,
    required String goal,
    required int days,
    required AppLocalizations l10n,
    String? subjectId,
  }) {
    if (updateRoadmapFailure) {
      return Future.value(Result.failure('update roadmap failed'));
    }
    return super.updateRoadmap(
      roadmapId: roadmapId,
      goal: goal,
      days: days,
      l10n: l10n,
      subjectId: subjectId,
    );
  }

  @override
  Future<Result<bool>> scheduleLesson({
    required String topicId,
    required String topicTitle,
    required String subjectId,
    required DateTime scheduledTime,
    int durationMinutes = 30,
  }) async {
    if (throwOnScheduleLesson) throw Exception('schedule error');
    if (returnFalseOnScheduleLesson) return Result.success(false);
    return super.scheduleLesson(
      topicId: topicId,
      topicTitle: topicTitle,
      subjectId: subjectId,
      scheduledTime: scheduledTime,
      durationMinutes: durationMinutes,
    );
  }

  @override
  Future<Result<bool>> acceptPendingAction(String actionId) async {
    if (throwOnAcceptPendingAction) throw Exception('accept error');
    final failure = acceptPendingActionFailure;
    if (failure != null) return Result.failure(failure);
    return super.acceptPendingAction(actionId);
  }

  @override
  Future<Result<bool>> dismissPendingAction(String actionId) async {
    if (dismissPendingActionFailure) {
      return Result.failure('dismiss action failed');
    }
    if (throwOnDismissPendingAction) throw Exception('dismiss error');
    if (failOnDismissPendingAction) return Result.failure('dismiss failed');
    return super.dismissPendingAction(actionId);
  }

  @override
  Future<Result<void>> adjustPace(
    double newTargetMinutesPerDay, {
    bool recalculateDuration = false,
  }) async {
    if (throwOnAdjustPace) throw Exception('adjust pace error');
    return super.adjustPace(
      newTargetMinutesPerDay,
      recalculateDuration: recalculateDuration,
    );
  }

  @override
  Future<Result<void>> updateSyllabusGoalHours(
    String subjectId,
    double targetHoursPerDay,
  ) async {
    if (throwOnUpdateSyllabusGoalHours) {
      throw Exception('update syllabus goal hours error');
    }
    return super.updateSyllabusGoalHours(subjectId, targetHoursPerDay);
  }

  Future<Result<void>> redistributeWorkload(int missedMinutes, {String strategy = 'days:3'}) async {
    if (throwOnRedistribute) throw Exception('redistribute error');
    return Result.success(null);
  }
}

PlannerService _createService({
  _FakePlanRepository? planRepo,
  _FakeMasteryRepository? masteryRepo,
  _FakeTopicRepository? topicRepo,
  _FakeRoadmapRepository? roadmapRepo,
  _FakeSessionRepo? sessionRepo,
  _FakePendingActionRepo? pendingActionRepo,
  _FakePlanAdherenceOrchestrator? planOrchestrator,
  _FakeAdherenceRepo? adherenceRepo,
  _FakePlanContextRepository? planContextRepo,
  SyllabusResolver? syllabusResolver,
  PersonalLearningPlanService? planService,
  String? fixedStudentId,
}) {
  final pRepo = planRepo ?? _FakePlanRepository();
  final mRepo = masteryRepo ?? _FakeMasteryRepository();
  final tRepo = topicRepo ?? _FakeTopicRepository();
  final rRepo = roadmapRepo ?? _FakeRoadmapRepository();
  final sRepo = sessionRepo ?? _FakeSessionRepo();
  final paRepo = pendingActionRepo ?? _FakePendingActionRepo();
  final adapter = planOrchestrator ?? _FakePlanAdherenceOrchestrator();
  final resolver = syllabusResolver ?? SyllabusResolver(
    topicRepository: tRepo,
    masteryRepository: mRepo,
  );
  return PlannerService(
    planRepo: pRepo,
    masteryService: _FakeMasteryGraphService(),
    repository: mRepo,
    topicRepository: tRepo,
    roadmapRepo: rRepo,
    sessionRepo: sRepo,
    pendingActionRepo: paRepo,
    planOrchestrator: adapter,
    adherenceRepo: adherenceRepo,
    planContextRepo: planContextRepo ?? _FakePlanContextRepository(),
    syllabusResolver: resolver,
    planService: planService ??
        _FakePlanService(
          masteryService: _FakeMasteryGraphService(),
          repository: mRepo,
          topicRepository: tRepo,
          planRepository: pRepo,
          roadmapRepository: rRepo,
        ),
    fixedStudentId: fixedStudentId ?? 'test-student',
  );
}

_FakeErrorPlannerService _createErrorService({
  _FakePlanRepository? planRepo,
  _FakeMasteryRepository? masteryRepo,
  _FakeTopicRepository? topicRepo,
  _FakeRoadmapRepository? roadmapRepo,
  _FakeSessionRepo? sessionRepo,
  _FakePendingActionRepo? pendingActionRepo,
  _FakePlanAdherenceOrchestrator? planOrchestrator,
  PersonalLearningPlanService? planService,
  bool throwOnScheduleLesson = false,
  bool returnFalseOnScheduleLesson = false,
  bool throwOnAcceptPendingAction = false,
  bool throwOnDismissPendingAction = false,
  bool failOnDismissPendingAction = false,
  bool throwOnRedistribute = false,
  bool throwOnAdjustPace = false,
  bool throwOnUpdateSyllabusGoalHours = false,
  String? acceptPendingActionFailure,
  bool dismissAllMissedFailure = false,
  bool throwOnDismissAllMissed = false,
  bool updateRoadmapFailure = false,
  bool dismissPendingActionFailure = false,
}) {
  return _FakeErrorPlannerService(
    planRepo: planRepo ?? _FakePlanRepository(),
    planContextRepo: _FakePlanContextRepository(),
    masteryService: _FakeMasteryGraphService(),
    repository: masteryRepo ?? _FakeMasteryRepository(),
    topicRepository: topicRepo ?? _FakeTopicRepository(),
    roadmapRepo: roadmapRepo ?? _FakeRoadmapRepository(),
    sessionRepo: sessionRepo ?? _FakeSessionRepo(),
    pendingActionRepo: pendingActionRepo ?? _FakePendingActionRepo(),
    planOrchestrator: planOrchestrator ?? _FakePlanAdherenceOrchestrator(),
    planService: planService ??
        _FakePlanService(throwsOnRedistribute: throwOnRedistribute),
    fixedStudentId: 'test-student',
    throwOnScheduleLesson: throwOnScheduleLesson,
    returnFalseOnScheduleLesson: returnFalseOnScheduleLesson,
    throwOnAcceptPendingAction: throwOnAcceptPendingAction,
    throwOnDismissPendingAction: throwOnDismissPendingAction,
    failOnDismissPendingAction: failOnDismissPendingAction,
    throwOnRedistribute: throwOnRedistribute,
    throwOnAdjustPace: throwOnAdjustPace,
    throwOnUpdateSyllabusGoalHours: throwOnUpdateSyllabusGoalHours,
    acceptPendingActionFailure: acceptPendingActionFailure,
    dismissAllMissedFailure: dismissAllMissedFailure,
    throwOnDismissAllMissed: throwOnDismissAllMissed,
    updateRoadmapFailure: updateRoadmapFailure,
    dismissPendingActionFailure: dismissPendingActionFailure,
  );
}

ProviderContainer _createContainer({
  PlannerService? service,
  List<Override> extraOverrides = const [],
}) {  final overrides = <Override>[
    plannerServiceProvider.overrideWithValue(
      service ?? _createService(),
    ),
    ...extraOverrides,
  ];
  final container = ProviderContainer(overrides: overrides);
  addTearDown(container.dispose);
  return container;
}

class _FakePlansService extends PlannerService {
  Result<List<PersonalLearningPlan>> _result = Result.success(const []);

  _FakePlansService() : super(fixedStudentId: 'test-student');

  void setResult(Result<List<PersonalLearningPlan>> result) => _result = result;

  @override
  Future<Result<List<PersonalLearningPlan>>> getPlans() async => _result;
}
DailyPlan _day(DateTime date, int number) => DailyPlan(
      date: date,
      dayNumber: number,
      priorityTopics: const [],
      reviewQuestionIds: const [],
      stretchGoalQuestionIds: const [],
      targetQuestions: 5,
      targetMinutes: 30,
    );

PersonalLearningPlan _planWithDays(List<DailyPlan> days) =>
    PersonalLearningPlan(
      studentId: 'test-student',
      generatedAt: DateTime.now(),
      dailyPlans: days,
      summary: PlanSummary(
        totalQuestions: 0,
        totalMinutes: 0,
        newTopics: 0,
        reviewTopics: 0,
        estimatedCoverage: 0.0,
        focusAreas: const [],
      ),
      recommendations: const [],
    );

void main() {
  group('PlannerState', () {
    test('default state has correct initial values', () {
      const state = PlannerState();
      expect(state.plan, isNull);
      expect(state.roadmaps, isEmpty);
      expect(state.isGenerating, false);
      expect(state.isLoadingRoadmaps, false);
      expect(state.error, isNull);
      expect(state.successMessage, isNull);
      expect(state.pendingActions, isEmpty);
      expect(state.scheduledLessons, isEmpty);
      expect(state.adherenceDeviation, isNull);
      expect(state.activeTab, 0);
    });

    test('clearMessages clears error and successMessage', () {
      final state = PlannerState(error: 'err', successMessage: 'ok')
          .clearMessages();
      expect(state.error, isNull);
      expect(state.successMessage, isNull);
    });

    test('clearError clears only the error', () {
      final state = PlannerState(error: 'err', successMessage: 'ok')
          .clearError();
      expect(state.error, isNull);
      expect(state.successMessage, 'ok');
    });

    test('copyWith preserves existing values for null fields', () {
      final state = PlannerState(
        plan: null,
        roadmaps: const [],
        isGenerating: true,
        error: 'err',
        successMessage: 'ok',
        activeTab: 2,
      );
      final copied = state.copyWith(activeTab: 3);
      expect(copied.isGenerating, true);
      expect(copied.error, 'err');
      expect(copied.successMessage, 'ok');
      expect(copied.activeTab, 3);
    });


    test('an unrelated copyWith preserves error and successMessage (#2052)',
        () {
      final state = PlannerState(error: 'err', successMessage: 'ok');
      final copied = state.copyWith(isGenerating: true);
      expect(copied.error, 'err',
          reason: 'a pending error must survive an unrelated state update');
      expect(copied.successMessage, 'ok');
    });

    test('clearPlan explicitly clears a loaded plan (#2052)', () {
      final plan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime(2026, 1, 1),
        dailyPlans: const [],
        summary: PlanSummary(
          totalQuestions: 0,
          totalMinutes: 0,
          newTopics: 0,
          reviewTopics: 0,
          estimatedCoverage: 0,
          focusAreas: [],
        ),
        recommendations: const [],
      );
      final state = PlannerState(plan: plan, activeTab: 1);
      // copyWith cannot clear: null means "keep the current value".
      expect(state.copyWith().plan, same(plan));

      final cleared = state.clearPlan();
      expect(cleared.plan, isNull);
      expect(cleared.activeTab, 1, reason: 'only the plan is cleared');
    });

    test('clearDeviation explicitly clears adherenceDeviation (#2052)', () {
      final state = PlannerState(
        adherenceDeviation: const AdherenceDeviation(consecutiveLowDays: 3),
        successMessage: 'ok',
      );
      expect(state.copyWith().adherenceDeviation, isNotNull);

      final cleared = state.clearDeviation();
      expect(cleared.adherenceDeviation, isNull);
      expect(cleared.successMessage, 'ok', reason: 'only the deviation is cleared');
    });
  });

  group('PlannerNotifier', () {
    late _FakePlanRepository planRepo;
    late _FakeMasteryRepository masteryRepo;
    late AppLocalizationsEn l10n;
    late _FakeTopicRepository topicRepo;
    late _FakeRoadmapRepository roadmapRepo;
    late _FakeSessionRepo sessionRepo;
    late _FakePendingActionRepo pendingActionRepo;
    late _FakePlanAdherenceOrchestrator planOrchestrator;
    late _FakePlanService fakePlanService;
    late PlannerService service;
    late PlannerNotifier notifier;

    setUp(() {
      planRepo = _FakePlanRepository();
      masteryRepo = _FakeMasteryRepository();
      l10n = AppLocalizationsEn();
      topicRepo = _FakeTopicRepository();
      roadmapRepo = _FakeRoadmapRepository();
      sessionRepo = _FakeSessionRepo();
      pendingActionRepo = _FakePendingActionRepo();
      planOrchestrator = _FakePlanAdherenceOrchestrator();

      final syllabusResolver = SyllabusResolver(
        topicRepository: topicRepo,
        masteryRepository: masteryRepo,
      );

      fakePlanService = _FakePlanService(
        masteryService: _FakeMasteryGraphService(),
        repository: masteryRepo,
        topicRepository: topicRepo,
        planRepository: planRepo,
        roadmapRepository: roadmapRepo,
      );

      service = _createService(
        planRepo: planRepo,
        masteryRepo: masteryRepo,
        topicRepo: topicRepo,
        roadmapRepo: roadmapRepo,
        sessionRepo: sessionRepo,
        pendingActionRepo: pendingActionRepo,
        planOrchestrator: planOrchestrator,
        syllabusResolver: syllabusResolver,
        planService: fakePlanService,
      );

      notifier = PlannerNotifier(service);
    });

    group('initial state', () {
      test('starts with default state', () {
        expect(notifier.currentState.plan, isNull);
        expect(notifier.currentState.roadmaps, isEmpty);
        expect(notifier.currentState.isGenerating, false);
        expect(notifier.currentState.pendingActions, isEmpty);
        expect(notifier.currentState.activeTab, 0);
      });
    });

    group('setActiveTab', () {
      test('updates active tab index', () {
        notifier.setActiveTab(1);
        expect(notifier.currentState.activeTab, 1);
      });

      test('updates to different indices', () {
        notifier.setActiveTab(2);
        expect(notifier.currentState.activeTab, 2);
        notifier.setActiveTab(0);
        expect(notifier.currentState.activeTab, 0);
      });
    });

    group('clearMessages', () {
      test('clears error and success message', () {
        notifier.currentState = notifier.currentState.copyWith(
          error: 'test error',
          successMessage: 'test success',
        );
        notifier.clearMessages();
        expect(notifier.currentState.error, isNull);
        expect(notifier.currentState.successMessage, isNull);
      });
    });

    group('generatePlan', () {
      test('sets generating state during generation', () async {
        final future = notifier.generatePlan(
          course: 'Physics',
          daysValue: 7,
          hoursValue: 2,
          l10n: l10n,
        );

        expect(notifier.currentState.isGenerating, true);
        await future;
        expect(notifier.currentState.isGenerating, false);
      });

      test('stores plan on success', () async {
        await notifier.generatePlan(
          course: 'Physics',
          daysValue: 3,
          hoursValue: 1,
          l10n: l10n,
        );

        expect(notifier.currentState.plan, isNotNull);
        expect(notifier.currentState.plan!.studentId, 'test-student');
      });

      test('sets success message on generation', () async {
        await notifier.generatePlan(
          course: 'Physics',
          daysValue: 3,
          hoursValue: 1,
          l10n: l10n,
        );

        expect(notifier.currentState.successMessage,
            l10n.planGeneratedSuccessfully);
      });

      test('surfaces the service failure message instead of the generic text',
          () async {
        fakePlanService.returnsNull = true;

        await notifier.generatePlan(
          course: 'Physics',
          daysValue: 3,
          hoursValue: 1,
          l10n: l10n,
        );

        expect(notifier.currentState.isGenerating, false);
        expect(notifier.currentState.error, 'no plan generated');
        expect(notifier.currentState.error, isNot(l10n.failedToGeneratePlan));
      });

      test('sets error when service throws', () async {
        fakePlanService.throwsOnGenerate = true;

        await notifier.generatePlan(
          course: 'Physics',
          daysValue: 3,
          hoursValue: 1,
          l10n: l10n,
        );

        expect(notifier.currentState.isGenerating, false);
        expect(notifier.currentState.error, contains('plan generation error'));
      });

      test('rejects a second generation while one is in flight', () async {
        final gate = Completer<void>();
        fakePlanService.generateGate = gate;

        final first = notifier.generatePlan(
          course: 'Physics',
          daysValue: 3,
          hoursValue: 1,
          l10n: l10n,
        );
        expect(notifier.currentState.isGenerating, true);

        final second = notifier.generatePlan(
          course: 'Physics',
          daysValue: 3,
          hoursValue: 1,
          l10n: l10n,
        );

        gate.complete();
        await Future.wait([first, second]);

        // One generation run persists one plan - the second call is dropped.
        expect(fakePlanService.generateCalls, 1);
        expect(notifier.currentState.isGenerating, false);
      });
    });

    group('generatePlanFromSyllabus', () {
      test('generates plan from syllabus goals', () async {
        topicRepo.addTopic(Topic(
          id: 'topic-1',
          subjectId: 'sub_physics',
          title: 'Kinematics',
          description: 'Motion',
          syllabusText: 'IB Physics topic',
        ));
        masteryRepo.addMasteryState(
          MasteryState.initial(studentId: 'test-student', topicId: 'topic-1'),
        );

        await notifier.generatePlanFromSyllabus(
          syllabusGoals: [
            const SyllabusGoal(
              subjectId: 'sub_physics',
              subjectTitle: 'IB Physics',
              targetDays: 7,
              targetHoursPerDay: 2,
            ),
          ],
          daysValue: 7,
          hoursValue: 2,
          l10n: l10n,
        );

        expect(notifier.currentState.plan, isNotNull);
        expect(notifier.currentState.plan!.syllabusGoals, hasLength(1));
      });

      test('rejects a second syllabus generation while one is in flight',
          () async {
        topicRepo.addTopic(Topic(
          id: 'topic-1',
          subjectId: 'sub_physics',
          title: 'Kinematics',
          description: 'Motion',
          syllabusText: 'IB Physics topic',
        ));
        masteryRepo.addMasteryState(
          MasteryState.initial(studentId: 'test-student', topicId: 'topic-1'),
        );
        final gate = Completer<void>();
        fakePlanService.generateGate = gate;

        final first = notifier.generatePlanFromSyllabus(
          syllabusGoals: [
            const SyllabusGoal(
              subjectId: 'sub_physics',
              subjectTitle: 'IB Physics',
              targetDays: 7,
              targetHoursPerDay: 2,
            ),
          ],
          daysValue: 7,
          hoursValue: 2,
          l10n: l10n,
        );
        expect(notifier.currentState.isGenerating, true);

        final second = notifier.generatePlanFromSyllabus(
          syllabusGoals: [
            const SyllabusGoal(
              subjectId: 'sub_physics',
              subjectTitle: 'IB Physics',
              targetDays: 7,
              targetHoursPerDay: 2,
            ),
          ],
          daysValue: 7,
          hoursValue: 2,
          l10n: l10n,
        );

        gate.complete();
        await Future.wait([first, second]);

        expect(fakePlanService.syllabusCalls, 1);
        expect(notifier.currentState.isGenerating, false);
      });

      test('sets generating state', () async {
        final future = notifier.generatePlanFromSyllabus(
          syllabusGoals: [
            const SyllabusGoal(
              subjectId: 'sub_physics',
              subjectTitle: 'IB Physics',
              targetDays: 3,
              targetHoursPerDay: 1,
            ),
          ],
          daysValue: 3,
          hoursValue: 1,
          l10n: l10n,
        );

        expect(notifier.currentState.isGenerating, true);
        await future;
        expect(notifier.currentState.isGenerating, false);
      });

      test('surfaces the service failure message instead of the generic text',
          () async {
        fakePlanService.returnsNull = true;

        await notifier.generatePlanFromSyllabus(
          syllabusGoals: [
            const SyllabusGoal(
              subjectId: 'sub_physics',
              subjectTitle: 'IB Physics',
              targetDays: 3,
              targetHoursPerDay: 1,
            ),
          ],
          daysValue: 3,
          hoursValue: 1,
          l10n: l10n,
        );

        expect(notifier.currentState.isGenerating, false);
        expect(notifier.currentState.error, 'no plan generated');
        expect(
          notifier.currentState.error,
          isNot(l10n.failedToGenerateSyllabusPlan),
        );
      });

      test('sets error when service throws', () async {
        fakePlanService.throwsOnSyllabus = true;

        await notifier.generatePlanFromSyllabus(
          syllabusGoals: [
            const SyllabusGoal(
              subjectId: 'sub_physics',
              subjectTitle: 'IB Physics',
              targetDays: 3,
              targetHoursPerDay: 1,
            ),
          ],
          daysValue: 3,
          hoursValue: 1,
          l10n: l10n,
        );

        expect(notifier.currentState.isGenerating, false);
        expect(notifier.currentState.error, contains('syllabus generation error'));
      });

      test('multi-create 12-subject mixed-duration uses max days and unclamped sum hours', () async {
        // 12 subjects: mix of 7d/30d/90d at 3h/day — matches issue criteria.
        final goals = List<SyllabusGoal>.generate(12, (i) {
          final days = i % 3 == 0 ? 7 : (i % 3 == 1 ? 30 : 90);
          return SyllabusGoal(
            subjectId: 'sub-$i',
            subjectTitle: 'Subject $i',
            targetDays: days,
            targetHoursPerDay: 3,
          );
        });
        final dims = PlannerService.computeSyllabusDimensions(goals);

        await notifier.generatePlanFromSyllabus(
          syllabusGoals: goals,
          daysValue: dims.days.clamp(1, 365),
          hoursValue: dims.hours,
          l10n: l10n,
        );

        // max days = 90, sum hours = 36 (NOT clamped to 24)
        expect(fakePlanService.config.planDurationDays, equals(90));
        expect(fakePlanService.config.targetMinutesPerDay, equals(36 * 60));
        expect(notifier.currentState.error, isNull);
      });

      test('rejects duplicate subjects with subjectAlreadyInPlan error', () async {
        final goals = [
          SyllabusGoal(subjectId: 'dup', subjectTitle: 'Math', targetDays: 7, targetHoursPerDay: 2),
          SyllabusGoal(subjectId: 'dup', subjectTitle: 'Science', targetDays: 14, targetHoursPerDay: 3),
        ];
        await notifier.generatePlanFromSyllabus(
          syllabusGoals: goals,
          daysValue: 14,
          hoursValue: 5,
          l10n: l10n,
        );
        expect(notifier.currentState.error, l10n.subjectAlreadyInPlan);
        expect(notifier.currentState.isGenerating, false);
      });
    });

    group('createRoadmap', () {
      test('creates roadmap and adds to roadmaps list', () async {
        final l10n = AppLocalizationsEn();

        await notifier.createRoadmap(
          goal: 'Learn Physics',
          days: 30,
          l10n: l10n,
        );

        expect(notifier.currentState.roadmaps, isNotEmpty);
        expect(notifier.currentState.roadmaps.first.goal, 'Learn Physics');
      });

      test('creates roadmap with subject id', () async {
        final l10n = AppLocalizationsEn();
        topicRepo.addTopic(Topic(
          id: 'topic-physics-1',
          subjectId: 'sub_physics',
          title: 'Kinematics',
          description: 'Motion',
          syllabusText: 'IB Physics topic',
        ));

        await notifier.createRoadmap(
          goal: 'Learn Physics',
          days: 14,
          l10n: l10n,
          subjectId: 'sub_physics',
        );

        expect(notifier.currentState.roadmaps.first.subjectId, 'sub_physics');
      });

      test('returns failure and sets error when syllabus resolution fails',
          () async {
        // Subject without any topics: the roadmap would have topic-less
        // milestones, so creation must fail instead (#1262).
        final result = await notifier.createRoadmap(
          goal: 'Learn Physics',
          days: 14,
          l10n: AppLocalizationsEn(),
          subjectId: 'sub_without_topics',
        );

        expect(result.isFailure, isTrue);
        expect(notifier.currentState.error, 'Failed to create roadmap');
        expect(notifier.currentState.roadmaps, isEmpty);
      });

      test('sets error when service throws', () async {
        roadmapRepo.setThrowOnSaveRoadmap();
        final l10n = AppLocalizationsEn();

        await notifier.createRoadmap(
          goal: 'Learn Physics',
          days: 14,
          l10n: l10n,
        );

        expect(notifier.currentState.error, 'Failed to create roadmap');
      });

      test('returns the created roadmap as a success Result (#2298)', () async {
        final result = await notifier.createRoadmap(
          goal: 'Learn Physics',
          days: 30,
          l10n: AppLocalizationsEn(),
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.goal, 'Learn Physics');
      });

      test('returns a failure Result when the roadmap cannot be saved (#2298)',
          () async {
        roadmapRepo.setThrowOnSaveRoadmap();

        final result = await notifier.createRoadmap(
          goal: 'Learn Physics',
          days: 14,
          l10n: AppLocalizationsEn(),
        );

        expect(result.isFailure, isTrue);
        expect(notifier.currentState.error, 'Failed to create roadmap');
      });
    });

    group('updateRoadmap', () {
      test('sets error when the service returns a failure Result', () async {
        // #367: the discarded Result used to be reported as success.
        final failingService = _createErrorService(updateRoadmapFailure: true);
        final failingNotifier = PlannerNotifier(failingService);

        await failingNotifier.updateRoadmap(
          roadmapId: 'roadmap-1',
          goal: 'Updated goal',
          days: 7,
          l10n: l10n,
        );

        // #671: a failed mutation reports a generic error instead of the
        // create-roadmap message.
        expect(failingNotifier.currentState.error, l10n.somethingWentWrong);
        expect(failingNotifier.currentState.successMessage, isNull);
      });

      test('sets the success message when the update succeeds', () async {
        roadmapRepo.addRoadmap(RoadmapModel(
          id: 'roadmap-1',
          studentId: 'test-student',
          goal: 'Old goal',
          createdAt: DateTime(2026, 1, 1),
        ));

        await notifier.updateRoadmap(
          roadmapId: 'roadmap-1',
          goal: 'Updated goal',
          days: 7,
          l10n: l10n,
        );

        expect(notifier.currentState.error, isNull);
        expect(notifier.currentState.successMessage, l10n.roadmapUpdated);
        expect(notifier.currentState.roadmaps.first.goal, 'Updated goal');
      });
    });

    group('toggleMilestoneCompletion', () {
      test('toggles milestone and updates roadmaps', () async {
        final l10n = AppLocalizationsEn();

        await notifier.createRoadmap(
          goal: 'Learn Physics',
          days: 14,
          l10n: l10n,
        );

        final roadmap = notifier.currentState.roadmaps.first;
        final milestoneId = roadmap.milestones.first.id;

        await notifier.toggleMilestoneCompletion(
          roadmapId: roadmap.id,
          milestoneId: milestoneId,
          isCompleted: true,
          l10n: l10n,
        );

        final updated = notifier.currentState.roadmaps.first;
        final milestone = updated.milestones.firstWhere((m) => m.id == milestoneId);
        expect(milestone.isCompleted, true);
      });

      test('sets error when service throws', () async {
        final l10n = AppLocalizationsEn();
        await notifier.createRoadmap(
          goal: 'Learn Physics',
          days: 14,
          l10n: l10n,
        );
        final roadmap = notifier.currentState.roadmaps.first;
        roadmapRepo.setThrowOnLoadRoadmap();

        await notifier.toggleMilestoneCompletion(
          roadmapId: roadmap.id,
          milestoneId: 'nonexistent',
          isCompleted: true,
          l10n: l10n,
        );

        expect(notifier.currentState.error, 'Failed to update milestone');
      });
    });

    group('scheduleLesson', () {
      test('schedules lesson and refreshes scheduled lessons', () async {
        final success = await notifier.scheduleLesson(
          topicId: 'topic-1',
          topicTitle: 'Kinematics',
          subjectId: 'sub_physics',
          scheduledTime: DateTime.now().add(const Duration(days: 1)),
          durationMinutes: 30,
          l10n: l10n,
        );

        expect(success, true);
        expect(notifier.currentState.scheduledLessons, hasLength(1));
      });

      test('returns true and sets success message', () async {
        final success = await notifier.scheduleLesson(
          topicId: 'topic-1',
          topicTitle: 'Kinematics',
          subjectId: 'sub_physics',
          scheduledTime: DateTime.now().add(const Duration(days: 1)),
          l10n: l10n,
        );

        expect(success, true);
        expect(notifier.currentState.successMessage, 'Lesson scheduled');
      });

      test('sets error when service throws', () async {
        final fakeService = _createErrorService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          throwOnScheduleLesson: true,
        );
        final throwingNotifier = PlannerNotifier(fakeService);

        final result = await throwingNotifier.scheduleLesson(
          topicId: 'topic-1',
          topicTitle: 'Kinematics',
          subjectId: 'sub_physics',
          scheduledTime: DateTime.now(),
          l10n: l10n,
        );

        expect(result, false);
        expect(throwingNotifier.currentState.error, 'Failed to schedule lesson');
      });

      test('sets error when service returns false without throwing', () async {
        final fakeService = _createErrorService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          returnFalseOnScheduleLesson: true,
        );
        final failingNotifier = PlannerNotifier(fakeService);

        final result = await failingNotifier.scheduleLesson(
          topicId: 'topic-1',
          topicTitle: 'Kinematics',
          subjectId: 'sub_physics',
          scheduledTime: DateTime.now(),
          l10n: l10n,
        );

        expect(result, false);
        expect(
            failingNotifier.currentState.error, 'Failed to schedule lesson');
      });
    });

    group('cancelLesson', () {
      test('cancels lesson and removes from scheduled list', () async {
        await notifier.scheduleLesson(
          topicId: 'topic-1',
          topicTitle: 'Kinematics',
          subjectId: 'sub_physics',
          scheduledTime: DateTime.now().add(const Duration(days: 1)),
          l10n: l10n,
        );
        expect(notifier.currentState.scheduledLessons, hasLength(1));

        final success = await notifier.cancelLesson(
          notifier.currentState.scheduledLessons.first.id,
          l10n,
        );
        expect(success, true);
        expect(notifier.currentState.successMessage, 'Session deleted');
      });

      test('sets error when service throws', () async {
        final fakeService = _createErrorService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
        );
        final throwingNotifier = PlannerNotifier(fakeService);

        final result = await throwingNotifier.cancelLesson(
          'nonexistent',
          l10n,
        );
        expect(result, false);
      });
      test('sets error when the repository fails to save the cancellation',
          () async {
        await notifier.scheduleLesson(
          topicId: 'topic-1',
          topicTitle: 'Kinematics',
          subjectId: 'sub_physics',
          scheduledTime: DateTime.now().add(const Duration(days: 1)),
          l10n: l10n,
        );
        expect(notifier.currentState.scheduledLessons, hasLength(1));
        // A failed save is a Result.failure from the service (#2053), so
        // the provider must surface it instead of silently doing nothing.
        sessionRepo.returnFailureOnSave = true;

        final success = await notifier.cancelLesson(
          notifier.currentState.scheduledLessons.first.id,
          l10n,
        );

        expect(success, false);
        expect(notifier.currentState.error, 'Failed to schedule lesson');
      });
    });

    group('rescheduleLesson', () {
      test('reschedules lesson successfully', () async {
        await notifier.scheduleLesson(
          topicId: 'topic-1',
          topicTitle: 'Kinematics',
          subjectId: 'sub_physics',
          scheduledTime: DateTime.now().add(const Duration(days: 1)),
          l10n: l10n,
        );
        expect(notifier.currentState.scheduledLessons, hasLength(1));

        final sessionId = notifier.currentState.scheduledLessons.first.id;
        final newTime = DateTime.now().add(const Duration(days: 2));
        final success = await notifier.rescheduleLesson(
          sessionId: sessionId,
          newStartTime: newTime,
          durationMinutes: 45,
          l10n: l10n,
        );
        expect(success, true);
        expect(notifier.currentState.successMessage, 'Lesson scheduled');
      });

      test('returns false when session does not exist', () async {
        final result = await notifier.rescheduleLesson(
          sessionId: 'nonexistent',
          newStartTime: DateTime.now(),
          durationMinutes: 30,
          l10n: l10n,
        );
        expect(result, false);
        expect(notifier.currentState.error, 'Failed to schedule lesson');
      });
    });

    group('pending actions', () {
      test('acceptPendingAction removes from pending list', () async {
        // Accepting re-validates the topic before booking.
        topicRepo.addTopic(Topic(
          id: 'topic-1',
          subjectId: 'subject-1',
          title: 'Test Topic',
          description: '',
          syllabusText: '',
        ));
        pendingActionRepo.addAction(PendingActionModel(
          id: 'action-1',
          studentId: 'test-student',
          actionType: 'schedule',
          status: 'pending',
          topicTitle: 'Test Topic',
          payload: {
            'topicId': 'topic-1',
            'subjectId': 'subject-1',
            'scheduledTime': DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
            'durationMinutes': 30,
          },
        ));

        await notifier.loadPendingActions();
        expect(notifier.currentState.pendingActions, hasLength(1));

        await notifier.acceptPendingAction('action-1', l10n);
        expect(notifier.currentState.pendingActions, isEmpty);
      });

      test('dismissPendingAction removes from pending list', () async {
        pendingActionRepo.addAction(PendingActionModel(
          id: 'action-2',
          studentId: 'test-student',
          actionType: 'schedule',
          status: 'pending',
        ));

        await notifier.loadPendingActions();
        expect(notifier.currentState.pendingActions, hasLength(1));

        await notifier.dismissPendingAction('action-2', l10n);
        expect(notifier.currentState.pendingActions, isEmpty);
      });

      test('an unconfirmed action is listed apart until dismissed (#4096)',
          () async {
        pendingActionRepo.addAction(PendingActionModel(
          id: 'unsure',
          studentId: 'test-student',
          actionType: 'schedule',
          status: 'executed-unconfirmed',
        ));

        await notifier.loadPendingActions();
        expect(notifier.currentState.pendingActions, isEmpty);
        expect(notifier.currentState.actionsNeedingReview.single.id, 'unsure');

        await notifier.dismissPendingAction('unsure', l10n);
        expect(notifier.currentState.actionsNeedingReview, isEmpty);
        expect((await pendingActionRepo.get('unsure')).data!.status,
            'rejected');
      });

      test('acceptPendingAction sets success message', () async {
        // Accepting re-validates the topic before booking.
        topicRepo.addTopic(Topic(
          id: 'topic-1',
          subjectId: 'subject-1',
          title: 'Test Topic',
          description: '',
          syllabusText: '',
        ));
        pendingActionRepo.addAction(PendingActionModel(
          id: 'action-3',
          studentId: 'test-student',
          actionType: 'schedule',
          status: 'pending',
          topicTitle: 'Test Topic',
          payload: {
            'topicId': 'topic-1',
            'subjectId': 'subject-1',
            'scheduledTime': DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
            'durationMinutes': 30,
          },
        ));
        await notifier.loadPendingActions();

        await notifier.acceptPendingAction('action-3', l10n);

        expect(notifier.currentState.successMessage, 'Action accepted');
      });

      test('acceptPendingAction sets error when service throws', () async {
        final fakeService = _createErrorService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          throwOnAcceptPendingAction: true,
        );
        final throwingNotifier = PlannerNotifier(fakeService);

        pendingActionRepo.addAction(PendingActionModel(
          id: 'action-4',
          studentId: 'test-student',
          actionType: 'schedule',
          status: 'pending',
        ));

        await throwingNotifier.acceptPendingAction('action-4', l10n);

        expect(throwingNotifier.currentState.error, 'Failed to accept action');
      });

      test('dismissPendingAction sets error on a failure Result', () async {
        // #367: a Result.failure (not a throw) must not be swallowed.
        final failingService = _createErrorService(
          pendingActionRepo: pendingActionRepo,
          dismissPendingActionFailure: true,
        );
        final failingNotifier = PlannerNotifier(failingService);

        await failingNotifier.dismissPendingAction('action-x', l10n);

        expect(failingNotifier.currentState.error, l10n.failedToDismissAction);
      });

      test('dismissPendingAction sets error when service throws', () async {
        final fakeService = _createErrorService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          throwOnDismissPendingAction: true,
        );
        final throwingNotifier = PlannerNotifier(fakeService);

        pendingActionRepo.addAction(PendingActionModel(
          id: 'action-5',
          studentId: 'test-student',
          actionType: 'schedule',
          status: 'pending',
        ));

        await throwingNotifier.dismissPendingAction('action-5', l10n);

        expect(throwingNotifier.currentState.error, 'Failed to dismiss action');
      });

      test(
          'dismissPendingAction surfaces a Result.failure and reloads the '
          'persisted list (#2369/#367)', () async {
        pendingActionRepo.addAction(PendingActionModel(
          id: 'action-6',
          studentId: 'test-student',
          actionType: 'schedule',
          status: 'pending',
        ));
        final failingService = _createErrorService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          failOnDismissPendingAction: true,
        );
        final failingNotifier = PlannerNotifier(failingService);
        await failingNotifier.loadPendingActions();
        expect(failingNotifier.currentState.pendingActions, hasLength(1));
        final reloadsBefore = pendingActionRepo.getPendingCalls;

        await failingNotifier.dismissPendingAction('action-6', l10n);

        expect(failingNotifier.currentState.error, l10n.failedToDismissAction);
        expect(pendingActionRepo.getPendingCalls, greaterThan(reloadsBefore),
            reason: 'a failed save can leave partial state behind (#367), '
                'so reload to show what persisted - the error explains it');
      });

      test('acceptPendingAction on non-existent action', () async {
        await notifier.acceptPendingAction('non-existent', l10n);

        expect(notifier.currentState.error, 'Failed to execute action — missing parameters');
        expect(notifier.currentState.successMessage, isNull);
      });

      test('concurrent accepts execute only once and clear the guard', () async {
        // Master's accept path re-validates the topic before booking.
        topicRepo.addTopic(Topic(
          id: 'topic-1',
          subjectId: 'subject-1',
          title: 'Kinematics',
          description: '',
          syllabusText: '',
        ));
        pendingActionRepo.addAction(PendingActionModel(
          id: 'action-6',
          studentId: 'test-student',
          actionType: 'schedule',
          status: 'pending',
          topicTitle: 'Test Topic',
          payload: {
            'topicId': 'topic-1',
            'subjectId': 'subject-1',
            'scheduledTime': DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
            'durationMinutes': 30,
          },
        ));

        await Future.wait([
          notifier.acceptPendingAction('action-6', l10n),
          notifier.acceptPendingAction('action-6', l10n),
        ]);

        expect((await sessionRepo.getAll()).data, hasLength(1));
        expect((await pendingActionRepo.get('action-6')).data?.status, 'completed');
        expect(notifier.currentState.acceptingActionIds, isEmpty);
      });

      test('acceptPendingAction surfaces the refusal message', () async {
        // e.g. #2781: the active plan changed since the proposal, so the
        // service refuses with a localized explanation instead of a generic
        // failure.
        const refusal = 'The active plan changed since this proposal.';
        final fakeService = _createErrorService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          acceptPendingActionFailure: refusal,
        );
        final refusingNotifier = PlannerNotifier(fakeService);
        pendingActionRepo.addAction(PendingActionModel(
          id: 'action-stale',
          studentId: 'test-student',
          actionType: 'createPlan',
          status: 'pending',
        ));

        await refusingNotifier.acceptPendingAction('action-stale', l10n);

        expect(refusingNotifier.currentState.error, refusal);
        expect(refusingNotifier.currentState.successMessage, isNull);
      });

      test('acceptPendingAction reloads scheduled lessons after booking',
          () async {
        topicRepo.addTopic(Topic(
          id: 'topic-1',
          subjectId: 'subject-1',
          title: 'Kinematics',
          description: '',
          syllabusText: '',
        ));
        pendingActionRepo.addAction(PendingActionModel(
          id: 'action-reload-lessons',
          studentId: 'test-student',
          actionType: 'schedule',
          status: 'pending',
          topicTitle: 'Test Topic',
          payload: {
            'topicId': 'topic-1',
            'subjectId': 'subject-1',
            'scheduledTime':
                DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
            'durationMinutes': 30,
          },
        ));

        // Only the pending list used to be reloaded, so a lesson booked by
        // the executor stayed invisible until the tab was re-entered.
        await notifier.acceptPendingAction('action-reload-lessons', l10n);

        expect(notifier.currentState.scheduledLessons, hasLength(1));
        expect(
          notifier.currentState.scheduledLessons.first.topicId,
          'topic-1',
        );
      });

      test('acceptPendingAction reloads the existing plan', () async {
        topicRepo.addTopic(Topic(
          id: 'topic-1',
          subjectId: 'subject-1',
          title: 'Kinematics',
          description: '',
          syllabusText: '',
        ));
        planRepo.setPlan(PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: DateTime.now(),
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
        ));
        pendingActionRepo.addAction(PendingActionModel(
          id: 'action-reload-plan',
          studentId: 'test-student',
          actionType: 'schedule',
          status: 'pending',
          topicTitle: 'Test Topic',
          payload: {
            'topicId': 'topic-1',
            'subjectId': 'subject-1',
            'scheduledTime':
                DateTime.now().add(const Duration(hours: 2)).toIso8601String(),
            'durationMinutes': 30,
          },
        ));
        expect(notifier.currentState.plan, isNull);

        await notifier.acceptPendingAction('action-reload-plan', l10n);

        expect(notifier.currentState.plan, isNotNull);
      });

      test('dismissPendingAction reloads the existing plan', () async {
        planRepo.setPlan(PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: DateTime.now(),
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
        ));
        pendingActionRepo.addAction(PendingActionModel(
          id: 'action-dismiss-plan',
          studentId: 'test-student',
          actionType: 'schedule',
          status: 'pending',
        ));
        expect(notifier.currentState.plan, isNull);

        await notifier.dismissPendingAction('action-dismiss-plan', l10n);

        expect(notifier.currentState.plan, isNotNull);
      });
    });

    group('regenerated plan becomes the active one (#2289)', () {
      PersonalLearningPlan plan(String id) => PersonalLearningPlan(
            planId: id,
            studentId: 'test-student',
            generatedAt: DateTime(2026),
            dailyPlans: const [],
            summary: PlanSummary(
              totalQuestions: 0,
              totalMinutes: 0,
              newTopics: 0,
              reviewTopics: 0,
              estimatedCoverage: 0,
              focusAreas: const [],
            ),
            recommendations: const [],
          );

      for (final catchUp in [false, true]) {
        test(catchUp ? 'through catch-up' : 'directly', () async {
          // Like PlanAdherenceOrchestrator, the plan is already saved.
          final regenerated = plan('regenerated');
          planOrchestrator.setRegeneratedPlan(regenerated);
          planRepo.setPlan(regenerated);
          final container = _createContainer(service: service);
          container.read(activePlanIdProvider.notifier).state = 'old';
          var listReads = 0;
          container.listen(plansProvider, (_, __) => listReads++);
          final planner = container.read(plannerProvider.notifier);

          await (catchUp
              ? planner.catchUpWithStrategy('regenerate', 2, l10n)
              : planner.regenerateFromAdherence(l10n));

          expect(container.read(activePlanIdProvider), 'regenerated');
          expect(container.read(plannerProvider).plan!.planId, 'regenerated');
          await container.read(plansProvider.future);
          expect(listReads, greaterThan(0));
        });
      }
    });

    group('regenerateFromAdherence', () {
      test('shows error when plan adapter returns null', () async {
        await notifier.regenerateFromAdherence(l10n);
        expect(notifier.currentState.isGenerating, false);
        expect(notifier.currentState.error, isNotNull);
      });

      test('regenerates plan successfully', () async {
        planOrchestrator.setRegeneratedPlan(PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: DateTime.now(),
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
        ));

        await notifier.regenerateFromAdherence(l10n);

        expect(notifier.currentState.isGenerating, false);
        expect(notifier.currentState.plan, isNotNull);
        expect(notifier.currentState.successMessage, 'Plan regenerated based on your adherence');
      });

      test('sets error when service throws', () async {
        planOrchestrator.setThrowOnSuggestRegeneration();

        await notifier.regenerateFromAdherence(l10n);

        expect(notifier.currentState.isGenerating, false);
        expect(notifier.currentState.error, l10n.somethingWentWrong);
      });

      test('clears the adherence deviation after a successful regeneration',
          () async {
        planOrchestrator.setDeviation(const AdherenceDeviation(
          requiresRegeneration: true,
          message: 'old prompt',
        ));
        await notifier.checkAdherence();
        expect(notifier.currentState.adherenceDeviation, isNotNull);

        planOrchestrator.setRegeneratedPlan(PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: DateTime.now(),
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
        ));

        await notifier.regenerateFromAdherence(l10n);

        expect(notifier.currentState.adherenceDeviation, isNull);
      });
    });

    group('loadExistingPlan', () {
      test('loads plan into state when plan exists', () async {
        planRepo.setPlan(PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: DateTime.now(),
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
        ));

        await notifier.loadExistingPlan();

        expect(notifier.currentState.plan, isNotNull);
        expect(notifier.currentState.plan!.studentId, 'test-student');
      });

      test('derives completed days from adherence records (#566)', () async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final yesterday = DateTime(now.year, now.month, now.day - 1);
        DailyPlan day(DateTime date, int number) => DailyPlan(
          date: date,
          dayNumber: number,
          priorityTopics: const [],
          reviewQuestionIds: const [],
          stretchGoalQuestionIds: const [],
          targetQuestions: 10,
          targetMinutes: 30,
        );
        final planRepo = _FakePlanRepository()
          ..setPlan(
            PersonalLearningPlan(
              studentId: 'test-student',
              generatedAt: now,
              dailyPlans: [day(today, 1), day(yesterday, 2)],
              summary: PlanSummary(
                totalQuestions: 20,
                totalMinutes: 60,
                newTopics: 0,
                reviewTopics: 2,
                estimatedCoverage: 0.0,
                focusAreas: const [],
              ),
              recommendations: const [],
            ),
          );
        final adherenceRepo = _FakeAdherenceRepo()
          ..addRecord(
            PlanAdherenceModel(
              id: 'ad-1',
              studentId: 'test-student',
              date: today,
              adherenceScore: 0.75,
            ),
          )
          ..addRecord(
            PlanAdherenceModel(
              id: 'ad-2',
              studentId: 'test-student',
              date: yesterday,
              adherenceScore: 0.2,
            ),
          );
        final derivedNotifier = PlannerNotifier(
          _createService(planRepo: planRepo, adherenceRepo: adherenceRepo),
        );

        await derivedNotifier.loadExistingPlan();

        expect(derivedNotifier.currentState.completedDays, {today});

        planRepo.setPlan(null);
        await derivedNotifier.loadExistingPlan();

        expect(derivedNotifier.currentState.completedDays, isEmpty);
      });

      test('does not update state when no plan exists', () async {
        await notifier.loadExistingPlan();

        expect(notifier.currentState.plan, isNull);
      });

      test('completes a day from its mean adherence, not one record (#522)',
          () async {
        DailyPlan day(int d) => DailyPlan(
              date: DateTime(2026, 3, d, 10),
              dayNumber: d,
              priorityTopics: const [],
              reviewQuestionIds: const [],
              stretchGoalQuestionIds: const [],
              targetQuestions: 10,
              targetMinutes: 30,
            );
        final dayPlanRepo = _FakePlanRepository()
          ..setPlan(PersonalLearningPlan(
            studentId: 'test-student',
            generatedAt: DateTime(2026, 3, 1),
            dailyPlans: [day(1), day(2)],
            summary: PlanSummary(
              totalQuestions: 20,
              totalMinutes: 60,
              newTopics: 0,
              reviewTopics: 0,
              estimatedCoverage: 0.0,
              focusAreas: const [],
            ),
            recommendations: const [],
          ));
        PlanAdherenceModel record(String id, int d, double score) =>
            PlanAdherenceModel(
              id: id,
              studentId: 'test-student',
              date: DateTime(2026, 3, d, 9),
              plannedMinutes: 30,
              actualMinutes: 10,
              adherenceScore: score,
            );
        final adherence = _FakeAdherenceRepo()
          // Mar 1: one good record listed first, mean 0.3 -> not completed.
          ..addRecord(record('a1', 1, 0.9))
          ..addRecord(record('a2', 1, 0.0))
          ..addRecord(record('a3', 1, 0.0))
          // Mar 2: one weak record listed first, mean 0.6 -> completed.
          ..addRecord(record('b1', 2, 0.3))
          ..addRecord(record('b2', 2, 0.9));
        final dayNotifier = PlannerNotifier(_createService(
          planRepo: dayPlanRepo,
          adherenceRepo: adherence,
          fixedStudentId: 'test-student',
        ));
        addTearDown(dayNotifier.dispose);

        await dayNotifier.loadExistingPlan();

        // Completion lives in the derived lookup now, not on the day (#566).
        final completed = dayNotifier.currentState.completedDays;
        expect(completed.contains(DateTime(2026, 3, 1)), isFalse);
        expect(completed.contains(DateTime(2026, 3, 2)), isTrue);
      });

      test('clears the stale plan when no plan exists anymore (#2052)', () async {
        planRepo.setPlan(PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: DateTime.now(),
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
        ));
        await notifier.loadExistingPlan();
        expect(notifier.currentState.plan, isNotNull);

        planRepo.setPlan(null);
        await notifier.loadExistingPlan();

        expect(notifier.currentState.plan, isNull,
            reason: 'a plan that no longer exists must not stay displayed');
      });

      test('keeps an unshown error across a later load (#2052)', () async {
        // With no plan seeded, adjusting the pace fails and sets an error.
        await notifier.adjustPace(45, l10n);
        final error = notifier.currentState.error;
        expect(error, l10n.failedToAdjustPlan);

        await notifier.loadPendingActions();

        expect(notifier.currentState.error, error,
            reason: 'only a clearMessages call may dismiss a pending error');
      });

      test('a successful load clears a stale error banner (#3675)', () async {
        notifier.currentState =
            notifier.currentState.copyWith(error: 'stale-banner');

        await notifier.loadExistingPlan();

        expect(notifier.currentState.error, isNull,
            reason: 'a load that succeeds leaves no failure banner behind');
      });

      test('a successful load with a plan clears a stale error (#3675)',
          () async {
        planRepo.setPlan(PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: DateTime.now(),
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
        ));
        notifier.currentState =
            notifier.currentState.copyWith(error: 'stale-banner');

        await notifier.loadExistingPlan();

        expect(notifier.currentState.error, isNull);
        expect(notifier.currentState.plan, isNotNull);
      });

      test('keeps a roadmaps-load failure: only its own retry clears it (#3675)',
          () async {
        notifier.currentState =
            notifier.currentState.copyWith(error: 'failedToLoadRoadmaps');

        await notifier.loadExistingPlan();

        expect(notifier.currentState.error, 'failedToLoadRoadmaps',
            reason: 'a plan success says nothing about the roadmaps');
      });

      test('handles exception gracefully', () async {
        planRepo.setThrowOnLoadPlan();

        await notifier.loadExistingPlan();

        expect(notifier.currentState.plan, isNull);
      });

      test('surfaces a failed read as an error, not the no-plan state',
          () async {
        planRepo.setReturnFailureOnLoadPlan();

        await notifier.loadExistingPlan();

        expect(notifier.currentState.plan, isNull);
        expect(notifier.currentState.error, 'failedToLoadPlan');
      });

      test('plan progress throws on a failed plan read', () async {
        planRepo.setReturnFailureOnLoadPlan();
        final container = _createContainer(service: service);

        await expectLater(
          container.read(planProgressProvider.future),
          throwsA(isA<PlanProgressException>()),
        );
      });
      test('keeps day completion when the adherence read fails (#2551)',
          () async {
        final adherenceRepo = _FakeAdherenceRepo();
        final localNotifier = PlannerNotifier(
          _createService(planRepo: planRepo, adherenceRepo: adherenceRepo),
        );
        final today = DateTime.now();
        planRepo.setPlan(_planWithDays([_day(today, 1)]));
        adherenceRepo.addRecord(PlanAdherenceModel(
          id: 'r1',
          studentId: 'test-student',
          date: today,
          adherenceScore: 0.9,
        ));

        await localNotifier.loadExistingPlan();
        expect(localNotifier.currentState.error, isNull);
        expect(localNotifier.currentState.completedDays, isNotEmpty,
        );

        adherenceRepo.setReturnFailureOnGetByStudent();
        await localNotifier.loadExistingPlan();

        expect(
          localNotifier.currentState.completedDays,
          isNotEmpty,
          reason: 'a failed adherence read must not wipe completion marks',
        );
        expect(localNotifier.currentState.error, 'failedToLoadPlan');
      });

      test('surfaces a failed plan read instead of silently keeping stale '
          'state (#2551)', () async {
        final adherenceRepo = _FakeAdherenceRepo();
        final localNotifier = PlannerNotifier(
          _createService(planRepo: planRepo, adherenceRepo: adherenceRepo),
        );
        planRepo.setPlan(_planWithDays([_day(DateTime.now(), 1)]));

        await localNotifier.loadExistingPlan();
        expect(localNotifier.currentState.plan, isNotNull);
        expect(localNotifier.currentState.error, isNull);

        planRepo.setReturnFailureOnLoadPlan();
        await localNotifier.loadExistingPlan();

        expect(localNotifier.currentState.error, 'failedToLoadPlan');
        expect(localNotifier.currentState.plan, isNotNull,
            reason: 'the previously loaded plan must stay visible');
      });

      test('a successful adherence read still annotates days normally '
          '(#2551)', () async {
        final adherenceRepo = _FakeAdherenceRepo();
        final localNotifier = PlannerNotifier(
          _createService(planRepo: planRepo, adherenceRepo: adherenceRepo),
        );
        final today = DateTime.now().dateOnly;
        final tomorrow = DateTime(today.year, today.month, today.day + 1);
        planRepo.setPlan(
          _planWithDays([_day(today, 1), _day(tomorrow, 2)]),
        );
        adherenceRepo.addRecord(PlanAdherenceModel(
          id: 'r1',
          studentId: 'test-student',
          date: today,
          adherenceScore: 0.9,
        ));

        await localNotifier.loadExistingPlan();

        expect(localNotifier.currentState.error, isNull);
        final completed = localNotifier.currentState.completedDays;
        expect(completed, contains(today));
        expect(completed, isNot(contains(tomorrow)),
            reason: 'a successful empty read for a day is not an error');
      });
    });
    group('roadmap mutations (#671)', () {
      Future<void> update() => notifier.updateRoadmap(
        roadmapId: 'r', goal: 'Updated', days: 7, l10n: l10n,
      );

      test('reports a missing roadmap', () async {
        await update();
        expect(notifier.currentState.error, l10n.errorApiNotFound);
        expect(notifier.currentState.successMessage, isNull);
      });

      test('failed update clears earlier success', () async {
        roadmapRepo.addRoadmap(RoadmapModel(
          id: 'r', studentId: 'test-student', goal: 'Old', createdAt: DateTime.now(),
        ));
        await update();
        expect(notifier.currentState.successMessage, l10n.roadmapUpdated);
        roadmapRepo.failWrites = true;
        await update();
        expect(notifier.currentState.error, l10n.somethingWentWrong);
        expect(notifier.currentState.successMessage, isNull);
      });

      test('failed delete never announces success', () async {
        roadmapRepo.failWrites = true;
        await notifier.deleteRoadmap('r', l10n);
        expect(notifier.currentState.error, l10n.somethingWentWrong);
        expect(notifier.currentState.successMessage, isNull);
      });
    });

    group('loadRoadmaps', () {
      test('loads roadmaps into state', () async {
        roadmapRepo.addRoadmap(RoadmapModel(
          id: 'rm-1',
          studentId: 'test-student',
          goal: 'Learn Dart',
          createdAt: DateTime.now(),
        ));

        await notifier.loadRoadmaps();

        expect(notifier.currentState.roadmaps, hasLength(1));
        expect(notifier.currentState.roadmaps.first.goal, 'Learn Dart');
        expect(notifier.currentState.isLoadingRoadmaps, false);
      });

      test('handles exception gracefully', () async {
        notifier.currentState = notifier.currentState.copyWith(
          roadmaps: [],
          isLoadingRoadmaps: false,
        );
        roadmapRepo.setThrowOnGetRoadmaps();

        await notifier.loadRoadmaps();

        expect(notifier.currentState.isLoadingRoadmaps, false);
        expect(notifier.currentState.roadmaps, isEmpty);
      });

      test('a successful load clears a stale error banner (#3675)', () async {
        notifier.currentState =
            notifier.currentState.copyWith(error: 'stale-banner');

        await notifier.loadRoadmaps();

        expect(notifier.currentState.error, isNull);
      });

      test('keeps a plan-load failure: only its own retry clears it (#3675)',
          () async {
        notifier.currentState =
            notifier.currentState.copyWith(error: 'failedToLoadPlan');

        await notifier.loadRoadmaps();

        expect(notifier.currentState.error, 'failedToLoadPlan',
            reason: 'a roadmaps success says nothing about the plan');
      });
    });

    group('loadPendingActions', () {
      test('loads pending actions into state', () async {
        pendingActionRepo.addAction(PendingActionModel(
          id: 'pa-1',
          studentId: 'test-student',
          actionType: 'review',
          status: 'pending',
        ));

        await notifier.loadPendingActions();

        expect(notifier.currentState.pendingActions, hasLength(1));
        expect(notifier.currentState.pendingActions.first.id, 'pa-1');
      });

      test('handles exception gracefully', () async {
        pendingActionRepo.setThrowOnGetPending();

        await notifier.loadPendingActions();

        expect(notifier.currentState.pendingActions, isEmpty);
      });
    });

    group('loadScheduledLessons', () {
      test('loads scheduled lessons into state', () async {
        sessionRepo.addSession(Session(
          id: 'ts-1',
          studentId: 'test-student',
          subjectId: 'sub_physics',
          topicId: 'topic-1',
          startTime: DateTime.now().add(const Duration(days: 1)),
          type: SessionType.tutoring,
          status: SessionStatus.planned,
          tutorMetadata: TutorMetadata(topicTitle: 'Kinematics'),
        ));

        await notifier.loadScheduledLessons();

        expect(notifier.currentState.scheduledLessons, hasLength(1));
        expect(notifier.currentState.scheduledLessons.first.id, 'ts-1');
      });

      test('handles exception gracefully', () async {
        sessionRepo.setThrowOnGetSessions();

        await notifier.loadScheduledLessons();

        expect(notifier.currentState.scheduledLessons, isEmpty);
      });
    });

    group('loadMissedLessons', () {
      test('flags a failed read instead of an empty caught-up state',
          () async {
        // #525: the UI reads missedLessonsFailed to decide between
        // "all caught up" and an error/retry state.
        sessionRepo.returnFailureOnGetAll = true;

        await notifier.loadMissedLessons();

        expect(notifier.currentState.missedLessons, isEmpty);
        expect(notifier.currentState.missedLessonsFailed, isTrue);
      });

      test('clears the failure flag on a successful read', () async {
        notifier.currentState =
            notifier.currentState.copyWith(missedLessonsFailed: true);

        await notifier.loadMissedLessons();

        expect(notifier.currentState.missedLessonsFailed, isFalse);
      });

      test('handles exception gracefully', () async {
        sessionRepo.setThrowOnGetSessions();

        await notifier.loadMissedLessons();

        expect(notifier.currentState.missedLessonsFailed, isTrue);
      });
    });

    group('dismissAllMissed', () {
      Session missedSession(String id, {required Duration ago}) => Session(
            id: id,
            studentId: 'test-student',
            startTime: DateTime.now().subtract(ago),
            plannedDurationMinutes: 30,
          );

      test('success clears the list and reports the success message',
          () async {
        sessionRepo.addSession(
            missedSession('missed-a', ago: const Duration(hours: 2)));
        sessionRepo.addSession(
            missedSession('missed-b', ago: const Duration(hours: 3)));
        await notifier.loadMissedLessons();
        expect(notifier.currentState.missedLessons, hasLength(2));

        await notifier.dismissAllMissed(l10n);

        expect(notifier.currentState.missedLessons, isEmpty);
        expect(notifier.currentState.successMessage, l10n.missedDismissed);
        expect(notifier.currentState.error, isNull);
      });

      test('a failure Result sets the error, no success, and reloads the list',
          () async {
        // #367: the service Result (not only a throw) must be honoured.
        final failingService = _createErrorService(
          sessionRepo: sessionRepo,
          dismissAllMissedFailure: true,
        );
        final failingNotifier = PlannerNotifier(failingService);
        sessionRepo.addSession(
            missedSession('missed-a', ago: const Duration(hours: 2)));
        await failingNotifier.loadMissedLessons();
        expect(failingNotifier.currentState.missedLessons, hasLength(1));

        await failingNotifier.dismissAllMissed(l10n);

        expect(failingNotifier.currentState.error, l10n.failedToDismissMissed);
        expect(failingNotifier.currentState.successMessage, isNull);
        // The list was reloaded, not left stale.
        expect(failingNotifier.currentState.missedLessons, hasLength(1));
        expect(failingService.getMissedLessonsCalls, 2);
      });

      test('a thrown failure still reloads the list before the error',
          () async {
        final throwingService = _createErrorService(
          sessionRepo: sessionRepo,
          throwOnDismissAllMissed: true,
        );
        final throwingNotifier = PlannerNotifier(throwingService);
        sessionRepo.addSession(
            missedSession('missed-a', ago: const Duration(hours: 2)));
        await throwingNotifier.loadMissedLessons();
        expect(throwingNotifier.currentState.missedLessons, hasLength(1));

        await throwingNotifier.dismissAllMissed(l10n);

        expect(throwingNotifier.currentState.error, l10n.failedToDismissMissed);
        expect(throwingNotifier.currentState.successMessage, isNull);
        expect(throwingService.getMissedLessonsCalls, 2);
      });

      test('a partial failure keeps the persisted remainder visible',
          () async {
        sessionRepo.addSession(
            missedSession('missed-a', ago: const Duration(hours: 2)));
        sessionRepo.addSession(
            missedSession('missed-b', ago: const Duration(hours: 3)));
        sessionRepo.setFailSaveForId('missed-b');
        await notifier.loadMissedLessons();
        expect(notifier.currentState.missedLessons, hasLength(2));

        await notifier.dismissAllMissed(l10n);

        // Newest first: missed-a was persisted as cancelled, missed-b failed.
        expect(sessionRepo.savedIds, ['missed-a', 'missed-b']);
        expect(
          notifier.currentState.missedLessons.map((s) => s.id),
          ['missed-b'],
        );
        expect(notifier.currentState.error, l10n.failedToDismissMissed);
        expect(notifier.currentState.successMessage, isNull);
      });
    });

    group('checkAdherence', () {
      test('updates state with adherence deviation', () async {
        planOrchestrator.setDeviation(const AdherenceDeviation(
          consecutiveLowDays: 5,
          averageAdherence: 0.4,
          requiresRegeneration: true,
          message: 'Low adherence detected',
        ));

        await notifier.checkAdherence();

        expect(notifier.currentState.adherenceDeviation, isNotNull);
        expect(notifier.currentState.adherenceDeviation!.consecutiveLowDays, 5);
        expect(notifier.currentState.adherenceDeviation!.requiresRegeneration, true);
      });

      test('sets default deviation when adapter returns no significant deviation', () async {
        await notifier.checkAdherence();

        expect(notifier.currentState.adherenceDeviation, isNotNull);
        expect(notifier.currentState.adherenceDeviation!.consecutiveLowDays, 0);
        expect(notifier.currentState.adherenceDeviation!.requiresRegeneration, false);
      });

      test('handles exception gracefully', () async {
        planOrchestrator.setThrowOnCheckAdherence();

        await notifier.checkAdherence();

        expect(notifier.currentState.adherenceDeviation, isNull);
      });

      test('clears a previous deviation when the adherence read fails',
          () async {
        planOrchestrator.setDeviation(const AdherenceDeviation(
          consecutiveLowDays: 5,
          missedMinutes: 90,
          requiresRegeneration: true,
          message: 'previous deviation',
        ));
        await notifier.checkAdherence();
        expect(notifier.currentState.adherenceDeviation!.missedMinutes, 90);

        planOrchestrator.setFailOnCheckAdherence();
        await notifier.checkAdherence();

        expect(notifier.currentState.adherenceDeviation, isNull);
        expect(notifier.currentState.error, 'failedToCheckAdherence');
      });

      test('clears a previous deviation when the adherence read throws',
          () async {
        planOrchestrator.setDeviation(const AdherenceDeviation(
          consecutiveLowDays: 5,
          missedMinutes: 90,
          requiresRegeneration: true,
          message: 'previous deviation',
        ));
        await notifier.checkAdherence();
        expect(notifier.currentState.adherenceDeviation!.missedMinutes, 90);

        planOrchestrator.setThrowOnCheckAdherence();
        await notifier.checkAdherence();

        expect(notifier.currentState.adherenceDeviation, isNull);
        expect(notifier.currentState.error, 'failedToCheckAdherence');
      });
    });

    group('loadInitialData', () {
      test('loads plan and roadmaps', () async {
        await notifier.loadInitialData();
        expect(notifier.currentState.plan, isNull);
        expect(notifier.currentState.roadmaps, isEmpty);
      });

      test('loads plan and roadmaps when data exists', () async {
        planRepo.setPlan(PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: DateTime.now(),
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
        ));
        roadmapRepo.addRoadmap(RoadmapModel(
          id: 'rm-init',
          studentId: 'test-student',
          goal: 'Master Math',
          createdAt: DateTime.now(),
        ));

        await notifier.loadInitialData();

        expect(notifier.currentState.plan, isNotNull);
        expect(notifier.currentState.roadmaps, hasLength(1));
        expect(notifier.currentState.roadmaps.first.goal, 'Master Math');
      });
    });

    group('loadAdditionalData', () {
      test('loads pending actions, scheduled lessons, and adherence', () async {
        await notifier.loadAdditionalData();
        expect(notifier.currentState.pendingActions, isEmpty);
        expect(notifier.currentState.scheduledLessons, isEmpty);
      });

      test('loads data when actions and deviations exist', () async {
        pendingActionRepo.addAction(PendingActionModel(
          id: 'pa-add',
          studentId: 'test-student',
          actionType: 'practice',
          status: 'pending',
        ));
        sessionRepo.addSession(Session(
          id: 'ts-add',
          studentId: 'test-student',
          subjectId: 'sub_physics',
          topicId: 'topic-2',
          startTime: DateTime.now().add(const Duration(days: 2)),
          type: SessionType.tutoring,
          status: SessionStatus.planned,
          tutorMetadata: TutorMetadata(topicTitle: 'Vectors'),
        ));
        planOrchestrator.setDeviation(const AdherenceDeviation(
          consecutiveLowDays: 3,
          averageAdherence: 0.5,
          requiresRegeneration: true,
          message: 'Consider regenerating',
        ));

        await notifier.loadAdditionalData();

        expect(notifier.currentState.pendingActions, hasLength(1));
        expect(notifier.currentState.scheduledLessons, hasLength(1));
        expect(notifier.currentState.adherenceDeviation, isNotNull);
      });
    });

    group('switchActivePlan', () {
      late _FakePlanContextRepository planContextRepo;

      PersonalLearningPlan plan(String id) => PersonalLearningPlan(
            planId: id,
            studentId: 'test-student',
            generatedAt: DateTime(2024, 1, 1),
            dailyPlans: const [],
            summary: PlanSummary(
              totalQuestions: 0,
              totalMinutes: 0,
              newTopics: 0,
              reviewTopics: 0,
              estimatedCoverage: 0,
              focusAreas: const [],
            ),
            recommendations: const [],
          );

      Session missedSession(String id) => Session(
            id: id,
            studentId: 'test-student',
            startTime: DateTime.now().subtract(const Duration(hours: 2)),
            plannedDurationMinutes: 30,
          );

      Session scheduledSession(String id) => Session(
            id: id,
            studentId: 'test-student',
            startTime: DateTime.now().add(const Duration(days: 2)),
            plannedDurationMinutes: 30,
          );

      PendingActionModel pendingAction(String id) => PendingActionModel(
            id: id,
            studentId: 'test-student',
            actionType: 'practice',
            status: 'pending',
          );

      setUp(() {
        planContextRepo = _FakePlanContextRepository();
        service = _createService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          planContextRepo: planContextRepo,
          planService: fakePlanService,
        );
        notifier = PlannerNotifier(service);
      });

      test('a refused switch is reported (#2841)', () async {
        await notifier.switchActivePlan('no-such-plan');
        expect(notifier.currentState.error, 'failedToSwitchPlan');
      });

      test('reloads plan-scoped state for the newly active plan', () async {
        final planA = plan('plan-a');
        final planB = plan('plan-b');
        planRepo.addPlan(planA);
        planRepo.addPlan(planB);
        planRepo.setPlan(planA);
        pendingActionRepo.addAction(pendingAction('action-a'));
        sessionRepo.addSession(missedSession('missed-a'));
        sessionRepo.addSession(scheduledSession('sched-a'));
        planOrchestrator.setDeviation(const AdherenceDeviation(
          consecutiveLowDays: 5,
          averageAdherence: 0.4,
          missedMinutes: 90,
          requiresRegeneration: true,
          message: 'plan A deviation',
        ));
        await notifier.loadInitialData();
        await notifier.loadAdditionalData();
        expect(notifier.currentState.pendingActions, hasLength(1));
        expect(notifier.currentState.missedLessons, hasLength(1));
        expect(notifier.currentState.adherenceDeviation!.missedMinutes, 90);

        // Plan B carries different plan-scoped data.
        pendingActionRepo.clearActions();
        pendingActionRepo.addAction(pendingAction('action-b'));
        sessionRepo.clearSessions();
        sessionRepo.addSession(missedSession('missed-b'));
        sessionRepo.addSession(scheduledSession('sched-b'));
        planOrchestrator.setDeviation(const AdherenceDeviation(
          consecutiveLowDays: 2,
          averageAdherence: 0.6,
          missedMinutes: 30,
          requiresRegeneration: true,
          message: 'plan B deviation',
        ));

        await notifier.switchActivePlan('plan-b');

        final fresh = PlannerNotifier(service);
        await fresh.loadExistingPlan();
        await fresh.loadAdditionalData();
        expect(notifier.currentState.plan!.planId, 'plan-b');
        expect(
          notifier.currentState.pendingActions.map((a) => a.id),
          fresh.currentState.pendingActions.map((a) => a.id),
        );
        expect(
          notifier.currentState.scheduledLessons.map((s) => s.id),
          fresh.currentState.scheduledLessons.map((s) => s.id),
        );
        expect(
          notifier.currentState.missedLessons.map((s) => s.id),
          fresh.currentState.missedLessons.map((s) => s.id),
        );
        expect(notifier.currentState.adherenceDeviation!.missedMinutes, 30);

        // The adherence banner forwards the new plan's missed minutes.
        await notifier.redistributeWorkload(
          notifier.currentState.adherenceDeviation!.missedMinutes,
          l10n,
        );
        expect(fakePlanService.lastRedistributeMinutes, 30);
      });

      test('clears plan-scoped state when reads fail after switching',
          () async {
        final planA = plan('plan-a');
        planRepo.addPlan(planA);
        planRepo.addPlan(plan('plan-b'));
        planRepo.setPlan(planA);
        pendingActionRepo.addAction(pendingAction('action-a'));
        sessionRepo.addSession(scheduledSession('sched-a'));
        planOrchestrator.setDeviation(const AdherenceDeviation(
          consecutiveLowDays: 5,
          missedMinutes: 90,
          requiresRegeneration: true,
          message: 'plan A deviation',
        ));
        await notifier.loadInitialData();
        await notifier.loadAdditionalData();
        expect(notifier.currentState.pendingActions, hasLength(1));
        expect(notifier.currentState.scheduledLessons, hasLength(1));
        expect(notifier.currentState.adherenceDeviation!.missedMinutes, 90);

        pendingActionRepo.setThrowOnGetPending();
        sessionRepo.setThrowOnGetSessions();
        planOrchestrator.setThrowOnCheckAdherence();

        await notifier.switchActivePlan('plan-b');

        expect(notifier.currentState.pendingActions, isEmpty);
        expect(notifier.currentState.scheduledLessons, isEmpty);
        expect(notifier.currentState.missedLessons, isEmpty);
        expect(notifier.currentState.missedLessonsFailed, isTrue);
        expect(notifier.currentState.adherenceDeviation, isNull);
      });
    });

    group('scheduleLessonWithConflictCheck', () {
      test('schedules lesson when no conflict', () async {
        final success = await notifier.scheduleLessonWithConflictCheck(
          topicId: 'topic-1',
          topicTitle: 'Kinematics',
          subjectId: 'sub_physics',
          scheduledTime: DateTime.now().add(const Duration(days: 1)),
          l10n: l10n,
        );
        expect(success, true);
        expect(notifier.currentState.scheduledLessons, hasLength(1));
        expect(notifier.currentState.successMessage, 'Lesson scheduled');
      });

      test('rejects when time conflict exists', () async {
        final baseTime = DateTime.now().add(const Duration(days: 1));
        await notifier.scheduleLesson(
          topicId: 'topic-1',
          topicTitle: 'Kinematics',
          subjectId: 'sub_physics',
          scheduledTime: baseTime,
          durationMinutes: 60,
          l10n: l10n,
        );
        final success = await notifier.scheduleLessonWithConflictCheck(
          topicId: 'topic-2',
          topicTitle: 'Vectors',
          subjectId: 'sub_physics',
          scheduledTime: baseTime.add(const Duration(minutes: 30)),
          durationMinutes: 30,
          l10n: l10n,
        );
        expect(success, false);
        expect(notifier.currentState.error, 'Time conflict with existing scheduled lesson');
      });

      test('blocks booking when the conflict check fails to read sessions '
          '(#2033/#2048)', () async {
        final failingRepo = _FakeSessionRepo()..returnFailureOnGetAll = true;
        final failingService = _createService(sessionRepo: failingRepo);
        final failingNotifier = PlannerNotifier(failingService);

        final success = await failingNotifier.scheduleLessonWithConflictCheck(
          topicId: 'topic-1',
          topicTitle: 'Kinematics',
          subjectId: 'sub_physics',
          scheduledTime: DateTime.now().add(const Duration(days: 1)),
          l10n: l10n,
        );

        expect(success, false);
        expect(failingNotifier.currentState.error,
            'Failed to schedule lesson');
        failingRepo.returnFailureOnGetAll = false;
        expect((await failingRepo.getAll()).data, isEmpty,
            reason: 'a failed conflict read must never book as no-conflict');
      });

      test('sets error when service throws', () async {
        final fakeService = _createErrorService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          throwOnScheduleLesson: true,
        );
        final throwingNotifier = PlannerNotifier(fakeService);
        final result = await throwingNotifier.scheduleLessonWithConflictCheck(
          topicId: 'topic-1',
          topicTitle: 'Kinematics',
          subjectId: 'sub_physics',
          scheduledTime: DateTime.now().add(const Duration(days: 1)),
          l10n: l10n,
        );
        expect(result, false);
        expect(throwingNotifier.currentState.error, 'Failed to schedule lesson');
      });
    });

    group('redistributeWorkload', () {
      test('redistributes successfully and sets success message', () async {
        await notifier.redistributeWorkload(30, l10n);
        expect(notifier.currentState.successMessage, 'Missed workload redistributed over next 3 days');
      });

      test('sets error on failure', () async {
        final failingService = _createErrorService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          throwOnRedistribute: true,
        );
        final failingNotifier = PlannerNotifier(failingService);
        await failingNotifier.redistributeWorkload(30, l10n);
        expect(failingNotifier.currentState.error, 'Failed to redistribute workload');
      });

      test('sets error (not success) when service returns a failure result', () async {
        // Issue #2292: the service now propagates load/save failures as
        // Result.failure instead of masking them as success; the notifier
        // must surface that as an error, never a success message.
        fakePlanService.failsOnRedistribute = true;
        await notifier.redistributeWorkload(30, l10n);
        expect(notifier.currentState.error, 'Failed to redistribute workload');
        expect(notifier.currentState.successMessage, isNull);
      });

      test('clears the adherence deviation after a successful redistribution',
          () async {
        planOrchestrator.setDeviation(const AdherenceDeviation(
          requiresRegeneration: true,
          message: 'old prompt',
        ));
        await notifier.checkAdherence();
        expect(notifier.currentState.adherenceDeviation, isNotNull);

        await notifier.redistributeWorkload(30, l10n);

        expect(notifier.currentState.adherenceDeviation, isNull);
      });
    });

    group('computeMissedMinutes (#2132)', () {
      test('sums per-day shortfalls of past days, ignoring today and future',
          () async {
        final adherenceRepo = _FakeAdherenceRepo();
        // Pinned late evening: yesterday 23:00 still counts as a past day and
        // today 00:30 must not, so the window is calendar-day based instead of
        // a 24-hour duration that would flip at midnight.
        final now = DateTime(2026, 5, 10, 23, 30);
        final today = DateTime(now.year, now.month, now.day);
        DailyPlan day(int offset, int targetMinutes, {int hour = 8}) =>
            DailyPlan(
              date: DateTime(today.year, today.month, today.day + offset, hour),
              dayNumber: offset + 3,
              priorityTopics: const [],
              reviewQuestionIds: const [],
              stretchGoalQuestionIds: const [],
              targetQuestions: 10,
              targetMinutes: targetMinutes,
            );
        final plan = PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: now,
          dailyPlans: [
            day(-2, 60),
            day(-1, 90, hour: 23),
            day(0, 60, hour: 0), // today never counts as missed yet
            day(1, 60), // future never counts
          ],
          summary: PlanSummary(
            totalQuestions: 40,
            totalMinutes: 270,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0,
            focusAreas: const [],
          ),
          recommendations: const [],
          targetMinutesPerDay: 60,
        );
        // Day -2 was partly studied (20 of 60); day -1 has no record at all.
        adherenceRepo.addRecord(PlanAdherenceModel(
          id: 'a1',
          studentId: 'test-student',
          date: DateTime(today.year, today.month, today.day - 2, 10),
          plannedMinutes: 60,
          actualMinutes: 20,
          adherenceScore: 0.3,
        ));

        final localService = _createService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          planService: fakePlanService,
          adherenceRepo: adherenceRepo,
        );
        final container = _createContainer(
          service: localService,
          extraOverrides: [clockProvider.overrideWithValue(_FixedClock(now))],
        );
        final containerNotifier = container.read(plannerProvider.notifier);
        containerNotifier.currentState =
            containerNotifier.currentState.copyWith(plan: plan);

        final result = await containerNotifier.computeMissedMinutes();

        expect(result.isSuccess, isTrue);
        // (60 - 20) + (90 - 0) = 130, never 60 * 3 from the global target.
        expect(result.data, 130);
      });

      test('returns 0 when every past day met its target', () async {
        final adherenceRepo = _FakeAdherenceRepo();
        final now = DateTime(2026, 5, 10, 22, 45);
        final today = DateTime(now.year, now.month, now.day);
        final plan = PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: now,
          dailyPlans: [
            DailyPlan(
              date: DateTime(today.year, today.month, today.day - 1),
              dayNumber: 1,
              priorityTopics: const [],
              reviewQuestionIds: const [],
              stretchGoalQuestionIds: const [],
              targetQuestions: 10,
              targetMinutes: 60,
            ),
          ],
          summary: PlanSummary(
            totalQuestions: 10,
            totalMinutes: 60,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0,
            focusAreas: const [],
          ),
          recommendations: const [],
          targetMinutesPerDay: 60,
        );
        adherenceRepo.addRecord(PlanAdherenceModel(
          id: 'a1',
          studentId: 'test-student',
          date: DateTime(today.year, today.month, today.day - 1, 10),
          plannedMinutes: 60,
          actualMinutes: 75,
          adherenceScore: 1.0,
        ));

        final localService = _createService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          planService: fakePlanService,
          adherenceRepo: adherenceRepo,
        );
        final container = _createContainer(
          service: localService,
          extraOverrides: [clockProvider.overrideWithValue(_FixedClock(now))],
        );
        final containerNotifier = container.read(plannerProvider.notifier);
        containerNotifier.currentState =
            containerNotifier.currentState.copyWith(plan: plan);

        final result = await containerNotifier.computeMissedMinutes();

        expect(result.isSuccess, isTrue);
        expect(result.data, 0);
      });

      test('counts a calendar day once when two plan rows share it', () async {
        // #2132: two DailyPlan rows on the same past date double-counted the
        // day's shortfall because the window was a List. The day counts once.
        final adherenceRepo = _FakeAdherenceRepo();
        final now = DateTime(2026, 5, 10, 22, 45);
        final today = DateTime(now.year, now.month, now.day);
        DailyPlan row(int hour) => DailyPlan(
              date: DateTime(today.year, today.month, today.day - 1, hour),
              dayNumber: 1,
              priorityTopics: const [],
              reviewQuestionIds: const [],
              stretchGoalQuestionIds: const [],
              targetQuestions: 10,
              targetMinutes: 60,
            );
        final plan = PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: now,
          dailyPlans: [row(8), row(18)],
          summary: PlanSummary(
            totalQuestions: 20,
            totalMinutes: 120,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0,
            focusAreas: const [],
          ),
          recommendations: const [],
          targetMinutesPerDay: 60,
        );

        final localService = _createService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          planService: fakePlanService,
          adherenceRepo: adherenceRepo,
        );
        final container = _createContainer(
          service: localService,
          extraOverrides: [clockProvider.overrideWithValue(_FixedClock(now))],
        );
        final containerNotifier = container.read(plannerProvider.notifier);
        containerNotifier.currentState =
            containerNotifier.currentState.copyWith(plan: plan);

        final result = await containerNotifier.computeMissedMinutes();

        expect(result.isSuccess, isTrue);
        expect(result.data, 60); // one day x 60, not two rows x 60
      });

      test(
          'counts a recordless past day as fully missed and keeps recorded '
          'shortfalls', () async {
        // #2132 + #566: completion is derived from adherence records, so a
        // recordless day cannot be "completed" - it counts as fully missed,
        // and a recorded day keeps its real measured shortfall.
        final adherenceRepo = _FakeAdherenceRepo();
        final now = DateTime(2026, 5, 10, 22, 45);
        final today = DateTime(now.year, now.month, now.day);
        DailyPlan row(int offset) => DailyPlan(
              date: DateTime(today.year, today.month, today.day + offset),
              dayNumber: offset + 3,
              priorityTopics: const [],
              reviewQuestionIds: const [],
              stretchGoalQuestionIds: const [],
              targetQuestions: 10,
              targetMinutes: 60,
            );
        final plan = PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: now,
          dailyPlans: [
            row(-2), // no record -> fully missed (60)
            row(-1), // recorded: only 10 of 60 done -> 50 missed
          ],
          summary: PlanSummary(
            totalQuestions: 20,
            totalMinutes: 120,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0,
            focusAreas: const [],
          ),
          recommendations: const [],
          targetMinutesPerDay: 60,
        );
        adherenceRepo.addRecord(PlanAdherenceModel(
          id: 'a1',
          studentId: 'test-student',
          date: DateTime(today.year, today.month, today.day - 1, 10),
          plannedMinutes: 60,
          actualMinutes: 10,
          adherenceScore: 0.2,
        ));

        final localService = _createService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          planService: fakePlanService,
          adherenceRepo: adherenceRepo,
        );
        final container = _createContainer(
          service: localService,
          extraOverrides: [clockProvider.overrideWithValue(_FixedClock(now))],
        );
        final containerNotifier = container.read(plannerProvider.notifier);
        containerNotifier.currentState =
            containerNotifier.currentState.copyWith(plan: plan);

        final result = await containerNotifier.computeMissedMinutes();

        expect(result.isSuccess, isTrue);
        expect(result.data, 110); // 60 (recordless) + (60 - 10) recorded
      });
    });

    group('catchUpWithStrategy', () {
      PersonalLearningPlan planWithDailyPlans(List<DailyPlan> days) {
        return PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: DateTime(2026, 1, 1),
          dailyPlans: days,
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 0,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0,
            focusAreas: const [],
          ),
          recommendations: const [],
          targetMinutesPerDay: 60,
        );
      }

      DailyPlan dayAt({
        required int daysAgo,
        required int targetMinutes,
        bool isRestDay = false,
      }) {
        final now = DateTime.now();
        return DailyPlan(
          date: DateTime(now.year, now.month, now.day - daysAgo),
          dayNumber: daysAgo,
          priorityTopics: const [],
          reviewQuestionIds: const [],
          stretchGoalQuestionIds: const [],
          targetQuestions: 0,
          targetMinutes: targetMinutes,
          focus: 'Study',
          isRestDay: isRestDay,
        );
      }

      test('passes the all-days strategy and sums per-day missed minutes',
          () async {
        // Rest day contributes 0 and the redistributed day keeps its
        // raised target: 60 + 90 = 150, not targetMinutesPerDay * 2 = 120.
        notifier.currentState = notifier.currentState.copyWith(
          plan: planWithDailyPlans([
            dayAt(daysAgo: 3, targetMinutes: 45, isRestDay: true),
            dayAt(daysAgo: 2, targetMinutes: 60),
            dayAt(daysAgo: 1, targetMinutes: 90),
          ]),
        );

        await notifier.catchUpWithStrategy('redistribute:all', 2, l10n);

        // Behavioral: the service must receive the 'all' strategy
        // (every remaining day), not the mangled 'days:all' which
        // the service would read as its 3-day fallback.
        expect(fakePlanService.lastRedistributeStrategy, 'all');
        expect(fakePlanService.lastRedistributeMinutes, 150);
      });

      test('ignores completed and future days when summing missed minutes',
          () async {
        final completedDate = DateTime(
            DateTime.now().year, DateTime.now().month, DateTime.now().day - 2);
        notifier.currentState = notifier.currentState.copyWith(
          plan: planWithDailyPlans([
            dayAt(daysAgo: 2, targetMinutes: 60),
            dayAt(daysAgo: 1, targetMinutes: 30),
            dayAt(daysAgo: -1, targetMinutes: 60),
          ]),
          // Completed via the derived lookup, not a flag on the day (#566).
          completedDays: {completedDate},
        );

        await notifier.catchUpWithStrategy('redistribute:5', 2, l10n);

        expect(fakePlanService.lastRedistributeStrategy, 'days:5');
        expect(fakePlanService.lastRedistributeMinutes, 30);
      });

      test('extends the plan by the missed day count for extend', () async {
        await notifier.catchUpWithStrategy('extend', 3, l10n);

        expect(fakePlanService.lastExtendDays, 3);
      });

      test('shows an error when no plan is loaded', () async {
        await notifier.catchUpWithStrategy('redistribute:all', 2, l10n);

        expect(fakePlanService.lastRedistributeStrategy, isNull);
        expect(
          notifier.currentState.error,
          'Failed to process catch-up strategy',
        );
      });

      test('shows an error for an unknown strategy', () async {
        await notifier.catchUpWithStrategy('teleport', 2, l10n);

        expect(
          notifier.currentState.error,
          'Failed to process catch-up strategy',
        );
      });
    });

    group('adjustPace', () {
      test('sets success message on successful adjustment', () async {
        // Seed a real plan so the service adjustment genuinely succeeds;
        // with no plan the service returns a failure Result, which the
        // notifier must surface as an error (never a success message).
        planRepo.setPlan(PersonalLearningPlan(
          studentId: 'test-student',
          planId: 'pace-plan',
          generatedAt: DateTime(2026, 1, 1),
          dailyPlans: const [],
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 0,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0.0,
            focusAreas: [],
          ),
          recommendations: const [],
          targetMinutesPerDay: 60,
          targetQuestionsPerDay: 15,
        ));

        await notifier.adjustPace(45, l10n);

        expect(notifier.currentState.successMessage, l10n.planAdjusted);
        expect(notifier.currentState.error, isNull);
      });

      test('bumps the plan revision so plan-scoped providers recompute',
          () async {
        planRepo.setPlan(PersonalLearningPlan(
          studentId: 'test-student',
          planId: 'pace-plan',
          generatedAt: DateTime(2026, 1, 1),
          dailyPlans: const [],
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 0,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0.0,
            focusAreas: [],
          ),
          recommendations: const [],
          targetMinutesPerDay: 60,
          targetQuestionsPerDay: 15,
        ));
        final container = _createContainer(service: service);
        final before = container.read(planRevisionProvider);

        await container.read(plannerProvider.notifier).adjustPace(45, l10n);

        expect(container.read(planRevisionProvider), before + 1);
      });

      test('sets error (not success) when service returns a failure result',
          () async {
        // No plan seeded: adjustPace returns Result.failure, and the
        // notifier must not claim the pace was adjusted (#810/#814).
        await notifier.adjustPace(45, l10n);

        expect(notifier.currentState.error, l10n.failedToAdjustPlan);
        expect(notifier.currentState.successMessage, isNull);
      });

      test('sets error and logs exception when service throws', () async {
        final logs = <String>[];
        final originalPrint = debugPrint;
        debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
        addTearDown(() => debugPrint = originalPrint);

        final throwingService = _createErrorService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          throwOnAdjustPace: true,
        );
        final throwingNotifier = PlannerNotifier(throwingService);

        await throwingNotifier.adjustPace(45, l10n);

        expect(throwingNotifier.currentState.error, l10n.failedToAdjustPlan);
        expect(throwingNotifier.currentState.successMessage, isNull);
        final logOutput = logs.join('\n');
        expect(logOutput, contains('Failed to adjust plan pace'));
        expect(logOutput, contains('adjust pace error'));
      });
    });

    group('updateSyllabusGoalHours', () {
      PersonalLearningPlan twoSubjectPlan() {
        final now = DateTime(2026, 1, 1);
        return PersonalLearningPlan(
          studentId: 'test-student',
          planId: 'plan-1',
          generatedAt: now,
          dailyPlans: [
            DailyPlan(
              date: now,
              dayNumber: 1,
              priorityTopics: [
                PlannedTopic(topicId: 't1', topicTitle: 'T1', priority: 0.5, reason: '', readinessScore: 0.5, reviewUrgency: 0, estimatedQuestions: 5, estimatedMinutes: 15, subjectId: 's1', reasons: []),
              ],
              reviewQuestionIds: [],
              stretchGoalQuestionIds: [],
              targetQuestions: 15,
              targetMinutes: 180,
            ),
          ],
          summary: PlanSummary(totalQuestions: 30, totalMinutes: 360, newTopics: 2, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
          recommendations: [],
          targetMinutesPerDay: 180,
          targetQuestionsPerDay: 15,
          metadata: {
            'syllabus_goals': [
              {
                'subjectId': 'math',
                'subjectTitle': 'Math',
                'targetDays': 30,
                'targetHoursPerDay': 2,
              },
              {
                'subjectId': 'physics',
                'subjectTitle': 'Physics',
                'targetDays': 30,
                'targetHoursPerDay': 1,
              },
            ],
          },
        );
      }

      test('sets success message and reloads the updated plan', () async {
        planRepo.setPlan(twoSubjectPlan());

        await notifier.updateSyllabusGoalHours('math', 4.0, l10n);

        expect(notifier.currentState.successMessage, l10n.planAdjusted);
        expect(notifier.currentState.error, isNull);
        // Behavioral: the reloaded plan has the updated per-subject
        // goal and the global target recomputed as the sum of goals.
        final plan = notifier.currentState.plan;
        expect(plan, isNotNull);
        final goals = plan!.syllabusGoals;
        expect(goals.firstWhere((g) => g.subjectId == 'math').targetHoursPerDay, 4);
        expect(goals.firstWhere((g) => g.subjectId == 'physics').targetHoursPerDay, 1);
        expect(plan.targetMinutesPerDay, 300.0);
      });

      test('sets error and logs exception when service throws', () async {
        final logs = <String>[];
        final originalPrint = debugPrint;
        debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
        addTearDown(() => debugPrint = originalPrint);

        final throwingService = _createErrorService(
          planRepo: planRepo,
          masteryRepo: masteryRepo,
          topicRepo: topicRepo,
          roadmapRepo: roadmapRepo,
          sessionRepo: sessionRepo,
          pendingActionRepo: pendingActionRepo,
          planOrchestrator: planOrchestrator,
          throwOnUpdateSyllabusGoalHours: true,
        );
        final throwingNotifier = PlannerNotifier(throwingService);

        await throwingNotifier.updateSyllabusGoalHours('math', 4.0, l10n);

        expect(throwingNotifier.currentState.error, l10n.failedToAdjustPlan);
        expect(throwingNotifier.currentState.successMessage, isNull);
        final logOutput = logs.join('\n');
        expect(logOutput, contains('Failed to update syllabus goal hours'));
        expect(logOutput, contains('update syllabus goal hours error'));
      });
    });

    group('addSubjectToPlan', () {
      PersonalLearningPlan planWithGoal(String subjectId) {
        return PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime(2026, 1, 1),
          dailyPlans: const [],
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 0,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0,
            focusAreas: const [],
          ),
          recommendations: const [],
          metadata: {
            'syllabus_goals': [
              {
                'subjectId': subjectId,
                'subjectTitle': 'Math',
                'syllabusCode': '',
                'targetDays': 30,
                'targetHoursPerDay': 1,
              },
            ],
          },
        );
      }

      test('sets the localized error when the subject is already in the plan',
          () async {
        notifier.currentState =
            notifier.currentState.copyWith(plan: planWithGoal('subj-1'));

        await notifier.addSubjectToPlan(
          const SyllabusGoal(subjectId: 'subj-1', subjectTitle: 'Math'),
          l10n,
        );

        expect(notifier.currentState.error, l10n.subjectAlreadyInPlan);
        expect(notifier.currentState.error, 'Subject already in plan');
        expect(notifier.currentState.successMessage, isNull);
      });

      test('localizes the duplicate-subject error for the es locale',
          () async {
        notifier.currentState =
            notifier.currentState.copyWith(plan: planWithGoal('subj-1'));

        await notifier.addSubjectToPlan(
          const SyllabusGoal(subjectId: 'subj-1', subjectTitle: 'Math'),
          AppLocalizationsEs(),
        );

        expect(notifier.currentState.error, 'La materia ya está en el plan');
      });

      test('sets the localized success message when a new subject is added',
          () async {
        final container = _createContainer(service: service);
        final containerNotifier = container.read(plannerProvider.notifier);
        containerNotifier.currentState =
            containerNotifier.currentState.copyWith(plan: planWithGoal('subj-1'));

        final states = <PlannerState>[];
        container.listen<PlannerState>(plannerProvider, (prev, next) {
          states.add(next);
        });

        await containerNotifier.addSubjectToPlan(
          const SyllabusGoal(subjectId: 'subj-2', subjectTitle: 'Physics'),
          l10n,
        );

        // The success message is set before the trailing loadExistingPlan()
        // refresh, so capture it from the state transitions the snack bar
        // listener would observe.
        expect(
          states.where((s) => s.successMessage == l10n.subjectAddedToPlan),
          isNotEmpty,
        );
        expect(
          states.any((s) => s.successMessage == 'Subject added to plan'),
          isTrue,
        );
      });
    });
  });

  group('plannerServiceProvider', () {
    test('creates PlannerService', () {
      final container = _createContainer();

      final service = container.read(plannerServiceProvider);
      expect(service, isA<PlannerService>());
    });

    test('consumes notificationServiceProvider via override', () {
      var wasRead = false;
      final container = ProviderContainer(
        overrides: [
          notificationServiceProvider.overrideWith((ref) {
            wasRead = true;
            return NotificationService();
          }),
        ],
      );
      addTearDown(container.dispose);

      container.read(plannerServiceProvider);
      // The notificationServiceProvider must be read by
      // plannerServiceProvider; if the wiring is removed this fails.
      expect(wasRead, isTrue);
    });
  });

  group('plannerProvider', () {
    test('a rebuilt service keeps the notifier and its state (#1735)',
        () async {
      final built = <_FakePlanAdherenceOrchestrator>[];
      final container = ProviderContainer(overrides: [
        plannerServiceProvider.overrideWith((ref) {
          ref.watch(localeProvider);
          built.add(_FakePlanAdherenceOrchestrator());
          return _createService(planOrchestrator: built.last);
        }),
      ]);
      addTearDown(container.dispose);
      container.read(localeProvider.notifier).state = const Locale('en');
      final notifier = container.read(plannerProvider.notifier)
        ..setActiveTab(1);

      container.read(localeProvider.notifier).state = const Locale('es');
      await container.pump();

      expect(container.read(plannerProvider.notifier), same(notifier));
      expect(container.read(plannerProvider).activeTab, 1);
      // Later calls go to the new service, not the one it replaced.
      expect(built, hasLength(greaterThan(1)));
      built.last.setFailOnCheckAdherence();
      await notifier.checkAdherence();
      expect(container.read(plannerProvider).error, 'failedToCheckAdherence');
    });

    test('creates PlannerNotifier with PlannerService', () {
      final container = _createContainer();

      final notifier = container.read(plannerProvider.notifier);
      expect(notifier, isA<PlannerNotifier>());
      expect(notifier.currentState, isA<PlannerState>());
      expect(notifier.currentState.activeTab, 0);
    });

    test('can set active tab through provider', () {
      final container = _createContainer();

      final notifier = container.read(plannerProvider.notifier);
      notifier.setActiveTab(2);

      expect(container.read(plannerProvider).activeTab, 2);
    });
  });

  group('planProgressProvider', () {
    test('returns default data when no plan exists', () async {
      final container = _createContainer();

      final progress = await container.read(planProgressProvider.future);
      expect(progress.plannedMinutesToday, 0);
      expect(progress.actualMinutesToday, 0);
      expect(progress.todayProgress, 0.0);
      expect(progress.totalPlanDays, 0);
      expect(progress.completedDays, 0);
      expect(progress.cumulativeProgress, 0.0);
    });

    test('computes progress from plan with adherence records', () async {
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);

      final todayPlan = DailyPlan(
        date: now,
        dayNumber: 1,
        priorityTopics: [],
        reviewQuestionIds: [],
        stretchGoalQuestionIds: [],
        targetQuestions: 15,
        targetMinutes: 60,
      );

      final plan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: now,
        dailyPlans: [todayPlan],
        summary: PlanSummary(
          totalQuestions: 150,
          totalMinutes: 600,
          newTopics: 5,
          reviewTopics: 3,
          estimatedCoverage: 0.8,
          focusAreas: [],
        ),
        recommendations: [],
      );

      final planRepo = _FakePlanRepository();
      planRepo.setPlan(plan);

      final adherenceRepo = _FakeAdherenceRepo();
      adherenceRepo.addRecord(PlanAdherenceModel(
        id: 'ad-1',
        studentId: 'test-student',
        date: todayStart,
        plannedMinutes: 60,
        actualMinutes: 45,
        plannedQuestions: 15,
        actualQuestions: 10,
        adherenceScore: 0.75,
      ));

      final container = _createContainer(
        service: _createService(
          planRepo: planRepo,
          adherenceRepo: adherenceRepo,
        ),
      );

      final progress = await container.read(planProgressProvider.future);
      expect(progress.plannedMinutesToday, 60);
      expect(progress.actualMinutesToday, 45);
      expect(progress.plannedQuestionsToday, 15);
      expect(progress.actualQuestionsToday, 10);
      expect(progress.todayProgress, greaterThan(0));
      expect(progress.totalPlanDays, 1);
      expect(progress.completedDays, 1);
      expect(progress.cumulativeProgress, 1.0);
      expect(progress.weeklyProgress, hasLength(7));
    });

    test('todayProgress is clamped to 1.5', () async {
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);

      final todayPlan = DailyPlan(
        date: now,
        dayNumber: 1,
        priorityTopics: [],
        reviewQuestionIds: [],
        stretchGoalQuestionIds: [],
        targetQuestions: 10,
        targetMinutes: 30,
      );

      final plan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: now,
        dailyPlans: [todayPlan],
        summary: PlanSummary(
          totalQuestions: 100, totalMinutes: 300,
          newTopics: 3, reviewTopics: 2,
          estimatedCoverage: 0.5, focusAreas: [],
        ),
        recommendations: [],
      );
      final planRepo = _FakePlanRepository();
      planRepo.setPlan(plan);

      final adherenceRepo = _FakeAdherenceRepo();
      adherenceRepo.addRecord(PlanAdherenceModel(
        id: 'ad-over',
        studentId: 'test-student',
        date: todayStart,
        plannedMinutes: 30,
        actualMinutes: 60,
        plannedQuestions: 10,
        actualQuestions: 20,
        adherenceScore: 1.0,
      ));

      final container = _createContainer(
        service: _createService(
          planRepo: planRepo,
          adherenceRepo: adherenceRepo,
        ),
      );

      final progress = await container.read(planProgressProvider.future);
      expect(progress.todayProgress, 1.5);
    });
  });

  group('plansProvider', () {
    PersonalLearningPlan buildPlan() => PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: DateTime.now(),
          dailyPlans: const [],
          summary: PlanSummary(
            totalQuestions: 10,
            totalMinutes: 60,
            newTopics: 1,
            reviewTopics: 0,
            estimatedCoverage: 0.5,
            focusAreas: const [],
          ),
          recommendations: const [],
        );

    test('returns the loaded plans', () async {
      final plan = buildPlan();
      final service = _FakePlansService()
        ..setResult(Result.success([plan]));
      final container = _createContainer(service: service);

      final plans = await container.read(plansProvider.future);

      expect(plans, [plan]);
    });

    test('a genuinely empty plan list stays empty', () async {
      final container = _createContainer(service: _FakePlansService());

      expect(await container.read(plansProvider.future), isEmpty);
    });

    test('surfaces a failed plan-list read as an error, not []', () async {
      // #2370: a failed read must not be indistinguishable from
      // "no plans", which silently hides the plan switcher.
      final service = _FakePlansService()
        ..setResult(Result.failure('plan box read failed'));
      final container = _createContainer(service: service);

      await expectLater(
        container.read(plansProvider.future),
        throwsA(predicate(
          (e) => e.toString().contains('plan box read failed'),
        )),
      );
      final state = container.read(plansProvider);
      expect(state.hasError, isTrue);
      expect(state.valueOrNull, isNull);
    });
  });
}

class _FixedClock implements Clock {
  _FixedClock(this._now);

  final DateTime _now;

  @override
  DateTime now() => _now;
}
