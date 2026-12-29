import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/notification_ids.dart';

void main() {
  group('NotificationIds', () {
    test('fixed ids are stable alarm ids', () {
      // The schedule path (EngagementScheduler / settings time
      // picker) and the cancel path (disabling the toggle) must
      // agree on the same numeric id or the alarm can never be
      // removed again.
      expect(NotificationIds.dailyReminder, 9999);
      expect(NotificationIds.weeklyDigest, 9998);
    });

    test('every category owns a power-of-two band inside the int32 range', () {
      for (final category in NotificationIdCategory.values) {
        expect(category.base, greaterThanOrEqualTo(0), reason: category.name);
        expect(category.size, greaterThan(0), reason: category.name);
        expect(
          category.size & (category.size - 1),
          0,
          reason: '${category.name} size must be a power of two',
        );
        expect(
          category.maxId,
          lessThanOrEqualTo(NotificationIds.maxId),
          reason: category.name,
        );
      }
    });

    test('category bands are pairwise disjoint', () {
      // One test that iterates the enum instead of a hand-picked list:
      // a new category cannot silently overlap an existing one.
      final categories = NotificationIdCategory.values;
      for (var i = 0; i < categories.length; i++) {
        for (var j = i + 1; j < categories.length; j++) {
          final a = categories[i];
          final b = categories[j];
          expect(
            a.maxId < b.base || b.maxId < a.base,
            isTrue,
            reason: '${a.name} overlaps ${b.name}',
          );
        }
      }
    });

    test('boundary inputs stay inside their own category band', () {
      const boundaries = [
        0,
        1,
        0x7FFF,
        0x8000,
        0x7FFFFFFF,
        0x80000000,
        0xFFFFFFFF,
      ];
      for (final category in NotificationIdCategory.values) {
        for (final value in boundaries) {
          final id = category.allocate(value);
          expect(
            category.contains(id),
            isTrue,
            reason: '${category.name}.allocate($value) = $id',
          );
          expect(id, inInclusiveRange(0, NotificationIds.maxId));
        }
      }
    });

    test('string-derived ids stay in their bands and never cross', () {
      final keys = ['', 'session-abc', List.filled(512, 'x').join()];
      for (final key in keys) {
        final reminder = NotificationIds.lessonReminderId(key);
        final ready = NotificationIds.lessonReadyId(key);
        final badge = NotificationIds.badgeId(key);
        expect(
          NotificationIdCategory.lessonReminder.contains(reminder),
          isTrue,
        );
        expect(NotificationIdCategory.lessonReady.contains(ready), isTrue);
        expect(NotificationIdCategory.badge.contains(badge), isTrue);
        expect({reminder, ready, badge}, hasLength(3));
      }
    });

    test('scheduler ids wrap inside their band', () {
      const size = 1 << 13;
      final seen = <int>{};
      for (var i = 0; i < size * 2; i++) {
        final id = NotificationIds.schedulerId(i);
        expect(NotificationIdCategory.scheduler.contains(id), isTrue);
        seen.add(id);
      }
      expect(seen, hasLength(size));
    });

    test('wellbeing per-type ids stay in their own band', () {
      expect(NotificationIds.wellbeingReminderBase, 8000000);
      for (final id in NotificationIds.wellbeingReminderTypeIds.values) {
        expect(
          NotificationIdCategory.wellbeingReminder.contains(id),
          isTrue,
          reason: 'wellbeing id $id',
        );
      }
    });

    test('session-complete ids stay in their own band', () {
      for (final ms in [0, 1, 1024, 9998, 9999, 0x7FFFFFFFFFFFF]) {
        final id = NotificationIds.sessionCompleteId(
          DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
        );
        expect(NotificationIdCategory.sessionComplete.contains(id), isTrue);
      }
    });
  });
}
