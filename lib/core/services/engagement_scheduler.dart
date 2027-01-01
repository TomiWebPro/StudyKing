import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/constants/notification_ids.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import '../utils/logger.dart';
import '../utils/clock.dart';
import '../utils/prelesson_nudge_id.dart';
import '../utils/string_extensions.dart';
import '../utils/time_utils.dart';
import '../utils/study_time.dart';
import '../errors/result.dart';
import '../../l10n/generated/app_localizations.dart';
import '../services/study_progress_tracker.dart';
import '../services/display_name_resolver.dart';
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

/// Whether [studentId] identifies a real persisted student.
///
/// Empty ids (the persisted id has not loaded yet, or the read failed) and
/// the legacy fabricated `'default'` id are not usable: nudges created
/// under them would be silently attributed to a student that does not
/// exist, so the scheduler must refuse to run instead of minting an id.
bool isUsableSchedulerStudentId(String? studentId) {
  final normalized = studentId?.normalized ?? '';
  return normalized.isNotEmpty && normalized != 'default';
}

class EngagementSchedulerConfig {
  final int checkHour;
  final int checkMinute;
  final int eveningCheckHour;
  final int eveningCheckMinute;

  /// The persisted student id the scheduler attributes nudges to.
  ///
  /// Empty means no usable id was available when this config was built;
  /// the scheduler refuses to create nudges in that state (see
  /// [isUsableSchedulerStudentId]) rather than falling back to a
  /// fabricated id.
  final String studentId;

  const EngagementSchedulerConfig({
    this.checkHour = 9,
    this.checkMinute = 0,
    this.eveningCheckHour = 21,
    this.eveningCheckMinute = 0,
    this.studentId = '',
  });

  /// Whether [studentId] identifies a real persisted student.
  bool get hasUsableStudentId => isUsableSchedulerStudentId(studentId);

  /// Delay until the next morning check, measured from [now].
  ///
  /// [now] is passed in (the scheduler supplies its injected [Clock]) rather
  /// than read from `DateTime.now()`, so tests can pin the check time (#479).
  Duration nextCheckDelay(DateTime now) =>
      _delayUntilNextOccurrence(now, checkHour, checkMinute);

  /// Delay until the next end-of-day check. At 21:00 today's study
  /// duration is meaningful, so the overwork signal — which cannot fire
  /// at the 09:00 morning check when today's total is still ~0 — is
  /// evaluated there instead.
  /// Delay until the next evening check, measured from [now]. See
  /// [nextCheckDelay] for why [now] is injected.
  Duration nextEveningCheckDelay(DateTime now) =>
      _delayUntilNextOccurrence(now, eveningCheckHour, eveningCheckMinute);

  /// Elapsed delay until the next wall-clock [hour]:[minute].
  ///
  /// The target is computed with calendar-day arithmetic via
  /// [nextDailyOccurrence], so after a DST transition the check still fires
  /// at the configured wall-clock time instead of an hour off (#479).
  static Duration _delayUntilNextOccurrence(DateTime now, int hour, int minute) {
    return nextDailyOccurrence(now, hour, minute).difference(now);
  }
}

/// Single-flight wrapper for one daily check (morning or evening).
///
/// The 09:00/21:00 timers invoke their checks unawaited and the settings
/// tile can invoke the same check manually, so without a guard two runs
/// race the check-then-await-then-create sequence of every nudge sender:
/// both can observe "no nudge yet" and each persist + notify the same
/// signal (#2363). Overlapping callers share the in-flight future (and
/// its Result) instead of starting a second run, mirroring the
/// `_lessonCheckInFlight` guard for lessons.
class _InFlightCheck {
  Future<Result<void>>? _inFlight;

  /// Whether a run is currently in flight.
  bool get isRunning => _inFlight != null;

  /// Runs [check] unless one is already in flight, in which case the
  /// in-flight future is returned to every caller.
  Future<Result<void>> run(Future<Result<void>> Function() check) {
    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;
    final completer = Completer<Result<void>>();
    final future = completer.future;
    _inFlight = future;
    // Future.sync turns a synchronous throw into a failed future so the
    // guard is always released by the handlers below.
    unawaited(Future<Result<void>>.sync(check).then((result) {
      if (identical(_inFlight, future)) _inFlight = null;
      completer.complete(result);
    }, onError: (Object error, StackTrace stackTrace) {
      if (identical(_inFlight, future)) _inFlight = null;
      completer.completeError(error, stackTrace);
    }));
    return future;
  }

  /// Drops the in-flight reference (disposal): awaiters of the old future
  /// still receive its result, but new callers start a fresh run.
  void reset() => _inFlight = null;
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

  /// Resolves entity ids to display names for user-facing nudge and
  /// notification text. Optional: when absent the raw id is kept (the
  /// previous behavior), which only unit tests rely on - production wiring
  /// always provides it.
  final DisplayNameResolver? _displayNameResolver;
  final EngagementSchedulerConfig _config;
  AppLocalizations _l10n;
  SettingsBox? _settingsBox;
  final   PlannerService? _plannerService;
  /// Proactive mentor used by the daily check. Mutable (not a constructor
  /// snapshot) so a key saved/rotated after startup can replace it in the
  /// same session via [updateMentorService] (#1127).
  MentorService? _mentorService;
  final SpacedRepetitionService? _spacedRepetitionService;
  final ProactiveEngagementTriggers? _proactiveTriggers;
  final Clock _clock;

  Timer? _proactiveTimer;
  Duration? _proactiveInterval;
  final Set<String> _sentProactiveKeys = {};

  /// Reads the student's configured daily study cap in minutes
  /// (0 = no limit). Defaults to [SettingsService.getDailyCapMinutes];
  /// injectable so unit tests can exercise the cap-aware overwork
  /// threshold without a Hive settings box.
  final int Function() _dailyCapMinutes;

  /// Reads the persisted wellbeing reminders (bedtime/break/pacing).
  /// Defaults to [SettingsService.getWellbeingReminders]; injectable so
  /// unit tests can exercise the alarm sync without a Hive settings box.
  final List<Map<String, dynamic>> Function() _wellbeingReminders;

  Timer? _dailyTimer;
  Timer? _eveningTimer;
  Timer? _lessonCheckTimer;

  /// The init attempt currently running, if any. Single-flight: concurrent
  /// [init] callers share one attempt instead of racing the same boxes.
  Future<Result<void>>? _initFuture;

  /// Result of the last completed init attempt. [isInitialized] is derived
  /// from it, so an attempt that failed or threw can never report the
  /// scheduler as ready; the next [init] runs the full sequence again.
  Result<void>? _initResult;

  bool _disposed = false;

  /// Whether [init] has completed successfully and the scheduler has not
  /// been disposed.
  bool get isInitialized => _initResult?.isSuccess == true && !_disposed;

  /// Whether [dispose] has been called. Disposal is terminal: a disposed
  /// scheduler cancels every timer, drops in-flight work, and [init]
  /// refuses to restart it.
  bool get isDisposed => _disposed;

  /// Whether any scheduler timer is currently armed.
  bool get hasActiveTimers =>
      _dailyTimer != null || _eveningTimer != null || _lessonCheckTimer != null;
  /// Next value of the rolling scheduler notification counter. Kept
  /// band-relative (see [NotificationIdCategory.scheduler]); loaded from the
  /// settings box on first use and advanced on every allocation.
  int _notificationIdCounter = 0;

  /// Whether the persisted counter has been loaded into
  /// [_notificationIdCounter] yet.
  bool _notificationCounterLoaded = false;

  /// Set when the welcome-back nudge for a missed period could not be
  /// persisted: `scheduler_last_run` keeps its old value so the next launch
  /// retries, even if a daily check runs in this launch (#316).
  bool _welcomeBackPending = false;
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

  /// Future of the proactive send currently running, if any. The periodic
  /// timer, the morning check and the settings "run now" action can all
  /// invoke [sendProactiveTriggerNudges] concurrently; without this guard
  /// two overlapping runs both pass the dedupe check before either records
  /// its key and stack duplicate persisted nudges + notifications (same
  /// race class as [_lessonCheckInFlight]).
  Future<Result<void>>? _proactiveSendInFlight;

  /// Single-flight for [runDailyCheckCatchUpIfDue]: the daily timer, init
  /// and the app-resume hook can reach the catch-up concurrently before the
  /// per-day marker is persisted, and the morning batch would run twice
  /// (#3885). Overlapping callers share the in-flight run.
  Future<Result<void>>? _dailyCheckInFlight;

  /// Single-flight guards for the morning and evening checks (#2363).
  /// They are separate on purpose: the two checks evaluate disjoint
  /// signal sets, so sharing one guard would let an evening run triggered
  /// while the morning run is in flight be swallowed (the overwork signal
  /// would never be evaluated that day).
  final _InFlightCheck _morningCheck = _InFlightCheck();
  final _InFlightCheck _eveningCheck = _InFlightCheck();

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

  /// Best display name for [topicId] in user-facing text.
  ///
  /// With a [DisplayNameResolver] wired the title is resolved and a
  /// missing/deleted topic or a failed read falls back to the localized
  /// "unknown" label - an internal id is never shown. Without a resolver
  /// (unit tests that do not exercise text) the id is kept unchanged.
  Future<String> _topicDisplayName(String topicId) async {
    final resolver = _displayNameResolver;
    if (resolver == null) return topicId;
    final result = await resolver.topicTitle(topicId);
    if (result.isFailure) {
      _logger.w(
        'Failed to resolve topic display name for "$topicId"',
        result.error,
      );
      return _l10n.unknown;
    }
    return result.data ?? _l10n.unknown;
  }

  /// The daily-reminder spec last successfully applied to the OS alarm.
  ///
  /// The alarm captures localized text at scheduling time, so include the
  /// locale alongside the resolved zone id, local wall-clock time and
  /// the enabled flag: flutter_local_notifications binds the repeating alarm
  /// to the zone it was armed in, so the same time in a new zone is a
  /// different schedule that must be re-armed (#1576). The DST policy is
  /// fixed (repeat at the same wall-clock time via
  /// `DateTimeComponents.time`), so it is not a separate field.
  ({
    bool enabled,
    int hour,
    int minute,
    String zoneId,
    String locale,
  })? _lastAppliedDailyReminder;

  /// Future of the daily-reminder sync currently running, if any, and whether
  /// another sync was requested while it ran. Together they serialize
  /// overlapping [updateSettings] calls instead of letting them race their
  /// platform arm/cancel calls (#1577).
  Future<Result<void>>? _dailyReminderSyncInFlight;
  bool _dailyReminderSyncPending = false;

  /// The wellbeing-reminder spec last successfully applied to the OS alarms:
  /// one entry per armed reminder type, sorted by its stable notification id,
  /// with the resolved zone id. Recorded only after every arm/cancel of the
  /// sync succeeded, so a transient failure is retried by the next
  /// [updateSettings] instead of being cached as applied.
  List<({String type, int hour, int minute, String zoneId})>?
      _lastAppliedWellbeingReminders;

  /// The effective lesson-reminder setting last applied to the lesson OS
  /// alarms (#314). Null until the first reconcile, so a settings box that
  /// arrives at startup (or after a resume) always reconciles once.
  bool? _lastAppliedLessonReminder;

  /// Settings-box key holding the ISO timestamp of the last delivered weekly
  /// digest. Persisting it (rather than keeping a process-local field) means a
  /// restarted app does not re-send the same week's digest on every launch.
  static const String _weeklyDigestLastSentKey = 'weekly_digest_last_sent';

  /// Settings-box key holding the ISO timestamp of the last completed
  /// morning nudge batch. The 09:00 timer fires only while the app runs, so
  /// a launch after the check time must catch the batch up once; persisting
  /// the date keeps a same-day relaunch from duplicating it. The evening
  /// check keeps its own marker (see [_eveningCheckLastRunKey]) so a morning
  /// run cannot mask it.
  static const String _dailyCheckLastRunKey = 'daily_check_last_run';

  /// Settings-box key holding the ISO timestamp of the last completed
  /// evening check. Separate from [_dailyCheckLastRunKey] because the two
  /// checks evaluate disjoint signals: a morning run must not skip the
  /// overwork evaluation when the app is reopened after 21:00 (#3383).
  static const String _eveningCheckLastRunKey =
      'daily_evening_check_last_run';

  /// Settings-box key holding the ISO timestamp of the last scheduler
  /// activity. Refreshed by the daily/evening checks (not only at
  /// startup) so a long-running app does not report its whole uptime
  /// as absence on the next launch.
  static const String _schedulerLastRunKey = 'scheduler_last_run';

  /// Settings-box key holding the next rolling notification id counter.
  /// Persisting it means a relaunched app continues the sequence instead of
  /// overwriting the notifications armed by the previous run (#477).
  static const String _notificationCounterKey = 'notification_id_counter';

  /// How long persisted engagement nudges are kept. `deleteOld` prunes the
  /// Hive box at startup so it stays bounded instead of growing forever
  /// (#475); 30 days keeps a full month of history for the nudge list.
  static const int _nudgeRetentionDays = 30;

  /// In-memory mirror of [_weeklyDigestLastSentKey], also used as the baseline
  /// when Hive is unavailable (e.g. unit tests without a settings box).
  DateTime? _lastWeeklyDigestSentAt;

  /// In-memory mirror of [_dailyCheckLastRunKey], also used as the baseline
  /// when Hive is unavailable (e.g. unit tests without a settings box).
  DateTime? _lastDailyCheckRunAt;

  /// In-memory mirror of [_eveningCheckLastRunKey], also used as the baseline
  /// when Hive is unavailable (e.g. unit tests without a settings box).
  DateTime? _lastEveningCheckRunAt;

  EngagementScheduler({
    required StudyProgressTracker tracker,
    required MasteryGraphService masteryService,
    NotificationService? notificationService,
    EngagementNudgeRepository? nudgeRepository,
    PlanAdherenceRepository? adherenceRepository,
    PlanAdherenceOrchestrator? planOrchestrator,
    SessionRepository? sessionRepository,
    DisplayNameResolver? displayNameResolver,
    EngagementSchedulerConfig? config,
    required AppLocalizations l10n,
    SettingsBox? settingsBox,
    PlannerService? plannerService,
    MentorService? mentorService,
    SpacedRepetitionService? spacedRepetitionService,
    ProactiveEngagementTriggers? proactiveTriggers,
    Clock? clock,
    int Function()? dailyCapMinutes,
    List<Map<String, dynamic>> Function()? wellbeingReminders,
    bool Function(DateTime now)? isQuietHours,
  })  :         _tracker = tracker,
        _isQuietHours = isQuietHours,
        _masteryService = masteryService,
        _notificationService = notificationService ?? NotificationService(),
        _nudgeRepository = nudgeRepository ?? EngagementNudgeRepository(),
        _adherenceRepository = adherenceRepository ?? PlanAdherenceRepository(),
        _planOrchestrator = planOrchestrator,
        _sessionRepository = sessionRepository,
        _displayNameResolver = displayNameResolver,
        _config = config ?? const EngagementSchedulerConfig(),
        _l10n = l10n,
        _settingsBox = settingsBox,
        _plannerService = plannerService,
        _mentorService = mentorService,
        _spacedRepetitionService = spacedRepetitionService,
        _proactiveTriggers = proactiveTriggers,
        _clock = clock ?? SystemClock(),
        _dailyCapMinutes = dailyCapMinutes ?? SettingsService.getDailyCapMinutes,
        _wellbeingReminders =
            wellbeingReminders ?? SettingsService.getWellbeingReminders;

  /// The student's quiet-hours window. Lesson reminders and reminders the
  /// student set themselves are explicit commitments and ignore it.
  final bool Function(DateTime now)? _isQuietHours;
  Future<void>? _redeliveryInFlight;

  bool get _inQuietHours => _isQuietHours?.call(_clock.now()) ?? false;

  Future<void> _setDeliveryPending(String nudgeId, bool pending) async {
    final result =
        await _nudgeRepository.setDeliveryPending(nudgeId, pending);
    if (result.isFailure) {
      _logger.w('Failed to record delivery of nudge $nudgeId', result.error);
    }
  }

  /// The one delivery path for a persisted nudge: quiet hours hold it and a
  /// failed post keeps it owed, so a later check delivers it (#2880, #2881).
  Future<void> _deliverNudge(
    String nudgeId,
    Future<Result<void>> Function() show, {
    bool wasPending = false,
  }) async {
    if (_inQuietHours) {
      if (!wasPending) await _setDeliveryPending(nudgeId, true);
      return;
    }
    final result = await show();
    if (result.isFailure) {
      _logger.w('Failed to show nudge notification: ${result.error}');
      if (!wasPending) await _setDeliveryPending(nudgeId, true);
    } else if (wasPending) {
      await _setDeliveryPending(nudgeId, false);
    }
  }

  Future<Result<void>> _showNudge(EngagementNudgeModel nudge) async {
    final cause = nudge.id.split('_').first;
    final topicId = nudge.topicId;
    final hours = nudge.hoursStudied;
    if (cause == 'proactive') return _notifyProactiveNudge(nudge, const {});
    if (cause == 'overwork' && hours != null) {
      return _notificationService.showOverworkWarning(
        id: await _nextNotificationId(),
        hoursStudied: hours,
      );
    }
    if (cause == 'revision' && topicId != null) {
      // The body shows the topic title, but the payload keeps the id for
      // tap routing (#2067).
      final topicName = await _topicDisplayName(topicId);
      return _notificationService.showRevisionNudge(
        id: await _nextNotificationId(),
        topicName: topicName,
        daysSinceLastPractice: nudge.dayCount ?? 3,
        topicId: topicId,
      );
    }
    if (cause == 'plan') {
      return _notificationService.showPlanAdjustmentSuggestion(
        id: await _nextNotificationId(),
        consecutiveLowDays: nudge.dayCount ?? 3,
      );
    }
    if (cause == 'weak' && topicId != null) {
      final names = <String>[];
      for (final id in topicId.split(',')) {
        names.add(await _topicDisplayName(id));
      }
      return _notificationService.showLowMasteryWarning(
        id: await _nextNotificationId(),
        weakTopics: names,
      );
    }
    return _notificationService.showMentorMessage(
      id: await _nextNotificationId(),
      title: _l10n.mentorCheckIn,
      body: nudge.message.truncateGraphemes(120),
    );
  }

  /// Posts the notifications still owed from the last 24 hours.
  Future<void> _redeliverPendingNudges() {
    return _redeliveryInFlight ??= _redeliverPendingNudgesInner()
        .whenComplete(() => _redeliveryInFlight = null);
  }

  Future<void> _redeliverPendingNudgesInner() async {
    if (_disposed || _inQuietHours) return;
    try {
      final result = await _nudgeRepository.getByStudent(_config.studentId);
      if (result.isFailure) {
        _logger.w('Failed to load undelivered nudges', result.error);
        return;
      }
      final cutoff = _clock.now().subtract(const Duration(hours: 24));
      for (final nudge in result.requireData()) {
        if (!nudge.deliveryPending || nudge.sentAt.isBefore(cutoff)) continue;
        if (!(_settingsBox?.allowsNudge(nudge.nudgeType, nudgeId: nudge.id) ??
            true)) {
          continue;
        }
        await _deliverNudge(nudge.id, () => _showNudge(nudge),
            wasPending: true);
      }
    } catch (e) {
      _logger.w('Failed to deliver pending nudges', e);
    }
  }

  Future<Result<void>> updateSettings(SettingsBox settingsBox) async {
    _settingsBox = settingsBox;
    final dailyResult = await _syncDailyReminderSchedule();
    await _syncLessonReminderSchedule();
    await _syncWellbeingReminderSchedule();
    return dailyResult;
  }

  /// Applies [settingsBox] for toggle gating without touching alarms.
  ///
  /// The scheduler owns the daily-reminder alarm (see
  /// [_syncDailyReminderSchedule]); manual "check nudges now" runs must
  /// respect the toggles without re-registering or cancelling that alarm, so
  /// they sync through this side-effect-free snapshot.
  Result<void> applySettingsSnapshot(SettingsBox settingsBox) {
    _settingsBox = settingsBox;
    return Result.success(null);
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
  /// The master [SettingsBox.studyRemindersEnabled] flag is part of the
  /// spec, so turning notifications off cancels the already-armed alarm
  /// instead of leaving it firing, and turning them back on re-registers
  /// it at the persisted time.
  ///
  /// The master "study reminders" switch is part of the armed spec: it
  /// only hides the sub-toggles in the settings UI while
  /// [SettingsBox.dailyReminderEnabled] stays persisted `true`, so the
  /// spec must AND the two together — otherwise flipping the master
  /// switch off leaves a stale armed alarm behind.
  ///
  /// Settings flow through [updateSettings] both at app startup
  /// (re-registering the alarm after a reboot cleared it), on every
  /// settings change (so flipping the toggle on or off takes effect
  /// immediately) and on app resume (so a timezone change while the app was
  /// running re-arms the alarm in the new zone, #1576). The last-applied
  /// reminder spec is tracked so unrelated settings updates do not
  /// re-register the alarm. The spec is recorded only after the arm/cancel
  /// succeeds and only while it is still the current spec: a transient
  /// failure leaves the previous value (or null) in place so the next
  /// [updateSettings] with an unchanged spec retries instead of treating the
  /// failed sync as applied.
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
    unawaited(_runDailyReminderSyncLoop().then((result) {
      _dailyReminderSyncInFlight = null;
      completer.complete(result);
    }, onError: (Object error, StackTrace stackTrace) {
      _dailyReminderSyncInFlight = null;
      completer.complete(Result.failure(error.toString()));
    }));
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

  /// The reminder spec the persisted settings currently describe (without
  /// the zone, which [_applyDailyReminderSpec] resolves before its dedupe
  /// check), or null when no settings box has been applied yet.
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
    final current = _currentDailyReminderSpec();
    if (current == null) return Result.success(null);
    // Resolve the zone BEFORE the dedupe check so a zone change re-arms the
    // alarm even when the time-of-day is unchanged (#1576). A disabled
    // reminder does not depend on the zone; the cancel below is zone-free.
    String zoneId = '';
    tz.Location? location;
    if (current.enabled) {
      final locationResult = await _notificationService.resolveLocalLocation();
      final resolved = locationResult.data;
      if (locationResult.isFailure || resolved == null) {
        _logger.w(
          'Failed to resolve local time zone for daily reminder: '
          '${locationResult.error ?? 'no location'}',
        );
        return Result.failure(
          locationResult.error ?? 'Failed to resolve local time zone',
        );
      }
      location = resolved;
      zoneId = resolved.name;
    }
    final localization = _l10n;
    final spec = (
      enabled: current.enabled,
      hour: current.hour,
      minute: current.minute,
      zoneId: zoneId,
      locale: current.enabled ? localization.localeName : '',
    );
    if (spec == _lastAppliedDailyReminder) return Result.success(null);
    try {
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
          title: localization.dailyReminderNotificationTitle,
          body: localization.dailyReminderNotificationBody,
          remindAt: TimeOfDay(hour: spec.hour, minute: spec.minute),
          payload: 'daily_reminder',
          location: location,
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
      if (_currentDailyReminderSpec() == current) {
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

  /// Keeps the OS wellbeing-reminder alarms (bedtime/break/pacing) in sync
  /// with the persisted reminders: every enabled entry owns exactly one
  /// repeating alarm at its `HH:MM`, and a disabled, removed or malformed
  /// entry leaves no alarm armed.
  ///
  /// The mentor tool only persists the reminders ([SettingsService]); this
  /// scheduler is the single delivery owner, so startup, resume and settings
  /// updates all reconcile the alarms through [updateSettings]. The applied
  /// spec is recorded only after every arm and cancel succeeded, so a
  /// transient failure is retried instead of being cached as applied.
  Future<void> _syncWellbeingReminderSchedule() async {
    if (_disposed) return;
    final stored = _wellbeingReminders();
    // Last entry per type wins, matching saveWellbeingReminder's replace
    // semantics; malformed types/times are skipped with a log.
    final enabledByType = <String, TimeOfDay>{};
    final storedTypes = <String>{};
    for (final reminder in stored) {
      final type = reminder['reminderType'];
      if (type is! String ||
          !NotificationIds.wellbeingReminderTypeIds.containsKey(type)) {
        _logger.w('Skipping wellbeing reminder with unknown type: $reminder');
        continue;
      }
      storedTypes.add(type);
      if (reminder['enabled'] != true) {
        enabledByType.remove(type);
        continue;
      }
      final time = _parseWellbeingTime(reminder['time']);
      if (time == null) {
        _logger.w('Skipping wellbeing reminder with invalid time: $reminder');
        enabledByType.remove(type);
        continue;
      }
      enabledByType[type] = time;
    }

    String zoneId = '';
    tz.Location? location;
    if (enabledByType.isNotEmpty) {
      final locationResult = await _notificationService.resolveLocalLocation();
      final resolved = locationResult.data;
      if (locationResult.isFailure || resolved == null) {
        _logger.w(
          'Failed to resolve local time zone for wellbeing reminders: '
          '${locationResult.error ?? 'no location'}',
        );
        return;
      }
      location = resolved;
      zoneId = resolved.name;
    }

    // Canonical order (stable id order) so a reordered stored list is not
    // mistaken for a schedule change.
    final spec = <({String type, int hour, int minute, String zoneId})>[];
    for (final type in NotificationIds.wellbeingReminderTypeIds.keys) {
      final time = enabledByType[type];
      if (time == null) continue;
      spec.add((
        type: type,
        hour: time.hour,
        minute: time.minute,
        zoneId: zoneId,
      ));
    }
    if (_sameWellbeingSpec(spec, _lastAppliedWellbeingReminders)) return;

    try {
      _notificationService.setAppLocalizations(_l10n);
      final initResult = await _notificationService.init();
      if (initResult.isFailure) {
        _logger.w('NotificationService init failed: ${initResult.error}');
        return;
      }
      final armedTypes = {for (final entry in spec) entry.type};
      final previousByType = {
        for (final entry in _lastAppliedWellbeingReminders ?? const [])
          entry.type: entry,
      };
      final previouslyArmed = previousByType.keys.toSet();
      // Cancel entries the student turned off or removed. storedTypes covers
      // a fresh process (a disabled entry is still persisted);
      // previouslyArmed covers an entry deleted from the stored list while
      // its alarm was armed in this process.
      for (final type in {...storedTypes, ...previouslyArmed}) {
        if (armedTypes.contains(type)) continue;
        final id = NotificationIds.wellbeingReminderTypeIds[type];
        if (id == null) continue;
        final cancelResult = await _notificationService.cancelNotification(id);
        if (cancelResult.isFailure) {
          _logger.w(
            'Failed to cancel wellbeing reminder $type: '
            '${cancelResult.error}',
          );
          return;
        }
      }
      for (final entry in spec) {
        // Re-arm only entries that are new or changed (time or zone); an
        // unchanged alarm is already correct and must not be touched.
        final previous = previousByType[entry.type];
        if (previous != null &&
            previous.hour == entry.hour &&
            previous.minute == entry.minute &&
            previous.zoneId == entry.zoneId) {
          continue;
        }
        final scheduleResult =
            await _notificationService.showWellbeingReminder(
          id: NotificationIds.wellbeingReminderTypeIds[entry.type]!,
          title: _l10n.wellbeingReminderNotificationTitle,
          body: _wellbeingReminderBody(entry.type),
          remindAt: TimeOfDay(hour: entry.hour, minute: entry.minute),
          payload: 'wellbeing_${entry.type}',
          location: location,
        );
        if (scheduleResult.isFailure) {
          _logger.w(
            'Failed to schedule wellbeing reminder ${entry.type}: '
            '${scheduleResult.error}',
          );
          return;
        }
      }
      _lastAppliedWellbeingReminders = spec;
    } catch (e) {
      _logger.w('Failed to sync wellbeing reminder schedule', e);
    }
  }

  /// Parses a stored `HH:MM` wellbeing reminder time; null when malformed.
  static TimeOfDay? _parseWellbeingTime(Object? raw) {
    if (raw is! String) return null;
    final match = RegExp(r'^([01]?[0-9]|2[0-3]):([0-5][0-9])$').firstMatch(raw);
    if (match == null) return null;
    return TimeOfDay(
      hour: int.parse(match.group(1)!),
      minute: int.parse(match.group(2)!),
    );
  }

  /// Localized notification body for a wellbeing reminder [type].
  String _wellbeingReminderBody(String type) => switch (type) {
        'bedtime' => _l10n.wellbeingReminderBedtimeBody,
        'break' => _l10n.wellbeingReminderBreakBody,
        _ => _l10n.wellbeingReminderPacingBody,
      };

  static bool _sameWellbeingSpec(
    List<({String type, int hour, int minute, String zoneId})> spec,
    List<({String type, int hour, int minute, String zoneId})>? applied,
  ) {
    if (applied == null || spec.length != applied.length) return false;
    for (var i = 0; i < spec.length; i++) {
      final a = spec[i];
      final b = applied[i];
      if (a.type != b.type ||
          a.hour != b.hour ||
          a.minute != b.minute ||
          a.zoneId != b.zoneId) {
        return false;
      }
    }
    return true;
  }

  /// Keeps lesson OS alarms in sync with the persisted lesson-notification
  /// setting (#314): on toggle-off the already-armed lesson alarms are
  /// cancelled and their flags cleared, on toggle-on upcoming lessons are
  /// re-armed.
  ///
  /// Runs through [updateSettings], which the app calls at startup, on every
  /// settings change and on resume. The applied setting is tracked so
  /// unrelated settings updates (theme, font, ...) or a resume with an
  /// unchanged setting do not re-run the sweep;
  /// a failed reconcile leaves the previous value so the next update retries.
  /// The startup [init] reconcile still repairs alarms the OS dropped (#476).
  Future<void> _syncLessonReminderSchedule() async {
    if (_disposed) return;
    final settings = _settingsBox;
    if (settings == null) return;
    final enabled =
        settings.studyRemindersEnabled && settings.lessonNotificationsEnabled;
    if (enabled == _lastAppliedLessonReminder) return;
    final planner = _plannerService;
    if (planner == null) return;
    final result = await planner.reconcileLessonReminders();
    if (result.isFailure) {
      _logger.w(
        'Failed to reconcile lesson reminders after a settings change: '
        '${result.error}',
      );
      return;
    }
    _lastAppliedLessonReminder = enabled;
    _logger.i(
      'Lesson reminders ${enabled ? 'enabled' : 'disabled'}: '
      '${result.data} alarm(s) reconciled',
    );
  }

  Future<Result<void>> updateLocalization(AppLocalizations l10n) async {
    final localeChanged = _l10n.localeName != l10n.localeName;
    _l10n = l10n;
    _planOrchestrator?.updateLocalization(l10n);
    _tracker.updateLocalization(l10n);
    final triggers = _proactiveTriggers;
    if (triggers != null) {
      await triggers.updateLocalization(l10n);
    }
    if (localeChanged) await _syncDailyReminderSchedule();
    return Result.success(null);
  }

  Future<Result<void>> init() {
    if (_disposed) {
      return Future.value(
        Result.failure('EngagementScheduler has been disposed'),
      );
    }
    if (!_config.hasUsableStudentId) {
      _logger.w(
        'EngagementScheduler.init skipped: no usable persisted student id '
        '(empty or \'default\'); refusing to create nudges under a '
        'fabricated id',
      );
      return Future.value(
        Result.failure(
          'EngagementScheduler requires a usable persisted student id',
        ),
      );
    }
    final completed = _initResult;
    if (completed != null && completed.isSuccess) {
      return Future.value(completed);
    }
    final inFlight = _initFuture;
    if (inFlight != null) {
      return inFlight;
    }
    final attempt = _runInit();
    _initFuture = attempt;
    return attempt;
  }

  static const String _markerStudentKey = 'engagement_marker_student';

  /// The cadence markers describe one student; when another becomes active on
  /// this device they start over (#3934).
  Future<void> _resetMarkersOnStudentChange() async {
    try {
      final box = Hive.isBoxOpen(HiveBoxNames.settings)
          ? Hive.box(HiveBoxNames.settings)
          : await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      final owner = box.get(_markerStudentKey);
      if (owner == _config.studentId) return;
      if (owner != null) {
        await box.deleteAll([
          _weeklyDigestLastSentKey,
          _dailyCheckLastRunKey,
          _eveningCheckLastRunKey,
          _schedulerLastRunKey,
          SettingsService.mentorLastCheckinKey,
        ]);
      }
      await box.put(_markerStudentKey, _config.studentId);
    } catch (e, st) {
      _logger.w('Failed to check the owner of the engagement markers', e, st);
    }
  }

  /// Runs one full init attempt. The attempt is recorded in [_initFuture]
  /// while it runs and its outcome in [_initResult]: timers are armed only
  /// inside the success body, and a failed attempt is never cached as
  /// initialized, so callers can simply retry [init] (#315).
  Future<Result<void>> _runInit() async {
    try {
      await _resetMarkersOnStudentChange();
      final notifResult = await _notificationService.init();
      if (notifResult.isFailure) {
        _logger.w('NotificationService init failed: ${notifResult.error}');
      }
      // A failed nudge box open must not be cached as a successful init:
      // the prune and every later nudge write would silently no-op and the
      // original error would never surface (#315).
      final nudgeInitResult = await _nudgeRepository.init();
      if (nudgeInitResult.isFailure) {
        _logger.w(
          'EngagementNudgeRepository init failed: ${nudgeInitResult.error}',
        );
        final failure = Result<void>.failure(
          nudgeInitResult.error ?? 'EngagementNudgeRepository init failed',
          errorKind: nudgeInitResult.errorKind,
        );
        _initResult = failure;
        return failure;
      }
      // Bound the nudge box: without a caller, deleteOld never ran and the
      // box grew with every batch forever (#475).
      if (_nudgeRepository.isOpen) {
        final pruneResult = await _nudgeRepository.deleteOld(_nudgeRetentionDays);
        if (pruneResult.isFailure) {
          _logger.w('Failed to prune old engagement nudges: ${pruneResult.error}');
        }
      }
      // A failed adherence box open must not be masked as a successful
      // init: every later adherence read would fail and the original
      // error would never be surfaced (#1578).
      final adherenceInitResult = await _adherenceRepository.init();
      if (adherenceInitResult.isFailure) {
        _logger.w(
          'PlanAdherenceRepository init failed: ${adherenceInitResult.error}',
        );
        final failure = Result<void>.failure(
          adherenceInitResult.error ?? 'PlanAdherenceRepository init failed',
        );
        _initResult = failure;
        return failure;
      }
      await _backfillMissedChecks();
      await _autoFinalizeStaleSessions();
      // The OS can silently drop armed lesson alarms (force-stop, reboot,
      // revoked permission, iOS pending cap). Reconcile the persisted flags
      // before the foreground timer starts, so a lesson whose alarm is gone
      // gets the foreground reminder again instead of being skipped forever
      // (#476).
      await _reconcileLessonReminders();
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
      await armProactiveLessonReminders();
      final success = Result.success(null);
      _initResult = success;
      return success;
    } catch (e) {
      // A step after the timers are armed (e.g. proactive-lesson arming)
      // can still throw: cancel any timer this partial attempt armed so a
      // failed init leaves no checks running, and the retry starts from a
      // clean slate (#2269).
      _dailyTimer?.cancel();
      _dailyTimer = null;
      _eveningTimer?.cancel();
      _eveningTimer = null;
      _lessonCheckTimer?.cancel();
      _lessonCheckTimer = null;
      _logger.w('EngagementScheduler.init failed: $e');
      final failure = Result<void>.failure(e.toString());
      _initResult = failure;
      return failure;
    } finally {
      _initFuture = null;
    }
  }

  /// Allocates the next rolling notification id from
  /// [NotificationIdCategory.scheduler] and persists the advanced counter.
  ///
  /// The counter is persisted (not process-local) so a relaunch continues the
  /// sequence: a restarted app used to reuse the same low ids and overwrite
  /// the previous run's nudges (#477). When the settings box is unavailable
  /// (unit tests / storage failure) the in-memory counter still advances
  /// monotonically for this session.
  Future<int> _nextNotificationId() async {
    if (!_notificationCounterLoaded) {
      try {
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
        final stored = box.get(_notificationCounterKey);
        if (stored is int && stored >= 0) {
          _notificationIdCounter = stored & NotificationIdCategory.scheduler.mask;
        }
      } catch (e) {
        _logger.w('Failed to read notification id counter: $e');
      }
      _notificationCounterLoaded = true;
    }
    final id = NotificationIds.schedulerId(_notificationIdCounter);
    _notificationIdCounter =
        (_notificationIdCounter + 1) & NotificationIdCategory.scheduler.mask;
    try {
      final box = Hive.isBoxOpen(HiveBoxNames.settings)
          ? Hive.box(HiveBoxNames.settings)
          : await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      await box.put(_notificationCounterKey, _notificationIdCounter);
    } catch (e) {
      _logger.w('Failed to persist notification id counter: $e');
    }
    return id;
  }

  /// Advances the `scheduler_last_run` marker to now, so the next
  /// launch measures absence from the last activity (daily/evening
  /// check or startup), not from the last time the app was launched.
  Future<void> _persistSchedulerLastRun() async {
    // A failed welcome-back nudge must keep the old marker so the next
    // launch retries it; a daily check running later in this same launch
    // must not overwrite it (#316).
    if (_welcomeBackPending) return;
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
      // Only advance the marker when the welcome-back nudge for the missed
      // period was persisted (or none was due). Advancing it after a failed
      // create shrinks the next measured gap to 0-1 days and loses the
      // nudge forever instead of retrying it on the next launch (#316).
      var advanceMarker = true;

      if (lastRun != null) {
        // Calendar-day count: elapsed-time `difference().inDays`
        // truncates a 23h/25h DST day and would undercount the
        // days the user was away, delaying the welcome-back nudge.
        final missedDays = calendarDaysBetween(now, lastRun);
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
            _welcomeBackPending = true;
            advanceMarker = false;
          }
        }
      }

      if (advanceMarker) {
        await schedulerBox.put(schedulerBoxKey, now.toIso8601String());
      }
    } catch (e) {
      _logger.w('Failed to backfill missed scheduler checks: $e');
    }
  }

  /// Clears persisted `reminderScheduled` flags whose OS alarm the platform no
  /// longer holds (see [PlannerService.reconcileLessonReminders]).
  Future<void> _reconcileLessonReminders() async {
    final planner = _plannerService;
    if (planner == null) return;
    final result = await planner.reconcileLessonReminders();
    if (result.isFailure) {
      _logger.w('Lesson reminder reconciliation failed: ${result.error}');
    } else if ((result.data ?? 0) > 0) {
      _logger.i('Reconciled ${result.data} lesson reminder(s)');
    }
  }

  void _startLessonCheckTimer() {
    if (_disposed) return;
    _lessonCheckTimer?.cancel();
    _lessonCheckTimer = Timer.periodic(const Duration(minutes: 5), (_) async {
      await _checkUpcomingLessons();
    });
    unawaited(_checkUpcomingLessons());
  }

  void _scheduleDailyCheck() {
    if (_disposed) return;
    _dailyTimer?.cancel();
    _dailyTimer = Timer(_config.nextCheckDelay(_clock.now()), _runDailyChecks);
  }

  /// Arms the end-of-day timer. At 21:00 today's study duration is
  /// meaningful, so the today-based overwork signal — which cannot fire
  /// at the 09:00 morning check when today's total is still ~0 — is
  /// evaluated here. The morning and evening checks evaluate disjoint
  /// signal sets, so running both never double-notifies for one signal.
  void _scheduleEveningCheck() {
    if (_disposed) return;
    _eveningTimer?.cancel();
    _eveningTimer =
        Timer(_config.nextEveningCheckDelay(_clock.now()), _runEveningChecks);
  }

  Future<void> _runDailyChecks() async {
    _scheduleDailyCheck();
    // Route the foreground timer through the same persisted due-check as the
    // startup/resume path, so a timer tick and a catch-up can never both
    // deliver the batch for one day (#1723).
    await runDailyCheckCatchUpIfDue();
  }

  Future<void> _runEveningChecks() async {
    _scheduleEveningCheck();
    await _runEveningCheckIfDue();
  }

  /// Runs the evening check once per day at the first opportunity after its
  /// time has passed, and records the evening marker on success. Shared by
  /// the 21:00 timer and the startup/resume catch-up so the two can never
  /// both evaluate the overwork signal for one day (#3383).
  Future<void> _runEveningCheckIfDue() async {
    final now = _clock.now();
    if (!_isEveningCheckDue(now)) return;
    final lastRun = await _readEveningCheckLastRun();
    if (lastRun != null && calendarDaysBetween(now, lastRun) == 0) return;
    final result = await runEveningChecksNow();
    if (result.isSuccess) {
      await _persistEveningCheckLastRun(now);
    }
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

  /// The evening check time for [now] has passed once [now] reaches today's
  /// configured evening hour/minute. The overwork signal is only meaningful
  /// after the day's sessions, so the catch-up must not evaluate it in the
  /// morning even though the morning check is already due.
  bool _isEveningCheckDue(DateTime now) {
    final checkTime = DateTime(
      now.year,
      now.month,
      now.day,
      _config.eveningCheckHour,
      _config.eveningCheckMinute,
    );
    return !now.isBefore(checkTime);
  }

  /// Runs the daily nudge batch once when it is due but has not run yet (app
  /// launched or resumed after the check time). The morning and evening
  /// checks complete on separate per-day markers: a morning run must not
  /// mask the evening overwork evaluation when the app reopens after 21:00
  /// (#3383). Same-day relaunches do not duplicate either check; the timer
  /// paths are untouched and still fire while the app stays open.
  ///
  /// Public entry point for the app-resume hook. Returns a failure when the
  /// batch itself cannot run (e.g. the clock or persistence throws); the
  /// [init] caller ignores the result and keeps starting.
  Future<Result<void>> runDailyCheckCatchUpIfDue() async {
    final inFlight = _dailyCheckInFlight;
    if (inFlight != null) return inFlight;
    final future = _runDailyCheckCatchUpIfDueInner();
    _dailyCheckInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_dailyCheckInFlight, future)) {
        _dailyCheckInFlight = null;
      }
    }
  }

  Future<Result<void>> _runDailyCheckCatchUpIfDueInner() async {
    try {
      final now = _clock.now();
      if (!_isDailyCheckDue(now)) return Result.success(null);
      final lastRun = await _readDailyCheckLastRun();
      if (lastRun == null || calendarDaysBetween(now, lastRun) != 0) {
        await runMorningChecksNow();
      }
      await _runEveningCheckIfDue();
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
    final now = _clock.now();
    final lastCheckin = _getMentorLastCheckin();
    // Calendar-day arithmetic via the canonical helper: elapsed-time
    // `difference().inDays` truncates a 23h/25h DST day and would delay the
    // next check-in by one day.
    if (lastCheckin != null &&
        calendarDaysBetween(now, lastCheckin) < frequencyDays) {
      return;
    }
    // Record the attempt up front so the cadence is "at most once per N
    // days" even when the mentor check fails: a failure is logged and
    // retried on the next due day, not on every daily tick (#317).
    await _persistMentorLastCheckin(now);
    try {
      // Per-category gates (#2800): the same SettingsBox gate decides here,
      // in the wellbeing service and in the mentor screen. The whole record
      // is passed so the gate can distinguish causes that share a type.
      final settings = _settingsBox;
      final result = await mentorService.checkWellbeingAndGenerateNudges(
        isNudgeEnabled: settings == null
            ? null
            : (nudge) => settings.allowsNudge(
                  nudge.nudgeType,
                  nudgeId: nudge.id,
                ),
      );
      if (result.isFailure) {
        _logger.w('Failed to load mentor nudges: ${result.error}');
        return;
      }
      final nudges = result.data ?? [];
      // Deliver every generated message, not just the first (#1380): the
      // wellbeing check can return several messages in one run (overwork,
      // late night, revision needed, streak) and each one is persisted as an
      // EngagementNudgeModel, so each one must reach the notification path
      // too. Each message allocates the next persisted scheduler-band id
      // (#477), so the notifications stay distinct within and across runs
      // without a hard-coded mentor band that could collide with another
      // producer's range.
      for (var index = 0; index < nudges.length; index++) {
        final message = nudges[index].message;
        await _deliverNudge(
          nudges[index].id,
          () async => _notificationService.showMentorMessage(
            id: await _nextNotificationId(),
            title: _l10n.mentorCheckIn,
            body: message.truncateGraphemes(120),
          ),
        );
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

  DateTime? _getMentorLastCheckin() {
    try {
      return SettingsService.getMentorLastCheckin();
    } catch (e) {
      _logger.w('Failed to get mentor last check-in: $e');
      return null;
    }
  }

  Future<void> _persistMentorLastCheckin(DateTime at) async {
    try {
      final saved = await SettingsService.setMentorLastCheckin(at);
      if (!saved) {
        _logger.w(
          'Mentor last check-in not persisted (settings box unavailable)',
        );
      }
    } catch (e) {
      _logger.w('Failed to persist mentor last check-in: $e');
    }
  }

  /// Morning automatic check (default 09:00): revision, plan-adjustment,
  /// weak-topic, adherence, mentor-wellbeing, weekly-digest and proactive
  /// (streak-at-risk / revision-due / pre-lesson) signals.
  /// The today-based overwork signal is intentionally excluded — at 09:00
  /// today's study total is still ~0, so it is evaluated by the evening
  /// check instead. Also invoked by the morning timer.
  ///
  /// Overlapping callers share one in-flight run (#2363), so a timer run,
  /// a settings-tile run and a `runDailyChecksNow` run cannot evaluate and
  /// persist the same signals twice.
  Future<Result<void>> runMorningChecksNow() =>
      _morningCheck.run(_runMorningChecksInner);

  Future<Result<void>> _runMorningChecksInner() async {
    if (!_config.hasUsableStudentId) {
      _logger.w(
        'runMorningChecksNow skipped: no usable persisted student id '
        '(empty or \'default\'); refusing to create nudges under a '
        'fabricated id',
      );
      return Result.failure(
        'EngagementScheduler requires a usable persisted student id',
      );
    }
    try {
      await _persistSchedulerLastRun();
      await _redeliverPendingNudges();
      await _sendRevisionNudges(_config.studentId);
      await _sendPlanAdjustmentNudges(_config.studentId);
      await _sendWeakTopicNudges(_config.studentId);
      await _sendAdherenceNudges(_config.studentId);
      await _sendMentorNudges();
      await _sendWeeklyDigestIfDue();
      // Arm first: the arm pass persists `reminderScheduled` for every lesson
      // whose OS one-shot alarm was actually armed, so the send pass that
      // follows skips those lessons instead of double-firing a foreground
      // nudge for the same lesson (#3709). A suppressed/failed arm leaves the
      // flag unset and the foreground nudge still fires.
      await armProactiveLessonReminders();
      await sendProactiveTriggerNudges();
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
  /// the evening timer. Overlapping callers share one in-flight run
  /// (#2363).
  Future<Result<void>> runEveningChecksNow() =>
      _eveningCheck.run(_runEveningChecksInner);

  Future<Result<void>> _runEveningChecksInner() async {
    if (!_config.hasUsableStudentId) {
      _logger.w(
        'runEveningChecksNow skipped: no usable persisted student id '
        '(empty or \'default\'); refusing to create nudges under a '
        'fabricated id',
      );
      return Result.failure(
        'EngagementScheduler requires a usable persisted student id',
      );
    }
    try {
      await _persistSchedulerLastRun();
      await _redeliverPendingNudges();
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
    // One gate for every category (#2800): SettingsBox owns the mapping
    // so the scheduler, wellbeing service and mentor screen cannot drift.
    return s.allowsNudge(nudgeType);
  }

  /// Whether a nudge of [nudgeType] (and [topicId] when given) was already
  /// persisted today. The daily timer and manual "check nudges now" runs
  /// share the repository, so without this guard every manual run re-persists
  /// timestamp-id nudges and re-fires notifications for the same condition.
  /// Calendar-day comparison keeps the boundary DST-safe. Fail-open: when the
  /// repository is unavailable the check is skipped rather than suppressing
  /// a nudge the student has not seen.
  /// [cause] is the prefix of the nudge id: a late-night wellbeing note and
  /// a long study day are both "overwork" but separate conditions (#3968).
  Future<bool> _hasTodayNudge(String studentId, String nudgeType,
      {String? topicId, String? cause}) async {
    try {
      final existingResult =
          await _nudgeRepository.getByType(studentId, nudgeType);
      if (existingResult.isFailure) {
        _logger.w('Dedupe lookup failed for $nudgeType', existingResult.error);
        return false;
      }
      final now = _clock.now();
      for (final nudge in existingResult.data ?? <EngagementNudgeModel>[]) {
        if (calendarDaysBetween(now, nudge.sentAt) != 0) continue;
        if (topicId != null && nudge.topicId != topicId) continue;
        if (cause != null && nudge.id.split('_').first != cause) continue;
        return true;
      }
      return false;
    } catch (e) {
      _logger.w('Dedupe check failed for $nudgeType', e);
      return false;
    }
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
    unawaited(_checkUpcomingLessonsInner().then((_) {
      if (identical(_lessonCheckInFlight, completer.future)) {
        _lessonCheckInFlight = null;
      }
      completer.complete();
    }, onError: (Object error, StackTrace stackTrace) {
      if (identical(_lessonCheckInFlight, completer.future)) {
        _lessonCheckInFlight = null;
      }
      completer.completeError(error, stackTrace);
    }));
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
      // A failed read is not "no lessons": continuing with an empty list
      // would silently skip every reminder with nothing in the logs (#2068).
      if (lessonsResult.isFailure) {
        _logger.w(
          'Failed to load scheduled lessons for reminders: ${lessonsResult.error}',
        );
        return;
      }
      final lessons = lessonsResult.data ?? [];
      final now = _clock.now();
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
        // Compare the Duration itself, not diff.inMinutes: inMinutes
        // truncates toward zero, so a lesson 30-59 s away would read as
        // 0 and be dropped as if its window had already passed (#1721).
        if (diff <= Duration.zero) {
          // The lesson has already started; drop the key so the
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
        final title = lesson.tutorMetadata?.topicTitle ??
            (lesson.topicId == null
                ? _l10n.lesson
                : await _topicDisplayName(lesson.topicId!));
        final notifResult = await _notificationService.showLessonReminder(
          id: await _nextNotificationId(),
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
              // Mirror the reminder conditions above exactly, on the
              // Duration: `inMinutes > 0` would prune a lesson that is
              // 30-59 s away (truncates to 0) right after reminding about
              // it, and the next tick would notify again (#1721).
              lesson.startTime.isAfter(now) &&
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
    if (await _hasTodayNudge(studentId, NudgeType.overwork.name,
        cause: 'overwork')) {
      _logger.d('Overwork nudge already sent today, skipping duplicate');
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
          // Never show a warning that was not recorded: the repository is
          // the single delivery authority (dedupe, shared budget and the
          // reserved overwork slot all live there, #1865/#1866/#2799). A
          // rejected write is logged and left to the next check.
          _logger.w('Failed to persist overwork nudge', createResult.error);
          continue;
        }
        await _deliverNudge(nudge.id, () => _showNudge(nudge));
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
        if (await _hasTodayNudge(studentId, NudgeType.revision.name,
            topicId: nudge.topicId)) {
          _logger.d(
              'Revision nudge for topic ${nudge.topicId} already sent today, skipping duplicate');
          continue;
        }
        final createResult = await _nudgeRepository.create(nudge);
        if (createResult.isFailure) {
          _logger.w('Failed to persist revision nudge', createResult.error);
          continue;
        }
        if (nudge.topicId != null) {
          await _deliverNudge(nudge.id, () => _showNudge(nudge));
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
    if (await _hasTodayNudge(studentId, NudgeType.planAdjustment.name,
        cause: 'plan')) {
      _logger.d('Plan adjustment nudge already sent today, skipping duplicate');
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
        await _deliverNudge(nudge.id, () => _showNudge(nudge));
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
      final weakTopics = weakResult.data ?? const [];
      if (weakTopics.isEmpty) return;
      final topicIds = weakTopics.map((s) => s.topicId).toList()..sort();
      // Resolve after sorting so the message order stays deterministic, and
      // resolve every id (not just the first three) so the "and more" count
      // in the notification still matches the sorted set.
      final topicNames = <String>[];
      for (final id in topicIds) {
        topicNames.add(await _topicDisplayName(id));
      }
      final now = _clock.now();
      // Persist before notifying: the repository's per-day dedupe key
      // (type + cause + topic set) is what keeps a second check in the same
      // day from stacking an identical nudge and notification for a topic
      // that is still weak, and its daily cap bounds the whole batch (#475).
      // A failed create means "already recorded today / budget spent", so
      // the notification is skipped exactly like the other nudge paths.
      final nudge = EngagementNudgeModel(
        id: 'weak_${now.millisecondsSinceEpoch}_$studentId',
        studentId: studentId,
        nudgeType: NudgeType.weakTopics.name,
        message: _l10n.notifBodyLowMastery(topicNames.take(3).join(', ')),
        severity: NudgeSeverity.medium.name,
        // Persisted targeting stays ids; only the message is a display name.
        topicId: topicIds.join(','),
        sentAt: now,
      );
      final createResult = await _nudgeRepository.create(nudge);
      if (createResult.isFailure) {
        _logger.w('Skipping weak-topic notification: ${createResult.error}');
        return;
      }
      await _deliverNudge(nudge.id, () => _showNudge(nudge));
    } catch (e) {
      _logger.w('Failed to check weak topics for nudge: $e');
    }
  }

  /// Absence or repeated low adherence is one plan-adjustment signal: it
  /// speaks only when no plan-adjustment nudge went out today (#2805).
  Future<void> _sendAdherenceNudges(String studentId) async {
    final orchestrator = _planOrchestrator;
    if (orchestrator == null) return;
    if (!_isNotificationEnabled('planAdjustment')) {
      _logger.d('Plan adherence nudges disabled by user preferences');
      return;
    }
    try {
      final deviation = await orchestrator.checkAdherence(studentId);
      if (deviation.isFailure) {
        _logger.w('Failed to check plan adherence: ${deviation.error}');
        return;
      }
      if (deviation.data!.requiresRegeneration) {
        if (await _hasTodayNudge(studentId, NudgeType.planAdjustment.name)) {
          return;
        }
        final nudge = EngagementNudgeModel(
          id: 'adp_reg_${_clock.now().millisecondsSinceEpoch}_$studentId',
          studentId: studentId,
          nudgeType: NudgeType.planAdjustment.name,
          message: deviation.data!.message,
          severity: deviation.data!.requiresEscalation
              ? NudgeSeverity.high.name
              : NudgeSeverity.medium.name,
          sentAt: _clock.now(),
        );
        final createResult = await _nudgeRepository.create(nudge);
        if (createResult.isFailure) {
          _logger.w('Failed to persist plan adherence nudge', createResult.error);
          return;
        }
        await _deliverNudge(nudge.id, () => _showNudge(nudge));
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
      final now = _clock.now();
      final cutoff = now.subtract(const Duration(hours: 24));
      for (final session in sessions) {
        // Only sessions that actually started are orphans. A planned
        // lesson that was missed (`endTime == null`, never started) must
        // be left for the missed-lessons workflow
        // (`PlannerService.getMissedLessons` / `dismissAllMissed`), which
        // requires `endTime == null` to surface it for rescheduling.
        // Scheduled lessons are tutoring sessions
        // (`PlannerService.scheduleLesson`); focus sessions are only
        // persisted once started (`StudyTimerService.startSession`), so a
        // legacy planned-status focus/practice record is a started orphan
        // persisted before those writers set `inProgress` (#1029), not a
        // never-started lesson.
        final isStarted = session.status == SessionStatus.inProgress ||
            (session.status == SessionStatus.planned &&
                (session.type == SessionType.focus ||
                    session.type == SessionType.practice));
        if (isStarted &&
            session.endTime == null &&
            !session.completed &&
            session.startTime.isBefore(cutoff)) {
          // A booked lesson is a planner row the student must be able to
          // reschedule (#3662): cancelling it with an endTime hides it from
          // both the scheduled and the missed list, so the lesson silently
          // vanishes. Put it back to planned instead - the missed-lessons
          // workflow then surfaces it again. Started focus/practice
          // sessions keep the cancel below (#1029).
          if (session.type == SessionType.tutoring) {
            final reopened = session.copyWith(
              status: SessionStatus.planned,
              completed: false,
              clearEndTime: true,
            );
            final saveResult = await _sessionRepository!.save(
              reopened.id,
              reopened,
            );
            if (saveResult.isFailure) {
              _logger.w(
                'Failed to reopen stale tutoring session ${session.id}',
                saveResult.error,
              );
              continue;
            }
            _logger.w('Reopened stale tutoring session: ${session.id}');
            continue;
          }
          // Credit the studied time before rewriting the row: a cancelled
          // session with no recorded duration credits nothing, so the
          // sweep used to erase a session killed mid-run (#3483). The
          // canonical rule caps the elapsed time at the planned duration
          // and keeps an already recorded actualDurationMs.
          // Legacy started focus/practice rows can still carry the
          // `planned` status (#1029): the canonical rule credits a
          // planned row with no end time as 0 because it never started,
          // so evaluate those orphans as running rows here.
          final creditedMs = session.status == SessionStatus.inProgress
              ? creditedStudyDurationMs(session, now)
              : sessionSpanMs(
                  startTime: session.startTime,
                  status: SessionStatus.inProgress,
                  now: now,
                  actualDurationMs: session.actualDurationMs,
                  runningCap:
                      session.plannedDuration ?? maxTimerSessionDuration,
                );
          final finalized = session.copyWith(
            status: SessionStatus.cancelled,
            // End exactly where the credit ends: the repository's finished-row
            // fold never counts more than the stored interval, so a legacy row
            // (no planned duration) would lose its credit behind a shorter
            // endTime (#3483).
            endTime: session.startTime.add(Duration(milliseconds: creditedMs)),
            completed: false,
            actualDurationMs: creditedMs,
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
          id: 'overwork_${_clock.now().millisecondsSinceEpoch}_$studentId',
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
          final daysSince = calendarDaysBetween(now, state.lastAttempt);
          if (daysSince >= 3) {
            nudges.add(EngagementNudgeModel(
              // The topic discriminator (and loop index, in case a topic
              // repeats) keeps ids distinct within one synchronous run:
              // millisecond + studentId alone collides, and the Hive
              // box keyed by id would keep only the last nudge.
              id: 'revision_${now.millisecondsSinceEpoch}_${studentId}_${state.topicId}_$i',
              studentId: studentId,
              nudgeType: NudgeType.revision.name,
              message: _l10n.nudgeRevision(
                daysSince,
                await _topicDisplayName(state.topicId),
              ),
              severity: daysSince >= 7 ? NudgeSeverity.high.name : NudgeSeverity.low.name,
              // Targeting/navigation keeps the id; the message is display.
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
          id: 'plan_${_clock.now().millisecondsSinceEpoch}_$studentId',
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

  /// Composes the weekly accountability digest.
  ///
  /// [weekStart] is the Monday midnight of the week the digest reports on.
  /// Omitted, it is the current (still running) week; the delivery path
  /// passes the last *completed* week so every digest covers a full
  /// Monday-Sunday period exactly once (#4087).
  Future<Result<String>> getWeeklyDigest(String studentId, {DateTime? weekStart}) async {
    try {
      final statsResult = await _tracker.getOverallStats(studentId, weekStart: weekStart);
      if (statsResult.isFailure || statsResult.data == null) {
        _logger.w(
          'Failed to load overall stats for weekly digest: ${statsResult.error ?? 'missing stats'}',
        );
        return Result.failure(
          statsResult.error ?? 'Failed to load overall stats for weekly digest',
        );
      }
      final stats = statsResult.data!;
      // Every number in the digest is labelled weekly: read the week-scoped
      // twins, never the lifetime accuracy/hours (#1148).
      final accuracy = stats['weeklyAccuracy'] as int? ?? 0;
      final rawHours = (stats['weeklyStudyTimeHours'] as num?)?.toDouble() ?? 0.0;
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
      // Only this digest's Monday-to-Monday week, like the activity count.
      final from = weekStart ?? startOfWeek(_clock.now());
      final until = addCalendarDays(from, 7);
      final weeklyBadges = badgesResult.data!.where((badge) {
        final at = DateTime.tryParse(badge['unlockedAt'] as String? ?? '');
        return at != null && !at.isBefore(from) && at.isBefore(until);
      }).length;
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
        weeklyBadges,
      ));
    } catch (e) {
      _logger.w('getWeeklyDigest failed: $e');
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<EngagementNudgeModel>>> getNudgeHistory(String studentId) async {
    return _nudgeRepository.getByStudent(studentId);
  }

  /// Delivers the weekly accountability digest for the last completed
  /// Monday-Sunday week at most once per week (vision: "accountability
  /// messaging").
  ///
  /// The first run establishes a baseline instead of notifying: a brand-new
  /// student should not receive a "weekly" digest on day one. Afterwards the
  /// digest is due on the first check after a week boundary and summarizes
  /// the week that just ended. The earlier cadence fired seven days after the
  /// arbitrary weekday the baseline was written and summarized the current
  /// Monday-anchored week: a Wednesday baseline always reported only
  /// Mon-Wed and Thu-Sun activity never appeared in any digest (#4087).
  /// Calendar arithmetic keeps the cadence stable across DST changes.
  Future<void> _sendWeeklyDigestIfDue() async {
    if (!_isNotificationEnabled('weeklyDigest')) {
      _logger.d('Weekly digest disabled by user preferences');
      return;
    }
    try {
      final now = _clock.now();
      final lastSentResult = await _readWeeklyDigestLastSent();
      if (lastSentResult.isFailure) {
        // A failed read is not "no baseline yet": writing now would postpone
        // the digest a week. Leave the stored baseline untouched and retry
        // on the next check, like the digest's other failure paths (#1720).
        return;
      }
      final lastSent = lastSentResult.data;
      if (lastSent == null) {
        await _persistWeeklyDigestLastSent(now);
        return;
      }
      // Due once the baseline's week is over: the digest reports a completed
      // week, so the first check in a later week delivers it - regardless of
      // which weekday the baseline was written on.
      if (!startOfWeek(now).isAfter(startOfWeek(lastSent))) return;

      // Held, not dropped: the baseline stays, so a later check delivers it.
      if (_inQuietHours) return;

      final completedWeekStart = addCalendarDays(startOfWeek(now), -7);
      final digestResult =
          await getWeeklyDigest(_config.studentId, weekStart: completedWeekStart);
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

  /// Reads the persisted weekly digest baseline.
  ///
  /// Returns `Result.success(null)` only when the key is genuinely absent (a
  /// first launch); a read error or a corrupt stored value is a failure so
  /// the caller does not mistake it for "no baseline yet" and overwrite it.
  Future<Result<DateTime?>> _readWeeklyDigestLastSent() async {
    if (_lastWeeklyDigestSentAt != null) {
      return Result.success(_lastWeeklyDigestSentAt);
    }
    try {
      final box = Hive.isBoxOpen(HiveBoxNames.settings)
          ? Hive.box(HiveBoxNames.settings)
          : await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      final raw = box.get(_weeklyDigestLastSentKey);
      if (raw == null) return Result.success(null);
      if (raw is! String) {
        _logger.w(
          'Corrupt weekly digest baseline: expected an ISO string, got '
          '${raw.runtimeType}',
        );
        return Result.failure('Corrupt weekly digest baseline value');
      }
      final parsed = DateTime.tryParse(raw);
      if (parsed == null) {
        _logger.w('Corrupt weekly digest baseline: unparsable timestamp "$raw"');
        return Result.failure('Corrupt weekly digest baseline timestamp');
      }
      _lastWeeklyDigestSentAt = parsed;
      return Result.success(parsed);
    } catch (e) {
      _logger.w('Failed to read weekly digest baseline: $e');
      return Result.failure(e.toString());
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

  Future<DateTime?> _readEveningCheckLastRun() async {
    if (_lastEveningCheckRunAt != null) return _lastEveningCheckRunAt;
    try {
      final box = Hive.isBoxOpen(HiveBoxNames.settings)
          ? Hive.box(HiveBoxNames.settings)
          : await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      final raw = box.get(_eveningCheckLastRunKey) as String?;
      final parsed = raw != null ? DateTime.tryParse(raw) : null;
      _lastEveningCheckRunAt = parsed;
      return parsed;
    } catch (e) {
      _logger.w('Failed to read evening check last-run baseline: $e');
      return null;
    }
  }

  Future<void> _persistEveningCheckLastRun(DateTime at) async {
    _lastEveningCheckRunAt = at;
    try {
      final box = Hive.isBoxOpen(HiveBoxNames.settings)
          ? Hive.box(HiveBoxNames.settings)
          : await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      await box.put(_eveningCheckLastRunKey, at.toIso8601String());
    } catch (e) {
      // Hive unavailable (unit tests / storage failure): the in-memory
      // baseline still prevents duplicate evening checks for this session.
      _logger.w('Failed to persist evening check last-run baseline: $e');
    }
  }

  /// Terminal teardown: cancels every timer and detaches any in-flight
  /// lesson check so its result is dropped (see the `_disposed` guards in
  /// [_checkUpcomingLessonsInner]) instead of notifying after the owner has
  /// gone away. [isInitialized] is false afterwards because it is derived
  /// from the completed init result and [_disposed]. The scheduler cannot be
  /// re-initialized afterwards; create a new instance.
  void dispose() {
    _disposed = true;
    _dailyTimer?.cancel();
    _dailyTimer = null;
    _eveningTimer?.cancel();
    _eveningTimer = null;
    _lessonCheckTimer?.cancel();
    _lessonCheckTimer = null;
    _lessonCheckInFlight = null;
    _proactiveSendInFlight = null;
    _dailyCheckInFlight = null;
    _morningCheck.reset();
    _eveningCheck.reset();
    _notifiedLessonKeys.clear();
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
      // Planned rest days keep the streak walk and the at-risk nudge in
      // agreement with the plan (#3958). The triggers log and fall back
      // to no rest days if this read fails.
      restDaysLoader: () async {
        final planResult = await planner.loadExistingPlan();
        if (planResult.isFailure) {
          return Result.failure(planResult.error);
        }
        return Result.success(
          planResult.data?.restDays ?? const <DateTime>{},
        );
      },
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
    if (!_config.hasUsableStudentId) {
      _logger.w(
        'evaluateProactiveTriggers skipped: no usable persisted student id '
        '(empty or \'default\'); refusing to create nudges under a '
        'fabricated id',
      );
      return Result.failure(
        'EngagementScheduler requires a usable persisted student id',
      );
    }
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
    // Pre-lesson reminders are keyed by lesson, not by the localized message:
    // two lessons can share a topic title and a minute-precision time string,
    // while a repeat tick of the same lesson must still be deduped (#3753).
    if (nudge.nudgeType == NudgeType.lessonReminder.name) {
      final lessonId = PreLessonNudgeId.lessonIdOf(nudge.id);
      if (lessonId != null) return 'proactive_prelesson_${lessonId}_$todayStr';
    }
    return 'proactive_${nudge.nudgeType}_${nudge.message.hashCode}_$todayStr';
  }

  /// Persists + notifies for every firing proactive trigger. Safe to call
  /// from timers and app-start hooks: no chat, no screen open required.
  /// Repeats on the same calendar day are deduped so periodic ticks do not
  /// stack duplicates; per-type settings toggles are respected.
  ///
  /// Single-flight: overlapping callers share the in-flight run instead of
  /// racing the check-then-await-then-record dedupe below, so two triggers
  /// firing at once (timer tick + morning check + settings run-now) cannot
  /// persist or notify the same nudge twice.
  Future<Result<void>> sendProactiveTriggerNudges() async {
    if (_disposed) return Result.success(null);
    final inFlight = _proactiveSendInFlight;
    if (inFlight != null) return inFlight;
    final future = _sendProactiveTriggerNudgesInner();
    _proactiveSendInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_proactiveSendInFlight, future)) {
        _proactiveSendInFlight = null;
      }
    }
  }

  Future<Result<void>> _sendProactiveTriggerNudgesInner() async {
    if (!_config.hasUsableStudentId) {
      _logger.w(
        'sendProactiveTriggerNudges skipped: no usable persisted student id '
        '(empty or \'default\'); refusing to create nudges under a '
        'fabricated id',
      );
      return Result.failure(
        'EngagementScheduler requires a usable persisted student id',
      );
    }
    try {
      if (_disposed) return Result.success(null);
      final triggers = _resolveProactiveTriggers();
      if (triggers == null) return Result.success(null);
      await triggers.updateLocalization(_l10n);

      final nudgesResult = await triggers.buildTriggerNudges(
        _config.studentId,
      );
      // Disposed while the trigger evaluation was in flight: drop the
      // result instead of persisting/notifying from a torn-down scheduler.
      if (_disposed) return Result.success(null);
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
        if (_disposed) return Result.success(null);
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

        if (nudge.nudgeType == NudgeType.lessonReminder.name) {
          final notifResult =
              await _notifyProactiveNudge(nudge, lessonsById);
          if (notifResult.isFailure) {
            _logger.w(
              'Failed to show proactive ${nudge.nudgeType} notification',
              notifResult.error,
            );
            continue;
          }
        } else {
          await _deliverNudge(
            nudge.id,
            () => _notifyProactiveNudge(nudge, lessonsById),
          );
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
        final lessonId = PreLessonNudgeId.lessonIdOf(nudge.id);
        final lesson = lessonId != null ? lessonsById[lessonId] : null;
        if (lesson != null) {
          final title = lesson.tutorMetadata?.topicTitle ??
              lesson.topicId ??
              _l10n.lesson;
          return await _notificationService.showLessonReminder(
            id: await _nextNotificationId(),
            lessonTitle: title,
            startTime: lesson.startTime,
          );
        }
        _notificationService.setAppLocalizations(_l10n);
        return await _notificationService.showNotification(
          id: await _nextNotificationId(),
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
          id: await _nextNotificationId(),
          title: _l10n.notifTitleTimeToReview,
          body: nudge.message,
          payload: 'revision_due',
          channelId: NotificationChannelIds.revision,
          channelName: _l10n.notifChannelRevision,
        );
      }
      return await _notificationService.showMentorMessage(
        id: await _nextNotificationId(),
        title: _l10n.mentorCheckIn,
        body: nudge.message.truncateGraphemes(120),
      );
    } catch (e) {
      _logger.w('Proactive nudge notify failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Arms OS one-shot alarms for imminent lessons so pre-lesson nudges fire
  /// while the app is backgrounded or terminated. Returns the number of
  /// newly armed reminders.
  Future<Result<int>> armProactiveLessonReminders() async {
    try {
      if (_disposed) return Result.success(0);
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
    if (!_config.hasUsableStudentId) {
      _logger.w(
        'startProactiveTriggerChecks skipped: no usable persisted student id '
        '(empty or \'default\'); refusing to create nudges under a '
        'fabricated id',
      );
      return Result.failure(
        'EngagementScheduler requires a usable persisted student id',
      );
    }
    try {
      if (_disposed) return Result.success(null);
      // The app root calls this on every rebuild; restarting the timer each
      // time would keep pushing the next check away (#3758).
      if (_proactiveTimer?.isActive == true && _proactiveInterval == interval) {
        return Result.success(null);
      }
      _proactiveTimer?.cancel();
      _proactiveInterval = interval;
      _proactiveTimer = Timer.periodic(interval, (_) async {
        // Arm before send so a lesson that just got its OS alarm is skipped
        // by the foreground nudge pass in the same tick (#3709).
        await _redeliverPendingNudges();
        await armProactiveLessonReminders();
        await sendProactiveTriggerNudges();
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
