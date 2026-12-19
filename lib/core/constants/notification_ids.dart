/// One owner of the OS notification id namespace.
///
/// `flutter_local_notifications` validates every id against the signed int32
/// range (`validateId` in the platform interface), and the OS treats the id as
/// the identity of a notification: two producers that mint the same number
/// silently replace each other's notification. The partition therefore lives
/// here, in one place, and every producer allocates through
/// [NotificationIdCategory] instead of computing `base + hash` itself.
///
/// Each category owns a disjoint band. Derived categories have a power-of-two
/// size so a hash is bounded with a single mask; fixed categories have size 1,
/// so their id is always the base.
enum NotificationIdCategory {
  /// Recurring weekly accountability digest. A fixed id (rather than the
  /// scheduler's rolling counter) lets a later week's digest replace the
  /// previous one instead of stacking stale copies in the notification shade.
  weeklyDigest(base: 9998, size: 1),

  /// Recurring daily-study-reminder alarm, registered and cancelled
  /// exclusively through this id.
  dailyReminder(base: 9999, size: 1),

  /// Rolling one-shot ids for engagement nudges. The counter behind this band
  /// is persisted across runs (see `EngagementScheduler`), so a relaunch
  /// continues the sequence instead of overwriting the previous run's nudges.
  scheduler(base: 1 << 10, size: 1 << 13),

  /// Completion notice for a finished study session, derived from the clock.
  /// Kept out of the fixed/counter range it used to share.
  sessionComplete(base: 1 << 14, size: 1 << 16),

  /// Upcoming-lesson one-shot alarms, derived from the session id so the same
  /// alarm can be cancelled/rescheduled consistently across processes.
  lessonReminder(base: 1 << 20, size: 1 << 20),

  /// "Lesson ready" notifications, derived from the lesson id so re-running
  /// off-period prep for a lesson replaces rather than stacks duplicates
  /// (Vision Next-Term §4.1 prep-to-live handoff).
  lessonReady(base: 2 << 20, size: 1 << 20),

  /// Badge-unlocked notifications, derived from the badge id so each badge
  /// owns a stable id.
  badge(base: 3 << 20, size: 1 << 22),

  /// Recurring wellbeing reminder alarms (bedtime/break/pacing). The
  /// per-type ids in [NotificationIds.wellbeingReminderTypeIds] sit inside
  /// this band; its base stays 8000000 so alarms armed before the unified
  /// allocator keep their ids.
  wellbeingReminder(base: 8000000, size: 8);

  const NotificationIdCategory({required this.base, required this.size})
    : assert(base >= 0),
      assert(size > 0),
      assert((size & (size - 1)) == 0, 'size must be a power of two');

  /// First id owned by this category.
  final int base;

  /// Number of ids owned by this category (always a power of two).
  final int size;

  /// Last id owned by this category, inclusive.
  int get maxId => base + size - 1;

  /// Mask that maps any non-negative value into `[0, size)`.
  int get mask => size - 1;

  /// Whether [id] belongs to this category.
  bool contains(int id) => id >= base && id <= maxId;

  /// Maps [value] into this category's band.
  ///
  /// Bands are small compared to the int32 namespace, so distinct values may
  /// share an id within a category: that only replaces a pending notification
  /// of the same category, never one owned by another category.
  int allocate(int value) {
    assert(value >= 0, 'notification id input must be non-negative');
    final id = base + (value & mask);
    assert(id <= NotificationIds.maxId);
    return id;
  }
}

/// Numeric ids for scheduled notifications.
///
/// Schedule and cancel paths must agree on the same id: an alarm registered
/// with one id cannot be removed with another. Every id is minted by
/// [NotificationIdCategory], never by a producer's own `base + hash`.
class NotificationIds {
  const NotificationIds._();

  /// Largest id accepted by the notification plugin (signed int32 max).
  static const int maxId = 0x7FFFFFFF;

  /// Deterministic DJB2 hash used to derive ids from stable string keys.
  ///
  /// Not [String.hashCode]: that is salted per process, so an alarm armed in
  /// one run could never be cancelled after a restart.
  static int hash(String value) {
    var hash = 5381;
    for (final c in value.codeUnits) {
      hash = ((hash << 5) + hash + c) & maxId;
    }
    return hash;
  }

  /// Fixed id of the recurring daily-study-reminder alarm.
  static int get dailyReminder => NotificationIdCategory.dailyReminder.base;

  /// Fixed id of the weekly accountability digest notification.
  static int get weeklyDigest => NotificationIdCategory.weeklyDigest.base;

  /// Rolling id for an engagement nudge from a persisted [counter].
  static int schedulerId(int counter) =>
      NotificationIdCategory.scheduler.allocate(counter);

  /// Base id for the recurring wellbeing reminder alarms
  /// (bedtime/break/pacing). Each reminder type owns a stable id in
  /// [wellbeingReminderTypeIds] so a later sync can cancel exactly the
  /// alarm it armed. This is the base of
  /// [NotificationIdCategory.wellbeingReminder], above the badge band.
  static const int wellbeingReminderBase = 8000000;

  /// Stable per-type ids for the wellbeing reminder alarms. Explicit
  /// constants (not list indices) so reordering or removing a type can
  /// never re-target an already armed alarm.
  static const Map<String, int> wellbeingReminderTypeIds = {
    'bedtime': wellbeingReminderBase + 1,
    'break': wellbeingReminderBase + 2,
    'pacing': wellbeingReminderBase + 3,
  };

  /// Completion-notice id for a session finished at [now].
  static int sessionCompleteId(DateTime now) => NotificationIdCategory
      .sessionComplete
      .allocate(now.millisecondsSinceEpoch);

  /// Upcoming-lesson alarm id for [sessionId].
  static int lessonReminderId(String sessionId) =>
      NotificationIdCategory.lessonReminder.allocate(hash(sessionId));

  /// "Lesson ready" id for [lessonId].
  static int lessonReadyId(String lessonId) =>
      NotificationIdCategory.lessonReady.allocate(hash(lessonId));

  /// Badge-unlocked id for [badgeId].
  static int badgeId(String badgeId) =>
      NotificationIdCategory.badge.allocate(hash(badgeId));
}
