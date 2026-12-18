import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';

/// The receiving window of a missed-workload redistribution, shared by the
/// planner (which applies the redistribution) and the mentor context builder
/// (which reports it in the LLM prompt).
///
/// Having one predicate means the mentor can never claim a redistribution
/// that did not happen (stale metadata) or invent its size from
/// `targetMinutesPerDay` arithmetic: presence and minutes are derived from
/// the plan's own recorded data and the actual [DailyPlan.targetMinutes]
/// deltas (#2837, #2855).
class RedistributionWindow {
  /// Indexes into [PersonalLearningPlan.dailyPlans] of the days that can
  /// receive redistributed minutes, in plan order.
  final List<int> dayIndexes;

  /// Per receiving day, the maximum extra minutes it can absorb (half of its
  /// own target, at least 15).
  final List<int> caps;

  /// Number of future non-rest days in the plan (0 = plan has ended or only
  /// rest days remain).
  final int remainingDays;

  const RedistributionWindow({
    required this.dayIndexes,
    required this.caps,
    required this.remainingDays,
  });

  static const RedistributionWindow empty = RedistributionWindow(
    dayIndexes: [],
    caps: [],
    remainingDays: 0,
  );

  int get capacity => caps.fold<int>(0, (sum, cap) => sum + cap);

  /// Computes the receiving window exactly as the redistribution applies it.
  ///
  /// [strategy] is the planner strategy string (`days:N` or `all`),
  /// [absenceDays] the student's days since last activity, and [today] the
  /// reference day. Only future, non-rest days are eligible; each day's cap
  /// is derived from that day's own target.
  static RedistributionWindow compute(
    PersonalLearningPlan plan, {
    required DateTime today,
    required String strategy,
    required int absenceDays,
  }) {
    final todayStart = today.dateOnly;
    final remainingDays = plan.dailyPlans
        .where((d) => d.date.dateOnly.isAfter(todayStart) && !d.isRestDay)
        .length;
    if (remainingDays == 0) return empty;

    // The window is always capped to the remaining non-rest days:
    // 'all' means every remaining day, and an explicit 'days:N' never
    // reaches past the days that are left. A longer absence may widen
    // the window beyond the requested days, but never narrow it below
    // the requested count, and never past the remaining days.
    int requestedDays;
    if (strategy == 'all') {
      requestedDays = remainingDays;
    } else if (strategy.startsWith('days:')) {
      final parsed = int.tryParse(strategy.split(':').last);
      requestedDays = (parsed ?? 3).clamp(1, remainingDays);
    } else {
      requestedDays = 3.clamp(1, remainingDays);
    }

    final absence = absenceDays.clamp(0, remainingDays);
    final redistributeDays =
        (requestedDays > absence ? requestedDays : absence).clamp(1, remainingDays);

    final dayIndexes = <int>[
      for (var i = 0; i < plan.dailyPlans.length; i++)
        if (plan.dailyPlans[i].date.dateOnly.isAfter(todayStart) &&
            !plan.dailyPlans[i].isRestDay)
          i,
    ].take(redistributeDays).toList();

    final caps = dayIndexes
        .map((i) => (plan.dailyPlans[i].targetMinutes * 0.5).ceil().clamp(15, 9999))
        .toList();

    return RedistributionWindow(
      dayIndexes: dayIndexes,
      caps: caps,
      remainingDays: remainingDays,
    );
  }

  /// The calendar day the plan's last redistribution ran, or null when the
  /// metadata is absent or unparseable.
  static DateTime? lastRedistributionDay(PersonalLearningPlan plan) {
    final raw = plan.metadata?['lastRedistributionDate']?.toString();
    if (raw == null) return null;
    return DateTime.tryParse(raw)?.dateOnly;
  }

  /// Whether the plan was already redistributed on [day] or the calendar day
  /// before, compared as calendar days (never a 24h `Duration` subtraction,
  /// which lands on 23:00/01:00 across a DST transition and silently re-runs
  /// the planner guard, #2855).
  ///
  /// The day before counts because the day a redistribution ran only becomes
  /// finalized the day after, so it must not be handled twice.
  static bool ranRecently(PersonalLearningPlan plan, DateTime day) {
    final last = lastRedistributionDay(plan);
    if (last == null) return false;
    final yesterday = DateTime(day.year, day.month, day.day - 1);
    return !last.isBefore(yesterday);
  }

  /// Extra minutes actually added to [PersonalLearningPlan.dailyPlans] by the
  /// last redistribution, when that redistribution belongs to the current
  /// absence; null when there is nothing honest to report.
  ///
  /// Presence requires [lastRedistributionDay] to fall inside the current
  /// absence window (on/after `today - absenceDays`), so a month-old stamp
  /// with a fresh gap is stale. Minutes are the sum of per-day
  /// `targetMinutes` increases over the base targets recorded by the planner
  /// when it redistributed -- deltas of the actual daily plans, never
  /// `targetMinutesPerDay` arithmetic.
  static int? appliedExtraMinutesForCurrentAbsence(
    PersonalLearningPlan plan, {
    required DateTime today,
    required int absenceDays,
  }) {
    final last = lastRedistributionDay(plan);
    if (last == null) return null;
    final absenceStart = DateTime(
      today.year,
      today.month,
      today.day - absenceDays,
    );
    if (last.isBefore(absenceStart) || last.isAfter(today.dateOnly)) {
      return null;
    }

    final rawBase = plan.metadata?['lastRedistributionBaseTargets'];
    if (rawBase is! Map) return null;
    var total = 0;
    for (final entry in rawBase.entries) {
      final date = DateTime.tryParse(entry.key.toString())?.dateOnly;
      if (date == null) continue;
      final rawValue = entry.value;
      final base = rawValue is num
          ? rawValue.toInt()
          : int.tryParse(rawValue?.toString() ?? '');
      if (base == null) continue;
      final day = plan.dailyPlans
          .where((d) => d.date.dateOnly == date)
          .firstOrNull;
      if (day == null) continue;
      final delta = day.targetMinutes - base;
      if (delta > 0) total += delta;
    }
    return total;
  }
}
