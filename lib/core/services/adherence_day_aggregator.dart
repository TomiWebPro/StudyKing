import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';

/// Status of one calendar day in the canonical adherence aggregation.
enum AdherenceDayStatus {
  /// Nothing was recorded that day (or the day's mean score is zero):
  /// the day counts as failed.
  missed,

  /// Sessions were recorded but the day's mean score is below
  /// [lowAdherenceThreshold].
  partial,

  /// The day's mean score reached [lowAdherenceThreshold].
  met,

  /// The plan marks the day as rest: it is neutral, never counted.
  rest,
}

/// One session-level adherence sample.
///
/// This is the neutral shape of an adherence storage row so the core
/// aggregator stays independent of feature models; repositories map their
/// own row type into it.
class AdherenceSession {
  final DateTime date;
  final double score;
  final int plannedQuestions;
  final int actualQuestions;
  final int plannedMinutes;
  final int actualMinutes;

  const AdherenceSession({
    required this.date,
    required this.score,
    this.plannedQuestions = 0,
    this.actualQuestions = 0,
    this.plannedMinutes = 0,
    this.actualMinutes = 0,
  });
}

/// One calendar day of the plan: its targets and whether it is a rest day.
class AdherencePlanDay {
  final DateTime date;
  final int targetQuestions;
  final int targetMinutes;
  final bool isRestDay;

  const AdherencePlanDay({
    required this.date,
    this.targetQuestions = 0,
    this.targetMinutes = 0,
    this.isRestDay = false,
  });
}

/// One aggregated calendar day.
class AdherenceDay {
  /// Calendar day (midnight, local).
  final DateTime date;
  final int plannedQuestions;
  final int plannedMinutes;
  final int actualQuestions;
  final int actualMinutes;
  final bool isRestDay;
  final AdherenceDayStatus status;

  /// Mean of the day's session scores (0.0 when nothing was recorded).
  final double score;

  const AdherenceDay({
    required this.date,
    this.plannedQuestions = 0,
    this.plannedMinutes = 0,
    this.actualQuestions = 0,
    this.actualMinutes = 0,
    this.isRestDay = false,
    this.status = AdherenceDayStatus.missed,
    this.score = 0.0,
  });

  /// Whether this day participates in averages and streaks.
  bool get countsForStats => status != AdherenceDayStatus.rest;
}

/// Canonical day-level adherence aggregation (#521).
///
/// Adherence rows are written per finished session, so a day can carry
/// several rows and a day with no rows is not the same as a day scored
/// zero. Consumers that need "a day's adherence" should share this class
/// instead of averaging raw rows, or the dashboard, plan checkmarks and
/// mentor tools disagree permanently (architect marker
/// `canonical-adherence-day`).
class AdherenceDayAggregator {
  final Clock _clock;

  AdherenceDayAggregator({Clock? clock}) : _clock = clock ?? SystemClock();

  /// Aggregates [sessions] (and optionally [planDays]) into calendar days.
  ///
  /// With no [window], only days that have sessions are returned - the
  /// historical average must not be diluted by every empty day since the
  /// plan started. With a [window] (`start` inclusive, `end` exclusive,
  /// `end` defaulting to the end of today) every calendar day in it is
  /// returned and missing days are [AdherenceDayStatus.missed], which is
  /// what streak/trend consumers need.
  ///
  /// Plan days provide the daily targets and the rest flag. Rest days are
  /// neutral: a session recorded on one never changes an average or a
  /// streak (#520).
  List<AdherenceDay> aggregate({
    required Iterable<AdherenceSession> sessions,
    Iterable<AdherencePlanDay> planDays = const [],
    ({DateTime start, DateTime? end})? window,
  }) {
    final planByDay = <DateTime, AdherencePlanDay>{
      for (final day in planDays) day.date.dateOnly: day,
    };
    final sessionsByDay = <DateTime, List<AdherenceSession>>{};
    for (final session in sessions) {
      sessionsByDay.putIfAbsent(session.date.dateOnly, () => []).add(session);
    }

    final Set<DateTime> days;
    if (window == null) {
      days = sessionsByDay.keys.toSet();
    } else {
      days = <DateTime>{};
      final end =
          window.end?.dateOnly ?? addCalendarDays(_clock.now().dateOnly, 1);
      var day = window.start.dateOnly;
      while (day.isBefore(end)) {
        days.add(day);
        day = addCalendarDays(day, 1);
      }
    }

    final sortedDays = days.toList()..sort();
    return [
      for (final day in sortedDays)
        _aggregateDay(day, planByDay[day], sessionsByDay[day]),
    ];
  }

  AdherenceDay _aggregateDay(
    DateTime day,
    AdherencePlanDay? plan,
    List<AdherenceSession>? daySessions,
  ) {
    final sessions = daySessions ?? const <AdherenceSession>[];
    final isRestDay = plan?.isRestDay ?? false;

    var actualQuestions = 0;
    var actualMinutes = 0;
    var recordedPlannedQuestions = 0;
    var recordedPlannedMinutes = 0;
    var scoreSum = 0.0;
    for (final session in sessions) {
      actualQuestions += session.actualQuestions;
      actualMinutes += session.actualMinutes;
      recordedPlannedQuestions += session.plannedQuestions;
      recordedPlannedMinutes += session.plannedMinutes;
      scoreSum += session.score;
    }
    final score = sessions.isEmpty ? 0.0 : scoreSum / sessions.length;

    final AdherenceDayStatus status;
    if (isRestDay) {
      status = AdherenceDayStatus.rest;
    } else if (sessions.isEmpty || score <= 0.0) {
      status = AdherenceDayStatus.missed;
    } else if (score >= lowAdherenceThreshold) {
      status = AdherenceDayStatus.met;
    } else {
      status = AdherenceDayStatus.partial;
    }

    return AdherenceDay(
      date: day,
      plannedQuestions: plan?.targetQuestions ?? recordedPlannedQuestions,
      plannedMinutes: plan?.targetMinutes ?? recordedPlannedMinutes,
      actualQuestions: actualQuestions,
      actualMinutes: actualMinutes,
      isRestDay: isRestDay,
      status: status,
      score: score,
    );
  }

  /// Day-weighted mean over [days]: one mean per calendar day, rest days
  /// excluded, 0.0 when nothing is evaluated.
  ///
  /// This is the single definition every consumer should share: averaging
  /// raw rows instead lets a day with three sessions weigh three times a
  /// day with one.
  double averageScore(Iterable<AdherenceDay> days) {
    final counted = days.where((day) => day.countsForStats).toList();
    if (counted.isEmpty) return 0.0;
    return counted.fold<double>(0.0, (sum, day) => sum + day.score) /
        counted.length;
  }
}
