import 'package:studyking/core/services/adherence_day_aggregator.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';

/// The single source of "which plan days are completed".
///
/// Adherence rows are written per finished session, so a day can carry
/// several rows and their order is unstable: this aggregates them into
/// canonical calendar days (mean score per day, rest days neutral) and
/// returns the dates whose status is [AdherenceDayStatus.met]. Every
/// consumer that shades or gates a plan day on completion uses this instead
/// of re-deriving from raw rows, so the card checkmark, the catch-up list
/// and the progress ring can never disagree (#521, #522, #566).
///
/// Rest days are never in the result: they are neutral, not completed.
/// Consumers that count them as done for progress (a rest day is not a
/// missed day) add them explicitly.
Set<DateTime> completedPlanDays({
  required Iterable<PlanAdherenceModel> records,
  required Iterable<DailyPlan> planDays,
  Clock? clock,
}) {
  final aggregator = AdherenceDayAggregator(clock: clock);
  final days = aggregator.aggregate(
    sessions: [
      for (final record in records)
        AdherenceSession(
          date: record.date,
          score: record.adherenceScore,
          plannedQuestions: record.plannedQuestions,
          actualQuestions: record.actualQuestions,
          plannedMinutes: record.plannedMinutes,
          actualMinutes: record.actualMinutes,
        ),
    ],
    planDays: [
      for (final day in planDays)
        AdherencePlanDay(
          date: day.date,
          targetQuestions: day.targetQuestions,
          targetMinutes: day.targetMinutes,
          isRestDay: day.isRestDay,
        ),
    ],
  );
  return {
    for (final day in days)
      if (day.status == AdherenceDayStatus.met) day.date,
  };
}
