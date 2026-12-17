import 'app_router.dart';

/// Maps a notification payload to the route it should open (#309).
///
/// Payloads are structured syntax produced by NotificationService (for
/// example `lesson_172...`, `topic_Algebra` or `open_mentor`), so matching
/// their prefixes is deterministic parsing of our own grammar - not an
/// interpretation of free-text user input.
///
/// Returns `null` when the payload has no navigable destination (badge
/// notifications, unknown or empty payloads); callers must then leave the
/// user where they are.
String? notificationRouteForPayload(String? payload) {
  if (payload == null) return null;
  final value = payload.trim();
  if (value.isEmpty) return null;
  switch (value) {
    case 'daily_reminder':
      return AppRoutes.dashboard;
    case 'open_mentor':
    case 'overwork_warning':
      return AppRoutes.mentor;
    case 'plan_adjustment':
      return AppRoutes.planner;
    case 'weak_topics':
      return AppRoutes.topicList;
  }
  if (value.startsWith('topic_')) return AppRoutes.topicList;
  if (value.startsWith('lesson_')) return AppRoutes.planner;
  // badge_* and anything unknown: nothing to open.
  return null;
}
