import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/notification_channel_ids.dart';

void main() {
  group('NotificationChannelIds', () {
    test('allIds is non-empty and every channel ID is unique', () {
      // Both expectations derive from allIds itself: a channel added to the
      // list is covered automatically, and a duplicate collides in the set.
      expect(NotificationChannelIds.allIds, isNotEmpty);
      final ids = NotificationChannelIds.allIds.toSet();
      expect(ids.length, NotificationChannelIds.allIds.length);
    });

    test('all channel IDs follow studyking_ prefix format', () {
      for (final id in NotificationChannelIds.allIds) {
        expect(id, startsWith('studyking_'));
        expect(id.length, greaterThan('studyking_'.length));
      }
    });
  });
}
