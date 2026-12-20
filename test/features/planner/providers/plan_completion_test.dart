import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/providers/plan_completion.dart';

void main() {
  final day1 = DateTime(2026, 3, 4);
  final day2 = DateTime(2026, 3, 5);
  final day3 = DateTime(2026, 3, 6);

  DailyPlan planDay(DateTime date, {bool isRestDay = false}) => DailyPlan(
    date: date,
    dayNumber: date.day,
    priorityTopics: const [],
    reviewQuestionIds: const [],
    stretchGoalQuestionIds: const [],
    targetQuestions: 10,
    targetMinutes: 30,
    isRestDay: isRestDay,
  );

  PlanAdherenceModel record(DateTime date, double score, {String id = 'a'}) =>
      PlanAdherenceModel(
        id: id,
        studentId: 'student-1',
        date: date.add(const Duration(hours: 9)),
        adherenceScore: score,
      );

  group('completedPlanDays', () {
    test('marks a day completed only when its mean score meets the bar', () {
      final completed = completedPlanDays(
        records: [
          record(day1, 0.9, id: 'a1'),
          record(day1, 0.2, id: 'a2'),
        ],
        planDays: [planDay(day1)],
      );

      // Mean 0.55 >= 0.5: met.
      expect(completed, {day1});
    });

    test('a single good record cannot mask bad ones on the same day', () {
      // Pre-#522 the first record decided the day, so [0.1, 0.6] (mean
      // 0.35) could be marked completed depending on row order.
      final completed = completedPlanDays(
        records: [
          record(day1, 0.1, id: 'b1'),
          record(day1, 0.6, id: 'b2'),
        ],
        planDays: [planDay(day1)],
      );

      expect(completed, isEmpty);
    });

    test('record order cannot change the result', () {
      final lowFirst = completedPlanDays(
        records: [
          record(day1, 0.1, id: 'c1'),
          record(day1, 0.6, id: 'c2'),
        ],
        planDays: [planDay(day1)],
      );
      final highFirst = completedPlanDays(
        records: [
          record(day1, 0.6, id: 'c2'),
          record(day1, 0.1, id: 'c1'),
        ],
        planDays: [planDay(day1)],
      );

      expect(lowFirst, highFirst);
    });

    test('rest days are neutral, never completed', () {
      final completed = completedPlanDays(
        records: [record(day1, 1.0)],
        planDays: [planDay(day1, isRestDay: true)],
      );

      expect(completed, isEmpty);
    });

    test('days without records are not completed', () {
      final completed = completedPlanDays(
        records: [record(day1, 0.8)],
        planDays: [planDay(day1), planDay(day2)],
      );

      expect(completed, {day1});
      expect(completed, isNot(contains(day2)));
      expect(completed, isNot(contains(day3)));
    });
  });
}
