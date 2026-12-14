import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/lessons/data/adapters/lesson_adapter.dart';
import 'package:studyking/features/lessons/data/adapters/lesson_block_adapter.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';

class _LessonBlockTypeAdapter extends TypeAdapter<LessonBlockType> {
  @override
  final int typeId = 202;
  @override
  LessonBlockType read(BinaryReader r) => LessonBlockType.values[r.readByte()];
  @override
  void write(BinaryWriter w, LessonBlockType v) => w.writeByte(v.index);
}

class _SlideTypeAdapter extends TypeAdapter<SlideType> {
  @override
  final int typeId = 203;
  @override
  SlideType read(BinaryReader r) => SlideType.values[r.readByte()];
  @override
  void write(BinaryWriter w, SlideType v) => w.writeByte(v.index);
}

class _GeneratedByAdapter extends TypeAdapter<GeneratedBy> {
  @override
  final int typeId = 201;
  @override
  GeneratedBy read(BinaryReader r) => GeneratedBy.values[r.readByte()];
  @override
  void write(BinaryWriter w, GeneratedBy v) => w.writeByte(v.index);
}

class _ValidationStatusAdapter extends TypeAdapter<ValidationStatus> {
  @override
  final int typeId = 204;
  @override
  ValidationStatus read(BinaryReader r) => ValidationStatus.values[r.readByte()];
  @override
  void write(BinaryWriter w, ValidationStatus v) => w.writeByte(v.index);
}

late String _hivePath;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('lesson_source_id_adapter_test_');
    _hivePath = dir.path;
    Hive.init(_hivePath);
    Hive.registerAdapter(_LessonBlockTypeAdapter());
    Hive.registerAdapter(_SlideTypeAdapter());
    Hive.registerAdapter(_GeneratedByAdapter());
    Hive.registerAdapter(_ValidationStatusAdapter());
    Hive.registerAdapter(LessonBlockAdapter());
    Hive.registerAdapter(LessonAdapter());
  });

  tearDownAll(() async {
    await Hive.deleteFromDisk();
    await Hive.close();
    await Directory(_hivePath).delete(recursive: true);
  });

  group('LessonAdapter sourceId', () {
    test('write/read round-trips sourceId', () async {
      final box = await Hive.openBox<Lesson>('lessons_src_rt');
      final lesson = Lesson(
        id: 'l-src-1',
        subjectId: 'sub1',
        title: 'Sourced Lesson',
        topicId: 't1',
        createdAt: DateTime(2026, 7, 23),
        generatedBy: GeneratedBy.ai,
        sourceId: 'src-123',
      );
      await box.put('l-src-1', lesson);
      final restored = box.get('l-src-1')!;
      // Behavioral: lesson->source edge survives Hive persistence.
      expect(restored.sourceId, 'src-123');
      expect(restored.id, 'l-src-1');
      await box.close();
    });

    test('legacy lesson without sourceId reads as empty (migration-safe)', () async {
      final box = await Hive.openBox<Lesson>('lessons_src_legacy');
      final lesson = Lesson(
        id: 'l-legacy',
        subjectId: 'sub1',
        title: 'Legacy',
        topicId: 't1',
        createdAt: DateTime(2026, 7, 23),
      );
      await box.put('l-legacy', lesson);
      final restored = box.get('l-legacy')!;
      expect(restored.sourceId, isEmpty);
      await box.close();
    });
  });
}
