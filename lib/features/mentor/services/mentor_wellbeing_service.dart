import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/study_streak.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart' show addCalendarDays;
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// A generated wellbeing nudge together with the id it was persisted under
/// ([EngagementNudgeModel.id]).
///
/// The id is the entity's stable identity: UI list items key by it instead of
/// minting a wall-clock id per render (#1942). It is deterministic per day
/// and nudge cause, so re-running the check the same day yields the same id
/// and callers can de-duplicate instead of stacking duplicate list keys.
typedef WellbeingNudgeMessage = ({String id, String message});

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

  /// Loads the active plan's rest days for the streak nudge (#3958).
  /// Optional: null keeps the plain walk, and a failed read is logged
  /// and falls back to no rest days - never to a zeroed streak.
  final Future<Result<Set<DateTime>>> Function()? _restDaysLoader;
  final Clock _clock;

  MentorWellbeingService({
    required SessionRepository sessionRepository,
    required EngagementNudgeRepository nudgeRepo,
    required MasteryGraphService masteryService,
    required String localeName,
    required String studentId,
    Future<Result<Set<DateTime>>> Function()? restDaysLoader,
    Clock? clock,
  })  : _sessionRepository = sessionRepository,
        _nudgeRepo = nudgeRepo,
        _masteryService = masteryService,
        _localeName = localeName,
        _studentId = studentId,
        _restDaysLoader = restDaysLoader,
        _clock = clock ?? SystemClock();

  /// [isNudgeEnabled] optionally decides whether a nudge may be delivered
  /// (#2800). It receives the whole record so the gate can decide by cause
  /// (`overwork_` vs `wellbeing_`/`inactive_`, which share a type) - the
  /// canonical gate is `SettingsBox.allowsNudge`. Disabled candidates are
  /// dropped before any write, so they neither deliver a message nor
  /// consume budget. A null predicate keeps the legacy behaviour (every
  /// category allowed).
  Future<Result<List<WellbeingNudgeMessage>>> checkWellbeingAndGenerateNudges({
    bool Function(EngagementNudgeModel nudge)? isNudgeEnabled,
  }) async {
    return Result.capture(
      () => _checkWellbeingInner(isNudgeEnabled: isNudgeEnabled),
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

  Future<List<WellbeingNudgeMessage>> _checkWellbeingInner({
    bool Function(EngagementNudgeModel nudge)? isNudgeEnabled,
  }) async {
    final messages = <WellbeingNudgeMessage>[];
    // null means "could not read" (already logged): the overwork check is
    // skipped instead of comparing against a fabricated 0 minutes, so a
    // read failure never masquerades as "the student studied nothing"
    // (issue #1940).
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
    final overwork = todayMinutes == null
        ? null
        : _overworkCandidate(todayMinutes, dailyCap);
    if (overwork != null) candidates.add(overwork);
    final lateNight = await _lateNightCandidate();
    if (lateNight != null) candidates.add(lateNight);
    final revision = await _revisionCandidate();
    if (revision != null) candidates.add(revision);
    final streakOrInactivity = await _streakOrInactivityCandidate();
    if (streakOrInactivity != null) candidates.add(streakOrInactivity);
    if (candidates.isEmpty) return messages;

    // Drop candidates the user disabled (#2800) before ordering/writing,
    // so a disabled category never delivers and never spends budget.
    final enabledCandidates = <({EngagementNudgeModel nudge, String message})>[];
    for (final candidate in candidates) {
      if (isNudgeEnabled != null && !isNudgeEnabled(candidate.nudge)) {
        _logger.d(
          'Skipping wellbeing nudge ${candidate.nudge.id}: disabled by '
          'user preferences',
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

    // Walk the FULL ordered list (#2802): slicing with a pre-computed
    // remaining budget wasted the last slot when the next candidate was
    // rejected as a duplicate (nothing persisted, yet later candidates
    // were never tried). The repository is the single budget authority -
    // it enforces the shared cap, the overwork reserved slot and dedupe -
    // so this loop only decides priority order and reports what persisted.
    for (final index in order) {
      final candidate = enabledCandidates[index];
      final createResult = await _nudgeRepo.create(candidate.nudge);
      if (createResult.isFailure) {
        _logger.w(
          'Failed to persist wellbeing nudge ${candidate.nudge.id}',
          createResult.error,
        );
        continue;
      }
      messages.add((id: candidate.nudge.id, message: candidate.message));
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
        id: 'overwork_${_dayKey(_clock.now())}_$_studentId',
        studentId: _studentId,
        nudgeType: NudgeType.overwork.name,
        message: msg,
        severity: NudgeSeverity.medium.name,
      ),
      message: msg,
    );
  }

  Future<({EngagementNudgeModel nudge, String message})?> _lateNightCandidate() async {
    final now = _clock.now();
    final todayResult = await _sessionRepository.getByDate(_studentId, now);
    if (!todayResult.isSuccess) {
      _logger.w(
        'Failed to read today\'s sessions; skipping the late-night check',
        todayResult.error,
      );
      return null;
    }
    // Last night's late sessions belong to yesterday's calendar date, so
    // a morning automatic check would never see them if only today's
    // sessions were evaluated. Include yesterday as well: a session is
    // "yesterday" for exactly one day, so the nudge fires once on the
    // morning after. Dedupe by id so a date-agnostic repository (or a
    // session exactly on the day bound) is never counted twice.
    var sessions = todayResult.data!;
    final yesterdayResult = await _sessionRepository.getByDate(
      _studentId,
      // A calendar day back, not 24 hours: around a clock change those are
      // different days (#1588).
      addCalendarDays(now, -1),
    );
    if (!yesterdayResult.isSuccess) {
      // Skipping only yesterday would silently under-count last night's
      // sessions, so skip the whole check rather than warn from half the
      // data (issue #1940).
      _logger.w(
        'Failed to read yesterday\'s sessions; skipping the late-night check',
        yesterdayResult.error,
      );
      return null;
    }
    // Of yesterday only the evening belongs to last night; its own small hours
    // were the night before and had their nudge that day.
    sessions = [
      ...sessions,
      ...yesterdayResult.data!.where((s) => s.startTime.hour >= lateNightHour),
    ];
    final seenIds = <String>{};
    // Only sessions that actually happened count: a lesson merely booked
    // for later tonight (planned, no recorded duration) or a cancelled one
    // must not trigger a "you studied late" warning before — or without —
    // it happening. Uses the canonical predicate from SessionRepository
    // (shared with the mentor context builder and the study-time folds).
    final lateNight = sessions
        .where((s) =>
            isLateNight(s.startTime) &&
            SessionRepository.sessionActuallyHappened(s) &&
            seenIds.add(s.id))
        .toList();
    if (lateNight.isEmpty) return null;
    final msg = lookupAppLocalizations(Locale(_localeName)).nudgeLateNight(lateNight.length);
    // Late-night study stays typed overwork (#1799): it is an
    // excess-hours signal like the daily-cap check above, unlike
    // inactivity, which is planAdjustment at every severity.
    return (
      nudge: EngagementNudgeModel(
        id: 'wellbeing_${_dayKey(_clock.now())}_$_studentId',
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
        id: 'revision_${_dayKey(_clock.now())}_$_studentId',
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
          id: 'streak_${_dayKey(_clock.now())}_$_studentId',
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
    final allResult = await _sessionRepository.getByStudent(_studentId);
    if (!allResult.isSuccess) {
      _logger.w(
        'Failed to read the sessions; skipping the inactivity check',
        allResult.error,
      );
      return null;
    }
    // The same rule as the streak above: real study by this student, however it
    // was recorded, and nothing that lies ahead (#1245, #4222).
    final now = _clock.now();
    final lastStudy = allResult.data!
        .where((s) =>
            sessionQualifiesForStudyStreak(s) && !s.startTime.isAfter(now))
        .fold<DateTime?>(null, (prev, s) {
        if (prev == null || s.startTime.isAfter(prev)) return s.startTime;
        return prev;
      });
    if (lastStudy == null || now.difference(lastStudy).inHours < 48) return null;
    final l10nCtx = lookupAppLocalizations(Locale(_localeName));
    final hoursSince = now.difference(lastStudy).inHours;
    final daysSince = hoursSince ~/ 24;
    String msg;
    String nudgeType;
    String severity;
    // The whole inactivity family is planAdjustment (#1799): severity
    // escalates with days inactive, but the type must not flip to
    // overwork — that would let the overwork toggle silence
    // re-engagement nudges and pollute overwork analytics.
    if (daysSince >= 30) {
      msg = l10nCtx.nudgeInactive30d(daysSince);
      nudgeType = NudgeType.planAdjustment.name;
      severity = NudgeSeverity.high.name;
    } else if (daysSince >= 14) {
      msg = l10nCtx.nudgeInactive14d(daysSince);
      nudgeType = NudgeType.planAdjustment.name;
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
        id: 'inactive_${_dayKey(_clock.now())}_$_studentId',
        studentId: _studentId,
        nudgeType: nudgeType,
        message: msg,
        severity: severity,
        dayCount: daysSince,
      ),
      message: msg,
    );
  }



  /// Today's studied minutes, or null when the session read failed (the
  /// failure is logged here). Callers must skip the affected check instead
  /// of treating null as 0 minutes studied (issue #1940).
  Future<int?> _getTodayStudyMinutes() async {
    final result = await _sessionRepository.getTodayDurationMs(_studentId);
    if (result.isFailure) {
      _logger.w(
        'Failed to read today\'s study duration; skipping the overwork check',
        result.error,
      );
      return null;
    }
    return result.data! ~/ msPerMinute;
  }

  Future<Result<int>> _getConsecutiveStudyDays() async {
    var restDays = const <DateTime>{};
    final loader = _restDaysLoader;
    if (loader != null) {
      final restResult = await loader();
      if (restResult.isSuccess) {
        restDays = restResult.data ?? const <DateTime>{};
      } else {
        _logger.w(
          'Failed to load rest days for streak nudge; using none',
          restResult.error,
        );
      }
    }
    return _sessionRepository.getStudentStudyStreak(
      _studentId,
      restDays: restDays,
    );
  }
}
