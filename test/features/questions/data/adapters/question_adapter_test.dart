import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/features/questions/data/adapters/question_adapter.dart';
import '../../../../helpers/hive_test_utils.dart';

late String _hivePath;

Question _sampleQuestion(QuestionType type) {
  final created = DateTime(2026, 5, 12);
  return Question(
    id: 'q-legacy',
    text: 'Legacy frame?',
    type: type,
    subjectId: 'sub-legacy',
    topicId: 'top-legacy',
    createdAt: created,
    updatedAt: created,
  );
}

/// Writes [question] through the in-memory fake writer. Cache slot 6 is
/// field 2's value (`numFields, 0, id, 1, text, 2, <type>, ...`), so tests
/// can swap in legacy payloads (raw enum / out-of-range int) for it.
Map<int, dynamic> _writtenCache(Question question) {
  final cache = <int, dynamic>{};
  QuestionAdapter().write(TestBinaryWriter(cache), question);
  return cache;
}

/// Cache slot holding the value of [field] in a written frame
/// (`numFields, key, value, key, value, ...`): keys sit at odd slots.
int _fieldSlot(Map<int, dynamic> cache, int field) {
  for (var slot = 1; slot < cache.length; slot += 2) {
    if (cache[slot] == field) return slot + 1;
  }
  throw StateError('field $field was not written');
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('q_adapter_test_');
    _hivePath = dir.path;
    Hive.init(_hivePath);
    // Deliberately no QuestionType adapter: production registers none,
    // and the adapter must persist the type as a Hive-safe int index.
    Hive.registerAdapter(QuestionAdapter());
  });

  tearDownAll(() async {
    await Hive.deleteFromDisk();
    await Hive.close();
    await Directory(_hivePath).delete(recursive: true);
  });

  group('QuestionAdapter', () {
    test('typeId is 2', () {
      expect(QuestionAdapter().typeId, 2);
    });

    test('write/read round-trip', () async {
      final box = await Hive.openBox<Question>('questions_rt');
      final created = DateTime(2026, 5, 12);
      final question = Question(
        id: 'q1',
        text: 'What is 2+2?',
        type: QuestionType.singleChoice,
        difficulty: 3,
        subjectId: 'sub1',
        topicId: 'top1',
        variantIds: ['v1', 'v2'],
        sourceIds: ['s1'],
        options: ['3', '4'],
        allowedAnswerTypes: 'typed',
        model: 'gpt',
        topic: 'Arithmetic',
        tags: ['math'],
        explanation: '2+2=4',
        difficultyText: 'easy',
        createdAt: created,
        updatedAt: created,
      );

      await box.put('q1', question);
      final restored = box.get('q1')!;

      expect(restored.id, 'q1');
      expect(restored.text, 'What is 2+2?');
      expect(restored.type, QuestionType.singleChoice);
      expect(restored.difficulty, 3);
      expect(restored.subjectId, 'sub1');
      expect(restored.topicId, 'top1');
      expect(restored == restored, isTrue);
      expect(restored.variantIds, ['v1', 'v2']);
      expect(restored.sourceIds, ['s1']);
      expect(restored.options, ['3', '4']);
      expect(restored.allowedAnswerTypes, 'typed');
      expect(restored.model, 'gpt');
      expect(restored.topic, 'Arithmetic');
      expect(restored.tags, ['math']);
      expect(restored.explanation, '2+2=4');
      expect(restored.difficultyText, 'easy');
      expect(restored.createdAt, created);
      expect(restored.markscheme, isNull);
      await box.close();
    });

    test('write/read round-trip preserves srDataJson', () async {
      final box = await Hive.openBox<Question>('questions_srdata');
      final created = DateTime(2026, 5, 12);
      final srDataJson =
          '{"repetitions":3,"easeFactor":2.6,"previousInterval":4.0,"lastReview":1747008000000}';
      final question = Question(
        id: 'q3',
        text: 'What is 3+3?',
        type: QuestionType.singleChoice,
        difficulty: 2,
        subjectId: 'sub3',
        topicId: 'top3',
        createdAt: created,
        updatedAt: created,
        nextReview: created.add(const Duration(days: 4)),
        srDataJson: srDataJson,
      );

      await box.put('q3', question);
      final restored = box.get('q3')!;

      expect(restored.srDataJson, srDataJson);
      expect(restored.nextReview, created.add(const Duration(days: 4)));
      await box.close();
    });

    test('write/read round-trip keeps srDataJson null when unset', () async {
      final box = await Hive.openBox<Question>('questions_srdata_null');
      final created = DateTime(2026, 5, 12);
      final question = Question(
        id: 'q4',
        text: 'What is 4+4?',
        type: QuestionType.singleChoice,
        subjectId: 'sub4',
        topicId: 'top4',
        createdAt: created,
        updatedAt: created,
      );

      await box.put('q4', question);
      final restored = box.get('q4')!;

      expect(restored.srDataJson, isNull);
      await box.close();
    });

    test('write/read with minimal fields uses defaults', () async {
      final box = await Hive.openBox<Question>('questions_min');
      final created = DateTime(2026, 5, 12);
      final question = Question(
        id: 'q2',
        text: 'Explain photosynthesis.',
        type: QuestionType.essay,
        subjectId: 'sub2',
        topicId: 'top2',
        createdAt: created,
        updatedAt: created,
      );

      await box.put('q2', question);
      final restored = box.get('q2')!;

      expect(restored.id, 'q2');
      expect(restored.type, QuestionType.essay);
      expect(restored.difficulty, 1);
      expect(restored.variantIds, isEmpty);
      expect(restored.sourceIds, isEmpty);
      expect(restored.options, isEmpty);
      expect(restored.tags, isEmpty);
      await box.close();
    });

    test('write/read round-trip preserves validationStatus approved', () async {
      final box = await Hive.openBox<Question>('questions_val_approved');
      final created = DateTime(2026, 5, 12);
      final question = Question(
        id: 'q5',
        text: 'What is 2+2?',
        type: QuestionType.singleChoice,
        subjectId: 'sub5',
        topicId: 'top5',
        createdAt: created,
        updatedAt: created,
        validationStatus: ValidationStatus.approved,
      );

      await box.put('q5', question);
      final restored = box.get('q5')!;

      expect(restored.validationStatus, ValidationStatus.approved);
      await box.close();
    });

    test('write/read round-trip preserves answer verification (#3309)',
        () {
      final created = DateTime(2026, 5, 12);
      final question = Question(
        id: 'q7',
        text: 'What is 7+7?',
        type: QuestionType.singleChoice,
        subjectId: 'sub7',
        topicId: 'top7',
        createdAt: created,
        updatedAt: created,
        answerVerification: AnswerVerification.verified,
        verificationSource: VerificationSource.humanReview,
      );

      final cache = _writtenCache(question);
      expect(cache[_fieldSlot(cache, 22)], AnswerVerification.verified.index);
      expect(cache[_fieldSlot(cache, 23)], VerificationSource.humanReview.index);
      final restored = QuestionAdapter().read(TestBinaryReader(cache));
      expect(restored.answerVerification, AnswerVerification.verified);
      expect(restored.verificationSource, VerificationSource.humanReview);
    });

    test('legacy frames without answer verification use safe defaults', () {
      final cache = _writtenCache(_sampleQuestion(QuestionType.essay));
      // The legacy format ends after field 21.
      final end = _fieldSlot(cache, 21);
      cache.removeWhere((slot, _) => slot > end);
      cache[0] = end ~/ 2;
      final restored = QuestionAdapter().read(TestBinaryReader(cache));
      expect(restored.answerVerification, AnswerVerification.unverified);
      expect(restored.verificationSource, VerificationSource.none);
    });

    test(
      'write/read round-trip defaults to pending when field absent',
      () async {
        final box = await Hive.openBox<Question>('questions_val_default');
        final created = DateTime(2026, 5, 12);
        final question = Question(
          id: 'q6',
          text: 'Explain photosynthesis.',
          type: QuestionType.essay,
          subjectId: 'sub6',
          topicId: 'top6',
          createdAt: created,
          updatedAt: created,
        );

        await box.put('q6', question);
        final restored = box.get('q6')!;

        expect(restored.validationStatus, ValidationStatus.pending);
        await box.close();
      },
    );

    test('every QuestionType round-trips through a real Hive box '
        'without a QuestionType adapter', () async {
      expect(Hive.isAdapterRegistered(200), isFalse);
      final box = await Hive.openBox<Question>('questions_all_types');
      final created = DateTime(2026, 5, 12);
      for (final type in QuestionType.values) {
        final question = Question(
          id: 'q-${type.name}',
          text: 'Type ${type.name}?',
          type: type,
          subjectId: 'sub-all',
          topicId: 'top-all',
          createdAt: created,
          updatedAt: created,
        );
        await box.put(question.id, question);
        expect(box.get(question.id)!.type, type, reason: type.name);
      }
      await box.close();
    });

    test('out-of-range enum index decodes to a fallback (#2578)', () {
      final cache = <int, dynamic>{};
      final writer = TestBinaryWriter(cache);
      writer.writeByte(8); // number of fields
      writer.writeByte(0);
      writer.write('q1');
      writer.writeByte(1);
      writer.write('What is 2+2?');
      writer.writeByte(2);
      writer.write(QuestionType.typedAnswer);
      writer.writeByte(4);
      writer.write('math');
      writer.writeByte(5);
      writer.write('arithmetic');
      writer.writeByte(16);
      writer.write(DateTime(2026, 1, 1));
      writer.writeByte(17);
      writer.write(DateTime(2026, 1, 1));
      writer.writeByte(21);
      writer.write(99); // out-of-range ValidationStatus index

      final restored = QuestionAdapter().read(TestBinaryReader(cache));

      expect(restored.id, 'q1');
      expect(restored.validationStatus, ValidationStatus.pending);
    });

    test('write persists field 2 as the int index, not the enum', () {
      final cache = _writtenCache(_sampleQuestion(QuestionType.essay));
      expect(cache[6], QuestionType.essay.index);
      expect(cache[6], isA<int>());
      final restored = QuestionAdapter().read(TestBinaryReader(cache));
      expect(restored.type, QuestionType.essay);
    });

    test('legacy frame with a raw enum in field 2 reads back losslessly', () {
      final cache = _writtenCache(_sampleQuestion(QuestionType.mathExpression));
      cache[6] = QuestionType.mathExpression;
      final restored = QuestionAdapter().read(TestBinaryReader(cache));
      expect(restored.type, QuestionType.mathExpression);
    });

    test('legacy frame with an int index in field 2 reads back correctly', () {
      final cache = _writtenCache(_sampleQuestion(QuestionType.singleChoice));
      cache[6] = QuestionType.graphDrawing.index;
      final restored = QuestionAdapter().read(TestBinaryReader(cache));
      expect(restored.type, QuestionType.graphDrawing);
    });

    test('out-of-range int in field 2 falls back instead of crashing', () {
      final cache = _writtenCache(_sampleQuestion(QuestionType.essay));
      cache[6] = 999;
      final restored = QuestionAdapter().read(TestBinaryReader(cache));
      expect(restored.type, QuestionType.singleChoice);
    });

    test('legacy frame with an enum name in field 2 reads back correctly', () {
      final cache = _writtenCache(_sampleQuestion(QuestionType.essay));
      cache[6] = 'audioRecording';
      final restored = QuestionAdapter().read(TestBinaryReader(cache));
      expect(restored.type, QuestionType.audioRecording);
    });

    test('corrupt frame degrades safely instead of throwing', () {
      final cache = _writtenCache(_sampleQuestion(QuestionType.essay));
      cache[_fieldSlot(cache, 2)] = 1.5; // enum payload of the wrong type
      cache[_fieldSlot(cache, 6)] = ['v1', 42, 'v2']; // mixed list
      cache[_fieldSlot(cache, 8)] = 'corrupt'; // not a list at all
      cache[_fieldSlot(cache, 13)] = [null, 'tag']; // null entry
      cache[_fieldSlot(cache, 21)] = 99; // out-of-range validation index

      final restored = QuestionAdapter().read(TestBinaryReader(cache));

      expect(restored.type, QuestionType.singleChoice);
      expect(restored.variantIds, ['v1', 'v2']);
      expect(restored.options, isEmpty);
      expect(restored.tags, ['tag']);
      expect(restored.validationStatus, ValidationStatus.pending);
    });

    test('srDataJson lives at field 20 and a bad validationStatus index '
        'decodes to pending (#334, #335)', () {
      final cache = _writtenCache(Question(
        id: 'q-corrupt',
        text: 'Corrupt frame',
        type: QuestionType.essay,
        subjectId: 'sub7',
        topicId: 'top7',
        createdAt: DateTime(2026, 5, 12),
        updatedAt: DateTime(2026, 5, 12),
        srDataJson: '{"repetitions":2,"easeFactor":2.5}',
        validationStatus: ValidationStatus.approved,
      ));

      // Field 20 is the annotated srDataJson index in Question (#334).
      expect(cache[_fieldSlot(cache, 20)], '{"repetitions":2,"easeFactor":2.5}');

      cache[_fieldSlot(cache, 21)] = 999;

      final restored = QuestionAdapter().read(TestBinaryReader(cache));

      expect(restored.id, 'q-corrupt');
      expect(restored.srDataJson, '{"repetitions":2,"easeFactor":2.5}');
      expect(restored.validationStatus, ValidationStatus.pending);
    });
  });
}
