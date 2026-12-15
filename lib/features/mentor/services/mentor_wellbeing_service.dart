import 'package:flutter/material.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class MentorWellbeingService {
  static final Logger _logger = const Logger('MentorWellbeingService');
  static const int _maxNudgesPerDay = 5;

  final SessionRepository _sessionRepository;
  final EngagementNudgeRepository _nudgeRepo;
  final MasteryGraphService _masteryService;
  final String _localeName;
  final String _studentId;
  final Clock _clock;

  MentorWellbeingService({
    required SessionRepository sessionRepository,
    required EngagementNudgeRepository nudgeRepo,
    required MasteryGraphService masteryService,
    required String localeName,
    required String studentId,
    Clock? clock,
  })  : _sessionRepository = sessionRepository,
        _nudgeRepo = nudgeRepo,
        _masteryService = masteryService,
        _localeName = localeName,
        _studentId = studentId,
        _clock = clock ?? SystemClock();

  Future<Result<List<String>>> checkWellbeingAndGenerateNudges() async {
    return Result.capture(() => _checkWellbeingInner(), context: 'checkWellbeingAndGenerateNudges');
  }

  Future<List<String>> _checkWellbeingInner() async {
    final messages = <String>[];
    final todayMinutes = await _getTodayStudyMinutes();
    final dailyCap = SettingsService.getDailyCapMinutes();

    // The per-day nudge throttle must run for every configuration: only
    // _checkOverwork compares study minutes against the cap, while the
    // _maxNudgesPerDay limit is a global safety net (dailyCap defaults to 0).
    final todayNudgesResult = await _nudgeRepo.getTodayCount(_studentId);
    final todayNudges = todayNudgesResult.data ?? 0;
    if (todayNudges >= _maxNudgesPerDay) return messages;

    // Capture `now` once per check so every sub-check agrees on the
    // current instant (and tests can pin it via the injected Clock).
    final now = _clock.now();
    await _checkOverwork(todayMinutes, dailyCap, messages, now);
    await _checkLateNight(messages, now);
    await _checkRevisionNeeded(messages, now);
    await _checkStreak(messages, now);
    return messages;
  }

  Future<void> _checkOverwork(int todayMinutes, int dailyCap, List<String> messages, DateTime now) async {
    if (dailyCap <= 0 || todayMinutes <= dailyCap) return;
    final msg = lookupAppLocalizations(Locale(_localeName)).nudgeOverworkMinutes(todayMinutes, dailyCap);
    final createResult = await _nudgeRepo.create(EngagementNudgeModel(
      id: 'overwork_${now.millisecondsSinceEpoch}_$_studentId',
      studentId: _studentId,
      nudgeType: NudgeType.overwork.name,
      message: msg,
      severity: NudgeSeverity.medium.name,
    ));
    if (createResult.isFailure) {
      _logger.w('Failed to persist overwork wellbeing nudge', createResult.error);
      return;
    }
    messages.add(msg);
  }

  Future<void> _checkLateNight(List<String> messages, DateTime now) async {
    final todayResult = await _sessionRepository.getByDate(now);
    if (!todayResult.isSuccess) return;
    // Last night's late sessions belong to yesterday's calendar date, so
    // a morning automatic check would never see them if only today's
    // sessions were evaluated. Include yesterday as well: a session is
    // "yesterday" for exactly one day, so the nudge fires once on the
    // morning after. Dedupe by id so a date-agnostic repository (or a
    // session exactly on the day bound) is never counted twice.
    var sessions = todayResult.data!;
    // Calendar-day arithmetic, not 24 elapsed hours: on a DST
    // spring-forward day `now.subtract(Duration(days: 1))` lands on the
    // previous-previous local date, so last night would be missed.
    final yesterdayResult = await _sessionRepository.getByDate(
      addCalendarDays(now, -1),
    );
    if (yesterdayResult.isSuccess) {
      sessions = [...sessions, ...yesterdayResult.data!];
    }
    final seenIds = <String>{};
    // Only sessions that actually happened count: a lesson merely booked
    // for later tonight (planned, no recorded duration) or a cancelled one
    // must not trigger a "you studied late" warning before — or without —
    // it happening. Same predicate as
    // `SessionRepository.getConsecutiveStudyDays`.
    final lateNight = sessions
        .where((s) =>
            isLateNight(s.startTime) &&
            (s.completed ||
                s.status == SessionStatus.completed ||
                s.actualDurationMs > 0) &&
            seenIds.add(s.id))
        .toList();
    if (lateNight.isEmpty) return;
    final msg = lookupAppLocalizations(Locale(_localeName)).nudgeLateNight(lateNight.length);
    final createResult = await _nudgeRepo.create(EngagementNudgeModel(
      id: 'wellbeing_${now.millisecondsSinceEpoch}_$_studentId',
      studentId: _studentId,
      nudgeType: NudgeType.overwork.name,
      message: msg,
      severity: NudgeSeverity.low.name,
    ));
    if (createResult.isFailure) {
      _logger.w('Failed to persist late-night wellbeing nudge', createResult.error);
      return;
    }
    messages.add(msg);
  }

  Future<void> _checkRevisionNeeded(List<String> messages, DateTime now) async {
    final weakResult = await _masteryService.getAtRiskQuestions(_studentId);
    if (!weakResult.isSuccess || weakResult.data!.isEmpty) return;
    final atRiskCount = weakResult.data!.length;
    if (atRiskCount < 3) return;
    final msg = lookupAppLocalizations(Locale(_localeName)).nudgeRevisionNeeded(atRiskCount);
    final createResult = await _nudgeRepo.create(EngagementNudgeModel(
      id: 'revision_${now.millisecondsSinceEpoch}_$_studentId',
      studentId: _studentId,
      nudgeType: NudgeType.revision.name,
      message: msg,
      severity: NudgeSeverity.low.name,
    ));
    if (createResult.isFailure) {
      _logger.w('Failed to persist revision-needed wellbeing nudge', createResult.error);
      return;
    }
    messages.add(msg);
  }

  Future<void> _checkStreak(List<String> messages, DateTime now) async {
    final consecutiveDays = (await _getConsecutiveStudyDays()).data ?? 0;
    if (consecutiveDays >= 7) {
      final msg = lookupAppLocalizations(Locale(_localeName)).nudgeStreakDays(consecutiveDays);
      final createResult = await _nudgeRepo.create(EngagementNudgeModel(
        id: 'streak_${now.millisecondsSinceEpoch}_$_studentId',
        studentId: _studentId,
        nudgeType: NudgeType.planAdjustment.name,
        message: msg,
        severity: NudgeSeverity.low.name,
      ));
      if (createResult.isFailure) {
        _logger.w('Failed to persist streak wellbeing nudge', createResult.error);
        return;
      }
      messages.add(msg);
      return;
    }
    if (consecutiveDays > 0) return;
    final allResult = await _sessionRepository.getAll();
    if (!allResult.isSuccess) return;
    // Same 'studied' predicate as getConsecutiveStudyDays: practice-only
    // sessions (actualDurationMs > 0, completed == false) count as study,
    // and sessions starting in the future are ignored.
    final lastStudy = allResult.data!
        .where((s) =>
            (s.completed || s.actualDurationMs > 0) &&
            !s.startTime.isAfter(now))
        .fold<DateTime?>(
      null, (prev, s) {
        if (prev == null || s.startTime.isAfter(prev)) return s.startTime;
        return prev;
      });
    if (lastStudy == null || now.difference(lastStudy).inHours < 48) return;
    final l10nCtx = lookupAppLocalizations(Locale(_localeName));
    final hoursSince = now.difference(lastStudy).inHours;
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
    final createResult = await _nudgeRepo.create(EngagementNudgeModel(
      id: 'inactive_${now.millisecondsSinceEpoch}_$_studentId',
      studentId: _studentId,
      nudgeType: nudgeType,
      message: msg,
      severity: severity,
    ));
    if (createResult.isFailure) {
      _logger.w('Failed to persist inactivity wellbeing nudge', createResult.error);
      return;
    }
    messages.add(msg);
  }



  Future<int> _getTodayStudyMinutes() async {
    final result = await _sessionRepository.getTodayDurationMs();
    return result.isSuccess ? (result.data! ~/ msPerMinute) : 0;
  }

  Future<Result<int>> _getConsecutiveStudyDays() async {
    return _sessionRepository.getConsecutiveStudyDays();
  }
}
