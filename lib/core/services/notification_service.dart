import 'dart:async';
import 'package:flutter/foundation.dart';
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

/// Which delivery path backs scheduled reminders (daily alarms, lesson alarms).
///
/// On platforms where `flutter_local_notifications` has no scheduling
/// implementation (Windows, Linux, web) the plugin throws
/// [UnimplementedError] for `zonedSchedule`, so daily reminders would
/// silently never fire. [NotificationService] detects that gap up front
/// (see [NotificationService.supportsSystemScheduling]) and retains those
/// reminders as in-app polling alarms instead, surfaced through
/// [NotificationService.dueFallbackReminders] and polled by
/// `EngagementScheduler`. The mode is queryable so settings UI can render
/// a "reminders use in-app fallback on this device" state instead of
/// leaving the user with a toggle that does nothing.
enum ReminderDeliveryMode {
  /// OS-level scheduled alarms (`zonedSchedule` / `periodicallyShow`).
  systemAlarm,

  /// In-app polling alarms: retained in memory and surfaced via
  /// [NotificationService.checkDueFallbackReminders] while the app runs.
  inAppPolling,
}

/// A reminder retained as an in-app polling alarm on platforms without
/// OS-level scheduling (see [ReminderDeliveryMode.inAppPolling]).
///
/// Daily reminders repeat every calendar day at the same wall-clock time
/// ([repeatsDaily] with a non-null [dailyTime]); lesson reminders are
/// one-shot ([repeatsDaily] is false).
class InAppReminder {
  final int id;
  final String title;
  final String body;
  final String? payload;

  /// Next local wall-clock fire time.
  final DateTime nextDue;

  /// Non-null for repeating daily reminders.
  final TimeOfDay? dailyTime;

  /// True for daily reminders (re-armed for the next calendar day after
  /// firing), false for one-shot lesson reminders.
  final bool repeatsDaily;

  const InAppReminder({
    required this.id,
    required this.title,
    required this.body,
    this.payload,
    required this.nextDue,
    this.dailyTime,
    required this.repeatsDaily,
  });

  InAppReminder copyWith({DateTime? nextDue}) {
    return InAppReminder(
      id: id,
      title: title,
      body: body,
      payload: payload,
      nextDue: nextDue ?? this.nextDue,
      dailyTime: dailyTime,
      repeatsDaily: repeatsDaily,
    );
  }
}

class NotificationService {
  static final _logger = const Logger('NotificationService');

  NotificationService();

  @visibleForTesting
  FlutterLocalNotificationsPlugin plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _timeZonesInitialized = false;
  Function(String?)? _onNotificationTap;
  AppLocalizations? _l10n;

  /// Instance-level platform override for tests (simulates running on
  /// Windows/Linux without touching the global
  /// `debugDefaultTargetPlatformOverride`).
  @visibleForTesting
  TargetPlatform? debugPlatformOverride;

  ReminderDeliveryMode _deliveryMode = ReminderDeliveryMode.systemAlarm;
  String? _fallbackReason;
  final Map<int, InAppReminder> _pendingFallback = {};
  final List<InAppReminder> _dueFallback = [];

  void setAppLocalizations(AppLocalizations l10n) {
    _l10n = l10n;
  }

  /// Whether the current platform can arm OS-level scheduled alarms.
  ///
  /// Capability is detected up front per platform instead of relying on
  /// catching [UnimplementedError] after the fact: only Android, iOS and
  /// macOS have a `zonedSchedule` implementation; Windows, Linux and web
  /// fall through to `throw UnimplementedError(...)` inside the plugin.
  bool get supportsSystemScheduling {
    if (kIsWeb) return false;
    final platform = debugPlatformOverride ?? defaultTargetPlatform;
    return platform == TargetPlatform.android ||
        platform == TargetPlatform.iOS ||
        platform == TargetPlatform.macOS;
  }

  /// Current delivery path (user-visible: UI can render the fallback state).
  ReminderDeliveryMode get deliveryMode => _deliveryMode;

  /// True once a reminder had to be retained as an in-app polling alarm.
  bool get isUsingInAppFallback =>
      _deliveryMode == ReminderDeliveryMode.inAppPolling;

  /// Why the fallback is active (null while on the system path).
  String? get fallbackReason => _fallbackReason;

  /// Alarms retained for in-app polling delivery (not yet due).
  List<InAppReminder> get pendingFallbackReminders =>
      List.unmodifiable(_pendingFallback.values);

  /// Reminders that became due via in-app polling and await user
  /// acknowledgement. This is the user-visible fallback state: even when
  /// an immediate `show()` also has no native handler (Windows), due
  /// reminders stay queryable here instead of being only `.w`-logged.
  List<InAppReminder> get dueFallbackReminders =>
      List.unmodifiable(_dueFallback);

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

  /// Lazily initializes the embedded time zone database and resolves the
  /// device's current time zone so scheduled alarms fire at the wall-clock
  /// time the user picked (not 24 hours from "now").
  Future<tz.Location> _resolveLocalLocation() async {
    if (!_timeZonesInitialized) {
      tz_data.initializeTimeZones();
      _timeZonesInitialized = true;
    }
    try {
      final timezone = await FlutterTimezone.getLocalTimezone();
      return tz.getLocation(timezone.identifier);
    } catch (e) {
      _logger.w('Could not resolve device time zone, defaulting to UTC', e);
      return tz.UTC;
    }
  }

  /// Marks the in-app fallback active with a user-presentable reason.
  /// Expected platform gaps log at `.w`, never `.e`.
  void _activateFallback(String reason) {
    _deliveryMode = ReminderDeliveryMode.inAppPolling;
    _fallbackReason = reason;
    _logger.w(reason);
  }

  /// Next local wall-clock fire time for a daily [remindAt], mirroring
  /// [nextDailyOccurrence] with calendar-day arithmetic so the wall-clock
  /// time stays stable across DST transitions (a calendar day is 23/25h).
  static DateTime _nextDailyWallClock(DateTime now, TimeOfDay remindAt) {
    final today = DateTime(
      now.year,
      now.month,
      now.day,
      remindAt.hour,
      remindAt.minute,
    );
    if (today.isBefore(now)) {
      return DateTime(
        now.year,
        now.month,
        now.day + 1,
        remindAt.hour,
        remindAt.minute,
      );
    }
    return today;
  }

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
  @visibleForTesting
  static tz.TZDateTime nextDailyOccurrence(
    tz.TZDateTime now,
    TimeOfDay remindAt,
  ) {
    final location = now.location;
    final today = tz.TZDateTime(
      location,
      now.year,
      now.month,
      now.day,
      remindAt.hour,
      remindAt.minute,
    );
    if (today.isBefore(now)) {
      return tz.TZDateTime(
        location,
        now.year,
        now.month,
        now.day + 1,
        remindAt.hour,
        remindAt.minute,
      );
    }
    return today;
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
      if (!supportsSystemScheduling) {
        // No OS scheduling implementation on this platform (Windows,
        // Linux, web): retain the reminder as an in-app polling alarm
        // instead of letting `zonedSchedule` throw UnimplementedError
        // and silently losing the reminder.
        final platform = debugPlatformOverride ?? defaultTargetPlatform;
        _activateFallback(
          'System scheduling unavailable on $platform; '
          'daily reminder $id retained as in-app polling alarm',
        );
        _pendingFallback[id] = InAppReminder(
          id: id,
          title: title,
          body: body,
          payload: payload,
          nextDue: _nextDailyWallClock(DateTime.now(), remindAt),
          dailyTime: remindAt,
          repeatsDaily: true,
        );
        return Result.success(null);
      }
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
  ///
  /// On platforms without OS-level scheduling (Windows, Linux, web) the
  /// reminder is retained as an in-app polling alarm instead (see
  /// [ReminderDeliveryMode.inAppPolling]) and success is still returned:
  /// the reminder is armed for foreground delivery via
  /// [checkDueFallbackReminders] rather than silently lost.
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

      if (!supportsSystemScheduling) {
        final platform = debugPlatformOverride ?? defaultTargetPlatform;
        final nowDt = DateTime.now();
        final fireDate = targetTime.isBefore(nowDt)
            ? nowDt.add(const Duration(seconds: 1))
            : targetTime;
        final localeName = l10n.localeName;
        final timeStr = DateFormat.jm(localeName).format(startTime);
        _activateFallback(
          'System scheduling unavailable on $platform; '
          'lesson reminder $sessionId retained as in-app polling alarm',
        );
        _pendingFallback[id] = InAppReminder(
          id: id,
          title: l10n.notifTitleUpcomingLesson,
          body: l10n.notificationUpcomingLessonBody(lessonTitle, timeStr),
          payload: 'lesson_reminder_$sessionId',
          nextDue: fireDate,
          repeatsDaily: false,
        );
        return Result.success(null);
      }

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

  /// Moves newly-due in-app alarms to [dueFallbackReminders] and re-arms
  /// repeating daily alarms for the next calendar day.
  ///
  /// Pure in-memory scan (no platform channel, no l10n required) so the
  /// foreground polling timer can call it cheaply every minute. Returns
  /// the reminders that became due on this call.
  Future<Result<List<InAppReminder>>> checkDueFallbackReminders({
    DateTime? now,
  }) async {
    try {
      final current = now ?? DateTime.now();
      final newlyDue = <InAppReminder>[];
      for (final entry in _pendingFallback.entries.toList()) {
        final reminder = entry.value;
        if (reminder.nextDue.isAfter(current)) continue;
        newlyDue.add(reminder);
        _dueFallback.add(reminder);
        if (reminder.repeatsDaily && reminder.dailyTime != null) {
          final dailyTime = reminder.dailyTime!;
          final rolled = DateTime(
            reminder.nextDue.year,
            reminder.nextDue.month,
            reminder.nextDue.day + 1,
            dailyTime.hour,
            dailyTime.minute,
          );
          _pendingFallback[entry.key] = reminder.copyWith(nextDue: rolled);
        } else {
          _pendingFallback.remove(entry.key);
        }
      }
      return Result.success(newlyDue);
    } catch (e) {
      _logger.w('Failed to check due in-app reminders', e);
      return Result.failure(e.toString());
    }
  }

  /// Dismisses due in-app reminders for [id] after the UI surfaced them.
  /// Pending future occurrences are kept; use [cancelNotification] to drop
  /// those too.
  Future<Result<void>> dismissDueFallbackReminder(int id) async {
    try {
      _dueFallback.removeWhere((r) => r.id == id);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to dismiss due in-app reminder $id', e);
      return Result.failure(e.toString());
    }
  }

  /// Clears all surfaced due in-app reminders (e.g. after a digest UI pass).
  Future<Result<void>> clearDueFallbackReminders() async {
    try {
      _dueFallback.clear();
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to clear due in-app reminders', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> cancelNotification(int id) async {
    final hadPending = _pendingFallback.remove(id) != null;
    final hadDue = _dueFallback.any((r) => r.id == id);
    _dueFallback.removeWhere((r) => r.id == id);
    try {
      await plugin.cancel(id);
      return Result.success(null);
    } catch (e) {
      if (hadPending || hadDue) {
        // Expected on platforms without OS scheduling: there is no OS
        // alarm to cancel; the retained in-app alarm above is already gone.
        _logger.w(
          'OS cancel unavailable for notification $id; in-app fallback entry cleared',
          e,
        );
        return Result.success(null);
      }
      _logger.w('Failed to cancel notification $id', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> cancelAll() async {
    final hadFallback =
        _pendingFallback.isNotEmpty || _dueFallback.isNotEmpty;
    _pendingFallback.clear();
    _dueFallback.clear();
    try {
      await plugin.cancelAll();
      return Result.success(null);
    } catch (e) {
      if (hadFallback) {
        // Expected on platforms without OS scheduling: the retained
        // in-app alarms above are already gone.
        _logger.w(
          'OS cancel-all unavailable; in-app fallback reminders cleared',
          e,
        );
        return Result.success(null);
      }
      _logger.w('Failed to cancel all notifications', e);
      return Result.failure(e.toString());
    }
  }
}
