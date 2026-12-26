import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';

import '../errors/result.dart';
import '../utils/time_utils.dart';

/// Calendar-day aggregates of adherence [PlanAdherenceModel] rows, collapsed
/// once and shared by every missed-minutes window.
class MissedMinutesInputs {
  const MissedMinutesInputs({
    required this.plannedByDay,
    required this.actualByDay,
    required this.dayScores,
  });

  /// Planned minutes per calendar day: the day target, taken as the max over
  /// sessions (legacy rows each stored the whole-day target, so summing would
  /// multiply it).
  final Map<DateTime, int> plannedByDay;

  /// Actual minutes per calendar day, summed across sessions.
  final Map<DateTime, int> actualByDay;

  /// Mean adherence score per calendar day (canonical aggregator).
  final Map<DateTime, double> dayScores;
}

/// The single "minutes missed" computation, parameterized by the caller's
/// window: the adherence orchestrator walks the low-adherence streak, the
/// planner notifier walks every past plan day.
///
/// One date/target formula and one failure policy for both surfaces, so a fix
/// in one place cannot reappear as a divergence in the other. The window
/// selection (which days, and which planned minutes are known for them) stays
/// with each caller - that is the only thing that legitimately differs.
class MissedMinutesCalculator {
  const MissedMinutesCalculator._();

  /// Collapses per-session [records] into [MissedMinutesInputs].
  static MissedMinutesInputs collapse(Iterable<PlanAdherenceModel> records) {
    final plannedByDay = <DateTime, int>{};
    final actualByDay = <DateTime, int>{};
    for (final record in records) {
      final day = record.date.dateOnly;
      if (record.plannedMinutes > (plannedByDay[day] ?? 0)) {
        plannedByDay[day] = record.plannedMinutes;
      }
      actualByDay[day] = (actualByDay[day] ?? 0) + record.actualMinutes;
    }
    return MissedMinutesInputs(
      plannedByDay: plannedByDay,
      actualByDay: actualByDay,
      dayScores: PlanAdherenceRepository.meanAdherenceByDay(records),
    );
  }

  /// Sums `max(0, planned - actual)` over [window].
  ///
  /// Planned minutes for a day are the recorded planned minutes when present,
  /// else [planTargetByDay] for that date. When neither is known and
  /// [fallbackTargetMinutesPerDay] is positive, the day's mean score is used
  /// against that global target - the global target alone is never treated as
  /// the missed amount.
  ///
  /// Total by construction (it only reads its inputs); the [Result] return
  /// keeps both callers on one failure-handling shape.
  static Result<int> sum(
    Iterable<DateTime> window, {
    required MissedMinutesInputs inputs,
    Map<DateTime, int> planTargetByDay = const {},
    double fallbackTargetMinutesPerDay = 0,
  }) {
    var missed = 0;
    for (final day in window) {
      final recordedPlanned = inputs.plannedByDay[day] ?? 0;
      final planned =
          recordedPlanned > 0 ? recordedPlanned : planTargetByDay[day];
      if (planned != null) {
        final shortfall = planned - (inputs.actualByDay[day] ?? 0);
        if (shortfall > 0) missed += shortfall;
      } else if (fallbackTargetMinutesPerDay > 0) {
        final score = (inputs.dayScores[day] ?? 1.0).clamp(0.0, 1.0);
        missed += ((1 - score) * fallbackTargetMinutesPerDay).round();
      }
    }
    return Result.success(missed);
  }
}
