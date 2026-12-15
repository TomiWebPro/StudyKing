import 'package:flutter/material.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/core/utils/study_utils.dart';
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

    await _checkOverwork(todayMinutes, dailyCap, messages);
    await _checkLateNight(messages);
    await _checkRevisionNeeded(messages);
    await _checkStreak(messages);
    return messages;
  }

  Future<void> _checkOverwork(int todayMinutes, int dailyCap, List<String> messages) async {
    if (dailyCap <= 0 || todayMinutes <= dailyCap) return;
    final msg = lookupAppLocalizations(Locale(_localeName)).nudgeOverworkMinutes(todayMinutes, dailyCap);
    final createResult = await _nudgeRepo.create(EngagementNudgeModel(
      id: 'overwork_${DateTime.now().millisecondsSinceEpoch}_$_studentId',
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

  Future<void> _checkLateNight(List<String> messages) async {
    final now = DateTime.now();
    final todayResult = await _sessionRepository.getByDate(now);
    if (!todayResult.isSuccess) return;
    // Last night's late sessions belong to yesterday's calendar date, so
    // a morning automatic check would never see them if only today's
    // sessions were evaluated. Include yesterday as well: a session is
    // "yesterday" for exactly one day, so the nudge fires once on the
    // morning after. Dedupe by id so a date-agnostic repository (or a
    // session exactly on the day bound) is never counted twice.
    var sessions = todayResult.data!;
    final yesterdayResult = await _sessionRepository.getByDate(
      now.subtract(const Duration(days: 1)),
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
            s.startTime.hour >= lateNightHour &&
            (s.completed ||
                s.status == SessionStatus.completed ||
                s.actualDurationMs > 0) &&
            seenIds.add(s.id))
        .toList();
    if (lateNight.isEmpty) return;
    final msg = lookupAppLocalizations(Locale(_localeName)).nudgeLateNight(lateNight.length);
    // Late-night study is intentionally typed overwork (#1799): it is
    // an excess-hours signal like the daily-cap check above, unlike
    // inactivity, which is planAdjustment at every severity.
    final createResult = await _nudgeRepo.create(EngagementNudgeModel(
      id: 'wellbeing_${DateTime.now().millisecondsSinceEpoch}_$_studentId',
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

  Future<void> _checkRevisionNeeded(List<String> messages) async {
    final weakResult = await _masteryService.getAtRiskQuestions(_studentId);
    if (!weakResult.isSuccess || weakResult.data!.isEmpty) return;
    final atRiskCount = weakResult.data!.length;
    if (atRiskCount < 3) return;
    final msg = lookupAppLocalizations(Locale(_localeName)).nudgeRevisionNeeded(atRiskCount);
    final createResult = await _nudgeRepo.create(EngagementNudgeModel(
      id: 'revision_${DateTime.now().millisecondsSinceEpoch}_$_studentId',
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

  Future<void> _checkStreak(List<String> messages) async {
    final consecutiveDays = (await _getConsecutiveStudyDays()).data ?? 0;
    if (consecutiveDays >= 7) {
      final msg = lookupAppLocalizations(Locale(_localeName)).nudgeStreakDays(consecutiveDays);
      final createResult = await _nudgeRepo.create(EngagementNudgeModel(
        id: 'streak_${DateTime.now().millisecondsSinceEpoch}_$_studentId',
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
    final lastStudy = allResult.data!.where((s) => s.completed).fold<DateTime?>(
      null, (prev, s) {
        if (prev == null || s.startTime.isAfter(prev)) return s.startTime;
        return prev;
      });
    if (lastStudy == null || DateTime.now().difference(lastStudy).inHours < 48) return;
    final l10nCtx = lookupAppLocalizations(Locale(_localeName));
    final hoursSince = DateTime.now().difference(lastStudy).inHours;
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
    final createResult = await _nudgeRepo.create(EngagementNudgeModel(
      id: 'inactive_${DateTime.now().millisecondsSinceEpoch}_$_studentId',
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
