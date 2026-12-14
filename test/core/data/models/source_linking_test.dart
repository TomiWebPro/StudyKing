import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/source_model.dart';

void main() {
  group('Source multi-topic linking', () {
    test('defaults topicIds and syllabusTopicIds to empty', () {
      final source = Source(id: 's1', title: 'T', type: SourceType.pdf);
      expect(source.topicIds, isEmpty);
      expect(source.syllabusTopicIds, isEmpty);
      // Behavioral: primary topicId stays the back-compat single link.
      expect(source.topicId, isEmpty);
    });

    test('toJson/fromJson round-trips topicIds and syllabusTopicIds', () {
      final original = Source(
        id: 's1',
        title: 'T',
        type: SourceType.pdf,
        topicId: 't1',
        topicIds: const ['t1', 't2'],
        syllabusTopicIds: const ['t1', 't2', 't3'],
      );
      final json = original.toJson();
      expect(json['topicIds'], ['t1', 't2']);
      expect(json['syllabusTopicIds'], ['t1', 't2', 't3']);
      final restored = Source.fromJson(json);
      expect(restored.topicIds, ['t1', 't2']);
      expect(restored.syllabusTopicIds, ['t1', 't2', 't3']);
      expect(restored.topicId, 't1');
    });

    test('fromJson parses topicIds when syllabusTopicIds key is missing', () {
      final restored = Source.fromJson({
        'id': 'partial',
        'title': 'Partial',
        'type': 'pdf',
        'topicIds': ['t1', 't2'],
      });
      // Behavioral: present linking key is honored, missing one defaults.
      expect(restored.topicIds, ['t1', 't2']);
      expect(restored.syllabusTopicIds, isEmpty);
    });

    test('fromJson defaults missing linking keys to empty (migration-safe)', () {
      final restored = Source.fromJson({
        'id': 'legacy',
        'title': 'Legacy',
        'type': 'pdf',
      });
      expect(restored.topicIds, isEmpty);
      expect(restored.syllabusTopicIds, isEmpty);
    });

    test('copyWith preserves and updates linking lists', () {
      final original = Source(
        id: 's1',
        title: 'T',
        type: SourceType.pdf,
        topicIds: const ['t1'],
      );
      final updated = original.copyWith(topicIds: ['t1', 't2'], syllabusTopicIds: ['t9']);
      expect(updated.topicIds, ['t1', 't2']);
      expect(updated.syllabusTopicIds, ['t9']);
      // Behavioral: original is untouched (immutability for Hive caching).
      expect(original.topicIds, ['t1']);
      expect(original.syllabusTopicIds, isEmpty);
    });

    test('copyWith with null preserves original linking lists', () {
      final original = Source(
        id: 's1',
        title: 'T',
        type: SourceType.pdf,
        topicIds: const ['t1'],
        syllabusTopicIds: const ['s1'],
      );
      final copy = original.copyWith();
      expect(copy.topicIds, ['t1']);
      expect(copy.syllabusTopicIds, ['s1']);
    });
  });
}
