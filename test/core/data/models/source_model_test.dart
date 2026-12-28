import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/page_metadata.dart';

void main() {
  group('Source', () {
    group('constructor', () {
      test('creates with required fields', () {
        final source = Source(
          id: 'source-1',
          title: 'Physics Textbook',
          type: SourceType.pdf,
        );

        expect(source.id, 'source-1');
        expect(source.title, 'Physics Textbook');
        expect(source.type, SourceType.pdf);
        expect(source.content, '');
        expect(source.subjectId, '');
        expect(source.topicId, '');
        expect(source.syllabusId, '');
        expect(source.sourceUrl, '');
        expect(source.studentId, '');
        expect(source.language, '');
        expect(source.summary, '');
        expect(source.processingStatus, 'pending');
        expect(source.extractedText, '');
        expect(source.generatedQuestionIds, isEmpty);
        expect(source.extractionMethod, '');
        expect(source.chunks, '');
        expect(source.extractionMeta, '');
        expect(source.createdAt, isNull);
        expect(source.figuresJson, '');
        expect(source.topicConfidence, '');
        expect(source.generatedLessonIds, isEmpty);
      });

      test('creates with all fields', () {
        final createdAt = DateTime(2024, 1, 15);
        final source = Source(
          id: 'source-2',
          title: 'Chemistry Notes',
          type: SourceType.document,
          content: 'content body',
          subjectId: 'subj-1',
          topicId: 'topic-1',
          syllabusId: 'syll-1',
          sourceUrl: 'https://example.com',
          studentId: 'student-1',
          language: 'en',
          summary: 'summary text',
          processingStatus: 'completed',
          extractedText: 'extracted',
          generatedQuestionIds: ['q1', 'q2'],
          extractionMethod: 'ocr',
          chunks: '[]',
          extractionMeta: '{"pages": 5}',
          createdAt: createdAt,
          figuresJson: '[{"pageNumber":1,"bytes":"abc","caption":"Chart","mimeType":"image/png","source":"pdf"}]',
          topicConfidence: '0.85',
          generatedLessonIds: ['lesson-1', 'lesson-2'],
        );

        expect(source.id, 'source-2');
        expect(source.title, 'Chemistry Notes');
        expect(source.type, SourceType.document);
        expect(source.content, 'content body');
        expect(source.subjectId, 'subj-1');
        expect(source.topicId, 'topic-1');
        expect(source.syllabusId, 'syll-1');
        expect(source.sourceUrl, 'https://example.com');
        expect(source.studentId, 'student-1');
        expect(source.language, 'en');
        expect(source.summary, 'summary text');
        expect(source.processingStatus, 'completed');
        expect(source.extractedText, 'extracted');
        expect(source.generatedQuestionIds, ['q1', 'q2']);
        expect(source.extractionMethod, 'ocr');
        expect(source.chunks, '[]');
        expect(source.extractionMeta, '{"pages": 5}');
        expect(source.createdAt, createdAt);
        expect(source.figuresJson, contains('Chart'));
        expect(source.topicConfidence, '0.85');
        expect(source.generatedLessonIds, ['lesson-1', 'lesson-2']);
      });

      test('applies default values for optional fields', () {
        final source = Source(
          id: 'source-1',
          title: 'Test',
          type: SourceType.pdf,
        );

        expect(source.content, '');
        expect(source.subjectId, '');
        expect(source.topicId, '');
        expect(source.syllabusId, '');
        expect(source.sourceUrl, '');
        expect(source.studentId, '');
        expect(source.language, '');
        expect(source.summary, '');
        expect(source.processingStatus, 'pending');
        expect(source.extractedText, '');
        expect(source.generatedQuestionIds, isEmpty);
        expect(source.extractionMethod, '');
        expect(source.chunks, '');
        expect(source.extractionMeta, '');
        expect(source.createdAt, isNull);
        expect(source.figuresJson, '');
        expect(source.topicConfidence, '');
      });
    });

    group('statusEnum', () {
      test('returns ProcessingStatus.pending for default status', () {
        final source = Source(
          id: 'source-1',
          title: 'Test',
          type: SourceType.pdf,
        );
        expect(source.statusEnum, ProcessingStatus.pending);
      });

      test('returns ProcessingStatus when status matches', () {
        final source = Source(
          id: 'source-2',
          title: 'Test',
          type: SourceType.pdf,
          processingStatus: 'completed',
        );
        expect(source.statusEnum, ProcessingStatus.completed);
      });

      test('returns ProcessingStatus.pending for unknown status', () {
        final source = Source(
          id: 'source-3',
          title: 'Test',
          type: SourceType.pdf,
          processingStatus: 'unknown_status',
        );
        expect(source.statusEnum, ProcessingStatus.pending);
      });

      test('handles all processing statuses', () {
        for (final status in ProcessingStatus.values) {
          final source = Source(
            id: 'source-${status.name}',
            title: 'Test',
            type: SourceType.pdf,
            processingStatus: status.name,
          );
          expect(source.statusEnum, status);
        }
      });
    });

    group('toJson', () {
      test('serializes required fields correctly', () {
        final source = Source(
          id: 'source-1',
          title: 'Physics Textbook',
          type: SourceType.pdf,
        );

        final json = source.toJson();

        expect(json['id'], 'source-1');
        expect(json['title'], 'Physics Textbook');
        expect(json['type'], 'pdf');
        expect(json['content'], '');
        expect(json['subjectId'], '');
        expect(json['topicId'], '');
        expect(json['syllabusId'], '');
        expect(json['sourceUrl'], '');
        expect(json['studentId'], '');
        expect(json['language'], '');
        expect(json['summary'], '');
        expect(json['processingStatus'], 'pending');
        expect(json['extractedText'], '');
        expect(json['generatedQuestionIds'], <String>[]);
        expect(json['extractionMethod'], '');
        expect(json['chunks'], '');
        expect(json['extractionMeta'], '');
        expect(json['createdAt'], isNull);
        expect(json['figuresJson'], '');
        expect(json['topicConfidence'], '');
        expect(json['generatedLessonIds'], <String>[]);
      });

      test('serializes all fields correctly', () {
        final createdAt = DateTime(2024, 1, 15, 10, 30);
        final source = Source(
          id: 'source-2',
          title: 'Chemistry Notes',
          type: SourceType.document,
          content: 'body',
          subjectId: 'subj-1',
          topicId: 'topic-1',
          syllabusId: 'syll-1',
          sourceUrl: 'https://example.com',
          studentId: 'student-1',
          language: 'en',
          summary: 'summary',
          processingStatus: 'completed',
          extractedText: 'extracted',
          generatedQuestionIds: ['q1', 'q2'],
          extractionMethod: 'ocr',
          chunks: '[]',
          extractionMeta: '{}',
          createdAt: createdAt,
          topicConfidence: '0.72',
          generatedLessonIds: ['lesson-1'],
        );

        final json = source.toJson();

        expect(json['id'], 'source-2');
        expect(json['title'], 'Chemistry Notes');
        expect(json['type'], 'document');
        expect(json['topicConfidence'], '0.72');
        expect(json['generatedLessonIds'], ['lesson-1']);
      });
    });

    group('fromJson', () {
      test('parses required fields correctly', () {
        final json = {
          'id': 'source-1',
          'title': 'Physics Textbook',
          'type': 'pdf',
        };

        final source = Source.fromJson(json);

        expect(source.id, 'source-1');
        expect(source.title, 'Physics Textbook');
        expect(source.type, SourceType.pdf);
        expect(source.content, '');
        expect(source.processingStatus, 'pending');
        expect(source.figuresJson, '');
        expect(source.topicConfidence, '');
      });

      test('parses all fields correctly', () {
        final json = {
          'id': 'source-2',
          'title': 'Chemistry Notes',
          'type': 'document',
          'content': 'body',
          'subjectId': 'subj-1',
          'topicId': 'topic-1',
          'syllabusId': 'syll-1',
          'sourceUrl': 'https://example.com',
          'studentId': 'student-1',
          'language': 'en',
          'summary': 'summary',
          'processingStatus': 'completed',
          'extractedText': 'extracted',
          'generatedQuestionIds': ['q1', 'q2'],
          'extractionMethod': 'ocr',
          'chunks': '[]',
          'extractionMeta': '{}',
          'createdAt': '2024-01-15T10:30:00.000',
          'figuresJson': '[{"pageNumber":1,"bytes":"abc","caption":"Chart"}]',
          'topicConfidence': '0.91',
          'topicClassifier': 'jev',
          'generatedLessonIds': ['lesson-1', 'lesson-2'],
        };

        final source = Source.fromJson(json);

        expect(source.id, 'source-2');
        expect(source.title, 'Chemistry Notes');
        expect(source.type, SourceType.document);
        expect(source.content, 'body');
        expect(source.subjectId, 'subj-1');
        expect(source.topicId, 'topic-1');
        expect(source.syllabusId, 'syll-1');
        expect(source.sourceUrl, 'https://example.com');
        expect(source.studentId, 'student-1');
        expect(source.language, 'en');
        expect(source.summary, 'summary');
        expect(source.processingStatus, 'completed');
        expect(source.extractedText, 'extracted');
        expect(source.generatedQuestionIds, ['q1', 'q2']);
        expect(source.extractionMethod, 'ocr');
        expect(source.chunks, '[]');
        expect(source.extractionMeta, '{}');
        expect(source.createdAt, DateTime(2024, 1, 15, 10, 30));
        expect(source.figuresJson, contains('Chart'));
        expect(source.topicConfidence, '0.91');
        expect(source.topicClassifier, 'jev');
        expect(source.generatedLessonIds, ['lesson-1', 'lesson-2']);
      });

      test('handles null generatedLessonIds', () {
        final json = {
          'id': 'source-1',
          'title': 'Test',
          'type': 'pdf',
          'generatedLessonIds': null,
        };

        final source = Source.fromJson(json);

        expect(source.generatedLessonIds, isEmpty);
      });

      test('handles null createdAt', () {
        final json = {
          'id': 'source-1',
          'title': 'Test',
          'type': 'pdf',
          'createdAt': null,
        };

        final source = Source.fromJson(json);

        expect(source.createdAt, isNull);
      });

      test('handles null generatedQuestionIds', () {
        final json = {
          'id': 'source-1',
          'title': 'Test',
          'type': 'pdf',
          'generatedQuestionIds': null,
        };

        final source = Source.fromJson(json);

        expect(source.generatedQuestionIds, isEmpty);
      });

      test('handles unknown type, defaults to pdf', () {
        final json = {
          'id': 'source-1',
          'title': 'Test',
          'type': 'unknown',
        };

        final source = Source.fromJson(json);

        expect(source.type, SourceType.pdf);
      });

      test('handles missing type', () {
        final json = {
          'id': 'source-1',
          'title': 'Test',
        };

        final source = Source.fromJson(json);

        expect(source.type, SourceType.pdf);
      });

      test('parses video type from JSON', () {
        final json = {
          'id': 'source-v',
          'title': 'Video',
          'type': 'video',
        };

        final source = Source.fromJson(json);

        expect(source.type, SourceType.video);
      });

      test('defaults processingStatus to pending when not provided', () {
        final json = {
          'id': 'source-1',
          'title': 'Test',
          'type': 'pdf',
        };

        final source = Source.fromJson(json);

        expect(source.processingStatus, 'pending');
      });
    });

    group('copyWith', () {
      test('creates copy with updated id', () {
        final original = Source(
          id: 'source-1',
          title: 'Physics',
          type: SourceType.pdf,
        );
        final copy = original.copyWith(id: 'source-2');

        expect(copy.id, 'source-2');
        expect(copy.title, 'Physics');
      });

      test('creates copy with updated title and type', () {
        final original = Source(
          id: 'source-1',
          title: 'Physics',
          type: SourceType.pdf,
        );
        final copy = original.copyWith(title: 'Chemistry', type: SourceType.document);

        expect(copy.title, 'Chemistry');
        expect(copy.type, SourceType.document);
        expect(original.title, 'Physics');
        expect(original.type, SourceType.pdf);
      });

      test('preserves original values when no params provided', () {
        final original = Source(
          id: 'source-1',
          title: 'Physics',
          type: SourceType.pdf,
          processingStatus: 'completed',
          generatedQuestionIds: ['q1'],
          generatedLessonIds: ['lesson-1'],
        );
        final copy = original.copyWith();

        expect(copy.id, original.id);
        expect(copy.title, original.title);
        expect(copy.type, original.type);
        expect(copy.processingStatus, original.processingStatus);
        expect(copy.generatedQuestionIds, original.generatedQuestionIds);
        expect(copy.generatedLessonIds, original.generatedLessonIds);
      });

      test('creates copy with replaced generatedLessonIds', () {
        final original = Source(
          id: 'source-1',
          title: 'Physics',
          type: SourceType.pdf,
          generatedLessonIds: ['lesson-old'],
        );
        final copy = original.copyWith(generatedLessonIds: ['lesson-new']);

        expect(copy.generatedLessonIds, ['lesson-new']);
        expect(original.generatedLessonIds, ['lesson-old']);
      });

      test('returns new instance', () {
        final original = Source(
          id: 'source-1',
          title: 'Test',
          type: SourceType.pdf,
        );
        final copy = original.copyWith();

        expect(identical(original, copy), isFalse);
      });

      test('preserves createdAt when null is passed', () {
        final date = DateTime(2024, 1, 15);
        final original = Source(
          id: 's1', title: 'Test', type: SourceType.pdf,
          createdAt: date,
        );
        final copy = original.copyWith(createdAt: null);
        expect(copy.createdAt, date);
      });

      test('creates copy with updated figuresJson', () {
        final original = Source(
          id: 'source-1',
          title: 'Test',
          type: SourceType.pdf,
        );
        final copy = original.copyWith(
          figuresJson: '[{"pageNumber":1,"bytes":"abc"}]',
        );

        expect(copy.figuresJson, contains('pageNumber'));
        expect(original.figuresJson, '');
      });

      test('preserves figuresJson when null is passed', () {
        final original = Source(
          id: 's1',
          title: 'Test',
          type: SourceType.pdf,
          figuresJson: '[{"pageNumber":1}]',
        );
        final copy = original.copyWith(figuresJson: null);
        expect(copy.figuresJson, '[{"pageNumber":1}]');
      });

      test('creates copy with updated topicConfidence', () {
        final original = Source(
          id: 's1',
          title: 'Test',
          type: SourceType.pdf,
        );
        final copy = original.copyWith(topicConfidence: '0.77');

        expect(copy.topicConfidence, '0.77');
        expect(original.topicConfidence, '');
      });

      test('preserves topicConfidence when null is passed', () {
        final original = Source(
          id: 's1',
          title: 'Test',
          type: SourceType.pdf,
          topicConfidence: '0.55',
        );
        final copy = original.copyWith(topicConfidence: null);
        expect(copy.topicConfidence, '0.55');
      });
    });

    group('Hive annotations', () {
      test('extends HiveObject', () {
        final source = Source(id: 's1', title: 'Test', type: SourceType.pdf);
        expect(source, isA<HiveObject>());
      });
    });

    group('JSON round-trip', () {
      test('full round-trip preserves all fields', () {
        final original = Source(
          id: 'source-1',
          title: 'Physics Textbook',
          type: SourceType.pdf,
          content: 'full content',
          subjectId: 'subj-1',
          topicId: 'topic-1',
          syllabusId: 'syll-1',
          sourceUrl: 'https://example.com',
          studentId: 'student-1',
          language: 'en',
          summary: 'A summary',
          processingStatus: 'completed',
          extractedText: 'extracted text',
          generatedQuestionIds: ['q1', 'q2', 'q3'],
          extractionMethod: 'ocr',
          chunks: '[]',
          extractionMeta: '{"pages": 10}',
          createdAt: DateTime(2024, 1, 15, 10, 30),
          topicConfidence: '0.63',
        );

        final json = original.toJson();
        final restored = Source.fromJson(json);

        expect(restored.id, original.id);
        expect(restored.title, original.title);
        expect(restored.type, original.type);
        expect(restored.content, original.content);
        expect(restored.subjectId, original.subjectId);
        expect(restored.topicId, original.topicId);
        expect(restored.syllabusId, original.syllabusId);
        expect(restored.sourceUrl, original.sourceUrl);
        expect(restored.studentId, original.studentId);
        expect(restored.language, original.language);
        expect(restored.summary, original.summary);
        expect(restored.processingStatus, original.processingStatus);
        expect(restored.extractedText, original.extractedText);
        expect(restored.generatedQuestionIds, original.generatedQuestionIds);
        expect(restored.extractionMethod, original.extractionMethod);
        expect(restored.chunks, original.chunks);
        expect(restored.extractionMeta, original.extractionMeta);
        expect(restored.createdAt, original.createdAt);
        expect(restored.topicConfidence, original.topicConfidence);
      });

      test('round-trip with minimal fields', () {
        final original = Source(
          id: 'source-1',
          title: 'Test',
          type: SourceType.pdf,
        );

        final json = original.toJson();
        final restored = Source.fromJson(json);

        expect(restored.id, original.id);
        expect(restored.title, original.title);
        expect(restored.type, original.type);
        expect(restored.processingStatus, original.processingStatus);
      });

      test('full round-trip preserves figuresJson and topicConfidence', () {
        final figuresJson =
            '[{"pageNumber":1,"bytes":"AQID","caption":"Chart","mimeType":"image/png","source":"pdf"}]';
        final original = Source(
          id: 'source-1',
          title: 'Physics Textbook',
          type: SourceType.pdf,
          figuresJson: figuresJson,
          topicConfidence: '0.85',
        );

        final json = original.toJson();
        final restored = Source.fromJson(json);

        expect(restored.figuresJson, figuresJson);
        expect(restored.topicConfidence, '0.85');
      });
    });

    group('pageCount', () {
      test('returns null when extractionMeta is empty', () {
        final source = Source(id: 's1', title: 'T', type: SourceType.pdf);
        expect(source.pageCount, isNull);
      });

      test('parses pageCount from extractionMeta JSON', () {
        final source = Source(
          id: 's1',
          title: 'T',
          type: SourceType.pdf,
          extractionMeta: '{"pageCount": 42}',
        );
        expect(source.pageCount, 42);
      });

      test('only exposes real page numbers from extraction metadata (#359)', () {
        final source = Source(id: 's', title: 'Mixed', type: SourceType.pdf,
            extractionMeta: '{"pageCount":3,"pagesWithoutText":[0,2,2,4,"bad"]}');
        expect(source.pagesWithoutText, [2]);
        expect(source.copyWith(extractionMeta: '{}').pagesWithoutText, isEmpty);
      });

      test('returns null when pageCount key is absent', () {
        final source = Source(
          id: 's1',
          title: 'T',
          type: SourceType.pdf,
          extractionMeta: '{"other": "value"}',
        );
        expect(source.pageCount, isNull);
      });

      test('returns null when pageCount is not an int', () {
        final source = Source(
          id: 's1',
          title: 'T',
          type: SourceType.pdf,
          extractionMeta: '{"pageCount": "forty-two"}',
        );
        expect(source.pageCount, isNull);
      });

      test('returns null for malformed JSON', () {
        final source = Source(
          id: 's1',
          title: 'T',
          type: SourceType.pdf,
          extractionMeta: 'not valid json',
        );
        expect(source.pageCount, isNull);
      });
    });
  });

  group('SourceExtractionMeta', () {
    test('round-trips page metadata, page count and extraction stats', () {
      const meta = SourceExtractionMeta(
        pageMetadata: PageMetadata(
          title: 'Page',
          author: 'An Author',
          canonicalUrl: 'https://example.com/page',
        ),
        pageCount: 7,
        extraction: {'extractionMethod': 'pdf_text_extracted'},
      );

      final decoded = SourceExtractionMeta.decode(meta.encode());

      expect(decoded.pageCount, 7);
      expect(decoded.extraction['extractionMethod'], 'pdf_text_extracted');
      expect(decoded.pageMetadata?.title, 'Page');
      expect(decoded.pageMetadata?.author, 'An Author');
      expect(decoded.pageMetadata?.canonicalUrl, 'https://example.com/page');
    });

    test('decodes malformed JSON as empty without throwing', () {
      final decoded = SourceExtractionMeta.decode('{not json');
      expect(decoded.isEmpty, isTrue);
    });

    test('mergePageMetadata keeps existing stats and ignores empty pages', () {
      final raw = const SourceExtractionMeta(
        pageCount: 3,
        extraction: {'ocrConfidence': 0.8},
      ).encode();

      expect(
        SourceExtractionMeta.mergePageMetadata(raw, const PageMetadata()),
        raw,
      );

      final merged = SourceExtractionMeta.decode(
        SourceExtractionMeta.mergePageMetadata(
          raw,
          const PageMetadata(canonicalUrl: 'https://example.com/a'),
        ),
      );
      expect(merged.pageCount, 3);
      expect(merged.extraction['ocrConfidence'], 0.8);
      expect(merged.pageMetadata?.canonicalUrl, 'https://example.com/a');
    });

    test('fromMetaJson keeps pageCount in its typed slot', () {
      final meta = SourceExtractionMeta.fromMetaJson(
        {'extractionMethod': 'x', 'pageCount': 12},
        pageMetadata: const PageMetadata(title: 'T'),
      );
      expect(meta.pageCount, 12);
      expect(meta.extraction.containsKey('pageCount'), isFalse);
      expect(meta.encode(), contains('"pageCount":12'));
      expect(meta.encode(), contains('"pageMetadata"'));
    });

    test('empty meta encodes to the storage default', () {
      expect(SourceExtractionMeta.empty.encode(), '');
    });
  });
}
