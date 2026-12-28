import 'package:studyking/core/services/adherence_day_aggregator.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';

/// Per-day adherence aggregate. Adherence records are created per finished
/// session (see `PersonalLearningPlanService.recordDailyAdherence`), so a day
/// can have several records; all metrics must be derived from one entry per
/// calendar day to avoid weighting multi-session days multiple times.
class _DayAdherence {
  final DateTime date;
  final int plannedQuestions;
  final int actualQuestions;
  final int plannedMinutes;
  final int actualMinutes;
  final double adherence;

  const _DayAdherence({
    required this.date,
    required this.plannedQuestions,
    required this.actualQuestions,
    required this.plannedMinutes,
    required this.actualMinutes,
    required this.adherence,
  });
}

/// Plain projection of an adherence record with exactly the fields the
/// trend aggregation needs. Records are read through the core
/// [PlanAdherenceOrchestrator] and projected here so this tool stays
/// decoupled from the planner feature's model (feature→feature rule).
class _AdherenceSnapshot {
  final DateTime date;
  final int plannedQuestions;
  final int actualQuestions;
  final int plannedMinutes;
  final int actualMinutes;
  final Set<AdherenceDimension> reportedDimensions;

  const _AdherenceSnapshot({
    required this.date,
    required this.plannedQuestions,
    required this.actualQuestions,
    required this.plannedMinutes,
    required this.actualMinutes,
    required this.reportedDimensions,
  });
}

class GetAdherenceTrendsTool extends AgentTool {
  static final Logger _logger = const Logger('GetAdherenceTrendsTool');

  /// Bounds for the `days` window: a day of history minimum, a year
  /// maximum. Negative or zero values would otherwise query a future or
  /// empty window and print a nonsensical "-30 days" to the model.
  static const int minDays = 1;
  static const int maxDays = 365;

  final PlanAdherenceOrchestrator _orchestrator;
  final StudentIdService _studentIdService;
  final Clock _clock;

  GetAdherenceTrendsTool({
    required PlanAdherenceOrchestrator orchestrator,
    required StudentIdService studentIdService,
    Clock? clock,
  })  : _orchestrator = orchestrator,
        _studentIdService = studentIdService,
        _clock = clock ?? SystemClock();

  @override
  String get name => 'get_adherence_trends';

  @override
  String get description =>
      'Get detailed adherence data and trends for the study plan over a period of time. '
      'Use this to answer questions like "How am I doing?", "Am I keeping up?", '
      '"Which days did I miss?", or "Is my adherence improving or declining?".';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'days': {
            'type': 'integer',
            'description':
                'Number of past days to analyze (default 14, clamped to '
                '$minDays-$maxDays). Use 7 for weekly, 30 for monthly trends.',
            'minimum': minDays,
            'maximum': maxDays,
          },
        },
        'required': [],
      };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final days = (AgentTool.intArg(args, 'days') ?? 14)
        .clamp(minDays, maxDays)
        .toInt();
    // A failed/empty student id is an error, never a query id: querying as
    // '' would report a nonexistent student as having no adherence data.
    final (studentId: id, :error) = AgentTool.readStudentId(
      _studentIdService.getStudentId(),
      tool: name,
    );
    if (error != null) return error;
    final studentId = id!;

    final repo = _orchestrator.adherenceRepository;
    await repo.init();

    final now = _clock.now();
    final today = now.dateOnly;
    // The analysed window is the last `days` calendar days including today:
    // start inclusive, end exclusive (tomorrow). A calendar day inside it
    // with no session is a missed day, not an absent one.
    final windowStart = addCalendarDays(today, -(days - 1));
    final windowEnd = addCalendarDays(today, 1);
    final recordsResult =
        await repo.getByDateRange(studentId, windowStart, windowEnd);
    if (recordsResult.isFailure) {
      // A read failure is not "the student did nothing": report it as an
      // error so the model never tells the student they had no activity.
      _logger.w(
        'Failed to load adherence records for the past $days days',
        recordsResult.error,
      );
      return {
        'success': false,
        'error': 'Failed to load adherence records: '
            '${recordsResult.error ?? 'unknown error'}',
        'recommendation':
            'Could not read adherence data for the past $days days. This is '
            'a read failure, not an absence of activity - do not tell the '
            'student they had no activity; retry or report the failure.',
      };
    }
    // Off-plan records carry no adherence (#2629).
    final records = (recordsResult.data ?? []).where((m) => m.countsTowardAdherence).toList();

    if (records.isEmpty) {
      return {
        'averageAdherence': 0.0,
        'trend': 'insufficient_data',
        'lowAdherenceDays': <String>[],
        'missedDays': days,
        'totalDays': days,
        'activeDays': 0,
        'perDayBreakdown': <Map<String, dynamic>>[],
        'weeklyAdherence': <double>[],
        'recommendation': 'No adherence data available for the past $days days.',
      };
    }

    final studiedDays = _aggregateByDay(
      records.map(
        (record) => _AdherenceSnapshot(
          date: record.date,
          plannedQuestions: record.plannedQuestions,
          plannedMinutes: record.plannedMinutes,
          actualQuestions: record.actualQuestions,
          actualMinutes: record.actualMinutes,
          reportedDimensions: record.effectiveReportedDimensions,
        ),
      ).toList(),
    );

    // Every record was off-plan or had no planned workload (#2629): no day
    // carries adherence, so there is nothing to score - reporting the whole
    // window as missed would penalize study the plan never covered.
    if (studiedDays.isEmpty) {
      return {
        'averageAdherence': 0.0,
        'trend': 'insufficient_data',
        'lowAdherenceDays': <String>[],
        'missedDays': 0,
        'totalDays': 0,
        'activeDays': 0,
        'perDayBreakdown': <Map<String, dynamic>>[],
        'weeklyAdherence': <double>[],
        'recommendation': 'No adherence data available for the past $days days.',
      };
    }

    // Expand the studied days to the full window through the canonical
    // aggregator (#521): unstudied calendar days become missed days with a
    // zero score, so the average, trend and missed count describe the whole
    // window instead of only the days that happen to have records.
    final aggregator = AdherenceDayAggregator();
    final windowDays = aggregator.aggregate(
      sessions: [
        for (final day in studiedDays)
          AdherenceSession(
            date: day.date,
            score: day.adherence,
            plannedQuestions: day.plannedQuestions,
            actualQuestions: day.actualQuestions,
            plannedMinutes: day.plannedMinutes,
            actualMinutes: day.actualMinutes,
          ),
      ],
      window: (start: windowStart, end: windowEnd),
    );

    final avgAdherence = aggregator.averageScore(windowDays);

    final lowAdherenceDays = studiedDays
        .where((d) => d.adherence < 0.5)
        .map((d) => _formatDate(d.date))
        .toList();

    // Active days are the window days that scored above zero: with no rest
    // days known, activeDays + missedDays == totalDays.
    final activeDays =
        windowDays.where((d) => d.status != AdherenceDayStatus.missed).length;

    final missedDays = windowDays
        .where((d) => d.status == AdherenceDayStatus.missed)
        .length;

    final perDayBreakdown = studiedDays.reversed.map((d) => {
          'date': _formatDate(d.date),
          'plannedMinutes': d.plannedMinutes,
          'actualMinutes': d.actualMinutes,
          'plannedQuestions': d.plannedQuestions,
          'actualQuestions': d.actualQuestions,
          'adherence': double.parse(d.adherence.toStringAsFixed(2)),
        }).toList();

    final weeklyAdherence = _computeWeeklyBuckets(studiedDays);

    // Fewer than four studied days carry no trend signal; beyond that the
    // window (missed days included as 0) decides, so a student who stopped
    // studying reads as declining instead of steady.
    final trend = studiedDays.length < 4
        ? 'insufficient_data'
        : _computeTrend(windowDays.map((d) => d.score).toList());

    final recommendation = _buildRecommendation(trend, avgAdherence, lowAdherenceDays.length, missedDays);

    return {
      'averageAdherence': double.parse(avgAdherence.toStringAsFixed(2)),
      'trend': trend,
      'lowAdherenceDays': lowAdherenceDays,
      'missedDays': missedDays,
      'totalDays': windowDays.length,
      'activeDays': activeDays,
      'perDayBreakdown': perDayBreakdown,
      'weeklyAdherence': weeklyAdherence,
      'recommendation': recommendation,
    };
  }

  /// Collapses the raw records into one entry per calendar day. Same-day
  /// sessions are summed so a day's adherence reflects the day's total
  /// effort against that day's plan targets (each day counts once).
  static List<_DayAdherence> _aggregateByDay(List<_AdherenceSnapshot> records) {
    final byDay = <DateTime, List<_AdherenceSnapshot>>{};
    for (final record in records) {
      final day = record.date.dateOnly;
      byDay.putIfAbsent(day, () => []).add(record);
    }

    final days = byDay.entries.expand((entry) {
      // The repository returns records newest-first, but the plan target is
      // NOT constant within a day (regeneration or a pace adjustment can
      // change it mid-day). Sort explicitly so the latest record always
      // carries the day's final target snapshot; actuals are summed across
      // the day's sessions.
      final dayRecords = [...entry.value]
        ..sort((a, b) => a.date.compareTo(b.date));
      final plannedQuestions = dayRecords.last.plannedQuestions;
      final plannedMinutes = dayRecords.last.plannedMinutes;
      final actualQuestions = dayRecords.fold<int>(
        0,
        (sum, m) => sum + m.actualQuestions,
      );
      final actualMinutes = dayRecords.fold<int>(
        0,
        (sum, m) => sum + m.actualMinutes,
      );
      // A day reports a dimension when any of its sessions observed it;
      // never infer missingness from the summed values (#1938).
      final reportedDimensions = <AdherenceDimension>{
        for (final record in dayRecords) ...record.reportedDimensions,
      };
      final adherence = calculateAdherenceScore(
        plannedQuestions: plannedQuestions,
        actualQuestions: actualQuestions,
        plannedMinutes: plannedMinutes,
        actualMinutes: actualMinutes,
        questionsReported:
            reportedDimensions.contains(AdherenceDimension.questions),
        minutesReported:
            reportedDimensions.contains(AdherenceDimension.minutes),
      );
      // No planned workload: no adherence to report (#2629). Excluded from
      // the per-day summary and every aggregate derived from it.
      if (adherence == null) return const <_DayAdherence>[];
      return [
        _DayAdherence(
          date: entry.key,
          plannedQuestions: plannedQuestions,
          actualQuestions: actualQuestions,
          plannedMinutes: plannedMinutes,
          actualMinutes: actualMinutes,
          adherence: adherence,
        ),
      ];
    }).toList();

    days.sort((a, b) => a.date.compareTo(b.date));
    return days;
  }

  static String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  /// Averages one calendar week per bucket (weeks start on Monday,
  /// matching the rest of the app) instead of chunks of 7 records,
  /// so a bucket never straddles two calendar weeks.
  static List<double> _computeWeeklyBuckets(List<_DayAdherence> days) {
    if (days.isEmpty) return [];

    final sorted = [...days]..sort((a, b) => a.date.compareTo(b.date));
    final buckets = <double>[];
    DateTime? currentWeekStart;
    var sum = 0.0;
    var count = 0;

    for (final day in sorted) {
      // Canonical calendar-week owner (time_utils.dart): subtracting a
      // 7x24h-style duration from midnight lands on 23:00/01:00 across a DST
      // transition, splitting one calendar week into two buckets.
      final weekStart = startOfWeek(day.date);
      if (currentWeekStart == null) {
        currentWeekStart = weekStart;
      } else if (!weekStart.isAtSameMomentAs(currentWeekStart)) {
        buckets.add(double.parse((sum / count).toStringAsFixed(2)));
        currentWeekStart = weekStart;
        sum = 0.0;
        count = 0;
      }
      sum += day.adherence;
      count++;
    }
    if (count > 0) {
      buckets.add(double.parse((sum / count).toStringAsFixed(2)));
    }
    return buckets;
  }

  /// Compares the mean adherence of the older and newer halves of the
  /// window (missed days count as 0), so the trend reflects the whole window
  /// instead of only the days with records. [dailyScores] is date-ascending.
  static String _computeTrend(List<double> dailyScores) {
    if (dailyScores.length < 4) return 'insufficient_data';

    final mid = dailyScores.length ~/ 2;
    final firstHalf = dailyScores.sublist(0, mid);
    final secondHalf = dailyScores.sublist(mid);

    final firstAvg = firstHalf.reduce((a, b) => a + b) / firstHalf.length;
    final secondAvg = secondHalf.reduce((a, b) => a + b) / secondHalf.length;

    final diff = secondAvg - firstAvg;
    if (diff > 0.1) return 'improving';
    if (diff < -0.1) return 'declining';
    return 'steady';
  }

  static String _buildRecommendation(
      String trend, double avg, int lowDays, int missedDays) {
    if (trend == 'insufficient_data') {
      return 'Keep studying to build a trend analysis.';
    }
    if (trend == 'declining') {
      if (missedDays > 0) {
        return 'Your adherence has been declining with $missedDays missed day(s). '
            'Consider redistributing missed workload or adjusting your plan.';
      }
      return 'Your adherence trend is declining. Try to maintain consistent study sessions.';
    }
    if (trend == 'improving') {
      return 'Great job! Your adherence is improving. Keep up the consistent effort.';
    }
    if (lowDays >= 3) {
      return 'Your adherence is steady but you have $lowDays low-adherence day(s). '
          'Try to stay above 50% adherence each day.';
    }
    return 'Your adherence is steady. Keep maintaining your current study routine.';
  }
}
