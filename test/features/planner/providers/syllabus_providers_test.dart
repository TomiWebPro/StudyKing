import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider, spacedRepetitionServiceProvider;
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart' show topicRepositoryProvider;

class _FakePlannerService extends PlannerService {
  PersonalLearningPlan? _plan;
  List<PlanAdherenceModel> _adherenceRecords = [];
  List<RoadmapModel> _roadmaps = [];
  bool _throwOnLoadPlan = false;
  bool _throwOnLoadRoadmaps = false;

  _FakePlannerService() : super(fixedStudentId: 'test-student');

  void setPlan(PersonalLearningPlan p) => _plan = p;
  void setAdherenceRecords(List<PlanAdherenceModel> records) => _adherenceRecords = records;
  void setRoadmaps(List<RoadmapModel> roadmaps) => _roadmaps = roadmaps;
  void setThrowOnLoadPlan() => _throwOnLoadPlan = true;
  void setThrowOnLoadRoadmaps() => _throwOnLoadRoadmaps = true;

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    if (_throwOnLoadPlan) throw Exception('load plan error');
    return Result.success(_plan);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecords() async {
    return Result.success(_adherenceRecords);
  }

  @override
  Future<Result<List<RoadmapModel>>> loadRoadmaps() async {
    if (_throwOnLoadRoadmaps) throw Exception('load roadmaps error');
    return Result.success(_roadmaps);
  }
}

class _FakeMasteryServiceForCards extends MasteryGraphService {
  final List<MasteryState> _allMastery;
  final bool _failGetAllMastery;
  int getAllMasteryCalls = 0;

  _FakeMasteryServiceForCards({
    List<MasteryState> allMastery = const [],
    bool failGetAllMastery = false,
  })  : _allMastery = allMastery,
        _failGetAllMastery = failGetAllMastery,
        super();

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    getAllMasteryCalls++;
    if (_failGetAllMastery) return Result.failure('mastery fetch failed');
    return Result.success(_allMastery.where((m) => m.studentId == studentId).toList());
  }
}

class _FakeTopicRepoForCards extends TopicRepository {
  final List<Topic> _topics;
  final bool _failGetAll;
  int getAllCalls = 0;

  _FakeTopicRepoForCards({
    List<Topic> topics = const [],
    bool failGetAll = false,
  })  : _topics = topics,
        _failGetAll = failGetAll;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getAll() async {
    getAllCalls++;
    if (_failGetAll) return Result.failure('topic fetch failed');
    return Result.success(_topics);
  }
}

class _RemainingMasteryService extends MasteryGraphService {
  final List<MasteryState> _states;
  final bool _fail;
  final bool _throwOnFetch;

  _RemainingMasteryService({
    List<MasteryState> states = const [],
    bool fail = false,
    bool throwOnFetch = false,
  })  : _states = states,
        _fail = fail,
        _throwOnFetch = throwOnFetch,
        super();

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(
    String studentId,
  ) async {
    if (_throwOnFetch) throw Exception('mastery exploded');
    if (_fail) return Result.failure('mastery fetch failed');
    return Result.success(_states);
  }
}

class _RemainingSrService extends SpacedRepetitionService {
  final List<Question> _due;
  final bool _fail;

  _RemainingSrService({List<Question> due = const [], bool fail = false})
      : _due = due,
        _fail = fail,
        super(questionRepo: QuestionRepository(), attemptRepo: AttemptRepository());

  @override
  Future<Result<List<Question>>> getQuestionsDueForReview({
    DateTime? asOf,
  }) async {
    if (_fail) return Result.failure('sr fetch failed');
    return Result.success(_due);
  }
}

class _RemainingTopicRepo extends TopicRepository {
  final List<Topic> _topics;
  final bool _throwOnInit;

  _RemainingTopicRepo({List<Topic> topics = const [], bool throwOnInit = false})
      : _topics = topics,
        _throwOnInit = throwOnInit;

  @override
  Future<Result<void>> init() async {
    if (_throwOnInit) throw Exception('topic init exploded');
    return Result.success(null);
  }

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success(_topics);
}

Question _dueQuestion(String id, String topicId, DateTime now) => Question(
      id: id,
      text: 'q',
      type: QuestionType.singleChoice,
      subjectId: 'sub-1',
      topicId: topicId,
      createdAt: now,
      updatedAt: now,
    );

void main() {
  group('syllabusProgressProvider', () {
    test('returns default data when no plan exists', () async {
      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(_FakePlannerService()),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(syllabusProgressProvider('test-student').future);
      expect(data.totalTopics, 0);
      expect(data.completedTopics, 0);
      expect(data.completionPercentage, 0.0);
      expect(data.focusAreas, isEmpty);
    });

    test('returns correct data when plan exists', () async {
      final now = DateTime.now();
      final plan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: now,
        dailyPlans: [
          DailyPlan(
            date: now,
            dayNumber: 1,
            priorityTopics: [
              PlannedTopic(topicId: 'topic-1', topicTitle: 'Kinematics', priority: 0.9, reason: 'test', readinessScore: 0.5, reviewUrgency: 0.3, estimatedQuestions: 5, estimatedMinutes: 30, reasons: [], subjectId: 'sub-1'),
              PlannedTopic(topicId: 'topic-2', topicTitle: 'Vectors', priority: 0.7, reason: 'test', readinessScore: 0.5, reviewUrgency: 0.3, estimatedQuestions: 5, estimatedMinutes: 30, reasons: [], subjectId: 'sub-1'),
            ],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 10,
            targetMinutes: 60,
            focus: 'Study',
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 10, totalMinutes: 60, newTopics: 2, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: ['topic-1'],
        ),
        recommendations: [
          PlanRecommendation(topicId: 'topic-1', reason: 'Weak', recommendationType: 'weakness', priority: 0.9, explanations: [], prerequisiteReason: null, weaknessReason: null, reviewReason: null),
        ],
      );

      final service = _FakePlannerService();
      service.setPlan(plan);
      service.setAdherenceRecords([
        PlanAdherenceModel(
          id: 'adh-1', studentId: 'test-student', date: now,
          plannedMinutes: 60, actualMinutes: 45,
          plannedQuestions: 10, actualQuestions: 8,
          adherenceScore: 0.75,
        ),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(syllabusProgressProvider('test-student').future);
      expect(data.totalTopics, 2);
      expect(data.completedTopics, 2);
      expect(data.completionPercentage, 1.0);
      expect(data.focusAreas, hasLength(1));
      expect(data.focusAreas.first, 'topic-1');
    });

    test('handles exception gracefully', () async {
      final service = _FakePlannerService();
      service.setThrowOnLoadPlan();

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(syllabusProgressProvider('test-student').future);
      expect(data.totalTopics, 0);
      expect(data.completedTopics, 0);
    });
  });

  group('roadmapListProvider', () {
    test('returns empty list when no roadmaps exist', () async {
      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(_FakePlannerService()),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(roadmapListProvider('test-student').future);
      expect(data.roadmaps, isEmpty);
      expect(data.isLoading, false);
    });

    test('returns roadmaps when they exist', () async {
      final service = _FakePlannerService();
      service.setRoadmaps([
        RoadmapModel(id: 'rm-1', studentId: 'test-student', goal: 'Learn Physics', createdAt: DateTime.now()),
        RoadmapModel(id: 'rm-2', studentId: 'test-student', goal: 'Master Math', createdAt: DateTime.now()),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(roadmapListProvider('test-student').future);
      expect(data.roadmaps, hasLength(2));
      expect(data.roadmaps.first.goal, 'Learn Physics');
      expect(data.isLoading, false);
    });

    test('handles exception gracefully', () async {
      final service = _FakePlannerService();
      service.setThrowOnLoadRoadmaps();

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(roadmapListProvider('test-student').future);
      expect(data.roadmaps, isEmpty);
      expect(data.isLoading, false);
    });
  });

  group('syllabusProgressForCardsProvider', () {
    final now = DateTime(2026, 5, 12);

    createPlanWithGoals(List<SyllabusGoal> goals) {
      return PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: now,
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
        metadata: {'syllabus_goals': goals.map((g) => g.toJson()).toList()},
      );
    }

    test('scopes mastery states and totalTopics per subject in a single fetch', () async {
      final mathTopics = [
        Topic(id: 'math-t1', subjectId: 'math-101', title: 'Algebra', description: '', syllabusText: ''),
        Topic(id: 'math-t2', subjectId: 'math-101', title: 'Geometry', description: '', syllabusText: ''),
      ];
      final physicsTopics = [
        Topic(id: 'phys-t1', subjectId: 'phys-101', title: 'Mechanics', description: '', syllabusText: ''),
        Topic(id: 'phys-t2', subjectId: 'phys-101', title: 'Optics', description: '', syllabusText: ''),
      ];
      final masteryStates = [
        MasteryState(studentId: 'test-student', topicId: 'math-t1', masteryLevel: MasteryLevel.proficient, lastAttempt: now, lastUpdated: now),
        MasteryState(studentId: 'test-student', topicId: 'phys-t1', masteryLevel: MasteryLevel.expert, lastAttempt: now, lastUpdated: now),
        // A physics mastery from a different student must stay scoped
        MasteryState(studentId: 'other-student', topicId: 'phys-t1', masteryLevel: MasteryLevel.proficient, lastAttempt: now, lastUpdated: now),
      ];

      final plan = createPlanWithGoals([
        const SyllabusGoal(subjectId: 'math-101', subjectTitle: 'Mathematics'),
        const SyllabusGoal(subjectId: 'phys-101', subjectTitle: 'Physics'),
      ]);

      final service = _FakePlannerService()..setPlan(plan);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          masteryGraphServiceProvider.overrideWithValue(
            _FakeMasteryServiceForCards(allMastery: masteryStates),
          ),
          topicRepositoryProvider.overrideWithValue(
            _FakeTopicRepoForCards(topics: [...mathTopics, ...physicsTopics]),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Behavioral assertion: exactly one mastery fetch + one topics fetch serve ALL subjects.
      final result = await container.read(syllabusProgressForCardsProvider('test-student').future);

      // Two subjects must be served by exactly ONE mastery fetch and ONE topics fetch.
      // Before this fix, each card called getAllMasteryStates per subject (N calls).
      final masteryService = container.read(masteryGraphServiceProvider) as _FakeMasteryServiceForCards;
      final topicRepo = container.read(topicRepositoryProvider) as _FakeTopicRepoForCards;
      expect(masteryService.getAllMasteryCalls, 1);
      expect(topicRepo.getAllCalls, 1);

      // Math scope contains only math-t1 (proficient).
      final mathScope = result['math-101'];
      expect(mathScope, isNotNull);
      expect(mathScope!.totalTopics, 2);
      expect(mathScope.masteryStates, hasLength(1));
      expect(mathScope.masteryStates.first.topicId, 'math-t1');

      // Physics scope contains only phys-t1 (expert), NOT the other-student state.
      final physicsScope = result['phys-101'];
      expect(physicsScope, isNotNull);
      expect(physicsScope!.totalTopics, 2);
      expect(physicsScope.masteryStates, hasLength(1));
      expect(physicsScope.masteryStates.first.topicId, 'phys-t1');
    });

    test('refreshes when the active plan switches (#673)', () async {
      final topics = [
        Topic(id: 'math-t1', subjectId: 'math-101', title: 'Algebra', description: '', syllabusText: ''),
        Topic(id: 'phys-t1', subjectId: 'phys-101', title: 'Mechanics', description: '', syllabusText: ''),
      ];
      final planA = createPlanWithGoals([
        const SyllabusGoal(subjectId: 'math-101', subjectTitle: 'Mathematics'),
      ]);
      final planB = createPlanWithGoals([
        const SyllabusGoal(subjectId: 'phys-101', subjectTitle: 'Physics'),
      ]);

      final service = _FakePlannerService()..setPlan(planA);
      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          masteryGraphServiceProvider.overrideWithValue(
            _FakeMasteryServiceForCards(),
          ),
          topicRepositoryProvider.overrideWithValue(
            _FakeTopicRepoForCards(topics: topics),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(activePlanIdProvider.notifier).state = 'plan-a';
      final first = await container.read(syllabusProgressForCardsProvider('test-student').future);
      expect(first.keys, contains('math-101'));
      expect(first.keys, isNot(contains('phys-101')));

      // Simulate switchActivePlan: service now loads plan B and the
      // active-plan signal changes. The same studentId family key must
      // not keep serving plan A's subjects.
      service.setPlan(planB);
      container.read(activePlanIdProvider.notifier).state = 'plan-b';
      final second = await container.read(syllabusProgressForCardsProvider('test-student').future);
      expect(second.keys, contains('phys-101'));
      expect(second.keys, isNot(contains('math-101')));
    });

    test('returns empty map when no plan exists', () async {
      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(_FakePlannerService()),
          masteryGraphServiceProvider.overrideWithValue(_FakeMasteryServiceForCards()),
          topicRepositoryProvider.overrideWithValue(_FakeTopicRepoForCards()),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(syllabusProgressForCardsProvider('test-student').future);
      expect(result, isEmpty);
    });

    test('returns scoped mastery with empty topics when topic fetch fails', () async {
      final masteryStates = [
        MasteryState(studentId: 'test-student', topicId: 'math-t1', masteryLevel: MasteryLevel.proficient, lastAttempt: now, lastUpdated: now),
      ];
      final plan = createPlanWithGoals([
        const SyllabusGoal(subjectId: 'math-101', subjectTitle: 'Mathematics'),
      ]);

      final service = _FakePlannerService()..setPlan(plan);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          masteryGraphServiceProvider.overrideWithValue(
            _FakeMasteryServiceForCards(allMastery: masteryStates),
          ),
          topicRepositoryProvider.overrideWithValue(
            _FakeTopicRepoForCards(topics: [], failGetAll: true),
          ),
        ],
      );
      addTearDown(container.dispose);

      final result = await container.read(syllabusProgressForCardsProvider('test-student').future);
      expect(result, hasLength(1));
      final scope = result['math-101'];
      expect(scope!.masteryStates, isEmpty); // No topicIds known → all scoped out
      expect(scope.totalTopics, 0);
    });
  });

  group('plannerRemainingLessonsProvider', () {
    final now = DateTime(2026, 12, 14);

    test('falls back to zero estimate when mastery fails', () async {
      final container = ProviderContainer(
        overrides: [
          masteryGraphServiceProvider
              .overrideWithValue(_RemainingMasteryService(fail: true)),
          spacedRepetitionServiceProvider
              .overrideWithValue(_RemainingSrService()),
          topicRepositoryProvider.overrideWithValue(_RemainingTopicRepo()),
        ],
      );
      addTearDown(container.dispose);

      final estimate = await container.read(
        plannerRemainingLessonsProvider('student-1').future,
      );
      expect(estimate.lessonsRemaining, 0);
      expect(estimate.masteryProgress, 0.0);
    });

    test('counts due questions and uncovered topics in success path', () async {
      final state = MasteryState(
        studentId: 'student-1',
        topicId: 'topic-1',
        accuracy: 0.8,
        masteryLevel: MasteryLevel.developing,
        lastAttempt: now,
        lastUpdated: now,
      );
      final due = [
        for (var i = 0; i < 5; i++) _dueQuestion('q$i', 'topic-1', now),
      ];
      final container = ProviderContainer(
        overrides: [
          masteryGraphServiceProvider
              .overrideWithValue(_RemainingMasteryService(states: [state])),
          spacedRepetitionServiceProvider
              .overrideWithValue(_RemainingSrService(due: due)),
          topicRepositoryProvider.overrideWithValue(_RemainingTopicRepo(topics: [
            Topic(id: 'topic-1', subjectId: 'sub-1', title: 'T1', description: '', syllabusText: ''),
            Topic(id: 'topic-2', subjectId: 'sub-1', title: 'T2', description: '', syllabusText: ''),
          ])),
        ],
      );
      addTearDown(container.dispose);

      final estimate = await container.read(
        plannerRemainingLessonsProvider('student-1').future,
      );
      // developing topic: (4-2)*4 base + ceil(5/5) due = 9; one uncovered
      // topic adds 4*4=16; progress (2+0.8)/5 averaged over 2 topics.
      expect(estimate.lessonsRemaining, 25);
      expect(estimate.masteryProgress, closeTo(0.28, 1e-9));
    });

    test('treats SR failure as no due questions', () async {
      final state = MasteryState(
        studentId: 'student-1',
        topicId: 'topic-1',
        accuracy: 1.0,
        masteryLevel: MasteryLevel.expert,
        lastAttempt: now,
        lastUpdated: now,
      );
      final container = ProviderContainer(
        overrides: [
          masteryGraphServiceProvider
              .overrideWithValue(_RemainingMasteryService(states: [state])),
          spacedRepetitionServiceProvider
              .overrideWithValue(_RemainingSrService(fail: true)),
          topicRepositoryProvider.overrideWithValue(_RemainingTopicRepo(topics: [
            Topic(id: 'topic-1', subjectId: 'sub-1', title: 'T1', description: '', syllabusText: ''),
          ])),
        ],
      );
      addTearDown(container.dispose);

      final estimate = await container.read(
        plannerRemainingLessonsProvider('student-1').future,
      );
      expect(estimate.lessonsRemaining, 0);
      expect(estimate.masteryProgress, closeTo(1.0, 1e-9));
    });

    test('falls back to covered topics when topic init throws', () async {
      final state = MasteryState(
        studentId: 'student-1',
        topicId: 'topic-1',
        accuracy: 0.8,
        masteryLevel: MasteryLevel.developing,
        lastAttempt: now,
        lastUpdated: now,
      );
      final container = ProviderContainer(
        overrides: [
          masteryGraphServiceProvider
              .overrideWithValue(_RemainingMasteryService(states: [state])),
          spacedRepetitionServiceProvider
              .overrideWithValue(_RemainingSrService()),
          topicRepositoryProvider
              .overrideWithValue(_RemainingTopicRepo(throwOnInit: true)),
        ],
      );
      addTearDown(container.dispose);

      final estimate = await container.read(
        plannerRemainingLessonsProvider('student-1').future,
      );
      expect(estimate.lessonsRemaining, 8);
      expect(estimate.masteryProgress, closeTo(0.56, 1e-9));
    });

    test('returns zero estimate when mastery fetch throws', () async {
      final container = ProviderContainer(
        overrides: [
          masteryGraphServiceProvider
              .overrideWithValue(_RemainingMasteryService(throwOnFetch: true)),
          spacedRepetitionServiceProvider
              .overrideWithValue(_RemainingSrService()),
          topicRepositoryProvider.overrideWithValue(_RemainingTopicRepo()),
        ],
      );
      addTearDown(container.dispose);

      final estimate = await container.read(
        plannerRemainingLessonsProvider('student-1').future,
      );
      expect(estimate.lessonsRemaining, 0);
      expect(estimate.masteryProgress, 0.0);
    });
  });
}
