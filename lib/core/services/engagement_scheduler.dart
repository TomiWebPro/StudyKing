import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/constants/notification_ids.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import '../utils/logger.dart';
import '../utils/clock.dart';
import '../errors/result.dart';
import '../../l10n/generated/app_localizations.dart';
import '../services/study_progress_tracker.dart';
import '../services/mastery_graph_service.dart';
import '../services/notification_service.dart';
import '../services/plan_adherence_orchestrator.dart';
import '../services/settings_service.dart';
import '../utils/number_format_utils.dart';
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/services/proactive_engagement_triggers.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/core/utils/time_utils.dart';

class EngagementSchedulerConfig {
  /// Id used when the persisted student id is unavailable (tests, or a very
  /// early startup read). Production wiring must pass the real id.
  static const String fallbackStudentId = 'default';

  final int checkHour;
  final int checkMinute;
  final String studentId;

  const EngagementSchedulerConfig({
    this.checkHour = 9,
    this.checkMinute = 0,
    this.studentId = fallbackStudentId,
  });

  Duration get nextCheckDelay {
    final now = DateTime.now();
    final nextCheck = DateTime(now.year, now.month, now.day, checkHour, checkMinute);
    return nextCheck.isAfter(now)
        ? nextCheck.difference(now)
        : nextCheck.add(Timeouts.day).difference(now);
  }
}

/// Calendar-day difference `a - b` in whole days. Both arguments
/// are local timestamps; the computation is done on UTC-normalized
/// dates so a DST transition (a 23h or 25h calendar day) cannot
/// shift the result the way elapsed-time `difference().inDays` does.
int _calendarDayDiff(DateTime a, DateTime b) {
  final utcA = DateTime.utc(a.year, a.month, a.day);
  final utcB = DateTime.utc(b.year, b.month, b.day);
  return utcA.difference(utcB).inDays;
}

class EngagementScheduler {
  static final Logger _logger = const Logger('EngagementScheduler');

  final StudyProgressTracker _tracker;
  final MasteryGraphService _masteryService;
  final NotificationService _notificationService;
  final EngagementNudgeRepository _nudgeRepository;
  final PlanAdherenceRepository _adherenceRepository;
  final PlanAdherenceOrchestrator? _planOrchestrator;
  final SessionRepository? _sessionRepository;
  final EngagementSchedulerConfig _config;
  AppLocalizations _l10n;
  SettingsBox? _settingsBox;
  final   PlannerService? _plannerService;
  final MentorService? _mentorService;
  final SpacedRepetitionService? _spacedRepetitionService;
  final ProactiveEngagementTriggers? _proactiveTriggers;
  final Clock _clock;

  Timer? _proactiveTimer;
  final Set<String> _sentProactiveKeys = {};

  Timer? _dailyTimer;
  Timer? _lessonCheckTimer;
  bool _isInitialized = false;
  int _notificationIdCounter = 1000;
  /// Lesson ids that already had an upcoming-lesson reminder shown for
  /// the current 30-minute window. The 5-minute lesson check
  /// re-evaluates the same window on every tick, so without this set
  /// each tick would stack another notification for the same lesson.
  /// Entries are cleared once the lesson starts or completes.
  final Set<String> _notifiedLessonKeys = {};
  ({bool enabled, int hour, int minute})? _lastAppliedDailyReminder;

  /// Settings-box key holding the ISO timestamp of the last delivered weekly
  /// digest. Persisting it (rather than keeping a process-local field) means a
  /// restarted app does not re-send the same week's digest on every launch.
  static const String _weeklyDigestLastSentKey = 'weekly_digest_last_sent';

  /// In-memory mirror of [_weeklyDigestLastSentKey], also used as the baseline
  /// when Hive is unavailable (e.g. unit tests without a settings box).
  DateTime? _lastWeeklyDigestSentAt;

  EngagementScheduler({
    required StudyProgressTracker tracker,
    required MasteryGraphService masteryService,
    NotificationService? notificationService,
    EngagementNudgeRepository? nudgeRepository,
    PlanAdherenceRepository? adherenceRepository,
    PlanAdherenceOrchestrator? planOrchestrator,
    SessionRepository? sessionRepository,
    EngagementSchedulerConfig? config,
    required AppLocalizations l10n,
    SettingsBox? settingsBox,
    PlannerService? plannerService,
    MentorService? mentorService,
    SpacedRepetitionService? spacedRepetitionService,
    ProactiveEngagementTriggers? proactiveTriggers,
    Clock? clock,
  })  :         _tracker = tracker,
        _masteryService = masteryService,
        _notificationService = notificationService ?? NotificationService(),
        _nudgeRepository = nudgeRepository ?? EngagementNudgeRepository(),
        _adherenceRepository = adherenceRepository ?? PlanAdherenceRepository(),
        _planOrchestrator = planOrchestrator,
        _sessionRepository = sessionRepository,
        _config = config ?? const EngagementSchedulerConfig(),
        _l10n = l10n,
        _settingsBox = settingsBox,
        _plannerService = plannerService,
        _mentorService = mentorService,
        _spacedRepetitionService = spacedRepetitionService,
        _proactiveTriggers = proactiveTriggers,
        _clock = clock ?? SystemClock();

  Future<Result<void>> updateSettings(SettingsBox settingsBox) async {
    _settingsBox = settingsBox;
    await _syncDailyReminderSchedule();
    return Result.success(null);
  }

  /// Keeps the OS daily-reminder alarm in sync with the persisted
  /// settings: registers the alarm at the persisted time-of-day when
  /// daily reminders are enabled and cancels it when they are disabled.
  ///
  /// Settings flow through [updateSettings] both at app startup
  /// (re-registering the alarm after a reboot cleared it) and on every
  /// settings change (so flipping the toggle on or off takes effect
  /// immediately). The last-applied reminder spec is tracked so
  /// unrelated settings updates do not re-register the alarm.
  Future<void> _syncDailyReminderSchedule() async {
    final settings = _settingsBox;
    if (settings == null) return;
    final spec = (
      enabled: settings.dailyReminderEnabled,
      hour: settings.dailyReminderHour,
      minute: settings.dailyReminderMinute,
    );
    if (spec == _lastAppliedDailyReminder) return;
    _lastAppliedDailyReminder = spec;
    try {
      _notificationService.setAppLocalizations(_l10n);
      final initResult = await _notificationService.init();
      if (initResult.isFailure) {
        _logger.w('NotificationService init failed: ${initResult.error}');
        return;
      }
      if (spec.enabled) {
        final scheduleResult = await _notificationService.showDailyReminder(
          id: NotificationIds.dailyReminder,
          title: _l10n.dailyReminderNotificationTitle,
          body: _l10n.dailyReminderNotificationBody,
          remindAt: TimeOfDay(hour: spec.hour, minute: spec.minute),
          payload: 'daily_reminder',
        );
        if (scheduleResult.isFailure) {
          _logger.w(
            'Failed to schedule daily reminder: ${scheduleResult.error}',
          );
        }
      } else {
        final cancelResult = await _notificationService.cancelNotification(
          NotificationIds.dailyReminder,
        );
        if (cancelResult.isFailure) {
          _logger.w(
            'Failed to cancel daily reminder: ${cancelResult.error}',
          );
        }
      }
    } catch (e) {
      _logger.w('Failed to sync daily reminder schedule', e);
    }
  }

  Future<Result<void>> updateLocalization(AppLocalizations l10n) async {
    _l10n = l10n;
    _notificationService.setAppLocalizations(l10n);
    _planOrchestrator?.updateLocalization(l10n);
    final triggers = _proactiveTriggers;
    if (triggers != null) {
      await triggers.updateLocalization(l10n);
    }
    return Result.success(null);
  }

  Future<Result<void>> init() async {
    try {
      if (_isInitialized) return Result.success(null);
      _isInitialized = true;
      final notifResult = await _notificationService.init();
      if (notifResult.isFailure) {
        _logger.w('NotificationService init failed: ${notifResult.error}');
      }
      await _nudgeRepository.init();
      await _adherenceRepository.init();
      await _backfillMissedChecks();
      await _autoFinalizeStaleSessions();
      // Deliver a digest that came due while the app was closed as soon as the
      // app starts, instead of waiting for the next daily check.
      await _sendWeeklyDigestIfDue();
      _scheduleDailyCheck();
      _startLessonCheckTimer();
      await armProactiveLessonReminders();
      return Result.success(null);
    } catch (e) {
      _logger.w('EngagementScheduler.init failed: $e');
      return Result.failure(e.toString());
    }
  }

  Future<void> _backfillMissedChecks() async {
    try {
      final schedulerBoxKey = 'scheduler_last_run';
      Box? schedulerBox;
      if (Hive.isBoxOpen(HiveBoxNames.settings)) {
        schedulerBox = Hive.box(HiveBoxNames.settings);
      } else {
        schedulerBox = await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      }
      final lastRunStr = schedulerBox.get(schedulerBoxKey) as String?;
      final lastRun = lastRunStr != null ? DateTime.tryParse(lastRunStr) : null;
      final now = _clock.now();

      if (lastRun != null) {
        // Calendar-day count: elapsed-time `difference().inDays`
        // truncates a 23h/25h DST day and would undercount the
        // days the user was away, delaying the welcome-back nudge.
        final missedDays = _calendarDayDiff(now, lastRun);
        if (missedDays >= 2) {
          final createResult = await _nudgeRepository.create(EngagementNudgeModel(
            id: 'missed_backfill_${now.millisecondsSinceEpoch}_${_config.studentId}',
            studentId: _config.studentId,
            nudgeType: NudgeType.planAdjustment.name,
            message: _l10n.welcomeBackDays(missedDays),
            severity: missedDays >= 7 ? NudgeSeverity.high.name : NudgeSeverity.medium.name,
          ));
          if (createResult.isFailure) {
            _logger.w('Failed to persist welcome-back nudge', createResult.error);
          }
        }
      }

      await schedulerBox.put(schedulerBoxKey, now.toIso8601String());
    } catch (e) {
      _logger.w('Failed to backfill missed scheduler checks: $e');
    }
  }

  void _startLessonCheckTimer() {
    _lessonCheckTimer?.cancel();
    _lessonCheckTimer = Timer.periodic(const Duration(minutes: 5), (_) async {
      await _checkUpcomingLessons();
    });
    _checkUpcomingLessons();
  }

  void _scheduleDailyCheck() {
    _dailyTimer = Timer(_config.nextCheckDelay, _runDailyChecks);
  }

  Future<void> _runDailyChecks() async {
    _scheduleDailyCheck();
    await _sendNudgeNotifications(_config.studentId);
    await _sendMentorNudges();
    await _sendWeeklyDigestIfDue();
  }

  Future<void> _sendMentorNudges() async {
    final mentorService = _mentorService;
    if (mentorService == null) return;
    if (!_isNotificationEnabled('mentor')) return;
    final frequencyDays = _getMentorCheckinFrequency();
    if (frequencyDays == 0) return;
    try {
      final result = await mentorService.checkWellbeingAndGenerateNudges();
      final nudges = result.data ?? [];
      if (nudges.isNotEmpty) {
        final notifResult = await _notificationService.showMentorMessage(
          id: _notificationIdCounter++,
          title: _l10n.mentorCheckIn,
          body: nudges.first.length > 120
              ? '${nudges.first.substring(0, 120)}...'
              : nudges.first,
        );
        if (notifResult.isFailure) {
          _logger.w('Failed to show mentor nudge notification: ${notifResult.error}');
        }
      }
    } catch (e) {
      _logger.w('Failed to send mentor nudges: $e');
    }
  }

  int _getMentorCheckinFrequency() {
    try {
      return SettingsService.getMentorCheckinFrequency();
    } catch (e) {
      _logger.w('Failed to get mentor checkin frequency: $e');
      return 1;
    }
  }

  Future<Result<void>> runDailyChecksNow() async {
    try {
      await _sendNudgeNotifications(_config.studentId);
      await _sendMentorNudges();
      await _checkUpcomingLessons();
      await sendProactiveTriggerNudges();
      await armProactiveLessonReminders();
      await _sendWeeklyDigestIfDue();
      return Result.success(null);
    } catch (e) {
      _logger.w('runDailyChecksNow failed: $e');
      return Result.failure(e.toString());
    }
  }

  bool _isNotificationEnabled(String nudgeType) {
    final s = _settingsBox;
    if (s == null) return true;
    if (!s.studyRemindersEnabled) return false;
    return switch (nudgeType) {
      'overwork' => s.overworkAlertsEnabled,
      'revision' => s.revisionRemindersEnabled,
      'planAdjustment' => s.planAdjustmentNotificationsEnabled,
      'lessonReminder' => s.lessonNotificationsEnabled,
      'weeklyDigest' => s.weeklyDigestEnabled,
      _ => true,
    };
  }

  Future<void> _checkUpcomingLessons() async {
    final s = _settingsBox;
    if (s != null && (!s.studyRemindersEnabled || !s.lessonNotificationsEnabled)) return;
    if (_plannerService == null) return;
    try {
      final lessonsResult = await _plannerService.getScheduledLessons();
      final lessons = lessonsResult.data ?? [];
      final now = DateTime.now();
      for (final lesson in lessons) {
        final lessonKey = lesson.id;
        if (lesson.completed || lesson.endTime != null) {
          // The lesson is over; stop tracking it so a lesson that is
          // rescheduled into a future window can be reminded about again.
          _notifiedLessonKeys.remove(lessonKey);
          continue;
        }
        // Skip lessons whose upcoming-lesson reminder is already armed as
        // an OS-level one-shot alarm (see PlannerService._armLessonReminder).
        // The OS alarm fires while the app is backgrounded/terminated and
        // the foreground timer would otherwise double-fire.
        if (lesson.reminderScheduled) {
          _notifiedLessonKeys.remove(lessonKey);
          continue;
        }
        final diff = lesson.startTime.difference(now);
        if (diff.inMinutes <= 0) {
          // The reminder window has passed; drop the key so the
          // tracked set does not grow without bound.
          _notifiedLessonKeys.remove(lessonKey);
          continue;
        }
        if (diff.inMinutes > 30) continue;
        // Each lesson is reminded about at most once per window:
        // every 5-minute tick matches the same lesson for up to 30
        // minutes, so re-notifying would stack duplicates.
        if (_notifiedLessonKeys.contains(lessonKey)) continue;
        final title = lesson.tutorMetadata?.topicTitle ?? lesson.topicId ?? 'Lesson';
        final notifResult = await _notificationService.showLessonReminder(
          id: _notificationIdCounter++,
          lessonTitle: title,
          startTime: lesson.startTime,
        );
        if (notifResult.isSuccess) {
          _notifiedLessonKeys.add(lessonKey);
        } else {
          // Leave the key untracked so a failed reminder is retried
          // on the next tick while the lesson is still upcoming.
          _logger.w('Failed to show lesson reminder notification: ${notifResult.error}');
        }
      }
    } catch (e) {
      _logger.w('Failed to check upcoming lessons: $e');
    }
  }

  Future<void> _sendNudgeNotifications(String studentId) async {
    await _sendOverworkNudges(studentId);
    await _sendRevisionNudges(studentId);
    await _sendPlanAdjustmentNudges(studentId);
    await _sendWeakTopicNudges(studentId);
    await _sendAdherenceNudges(studentId);
    await sendProactiveTriggerNudges();
  }

  Future<void> _sendOverworkNudges(String studentId) async {
    if (!_isNotificationEnabled('overwork')) {
      _logger.d('Overwork nudges disabled by user preferences');
      return;
    }
    try {
      final nudgesResult = await getOverworkNudge(studentId);
      final nudges = nudgesResult.data ?? [];
      for (final nudge in nudges) {
        final createResult = await _nudgeRepository.create(nudge);
        if (createResult.isFailure) {
          _logger.w('Failed to persist overwork nudge', createResult.error);
          continue;
        }
        final notifResult = await _notificationService.showOverworkWarning(
          id: _notificationIdCounter++,
          hoursStudied: nudge.hoursStudied ?? 0.0,
        );
        if (notifResult.isFailure) {
          _logger.w('Failed to show overwork warning notification: ${notifResult.error}');
        }
      }
    } catch (e) {
      _logger.w('Failed to send overwork nudge: $e');
    }
  }

  Future<void> _sendRevisionNudges(String studentId) async {
    if (!_isNotificationEnabled('revision')) {
      _logger.d('Revision nudges disabled by user preferences');
      return;
    }
    try {
      final nudgesResult = await getRevisionNudges(studentId);
      final nudges = nudgesResult.data ?? [];
      for (final nudge in nudges) {
        final createResult = await _nudgeRepository.create(nudge);
        if (createResult.isFailure) {
          _logger.w('Failed to persist revision nudge', createResult.error);
          continue;
        }
        if (nudge.topicId != null) {
          final days = _extractInt(nudge.message) ?? 3;
          final notifResult = await _notificationService.showRevisionNudge(
            id: _notificationIdCounter++,
            topicName: nudge.topicId!,
            daysSinceLastPractice: days,
          );
          if (notifResult.isFailure) {
            _logger.w('Failed to show revision nudge notification: ${notifResult.error}');
          }
        }
      }
    } catch (e) {
      _logger.w('Failed to send revision nudge: $e');
    }
  }

  Future<void> _sendPlanAdjustmentNudges(String studentId) async {
    if (!_isNotificationEnabled('planAdjustment')) {
      _logger.d('Plan adjustment nudges disabled by user preferences');
      return;
    }
    try {
      final nudgesResult = await getPlanAdjustmentNudge(studentId);
      final nudges = nudgesResult.data ?? [];
      for (final nudge in nudges) {
        final createResult = await _nudgeRepository.create(nudge);
        if (createResult.isFailure) {
          _logger.w('Failed to persist plan adjustment nudge', createResult.error);
          continue;
        }
        final days = _extractInt(nudge.message) ?? 3;
        final notifResult = await _notificationService.showPlanAdjustmentSuggestion(
          id: _notificationIdCounter++,
          consecutiveLowDays: days,
        );
        if (notifResult.isFailure) {
          _logger.w('Failed to show plan adjustment notification: ${notifResult.error}');
        }
      }
    } catch (e) {
      _logger.w('Failed to send plan adjustment nudge: $e');
    }
  }

  Future<void> _sendWeakTopicNudges(String studentId) async {
    if (!_isNotificationEnabled('weakTopics')) {
      _logger.d('Weak topics nudges disabled by user preferences');
      return;
    }
    try {
      final weakResult = await _masteryService.getWeakTopics(studentId);
      if (weakResult.isSuccess && weakResult.data!.isNotEmpty) {
        final notifResult = await _notificationService.showLowMasteryWarning(
          id: _notificationIdCounter++,
          weakTopics: weakResult.data!.map((s) => s.topicId).toList(),
        );
        if (notifResult.isFailure) {
          _logger.w('Failed to show low mastery warning notification: ${notifResult.error}');
        }
      }
    } catch (e) {
      _logger.w('Failed to check weak topics for nudge: $e');
    }
  }

  Future<void> _sendAdherenceNudges(String studentId) async {
    final orchestrator = _planOrchestrator;
    if (orchestrator == null) return;
    try {
      final deviation = await orchestrator.checkAdherence(studentId);
      if (deviation.isSuccess && deviation.data!.requiresRegeneration) {
        final createResult = await _nudgeRepository.create(EngagementNudgeModel(
          id: 'adp_reg_${DateTime.now().millisecondsSinceEpoch}_$studentId',
          studentId: studentId,
          nudgeType: NudgeType.autoRegeneration.name,
          message: deviation.data!.message,
          severity: deviation.data!.requiresEscalation
              ? NudgeSeverity.high.name
              : NudgeSeverity.medium.name,
        ));
        if (createResult.isFailure) {
          _logger.w('Failed to persist auto-regeneration nudge', createResult.error);
        }
      }
    } catch (e) {
      _logger.w('Failed to check plan adherence: $e');
    }
  }

  Future<void> _autoFinalizeStaleSessions() async {
    final sessionRepo = _sessionRepository;
    if (sessionRepo == null) return;
    try {
      final allResult = await sessionRepo.getAll();
      if (allResult.isFailure) return;
      final sessions = allResult.data ?? [];
      final now = DateTime.now();
      final cutoff = now.subtract(const Duration(hours: 24));
      for (final session in sessions) {
        if (session.endTime == null && !session.completed && session.startTime.isBefore(cutoff)) {
          final finalized = session.copyWith(
            status: SessionStatus.cancelled,
            endTime: session.startTime.add(
              Duration(minutes: session.plannedDurationMinutes ?? 30),
            ),
            completed: false,
          );
          final saveResult = await _sessionRepository!.save(finalized.id, finalized);
          if (saveResult.isFailure) {
            _logger.w(
              'Failed to persist auto-finalized stale session ${session.id}',
              saveResult.error,
            );
            continue;
          }
          _logger.w('Auto-finalized stale session: ${session.id}');
        }
      }
    } catch (e) {
      _logger.w('Failed to auto-finalize stale sessions: $e');
    }
  }

  int? _extractInt(String message) {
    final match = RegExp(r'(\d+)').firstMatch(message);
    return match != null ? int.parse(match.group(1)!) : null;
  }

  Future<Result<List<EngagementNudgeModel>>> getOverworkNudge(String studentId) async {
    try {
      // The overwork signal must be TODAY's study time only. The all-time
      // cumulative total in getOverallStats would make the daily check fire
      // every day for any student over the threshold lifetime hours, and would
      // report the lifetime total as "hours studied today".
      double todayHours = 0;
      final sessionRepo = _sessionRepository;
      if (sessionRepo != null) {
        final todayMsResult = await sessionRepo.getTodayDurationMs();
        if (todayMsResult.isSuccess) {
          todayHours = (todayMsResult.data ?? 0) / 3600000;
        } else {
          _logger.w('Failed to get today study duration for overwork nudge: ${todayMsResult.error}');
        }
      }

      if (todayHours > Timeouts.overworkThresholdHours) {
        final localeName = _l10n.localeName;
        final hoursStr = formatDecimal(todayHours, localeName, minFractionDigits: 1, maxFractionDigits: 1);
        return Result.success([EngagementNudgeModel(
          id: 'overwork_${DateTime.now().millisecondsSinceEpoch}_$studentId',
          studentId: studentId,
          nudgeType: NudgeType.overwork.name,
          message: _l10n.nudgeOverwork(hoursStr),
          severity: NudgeSeverity.medium.name,
          hoursStudied: todayHours,
        )]);
      }
      return Result.success([]);
    } catch (e) {
      _logger.w('getOverworkNudge failed: $e');
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<EngagementNudgeModel>>> getRevisionNudges(String studentId) async {
    try {
      final nudges = <EngagementNudgeModel>[];
      final now = _clock.now();
      final weakResult = await _masteryService.getTopicsNeedingReview(studentId);
      if (weakResult.isSuccess) {
        for (final state in weakResult.data!) {
          // Calendar-day count: elapsed-time `difference().inDays`
          // truncates a 23h/25h DST day, so a 3-calendar-day gap
          // can compute as 2 days and suppress the revision nudge.
          final daysSince = _calendarDayDiff(now, state.lastAttempt);
          if (daysSince >= 3) {
            nudges.add(EngagementNudgeModel(
              id: 'revision_${DateTime.now().millisecondsSinceEpoch}_$studentId',
              studentId: studentId,
              nudgeType: NudgeType.revision.name,
              message: _l10n.nudgeRevision(daysSince, state.topicId),
              severity: daysSince >= 7 ? NudgeSeverity.high.name : NudgeSeverity.low.name,
              topicId: state.topicId,
            ));
          }
        }
      }
      return Result.success(nudges);
    } catch (e) {
      _logger.w('getRevisionNudges failed: $e');
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<EngagementNudgeModel>>> getPlanAdjustmentNudge(String studentId) async {
    try {
      final nudges = <EngagementNudgeModel>[];
      final consecutiveLowResult = await _adherenceRepository.getConsecutiveLowAdherenceDays(studentId);
      final consecutiveLow = consecutiveLowResult.data ?? 0;
      if (consecutiveLow >= 3) {
        nudges.add(EngagementNudgeModel(
          id: 'plan_${DateTime.now().millisecondsSinceEpoch}_$studentId',
          studentId: studentId,
          nudgeType: NudgeType.planAdjustment.name,
          message: _l10n.nudgePlanAdjustment(consecutiveLow),
          severity: NudgeSeverity.medium.name,
        ));
      }
      return Result.success(nudges);
    } catch (e) {
      _logger.w('getPlanAdjustmentNudge failed: $e');
      return Result.failure(e.toString());
    }
  }

  Future<Result<String>> getWeeklyDigest(String studentId) async {
    try {
      final statsResult = await _tracker.getOverallStats(studentId);
      final stats = statsResult.data ?? <String, dynamic>{};
      final accuracy = stats['accuracy'] as int? ?? 0;
      final rawHours = (stats['totalStudyTimeHours'] as num?)?.toDouble() ?? 0.0;
      final localeName = _l10n.localeName;
      final totalHours = formatDecimal(rawHours, localeName, minFractionDigits: 1, maxFractionDigits: 1);
      final weeklyActivity = stats['weeklyActivity'] as int? ?? 0;
      final badgesResult = await _tracker.getBadges(studentId);
      final badges = badgesResult.data ?? [];
      final weakResult = await _masteryService.getWeakTopics(studentId);
      final weakCount = weakResult.isSuccess ? weakResult.data!.length : 0;
      return Result.success(_l10n.nudgeWeeklyDigest(
        weeklyActivity,
        accuracy,
        totalHours,
        weakCount,
        badges.length,
      ));
    } catch (e) {
      _logger.w('getWeeklyDigest failed: $e');
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<EngagementNudgeModel>>> getNudgeHistory(String studentId) async {
    return _nudgeRepository.getByStudent(studentId);
  }

  /// Delivers the weekly accountability digest at most once per seven calendar
  /// days (vision: "accountability messaging").
  ///
  /// The first run establishes a baseline instead of notifying: a brand-new
  /// student should not receive a "weekly" digest on day one. Afterwards the
  /// digest is composed from real progress data and posted through
  /// [NotificationService.showWeeklyDigest]. Calendar-day arithmetic (rather
  /// than elapsed 168h) keeps the weekly cadence stable across DST changes.
  Future<void> _sendWeeklyDigestIfDue() async {
    if (!_isNotificationEnabled('weeklyDigest')) {
      _logger.d('Weekly digest disabled by user preferences');
      return;
    }
    try {
      final now = _clock.now();
      final lastSent = await _readWeeklyDigestLastSent();
      if (lastSent == null) {
        await _persistWeeklyDigestLastSent(now);
        return;
      }
      if (_calendarDayDiff(now, lastSent) < 7) return;

      final digestResult = await getWeeklyDigest(_config.studentId);
      if (digestResult.isFailure) {
        _logger.w('Failed to compose weekly digest: ${digestResult.error}');
        return;
      }
      final digest = digestResult.data ?? '';
      if (digest.isEmpty) return;

      final notifResult = await _notificationService.showWeeklyDigest(
        id: NotificationIds.weeklyDigest,
        body: digest,
      );
      if (notifResult.isFailure) {
        // Leave the baseline untouched so the digest is retried on the next
        // daily check instead of silently skipping the week.
        _logger.w('Failed to show weekly digest notification: ${notifResult.error}');
        return;
      }
      await _persistWeeklyDigestLastSent(now);
    } catch (e) {
      _logger.w('Failed to send weekly digest: $e');
    }
  }

  Future<DateTime?> _readWeeklyDigestLastSent() async {
    if (_lastWeeklyDigestSentAt != null) return _lastWeeklyDigestSentAt;
    try {
      final box = Hive.isBoxOpen(HiveBoxNames.settings)
          ? Hive.box(HiveBoxNames.settings)
          : await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      final raw = box.get(_weeklyDigestLastSentKey) as String?;
      final parsed = raw != null ? DateTime.tryParse(raw) : null;
      _lastWeeklyDigestSentAt = parsed;
      return parsed;
    } catch (e) {
      _logger.w('Failed to read weekly digest baseline: $e');
      return null;
    }
  }

  Future<void> _persistWeeklyDigestLastSent(DateTime at) async {
    _lastWeeklyDigestSentAt = at;
    try {
      final box = Hive.isBoxOpen(HiveBoxNames.settings)
          ? Hive.box(HiveBoxNames.settings)
          : await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      await box.put(_weeklyDigestLastSentKey, at.toIso8601String());
    } catch (e) {
      // Hive unavailable (unit tests / storage failure): the in-memory
      // baseline still prevents duplicate digests for this app session.
      _logger.w('Failed to persist weekly digest baseline: $e');
    }
  }

  void dispose() {
    _dailyTimer?.cancel();
    _lessonCheckTimer?.cancel();
    _proactiveTimer?.cancel();
  }

  ProactiveEngagementTriggers? _resolveProactiveTriggers() {
    final direct = _proactiveTriggers;
    if (direct != null) return direct;
    final sessionRepo = _sessionRepository;
    final spacedService = _spacedRepetitionService;
    final planner = _plannerService;
    if (sessionRepo == null || spacedService == null || planner == null) {
      return null;
    }
    return ProactiveEngagementTriggers(
      sessionRepository: sessionRepo,
      dueReviewCountLoader: ({DateTime? asOf}) async {
        final dueResult =
            await spacedService.getQuestionsDueForReview(asOf: asOf);
        if (dueResult.isFailure) {
          return Result.failure(dueResult.error);
        }
        return Result.success((dueResult.data ?? []).length);
      },
      scheduledLessonsLoader: () => planner.getScheduledLessons(),
      l10n: _l10n,
      clock: _clock,
    );
  }

  /// Maps a core-local trigger spec onto the persistable planner nudge
  /// model. This scheduler is allowlisted core→feature wiring, so the
  /// mapping lives here rather than in the core-only trigger service.
  EngagementNudgeModel _toEngagementNudge(TriggerNudgeSpec spec) {
    return EngagementNudgeModel(
      id: spec.id,
      studentId: spec.studentId,
      nudgeType: spec.nudgeType,
      message: spec.message,
      severity: spec.severity,
      topicId: spec.topicId,
      sentAt: spec.sentAt,
    );
  }

  /// Evaluates streak-at-risk, revision-due and pre-lesson triggers without
  /// opening chat. Returns an empty list when the proactive dependencies
  /// were not wired (preserves legacy scheduler behavior).
  Future<Result<List<EngagementNudgeModel>>> evaluateProactiveTriggers({
    int preLessonWindowDays = 1,
  }) async {
    try {
      final triggers = _resolveProactiveTriggers();
      if (triggers == null) return Result.success(const []);
      await triggers.updateLocalization(_l10n);
      final specsResult = await triggers.buildTriggerNudges(
        _config.studentId,
        preLessonWindowDays: preLessonWindowDays,
      );
      if (specsResult.isFailure) {
        return Result.failure(specsResult.error);
      }
      return Result.success(
        (specsResult.data ?? []).map(_toEngagementNudge).toList(),
      );
    } catch (e) {
      _logger.w('evaluateProactiveTriggers failed', e);
      return Result.failure(e.toString());
    }
  }

  String _proactiveDedupeKey(EngagementNudgeModel nudge, String todayStr) {
    if (nudge.nudgeType == NudgeType.planAdjustment.name &&
        nudge.id.startsWith('proactive_streak')) {
      return 'proactive_streak_$todayStr';
    }
    if (nudge.nudgeType == NudgeType.revision.name &&
        nudge.id.startsWith('proactive_revision')) {
      return 'proactive_revision_$todayStr';
    }
    return 'proactive_${nudge.nudgeType}_${nudge.message.hashCode}_$todayStr';
  }

  /// Persists + notifies for every firing proactive trigger. Safe to call
  /// from timers and app-start hooks: no chat, no screen open required.
  /// Repeats on the same calendar day are deduped so periodic ticks do not
  /// stack duplicates; per-type settings toggles are respected.
  Future<Result<void>> sendProactiveTriggerNudges() async {
    try {
      final triggers = _resolveProactiveTriggers();
      if (triggers == null) return Result.success(null);
      await triggers.updateLocalization(_l10n);

      final nudgesResult = await triggers.buildTriggerNudges(
        _config.studentId,
      );
      if (nudgesResult.isFailure) {
        _logger.w(
          'Failed to evaluate proactive triggers',
          nudgesResult.error,
        );
        return Result.failure(nudgesResult.error);
      }
      final nudges =
          (nudgesResult.data ?? []).map(_toEngagementNudge).toList();
      if (nudges.isEmpty) return Result.success(null);

      final todayStr = _clock.now().dateOnly.toIso8601String();
      _sentProactiveKeys.removeWhere((k) => !k.endsWith(todayStr));

      // Lesson start times for pre-lesson notifications: the nudge carries
      // the formatted wall-clock string, so resolve the raw startTime from
      // the trigger evaluation instead of re-parsing localized text.
      final lessonsById = <String, Session>{};
      final lessonsResult = await triggers.getImminentLessons();
      if (lessonsResult.isSuccess) {
        for (final lesson in lessonsResult.data ?? <Session>[]) {
          lessonsById[lesson.id] = lesson;
        }
      }

      for (final nudge in nudges) {
        final toggleKey = switch (nudge.nudgeType) {
          'planAdjustment' => 'planAdjustment',
          'revision' => 'revision',
          'lessonReminder' => 'lessonReminder',
          _ => nudge.nudgeType,
        };
        if (!_isNotificationEnabled(toggleKey)) {
          _logger.d(
            'Proactive ${nudge.nudgeType} nudge suppressed by settings',
          );
          continue;
        }
        final dedupeKey = _proactiveDedupeKey(nudge, todayStr);
        if (_sentProactiveKeys.contains(dedupeKey)) continue;

        final createResult = await _nudgeRepository.create(nudge);
        if (createResult.isFailure) {
          _logger.w(
            'Failed to persist proactive ${nudge.nudgeType} nudge',
            createResult.error,
          );
          continue;
        }

        final notifResult = await _notifyProactiveNudge(nudge, lessonsById);
        if (notifResult.isFailure) {
          _logger.w(
            'Failed to show proactive ${nudge.nudgeType} notification',
            notifResult.error,
          );
          continue;
        }
        _sentProactiveKeys.add(dedupeKey);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('sendProactiveTriggerNudges failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> _notifyProactiveNudge(
    EngagementNudgeModel nudge,
    Map<String, Session> lessonsById,
  ) async {
    try {
      if (nudge.nudgeType == NudgeType.lessonReminder.name) {
        final lessonId = _lessonIdFromPreLessonNudgeId(nudge.id);
        final lesson = lessonId != null ? lessonsById[lessonId] : null;
        if (lesson != null) {
          final title = lesson.tutorMetadata?.topicTitle ??
              lesson.topicId ??
              'Lesson';
          return await _notificationService.showLessonReminder(
            id: _notificationIdCounter++,
            lessonTitle: title,
            startTime: lesson.startTime,
          );
        }
        _notificationService.setAppLocalizations(_l10n);
        return await _notificationService.showNotification(
          id: _notificationIdCounter++,
          title: _l10n.notifTitleUpcomingLesson,
          body: nudge.message,
          payload: 'pre_lesson',
          channelId: NotificationChannelIds.lessons,
          channelName: _l10n.notifChannelLessons,
        );
      }
      if (nudge.nudgeType == NudgeType.revision.name) {
        _notificationService.setAppLocalizations(_l10n);
        return await _notificationService.showNotification(
          id: _notificationIdCounter++,
          title: _l10n.notifTitleTimeToReview,
          body: nudge.message,
          payload: 'revision_due',
          channelId: NotificationChannelIds.revision,
          channelName: _l10n.notifChannelRevision,
        );
      }
      return await _notificationService.showMentorMessage(
        id: _notificationIdCounter++,
        title: _l10n.mentorCheckIn,
        body: nudge.message.length > 120
            ? '${nudge.message.substring(0, 120)}...'
            : nudge.message,
      );
    } catch (e) {
      _logger.w('Proactive nudge notify failed', e);
      return Result.failure(e.toString());
    }
  }

  String? _lessonIdFromPreLessonNudgeId(String nudgeId) {
    const prefix = 'proactive_prelesson_';
    if (!nudgeId.startsWith(prefix)) return null;
    final rest = nudgeId.substring(prefix.length);
    final sep = rest.lastIndexOf('_');
    if (sep <= 0) return null;
    return rest.substring(0, sep);
  }

  /// Arms OS one-shot alarms for imminent lessons so pre-lesson nudges fire
  /// while the app is backgrounded or terminated. Returns the number of
  /// newly armed reminders.
  Future<Result<int>> armProactiveLessonReminders() async {
    try {
      final triggers = _resolveProactiveTriggers();
      if (triggers == null) return Result.success(0);
      await triggers.updateLocalization(_l10n);
      return await triggers.armPreLessonReminders(
        notificationService: _notificationService,
      );
    } catch (e) {
      _logger.w('armProactiveLessonReminders failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Starts a periodic background evaluation of the proactive triggers so
  /// nudges fire without opening chat. The timer only evaluates + notifies;
  /// navigation and LLM chat are never involved.
  Future<Result<void>> startProactiveTriggerChecks({
    Duration interval = const Duration(minutes: 15),
  }) async {
    try {
      _proactiveTimer?.cancel();
      _proactiveTimer = Timer.periodic(interval, (_) async {
        await sendProactiveTriggerNudges();
        await armProactiveLessonReminders();
      });
      return Result.success(null);
    } catch (e) {
      _logger.w('startProactiveTriggerChecks failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> stopProactiveTriggerChecks() async {
    try {
      _proactiveTimer?.cancel();
      _proactiveTimer = null;
      return Result.success(null);
    } catch (e) {
      _logger.w('stopProactiveTriggerChecks failed', e);
      return Result.failure(e.toString());
    }
  }
}

// NudgeType and NudgeSeverity are imported from engagement_nudge_model.dart
