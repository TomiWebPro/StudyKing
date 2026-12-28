import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/routes/notification_payload_router.dart';

void main() {
  group('notificationRouteForPayload (#309)', () {
    test('routes the daily reminder to the dashboard', () {
      expect(
        notificationRouteForPayload('daily_reminder'),
        AppRoutes.dashboard,
      );
    });

    test('routes mentor payloads to the mentor screen', () {
      expect(notificationRouteForPayload('open_mentor'), AppRoutes.mentor);
      expect(
        notificationRouteForPayload('overwork_warning'),
        AppRoutes.mentor,
      );
    });

    test('routes the plan adjustment payload to the planner', () {
      expect(
        notificationRouteForPayload('plan_adjustment'),
        AppRoutes.planner,
      );
    });

    test('routes every lesson payload shape to the planner', () {
      // Upcoming-lesson reminder (start time), OS-armed lesson reminder
      // (session id) and lesson-ready (lesson id) all carry a `lesson_`
      // prefix and no id the planner route could deep-link with.
      expect(
        notificationRouteForPayload('lesson_1720000000000'),
        AppRoutes.planner,
      );
      expect(
        notificationRouteForPayload('lesson_reminder_session-1'),
        AppRoutes.planner,
      );
      expect(notificationRouteForPayload('lesson_lesson-42'), AppRoutes.planner);
    });

    test('routes topic payloads to the topic list', () {
      expect(
        notificationRouteForPayload('topic_Algebra'),
        AppRoutes.topicList,
      );
      expect(notificationRouteForPayload('weak_topics'), AppRoutes.topicList);
    });

    test('badge and unknown payloads have no destination', () {
      expect(notificationRouteForPayload('badge_First steps'), isNull);
      expect(notificationRouteForPayload('something_unexpected'), isNull);
      expect(notificationRouteForPayload(''), isNull);
      expect(notificationRouteForPayload('   '), isNull);
      expect(notificationRouteForPayload(null), isNull);
    });
  });
}
