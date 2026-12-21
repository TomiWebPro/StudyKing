import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive/src/adapters/date_time_adapter.dart';
import 'package:hive/src/binary/binary_reader_impl.dart';
import 'package:hive/src/binary/binary_writer_impl.dart';
import 'package:hive/src/registry/type_registry_impl.dart';
import 'package:studyking/core/data/adapters/learning_preference_adapter.dart';
import 'package:studyking/core/data/models/learning_preference_model.dart';

import '../../../helpers/hive_test_utils.dart';

late String _hivePath;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('lp_adapter_test_');
    _hivePath = dir.path;
    Hive.init(_hivePath);
    Hive.registerAdapter(LearningPreferenceAdapter());
  });

  tearDownAll(() async {
    await Hive.deleteFromDisk();
    await Hive.close();
    await Directory(_hivePath).delete(recursive: true);
  });

  group('LearningPreferenceAdapter', () {
    test('typeId is 43', () => expect(LearningPreferenceAdapter().typeId, 43));

    test('read without lastUpdated uses epoch sentinel, not now', () {
      final adapter = LearningPreferenceAdapter();
      // numOfFields=1, field 0 (studentId); no field 7 (lastUpdated).
      final cache = <int, dynamic>{0: 1, 1: 0, 2: 'stu-missing'};
      final restored = adapter.read(TestBinaryReader(cache));
      expect(restored.studentId, 'stu-missing');
      expect(restored.lastUpdated, DateTime.fromMillisecondsSinceEpoch(0));
    });

    test('equality', () {
      expect(LearningPreferenceAdapter() == LearningPreferenceAdapter(), isTrue);
      expect(LearningPreferenceAdapter() == Object(), isFalse);
    });

    test('write/read round-trip', () async {
      final box = await Hive.openBox<LearningPreference>('lp_rt');
      final updated = DateTime(2026, 7, 23);
      final pref = LearningPreference(
        studentId: 'stu1',
        preferredBlockType: 'quiz',
        optimalSessionDurationMinutes: 40,
        prefersVisualExplanations: true,
        prefersStepByStep: false,
        spacedRepetitionEffectiveness: 0.8,
        methodEffectivenessScores: {'quiz': 0.7, 'exercise': 0.5},
        methodObservationCounts: {'quiz': 2, 'exercise': 1},
        lastUpdated: updated,
      );
      await box.put('stu1', pref);
      final restored = box.get('stu1')!;
      expect(restored.studentId, 'stu1');
      expect(restored.preferredBlockType, 'quiz');
      expect(restored.optimalSessionDurationMinutes, 40);
      expect(restored.prefersVisualExplanations, isTrue);
      expect(restored.prefersStepByStep, isFalse);
      expect(restored.spacedRepetitionEffectiveness, 0.8);
      expect(restored.methodEffectivenessScores['quiz'], 0.7);
      expect(restored.methodObservationCounts['quiz'], 2);
      expect(restored.methodObservationCounts['exercise'], 1);
      expect(restored.lastUpdated, updated);
      await box.close();
    });

    // #1133: a frame written without field 0 must decode, not throw.
    test('reads a manually written frame with field 0 absent', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(LearningPreferenceAdapter());
      final adapter = LearningPreferenceAdapter();
      final updated = DateTime(2026, 7, 23);

      final writer = BinaryWriterImpl(registry);
      writer.writeByte(4); // numOfFields (field 0 deliberately absent)
      writer.writeByte(1);
      writer.write('quiz');
      writer.writeByte(6);
      writer.write({'quiz': 0.7, 'bad': 'not-a-number', 42: 1.5});
      writer.writeByte(8);
      writer.write({'quiz': 2, 'bad': 'not-a-count', 42: 3});
      writer.writeByte(7);
      writer.write(updated);

      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.studentId, '');
      expect(restored.preferredBlockType, 'quiz');
      expect(restored.methodEffectivenessScores, {'quiz': 0.7});
      expect(restored.methodObservationCounts, {'quiz': 2});
      expect(restored.lastUpdated, updated);
    });

    test('reads a frame whose field 0 has a non-String value as empty id', () {
      final registry = TypeRegistryImpl()
        ..registerAdapter(DateTimeWithTimezoneAdapter(), internal: true)
        ..registerAdapter(LearningPreferenceAdapter());
      final adapter = LearningPreferenceAdapter();

      final writer = BinaryWriterImpl(registry);
      writer.writeByte(2);
      writer.writeByte(0);
      writer.write(123);
      writer.writeByte(6);
      writer.write('not-a-map');

      final reader = BinaryReaderImpl(writer.toBytes(), registry);
      final restored = adapter.read(reader);

      expect(restored.studentId, '');
      expect(restored.methodEffectivenessScores, isEmpty);
      expect(restored.methodObservationCounts, isEmpty);
    });

    test('write/read with defaults', () async {
      final box = await Hive.openBox<LearningPreference>('lp_def');
      final pref = LearningPreference(
        studentId: 'stu2',
        lastUpdated: DateTime(2026, 7, 23),
      );
      await box.put('stu2', pref);
      final restored = box.get('stu2')!;
      expect(restored.preferredBlockType, 'exercise');
      expect(restored.optimalSessionDurationMinutes, 25);
      expect(restored.prefersVisualExplanations, isFalse);
      expect(restored.prefersStepByStep, isTrue);
      expect(restored.spacedRepetitionEffectiveness, 0.0);
      expect(restored.methodEffectivenessScores, isEmpty);
      expect(restored.methodObservationCounts, isEmpty);
      await box.close();
    });
  });
}
