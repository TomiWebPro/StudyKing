import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/adapters/source_adapter.dart';
import '../../../../helpers/hive_test_utils.dart';

/// Writes the real Source frame but persists an out-of-range SourceType
/// index, simulating a corrupted byte or an enum value removed in a future
/// build (#1786).
class _CorruptTypeIndexAdapter extends TypeAdapter<Source> {
  @override
  int get typeId => 26;

  @override
  Source read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, Source obj) {
    writer.writeByte(3);
    writer.writeByte(0);
    writer.write(obj.id);
    writer.writeByte(1);
    writer.write(obj.title);
    writer.writeByte(2);
    writer.write(99);
  }
}

void main() {
  group('SourceAdapter', () {
    test('has correct typeId', () {
      final adapter = SourceAdapter();
      expect(adapter.typeId, 26);
    });

    test('is a TypeAdapter<Source>', () {
      final adapter = SourceAdapter();
      expect(adapter, isA<TypeAdapter<Source>>());
    });

    test('read and write round-trips a Source with all fields', () {
      final adapter = SourceAdapter();
      final now = DateTime.utc(2024, 6, 15, 10, 30);
      final source = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        content: 'Full text content',
        subjectId: 'subj1',
        topicId: 'topic1',
        syllabusId: 'syll1',
        sourceUrl: 'https://example.com/book.pdf',
        studentId: 'student1',
        language: 'en',
        summary: 'A physics textbook',
        processingStatus: 'completed',
        extractedText: 'Extracted text here',
        generatedQuestionIds: ['q1', 'q2', 'q3'],
        extractionMethod: 'pdfExtract',
        chunks: 'chunk1,chunk2',
        extractionMeta: '{"pages": 10}',
        createdAt: now,
        figuresJson: '[{"pageNumber":1,"bytes":"abc","caption":"Chart","mimeType":"image/png","source":"pdf"}]',
        generatedLessonIds: ['lesson-1', 'lesson-2'],
      );

      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      adapter.write(writer, source);

      final reader = TestBinaryReader(writeCache);
      final restored = adapter.read(reader);

      expect(restored.id, source.id);
      expect(restored.title, source.title);
      expect(restored.type, source.type);
      expect(restored.content, source.content);
      expect(restored.subjectId, source.subjectId);
      expect(restored.topicId, source.topicId);
      expect(restored.syllabusId, source.syllabusId);
      expect(restored.sourceUrl, source.sourceUrl);
      expect(restored.studentId, source.studentId);
      expect(restored.language, source.language);
      expect(restored.summary, source.summary);
      expect(restored.processingStatus, source.processingStatus);
      expect(restored.extractedText, source.extractedText);
      expect(restored.generatedQuestionIds, source.generatedQuestionIds);
      expect(restored.extractionMethod, source.extractionMethod);
      expect(restored.chunks, source.chunks);
      expect(restored.extractionMeta, source.extractionMeta);
      expect(restored.createdAt, source.createdAt);
      expect(restored.figuresJson, source.figuresJson);
      expect(restored.generatedLessonIds, source.generatedLessonIds);
    });

    test(
        'keeps topicIds, syllabusTopicIds and generatedLessonIds distinct after round-trip',
        () {
      // Field numbers are assigned per type; topicIds/syllabusTopicIds must not
      // reuse the number of generatedLessonIds or Hive would silently swap the
      // lists (all three are List<String>) on existing boxes.
      final adapter = SourceAdapter();
      final source = Source(
        id: 'src-field-numbers',
        title: 'Distinct list fields',
        type: SourceType.syllabus,
        generatedLessonIds: ['lesson-1', 'lesson-2'],
        topicIds: ['topic-a', 'topic-b'],
        syllabusTopicIds: ['syll-a', 'syll-b', 'syll-c'],
      );

      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      adapter.write(writer, source);

      final reader = TestBinaryReader(writeCache);
      final restored = adapter.read(reader);

      expect(restored.generatedLessonIds, ['lesson-1', 'lesson-2']);
      expect(restored.topicIds, ['topic-a', 'topic-b']);
      expect(restored.syllabusTopicIds, ['syll-a', 'syll-b', 'syll-c']);
    });

    test('read and write round-trips a Source with minimal fields', () {
      final adapter = SourceAdapter();
      final source = Source(
        id: 'src2',
        title: 'Quick Note',
        type: SourceType.document,
      );

      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      adapter.write(writer, source);

      final reader = TestBinaryReader(writeCache);
      final restored = adapter.read(reader);

      expect(restored.id, source.id);
      expect(restored.title, source.title);
      expect(restored.type, source.type);
      expect(restored.content, '');
      expect(restored.subjectId, '');
      expect(restored.processingStatus, 'pending');
      expect(restored.generatedQuestionIds, []);
      expect(restored.generatedLessonIds, []);
      expect(restored.createdAt, isNull);
    });

    test('read and write round-trips a Source with null createdAt', () {
      final adapter = SourceAdapter();
      final source = Source(
        id: 'src3',
        title: 'No Date',
        type: SourceType.image,
        createdAt: null,
      );

      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      adapter.write(writer, source);

      final reader = TestBinaryReader(writeCache);
      final restored = adapter.read(reader);

      expect(restored.id, source.id);
      expect(restored.title, source.title);
      expect(restored.createdAt, isNull);
    });

    test('round-trips figuresJson with multiple figures', () {
      final adapter = SourceAdapter();
      final figuresJson =
          '[{"pageNumber":1,"bytes":"YWJj","caption":"Chart 1","mimeType":"image/png","source":"pdf"},'
          '{"pageNumber":2,"bytes":"ZGVm","caption":"Diagram 2","mimeType":"image/jpeg","source":"docx"}]';
      final source = Source(
        id: 'src4',
        title: 'Figures Doc',
        type: SourceType.pdf,
        figuresJson: figuresJson,
      );

      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      adapter.write(writer, source);

      final reader = TestBinaryReader(writeCache);
      final restored = adapter.read(reader);

      expect(restored.figuresJson, figuresJson);
    });

    test('round-trips topicConfidence field', () {
      final adapter = SourceAdapter();
      final source = Source(
        id: 'src5',
        title: 'Confidence Source',
        type: SourceType.pdf,
        topicId: 'topic-1',
        topicConfidence: '0.92',
      );

      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      adapter.write(writer, source);

      final reader = TestBinaryReader(writeCache);
      final restored = adapter.read(reader);

      expect(restored.topicConfidence, '0.92');
      expect(restored.topicId, 'topic-1');
    });

    test('round-trips topicClassifier provenance', () {
      final adapter = SourceAdapter();
      final source = Source(
        id: 'src7',
        title: 'Provenance Source',
        type: SourceType.pdf,
        topicId: 'topic-1',
        topicConfidence: '0.67',
        topicClassifier: 'jev+llm',
      );

      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      adapter.write(writer, source);

      final reader = TestBinaryReader(writeCache);
      final restored = adapter.read(reader);

      expect(restored.topicClassifier, 'jev+llm');
      expect(restored.topicConfidence, '0.67');
    });

    test('round-trips default topicConfidence when empty', () {
      final adapter = SourceAdapter();
      final source = Source(
        id: 'src6',
        title: 'No Confidence',
        type: SourceType.pdf,
      );

      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      adapter.write(writer, source);

      final reader = TestBinaryReader(writeCache);
      final restored = adapter.read(reader);

      expect(restored.topicConfidence, '');
    });

    test('out-of-range enum index decodes to a fallback (#2578)', () {
      final writeCache = <int, dynamic>{};
      final writer = TestBinaryWriter(writeCache);
      writer.writeByte(3); // number of fields
      writer.writeByte(0);
      writer.write('src1');
      writer.writeByte(1);
      writer.write('Title');
      writer.writeByte(2);
      writer.write(999); // out-of-range SourceType index

      final restored = SourceAdapter().read(TestBinaryReader(writeCache));

      expect(restored.id, 'src1');
      expect(restored.type, SourceType.pdf);
    });
    test('a missing type field falls back instead of throwing', () {
      final adapter = SourceAdapter();
      final writeCache = <int, dynamic>{
        0: 2,
        1: 0, 2: 'src-missing-type',
        3: 1, 4: 'No Type',
      };

      final source = adapter.read(TestBinaryReader(writeCache));

      expect(source.type, SourceType.pdf);
    });

    test(
      'a sources box seeded with an out-of-range index reopens (#1786)',
      () async {
        final dir = await Directory.systemTemp.createTemp('source_adapter_');
        Hive.init(dir.path);
        addTearDown(() async {
          await Hive.close();
          Hive.resetAdapters();
          await dir.delete(recursive: true);
        });
        Hive.resetAdapters();
        Hive.registerAdapter(_CorruptTypeIndexAdapter());
        final seeded = await Hive.openBox<Source>('sources');
        await seeded.put(
          's1',
          Source(
            id: 'src-bad',
            title: 'Corrupt Source',
            type: SourceType.audio,
          ),
        );
        await seeded.close();

        Hive.resetAdapters();
        Hive.registerAdapter(SourceAdapter());
        final logs = <String>[];
        final originalDebugPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        addTearDown(() => debugPrint = originalDebugPrint);

        final reopened = await Hive.openBox<Source>('sources');
        final restored = reopened.get('s1');

        expect(restored, isNotNull);
        expect(restored!.type, SourceType.pdf);
        // Master decodes via AdapterDecodeUtils.enumByIndex (#2578), whose
        // warning replaces the PR's bespoke SourceAdapter log wording.
        expect(
          logs.join('\n'),
          allOf(
            contains('Unrecognised enum value 99'),
            contains('Source.type'),
            contains('falling back to pdf'),
          ),
        );
      },
    );

  });
}
