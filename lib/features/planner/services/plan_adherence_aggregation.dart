import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';

/// Mean adherence score per calendar day.
///
/// Adherence records are written per finished session, so one calendar day
/// can hold several records. Every day-level decision (plan completion,
/// streaks, averages) must read this aggregation instead of a single record:
/// private copies are free to drift on rest days, DST and rounding, and a
/// single good record could mask several bad ones on the same day.
Map<DateTime, double> meanAdherenceByDay(Iterable<PlanAdherenceModel> records) {
  final totals = <DateTime, double>{};
  final counts = <DateTime, int>{};
  for (final record in records) {
    final day = record.date.dateOnly;
    totals[day] = (totals[day] ?? 0.0) + record.adherenceScore;
    counts[day] = (counts[day] ?? 0) + 1;
  }
  return <DateTime, double>{
    for (final day in totals.keys) day: totals[day]! / counts[day]!,
  };
}

/// Whether a day's mean adherence counts as a completed plan day (#522).
bool isCompletedPlanDay(double? meanScore) =>
    meanScore != null && meanScore >= lowAdherenceThreshold;
