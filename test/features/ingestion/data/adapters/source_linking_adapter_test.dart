import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/adapters/source_adapter.dart';
import '../../../../helpers/hive_test_utils.dart';

void main() {
  group('SourceAdapter linking fields', () {
    test('round-trips topicIds and syllabusTopicIds', () {
      final adapter = SourceAdapter();
      final source = Source(
        id: 'src1',
        title: 'T',
        type: SourceType.pdf,
        topicId: 't1',
        topicIds: const ['t1', 't2'],
        syllabusTopicIds: const ['t1', 't2', 't3'],
      );
      final cache = <int, dynamic>{};
      adapter.write(TestBinaryWriter(cache), source);
      final restored = adapter.read(TestBinaryReader(cache));
      // Behavioral: full edge sets survive Hive persistence.
      expect(restored.topicIds, ['t1', 't2']);
      expect(restored.syllabusTopicIds, ['t1', 't2', 't3']);
      expect(restored.topicId, 't1');
    });

    test('round-trips empty linking lists', () {
      final adapter = SourceAdapter();
      final source = Source(id: 'src2', title: 'T', type: SourceType.pdf);
      final cache = <int, dynamic>{};
      adapter.write(TestBinaryWriter(cache), source);
      final restored = adapter.read(TestBinaryReader(cache));
      expect(restored.topicIds, isEmpty);
      expect(restored.syllabusTopicIds, isEmpty);
    });

    test('reads legacy payload without new fields as empty (migration-safe)', () {
      final adapter = SourceAdapter();
      // Simulate a legacy write: only fields 0..24 (writeByte 25).
      // Build the raw field map manually and read via the adapter's
      // tolerant `?? []` defaults for 25/26.
      final legacy = Source(id: 'legacy', title: 'Old', type: SourceType.pdf, topicId: 't1');
      final cache = <int, dynamic>{};
      adapter.write(TestBinaryWriter(cache), legacy);
      // The current writer includes 25/26, so emulate legacy by dropping them:
      // field layout is [numFields, k0, v0, k1, v1, ...]; numFields=27 now.
      // Remove the last four entries (k25,v25,k26,v26) to mimic a 25-field box.
      final trimmed = <int, dynamic>{};
      final totalEntries = cache.length;
      // cache[0] is numFields; entries follow in pairs.
      for (var i = 0; i < totalEntries - 4; i++) {
        trimmed[i] = cache[i];
      }
      trimmed[0] = 25;
      final restored = adapter.read(TestBinaryReader(trimmed));
      // Behavioral: legacy boxes load instead of crashing, edges default empty.
      expect(restored.id, 'legacy');
      expect(restored.topicId, 't1');
      expect(restored.topicIds, isEmpty);
      expect(restored.syllabusTopicIds, isEmpty);
    });
  });
}
