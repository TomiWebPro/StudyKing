import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/practice/services/exam_session_service.dart';
import 'package:studyking/features/practice/services/readiness_scorer.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

// ---------------------------------------------------------------------------
// Hand-written fakes for mentor agent tool tests (no mockito/mocktail).
// ---------------------------------------------------------------------------

class FakeStudentIdService extends StudentIdService {
  final String _id;

  /// When non-null, [getStudentId] returns this failure instead of an id.
  final String? failure;

  FakeStudentIdService([this._id = 'student-1', this.failure]);

  @override
  Result<String> getStudentId() => failure != null
      ? Result.failure(failure)
      : Result.success(_id);
}

class FakePlanAdherenceRepository extends PlanAdherenceRepository {
  final List<PlanAdherenceModel> records;
  FakePlanAdherenceRepository([this.records = const []]);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<PlanAdherenceModel>>> getByDateRange(
    String studentId,
    DateTime start,
    DateTime end,
  ) async {
    final filtered = records
        .where((r) =>
            r.studentId == studentId &&
            r.date.isAfter(start) &&
            r.date.isBefore(end))
        .toList();
    return Result.success(filtered);
  }
}

class FakePlanAdherenceOrchestrator extends PlanAdherenceOrchestrator {
  final PlanAdherenceRepository _fakeRepo;
  FakePlanAdherenceOrchestrator(this._fakeRepo) : super();

  @override
  PlanAdherenceRepository get adherenceRepository => _fakeRepo;
}

class FakeMasteryGraphService extends MasteryGraphService {
  List<MasteryState> weakTopics;
  List<QuestionMasteryState> atRisk;
  List<MasteryState> allMastery;
  MasteryState? topicMastery;

  /// When non-null, the matching read returns this failure.
  String? weakTopicsFailure;
  String? atRiskFailure;
  int weakTopicsCallCount = 0;
  int atRiskCallCount = 0;

  FakeMasteryGraphService({
    List<MasteryState>? weakTopics,
    this.atRisk = const [],
    this.allMastery = const [],
    this.topicMastery,
    this.weakTopicsFailure,
    this.atRiskFailure,
  })  : weakTopics = weakTopics ?? const [],
        super();

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async {
    weakTopicsCallCount++;
    final failure = weakTopicsFailure;
    if (failure != null) return Result.failure(failure);
    if (subjectId == null || subjectId.isEmpty) {
      return Result.success(weakTopics);
    }
    return Result.success(
      weakTopics.where((t) => t.subjectId == subjectId).toList(),
    );
  }

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(
    String studentId, {
    double threshold = 0.5,
  }) async {
    atRiskCallCount++;
    final failure = atRiskFailure;
    if (failure != null) return Result.failure(failure);
    return Result.success(atRisk);
  }

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(
    String studentId,
  ) async =>
      Result.success(allMastery);

  @override
  Future<Result<MasteryState>> getTopicMastery(
    String studentId,
    String topicId,
  ) async =>
      Result.success(topicMastery ??
          (allMastery.isNotEmpty
              ? allMastery.first
              : MasteryState.initial(studentId: studentId, topicId: topicId)));
}

class FakeQuestionRepository extends QuestionRepository {
  List<Question> _all;
  FakeQuestionRepository([this._all = const []]);

  void setQuestions(List<Question> questions) => _all = questions;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async =>
      Result.success(_all.where((q) => q.subjectId == subjectId).toList());

  @override
  Future<Result<List<Question>>> getAll() async => Result.success(_all);
}

class FakeAttemptRepository extends AttemptRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async =>
      Result.success(const []);

  @override
  Future<Result<List<StudentAttempt>>> getAll() async => Result.success(const []);
}

class FakeStudyProgressTracker extends StudyProgressTracker {
  Map<String, dynamic> overallStats;

  FakeStudyProgressTracker(AppLocalizations l10n,
      [this.overallStats = const {}])
      : super(attemptRepo: FakeAttemptRepository(), l10n: l10n);

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(
    String studentId,
  ) async =>
      Result.success(overallStats);
}

class FakeLessonRepository extends LessonRepository {
  final List<Lesson> _all;

  /// When non-null, every lesson read returns this failure.
  String? failure;

  FakeLessonRepository([this._all = const [], this.failure]);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Lesson>>> getBySubject(String subjectId) async {
    final failure = this.failure;
    if (failure != null) return Result.failure(failure);
    return Result.success(_all.where((l) => l.subjectId == subjectId).toList());
  }

  @override
  Future<Result<List<Lesson>>> getByTopic(String topicId) async {
    final failure = this.failure;
    if (failure != null) return Result.failure(failure);
    return Result.success(_all.where((l) => l.topicId == topicId).toList());
  }

  @override
  Future<Result<List<Lesson>>> getBySubjectAndTopic(
    String subjectId,
    String topicId,
  ) async {
    final failure = this.failure;
    if (failure != null) return Result.failure(failure);
    return Result.success(_all
        .where((l) => l.subjectId == subjectId && l.topicId == topicId)
        .toList());
  }

  @override
  Future<Result<List<Lesson>>> getAll() async {
    final failure = this.failure;
    if (failure != null) return Result.failure(failure);
    return Result.success(_all);
  }
}

class FakeTutorSessionRepository extends TutorSessionRepository {
  final List<TutorSession> sessions;

  /// When non-null, [getStudentSessions] returns this failure.
  String? failure;
  int getStudentSessionsCallCount = 0;

  FakeTutorSessionRepository([this.sessions = const [], this.failure]);

  @override
  Future<Result<List<TutorSession>>> getStudentSessions(
    String studentId,
  ) async {
    getStudentSessionsCallCount++;
    final failure = this.failure;
    if (failure != null) return Result.failure(failure);
    return Result.success(
      sessions.where((s) => s.studentId == studentId).toList(),
    );
  }
}

class FakeSubjectRepository extends SubjectRepository {
  final List<Subject> _all;
  FakeSubjectRepository([this._all = const []]);

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success(_all);

  @override
  Future<Result<Subject?>> get(String id) async =>
      Result.success(_all.where((s) => s.id == id).firstOrNull);
}

class FakeTopicRepository extends TopicRepository {
  final List<Topic> _all;
  FakeTopicRepository([this._all = const []]);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async =>
      Result.success(_all.where((t) => t.subjectId == subjectId).toList());
}

class FakeTopicDependencyRepository extends TopicDependencyRepository {
  final List<TopicDependency> _all;
  final TopicDependency? _byTopic;
  FakeTopicDependencyRepository([this._all = const [], this._byTopic]);

  @override
  Future<Result<List<TopicDependency>>> getAllDependencies() async =>
      Result.success(_all);

  @override
  Future<Result<TopicDependency>> getTopicDependency(String topicId) async =>
      Result.success(_byTopic ??
          _all.where((d) => d.topicId == topicId).firstOrNull ??
          TopicDependency(topicId: topicId));
}

class FakePlannerService extends PlannerService {
  PersonalLearningPlan? plan;
  bool scheduleResult = true;

  /// When non-null, [scheduleLesson] returns this failure reason instead
  /// of a success result (mirrors PlannerService daily-cap/save failures).
  String? scheduleFailure;
  int scheduleLessonCallCount = 0;
  DateTime? lastScheduledTime;
  int? lastScheduledDurationMinutes;
  int? lastGenerateDaysValue;
  int? lastGenerateHoursValue;
  int generatePlanCallCount = 0;

  // Active-plan pointer for CreatePlanTool's replaceExisting gate. Null means
  // no active plan; generatePlan sets it to the created plan's id, mirroring
  // PlannerService._persistGeneratedPlan activating the new plan.
  String? activePlanId;
  bool activePlanIdShouldFail = false;

  // markRestDay (Wellbeing rest-day scheduling tool, Vision §3.1)
  bool markRestDayResult = true;
  int markRestDayCallCount = 0;
  DateTime? lastMarkRestDayDate;
  bool markRestDayNoMatch = false;
  bool markRestDayFailure = false;

  FakePlannerService([this.plan])
      : super(
          localeName: 'en',
        );

  @override
  Future<Result<PersonalLearningPlan?>> generatePlan({
    required String course,
    required int daysValue,
    required int hoursValue,
    String? name,
  }) async {
    generatePlanCallCount++;
    lastGenerateDaysValue = daysValue;
    lastGenerateHoursValue = hoursValue;
    if (plan != null) activePlanId = plan!.planId;
    return Result.success(plan);
  }

  @override
  Future<Result<String?>> getActivePlanId() async {
    if (activePlanIdShouldFail) {
      return Result.failure('active plan read failed');
    }
    return Result.success(activePlanId);
  }

  @override
  Future<Result<void>> adjustPace(double newTargetMinutesPerDay,
      {bool recalculateDuration = false}) async {
    // Mirror PlannerService: no plan / invalid targets are failures, and a
    // successful adjustment persists the new target on the stored plan.
    final current = plan;
    if (current == null) {
      return Result.failure('No plan found');
    }
    if (current.targetMinutesPerDay <= 0) {
      return Result.failure('Plan has invalid targetMinutesPerDay');
    }
    if (newTargetMinutesPerDay <= 0) {
      return Result.failure('newTargetMinutesPerDay must be positive');
    }
    plan = current.copyWith(targetMinutesPerDay: newTargetMinutesPerDay);
    return Result.success(null);
  }

  @override
  Future<Result<void>> updateTargetQuestionsPerDay(
      int newTargetQuestionsPerDay) async {
    final current = plan;
    if (current == null) {
      return Result.failure('No plan found');
    }
    if (newTargetQuestionsPerDay <= 0) {
      return Result.failure('newTargetQuestionsPerDay must be positive');
    }
    plan = current.copyWith(targetQuestionsPerDay: newTargetQuestionsPerDay);
    return Result.success(null);
  }

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async =>
      Result.success(plan);

  @override
  Future<Result<void>> extendPlan(int extraDays) async =>
      Result.success(null);

  @override
  Future<Result<void>> redistributeMissedWorkload(
    int missedMinutes, {
    String strategy = 'days:3',
  }) async =>
      Result.success(null);

  @override
  Future<Result<bool>> scheduleLesson({
    required String topicId,
    required String topicTitle,
    required String subjectId,
    required DateTime scheduledTime,
    int durationMinutes = 30,
  }) async {
    scheduleLessonCallCount++;
    lastScheduledTime = scheduledTime;
    lastScheduledDurationMinutes = durationMinutes;
    final failure = scheduleFailure;
    if (failure != null) return Result.failure(failure);
    return Result.success(scheduleResult);
  }

  @override
  Future<Result<bool>> markRestDay(DateTime date, {required AppLocalizations l10n}) async {
    markRestDayCallCount++;
    lastMarkRestDayDate = date;
    if (markRestDayFailure) return Result.failure('save plan failure');
    if (markRestDayNoMatch) return Result.success(false);
    return Result.success(markRestDayResult);
  }

  // addSubjectToPlan (AddSubjectToPlanTool — Vision §3.1 / longterm-user Step 2).
  final List<SyllabusGoal> recordedAddSubjectGoals = [];
  bool addSubjectToPlanShouldFail = false;
  bool addSubjectToPlanReturnNull = false;

  @override
  Future<Result<PersonalLearningPlan?>> addSubjectToPlan({
    required SyllabusGoal newGoal,
    required PersonalLearningPlan existingPlan,
  }) async {
    recordedAddSubjectGoals.add(newGoal);
    if (addSubjectToPlanShouldFail) {
      return Result.failure('addSubjectToPlan failed');
    }
    if (addSubjectToPlanReturnNull) {
      return Result.success(null);
    }
    return Result.success(existingPlan);
  }

  // Roadmap mutations (UpdateRoadmapTool).
  List<RoadmapModel> roadmaps = const [];
  bool updateRoadmapShouldFail = false;
  bool toggleMilestoneShouldFail = false;
  String? lastUpdatedRoadmapId;
  String? lastUpdatedRoadmapGoal;
  int? lastUpdatedRoadmapDays;
  String? lastToggledRoadmapId;
  String? lastToggledMilestoneId;
  bool? lastToggledCompleted;

  @override
  Future<Result<List<RoadmapModel>>> loadRoadmaps() async =>
      Result.success(roadmaps);

  @override
  Future<Result<RoadmapModel?>> updateRoadmap({
    required String roadmapId,
    required String goal,
    required int days,
    required AppLocalizations l10n,
    String? subjectId,
  }) async {
    lastUpdatedRoadmapId = roadmapId;
    lastUpdatedRoadmapGoal = goal;
    lastUpdatedRoadmapDays = days;
    if (updateRoadmapShouldFail) return Result.failure('updateRoadmap failed');
    final existing = roadmaps.where((r) => r.id == roadmapId).firstOrNull;
    if (existing == null) return Result.success(null);
    final updated = existing.copyWith(
      goal: goal,
      targetCompletionDate:
          DateTime.now().add(Duration(days: days)),
      subjectId: subjectId,
    );
    roadmaps =
        roadmaps.map((r) => r.id == roadmapId ? updated : r).toList();
    return Result.success(updated);
  }

  @override
  Future<Result<RoadmapModel?>> toggleMilestoneCompletion({
    required String roadmapId,
    required String milestoneId,
    required bool isCompleted,
  }) async {
    lastToggledRoadmapId = roadmapId;
    lastToggledMilestoneId = milestoneId;
    lastToggledCompleted = isCompleted;
    if (toggleMilestoneShouldFail) {
      return Result.failure('toggleMilestoneCompletion failed');
    }
    final existing = roadmaps.where((r) => r.id == roadmapId).firstOrNull;
    if (existing == null) return Result.success(null);
    final milestones = existing.milestones
        .map((m) => m.id == milestoneId
            ? m.copyWith(isCompleted: isCompleted)
            : m)
        .toList();
    final updated = existing.copyWith(milestones: milestones);
    roadmaps =
        roadmaps.map((r) => r.id == roadmapId ? updated : r).toList();
    return Result.success(updated);
  }

  // Per-subject hours (ModifyPlanTool.change_syllabus_target).
  String? lastSyllabusGoalSubjectId;
  double? lastSyllabusGoalHours;
  bool updateSyllabusGoalHoursShouldFail = false;

  @override
  Future<Result<void>> updateSyllabusGoalHours(
    String subjectId,
    double targetHoursPerDay,
  ) async {
    lastSyllabusGoalSubjectId = subjectId;
    lastSyllabusGoalHours = targetHoursPerDay;
    if (updateSyllabusGoalHoursShouldFail) {
      return Result.failure('updateSyllabusGoalHours failed');
    }
    final current = plan;
    if (current == null) return Result.failure('No plan found');
    final goals = current.syllabusGoals;
    if (!goals.any((g) => g.subjectId == subjectId)) {
      return Result.failure('No syllabus goal for subject $subjectId');
    }
    final updatedGoals = goals
        .map((g) => g.subjectId == subjectId
            ? SyllabusGoal(
                subjectId: g.subjectId,
                subjectTitle: g.subjectTitle,
                syllabusCode: g.syllabusCode,
                targetDays: g.targetDays,
                targetHoursPerDay: targetHoursPerDay.round(),
              )
            : g)
        .toList();
    final metadata = Map<String, dynamic>.from(current.metadata ?? {});
    metadata['syllabus_goals'] = updatedGoals.map((g) => g.toJson()).toList();
    plan = current.copyWith(
      metadata: metadata,
      targetMinutesPerDay: updatedGoals.fold<double>(
        0,
        (sum, g) => sum + g.targetHoursPerDay * 60,
      ),
    );
    return Result.success(null);
  }
}

class FakeSpacedRepetitionService extends SpacedRepetitionService {
  List<Question> dueQuestions;
  FakeSpacedRepetitionService(this.dueQuestions)
      : super(
          questionRepo: FakeQuestionRepository(),
          attemptRepo: FakeAttemptRepository(),
        );

  @override
  Future<Result<List<Question>>> getPracticeQuestions(
    String subjectId,
  ) async =>
      Result.success(dueQuestions);
}

class FakeReadinessScorer extends ReadinessScorer {
  FakeReadinessScorer() : super();

  @override
  Future<List<ScoredQuestion>> scoreQuestions(
    List<Question> questions,
  ) async =>
      questions
          .map((q) => ScoredQuestion(question: q, score: 1.0))
          .toList();
}

class FakeSessionRepository extends SessionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async =>
      Result.success(const []);

  @override
  Future<Result<List<Session>>> getAll() async => Result.success(const []);
}

class FakeExamSessionService extends ExamSessionService {
  List<Question> selected;
  FakeExamSessionService([this.selected = const []])
      : super(
          sessionRepo: FakeSessionRepository(),
          studentIdService: FakeStudentIdService(),
        );

  @override
  List<Question> selectQuestions({
    required List<Question> pool,
    required ExamConfig config,
  }) =>
      selected.isNotEmpty ? selected : pool;
}

PersonalLearningPlan sampleLearningPlan({String studentId = 'student-1'}) {
  return PersonalLearningPlan(
    studentId: studentId,
    generatedAt: DateTime.now(),
    dailyPlans: [
      DailyPlan(
        date: DateTime.now(),
        dayNumber: 1,
        priorityTopics: const [],
        reviewQuestionIds: const [],
        stretchGoalQuestionIds: const [],
        targetQuestions: 10,
        targetMinutes: 60,
      ),
      DailyPlan(
        date: DateTime.now().add(const Duration(days: 1)),
        dayNumber: 2,
        priorityTopics: const [],
        reviewQuestionIds: const [],
        stretchGoalQuestionIds: const [],
        targetQuestions: 10,
        targetMinutes: 60,
      ),
    ],
    summary: PlanSummary(
      totalQuestions: 20,
      totalMinutes: 120,
      newTopics: 2,
      reviewTopics: 0,
      estimatedCoverage: 1.0,
      focusAreas: const [],
    ),
    recommendations: const [],
    targetMinutesPerDay: 60,
    targetQuestionsPerDay: 10,
  );
}

RoadmapModel sampleRoadmap({
  String id = 'roadmap-1',
  String goal = 'Master Algebra',
  String? subjectId = 'subj-1',
}) {
  return RoadmapModel(
    id: id,
    studentId: 'student-1',
    goal: goal,
    createdAt: DateTime(2026, 1, 1),
    targetCompletionDate: DateTime(2026, 3, 1),
    subjectId: subjectId,
    milestones: [
      MilestoneModel(
        id: 'm1',
        title: 'Week 1',
        deadline: DateTime(2026, 1, 15),
        order: 1,
      ),
      MilestoneModel(
        id: 'm2',
        title: 'Week 2',
        deadline: DateTime(2026, 2, 1),
        order: 2,
      ),
    ],
  );
}

PersonalLearningPlan samplePlanWithGoals({
  String studentId = 'student-1',
  List<SyllabusGoal> goals = const [
    SyllabusGoal(subjectId: 'subj-1', subjectTitle: 'Algebra', targetHoursPerDay: 1),
    SyllabusGoal(subjectId: 'subj-2', subjectTitle: 'Physics', targetHoursPerDay: 2),
  ],
}) {
  final base = sampleLearningPlan(studentId: studentId);
  return base.copyWith(
    metadata: {
      'syllabus_goals': goals.map((g) => g.toJson()).toList(),
    },
    targetMinutesPerDay:
        goals.fold<double>(0, (sum, g) => sum + g.targetHoursPerDay * 60),
  );
}
