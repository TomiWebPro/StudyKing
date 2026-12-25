import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/lessons/data/adapters/lesson_block_adapter.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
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

/// Hand-written [BinaryReader] that replays a pre-built Hive field map.
/// Needed because the normal writer cannot produce frames the adapter must
/// still tolerate on read (e.g. an out-of-range slide type index).
class _FieldMapReader implements BinaryReader {
  _FieldMapReader(this._fields) : _keys = _fields.keys.toList();

  final Map<int, dynamic> _fields;
  final List<int> _keys;
  int _position = -1;

  @override
  int readByte() {
    _position++;
    return _position == 0 ? _keys.length : _keys[_position - 1];
  }

  @override
  dynamic read([int? typeId]) => _fields[_keys[_position - 1]];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<int, dynamic> _blockFields({dynamic slideIndex}) => {
      0: 'b1',
      1: 'sub1',
      2: 'l1',
      3: 0, // LessonBlockType.text
      4: 'Intro',
      5: 0,
      6: '',
      7: null,
      8: null,
      9: null,
      10: null,
      11: slideIndex,
    };

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('lb_adapter_test_');
    _hivePath = dir.path;
    Hive.init(_hivePath);
    Hive.registerAdapter(_LessonBlockTypeAdapter());
    Hive.registerAdapter(_SlideTypeAdapter());
    Hive.registerAdapter(LessonBlockAdapter());
  });

  tearDownAll(() async {
    await Hive.deleteFromDisk();
    await Hive.close();
    await Directory(_hivePath).delete(recursive: true);
  });

  group('LessonBlockAdapter', () {
    test('typeId is 6', () => expect(LessonBlockAdapter().typeId, 6));

    test('write/read round-trip', () async {
      final box = await Hive.openBox<LessonBlock>('lb_rt');
      final block = LessonBlock(
        id: 'b1',
        subjectId: 'sub1',
        lessonId: 'l1',
        type: LessonBlockType.exercise,
        content: 'Solve 2+2',
        order: 2,
        answerKey: '4',
        chapterTitle: 'Chapter 1',
        sectionTitle: 'Section A',
        chapterOrder: 1,
        sectionOrder: 3,
        slideType: SlideType.formula,
      );
      await box.put('b1', block);
      final restored = box.get('b1')!;
      expect(restored.id, 'b1');
      expect(restored.type, LessonBlockType.exercise);
      expect(restored.content, 'Solve 2+2');
      expect(restored.order, 2);
      expect(restored.answerKey, '4');
      expect(restored.chapterTitle, 'Chapter 1');
      expect(restored.slideType, SlideType.formula);
      await box.close();
    });

    test('write/read with defaults', () async {
      final box = await Hive.openBox<LessonBlock>('lb_def');
      final block = LessonBlock(
        id: 'b2',
        subjectId: 'sub1',
        lessonId: 'l1',
        type: LessonBlockType.text,
        content: 'Intro',
      );
      await box.put('b2', block);
      final restored = box.get('b2')!;
      expect(restored.type, LessonBlockType.text);
      expect(restored.order, 0);
      expect(restored.answerKey, '');
      expect(restored.slideType, isNull);
      await box.close();
    });

    test('out-of-range enum indexes decode to fallbacks (#2578)', () {
      final cache = <int, dynamic>{};
      final writer = TestBinaryWriter(cache);
      writer.writeByte(6); // number of fields
      writer.writeByte(0);
      writer.write('b1');
      writer.writeByte(1);
      writer.write('s1');
      writer.writeByte(2);
      writer.write('l1');
      writer.writeByte(3);
      writer.write(99); // out-of-range LessonBlockType index
      writer.writeByte(4);
      writer.write('content');
      writer.writeByte(11);
      writer.write(99); // out-of-range SlideType index

      final restored = LessonBlockAdapter().read(TestBinaryReader(cache));

      expect(restored.id, 'b1');
      expect(restored.type, LessonBlockType.text);
      expect(restored.slideType, isNull);
    });

    test('write/read round-trip preserves options', () async {
      final box = await Hive.openBox<LessonBlock>('lb_options_rt');
      final block = LessonBlock(
        id: 'b3',
        subjectId: 'sub1',
        lessonId: 'l1',
        type: LessonBlockType.quiz,
        content: 'Pick one?',
        answerKey: 'A',
        options: const ['A', 'B', 'C'],
      );
      await box.put('b3', block);
      final restored = box.get('b3')!;
      expect(restored.options, ['A', 'B', 'C']);
      expect(restored.answerKey, 'A');
      await box.close();
    });

    test('write/read round-trip preserves an explicit empty options list',
        () async {
      final box = await Hive.openBox<LessonBlock>('lb_options_empty');
      final block = LessonBlock(
        id: 'b4',
        subjectId: 'sub1',
        lessonId: 'l1',
        type: LessonBlockType.quiz,
        content: 'Open question?',
        options: const [],
      );
      await box.put('b4', block);
      final restored = box.get('b4')!;
      expect(restored.options, isNotNull);
      expect(restored.options, isEmpty);
      await box.close();
    });

    test('record written before the options field reads as null (legacy)', () {
      final block = LessonBlockAdapter().read(_FieldMapReader(_blockFields()));
      expect(block.options, isNull);
    });

    test('persisted options list is read back', () {
      final fields = _blockFields()..[12] = ['A', 'B'];
      final block = LessonBlockAdapter().read(_FieldMapReader(fields));
      expect(block.options, ['A', 'B']);
    });

    test('in-range slide index reads the matching slide type', () {
      final block = LessonBlockAdapter().read(
        _FieldMapReader(_blockFields(slideIndex: SlideType.formula.index)),
      );
      expect(block.slideType, SlideType.formula);
    });

    test('out-of-range slide index reads as null, not the last type', () {
      final block = LessonBlockAdapter().read(
        _FieldMapReader(_blockFields(slideIndex: 999)),
      );
      expect(block.slideType, isNull);
    });

    test('negative slide index reads as null, not the first type', () {
      final block = LessonBlockAdapter().read(
        _FieldMapReader(_blockFields(slideIndex: -1)),
      );
      expect(block.slideType, isNull);
    });
  });

  group('malformed frames (#2825)', () {
    LessonBlock readWithRawType(dynamic rawType) {
      return LessonBlockAdapter().read(_frameReader({
        0: 'b1',
        1: 'sub1',
        2: 'l1',
        3: rawType,
        4: 'Content',
      }));
    }

    test('out-of-range type index falls back to text, not the last enum', () {
      expect(readWithRawType(9999).type, LessonBlockType.text);
      expect(readWithRawType(-5).type, LessonBlockType.text);
    });

    test('in-range type index still resolves', () {
      expect(readWithRawType(LessonBlockType.quiz.index).type, LessonBlockType.quiz);
      expect(readWithRawType(LessonBlockType.analogy.index).type, LessonBlockType.analogy);
    });
  });
}
