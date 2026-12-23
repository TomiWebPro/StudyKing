import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/lessons/data/adapters/lesson_adapter.dart';
import 'package:studyking/features/lessons/data/adapters/lesson_block_adapter.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import '../../../../helpers/hive_test_utils.dart';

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
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('lesson_adapter_test_');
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

  group('LessonAdapter', () {
    test('typeId is 7', () => expect(LessonAdapter().typeId, 7));

    test('write/read round-trip with blocks', () async {
      final box = await Hive.openBox<Lesson>('lessons_rt');
      final created = DateTime(2026, 7, 23);
      final lesson = Lesson(
        id: 'l1',
        subjectId: 'sub1',
        title: 'Intro to Cells',
        topicId: 't1',
        blocks: [
          LessonBlock(
            id: 'b1',
            subjectId: 'sub1',
            lessonId: 'l1',
            type: LessonBlockType.text,
            content: 'Welcome',
          ),
        ],
        difficulty: 2,
        generatedBy: GeneratedBy.ai,
        createdAt: created,
        markscheme: 'rubric',
        sessionId: 'sess1',
      );
      await box.put('l1', lesson);
      final restored = box.get('l1')!;
      expect(restored.id, 'l1');
      expect(restored.title, 'Intro to Cells');
      expect(restored.difficulty, 2);
      expect(restored.generatedBy, GeneratedBy.ai);
      expect(restored.blocks.length, 1);
      expect(restored.blocks.first.content, 'Welcome');
      expect(restored.markscheme, 'rubric');
      expect(restored.sessionId, 'sess1');
      await box.close();
    });

    test('write/read with default generatedBy', () async {
      final box = await Hive.openBox<Lesson>('lessons_def');
      final created = DateTime(2026, 7, 23);
      final lesson = Lesson(
        id: 'l2',
        subjectId: 'sub1',
        title: 'Basics',
        topicId: 't1',
        createdAt: created,
      );
      await box.put('l2', lesson);
      final restored = box.get('l2')!;
      expect(restored.generatedBy, GeneratedBy.manual);
      expect(restored.blocks, isEmpty);
      expect(restored.markscheme, isNull);
      await box.close();
    });

    test('write/read round-trips validationStatus', () async {
      final box = await Hive.openBox<Lesson>('lessons_vs');
      final created = DateTime(2026, 7, 23);
      final lesson = Lesson(
        id: 'l3',
        subjectId: 'sub1',
        title: 'Approved Lesson',
        topicId: 't1',
        createdAt: created,
        generatedBy: GeneratedBy.ai,
        validationStatus: ValidationStatus.approved,
      );
      await box.put('l3', lesson);
      final restored = box.get('l3')!;
      expect(restored.validationStatus, ValidationStatus.approved);
      await box.close();
    });

    test('write/read round-trips default pending validationStatus', () async {
      final box = await Hive.openBox<Lesson>('lessons_vs_def');
      final created = DateTime(2026, 7, 23);
      final lesson = Lesson(
        id: 'l4',
        subjectId: 'sub1',
        title: 'Pending Lesson',
        topicId: 't1',
        createdAt: created,
        generatedBy: GeneratedBy.ai,
      );
      await box.put('l4', lesson);
      final restored = box.get('l4')!;
      expect(restored.validationStatus, ValidationStatus.pending);
      await box.close();
    });

    test('out-of-range enum indexes decode to fallbacks (#2578)', () {
      final cache = <int, dynamic>{};
      final writer = TestBinaryWriter(cache);
      writer.writeByte(7); // number of fields
      writer.writeByte(0);
      writer.write('l1');
      writer.writeByte(1);
      writer.write('s1');
      writer.writeByte(2);
      writer.write('Title');
      writer.writeByte(3);
      writer.write('t1');
      writer.writeByte(6);
      writer.write(99); // out-of-range GeneratedBy index
      writer.writeByte(7);
      writer.write(DateTime(2026, 1, 1));
      writer.writeByte(10);
      writer.write(99); // out-of-range ValidationStatus index

      final restored = LessonAdapter().read(TestBinaryReader(cache));

      expect(restored.id, 'l1');
      expect(restored.generatedBy, GeneratedBy.manual);
      expect(restored.validationStatus, ValidationStatus.pending);
    });
  });

  group('malformed frames (#2820)', () {
    test('mixed-type Lesson blocks are filtered at read', () {
      final now = DateTime(2026, 1, 1);
      final block = LessonBlock(
        id: 'b1',
        subjectId: 'sub1',
        lessonId: 'l1',
        type: LessonBlockType.text,
        content: 'Intro',
      );
      final restored = LessonAdapter().read(_frameReader({
        0: 'l1',
        1: 'sub1',
        2: 'Title',
        3: 't1',
        4: [block, 'bad', 42],
        7: now,
      }));
      expect(restored.blocks.single.id, 'b1');
    });
  });
}
