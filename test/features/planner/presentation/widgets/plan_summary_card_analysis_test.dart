import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/presentation/widgets/plan_summary_card.dart';

void main() {
  PlanSummary summary() => PlanSummary(
    totalQuestions: 10,
    totalMinutes: 60,
    newTopics: 1,
    reviewTopics: 0,
    estimatedCoverage: 0.5,
    focusAreas: [],
  );

  test('analysisFromPlan reads advisor_analysis from plan metadata', () {
    final plan = PersonalLearningPlan(
      studentId: 's',
      generatedAt: DateTime(2026),
      dailyPlans: const [],
      summary: summary(),
      recommendations: const [],
      metadata: const {
        'advisor_analysis': {
          'workloadEstimate': 'Light',
          'pathwaySuggestion': 'Go deeper',
        },
      },
    );

    final analysis = PlanSummaryCard.analysisFromPlan(plan);
    expect(analysis, isNotNull);
    expect(analysis!['workloadEstimate'], equals('Light'));
    expect(analysis['pathwaySuggestion'], equals('Go deeper'));
    expect(
      PlanSummaryCard.analysisFromPlan(plan.copyWith(metadata: const {})),
      isNull,
    );
    expect(PlanSummaryCard.analysisFromPlan(null), isNull);
  });
}
