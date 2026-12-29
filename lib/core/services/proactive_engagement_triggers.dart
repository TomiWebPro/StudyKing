import 'dart:async';

import 'package:intl/intl.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/prelesson_nudge_id.dart';
import 'package:studyking/core/utils/study_streak.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Loads the number of spaced-repetition questions due for review.
/// Injected as a function so this core service does not import feature
/// services (see the core→feature architecture guard); the scheduler
/// adapts its feature-backed due-review source to this signature.
typedef DueReviewCountLoader = Future<Result<int>> Function({DateTime? asOf});

/// Loads scheduled (planned) lessons. Injected as a function for the
/// same core→feature boundary reason as [DueReviewCountLoader].
typedef ScheduledLessonsLoader = Future<Result<List<Session>>> Function();

/// Loads the active plan's planned rest days. Injected as a function so
/// this core service does not import the planner feature (same boundary
/// as [DueReviewCountLoader]); the scheduler adapts its plan source.
/// A failure is non-fatal: the streak walks then run without rest days
/// (today's behaviour) rather than as a zeroed streak.
typedef RestDaysLoader = Future<Result<Set<DateTime>>> Function();

/// A persistable nudge produced by a firing proactive trigger, expressed
/// with plain core types only. `nudgeType`/`severity` carry the same
/// string names the planner feature's nudge model uses (`planAdjustment`,
/// `revision`, `lessonReminder`; `low`/`medium`/`high`), so the
/// allowlisted scheduler can map a spec onto that model 1:1.
class TriggerNudgeSpec {
  final String id;
  final String studentId;
  final String nudgeType;
  final String message;
  final String severity;
  final String? topicId;
  final DateTime sentAt;

  const TriggerNudgeSpec({
    required this.id,
    required this.studentId,
    required this.nudgeType,
    required this.message,
    required this.severity,
    this.topicId,
    required this.sentAt,
  });
}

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
/// - streak-at-risk from [SessionRepository] sessions, evaluated with the
///   canonical streak semantics in `core/utils/study_streak.dart`,
/// - due-review counts from an injected [DueReviewCountLoader],
/// - upcoming lessons from an injected [ScheduledLessonsLoader]
///   (pre-lesson window).
///
/// All public methods return [Result] per repo conventions. Calendar
/// arithmetic uses [addCalendarDays]/[DateTimeX] from `time_utils` so a
/// 23h/25h DST day cannot shift the window the way elapsed-time
/// `difference()`/`add(Duration(days:))` does.
class ProactiveEngagementTriggers {
  static final Logger _logger = const Logger('ProactiveEngagementTriggers');

  final SessionRepository _sessionRepository;
  final DueReviewCountLoader _dueReviewCountLoader;
  final ScheduledLessonsLoader _scheduledLessonsLoader;
  final RestDaysLoader? _restDaysLoader;
  final Clock _clock;
  AppLocalizations _l10n;

  ProactiveEngagementTriggers({
    required SessionRepository sessionRepository,
    required DueReviewCountLoader dueReviewCountLoader,
    required ScheduledLessonsLoader scheduledLessonsLoader,
    RestDaysLoader? restDaysLoader,
    required AppLocalizations l10n,
    Clock? clock,
  }) : _sessionRepository = sessionRepository,
       _dueReviewCountLoader = dueReviewCountLoader,
       _scheduledLessonsLoader = scheduledLessonsLoader,
       _restDaysLoader = restDaysLoader,
       _l10n = l10n,
       _clock = clock ?? SystemClock();

  Future<Result<void>> updateLocalization(AppLocalizations l10n) async {
    _l10n = l10n;
    return Result.success(null);
  }

  /// Streak-at-risk: a non-zero consecutive-day streak with no study today.
  ///
  /// Qualifying days, the today-or-yesterday anchor and calendar-day
  /// stepping all come from the canonical streak core
  /// ([qualifyingStudyDays], [currentStreakLength] in
  /// `core/utils/study_streak.dart`, #351): cancelled or zero-duration
  /// sessions never qualify as study, exactly like every other streak walk.
  ///
  /// Planned rest days are neutral (#3958): they neither break the walk
  /// nor make the streak "at risk" - a nudge on the day the plan set aside
  /// to avoid overwork contradicts the plan. A failed rest-day read is
  /// logged and falls back to no rest days, never to a zeroed streak.
  Future<Result<StreakRisk>> checkStreakAtRisk() async {
    try {
      final sessionsResult = await _sessionRepository.getAll();
      if (sessionsResult.isFailure) {
        _logger.w(
          'Failed to load sessions for streak check',
          sessionsResult.error,
        );
        return Result.failure(sessionsResult.error);
      }
      final now = _clock.now();
      var restDays = const <DateTime>{};
      final restDaysResult = await _restDaysLoader?.call();
      if (restDaysResult != null) {
        if (restDaysResult.isSuccess) {
          restDays = restDaysResult.data ?? const <DateTime>{};
        } else {
          _logger.w(
            'Failed to load rest days for streak check; using none',
            restDaysResult.error,
          );
        }
      }
      final qualifyingDays = qualifyingStudyDays(sessionsResult.requireData());
      final studiedToday = qualifyingDays.contains(now.dateOnly);
      final consecutiveDays =
          currentStreakLength(qualifyingDays, now, restDays: restDays);
      final isRestDay = restDays.contains(now.dateOnly);

      return Result.success(
        StreakRisk(
          consecutiveDays: consecutiveDays,
          studiedToday: studiedToday,
          atRisk: consecutiveDays > 0 && !studiedToday && !isRestDay,
        ),
      );
    } catch (e) {
      _logger.w('checkStreakAtRisk failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Number of spaced-repetition questions currently due for review.
  Future<Result<int>> getDueReviewCount({DateTime? asOf}) async {
    try {
      final dueResult = await _dueReviewCountLoader(asOf: asOf ?? _clock.now());
      if (dueResult.isFailure) {
        _logger.w('Failed to load due-review questions', dueResult.error);
        return Result.failure(dueResult.error);
      }
      return Result.success(dueResult.data ?? 0);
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
      final scheduledResult = await _scheduledLessonsLoader();
      if (scheduledResult.isFailure) {
        _logger.w(
          'Failed to load scheduled lessons for pre-lesson check',
          scheduledResult.error,
        );
        return Result.failure(scheduledResult.error);
      }
      final now = asOf ?? _clock.now();
      final windowEnd = addCalendarDays(now, windowDays);
      final lessons = scheduledResult.requireData().where((s) {
        if (s.completed || s.endTime != null) return false;
        if (!s.startTime.isAfter(now)) return false;
        return !s.startTime.isAfter(windowEnd);
      }).toList()..sort((a, b) => a.startTime.compareTo(b.startTime));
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

      return Result.success(
        ProactiveTriggerSummary(
          consecutiveDays: consecutiveDays,
          studiedToday: studiedToday,
          streakAtRisk: streakAtRisk,
          dueReviewCount: dueReviewCount,
          revisionDue: dueReviewCount > 0,
          imminentLessons: imminentLessons,
        ),
      );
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
  Future<Result<List<TriggerNudgeSpec>>> buildTriggerNudges(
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
      final nudges = <TriggerNudgeSpec>[];

      if (summary.streakAtRisk) {
        nudges.add(
          TriggerNudgeSpec(
            id: 'proactive_streak_${now.millisecondsSinceEpoch}_$studentId',
            studentId: studentId,
            nudgeType: 'planAdjustment',
            message: _l10n.mentorContextStreakAtRisk(summary.consecutiveDays),
            severity: summary.consecutiveDays >= 7 ? 'high' : 'medium',
            sentAt: now,
          ),
        );
      }

      if (summary.revisionDue) {
        nudges.add(
          TriggerNudgeSpec(
            id: 'proactive_revision_${now.millisecondsSinceEpoch}_$studentId',
            studentId: studentId,
            nudgeType: 'revision',
            message: _l10n.nudgeRevisionNeeded(summary.dueReviewCount),
            severity: summary.dueReviewCount >= 10
                ? 'high'
                : (summary.dueReviewCount >= 3 ? 'medium' : 'low'),
            sentAt: now,
          ),
        );
      }

      for (final lesson in summary.imminentLessons) {
        // Lessons with an armed OS one-shot alarm already notify while the
        // app is backgrounded/terminated; persisting a second foreground
        // nudge would double-fire.
        if (lesson.reminderScheduled) continue;
        final title =
            lesson.tutorMetadata?.topicTitle ?? lesson.topicId ?? _l10n.lesson;
        final timeStr = DateFormat.jm(
          _l10n.localeName,
        ).format(lesson.startTime);
        nudges.add(
          TriggerNudgeSpec(
            id: PreLessonNudgeId.build(lesson.id, now),
            studentId: studentId,
            nudgeType: 'lessonReminder',
            message: _l10n.notificationUpcomingLessonBody(title, timeStr),
            severity: 'low',
            topicId: lesson.topicId,
            sentAt: now,
          ),
        );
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
        final title =
            lesson.tutorMetadata?.topicTitle ?? lesson.topicId ?? _l10n.lesson;
        final scheduleResult = await service.scheduleLessonReminder(
          sessionId: lesson.id,
          lessonTitle: title,
          startTime: lesson.startTime,
        );
        if (scheduleResult.isFailure) {
          _logger.w(
            'Failed to arm pre-lesson reminder for ${lesson.id}',
            scheduleResult.error,
          );
          continue;
        }
        if (scheduleResult.data == null) {
          // The delivery gate suppressed the alarm (notifications disabled):
          // counting it as armed would persist reminderScheduled and make
          // every foreground path skip the lesson forever although no OS
          // alarm exists (#1221).
          _logger.d(
            'Pre-lesson reminder for ${lesson.id} suppressed by the '
            'delivery gate',
          );
          continue;
        }
        armed++;
        await _persistReminderScheduled(lesson.id);
      }
      return Result.success(armed);
    } catch (e) {
      _logger.w('armPreLessonReminders failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Records that an OS alarm now exists for [sessionId], so later runs skip
  /// the lesson instead of double-firing (the same flag
  /// `PlannerService._armLessonReminder` persists). Re-reads before writing
  /// so a concurrent lesson update is not clobbered by a stale snapshot;
  /// best effort: a failed write is logged and the alarm still counts.
  Future<void> _persistReminderScheduled(String sessionId) async {
    final currentResult = await _sessionRepository.get(sessionId);
    if (currentResult.isFailure) {
      _logger.w(
        'Failed to re-read session $sessionId after arming its reminder; '
        'leaving reminderScheduled unpersisted',
        currentResult.error,
      );
      return;
    }
    final current = currentResult.data;
    if (current == null) {
      _logger.w(
        'Session $sessionId disappeared after arming its reminder; '
        'leaving reminderScheduled unpersisted',
      );
      return;
    }
    final saveResult = await _sessionRepository.save(
      current.id,
      current.copyWith(reminderScheduled: true),
    );
    if (saveResult.isFailure) {
      _logger.w(
        'Failed to persist reminderScheduled flag for session $sessionId',
        saveResult.error,
      );
    }
  }
}
