import 'package:flutter_test/flutter_test.dart';
import 'package:hive/src/adapters/date_time_adapter.dart';
import 'package:hive/src/binary/binary_reader_impl.dart';
import 'package:hive/src/binary/binary_writer_impl.dart';
import 'package:hive/src/registry/type_registry_impl.dart';
import 'package:studyking/features/practice/data/adapters/mastery_state_adapter.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import '../../../../helpers/hive_test_utils.dart';


TestBinaryReader _frameReader(Map<int, dynamic> fields) {
  final cache = <int, dynamic>{0: fields.length};
  var position = 1;
  fields.forEach((key, value) {
    cache[position++] = key;
    cache[position++] = value;
  });
  return TestBinaryReader(cache);
}

void main() {
  group('MasteryStateAdapter', () {
    test('typeId is 16', () {
      expect(MasteryStateAdapter().typeId, 16);
    });

    test('write/read round-trip with all fields', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(MasteryStateAdapter());
      final adapter = MasteryStateAdapter();
      final now = DateTime.now();
      final source = MasteryState(
        studentId: 'student1',
        topicId: 'topic1',
        accuracy: 0.85,
        confidenceTrend: 0.75,
        speedTrend: 0.65,
        forgettingRisk: 0.1,
        totalAttempts: 20,
        correctAttempts: 17,
        averageTimeMs: 45000.0,
        lastAttempt: now,
        lastUpdated: now,
        currentStreak: 5,
        bestStreak: 8,
        recentConfidence: [3, 4, 5],
        recentAccuracy: [0.8, 0.9, 0.85],
        masteryLevel: MasteryLevel.proficient,
        readinessScore: 0.9,
        reviewUrgency: 0.2,
        weakSubtopics: ['subtopic_a'],
        subjectId: 'math-101',
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.studentId, 'student1');
      expect(restored.topicId, 'topic1');
      expect(restored.accuracy, 0.85);
      expect(restored.confidenceTrend, 0.75);
      expect(restored.speedTrend, 0.65);
      expect(restored.forgettingRisk, 0.1);
      expect(restored.totalAttempts, 20);
      expect(restored.correctAttempts, 17);
      expect(restored.averageTimeMs, 45000.0);
      expect(restored.lastAttempt.millisecondsSinceEpoch, now.millisecondsSinceEpoch);
      expect(restored.lastUpdated.millisecondsSinceEpoch, now.millisecondsSinceEpoch);
      expect(restored.currentStreak, 5);
      expect(restored.bestStreak, 8);
      expect(restored.recentConfidence, [3, 4, 5]);
      expect(restored.recentAccuracy, [0.8, 0.9, 0.85]);
      expect(restored.masteryLevel, MasteryLevel.proficient);
      expect(restored.readinessScore, 0.9);
      expect(restored.reviewUrgency, 0.2);
      expect(restored.weakSubtopics, ['subtopic_a']);
      expect(restored.subjectId, 'math-101');
    });

    test('write/read with minimal fields', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(MasteryStateAdapter());
      final adapter = MasteryStateAdapter();
      final now = DateTime.now();
      final source = MasteryState(studentId: 's1', topicId: 't1', lastAttempt: now, lastUpdated: now);

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.studentId, 's1');
      expect(restored.topicId, 't1');
      expect(restored.accuracy, 0.0);
      expect(restored.confidenceTrend, 0.5);
      expect(restored.speedTrend, 0.5);
      expect(restored.forgettingRisk, 0.0);
      expect(restored.totalAttempts, 0);
      expect(restored.correctAttempts, 0);
      expect(restored.averageTimeMs, 0.0);
      expect(restored.currentStreak, 0);
      expect(restored.bestStreak, 0);
      expect(restored.recentConfidence, isEmpty);
      expect(restored.recentAccuracy, isEmpty);
      expect(restored.masteryLevel, MasteryLevel.novice);
      expect(restored.readinessScore, 0.0);
      expect(restored.reviewUrgency, 0.0);
      expect(restored.weakSubtopics, isEmpty);
      expect(restored.subjectId, isEmpty);
    });

    test('write/read with empty lists', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(MasteryStateAdapter());
      final adapter = MasteryStateAdapter();
      final now = DateTime.now();
      final source = MasteryState(
        studentId: 's1',
        topicId: 't1',
        lastAttempt: now,
        lastUpdated: now,
        recentConfidence: [],
        recentAccuracy: [],
        weakSubtopics: [],
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.recentConfidence, isEmpty);
      expect(restored.recentAccuracy, isEmpty);
      expect(restored.weakSubtopics, isEmpty);
    });

    test('write/read for all MasteryLevel values', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(MasteryStateAdapter());
      final adapter = MasteryStateAdapter();
      final now = DateTime.now();

      for (final level in MasteryLevel.values) {
        final source = MasteryState(
          studentId: 's1',
          topicId: 't1',
          lastAttempt: now,
          lastUpdated: now,
          masteryLevel: level,
        );

        final writer = BinaryWriterImpl(registry);
        adapter.write(writer, source);
        final reader = BinaryReaderImpl(writer.toBytes(), registry);
        final restored = adapter.read(reader);

        expect(restored.masteryLevel, level);
      }
    });

    test('write/read with extreme numeric values', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(MasteryStateAdapter());
      final adapter = MasteryStateAdapter();
      final now = DateTime.now();
      final source = MasteryState(
        studentId: 's-extreme',
        topicId: 't-extreme',
        accuracy: 1.0,
        confidenceTrend: 0.0,
        speedTrend: 1.0,
        forgettingRisk: 1.0,
        totalAttempts: 999999,
        correctAttempts: 0,
        averageTimeMs: double.maxFinite,
        lastAttempt: now,
        lastUpdated: now,
        currentStreak: 100,
        bestStreak: 100,
        recentConfidence: [0, 5, 10],
        recentAccuracy: [0.0, 0.5, 1.0],
        masteryLevel: MasteryLevel.expert,
        readinessScore: 1.0,
        reviewUrgency: 1.0,
        weakSubtopics: ['a', 'b', 'c'],
      );

      final writer = BinaryWriterImpl(registry);
      adapter.write(writer, source);
      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.accuracy, 1.0);
      expect(restored.confidenceTrend, 0.0);
      expect(restored.speedTrend, 1.0);
      expect(restored.forgettingRisk, 1.0);
      expect(restored.totalAttempts, 999999);
      expect(restored.correctAttempts, 0);
      expect(restored.currentStreak, 100);
      expect(restored.bestStreak, 100);
      expect(restored.recentConfidence, [0, 5, 10]);
      expect(restored.recentAccuracy, [0.0, 0.5, 1.0]);
      expect(restored.masteryLevel, MasteryLevel.expert);
      expect(restored.readinessScore, 1.0);
      expect(restored.reviewUrgency, 1.0);
      expect(restored.weakSubtopics, ['a', 'b', 'c']);
    });

    test('out-of-range enum index decodes to a fallback (#2578)', () {
      final cache = <int, dynamic>{};
      final writer = TestBinaryWriter(cache);
      writer.writeByte(5); // number of fields
      writer.writeByte(0);
      writer.write('s1');
      writer.writeByte(1);
      writer.write('t1');
      writer.writeByte(9);
      writer.write(DateTime(2026, 1, 1));
      writer.writeByte(10);
      writer.write(DateTime(2026, 1, 2));
      writer.writeByte(15);
      writer.write(999); // out-of-range MasteryLevel index

      final restored = MasteryStateAdapter().read(TestBinaryReader(cache));

      expect(restored.studentId, 's1');
      expect(restored.masteryLevel, MasteryLevel.novice);
    });
  });

  group('malformed frames (#2820)', () {
    test('mixed-type recentConfidence/weakSubtopics are filtered at read', () {
      final now = DateTime(2026, 1, 1);
      final restored = MasteryStateAdapter().read(_frameReader({
        0: 's1',
        1: 't1',
        9: now,
        10: now,
        13: [1, 'bad', 3],
        18: ['algebra', 42, 'geometry'],
      }));
      // Iterating must not throw a deferred TypeError.
      expect(restored.recentConfidence, [1, 3]);
      expect(restored.weakSubtopics, ['algebra', 'geometry']);
    });

    test('non-list recentConfidence degrades to empty', () {
      final now = DateTime(2026, 1, 1);
      final restored = MasteryStateAdapter().read(_frameReader({
        0: 's1',
        1: 't1',
        9: now,
        10: now,
        13: 'corrupt',
        18: 7,
      }));
      expect(restored.recentConfidence, isEmpty);
      expect(restored.weakSubtopics, isEmpty);
    });
  });
}
