/// Numeric IDs for scheduled notifications.
///
/// Schedule and cancel paths must agree on the same ID: an alarm
/// registered with one ID cannot be removed with another, so the
/// daily-reminder alarm is registered and cancelled exclusively
/// through [NotificationIds.dailyReminder].
class NotificationIds {
  const NotificationIds._();

  /// ID of the recurring daily-study-reminder alarm.
  static const int dailyReminder = 9999;

  /// ID of the weekly accountability digest notification. A fixed ID (rather
  /// than the scheduler's rolling `_notificationIdCounter`) lets a later week's
  /// digest replace the previous one instead of stacking stale copies in the
  /// notification shade.
  static const int weeklyDigest = 9998;

  /// Base id for upcoming-lesson one-shot alarms. Derived from the session id
  /// (see `NotificationService.lessonNotificationId`) so the same lesson alarm
  /// can be cancelled/rescheduled consistently. Kept well above the scheduler's
  /// rolling `_notificationIdCounter` (1000+) and the daily-reminder id (9999)
  /// to avoid id collisions with recurring nudges.
  static const int lessonReminderBase = 1000000;

  /// Base id for "lesson ready" notifications. Derived from the lesson id
  /// (see `NotificationService.lessonReadyNotificationId`) so a re-run of
  /// prep for the same lesson replaces — rather than stacks — the previous
  /// notification (Vision Next-Term §4.1 prep-to-live handoff).
  static const int lessonReadyBase = 2000000;

  /// Base id for badge-unlocked notifications. Derived from the badge id
  /// (see `BadgeService.badgeNotificationId`) so each badge owns a stable
  /// id. The hash is masked with [badgeHashMask], keeping every badge id
  /// inside the reserved band `[badgeBase, badgeBase + badgeHashMask]` —
  /// well within the plugin's int32 range and clear of the fixed ids, the
  /// scheduler counter, and the lesson bands above.
  static const int badgeBase = 3000000;

  /// Mask applied to the badge-id hash, bounding badge ids to
  /// `[badgeBase, badgeBase + badgeHashMask]` (22 bits of hash space).
  static const int badgeHashMask = 0x3FFFFF;

  /// Base id for the recurring wellbeing reminder alarms
  /// (bedtime/break/pacing). Each reminder type owns a stable id in
  /// [wellbeingReminderTypeIds] so a later sync can cancel exactly the
  /// alarm it armed. The band starts above the badge band
  /// ([badgeBase] + [badgeHashMask]) and stays far below the plugin's
  /// int32 limit.
  static const int wellbeingReminderBase = 8000000;

  /// Stable per-type ids for the wellbeing reminder alarms. Explicit
  /// constants (not list indices) so reordering or removing a type can
  /// never re-target an already armed alarm.
  static const Map<String, int> wellbeingReminderTypeIds = {
    'bedtime': wellbeingReminderBase + 1,
    'break': wellbeingReminderBase + 2,
    'pacing': wellbeingReminderBase + 3,
  };

  /// Base id for mentor wellbeing notifications. The scheduler shows one
  /// notification per generated mentor message, offset by its index, so a
  /// multi-message wellbeing check never collapses into a single
  /// notification. Kept in its own band clear of [wellbeingReminderBase]
  /// (8000000, used by the recurring wellbeing reminder alarms) and the
  /// badge band above.
  static const int mentorNudgeBase = 9000000;
}
