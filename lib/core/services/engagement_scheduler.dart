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
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/core/data/models/session_model.dart';

class EngagementSchedulerConfig {
  /// Id used when the persisted student id is unavailable (tests, or a very
  /// early startup read). Production wiring must pass the real id.
  static const String fallbackStudentId = 'default';

  final int checkHour;
  final int checkMinute;
  final int eveningCheckHour;
  final int eveningCheckMinute;
  final String studentId;

  const EngagementSchedulerConfig({
    this.checkHour = 9,
    this.checkMinute = 0,
    this.eveningCheckHour = 21,
    this.eveningCheckMinute = 0,
    this.studentId = fallbackStudentId,
  });

  Duration get nextCheckDelay {
    final now = DateTime.now();
    final nextCheck = DateTime(now.year, now.month, now.day, checkHour, checkMinute);
    return nextCheck.isAfter(now)
        ? nextCheck.difference(now)
        : nextCheck.add(Timeouts.day).difference(now);
  }

  /// Delay until the next end-of-day check. At 21:00 today's study
  /// duration is meaningful, so the overwork signal — which cannot fire
  /// at the 09:00 morning check when today's total is still ~0 — is
  /// evaluated there instead.
  Duration get nextEveningCheckDelay {
    final now = DateTime.now();
    final nextCheck = DateTime(
      now.year,
      now.month,
      now.day,
      eveningCheckHour,
      eveningCheckMinute,
    );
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
  final TopicRepository? _topicRepository;
  final EngagementSchedulerConfig _config;
  AppLocalizations _l10n;
  SettingsBox? _settingsBox;
  final   PlannerService? _plannerService;

  /// Proactive mentor used by the daily check. Mutable (not a constructor
  /// snapshot) so a key saved/rotated after startup can replace it in the
  /// same session via [updateMentorService] (#1127).
  MentorService? _mentorService;
  final Clock _clock;

  /// Reads the student's configured daily study cap in minutes
  /// (0 = no limit). Defaults to [SettingsService.getDailyCapMinutes];
  /// injectable so unit tests can exercise the cap-aware overwork
  /// threshold without a Hive settings box.
  final int Function() _dailyCapMinutes;

  Timer? _dailyTimer;
  Timer? _eveningTimer;
  Timer? _lessonCheckTimer;
  bool _isInitialized = false;
  bool _disposed = false;

  /// Whether [init] has completed and the scheduler has not been disposed.
  bool get isInitialized => _isInitialized && !_disposed;

  /// Whether [dispose] has been called. Disposal is terminal: a disposed
  /// scheduler cancels every timer, drops in-flight work, and [init]
  /// refuses to restart it.
  bool get isDisposed => _disposed;

  /// Whether any scheduler timer is currently armed.
  bool get hasActiveTimers =>
      _dailyTimer != null || _eveningTimer != null || _lessonCheckTimer != null;
  int _notificationIdCounter = 1000;
  /// Keys of lessons that already had an upcoming-lesson reminder shown
  /// for their current 30-minute window, as `lessonId|startTimeMillis`.
  /// Keying by start time (not just lesson id) means a lesson rescheduled
  /// to a later window gets a fresh key and is reminded again when it
  /// re-enters the window. The 5-minute lesson check re-evaluates the
  /// same window on every tick, so without this set each tick would stack
  /// another notification for the same lesson. Entries are cleared once
  /// the lesson starts, completes, leaves the window, or is OS-armed.
  /// The set is mirrored to the settings box ([_notifiedLessonKeysStorageKey])
  /// so the dedupe survives a process restart inside the window (#1579).
  final Set<String> _notifiedLessonKeys = {};

  /// Settings-box key holding [_notifiedLessonKeys]. Without persistence a
  /// restart inside the 30-minute window re-posts the reminder with a fresh
  /// notification id, stacking a duplicate in the shade (#1579).
  static const String _notifiedLessonKeysStorageKey =
      'notified_lesson_reminder_keys';

  /// Future of the lesson check currently running, if any. The 5-minute
  /// timer does not await its previous async callback and
  /// [runDailyChecksNow] can invoke the same check, so without this
  /// guard two overlapping checks could both pass the dedupe test before
  /// either records the key and stack two reminders for one lesson.
  Future<void>? _lessonCheckInFlight;

  /// Drops every tracked key for [lessonId] (any previous start time).
  void _forgetNotifiedLesson(String lessonId) {
    _notifiedLessonKeys.removeWhere((key) => key.startsWith('$lessonId|'));
  }

  /// Reads the dedupe keys persisted by a previous process, if Hive is open.
  /// Unit tests without a settings box simply get an empty set.
  Set<String> _readPersistedNotifiedLessonKeys() {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return {};
    try {
      final raw =
          Hive.box(HiveBoxNames.settings).get(_notifiedLessonKeysStorageKey);
      if (raw is List) return raw.whereType<String>().toSet();
    } catch (e) {
      _logger.w('Failed to read notified lesson keys: $e');
    }
    return {};
  }

  /// Mirrors [_notifiedLessonKeys] into the settings box (a no-op when Hive
  /// is unavailable or nothing changed) so the set stays bounded on disk too.
  Future<void> _persistNotifiedLessonKeys() async {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return;
    try {
      final box = Hive.box(HiveBoxNames.settings);
      final current = _notifiedLessonKeys.toList();
      final stored = box.get(_notifiedLessonKeysStorageKey);
      if (stored is List &&
          stored.length == current.length &&
          stored.toSet().containsAll(current)) {
        return;
      }
      if (current.isEmpty) {
        await box.delete(_notifiedLessonKeysStorageKey);
      } else {
        await box.put(_notifiedLessonKeysStorageKey, current);
      }
    } catch (e) {
      _logger.w('Failed to persist notified lesson keys: $e');
    }
  }
  ({bool enabled, int hour, int minute})? _lastAppliedDailyReminder;

  /// Future of the daily-reminder sync currently running, if any, and whether
  /// another sync was requested while it ran. Together they serialize
  /// overlapping [updateSettings] calls instead of letting them race their
  /// platform arm/cancel calls (#1577).
  Future<Result<void>>? _dailyReminderSyncInFlight;
  bool _dailyReminderSyncPending = false;

  /// Settings-box key holding the ISO timestamp of the last delivered weekly
  /// digest. Persisting it (rather than keeping a process-local field) means a
  /// restarted app does not re-send the same week's digest on every launch.
  static const String _weeklyDigestLastSentKey = 'weekly_digest_last_sent';

  /// Settings-box key holding the ISO timestamp of the last completed daily
  /// nudge batch. The 09:00 timer fires only while the app runs, so a launch
  /// after the check time must catch the batch up once; persisting the date
  /// keeps a same-day relaunch from duplicating it.
  static const String _dailyCheckLastRunKey = 'daily_check_last_run';

  /// Settings-box key holding the ISO timestamp of the last scheduler
  /// activity. Refreshed by the daily/evening checks (not only at
  /// startup) so a long-running app does not report its whole uptime
  /// as absence on the next launch.
  static const String _schedulerLastRunKey = 'scheduler_last_run';

  /// In-memory mirror of [_weeklyDigestLastSentKey], also used as the baseline
  /// when Hive is unavailable (e.g. unit tests without a settings box).
  DateTime? _lastWeeklyDigestSentAt;

  /// In-memory mirror of [_dailyCheckLastRunKey], also used as the baseline
  /// when Hive is unavailable (e.g. unit tests without a settings box).
  DateTime? _lastDailyCheckRunAt;

  EngagementScheduler({
    required StudyProgressTracker tracker,
    required MasteryGraphService masteryService,
    NotificationService? notificationService,
    EngagementNudgeRepository? nudgeRepository,
    PlanAdherenceRepository? adherenceRepository,
    PlanAdherenceOrchestrator? planOrchestrator,
    SessionRepository? sessionRepository,
    TopicRepository? topicRepository,
    EngagementSchedulerConfig? config,
    required AppLocalizations l10n,
    SettingsBox? settingsBox,
    PlannerService? plannerService,
    MentorService? mentorService,
    Clock? clock,
    int Function()? dailyCapMinutes,
  })  :         _tracker = tracker,
        _masteryService = masteryService,
        _notificationService = notificationService ?? NotificationService(),
        _nudgeRepository = nudgeRepository ?? EngagementNudgeRepository(),
        _adherenceRepository = adherenceRepository ?? PlanAdherenceRepository(),
        _planOrchestrator = planOrchestrator,
        _sessionRepository = sessionRepository,
        _topicRepository = topicRepository,
        _config = config ?? const EngagementSchedulerConfig(),
        _l10n = l10n,
        _settingsBox = settingsBox,
        _plannerService = plannerService,
        _mentorService = mentorService,
        _clock = clock ?? SystemClock(),
        _dailyCapMinutes = dailyCapMinutes ?? SettingsService.getDailyCapMinutes;

  Future<Result<void>> updateSettings(SettingsBox settingsBox) async {
    _settingsBox = settingsBox;
    return _syncDailyReminderSchedule();
  }

  /// The mentor service the next daily check will use.
  MentorService? get currentMentorService => _mentorService;

  /// Replaces the proactive [MentorService] with [mentorService] (or
  /// disables proactive mentor nudges when it is `null`).
  ///
  /// The scheduler is constructed once at startup, so without this the
  /// mentor keeps the API-key snapshot from launch: a key saved later
  /// never enables nudges and a rotated-out key keeps being used until
  /// restart (#1127). Callers push the current provider-built mentor
  /// whenever the LLM config changes; the previous instance is simply
  /// dropped, so no further requests are made with its credential.
  Future<Result<void>> updateMentorService(MentorService? mentorService) async {
    _mentorService = mentorService;
    return Result.success(null);
  }

  /// Keeps the OS daily-reminder alarm in sync with the persisted
  /// settings: registers the alarm at the persisted time-of-day when
  /// daily reminders are enabled and cancels it when they are disabled.
  ///
  /// The master "study reminders" switch is part of the armed spec: it
  /// only hides the sub-toggles in the settings UI while
  /// [SettingsBox.dailyReminderEnabled] stays persisted `true`, so the
  /// spec must AND the two together — otherwise flipping the master
  /// switch off leaves a stale armed alarm behind.
  ///
  /// Settings flow through [updateSettings] both at app startup
  /// (re-registering the alarm after a reboot cleared it) and on every
  /// settings change (so flipping the toggle on or off takes effect
  /// immediately). The last-applied reminder spec is tracked so
  /// unrelated settings updates do not re-register the alarm. The spec
  /// is recorded only after the arm/cancel succeeds and only while it is
  /// still the current spec: a transient failure leaves the previous
  /// value (or null) in place so the next [updateSettings] with an
  /// unchanged spec retries instead of treating the failed sync as
  /// applied.
  ///
  /// Overlapping calls are serialized ([_dailyReminderSyncInFlight] +
  /// [_dailyReminderSyncPending]) and the loop re-reads the settings after
  /// every platform await. Otherwise two fire-and-forget syncs from rapid
  /// toggling complete in arbitrary order and the stale one can leave the
  /// OS alarm opposite to the saved toggle (#1577).
  Future<Result<void>> _syncDailyReminderSchedule() {
    if (_disposed) return Future.value(Result.success(null));
    final inFlight = _dailyReminderSyncInFlight;
    if (inFlight != null) {
      _dailyReminderSyncPending = true;
      return inFlight;
    }
    final completer = Completer<Result<void>>();
    _dailyReminderSyncInFlight = completer.future;
    _runDailyReminderSyncLoop().then((result) {
      _dailyReminderSyncInFlight = null;
      completer.complete(result);
    }, onError: (Object error, StackTrace stackTrace) {
      _dailyReminderSyncInFlight = null;
      completer.complete(Result.failure(error.toString()));
    });
    return completer.future;
  }

  Future<Result<void>> _runDailyReminderSyncLoop() async {
    Result<void> result = Result.success(null);
    do {
      _dailyReminderSyncPending = false;
      result = await _applyDailyReminderSpec();
    } while (_dailyReminderSyncPending && !_disposed);
    return result;
  }

  /// The reminder spec the persisted settings currently describe, or null
  /// when no settings box has been applied yet.
  ({bool enabled, int hour, int minute})? _currentDailyReminderSpec() {
    final settings = _settingsBox;
    if (settings == null) return null;
    return (
      enabled: settings.studyRemindersEnabled && settings.dailyReminderEnabled,
      hour: settings.dailyReminderHour,
      minute: settings.dailyReminderMinute,
    );
  }

  Future<Result<void>> _applyDailyReminderSpec() async {
    if (_disposed) return Result.success(null);
    final spec = _currentDailyReminderSpec();
    if (spec == null) return Result.success(null);
    if (spec == _lastAppliedDailyReminder) return Result.success(null);
    try {
      _notificationService.setAppLocalizations(_l10n);
      final initResult = await _notificationService.init();
      if (initResult.isFailure) {
        _logger.w('NotificationService init failed: ${initResult.error}');
        return Result.failure(
          initResult.error ?? 'NotificationService init failed',
        );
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
          return Result.failure(
            scheduleResult.error ?? 'Failed to schedule daily reminder',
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
          return Result.failure(
            cancelResult.error ?? 'Failed to cancel daily reminder',
          );
        }
      }
      // Settings may have changed while the platform call was awaiting.
      // Cache the spec only if it is still current; otherwise ask the loop
      // to run again with the fresh settings.
      if (_currentDailyReminderSpec() == spec) {
        _lastAppliedDailyReminder = spec;
      } else {
        _dailyReminderSyncPending = true;
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to sync daily reminder schedule', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> updateLocalization(AppLocalizations l10n) async {
    _l10n = l10n;
    _notificationService.setAppLocalizations(l10n);
    _planOrchestrator?.updateLocalization(l10n);
    return Result.success(null);
  }

  Future<Result<void>> init() async {
    try {
      if (_disposed) {
        return Result.failure('EngagementScheduler has been disposed');
      }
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
      // Catch up the daily nudge batch when the app was not running at the
      // check time (e.g. launched after 09:00). The persisted per-day guard
      // keeps a same-day relaunch from duplicating it.
      await runDailyCheckCatchUpIfDue();
      _scheduleDailyCheck();
      _scheduleEveningCheck();
      _startLessonCheckTimer();
      return Result.success(null);
    } catch (e) {
      _logger.w('EngagementScheduler.init failed: $e');
      return Result.failure(e.toString());
    }
  }

  /// Advances the `scheduler_last_run` marker to now, so the next
  /// launch measures absence from the last activity (daily/evening
  /// check or startup), not from the last time the app was launched.
  Future<void> _persistSchedulerLastRun() async {
    try {
      final box = Hive.isBoxOpen(HiveBoxNames.settings)
          ? Hive.box(HiveBoxNames.settings)
          : await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      await box.put(_schedulerLastRunKey, _clock.now().toIso8601String());
    } catch (e) {
      _logger.w('Failed to persist scheduler_last_run marker: $e');
    }
  }

  Future<void> _backfillMissedChecks() async {
    try {
      final schedulerBoxKey = _schedulerLastRunKey;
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
    if (_disposed) return;
    _lessonCheckTimer?.cancel();
    _lessonCheckTimer = Timer.periodic(const Duration(minutes: 5), (_) async {
      await _checkUpcomingLessons();
    });
    _checkUpcomingLessons();
  }

  void _scheduleDailyCheck() {
    if (_disposed) return;
    _dailyTimer?.cancel();
    _dailyTimer = Timer(_config.nextCheckDelay, _runDailyChecks);
  }

  /// Arms the end-of-day timer. At 21:00 today's study duration is
  /// meaningful, so the today-based overwork signal — which cannot fire
  /// at the 09:00 morning check when today's total is still ~0 — is
  /// evaluated here. The morning and evening checks evaluate disjoint
  /// signal sets, so running both never double-notifies for one signal.
  void _scheduleEveningCheck() {
    if (_disposed) return;
    _eveningTimer?.cancel();
    _eveningTimer = Timer(_config.nextEveningCheckDelay, _runEveningChecks);
  }

  Future<void> _runDailyChecks() async {
    _scheduleDailyCheck();
    await runMorningChecksNow();
  }

  Future<void> _runEveningChecks() async {
    _scheduleEveningCheck();
    await runEveningChecksNow();
  }

  /// The check time for [now] has passed once [now] reaches today's
  /// configured check hour/minute. Compared with the injected [_clock] so
  /// tests can pin the due check without waiting for wall-clock time.
  bool _isDailyCheckDue(DateTime now) {
    final checkTime = DateTime(
      now.year,
      now.month,
      now.day,
      _config.checkHour,
      _config.checkMinute,
    );
    return !now.isBefore(checkTime);
  }

  /// Runs the daily nudge batch (morning and evening checks) once when
  /// today's check is due but has not run yet (app launched or resumed after
  /// the check time). The per-day persisted guard means a same-day relaunch
  /// does not duplicate the batch; the 09:00 timer path is untouched and
  /// still fires while the app stays open.
  ///
  /// Public entry point for the app-resume hook. Returns a failure when the
  /// batch itself cannot run (e.g. the clock or persistence throws); the
  /// [init] caller ignores the result and keeps starting.
  Future<Result<void>> runDailyCheckCatchUpIfDue() async {
    try {
      final now = _clock.now();
      if (!_isDailyCheckDue(now)) return Result.success(null);
      final lastRun = await _readDailyCheckLastRun();
      if (lastRun != null && _calendarDayDiff(now, lastRun) == 0) {
        return Result.success(null);
      }
      await runMorningChecksNow();
      await runEveningChecksNow();
      return Result.success(null);
    } catch (e) {
      _logger.w('runDailyCheckCatchUpIfDue failed: $e');
      return Result.failure(e.toString());
    }
  }

  Future<void> _sendMentorNudges() async {
    final mentorService = _mentorService;
    if (mentorService == null) return;
    if (!_isNotificationEnabled('mentor')) return;
    final frequencyDays = _getMentorCheckinFrequency();
    if (frequencyDays == 0) return;
    try {
      final result = await mentorService.checkWellbeingAndGenerateNudges();
      if (result.isFailure) {
        _logger.w('Failed to load mentor nudges: ${result.error}');
        return;
      }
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

  /// Morning automatic check (default 09:00): revision, plan-adjustment,
  /// weak-topic, adherence, mentor-wellbeing and weekly-digest signals.
  /// The today-based overwork signal is intentionally excluded — at 09:00
  /// today's study total is still ~0, so it is evaluated by the evening
  /// check instead. Also invoked by the morning timer.
  Future<Result<void>> runMorningChecksNow() async {
    try {
      await _persistSchedulerLastRun();
      await _sendRevisionNudges(_config.studentId);
      await _sendPlanAdjustmentNudges(_config.studentId);
      await _sendWeakTopicNudges(_config.studentId);
      await _sendAdherenceNudges(_config.studentId);
      await _sendMentorNudges();
      await _sendWeeklyDigestIfDue();
      await _persistDailyCheckLastRun(_clock.now());
      return Result.success(null);
    } catch (e) {
      _logger.w('runMorningChecksNow failed: $e');
      return Result.failure(e.toString());
    }
  }

  /// End-of-day automatic check (default 21:00): evaluates the
  /// today-based overwork signal, whose daily study total is only
  /// meaningful once the day's sessions have happened. Also invoked by
  /// the evening timer.
  Future<Result<void>> runEveningChecksNow() async {
    try {
      await _persistSchedulerLastRun();
      await _sendOverworkNudges(_config.studentId);
      return Result.success(null);
    } catch (e) {
      _logger.w('runEveningChecksNow failed: $e');
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> runDailyChecksNow() async {
    try {
      await runMorningChecksNow();
      await runEveningChecksNow();
      await _checkUpcomingLessons();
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

  /// Runs [_checkUpcomingLessonsInner] unless a check is already in
  /// flight; overlapping callers share that in-flight future instead of
  /// racing its check-then-await-then-add dedupe.
  Future<void> _checkUpcomingLessons() {
    if (_disposed) return Future<void>.value();
    final inFlight = _lessonCheckInFlight;
    if (inFlight != null) return inFlight;
    final completer = Completer<void>();
    _lessonCheckInFlight = completer.future;
    _checkUpcomingLessonsInner().then((_) {
      if (identical(_lessonCheckInFlight, completer.future)) {
        _lessonCheckInFlight = null;
      }
      completer.complete();
    }, onError: (Object error, StackTrace stackTrace) {
      if (identical(_lessonCheckInFlight, completer.future)) {
        _lessonCheckInFlight = null;
      }
      completer.completeError(error, stackTrace);
    });
    return completer.future;
  }

  Future<void> _checkUpcomingLessonsInner() async {
    final s = _settingsBox;
    if (s != null && (!s.studyRemindersEnabled || !s.lessonNotificationsEnabled)) return;
    if (_plannerService == null) return;
    try {
      final lessonsResult = await _plannerService.getScheduledLessons();
      // Disposed while the read was in flight: drop the result instead of
      // notifying from a scheduler whose owner has torn it down.
      if (_disposed) return;
      final lessons = lessonsResult.data ?? [];
      final now = DateTime.now();
      // Merge keys persisted by a previous process: after a restart inside
      // the 30-minute window the in-memory set is empty, so without this the
      // same lesson is re-notified with a fresh id and stacks in the shade
      // (#1579).
      _notifiedLessonKeys.addAll(_readPersistedNotifiedLessonKeys());
      for (final lesson in lessons) {
        if (_disposed) return;
        // Dedupe is per window: the key carries the start time, so a
        // rescheduled lesson (same id, new start) is a new key and can
        // be reminded again when its new window arrives.
        final lessonKey = '${lesson.id}|${lesson.startTime.millisecondsSinceEpoch}';
        if (lesson.completed || lesson.endTime != null) {
          // The lesson is over; stop tracking it so a lesson that is
          // rescheduled into a future window can be reminded about again.
          _forgetNotifiedLesson(lesson.id);
          continue;
        }
        // Skip lessons whose upcoming-lesson reminder is already armed as
        // an OS-level one-shot alarm (see PlannerService._armLessonReminder).
        // The OS alarm fires while the app is backgrounded/terminated and
        // the foreground timer would otherwise double-fire.
        if (lesson.reminderScheduled) {
          _forgetNotifiedLesson(lesson.id);
          continue;
        }
        final diff = lesson.startTime.difference(now);
        if (diff.inMinutes <= 0) {
          // The reminder window has passed; drop the key so the
          // tracked set does not grow without bound.
          _forgetNotifiedLesson(lesson.id);
          continue;
        }
        if (diff.inMinutes > 30) {
          // Outside the window (e.g. just rescheduled hours ahead):
          // drop any key from the previous window so the tracked set
          // stays bounded and the lesson is reminded afresh when it
          // re-enters the window.
          _forgetNotifiedLesson(lesson.id);
          continue;
        }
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
      // Keep the dedupe set bounded: drop keys that no longer match a
      // lesson inside the current reminder window (started, completed,
      // deleted or rescheduled away). A lesson that re-enters the window
      // later gets a fresh key and is reminded again.
      final activeKeys = <String>{
        for (final lesson in lessons)
          if (!lesson.completed &&
              lesson.endTime == null &&
              !lesson.reminderScheduled &&
              lesson.startTime.difference(now).inMinutes > 0 &&
              lesson.startTime.difference(now).inMinutes <= 30)
            '${lesson.id}|${lesson.startTime.millisecondsSinceEpoch}',
      };
      _notifiedLessonKeys.removeWhere((key) => !activeKeys.contains(key));
      await _persistNotifiedLessonKeys();
    } catch (e) {
      _logger.w('Failed to check upcoming lessons: $e');
    }
  }

  Future<void> _sendOverworkNudges(String studentId) async {
    if (!_isNotificationEnabled('overwork')) {
      _logger.d('Overwork nudges disabled by user preferences');
      return;
    }
    try {
      final nudgesResult = await getOverworkNudge(studentId);
      if (nudgesResult.isFailure) {
        _logger.w('Failed to load overwork nudges: ${nudgesResult.error}');
        return;
      }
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

  /// Resolves a machine topic id to its human-readable topic title for
  /// notification text (#2067). Falls back to the id itself when the topic
  /// cannot be looked up (repository unavailable, read failure or missing
  /// topic) so a notification is never rendered with empty text.
  Future<String> _resolveTopicTitle(String topicId) async {
    final repo = _topicRepository;
    if (repo == null) return topicId;
    try {
      final result = await repo.get(topicId);
      if (result.isFailure) {
        _logger.w('Failed to resolve topic title for $topicId: ${result.error}');
        return topicId;
      }
      final title = result.data?.title.trim() ?? '';
      return title.isEmpty ? topicId : title;
    } catch (e) {
      _logger.w('Failed to resolve topic title for $topicId: $e');
      return topicId;
    }
  }

  Future<void> _sendRevisionNudges(String studentId) async {
    if (!_isNotificationEnabled('revision')) {
      _logger.d('Revision nudges disabled by user preferences');
      return;
    }
    try {
      final nudgesResult = await getRevisionNudges(studentId);
      if (nudgesResult.isFailure) {
        _logger.w('Failed to load revision nudges: ${nudgesResult.error}');
        return;
      }
      final nudges = nudgesResult.data ?? [];
      // Persist high-severity revision nudges first (#1866): the shared
      // daily cap is enforced in EngagementNudgeRepository.create, so
      // ordering here decides which nudges win when the budget is short.
      int severityRank(EngagementNudgeModel nudge) => switch (nudge.severity) {
            'high' => 2,
            'medium' => 1,
            _ => 0,
          };
      nudges.sort((a, b) => severityRank(b).compareTo(severityRank(a)));
      for (final nudge in nudges) {
        final createResult = await _nudgeRepository.create(nudge);
        if (createResult.isFailure) {
          _logger.w('Failed to persist revision nudge', createResult.error);
          continue;
        }
        if (nudge.topicId != null) {
          final days = nudge.dayCount ?? 3;
          final topicId = nudge.topicId!;
          // The body shows the topic title, but the payload keeps the id
          // for tap routing (#2067).
          final notifResult = await _notificationService.showRevisionNudge(
            id: _notificationIdCounter++,
            topicName: await _resolveTopicTitle(topicId),
            daysSinceLastPractice: days,
            topicId: topicId,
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
      if (nudgesResult.isFailure) {
        _logger.w('Failed to load plan adjustment nudges: ${nudgesResult.error}');
        return;
      }
      final nudges = nudgesResult.data ?? [];
      for (final nudge in nudges) {
        final createResult = await _nudgeRepository.create(nudge);
        if (createResult.isFailure) {
          _logger.w('Failed to persist plan adjustment nudge', createResult.error);
          continue;
        }
        final days = nudge.dayCount ?? 3;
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
      if (weakResult.isFailure) {
        _logger.w('Failed to load weak topics for nudge: ${weakResult.error}');
        return;
      }
      if (weakResult.isSuccess && weakResult.data!.isNotEmpty) {
        // The notification joins up to three weak topics into its body, so
        // each machine id is resolved to its title first (#2067); an
        // unresolvable topic falls back to its id.
        final weakTopicNames = <String>[];
        for (final state in weakResult.data!) {
          weakTopicNames.add(await _resolveTopicTitle(state.topicId));
        }
        final notifResult = await _notificationService.showLowMasteryWarning(
          id: _notificationIdCounter++,
          weakTopics: weakTopicNames,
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
      if (deviation.isFailure) {
        _logger.w('Failed to check plan adherence: ${deviation.error}');
        return;
      }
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
      if (allResult.isFailure) {
        _logger.w('Failed to load sessions for stale-session finalization: ${allResult.error}');
        return;
      }
      final sessions = allResult.data ?? [];
      final now = DateTime.now();
      final cutoff = now.subtract(const Duration(hours: 24));
      for (final session in sessions) {
        // Only sessions that actually started are orphans. A planned
        // lesson that was missed (`endTime == null`, never started) must
        // be left for the missed-lessons workflow
        // (`PlannerService.getMissedLessons` / `dismissAllMissed`), which
        // requires `endTime == null` to surface it for rescheduling.
        if (session.status == SessionStatus.inProgress &&
            session.endTime == null &&
            !session.completed &&
            session.startTime.isBefore(cutoff)) {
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

  /// The overwork limit for today, in hours.
  ///
  /// The student's daily cap, when set, IS the overwork limit: the same cap
  /// already drives the mentor wellbeing service's overwork check and the
  /// focus timer's mid-session warning, so the proactive nudge must not
  /// contradict it with a fixed 4h threshold. `0` means no limit, in which
  /// case the fixed [Timeouts.overworkThresholdHours] default applies.
  double _overworkThresholdHours() {
    int capMinutes;
    try {
      capMinutes = _dailyCapMinutes();
    } catch (e) {
      _logger.w('Failed to read daily cap for overwork nudge, using default threshold: $e');
      capMinutes = 0;
    }
    return capMinutes > 0 ? capMinutes / 60 : Timeouts.overworkThresholdHours;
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
        final todayMsResult = await sessionRepo.getTodayDurationMs(studentId);
        if (todayMsResult.isFailure) {
          _logger.w('Failed to get today study duration for overwork nudge: ${todayMsResult.error}');
          return Result.failure(
            todayMsResult.error ?? 'Failed to get today study duration for overwork nudge',
          );
        }
        todayHours = (todayMsResult.data ?? 0) / 3600000;
      }

      if (todayHours > _overworkThresholdHours()) {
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
      if (weakResult.isFailure) {
        _logger.w('Failed to load topics needing review for revision nudges: ${weakResult.error}');
        return Result.failure(
          weakResult.error ?? 'Failed to load topics needing review for revision nudges',
        );
      }
      if (weakResult.isSuccess) {
        for (var i = 0; i < weakResult.data!.length; i++) {
          final state = weakResult.data![i];
          // Calendar-day count: elapsed-time `difference().inDays`
          // truncates a 23h/25h DST day, so a 3-calendar-day gap
          // can compute as 2 days and suppress the revision nudge.
          final daysSince = _calendarDayDiff(now, state.lastAttempt);
          if (daysSince >= 3) {
            nudges.add(EngagementNudgeModel(
              // The topic discriminator (and loop index, in case a topic
              // repeats) keeps ids distinct within one synchronous run:
              // millisecond + studentId alone collides, and the Hive
              // box keyed by id would keep only the last nudge.
              id: 'revision_${DateTime.now().millisecondsSinceEpoch}_${studentId}_${state.topicId}_$i',
              studentId: studentId,
              nudgeType: NudgeType.revision.name,
              message: _l10n.nudgeRevision(daysSince, state.topicId),
              severity: daysSince >= 7 ? NudgeSeverity.high.name : NudgeSeverity.low.name,
              topicId: state.topicId,
              dayCount: daysSince,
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
      if (consecutiveLowResult.isFailure) {
        _logger.w('Failed to load consecutive low-adherence days for plan adjustment nudge: ${consecutiveLowResult.error}');
        return Result.failure(
          consecutiveLowResult.error ?? 'Failed to load consecutive low-adherence days for plan adjustment nudge',
        );
      }
      final consecutiveLow = consecutiveLowResult.data ?? 0;
      if (consecutiveLow >= 3) {
        nudges.add(EngagementNudgeModel(
          id: 'plan_${DateTime.now().millisecondsSinceEpoch}_$studentId',
          studentId: studentId,
          nudgeType: NudgeType.planAdjustment.name,
          message: _l10n.nudgePlanAdjustment(consecutiveLow),
          severity: NudgeSeverity.medium.name,
          dayCount: consecutiveLow,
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
      if (statsResult.isFailure || statsResult.data == null) {
        _logger.w(
          'Failed to load overall stats for weekly digest: ${statsResult.error ?? 'missing stats'}',
        );
        return Result.failure(
          statsResult.error ?? 'Failed to load overall stats for weekly digest',
        );
      }
      final stats = statsResult.data!;
      final accuracy = stats['accuracy'] as int? ?? 0;
      final rawHours = (stats['totalStudyTimeHours'] as num?)?.toDouble() ?? 0.0;
      final localeName = _l10n.localeName;
      final totalHours = formatDecimal(rawHours, localeName, minFractionDigits: 1, maxFractionDigits: 1);
      final weeklyActivity = stats['weeklyActivity'] as int? ?? 0;
      final badgesResult = await _tracker.getBadges(studentId);
      if (badgesResult.isFailure || badgesResult.data == null) {
        _logger.w(
          'Failed to load badges for weekly digest: ${badgesResult.error ?? 'missing badges'}',
        );
        return Result.failure(
          badgesResult.error ?? 'Failed to load badges for weekly digest',
        );
      }
      final badges = badgesResult.data!;
      final weakResult = await _masteryService.getWeakTopics(studentId);
      if (weakResult.isFailure || weakResult.data == null) {
        _logger.w(
          'Failed to load weak topics for weekly digest: ${weakResult.error ?? 'missing weak topics'}',
        );
        return Result.failure(
          weakResult.error ?? 'Failed to load weak topics for weekly digest',
        );
      }
      final weakCount = weakResult.data!.length;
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

  Future<DateTime?> _readDailyCheckLastRun() async {
    if (_lastDailyCheckRunAt != null) return _lastDailyCheckRunAt;
    try {
      final box = Hive.isBoxOpen(HiveBoxNames.settings)
          ? Hive.box(HiveBoxNames.settings)
          : await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      final raw = box.get(_dailyCheckLastRunKey) as String?;
      final parsed = raw != null ? DateTime.tryParse(raw) : null;
      _lastDailyCheckRunAt = parsed;
      return parsed;
    } catch (e) {
      _logger.w('Failed to read daily check last-run baseline: $e');
      return null;
    }
  }

  Future<void> _persistDailyCheckLastRun(DateTime at) async {
    _lastDailyCheckRunAt = at;
    try {
      final box = Hive.isBoxOpen(HiveBoxNames.settings)
          ? Hive.box(HiveBoxNames.settings)
          : await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      await box.put(_dailyCheckLastRunKey, at.toIso8601String());
    } catch (e) {
      // Hive unavailable (unit tests / storage failure): the in-memory
      // baseline still prevents duplicate batches for this app session.
      _logger.w('Failed to persist daily check last-run baseline: $e');
    }
  }

  /// Terminal teardown: cancels every timer, resets the initialized flag,
  /// and detaches any in-flight lesson check so its result is dropped
  /// (see the `_disposed` guards in [_checkUpcomingLessonsInner]) instead
  /// of notifying after the owner has gone away. The scheduler cannot be
  /// re-initialized afterwards; create a new instance.
  void dispose() {
    _disposed = true;
    _isInitialized = false;
    _dailyTimer?.cancel();
    _dailyTimer = null;
    _eveningTimer?.cancel();
    _eveningTimer = null;
    _lessonCheckTimer?.cancel();
    _lessonCheckTimer = null;
    _lessonCheckInFlight = null;
    _notifiedLessonKeys.clear();
  }
}

// NudgeType and NudgeSeverity are imported from engagement_nudge_model.dart
