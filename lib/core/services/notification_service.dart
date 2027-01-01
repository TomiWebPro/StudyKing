import 'dart:async';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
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

/// What OS-level notifications the current platform can actually deliver.
enum NotificationPlatformSupport {
  /// Display and OS-level scheduling are both available
  /// (Android, iOS, macOS).
  full,

  /// Notifications can be displayed but cannot be scheduled with the OS,
  /// so reminders only fire while the app process runs (Linux desktop).
  inAppOnly,

  /// The plugin has no implementation for this platform (Windows, web,
  /// Fuchsia): nothing can be shown or scheduled.
  unsupported,
}

class NotificationService {
  static final _logger = const Logger('NotificationService');

  NotificationService({
    bool Function()? isDeliveryEnabled,
    NotificationPlatformSupport? platformSupport,
    DateTime Function()? now,
  })  : _isDeliveryEnabled = isDeliveryEnabled,
        _platformSupportOverride = platformSupport,
        _now = now ?? DateTime.now;

  /// Master-switch gate (#1221): the "Enable Notifications" setting is
  /// injected here so every delivery path (immediate posts and OS-scheduled
  /// alarms), not only the scheduler's per-channel checks, honors it.
  /// Null means no gate: deliver everything (tests, early startup).
  final bool Function()? _isDeliveryEnabled;

  bool get _deliveryEnabled => _isDeliveryEnabled?.call() ?? true;

  final NotificationPlatformSupport? _platformSupportOverride;
  final DateTime Function() _now;

  /// In-app fallback timers (Linux), keyed by notification id. Static so
  /// several service instances arming the same id share (and replace) one
  /// timer instead of stacking duplicates.
  static final Map<int, Timer> _inAppTimers = {};

  /// Android 13+ POST_NOTIFICATIONS state observed by [init]: `null` =
  /// unknown/not applicable, `false` = denied. Static because the OS
  /// permission is process-wide and the service is created in several
  /// places.
  static bool? _notificationsPermissionGranted;

  /// Whether the Android notification permission is known to be denied.
  /// `null` when unknown or not applicable on this platform.
  bool? get notificationsPermissionGranted =>
      _notificationsPermissionGranted;

  /// Resets the process-wide permission state between tests.
  @visibleForTesting
  static void resetPermissionState() => _notificationsPermissionGranted = null;

  /// Cancels every pending in-app fallback timer between tests.
  @visibleForTesting
  static void resetInAppTimers() => _cancelAllInAppTimers();

  static void _cancelAllInAppTimers() {
    for (final timer in _inAppTimers.values) {
      timer.cancel();
    }
    _inAppTimers.clear();
  }

  /// Resolves the platform capability for an explicitly-passed platform,
  /// kept pure so every branch is testable (web is a compile-time constant
  /// that cannot be overridden in tests).
  @visibleForTesting
  static NotificationPlatformSupport supportFor({
    required bool isWeb,
    required TargetPlatform platform,
  }) {
    if (isWeb) return NotificationPlatformSupport.unsupported;
    switch (platform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return NotificationPlatformSupport.full;
      case TargetPlatform.linux:
        return NotificationPlatformSupport.inAppOnly;
      case TargetPlatform.windows:
      case TargetPlatform.fuchsia:
        return NotificationPlatformSupport.unsupported;
    }
  }

  /// OS notification capability of the current platform.
  NotificationPlatformSupport get platformSupport =>
      _platformSupportOverride ??
      supportFor(isWeb: kIsWeb, platform: defaultTargetPlatform);

  @visibleForTesting
  FlutterLocalNotificationsPlugin plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _timeZonesInitialized = false;
  Function(String?)? _onNotificationTap;
  AppLocalizations? _l10n;

  /// English fallback for the Linux notification action button: [init] may
  /// run during early startup before localizations resolve.
  static const String linuxActionFallback = 'Open';

  String _linuxActionName = linuxActionFallback;

  /// The action-button label last handed to the Linux notification plugin.
  @visibleForTesting
  String get linuxDefaultActionName => _linuxActionName;

  /// Localized Linux action label, or the English fallback before l10n
  /// resolves (init can run during early startup).
  String get _resolvedLinuxActionName {
    final l10n = _l10n;
    return l10n == null ? linuxActionFallback : l10n.notificationActionOpen;
  }

  void setAppLocalizations(AppLocalizations l10n) {
    _l10n = l10n;
    if (_initialized) {
      // init() may have run before localizations were available (app startup
      // wires the scheduler before l10n resolves), which skips channel
      // creation while still marking init final. Retry now that l10n arrived
      // so the Android channels actually exist (and pick up the locale).
      unawaited(_refreshChannels());
      unawaited(_refreshLinuxActionName());
    }
  }

  /// Pushes the localized Linux action label into the already-initialized
  /// Linux plugin after a language switch: the label is read from the
  /// initialization settings whenever a notification is added, so it must
  /// be re-registered to take effect without a restart (#318).
  Future<void> _refreshLinuxActionName() async {
    final name = _resolvedLinuxActionName;
    if (name == _linuxActionName) return;
    if (defaultTargetPlatform != TargetPlatform.linux) {
      _linuxActionName = name;
      return;
    }
    try {
      await plugin.initialize(
        InitializationSettings(
          linux: LinuxInitializationSettings(defaultActionName: name),
        ),
        onDidReceiveNotificationResponse: _onNotificationResponse,
      );
      _linuxActionName = name;
    } catch (e) {
      _logger.w('Failed to update the Linux notification action label', e);
    }
  }

  /// (Re)creates the Android notification channels, logging instead of
  /// throwing so late-l10n retries from [setAppLocalizations] stay silent.
  Future<void> _refreshChannels() async {
    try {
      await _createNotificationChannels();
    } catch (e) {
      _logger.w('Failed to (re)create notification channels', e);
    }
  }

  Future<Result<void>> init({Function(String?)? onNotificationTap}) async {
    // Keep the latest handler: EngagementScheduler calls init() repeatedly and
    // the callback registered with the plugin reads _onNotificationTap at
    // response time, so a later handler must not be dropped by the early
    // return. A null argument keeps the previously registered handler.
    _onNotificationTap = onNotificationTap ?? _onNotificationTap;
    if (_initialized) return Result.success(null);
    if (platformSupport == NotificationPlatformSupport.unsupported) {
      final platform = kIsWeb ? 'web' : defaultTargetPlatform.name;
      _logger.w('Notifications are not supported on $platform');
      return Result.failure(
          'Notifications are not supported on this platform');
    }
    try {
      const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosSettings = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      // macOS needs its own Darwin settings: a null InitializationSettings
      // .macOS makes initialize throw ArgumentError on macOS (#312).
      const macOSSettings = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      _linuxActionName = _resolvedLinuxActionName;
      final linuxSettings = LinuxInitializationSettings(
        defaultActionName: _linuxActionName,
      );
      final initSettings = InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
        macOS: macOSSettings,
        linux: linuxSettings,
      );

      final initialized = await plugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: _onNotificationResponse,
      );
      // On iOS/Darwin `initialize` returns the notification authorization
      // grant: an explicit `false` means the student denied permission, so
      // reporting success here would leave every reminder silently dead
      // while the settings toggles stay ON (#1444). `null` is returned on
      // platforms that expose no permission result and still counts as
      // success. `_initialized` stays false on denial so a later init retries
      // after the student re-enables notifications in system settings.
      // Elsewhere `false` means the plugin itself did not start.
      if (initialized == false) {
        if (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS) {
          _logger.w('Notification permission denied by the system');
          return Result.failure('notification permission denied');
        }
        _logger.w('Notification plugin initialization failed');
        return Result.failure('Notification plugin initialization failed');
      }

      await _createNotificationChannels();

      _initialized = true;
      await _requestAndroidNotificationsPermission();
      await _dispatchLaunchPayload();

      return Result.success(null);
    } catch (e) {
      _logger.w('NotificationService.init failed', e);
      return Result.failure(e.toString(), errorKind: classifyResultError(e));
    }
  }

  /// Whether the OS currently lets the app post notifications.
  ///
  /// Returns `null` on platforms without a notification-permission API
  /// (e.g. Linux) so callers can tell "unknown" apart from "denied".
  /// Android reports the POST_NOTIFICATIONS grant, iOS the alert
  /// authorization; both are read from the plugin, never from the app's
  /// own persisted toggles.
  Future<Result<bool?>> checkPermissions() async {
    try {
      final android = plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        return Result.success(await android.areNotificationsEnabled());
      }
      final ios = plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        final options = await ios.checkPermissions();
        return Result.success(options?.isEnabled);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to check notification permissions', e);
      return Result.failure(e.toString());
    }
  }

  /// Requests the OS notification permission (the Android 13+ prompt or
  /// the iOS authorization dialog) and returns the resulting grant.
  ///
  /// Returns `null` on platforms without a notification-permission API
  /// (e.g. Linux), where there is nothing to request.
  Future<Result<bool?>> requestPermissions() async {
    try {
      final android = plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        return Result.success(await android.requestNotificationsPermission());
      }
      final ios = plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        return Result.success(await ios.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        ));
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to request notification permissions', e);
      return Result.failure(e.toString());
    }
  }

  /// Requests the Android 13+ POST_NOTIFICATIONS runtime permission once the
  /// plugin is initialized (#313). On older Android versions the plugin
  /// returns null (nothing to request), which leaves the state unknown
  /// rather than denied.
  Future<void> _requestAndroidNotificationsPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final androidPlugin = plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin == null) return;
      final granted = await androidPlugin.requestNotificationsPermission();
      if (granted != null) {
        _notificationsPermissionGranted = granted;
      }
      if (granted == false) {
        _logger.w('Android notification permission was denied');
      }
    } catch (e) {
      _logger.w('Failed to request Android notification permission', e);
    }
  }

  /// Routes a payload that launched the app from a terminated state through
  /// the same tap handler as a tap while running (#309). Failures here are
  /// logged, never fatal: a missing payload must not break startup.
  Future<void> _dispatchLaunchPayload() async {
    try {
      final launchDetails = await plugin.getNotificationAppLaunchDetails();
      final payload = launchDetails?.notificationResponse?.payload;
      if (launchDetails?.didNotificationLaunchApp == true && payload != null) {
        _onNotificationTap?.call(payload);
      }
    } catch (e) {
      _logger.w('Failed to read notification launch details', e);
    }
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

  /// Resolves the device's current time zone, for callers that must include
  /// it in the identity of a scheduled reminder: a repeating OS alarm stays
  /// bound to the zone it was armed in, so an unchanged wall-clock time in a
  /// new zone is a different schedule and has to be re-armed (#1576).
  ///
  /// Falls back to a zone with the device's offset (logged) when the platform
  /// lookup fails, matching the scheduling fallback (#881).
  Future<Result<tz.Location>> resolveLocalLocation() async {
    return Result.success(await _resolveLocalLocation());
  }

  /// A database zone that keeps the device's wall clock: same offset now,
  /// in January and in July. A real zone id (not a synthetic one) because
  /// the platform plugin looks the name up again. UTC only when none fits.
  @visibleForTesting
  static tz.Location locationMatchingDeviceClock({
    required DateTime now,
    required Duration Function(DateTime date) offsetAt,
  }) {
    final dates = [now, DateTime(now.year, 1, 1, 12), DateTime(now.year, 7, 1, 12)];
    final wanted = [for (final date in dates) offsetAt(date)];
    bool matches(tz.Location location, int count) {
      for (var i = 0; i < count; i++) {
        final there = tz.TZDateTime.from(dates[i], location).timeZoneOffset;
        if (there != wanted[i]) return false;
      }
      return true;
    }

    final names = tz.timeZoneDatabase.locations.keys.toList()..sort();
    for (final count in [dates.length, 1]) {
      for (final name in names) {
        final location = tz.getLocation(name);
        if (matches(location, count)) return location;
      }
    }
    _logger.w('No time zone matches the device offset, using UTC');
    return tz.UTC;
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
      _logger.w('Could not resolve device time zone, matching by offset', e);
      return locationMatchingDeviceClock(
        now: _now(),
        offsetAt: (date) => date.timeZoneOffset,
      );
    }
  }

  /// Resolves the Android scheduling mode for time-critical reminders.
  ///
  /// Exact alarms need the user-granted `SCHEDULE_EXACT_ALARM` permission on
  /// Android 12+; when it is missing the OS rejects an exact schedule, so
  /// fall back to an inexact (batched) alarm instead of losing the reminder
  /// entirely (#1382). Non-Android platforms return null here and the mode is
  /// ignored by the iOS implementation anyway.
  Future<AndroidScheduleMode> _androidScheduleMode() async {
    final androidPlugin = plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final canScheduleExact =
        await androidPlugin?.canScheduleExactNotifications();
    return canScheduleExact == true
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
  }

  void _onNotificationResponse(NotificationResponse response) {
    _onNotificationTap?.call(response.payload);
  }

  /// Exposes the plugin response path so tests can verify which tap handler
  /// is active without a live platform channel.
  @visibleForTesting
  void handleNotificationResponse(NotificationResponse response) =>
      _onNotificationResponse(response);

  Future<Result<void>> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
    String? channelId,
    String? channelName,
    String? channelDescription,
  }) async {
    try {
      if (!_deliveryEnabled) {
        _logger.d('Notification $id suppressed: notifications disabled');
        return Result.success(null);
      }
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      if (platformSupport == NotificationPlatformSupport.unsupported) {
        return Result.failure(
          'Notifications are not supported on this platform',
        );
      }
      if (_notificationsPermissionGranted == false) {
        _logger.w('Notification $id not shown: permission denied');
        return Result.failure('Notification permission denied');
      }
      final androidDetails = AndroidNotificationDetails(
        channelId ?? NotificationChannelIds.general,
        channelName ?? l10n.notifChannelGeneral,
        // A custom channel id must carry its own description: the Android
        // plugin creates an unknown channel from these details, so the
        // general description would be persisted for it (#1383).
        channelDescription: channelDescription ?? l10n.notifChannelGeneralDesc,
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
  /// A time skipped by spring-forward (02:30 where 02:00 jumps to 03:00)
  /// fires that day shifted by the gap (03:30) rather than being skipped;
  /// a time repeated by fall-back fires at its first occurrence.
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

  /// Arms the repeating daily reminder at [remindAt].
  ///
  /// [location] pins the zone the alarm is armed in. Callers that already
  /// resolved the zone for their applied-spec check must pass it so the armed
  /// alarm and the recorded spec cannot disagree (#1576); when omitted the
  /// device zone is resolved here.
  Future<Result<void>> showDailyReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
    tz.Location? location,
  }) {
    return _scheduleRepeatingReminder(
      id: id,
      title: title,
      body: body,
      remindAt: remindAt,
      payload: payload,
      location: location,
      buildDetails: (l10n) => NotificationDetails(
        android: AndroidNotificationDetails(
          NotificationChannelIds.dailyReminder,
          l10n.notifChannelDailyReminder,
          channelDescription: l10n.notifChannelDailyReminderDesc,
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
    );
  }

  /// Arms a repeating wellbeing reminder (bedtime/break/pacing) at
  /// [remindAt] on the wellbeing channel.
  ///
  /// Shares [showDailyReminder]'s scheduling body so the two recurring
  /// reminder kinds keep the same zone handling, platform fallback and
  /// delivery gate; only the channel differs.
  Future<Result<void>> showWellbeingReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
    tz.Location? location,
  }) {
    return _scheduleRepeatingReminder(
      id: id,
      title: title,
      body: body,
      remindAt: remindAt,
      payload: payload,
      location: location,
      buildDetails: (l10n) => NotificationDetails(
        android: AndroidNotificationDetails(
          NotificationChannelIds.wellbeing,
          l10n.notifChannelWellbeing,
          channelDescription: l10n.notifChannelWellbeingDesc,
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
    );
  }

  /// Shared scheduling body for the recurring reminder alarms.
  ///
  /// [buildDetails] resolves the channel-specific details once l10n is
  /// available. The delivery gate is checked first so a suppressed reminder
  /// still succeeds on platforms where l10n was never set.
  Future<Result<void>> _scheduleRepeatingReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    required NotificationDetails Function(AppLocalizations l10n) buildDetails,
    String? payload,
    tz.Location? location,
  }) async {
    try {
      if (!_deliveryEnabled) {
        _logger.d('Reminder $id suppressed: notifications disabled');
        return Result.success(null);
      }
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      if (platformSupport == NotificationPlatformSupport.unsupported) {
        return Result.failure(
          'Notifications are not supported on this platform',
        );
      }
      if (_notificationsPermissionGranted == false) {
        _logger.w('Reminder $id not armed: permission denied');
        return Result.failure('Notification permission denied');
      }
      final details = buildDetails(l10n);

      final scheduleMode = await _androidScheduleMode();
      try {
        final local = location ?? await _resolveLocalLocation();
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
          androidScheduleMode: scheduleMode,
          matchDateTimeComponents: DateTimeComponents.time,
          payload: payload,
        );
      } catch (e) {
        // zonedSchedule is unavailable on some platforms. Where
        // periodicallyShow is implemented (e.g. Android) keep the daily
        // interval; Linux implements neither, so fall back to an in-app
        // timer that delivers the reminder while the app runs (#312, #478).
        if (platformSupport == NotificationPlatformSupport.inAppOnly) {
          _logger.w(
            'zonedSchedule unavailable, arming in-app daily reminder',
            e,
          );
          _armInAppDailyReminder(
            id: id,
            title: title,
            body: body,
            remindAt: remindAt,
            payload: payload,
          );
          return Result.success(null);
        }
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
          androidScheduleMode: scheduleMode,
          payload: payload,
        );
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to schedule reminder $id', e);
      return Result.failure(e.toString());
    }
  }

  /// Arms a Dart-side daily reminder for platforms whose OS cannot schedule
  /// notifications (Linux). The timer fires [remindAt] wall-clock time while
  /// the process runs and re-arms itself for the next day, so the reminder
  /// is not silently lost (#312).
  void _armInAppDailyReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
  }) {
    final now = _now();
    var next = DateTime(
      now.year,
      now.month,
      now.day,
      remindAt.hour,
      remindAt.minute,
    );
    if (!next.isAfter(now)) next = next.add(const Duration(days: 1));
    _inAppTimers[id]?.cancel();
    _inAppTimers[id] = Timer(next.difference(now), () {
      _inAppTimers.remove(id);
      unawaited(
        showNotification(id: id, title: title, body: body, payload: payload),
      );
      _armInAppDailyReminder(
        id: id,
        title: title,
        body: body,
        remindAt: remindAt,
        payload: payload,
      );
    });
  }

  /// Arms a one-shot in-app lesson reminder for platforms without OS
  /// scheduling (Linux). Fires once at [fireAt] while the app runs.
  void _armInAppLessonReminder({
    required int id,
    required String title,
    required String body,
    required DateTime fireAt,
    String? payload,
  }) {
    final delay = fireAt.difference(_now());
    _inAppTimers[id]?.cancel();
    _inAppTimers[id] = Timer(delay.isNegative ? Duration.zero : delay, () {
      _inAppTimers.remove(id);
      unawaited(
        showNotification(id: id, title: title, body: body, payload: payload),
      );
    });
  }

  Future<Result<void>> showRevisionNudge({
    required int id,
    required String topicName,
    // Kept for the tap payload: [topicName] is display text, the payload
    // must stay an id so a consumer can target the topic.
    String? topicId,
    required int daysSinceLastPractice,
  }) async {
    try {
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      return await showNotification(
        id: id,
        title: l10n.notifTitleTimeToReview,
        body: l10n.notificationTimeToReviewBody(daysSinceLastPractice, topicName),
        // The payload stays id-based for tap routing even when the visible
        // text carries the human-readable topic title (#2067).
        payload: 'topic_${topicId ?? topicName}',
        channelId: NotificationChannelIds.revision,
        channelName: l10n.notifChannelRevision,
        channelDescription: l10n.notifChannelRevisionDesc,
      );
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
      return await showNotification(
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
        channelDescription: l10n.notifChannelWellbeingDesc,
      );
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
      return await showNotification(
        id: id,
        title: l10n.notifTitlePlanAdjustment,
        body: l10n.notifBodyPlanAdjustment(consecutiveLowDays),
        payload: 'plan_adjustment',
        channelId: NotificationChannelIds.planning,
        channelName: l10n.notifChannelPlanning,
        channelDescription: l10n.notifChannelPlanningDesc,
      );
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
      return await showNotification(
        id: id,
        title: l10n.notifTitleUpcomingLesson,
        body: l10n.notificationUpcomingLessonBody(lessonTitle, timeStr),
        payload: 'lesson_${startTime.millisecondsSinceEpoch}',
        channelId: NotificationChannelIds.lessons,
        channelName: l10n.notifChannelLessons,
        channelDescription: l10n.notifChannelLessonsDesc,
      );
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
      return await showNotification(
        id: id,
        title: l10n.notifTitleTopicsNeedAttention,
        body: l10n.notifBodyLowMastery('$topicList$suffix'),
        payload: 'weak_topics',
        channelId: NotificationChannelIds.mastery,
        channelName: l10n.notifChannelMastery,
        channelDescription: l10n.notifChannelMasteryDesc,
      );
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
      return await showNotification(
        id: id,
        title: l10n.notifTitleBadgeUnlocked,
        body: l10n.notificationBadgeUnlockedBody(badgeName, badgeDescription),
        payload: 'badge_$badgeName',
        channelId: NotificationChannelIds.badges,
        channelName: l10n.notifChannelBadges,
        channelDescription: l10n.notifChannelBadgesDesc,
      );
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
  static int lessonNotificationId(String sessionId) =>
      NotificationIds.lessonReminderId(sessionId);

  /// Derives a stable OS notification ID for a "lesson ready" notification
  /// from the lesson id (see [lessonNotificationId] for the hashing rationale).
  ///
  /// Using a deterministic id — rather than a monotonic counter — makes the
  /// notification idempotent per lesson: re-running off-period prep for the
  /// same lesson replaces the previous "lesson ready" notification instead of
  /// stacking duplicates (Vision Next-Term §4.1 prep-to-live handoff).
  static int lessonReadyNotificationId(String lessonId) =>
      NotificationIds.lessonReadyId(lessonId);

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
  /// can track or cancel it later with [cancelLessonReminder]; a null
  /// payload means the alarm was suppressed by the delivery gate (#1221).
  Future<Result<int?>> scheduleLessonReminder({
    required String sessionId,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    try {
      if (!_deliveryEnabled) {
        _logger.d(
          'Lesson reminder $sessionId suppressed: notifications disabled',
        );
        return Result.success(null);
      }
      final l10n = _l10n;
      if (l10n == null) return Result.failure('l10n not initialized');
      if (platformSupport == NotificationPlatformSupport.unsupported) {
        return Result.failure(
          'Notifications are not supported on this platform',
        );
      }
      if (_notificationsPermissionGranted == false) {
        _logger.w(
          'Lesson reminder $sessionId not armed: permission denied',
        );
        return Result.failure('Notification permission denied');
      }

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

      try {
        await plugin.zonedSchedule(
          id,
          l10n.notifTitleUpcomingLesson,
          l10n.notificationUpcomingLessonBody(lessonTitle, timeStr),
          fireDate,
          details,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          androidScheduleMode: await _androidScheduleMode(),
          payload: 'lesson_reminder_$sessionId',
        );
      } catch (e) {
        if (platformSupport != NotificationPlatformSupport.inAppOnly) {
          _logger.w('Failed to schedule lesson reminder $sessionId', e);
          return Result.failure(e.toString());
        }
        // Linux cannot schedule with the OS; keep the reminder working
        // through an in-app timer while the process runs (#312).
        _logger.w(
          'zonedSchedule unavailable, arming in-app lesson reminder',
          e,
        );
        _armInAppLessonReminder(
          id: id,
          title: l10n.notifTitleUpcomingLesson,
          body: l10n.notificationUpcomingLessonBody(lessonTitle, timeStr),
          fireAt: fireDate.toLocal(),
          payload: 'lesson_reminder_$sessionId',
        );
      }
      return Result.success(id);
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
      return await showNotification(
        id: id,
        title: l10n.readyToContinueLearning,
        body: l10n.lessonReadyBody(topicTitle),
        payload: 'lesson_$lessonId',
        channelId: NotificationChannelIds.lessons,
        channelName: l10n.notifChannelLessons,
        channelDescription: l10n.notifChannelLessonsDesc,
      );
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
      return await showNotification(
        id: id,
        title: l10n.sessionComplete,
        body: l10n.sessionCompleted(minutes),
        channelId: NotificationChannelIds.general,
        channelName: l10n.notifChannelGeneral,
      );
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
        channelDescription: l10n.notifChannelMentorDesc,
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
      return await showNotification(
        id: id,
        title: title,
        body: body,
        payload: 'open_mentor',
        channelId: NotificationChannelIds.mentor,
        channelName: l10n.notifChannelMentor,
        channelDescription: l10n.notifChannelMentorDesc,
      );
    } catch (e) {
      _logger.w('Failed to show mentor message $id', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> cancelNotification(int id) async {
    _inAppTimers.remove(id)?.cancel();
    try {
      await plugin.cancel(id);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to cancel notification $id', e);
      return Result.failure(e.toString());
    }
  }

  /// IDs of the notifications the OS currently holds (pending one-shots and
  /// repeating alarms).
  ///
  /// Used to reconcile persisted "armed" flags with reality: the OS silently
  /// drops scheduled alarms on force-stop, reboot, permission revocation or
  /// when iOS hits its 64-notification cap, and a flag that trusts the last
  /// successful arm would then suppress the fallback forever (#476).
  Future<Result<Set<int>>> pendingNotificationIds() async {
    try {
      final pending = await plugin.pendingNotificationRequests();
      return Result.success(pending.map((p) => p.id).toSet());
    } catch (e) {
      _logger.w('Failed to read pending notifications', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> cancelAll() async {
    _cancelAllInAppTimers();
    try {
      await plugin.cancelAll();
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to cancel all notifications', e);
      return Result.failure(e.toString());
    }
  }
}
