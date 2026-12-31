import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/notification_channel_ids.dart';

void main() {
  group('NotificationChannelIds', () {
    const ids = NotificationChannelIds.allIds;

    test('allIds lists every declared channel id', () {
      final source = File('lib/core/constants/notification_channel_ids.dart')
          .readAsStringSync();
      final declared = RegExp(r"static const String \w+ = '([^']+)';")
          .allMatches(source)
          .map((m) => m.group(1)!)
          .toList();
      expect(ids, unorderedEquals(declared));
    });

    test('all channel IDs are unique', () {
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('all channel IDs follow studyking_ prefix format', () {
      for (final id in ids) {
        expect(id, startsWith('studyking_'));
        expect(id.length, greaterThan('studyking_'.length));
      }
    });
  });
}
