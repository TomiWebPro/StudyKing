import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/enums.dart' show QuestionType;
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart' show masteryGraphServiceProvider, attemptRepositoryProvider;
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider;
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart' show topicRepositoryProvider;

class _FakePlannerService extends PlannerService {
  PersonalLearningPlan? _plan;
  List<PlanAdherenceModel> _adherenceRecords = [];
  List<RoadmapModel> _roadmaps = [];
  bool _throwOnLoadPlan = false;
  bool _throwOnLoadRoadmaps = false;
  int loadPlanCalls = 0;

  _FakePlannerService() : super(fixedStudentId: 'test-student');

  void setPlan(PersonalLearningPlan p) => _plan = p;
  void setAdherenceRecords(List<PlanAdherenceModel> records) => _adherenceRecords = records;
  void setRoadmaps(List<RoadmapModel> roadmaps) => _roadmaps = roadmaps;
  void setThrowOnLoadPlan() => _throwOnLoadPlan = true;
  void setThrowOnLoadRoadmaps() => _throwOnLoadRoadmaps = true;

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    loadPlanCalls++;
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

class _FakeAttemptRepository extends AttemptRepository {
  List<StudentAttempt> _attempts = const [];
  bool _failGetByStudent = false;

  void setAttempts(List<StudentAttempt> attempts) => _attempts = attempts;
  void setFailGetByStudent() => _failGetByStudent = true;

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    if (_failGetByStudent) return Result.failure('attempt fetch failed');
    return Result.success(
        _attempts.where((a) => a.studentId == studentId).toList());
  }
}

class _FakeQuestionRepository extends QuestionRepository {
  List<Question> _questions = const [];
  bool _failGetAll = false;

  void setQuestions(List<Question> questions) => _questions = questions;
  void setFailGetAll() => _failGetAll = true;

  @override
  Future<Result<List<Question>>> getAll() async {
    if (_failGetAll) return Result.failure('question fetch failed');
    return Result.success(_questions);
  }
}

Question _question(String id, String topicId) => Question(
      id: id,
      text: 'Question $id',
      type: QuestionType.singleChoice,
      subjectId: 'sub-1',
      topicId: topicId,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

StudentAttempt _attempt(String id, String questionId, DateTime timestamp) =>
    StudentAttempt(
      id: id,
      studentId: 'test-student',
      questionId: questionId,
      subjectId: 'sub-1',
      timestamp: timestamp,
    );

DailyPlan _dayWithTopics(DateTime date, List<String> topicIds) => DailyPlan(
      date: date,
      dayNumber: 1,
      priorityTopics: [
        for (final id in topicIds)
          PlannedTopic(
            topicId: id,
            topicTitle: id,
            priority: 0.9,
            reason: 'test',
            readinessScore: 0.5,
            reviewUrgency: 0.3,
            estimatedQuestions: 5,
            estimatedMinutes: 30,
            reasons: [],
            subjectId: 'sub-1',
          ),
      ],
      reviewQuestionIds: [],
      stretchGoalQuestionIds: [],
      targetQuestions: 10,
      targetMinutes: 60,
      focus: 'Study',
    );

PersonalLearningPlan _planWithDays(List<DailyPlan> days) => PersonalLearningPlan(
      studentId: 'test-student',
      generatedAt: DateTime(2026, 12, 1),
      dailyPlans: days,
      summary: PlanSummary(
        totalQuestions: 10,
        totalMinutes: 60,
        newTopics: 2,
        reviewTopics: 0,
        estimatedCoverage: 0.5,
        focusAreas: const [],
      ),
      recommendations: const [],
    );

PlanAdherenceModel _adherence(String id, DateTime date, double score) =>
    PlanAdherenceModel(
      id: id,
      studentId: 'test-student',
      date: date,
      plannedMinutes: 60,
      actualMinutes: 30,
      plannedQuestions: 10,
      actualQuestions: 5,
      adherenceScore: score,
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

      final data = await container.read(syllabusProgressProvider.future);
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
          attemptRepositoryProvider.overrideWithValue(_FakeAttemptRepository()
            ..setAttempts([
              _attempt('a1', 'q1', now),
              _attempt('a2', 'q2', now),
            ])),
          questionRepositoryProvider.overrideWithValue(_FakeQuestionRepository()
            ..setQuestions([
              _question('q1', 'topic-1'),
              _question('q2', 'topic-2'),
            ])),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(syllabusProgressProvider.future);
      expect(data.totalTopics, 2);
      expect(data.completedTopics, 2);
      expect(data.completionPercentage, 1.0);
      expect(data.focusAreas, hasLength(1));
      expect(data.focusAreas.first, 'topic-1');
    });

    test('a single high record does not complete a day with a low mean', () async {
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
        recommendations: [],
      );

      final service = _FakePlannerService();
      service.setPlan(plan);
      // Four sessions on the same day: one strong, three weak. The day mean is
      // 0.3, so the day must not count as completed even though one record is 0.9.
      service.setAdherenceRecords([
        for (final score in [0.9, 0.1, 0.1, 0.1])
          PlanAdherenceModel(
            id: 'adh-$score', studentId: 'test-student', date: now,
            plannedMinutes: 60, actualMinutes: 15,
            plannedQuestions: 10, actualQuestions: 2,
            adherenceScore: score,
          ),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          // Even clear per-topic evidence cannot complete a day whose mean is 0.3.
          attemptRepositoryProvider.overrideWithValue(_FakeAttemptRepository()
            ..setAttempts([
              _attempt('a1', 'q1', now),
              _attempt('a2', 'q2', now),
            ])),
          questionRepositoryProvider.overrideWithValue(_FakeQuestionRepository()
            ..setQuestions([
              _question('q1', 'topic-1'),
              _question('q2', 'topic-2'),
            ])),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(syllabusProgressProvider.future);
      expect(data.completedTopics, 0);
      expect(data.completionPercentage, 0.0);
    });

    test('completes a priority topic on a day whose mean adherence is at least 0.5', () async {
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
            ],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 10,
            targetMinutes: 60,
            focus: 'Study',
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 10, totalMinutes: 60, newTopics: 1, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: ['topic-1'],
        ),
        recommendations: [],
      );

      final service = _FakePlannerService();
      service.setPlan(plan);
      // Mean of 0.4 and 0.8 is 0.6: the day counts even though one record is below 0.5.
      service.setAdherenceRecords([
        for (final score in [0.4, 0.8])
          PlanAdherenceModel(
            id: 'adh-$score', studentId: 'test-student', date: now,
            plannedMinutes: 60, actualMinutes: 30,
            plannedQuestions: 10, actualQuestions: 5,
            adherenceScore: score,
          ),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          attemptRepositoryProvider.overrideWithValue(
              _FakeAttemptRepository()..setAttempts([_attempt('a1', 'q1', now)])),
          questionRepositoryProvider.overrideWithValue(
              _FakeQuestionRepository()..setQuestions([_question('q1', 'topic-1')])),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(syllabusProgressProvider.future);
      expect(data.completedTopics, 1);
      expect(data.completionPercentage, 1.0);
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

      final data = await container.read(syllabusProgressProvider.future);
      expect(data.totalTopics, 0);
      expect(data.completedTopics, 0);
    });

    test(
      'shares one cache for the student instead of a per-key family cache (#2557)',
      () async {
        final service = _FakePlannerService();
        final container = ProviderContainer(
          overrides: [
            plannerServiceProvider.overrideWithValue(service),
          ],
        );
        addTearDown(container.dispose);

        final first = await container.read(syllabusProgressProvider.future);
        final second = await container.read(syllabusProgressProvider.future);

        // The old family keyed by studentId never selected the service, so
        // two keys cached identical data twice. Now there is exactly one
        // cache entry and one service load.
        expect(identical(first, second), isTrue);
        expect(service.loadPlanCalls, 1);
      },
    );

    test('invalidate refreshes the shared data after a plan switch (#2557)',
        () async {
      PersonalLearningPlan planWithTopics(List<String> topicIds) =>
          PersonalLearningPlan(
            studentId: 'test-student',
            generatedAt: DateTime.now(),
            dailyPlans: [
              DailyPlan(
                date: DateTime.now(),
                dayNumber: 1,
                priorityTopics: [
                  for (final id in topicIds)
                    PlannedTopic(
                      topicId: id,
                      topicTitle: id,
                      priority: 0.5,
                      reason: 'test',
                      readinessScore: 0.5,
                      reviewUrgency: 0.3,
                      estimatedQuestions: 5,
                      estimatedMinutes: 30,
                      reasons: [],
                      subjectId: 'sub-1',
                    ),
                ],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 10,
                targetMinutes: 60,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 10,
              totalMinutes: 60,
              newTopics: topicIds.length,
              reviewTopics: 0,
              estimatedCoverage: 0.5,
              focusAreas: [],
            ),
            recommendations: [],
          );

      final service = _FakePlannerService();
      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      service.setPlan(planWithTopics(['topic-1']));
      final first = await container.read(syllabusProgressProvider.future);
      expect(first.totalTopics, 1);

      // switchActivePlan invalidates without a studentId key now.
      service.setPlan(planWithTopics(['topic-1', 'topic-2']));
      container.invalidate(syllabusProgressProvider);
      final second = await container.read(syllabusProgressProvider.future);

      expect(second.totalTopics, 2);
      expect(service.loadPlanCalls, 2);
    });

    test('a 0.6 day with 2 priority topics but an attempt only on A counts A only (#3480)', () async {
      final day = DateTime(2026, 12, 20, 10);
      final service = _FakePlannerService()
        ..setPlan(_planWithDays([_dayWithTopics(day, ['topic-a', 'topic-b'])]))
        ..setAdherenceRecords([_adherence('adh-1', day, 0.6)]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          attemptRepositoryProvider.overrideWithValue(_FakeAttemptRepository()
            ..setAttempts([
              _attempt('at-1', 'q-a', day.add(const Duration(hours: 2))),
            ])),
          questionRepositoryProvider.overrideWithValue(_FakeQuestionRepository()
            ..setQuestions([
              _question('q-a', 'topic-a'),
              _question('q-b', 'topic-b'),
            ])),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(syllabusProgressProvider.future);
      expect(data.totalTopics, 2);
      expect(data.completedTopics, 1);
      expect(data.completionPercentage, 0.5);
    });

    test('the same day counts both priority topics when both have attempts', () async {
      final day = DateTime(2026, 12, 20, 10);
      final service = _FakePlannerService()
        ..setPlan(_planWithDays([_dayWithTopics(day, ['topic-a', 'topic-b'])]))
        ..setAdherenceRecords([_adherence('adh-1', day, 0.6)]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          attemptRepositoryProvider.overrideWithValue(_FakeAttemptRepository()
            ..setAttempts([
              _attempt('at-1', 'q-a', day.add(const Duration(hours: 2))),
              _attempt('at-2', 'q-b', day.add(const Duration(hours: 3))),
            ])),
          questionRepositoryProvider.overrideWithValue(_FakeQuestionRepository()
            ..setQuestions([
              _question('q-a', 'topic-a'),
              _question('q-b', 'topic-b'),
            ])),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(syllabusProgressProvider.future);
      expect(data.completedTopics, 2);
      expect(data.completionPercentage, 1.0);
    });

    test('keeps day-1 credit when the topic is attempted again on a later weak day', () async {
      final day1 = DateTime(2026, 12, 19, 10);
      final day2 = DateTime(2026, 12, 20, 10);
      final service = _FakePlannerService()
        ..setPlan(_planWithDays([
          _dayWithTopics(day1, ['topic-a']),
          _dayWithTopics(day2, ['topic-a']),
        ]))
        ..setAdherenceRecords([
          _adherence('adh-1', day1, 0.6),
          _adherence('adh-2', day2, 0.2),
        ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          attemptRepositoryProvider.overrideWithValue(_FakeAttemptRepository()
            ..setAttempts([
              _attempt('at-1', 'q-a', day1.add(const Duration(hours: 2))),
              _attempt('at-2', 'q-a', day2.add(const Duration(hours: 2))),
            ])),
          questionRepositoryProvider.overrideWithValue(
              _FakeQuestionRepository()..setQuestions([_question('q-a', 'topic-a')])),
        ],
      );
      addTearDown(container.dispose);

      // Mastery.lastAttempt would only remember day 2 (mean 0.2); attempts
      // keep day 1's evidence, so the topic stays completed.
      final data = await container.read(syllabusProgressProvider.future);
      expect(data.completedTopics, 1);
    });

    test('a day at mean 1.0 with no attempts counts nothing', () async {
      final day = DateTime(2026, 12, 20, 10);
      final service = _FakePlannerService()
        ..setPlan(_planWithDays([_dayWithTopics(day, ['topic-a'])]))
        ..setAdherenceRecords([_adherence('adh-1', day, 1.0)]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          attemptRepositoryProvider.overrideWithValue(_FakeAttemptRepository()),
          questionRepositoryProvider.overrideWithValue(
              _FakeQuestionRepository()..setQuestions([_question('q-a', 'topic-a')])),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(syllabusProgressProvider.future);
      expect(data.completedTopics, 0);
    });

    test('attempts read failure counts nothing instead of overcounting', () async {
      final day = DateTime(2026, 12, 20, 10);
      final service = _FakePlannerService()
        ..setPlan(_planWithDays([_dayWithTopics(day, ['topic-a'])]))
        ..setAdherenceRecords([_adherence('adh-1', day, 0.6)]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          attemptRepositoryProvider.overrideWithValue(
              _FakeAttemptRepository()..setFailGetByStudent()),
          questionRepositoryProvider.overrideWithValue(
              _FakeQuestionRepository()..setQuestions([_question('q-a', 'topic-a')])),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(syllabusProgressProvider.future);
      expect(data.completedTopics, 0);
    });

    test('questions read failure counts nothing', () async {
      final day = DateTime(2026, 12, 20, 10);
      final service = _FakePlannerService()
        ..setPlan(_planWithDays([_dayWithTopics(day, ['topic-a'])]))
        ..setAdherenceRecords([_adherence('adh-1', day, 0.6)]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          attemptRepositoryProvider.overrideWithValue(_FakeAttemptRepository()
            ..setAttempts([_attempt('at-1', 'q-a', day)])),
          questionRepositoryProvider
              .overrideWithValue(_FakeQuestionRepository()..setFailGetAll()),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(syllabusProgressProvider.future);
      expect(data.completedTopics, 0);
    });

    test('attempts on deleted or untopiced questions are skipped', () async {
      final day = DateTime(2026, 12, 20, 10);
      final service = _FakePlannerService()
        ..setPlan(_planWithDays([_dayWithTopics(day, ['topic-a'])]))
        ..setAdherenceRecords([_adherence('adh-1', day, 0.6)]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          attemptRepositoryProvider.overrideWithValue(_FakeAttemptRepository()
            ..setAttempts([
              _attempt('at-1', 'q-deleted', day),
              _attempt('at-2', 'q-untopiced', day),
            ])),
          questionRepositoryProvider.overrideWithValue(_FakeQuestionRepository()
            ..setQuestions([_question('q-untopiced', '')])),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(syllabusProgressProvider.future);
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

      final data = await container.read(roadmapListProvider.future);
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

      final data = await container.read(roadmapListProvider.future);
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

      final data = await container.read(roadmapListProvider.future);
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

    test('surfaces an error when the topic fetch fails, never 0%', () async {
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

      // Behavioral (#968): a failed topic read must surface AsyncError
      // so the card can render a retry, not a scope with totalTopics 0
      // that renders as fabricated 0% progress.
      await expectLater(
        container.read(syllabusProgressForCardsProvider('test-student').future),
        throwsA(predicate((e) => e.toString().contains('topic fetch failed'))),
      );
      final state = container.read(syllabusProgressForCardsProvider('test-student'));
      expect(state.hasError, isTrue);
      expect(state.valueOrNull, isNull);
    });

    test('surfaces an error when the mastery fetch fails, never 0%', () async {
      final topics = [
        Topic(id: 'math-t1', subjectId: 'math-101', title: 'Algebra', description: '', syllabusText: ''),
      ];
      final plan = createPlanWithGoals([
        const SyllabusGoal(subjectId: 'math-101', subjectTitle: 'Mathematics'),
      ]);

      final service = _FakePlannerService()..setPlan(plan);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          masteryGraphServiceProvider.overrideWithValue(
            _FakeMasteryServiceForCards(failGetAllMastery: true),
          ),
          topicRepositoryProvider.overrideWithValue(
            _FakeTopicRepoForCards(topics: topics),
          ),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(syllabusProgressForCardsProvider('test-student').future),
        throwsA(predicate((e) => e.toString().contains('mastery fetch failed'))),
      );
      final state = container.read(syllabusProgressForCardsProvider('test-student'));
      expect(state.hasError, isTrue);
      expect(state.valueOrNull, isNull);
    });
  });
}
