import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/mentor/services/tools/get_daily_plan_tool.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'test_helpers.dart';

/// Tripwire planner: any mutating call is counted so a test can prove the
/// read-only tool never writes to the plan.
class _TripwirePlannerService extends FakePlannerService {
  _TripwirePlannerService(super.plan);

  int mutatingCalls = 0;

  @override
  Future<Result<void>> adjustPace(double newTargetMinutesPerDay,
      {bool recalculateDuration = false}) async {
    mutatingCalls++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> extendPlan(int extraDays) async {
    mutatingCalls++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> redistributeMissedWorkload(
    int missedMinutes, {
    String strategy = 'days:3',
  }) async {
    mutatingCalls++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> updateTargetQuestionsPerDay(
      int newTargetQuestionsPerDay) async {
    mutatingCalls++;
    return Result.success(null);
  }
}

class _FailingPlannerService extends FakePlannerService {
  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async =>
      Result.failure('simulated plan read failure');
}

PlannedTopic _topic(String id, {String title = 'Algebra'}) => PlannedTopic(
      topicId: id,
      topicTitle: title,
      priority: 0.8,
      reason: 'weak topic',
      readinessScore: 0.4,
      reviewUrgency: 0.6,
      estimatedQuestions: 5,
      estimatedMinutes: 20,
      reasons: const ['weak topic'],
      subjectId: 'subject-1',
    );

DailyPlan _day(
  DateTime date,
  int dayNumber, {
  List<PlannedTopic> topics = const [],
  int targetQuestions = 10,
  int targetMinutes = 30,
  bool isRestDay = false,
  bool isCompleted = false,
  String? focus,
}) {
  return DailyPlan(
    date: date,
    dayNumber: dayNumber,
    priorityTopics: topics,
    reviewQuestionIds: const ['review-1'],
    stretchGoalQuestionIds: const ['stretch-1'],
    targetQuestions: targetQuestions,
    targetMinutes: targetMinutes,
    isRestDay: isRestDay,
    isCompleted: isCompleted,
    focus: focus,
  );
}

PersonalLearningPlan _plan(List<DailyPlan> days) => PersonalLearningPlan(
      studentId: 'student-1',
      generatedAt: days.isEmpty ? DateTime.now() : days.first.date,
      dailyPlans: days,
      summary: PlanSummary(
        totalQuestions: 40,
        totalMinutes: 120,
        newTopics: 3,
        reviewTopics: 2,
        estimatedCoverage: 0.75,
        focusAreas: const ['Algebra', 'Geometry'],
      ),
      recommendations: const [],
      targetMinutesPerDay: 45,
      targetQuestionsPerDay: 12,
    );

void main() {
  group('GetDailyPlanTool', () {
    test('exposes a read-only tool contract', () {
      final tool = GetDailyPlanTool(plannerService: FakePlannerService());
      expect(tool.name, 'get_daily_plan');
      expect(tool.description, contains('never modifies'));
      final properties = tool.parameters['properties'] as Map<String, dynamic>;
      expect(properties.keys, contains('days'));
      expect(tool.parameters['required'], isEmpty);
    });

    test('returns today\'s topics, targets and plan totals', () async {
      final today = DateTime.now();
      final planner = FakePlannerService(_plan([
        _day(today, 1,
            topics: [_topic('t1', title: 'Algebra')],
            targetQuestions: 12,
            targetMinutes: 45,
            focus: 'Algebra basics'),
      ]));
      final tool = GetDailyPlanTool(plannerService: planner);

      final result = await tool.execute(const {});

      expect(result['success'], isTrue);
      expect(result['planId'], isNotNull);
      expect(result['targetMinutesPerDay'], 45.0);
      expect(result['targetQuestionsPerDay'], 12);
      final days = result['days'] as List<dynamic>;
      expect(days, hasLength(1));
      final day = days.single as Map<String, dynamic>;
      expect(day['dayNumber'], 1);
      expect(day['targetQuestions'], 12);
      expect(day['targetMinutes'], 45);
      expect(day['focus'], 'Algebra basics');
      final topics = day['priorityTopics'] as List<dynamic>;
      expect(topics, hasLength(1));
      expect((topics.single as Map<String, dynamic>)['topicTitle'], 'Algebra');
      final summary = result['summary'] as Map<String, dynamic>;
      expect(summary['totalQuestions'], 40);
      expect(summary['estimatedCoverage'], 0.75);
    });

    test('returns only the requested number of days', () async {
      final today = DateTime.now();
      final planner = FakePlannerService(_plan([
        for (var i = 0; i < 7; i++)
          _day(today.add(Duration(days: i)), i + 1),
      ]));
      final tool = GetDailyPlanTool(plannerService: planner);

      final result = await tool.execute(const {'days': 2});

      expect((result['days'] as List<dynamic>), hasLength(2));
    });

    test('clamps an out-of-range days argument instead of failing', () async {
      final today = DateTime.now();
      final planner = FakePlannerService(_plan([
        for (var i = 0; i < 20; i++)
          _day(today.add(Duration(days: i)), i + 1),
      ]));
      final tool = GetDailyPlanTool(plannerService: planner);

      final result = await tool.execute(const {'days': 100});

      expect((result['days'] as List<dynamic>).length, lessThanOrEqualTo(14));
    });

    test('caps priority topics per day', () async {
      final today = DateTime.now();
      final planner = FakePlannerService(_plan([
        _day(today, 1, topics: [
          for (var i = 0; i < 15; i++) _topic('t$i', title: 'Topic $i'),
        ]),
      ]));
      final tool = GetDailyPlanTool(plannerService: planner);

      final result = await tool.execute(const {});

      final day = (result['days'] as List<dynamic>).single
          as Map<String, dynamic>;
      expect((day['priorityTopics'] as List<dynamic>).length, 10);
    });

    test('reports rest days and completed days', () async {
      final today = DateTime.now();
      final planner = FakePlannerService(_plan([
        _day(today, 1, isRestDay: true),
        _day(today.add(const Duration(days: 1)), 2, isCompleted: true),
      ]));
      final tool = GetDailyPlanTool(plannerService: planner);

      final result = await tool.execute(const {'days': 2});

      final days = result['days'] as List<dynamic>;
      expect((days[0] as Map<String, dynamic>)['isRestDay'], isTrue);
      expect((days[1] as Map<String, dynamic>)['isCompleted'], isTrue);
    });

    test('returns an empty day list with a message for an expired plan',
        () async {
      final now = DateTime.now();
      final planner = FakePlannerService(_plan([
        _day(now.subtract(const Duration(days: 2)), 1),
        _day(now.subtract(const Duration(days: 1)), 2),
      ]));
      final tool = GetDailyPlanTool(plannerService: planner);

      final result = await tool.execute(const {});

      expect(result['success'], isTrue);
      expect(result['days'], isEmpty);
      expect(result['message'], contains('does not cover today'));
    });

    test('returns a structured error when the plan read fails', () async {
      final tool = GetDailyPlanTool(plannerService: _FailingPlannerService());

      final result = await tool.execute(const {});

      expect(result['success'], isFalse);
      expect(result['error'], contains('simulated plan read failure'));
    });

    test('reports no active plan instead of an empty schedule', () async {
      final tool = GetDailyPlanTool(plannerService: FakePlannerService(null));

      final result = await tool.execute(const {});

      expect(result['success'], isFalse);
      expect(result['message'], contains('No active study plan'));
    });

    test('never mutates the plan', () async {
      final today = DateTime.now();
      final planner = _TripwirePlannerService(_plan([
        _day(today, 1, topics: [_topic('t1')]),
      ]));
      final tool = GetDailyPlanTool(plannerService: planner);

      await tool.execute(const {'days': 3});

      expect(planner.mutatingCalls, 0);
    });
  });
}
