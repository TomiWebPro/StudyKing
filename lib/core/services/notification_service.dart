import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../../l10n/generated/app_localizations.dart';
import '../constants/app_constants.dart';
import '../constants/notification_ids.dart';
import '../errors/result.dart';
import '../utils/logger.dart';
import '../utils/number_format_utils.dart';

class NotificationService {
  static final _logger = const Logger('NotificationService');

  /// [localTimezoneIdProvider] resolves the device IANA time-zone id;
  /// tests inject a throwing lookup to exercise the fixed-offset fallback.
  /// [deviceOffsetProvider] supplies the device's current UTC offset and
  /// abbreviation for that fallback (defaults to the platform values).
  NotificationService({
    Future<String> Function()? localTimezoneIdProvider,
    ({Duration offset, String name}) Function()? deviceOffsetProvider,
  })  : _localTimezoneIdProvider =
            localTimezoneIdProvider ?? _platformLocalTimezoneId,
        _deviceOffsetProvider =
            deviceOffsetProvider ?? _platformDeviceOffset;

  static Future<String> _platformLocalTimezoneId() async =>
      (await FlutterTimezone.getLocalTimezone()).identifier;

  static ({Duration offset, String name}) _platformDeviceOffset() {
    final now = DateTime.now();
    return (offset: now.timeZoneOffset, name: now.timeZoneName);
  }

  final Future<String> Function() _localTimezoneIdProvider;
  final ({Duration offset, String name}) Function() _deviceOffsetProvider;

  @visibleForTesting
  FlutterLocalNotificationsPlugin plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _timeZonesInitialized = false;
  Function(String?)? _onNotificationTap;
  AppLocalizations? _l10n;

  void setAppLocalizations(AppLocalizations l10n) {
    _l10n = l10n;
  }

  Future<Result<void>> init({Function(String?)? onNotificationTap}) async {
    if (_initialized) return Result.success(null);
    return Result.capture(() async {
      _onNotificationTap = onNotificationTap;

      const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosSettings = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      const linuxSettings = LinuxInitializationSettings(
        defaultActionName: 'Open',
      );
      const initSettings = InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
        linux: linuxSettings,
      );

      await plugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: _onNotificationResponse,
      );

      await _createNotificationChannels();

      _initialized = true;
    }, context: 'NotificationService.init');
  }

  Future<void> _createNotificationChannels() async {
    final l10n = _l10n;
    if (l10n == null) return;
    final androidPlugin = plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) return;

    final channels = [
      AndroidNotificationChannel(
        NotificationChannelIds.general,
        l10n.notifChannelGeneral,
        description: l10n.notifChannelGeneralDesc,
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        NotificationChannelIds.dailyReminder,
        l10n.notifChannelDailyReminder,
        description: l10n.notifChannelDailyReminderDesc,
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        NotificationChannelIds.revision,
        l10n.notifChannelRevision,
        description: l10n.notifChannelRevisionDesc,
        importance: Importance.defaultImportance,
      ),
      AndroidNotificationChannel(
        NotificationChannelIds.wellbeing,
        l10n.notifChannelWellbeing,
        description: l10n.notifChannelWellbeingDesc,
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        NotificationChannelIds.planning,
        l10n.notifChannelPlanning,
        description: l10n.notifChannelPlanningDesc,
        importance: Importance.defaultImportance,
      ),
      AndroidNotificationChannel(
        NotificationChannelIds.lessons,
        l10n.notifChannelLessons,
        description: l10n.notifChannelLessonsDesc,
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        NotificationChannelIds.mastery,
        l10n.notifChannelMastery,
        description: l10n.notifChannelMasteryDesc,
        importance: Importance.defaultImportance,
      ),
      AndroidNotificationChannel(
        NotificationChannelIds.badges,
        l10n.notifChannelBadges,
        description: l10n.notifChannelBadgesDesc,
        importance: Importance.defaultImportance,
      ),
      AndroidNotificationChannel(
        NotificationChannelIds.mentor,
        l10n.notifChannelMentor,
        description: l10n.notifChannelMentorDesc,
        importance: Importance.high,
      ),
    ];

    for (final channel in channels) {
      await androidPlugin.createNotificationChannel(channel);
    }
  }

  /// Formats [offset] as a zone id understood by `ZoneId.of` on Android
  /// (and `NSTimeZone` on iOS), e.g. `GMT+05:30`.
  static String _gmtOffsetName(Duration offset) {
    if (offset == Duration.zero) return 'GMT';
    final sign = offset.isNegative ? '-' : '+';
    final abs = offset.abs();
    String two(int n) => n.toString().padLeft(2, '0');
    final hours = two(abs.inHours);
    final minutes = two(abs.inMinutes.remainder(60));
    final seconds = abs.inSeconds.remainder(60);
    final base = 'GMT$sign$hours:$minutes';
    return seconds == 0 ? base : '$base:${two(seconds)}';
  }

  /// Builds a fixed-offset [tz.Location] from the device's current UTC
  /// offset. Used only when the IANA lookup fails: the alarm then keeps
  /// the device's current wall-clock time instead of silently shifting
  /// to UTC. The location carries no DST rules, so a later DST change
  /// is picked up only once the IANA lookup succeeds again (the next
  /// scheduling call re-resolves the zone).
  @visibleForTesting
  static tz.Location fixedOffsetLocation(
    Duration offset, {
    String? abbreviation,
  }) {
    final gmtName = _gmtOffsetName(offset);
    final abbr = abbreviation != null &&
            abbreviation.isNotEmpty &&
            abbreviation.length <= 5 &&
            !abbreviation.contains(' ')
        ? abbreviation
        : gmtName;
    return tz.Location(
      gmtName,
      [tz.minTime],
      [0],
      [
        tz.TimeZone(
          offset.inMilliseconds,
          isDst: false,
          abbreviation: abbr,
        ),
      ],
    );
  }

  /// Lazily initializes the embedded time zone database and resolves the
  /// device's current time zone so scheduled alarms fire at the wall-clock
  /// time the user picked (not 24 hours from "now").
  ///
  /// When the device zone cannot be resolved (plugin error, unsupported
  /// platform, or an identifier missing from the bundled database) this
  /// falls back to a fixed-offset location derived from the device's
  /// current UTC offset — never to UTC — so a 09:30 reminder keeps its
  /// 09:30 wall-clock meaning on the device.
  Future<tz.Location> _resolveLocalLocation() async {
    try {
      if (!_timeZonesInitialized) {
        tz_data.initializeTimeZones();
        _timeZonesInitialized = true;
      }
      final timezoneId = await _localTimezoneIdProvider();
      return tz.getLocation(timezoneId);
    } catch (e) {
      final device = _deviceOffsetProvider();
      final fallback = fixedOffsetLocation(
        device.offset,
        abbreviation: device.name,
      );
      _logger.w(
        'Could not resolve device time zone; falling back to fixed '
        'offset ${device.offset} (${fallback.name}) so alarms keep the '
        'device wall-clock time instead of UTC',
        e,
      );
      return fallback;
    }
  }

  @visibleForTesting
  Future<tz.Location> resolveLocalLocation() => _resolveLocalLocation();

  void _onNotificationResponse(NotificationResponse response) {
    _onNotificationTap?.call(response.payload);
  }

  Future<Result<void>> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
    String? channelId,
    String? channelName,
  }) async {
    try {
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      final androidDetails = AndroidNotificationDetails(
        channelId ?? NotificationChannelIds.general,
        channelName ?? l10n.notifChannelGeneral,
        channelDescription: l10n.notifChannelGeneralDesc,
        importance: Importance.high,
        priority: Priority.high,
        showWhen: true,
        enableVibration: true,
        playSound: true,
      );
      final iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );
      final details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await plugin.show(id, title, body, details, payload: payload);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to show notification $id', e);
      return Result.failure(e.toString());
    }
  }

  /// Returns the next occurrence of a daily reminder for [remindAt].
  ///
  /// When today's occurrence is still ahead of [now] it is returned
  /// as-is; otherwise the reminder rolls to the same wall-clock time
  /// on the next calendar day. Calendar-day arithmetic (rather than
  /// adding a 24-hour duration) keeps the wall-clock time stable
  /// across DST transitions, where a calendar day is 23 or 25 hours
  /// long.
  ///
  /// Spring-forward gap policy: a wall time inside the gap does not
  /// exist (e.g. 02:30 in America/New_York on 2026-03-08, when clocks
  /// jump 02:00 → 03:00). `tz.TZDateTime` would silently normalize it
  /// to 03:30 — an hour late. Instead the reminder fires at the first
  /// valid instant after the gap (03:00 EDT that day), so it is
  /// neither dropped for the day nor delayed by the gap length. If
  /// that instant has already passed, the usual roll-to-tomorrow
  /// applies. The fall-back overlap is untouched: an ambiguous wall
  /// time keeps whatever instant `tz.TZDateTime` resolves it to.
  @visibleForTesting
  static tz.TZDateTime nextDailyOccurrence(
    tz.TZDateTime now,
    TimeOfDay remindAt,
  ) {
    final location = now.location;
    final today = _resolveDailyWallTime(
      location,
      now.year,
      now.month,
      now.day,
      remindAt,
    );
    if (today.isBefore(now)) {
      return _resolveDailyWallTime(
        location,
        now.year,
        now.month,
        now.day + 1,
        remindAt,
      );
    }
    return today;
  }

  static int _wallClockMs(tz.TZDateTime t) => DateTime.utc(
        t.year,
        t.month,
        t.day,
        t.hour,
        t.minute,
        t.second,
        t.millisecond,
      ).millisecondsSinceEpoch;

  /// Resolves [remindAt] on the calendar day ([year]-[month]-[day],
  /// possibly overflowing into the next month). A nonexistent wall
  /// time inside a spring-forward gap is clamped to the first valid
  /// instant after the gap (see [nextDailyOccurrence]); if no such
  /// instant can be found it rolls to the following calendar day.
  static tz.TZDateTime _resolveDailyWallTime(
    tz.Location location,
    int year,
    int month,
    int day,
    TimeOfDay remindAt,
  ) {
    var attemptDay = day;
    for (var attempt = 0; attempt < 3; attempt++) {
      final expected = DateTime.utc(
        year,
        month,
        attemptDay,
        remindAt.hour,
        remindAt.minute,
      );
      final candidate = tz.TZDateTime(
        location,
        expected.year,
        expected.month,
        expected.day,
        remindAt.hour,
        remindAt.minute,
      );
      if (candidate.year == expected.year &&
          candidate.month == expected.month &&
          candidate.day == expected.day &&
          candidate.hour == remindAt.hour &&
          candidate.minute == remindAt.minute) {
        return candidate;
      }
      // The wall time does not exist: `candidate` was normalized out
      // of a spring-forward gap. Clamp to the transition instant
      // itself — the first valid local time after the gap.
      final gapEnd = _firstInstantAfterGap(location, expected);
      if (gapEnd != null) {
        _logger.w(
          'Daily reminder for ${remindAt.hour}:${remindAt.minute.toString().padLeft(2, '0')} '
          'falls in the DST spring-forward gap in ${location.name}; '
          'firing at the first valid time after the gap: $gapEnd',
        );
        return gapEnd;
      }
      attemptDay++;
    }
    // Unresolvable (no transition describes the gap): return the
    // library-normalized instant rather than dropping the reminder.
    final expected = DateTime.utc(year, month, attemptDay);
    return tz.TZDateTime(
      location,
      expected.year,
      expected.month,
      expected.day,
      remindAt.hour,
      remindAt.minute,
    );
  }

  /// Returns the spring-forward transition instant enclosing the
  /// nonexistent wall time [expectedWall] (interpreted as a UTC
  /// wall-clock tuple), or null when no transition's gap contains it.
  static tz.TZDateTime? _firstInstantAfterGap(
    tz.Location location,
    DateTime expectedWall,
  ) {
    final intendedMs = expectedWall.millisecondsSinceEpoch;
    for (final t in location.transitionAt) {
      if (t <= tz.minTime + 1) continue;
      final before = tz.TZDateTime.fromMillisecondsSinceEpoch(location, t - 1);
      final after = tz.TZDateTime.fromMillisecondsSinceEpoch(location, t);
      // Spring-forward: wall clock jumps ahead at `t`, so the skipped
      // wall times lie strictly between the wall times just before
      // and just after the transition. (Fall-back transitions have
      // after < before and can never satisfy this.)
      if (_wallClockMs(before) < intendedMs &&
          intendedMs < _wallClockMs(after)) {
        return after;
      }
    }
    return null;
  }

  Future<Result<void>> showDailyReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
  }) async {
    try {
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      final androidDetails = AndroidNotificationDetails(
        NotificationChannelIds.dailyReminder,
        l10n.notifChannelDailyReminder,
        channelDescription: l10n.notifChannelDailyReminderDesc,
        importance: Importance.high,
        priority: Priority.high,
      );
      final iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );
      final details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      try {
        final local = await _resolveLocalLocation();
        final scheduledDate = nextDailyOccurrence(
          tz.TZDateTime.now(local),
          remindAt,
        );
        await plugin.zonedSchedule(
          id,
          title,
          body,
          scheduledDate,
          details,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.time,
          payload: payload,
        );
      } catch (e) {
        // Platforms without zonedSchedule support (e.g. Linux/Windows) keep the
        // previous 24-hour interval behavior instead of losing the reminder.
        _logger.w(
          'zonedSchedule unavailable, falling back to daily interval',
          e,
        );
        await plugin.periodicallyShow(
          id,
          title,
          body,
          RepeatInterval.daily,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to show daily reminder $id', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> showRevisionNudge({
    required int id,
    required String topicName,
    required int daysSinceLastPractice,
  }) async {
    try {
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      await showNotification(
        id: id,
        title: l10n.notifTitleTimeToReview,
        body: l10n.notificationTimeToReviewBody(daysSinceLastPractice, topicName),
        payload: 'topic_$topicName',
        channelId: NotificationChannelIds.revision,
        channelName: l10n.notifChannelRevision,
      );
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to show revision nudge $id', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> showOverworkWarning({
    required int id,
    required double hoursStudied,
  }) async {
    try {
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      await showNotification(
        id: id,
        title: l10n.notifTitleTakeBreak,
        // Keep the fractional part (e.g. 4.5 h) and format it for the
        // user's locale; the l10n placeholder is a String so the value
        // survives plural/select handling.
        body: l10n.notifBodyOverwork(
          formatDecimal(
            hoursStudied,
            l10n.localeName,
            minFractionDigits: 0,
            maxFractionDigits: 1,
          ),
        ),
        payload: 'overwork_warning',
        channelId: NotificationChannelIds.wellbeing,
        channelName: l10n.notifChannelWellbeing,
      );
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to show overwork warning $id', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> showPlanAdjustmentSuggestion({
    required int id,
    required int consecutiveLowDays,
  }) async {
    try {
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      await showNotification(
        id: id,
        title: l10n.notifTitlePlanAdjustment,
        body: l10n.notifBodyPlanAdjustment(consecutiveLowDays),
        payload: 'plan_adjustment',
        channelId: NotificationChannelIds.planning,
        channelName: l10n.notifChannelPlanning,
      );
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to show plan adjustment suggestion $id', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> showLessonReminder({
    required int id,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    try {
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      final localeName = l10n.localeName;
      final timeStr = DateFormat.jm(localeName).format(startTime);
      await showNotification(
        id: id,
        title: l10n.notifTitleUpcomingLesson,
        body: l10n.notificationUpcomingLessonBody(lessonTitle, timeStr),
        payload: 'lesson_${startTime.millisecondsSinceEpoch}',
        channelId: NotificationChannelIds.lessons,
        channelName: l10n.notifChannelLessons,
      );
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to show lesson reminder $id', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> showLowMasteryWarning({
    required int id,
    required List<String> weakTopics,
  }) async {
    try {
      if (weakTopics.isEmpty) return Result.success(null);
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      final topicList = weakTopics.take(3).join(', ');
      final suffix = weakTopics.length > 3
          ? l10n.andMoreCount(weakTopics.length - 3)
          : '';
      await showNotification(
        id: id,
        title: l10n.notifTitleTopicsNeedAttention,
        body: l10n.notifBodyLowMastery('$topicList$suffix'),
        payload: 'weak_topics',
        channelId: NotificationChannelIds.mastery,
        channelName: l10n.notifChannelMastery,
      );
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to show low mastery warning $id', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> showBadgeUnlocked({
    required int id,
    required String badgeName,
    required String badgeDescription,
  }) async {
    try {
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      await showNotification(
        id: id,
        title: l10n.notifTitleBadgeUnlocked,
        body: l10n.notificationBadgeUnlockedBody(badgeName, badgeDescription),
        payload: 'badge_$badgeName',
        channelId: NotificationChannelIds.badges,
        channelName: l10n.notifChannelBadges,
      );
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to show badge unlocked notification $id', e);
      return Result.failure(e.toString());
    }
  }

  /// Derives a stable OS notification ID for a lesson session.
  ///
  /// Uses a deterministic string hash (not Dart's runtime-salted
  /// [String.hashCode]) so an alarm scheduled in one process can be
  /// cancelled from a later process (e.g. after an app restart killed
  /// the Dart isolate).
  static int lessonNotificationId(String sessionId) {
    var hash = 5381;
    for (final c in sessionId.codeUnits) {
      hash = ((hash << 5) + hash + c) & 0x7FFFFFFF;
    }
    return NotificationIds.lessonReminderBase + hash;
  }

  /// Derives a stable OS notification ID for a "lesson ready" notification
  /// from the lesson id (see [lessonNotificationId] for the hashing rationale).
  ///
  /// Using a deterministic id — rather than a monotonic counter — makes the
  /// notification idempotent per lesson: re-running off-period prep for the
  /// same lesson replaces the previous "lesson ready" notification instead of
  /// stacking duplicates (Vision Next-Term §4.1 prep-to-live handoff).
  static int lessonReadyNotificationId(String lessonId) {
    var hash = 5381;
    for (final c in lessonId.codeUnits) {
      hash = ((hash << 5) + hash + c) & 0x7FFFFFFF;
    }
    return NotificationIds.lessonReadyBase + hash;
  }

  /// Schedules a one-shot OS-level lesson-reminder alarm via
  /// `zonedSchedule` so it fires while the app is backgrounded or
  /// terminated — independent of the foreground `EngagementScheduler` timer.
  ///
  /// The alarm fires [Timeouts.lessonReminderLeadMinutes] before
  /// [startTime], clamped to at least 1 second in the future so the OS
  /// does not silently drop a past target when a lesson is booked in the
  /// final lead window.
  ///
  /// The derived ID (see [lessonNotificationId]) is returned so the caller
  /// can track or cancel it later with [cancelLessonReminder].
  Future<Result<void>> scheduleLessonReminder({
    required String sessionId,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    try {
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');

      final id = lessonNotificationId(sessionId);
      final lead = Timeouts.lessonReminderLeadMinutes;
      final targetTime = startTime.subtract(Duration(minutes: lead));

      final location = await _resolveLocalLocation();
      final scheduledDate = tz.TZDateTime.from(targetTime, location);

      final now = tz.TZDateTime.now(location);
      final fireDate =
          scheduledDate.isBefore(now) ? now.add(const Duration(seconds: 1)) : scheduledDate;

      final localeName = l10n.localeName;
      final timeStr = DateFormat.jm(localeName).format(
        tz.TZDateTime.from(startTime, location),
      );

      final androidDetails = AndroidNotificationDetails(
        NotificationChannelIds.lessons,
        l10n.notifChannelLessons,
        channelDescription: l10n.notifChannelLessonsDesc,
        importance: Importance.high,
        priority: Priority.high,
      );
      final iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );
      final details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await plugin.zonedSchedule(
        id,
        l10n.notifTitleUpcomingLesson,
        l10n.notificationUpcomingLessonBody(lessonTitle, timeStr),
        fireDate,
        details,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'lesson_reminder_$sessionId',
      );
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to schedule lesson reminder $sessionId', e);
      return Result.failure(e.toString());
    }
  }

  /// Cancels a previously-armed lesson reminder scheduled by
  /// [scheduleLessonReminder].
  Future<Result<void>> cancelLessonReminder(String sessionId) async {
    return cancelNotification(lessonNotificationId(sessionId));
  }

  Future<Result<void>> showLessonReady({
    required int id,
    required String topicTitle,
    required String lessonId,
  }) async {
    try {
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      await showNotification(
        id: id,
        title: l10n.readyToContinueLearning,
        body: l10n.lessonReadyBody(topicTitle),
        payload: 'lesson_$lessonId',
        channelId: NotificationChannelIds.lessons,
        channelName: l10n.notifChannelLessons,
      );
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to show lesson ready notification $id', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> showSessionComplete({
    required int id,
    required int minutes,
  }) async {
    try {
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      await showNotification(
        id: id,
        title: l10n.sessionComplete,
        body: l10n.sessionCompleted(minutes),
        channelId: NotificationChannelIds.general,
        channelName: l10n.notifChannelGeneral,
      );
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to show session complete notification $id', e);
      return Result.failure(e.toString());
    }
  }

  /// Posts the weekly accountability digest (week-in-review: activity,
  /// accuracy, hours, weak areas, badges) as a single, replaceable
  /// notification. The scheduler composes the localized body so the same
  /// digest text is reused for the notification shade and any future UI.
  Future<Result<void>> showWeeklyDigest({
    required int id,
    required String body,
  }) async {
    try {
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      return await showNotification(
        id: id,
        title: l10n.weeklyDigestTitle,
        body: body,
        payload: 'open_mentor',
        channelId: NotificationChannelIds.mentor,
        channelName: l10n.notifChannelMentor,
      );
    } catch (e) {
      _logger.w('Failed to show weekly digest $id', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> showMentorMessage({
    required int id,
    required String title,
    required String body,
  }) async {
    try {
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      await showNotification(
        id: id,
        title: title,
        body: body,
        payload: 'open_mentor',
        channelId: NotificationChannelIds.mentor,
        channelName: l10n.notifChannelMentor,
      );
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to show mentor message $id', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> cancelNotification(int id) async {
    try {
      await plugin.cancel(id);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to cancel notification $id', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> cancelAll() async {
    try {
      await plugin.cancelAll();
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to cancel all notifications', e);
      return Result.failure(e.toString());
    }
  }
}
