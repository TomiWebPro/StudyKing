import 'package:flutter/material.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class MentorWellbeingService {
  static final Logger _logger = const Logger('MentorWellbeingService');

  /// Consecutive-day streaks celebrated with a nudge (#1865): only a NEW
  /// milestone fires, instead of every day at 7+ days re-creating the
  /// same celebration on each chat turn.
  static const Set<int> _streakMilestones = {7, 14, 30};

  final SessionRepository _sessionRepository;
  final EngagementNudgeRepository _nudgeRepo;
  final MasteryGraphService _masteryService;
  final String _localeName;
  final String _studentId;

  MentorWellbeingService({
    required SessionRepository sessionRepository,
    required EngagementNudgeRepository nudgeRepo,
    required MasteryGraphService masteryService,
    required String localeName,
    required String studentId,
  })  : _sessionRepository = sessionRepository,
        _nudgeRepo = nudgeRepo,
        _masteryService = masteryService,
        _localeName = localeName,
        _studentId = studentId;

  /// [isNudgeTypeEnabled] optionally reports whether a nudge category
  /// (matched against `EngagementNudgeModel.nudgeType`: `overwork`,
  /// `revision`, `planAdjustment`) is enabled by the user (#2800).
  /// Candidates in disabled categories are dropped before any write, so
  /// they neither deliver a message nor consume the shared daily budget.
  /// A null predicate keeps the legacy behaviour (every category allowed).
  Future<Result<List<String>>> checkWellbeingAndGenerateNudges({
    bool Function(String nudgeType)? isNudgeTypeEnabled,
  }) async {
    return Result.capture(
      () => _checkWellbeingInner(isNudgeTypeEnabled: isNudgeTypeEnabled),
      context: 'checkWellbeingAndGenerateNudges',
    );
  }

  /// `yyyyMMdd` for deterministic per-day nudge ids.
  static String _dayKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}'
      '${date.month.toString().padLeft(2, '0')}'
      '${date.day.toString().padLeft(2, '0')}';

  /// Severity rank for budget ordering: high wins over medium over low.
  static int _severityRank(String severity) {
    switch (severity) {
      case 'high':
        return 2;
      case 'medium':
        return 1;
      default:
        return 0;
    }
  }

  Future<List<String>> _checkWellbeingInner({
    bool Function(String nudgeType)? isNudgeTypeEnabled,
  }) async {
    final messages = <String>[];
    final todayMinutes = await _getTodayStudyMinutes();
    final dailyCap = SettingsService.getDailyCapMinutes();

    // Collect every candidate first (#1866), then persist in severity
    // order (high > medium > low) so a short remaining daily budget is
    // spent on the most important nudges instead of whichever check
    // happened to run first. The repository re-enforces the same cap at
    // write time, shared with the engagement scheduler; this ordering
    // only decides priority within this run. Only _checkOverwork
    // compares study minutes against the cap, while the per-day nudge
    // limit is a global safety net (dailyCap defaults to 0).
    final candidates = <({EngagementNudgeModel nudge, String message})>[];
    final overwork = _overworkCandidate(todayMinutes, dailyCap);
    if (overwork != null) candidates.add(overwork);
    final lateNight = await _lateNightCandidate();
    if (lateNight != null) candidates.add(lateNight);
    final revision = await _revisionCandidate();
    if (revision != null) candidates.add(revision);
    final streakOrInactivity = await _streakOrInactivityCandidate();
    if (streakOrInactivity != null) candidates.add(streakOrInactivity);
    if (candidates.isEmpty) return messages;

    // Drop candidates whose category the user disabled (#2800) before
    // ordering/budgeting, so a disabled category never delivers and
    // never spends a daily-budget slot.
    final enabledCandidates = <({EngagementNudgeModel nudge, String message})>[];
    for (final candidate in candidates) {
      if (isNudgeTypeEnabled != null &&
          !isNudgeTypeEnabled(candidate.nudge.nudgeType)) {
        _logger.d(
          'Skipping wellbeing nudge ${candidate.nudge.id}: category '
          '${candidate.nudge.nudgeType} disabled by user preferences',
        );
        continue;
      }
      enabledCandidates.add(candidate);
    }
    if (enabledCandidates.isEmpty) return messages;

    // Stable severity-descending sort (Dart's sort is not stable, so
    // break ties by collection order).
    final order = List<int>.generate(enabledCandidates.length, (i) => i)
      ..sort((a, b) {
        final bySeverity = _severityRank(enabledCandidates[b].nudge.severity)
            .compareTo(_severityRank(enabledCandidates[a].nudge.severity));
        return bySeverity != 0 ? bySeverity : a.compareTo(b);
      });

    final todayNudgesResult = await _nudgeRepo.getTodayCount(_studentId);
    if (todayNudgesResult.isFailure) {
      // Fail closed (#1347): a failed count read is not an empty day.
      // Treating it as zero would lift the daily cap and let a storage
      // error create up to maxPerStudentPerDay nudges.
      _logger.w(
        'Failed to read today\'s nudge count; skipping nudge generation',
        todayNudgesResult.error,
      );
      return messages;
    }
    final todayNudges = todayNudgesResult.data ?? 0;
    final remaining =
        EngagementNudgeRepository.maxPerStudentPerDay - todayNudges;
    if (remaining <= 0) return messages;

    // Walk the FULL ordered list and stop after [remaining] successes
    // (#2802): slicing with `take(remaining)` would waste the last
    // budget slot when a sliced candidate is rejected as a duplicate
    // (nothing persisted, yet later candidates never tried). The
    // repository re-enforces the cap at write time, so trying further
    // candidates after a rejection is safe.
    var successes = 0;
    for (final index in order) {
      if (successes >= remaining) break;
      final candidate = enabledCandidates[index];
      final createResult = await _nudgeRepo.create(candidate.nudge);
      if (createResult.isFailure) {
        _logger.w(
          'Failed to persist wellbeing nudge ${candidate.nudge.id}',
          createResult.error,
        );
        continue;
      }
      successes++;
      messages.add(candidate.message);
    }
    return messages;
  }

  ({EngagementNudgeModel nudge, String message})? _overworkCandidate(
    int todayMinutes,
    int dailyCap,
  ) {
    if (dailyCap <= 0 || todayMinutes <= dailyCap) return null;
    final msg = lookupAppLocalizations(Locale(_localeName)).nudgeOverworkMinutes(todayMinutes, dailyCap);
    return (
      nudge: EngagementNudgeModel(
        // Deterministic per-day id (#1865): re-running the check later
        // the same day targets the same record instead of minting a new
        // millisecond id every chat turn.
        id: 'overwork_${_dayKey(DateTime.now())}_$_studentId',
        studentId: _studentId,
        nudgeType: NudgeType.overwork.name,
        message: msg,
        severity: NudgeSeverity.medium.name,
      ),
      message: msg,
    );
  }

  Future<({EngagementNudgeModel nudge, String message})?> _lateNightCandidate() async {
    final now = DateTime.now();
    final todayResult = await _sessionRepository.getByDate(_studentId, now);
    if (!todayResult.isSuccess) return null;
    // Last night's late sessions belong to yesterday's calendar date, so
    // a morning automatic check would never see them if only today's
    // sessions were evaluated. Include yesterday as well: a session is
    // "yesterday" for exactly one day, so the nudge fires once on the
    // morning after. Dedupe by id so a date-agnostic repository (or a
    // session exactly on the day bound) is never counted twice.
    var sessions = todayResult.data!;
    final yesterdayResult = await _sessionRepository.getByDate(
      _studentId,
      now.subtract(const Duration(days: 1)),
    );
    if (yesterdayResult.isSuccess) {
      sessions = [...sessions, ...yesterdayResult.data!];
    }
    final seenIds = <String>{};
    // Only sessions that actually happened count: a lesson merely booked
    // for later tonight (planned, no recorded duration) or a cancelled one
    // must not trigger a "you studied late" warning before — or without —
    // it happening. Uses the canonical predicate from SessionRepository
    // (shared with the mentor context builder and the study-time folds).
    final lateNight = sessions
        .where((s) =>
            s.startTime.hour >= lateNightHour &&
            SessionRepository.sessionActuallyHappened(s) &&
            seenIds.add(s.id))
        .toList();
    if (lateNight.isEmpty) return null;
    final msg = lookupAppLocalizations(Locale(_localeName)).nudgeLateNight(lateNight.length);
    return (
      nudge: EngagementNudgeModel(
        id: 'wellbeing_${_dayKey(DateTime.now())}_$_studentId',
        studentId: _studentId,
        nudgeType: NudgeType.overwork.name,
        message: msg,
        severity: NudgeSeverity.low.name,
      ),
      message: msg,
    );
  }

  Future<({EngagementNudgeModel nudge, String message})?> _revisionCandidate() async {
    final weakResult = await _masteryService.getAtRiskQuestions(_studentId);
    if (!weakResult.isSuccess || weakResult.data!.isEmpty) return null;
    final atRiskCount = weakResult.data!.length;
    if (atRiskCount < 3) return null;
    final msg = lookupAppLocalizations(Locale(_localeName)).nudgeRevisionNeeded(atRiskCount);
    return (
      nudge: EngagementNudgeModel(
        id: 'revision_${_dayKey(DateTime.now())}_$_studentId',
        studentId: _studentId,
        nudgeType: NudgeType.revision.name,
        message: msg,
        severity: NudgeSeverity.low.name,
      ),
      message: msg,
    );
  }

  Future<({EngagementNudgeModel nudge, String message})?> _streakOrInactivityCandidate() async {
    final streakResult = await _getConsecutiveStudyDays();
    final consecutiveDays = streakResult.data;
    if (consecutiveDays == null) {
      // Unknown streak: skip both the milestone nudge and the
      // inactivity fallback rather than treating the failure as a
      // 0-day streak (architect-marker: failure-as-empty).
      _logger.w(
        'Streak unavailable; skipping streak/inactivity nudge',
        streakResult.error,
      );
      return null;
    }
    if (_streakMilestones.contains(consecutiveDays)) {
      final msg = lookupAppLocalizations(Locale(_localeName)).nudgeStreakDays(consecutiveDays);
      return (
        nudge: EngagementNudgeModel(
          id: 'streak_${_dayKey(DateTime.now())}_$_studentId',
          studentId: _studentId,
          nudgeType: NudgeType.planAdjustment.name,
          message: msg,
          severity: NudgeSeverity.low.name,
          dayCount: consecutiveDays,
        ),
        message: msg,
      );
    }
    if (consecutiveDays > 0) return null;
    final allResult = await _sessionRepository.getAll();
    if (!allResult.isSuccess) return null;
    final lastStudy = allResult.data!.where((s) => s.completed).fold<DateTime?>(
      null, (prev, s) {
        if (prev == null || s.startTime.isAfter(prev)) return s.startTime;
        return prev;
      });
    if (lastStudy == null || DateTime.now().difference(lastStudy).inHours < 48) return null;
    final l10nCtx = lookupAppLocalizations(Locale(_localeName));
    final hoursSince = DateTime.now().difference(lastStudy).inHours;
    final daysSince = hoursSince ~/ 24;
    String msg;
    String nudgeType;
    String severity;
    if (daysSince >= 30) {
      msg = l10nCtx.nudgeInactive30d(daysSince);
      nudgeType = NudgeType.overwork.name;
      severity = NudgeSeverity.high.name;
    } else if (daysSince >= 14) {
      msg = l10nCtx.nudgeInactive14d(daysSince);
      nudgeType = NudgeType.overwork.name;
      severity = NudgeSeverity.high.name;
    } else if (daysSince >= 7) {
      msg = l10nCtx.nudgeInactive7d(daysSince);
      nudgeType = NudgeType.planAdjustment.name;
      severity = NudgeSeverity.medium.name;
    } else {
      msg = l10nCtx.nudgeInactive48h;
      nudgeType = NudgeType.planAdjustment.name;
      severity = NudgeSeverity.medium.name;
    }
    return (
      nudge: EngagementNudgeModel(
        id: 'inactive_${_dayKey(DateTime.now())}_$_studentId',
        studentId: _studentId,
        nudgeType: nudgeType,
        message: msg,
        severity: severity,
        dayCount: daysSince,
      ),
      message: msg,
    );
  }



  Future<int> _getTodayStudyMinutes() async {
    final result = await _sessionRepository.getTodayDurationMs(_studentId);
    return result.isSuccess ? (result.data! ~/ msPerMinute) : 0;
  }

  Future<Result<int>> _getConsecutiveStudyDays() async {
    return _sessionRepository.getConsecutiveStudyDays();
  }
}
