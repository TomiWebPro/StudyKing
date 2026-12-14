import 'dart:async';

import 'package:intl/intl.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Streak-at-risk snapshot: the current consecutive-day streak, whether the
/// student already studied today, and whether the streak needs a nudge.
class StreakRisk {
  final int consecutiveDays;
  final bool studiedToday;
  final bool atRisk;

  const StreakRisk({
    required this.consecutiveDays,
    required this.studiedToday,
    required this.atRisk,
  });
}

/// Aggregate proactive-trigger snapshot. Pure evaluation — no chat, no UI —
/// so the scheduler can run it from a timer or app-start hook.
class ProactiveTriggerSummary {
  final int consecutiveDays;
  final bool studiedToday;
  final bool streakAtRisk;
  final int dueReviewCount;
  final bool revisionDue;
  final List<Session> imminentLessons;

  const ProactiveTriggerSummary({
    required this.consecutiveDays,
    required this.studiedToday,
    required this.streakAtRisk,
    required this.dueReviewCount,
    required this.revisionDue,
    required this.imminentLessons,
  });

  bool get preLessonDue => imminentLessons.isNotEmpty;
  bool get hasAnyTrigger => streakAtRisk || revisionDue || preLessonDue;
}

/// Evaluates proactive engagement triggers without opening chat.
///
/// Sources (wired explicitly, never inferred from chat context):
/// - streak-at-risk from [SessionRepository] (consecutive days + today),
/// - due-review counts from [SpacedRepetitionService],
/// - upcoming lessons from [PlannerService] (pre-lesson window).
///
/// All public methods return [Result] per repo conventions. Calendar
/// arithmetic uses [addCalendarDays]/[DateTimeX] from `time_utils` so a
/// 23h/25h DST day cannot shift the window the way elapsed-time
/// `difference()`/`add(Duration(days:))` does.
class ProactiveEngagementTriggers {
  static final Logger _logger = const Logger('ProactiveEngagementTriggers');

  final SessionRepository _sessionRepository;
  final SpacedRepetitionService _spacedRepetitionService;
  final PlannerService _plannerService;
  final Clock _clock;
  AppLocalizations _l10n;

  ProactiveEngagementTriggers({
    required SessionRepository sessionRepository,
    required SpacedRepetitionService spacedRepetitionService,
    required PlannerService plannerService,
    required AppLocalizations l10n,
    Clock? clock,
  })  : _sessionRepository = sessionRepository,
        _spacedRepetitionService = spacedRepetitionService,
        _plannerService = plannerService,
        _l10n = l10n,
        _clock = clock ?? SystemClock();

  Future<Result<void>> updateLocalization(AppLocalizations l10n) async {
    _l10n = l10n;
    return Result.success(null);
  }

  /// Streak-at-risk: a non-zero consecutive-day streak with no study today.
  ///
  /// `consecutiveDays` comes from `SessionRepository.getConsecutiveStudyDays`
  /// (already DST-safe calendar stepping) and "studied today" from
  /// `getByDate(clock.now())` (calendar-day bounds, not a 24h span).
  Future<Result<StreakRisk>> checkStreakAtRisk() async {
    try {
      final consecutiveResult =
          await _sessionRepository.getConsecutiveStudyDays();
      if (consecutiveResult.isFailure) {
        _logger.w(
          'Failed to load consecutive study days for streak check',
          consecutiveResult.error,
        );
        return Result.failure(consecutiveResult.error);
      }
      final consecutiveDays = consecutiveResult.data ?? 0;

      final todayResult =
          await _sessionRepository.getByDate(_clock.now());
      if (todayResult.isFailure) {
        _logger.w(
          'Failed to load today sessions for streak check',
          todayResult.error,
        );
        return Result.failure(todayResult.error);
      }
      final studiedToday = (todayResult.data ?? []).any(
        (s) => s.completed || s.actualDurationMs > 0,
      );

      return Result.success(StreakRisk(
        consecutiveDays: consecutiveDays,
        studiedToday: studiedToday,
        atRisk: consecutiveDays > 0 && !studiedToday,
      ));
    } catch (e) {
      _logger.w('checkStreakAtRisk failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Number of spaced-repetition questions currently due for review.
  Future<Result<int>> getDueReviewCount({DateTime? asOf}) async {
    try {
      final dueResult = await _spacedRepetitionService.getQuestionsDueForReview(
        asOf: asOf ?? _clock.now(),
      );
      if (dueResult.isFailure) {
        _logger.w(
          'Failed to load due-review questions',
          dueResult.error,
        );
        return Result.failure(dueResult.error);
      }
      return Result.success((dueResult.data ?? []).length);
    } catch (e) {
      _logger.w('getDueReviewCount failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Lessons starting in `(now, now + windowDays calendar days]`.
  ///
  /// The window end uses [addCalendarDays] (wall-clock) so the pre-lesson
  /// horizon names a stable calendar day across DST transitions. Completed
  /// lessons and lessons with an `endTime` are excluded; `reminderScheduled`
  /// lessons are included here so callers can decide (build skips them to
  /// avoid double-firing with the armed OS alarm).
  Future<Result<List<Session>>> getImminentLessons({
    int windowDays = 1,
    DateTime? asOf,
  }) async {
    try {
      final scheduledResult = await _plannerService.getScheduledLessons();
      if (scheduledResult.isFailure) {
        _logger.w(
          'Failed to load scheduled lessons for pre-lesson check',
          scheduledResult.error,
        );
        return Result.failure(scheduledResult.error);
      }
      final now = asOf ?? _clock.now();
      final windowEnd = addCalendarDays(now, windowDays);
      final lessons = (scheduledResult.data ?? []).where((s) {
        if (s.completed || s.endTime != null) return false;
        if (!s.startTime.isAfter(now)) return false;
        return !s.startTime.isAfter(windowEnd);
      }).toList()
        ..sort((a, b) => a.startTime.compareTo(b.startTime));
      return Result.success(lessons);
    } catch (e) {
      _logger.w('getImminentLessons failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Evaluates all three triggers in one pass. Degrades to safe defaults
  /// when a single source fails so one broken repo cannot silence the
  /// other two triggers.
  Future<Result<ProactiveTriggerSummary>> evaluateAll({
    int preLessonWindowDays = 1,
    DateTime? asOf,
  }) async {
    try {
      final now = asOf ?? _clock.now();

      var consecutiveDays = 0;
      var studiedToday = false;
      var streakAtRisk = false;
      final streakResult = await checkStreakAtRisk();
      if (streakResult.isSuccess) {
        consecutiveDays = streakResult.data!.consecutiveDays;
        studiedToday = streakResult.data!.studiedToday;
        streakAtRisk = streakResult.data!.atRisk;
      }

      var dueReviewCount = 0;
      final dueResult = await getDueReviewCount(asOf: now);
      if (dueResult.isSuccess) {
        dueReviewCount = dueResult.data ?? 0;
      }

      var imminentLessons = <Session>[];
      final lessonsResult = await getImminentLessons(
        windowDays: preLessonWindowDays,
        asOf: now,
      );
      if (lessonsResult.isSuccess) {
        imminentLessons = lessonsResult.data ?? [];
      }

      return Result.success(ProactiveTriggerSummary(
        consecutiveDays: consecutiveDays,
        studiedToday: studiedToday,
        streakAtRisk: streakAtRisk,
        dueReviewCount: dueReviewCount,
        revisionDue: dueReviewCount > 0,
        imminentLessons: imminentLessons,
      ));
    } catch (e) {
      _logger.w('evaluateAll failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Builds persistable nudges for every firing trigger.
  ///
  /// - streak-at-risk → `planAdjustment` (uses `mentorContextStreakAtRisk`),
  /// - revision-due → `revision` (uses `nudgeRevisionNeeded`),
  /// - pre-lesson → `lessonReminder` per imminent lesson without an armed
  ///   OS alarm (uses `notificationUpcomingLessonBody`).
  Future<Result<List<EngagementNudgeModel>>> buildTriggerNudges(
    String studentId, {
    int preLessonWindowDays = 1,
    DateTime? asOf,
  }) async {
    try {
      final summaryResult = await evaluateAll(
        preLessonWindowDays: preLessonWindowDays,
        asOf: asOf,
      );
      if (summaryResult.isFailure) {
        return Result.failure(summaryResult.error);
      }
      final summary = summaryResult.data!;
      final now = asOf ?? _clock.now();
      final nudges = <EngagementNudgeModel>[];

      if (summary.streakAtRisk) {
        nudges.add(EngagementNudgeModel(
          id: 'proactive_streak_${now.millisecondsSinceEpoch}_$studentId',
          studentId: studentId,
          nudgeType: NudgeType.planAdjustment.name,
          message: _l10n.mentorContextStreakAtRisk(summary.consecutiveDays),
          severity: summary.consecutiveDays >= 7
              ? NudgeSeverity.high.name
              : NudgeSeverity.medium.name,
          sentAt: now,
        ));
      }

      if (summary.revisionDue) {
        nudges.add(EngagementNudgeModel(
          id: 'proactive_revision_${now.millisecondsSinceEpoch}_$studentId',
          studentId: studentId,
          nudgeType: NudgeType.revision.name,
          message: _l10n.nudgeRevisionNeeded(summary.dueReviewCount),
          severity: summary.dueReviewCount >= 10
              ? NudgeSeverity.high.name
              : (summary.dueReviewCount >= 3
                  ? NudgeSeverity.medium.name
                  : NudgeSeverity.low.name),
          sentAt: now,
        ));
      }

      for (final lesson in summary.imminentLessons) {
        // Lessons with an armed OS one-shot alarm already notify while the
        // app is backgrounded/terminated; persisting a second foreground
        // nudge would double-fire.
        if (lesson.reminderScheduled) continue;
        final title = lesson.tutorMetadata?.topicTitle ??
            lesson.topicId ??
            'Lesson';
        final timeStr =
            DateFormat.jm(_l10n.localeName).format(lesson.startTime);
        nudges.add(EngagementNudgeModel(
          id: 'proactive_prelesson_${lesson.id}_${now.millisecondsSinceEpoch}',
          studentId: studentId,
          nudgeType: NudgeType.lessonReminder.name,
          message: _l10n.notificationUpcomingLessonBody(title, timeStr),
          severity: NudgeSeverity.low.name,
          topicId: lesson.topicId,
          sentAt: now,
        ));
      }

      return Result.success(nudges);
    } catch (e) {
      _logger.w('buildTriggerNudges failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Scheduling hook: arms OS one-shot alarms for imminent lessons that do
  /// not have one yet, so pre-lesson nudges fire while the app is
  /// backgrounded or terminated — independent of any chat or screen open.
  ///
  /// Returns the number of newly armed reminders. Per-lesson failures are
  /// logged and skipped; the run still succeeds with the partial count.
  Future<Result<int>> armPreLessonReminders({
    NotificationService? notificationService,
    int windowDays = 1,
    DateTime? asOf,
  }) async {
    try {
      final lessonsResult = await getImminentLessons(
        windowDays: windowDays,
        asOf: asOf,
      );
      if (lessonsResult.isFailure) {
        return Result.failure(lessonsResult.error);
      }
      final lessons = lessonsResult.data ?? [];
      if (lessons.isEmpty) return Result.success(0);

      final service = notificationService ?? NotificationService();
      service.setAppLocalizations(_l10n);

      var armed = 0;
      for (final lesson in lessons) {
        if (lesson.reminderScheduled) continue;
        final title = lesson.tutorMetadata?.topicTitle ??
            lesson.topicId ??
            'Lesson';
        final scheduleResult = await service.scheduleLessonReminder(
          sessionId: lesson.id,
          lessonTitle: title,
          startTime: lesson.startTime,
        );
        if (scheduleResult.isSuccess) {
          armed++;
        } else {
          _logger.w(
            'Failed to arm pre-lesson reminder for ${lesson.id}',
            scheduleResult.error,
          );
        }
      }
      return Result.success(armed);
    } catch (e) {
      _logger.w('armPreLessonReminders failed', e);
      return Result.failure(e.toString());
    }
  }
}
