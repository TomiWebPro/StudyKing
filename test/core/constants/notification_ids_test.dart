import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/notification_ids.dart';

void main() {
  group('NotificationIds', () {
    test('dailyReminder is a stable alarm id', () {
      // The schedule path (EngagementScheduler / settings time
      // picker) and the cancel path (disabling the toggle) must
      // agree on the same numeric id or the alarm can never be
      // removed again.
      expect(NotificationIds.dailyReminder, isA<int>());
      expect(NotificationIds.dailyReminder, 9999);
    });

    test('badge band stays inside the int32 notification id range', () {
      // flutter_local_notifications rejects ids outside [-2^31, 2^31-1];
      // the whole reserved badge band must fit so no derived badge id can
      // ever be dropped by validateId.
      expect(NotificationIds.badgeBase, greaterThanOrEqualTo(0));
      expect(
        NotificationIds.badgeBase + NotificationIds.badgeHashMask,
        lessThanOrEqualTo(0x7FFFFFFF),
      );
      // The badge band is clear of the fixed ids below it.
      expect(
        NotificationIds.badgeBase,
        greaterThan(NotificationIds.lessonReadyBase),
      );
    });
  });
}
