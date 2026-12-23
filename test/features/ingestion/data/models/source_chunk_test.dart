import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';

void main() {
  group('SourceChunk', () {
    test('creates with all required fields', () {
      final chunk = SourceChunk(
        chunkIndex: 0,
        text: 'Sample text',
      );

      expect(chunk.chunkIndex, 0);
      expect(chunk.text, 'Sample text');
      expect(chunk.pageStart, isNull);
      expect(chunk.pageEnd, isNull);
      expect(chunk.heading, isNull);
    });

    test('creates with all optional fields', () {
      final chunk = SourceChunk(
        chunkIndex: 2,
        pageStart: 1,
        pageEnd: 5,
        text: 'Chunk content',
        heading: 'Introduction',
      );

      expect(chunk.chunkIndex, 2);
      expect(chunk.pageStart, 1);
      expect(chunk.pageEnd, 5);
      expect(chunk.text, 'Chunk content');
      expect(chunk.heading, 'Introduction');
    });

    test('accepts empty text string', () {
      final chunk = SourceChunk(chunkIndex: 0, text: '');
      expect(chunk.text, '');
    });

    test('accepts empty heading string', () {
      final chunk = SourceChunk(chunkIndex: 0, text: 't', heading: '');
      expect(chunk.heading, '');
    });

    test('accepts negative chunkIndex', () {
      final chunk = SourceChunk(chunkIndex: -1, text: 'negative');
      expect(chunk.chunkIndex, -1);
    });

    test('accepts very large chunkIndex', () {
      final chunk = SourceChunk(
        chunkIndex: 2147483647,
        text: 'large index',
      );
      expect(chunk.chunkIndex, 2147483647);
    });

    test('accepts pageStart greater than pageEnd', () {
      final chunk = SourceChunk(
        chunkIndex: 0,
        pageStart: 10,
        pageEnd: 5,
        text: 'reversed pages',
      );
      expect(chunk.pageStart, 10);
      expect(chunk.pageEnd, 5);
    });

    test('accepts negative page numbers', () {
      final chunk = SourceChunk(
        chunkIndex: 0,
        pageStart: -1,
        pageEnd: -1,
        text: 'negative pages',
      );
      expect(chunk.pageStart, -1);
      expect(chunk.pageEnd, -1);
    });

    group('toJson', () {
      test('produces expected map structure with all fields', () {
        final chunk = SourceChunk(
          chunkIndex: 3,
          pageStart: 20,
          pageEnd: 25,
          text: 'Content',
          heading: 'Section',
        );

        final json = chunk.toJson();

        expect(json['chunkIndex'], 3);
        expect(json['pageStart'], 20);
        expect(json['pageEnd'], 25);
        expect(json['text'], 'Content');
        expect(json['heading'], 'Section');
      });

      test('serializes null optional fields', () {
        final chunk = SourceChunk(chunkIndex: 0, text: 'test');

        final json = chunk.toJson();

        expect(json['chunkIndex'], 0);
        expect(json['pageStart'], isNull);
        expect(json['pageEnd'], isNull);
        expect(json['text'], 'test');
        expect(json['heading'], isNull);
      });

      test('serializes text with special characters', () {
        final chunk = SourceChunk(
          chunkIndex: 0,
          text: 'Line 1\nLine 2\tTabbed',
          heading: 'Unicode: ñôü',
        );

        final json = chunk.toJson();

        expect(json['text'], 'Line 1\nLine 2\tTabbed');
        expect(json['heading'], 'Unicode: ñôü');
      });

      test('serializes empty heading', () {
        final chunk = SourceChunk(
          chunkIndex: 0,
          text: 'text',
          heading: '',
        );

        final json = chunk.toJson();

        expect(json['heading'], '');
      });
    });

    group('fromJson', () {
      test('deserializes all fields', () {
        final json = {
          'chunkIndex': 1,
          'pageStart': 10,
          'pageEnd': 12,
          'text': 'Paragraph text',
          'heading': 'Summary',
        };
        final chunk = SourceChunk.fromJson(json);

        expect(chunk.chunkIndex, 1);
        expect(chunk.pageStart, 10);
        expect(chunk.pageEnd, 12);
        expect(chunk.text, 'Paragraph text');
        expect(chunk.heading, 'Summary');
      });

      test('deserializes with only required fields', () {
        final json = {
          'chunkIndex': 0,
          'text': 'Minimal',
        };
        final chunk = SourceChunk.fromJson(json);

        expect(chunk.chunkIndex, 0);
        expect(chunk.text, 'Minimal');
        expect(chunk.pageStart, isNull);
        expect(chunk.pageEnd, isNull);
        expect(chunk.heading, isNull);
      });

      test('handles null text with default empty string', () {
        final chunk = SourceChunk.fromJson({
          'chunkIndex': 0,
          'text': null,
        });

        expect(chunk.text, '');
      });

      test('handles missing text key with default empty string', () {
        final chunk = SourceChunk.fromJson({
          'chunkIndex': 0,
        });

        expect(chunk.text, '');
      });

      test('handles explicitly null optional fields', () {
        final chunk = SourceChunk.fromJson({
          'chunkIndex': 5,
          'text': 'hello',
          'pageStart': null,
          'pageEnd': null,
          'heading': null,
        });

        expect(chunk.chunkIndex, 5);
        expect(chunk.pageStart, isNull);
        expect(chunk.pageEnd, isNull);
        expect(chunk.heading, isNull);
        expect(chunk.text, 'hello');
      });

      test('handles non-null text string', () {
        final chunk = SourceChunk.fromJson({
          'chunkIndex': 1,
          'text': 'Hello World',
        });

        expect(chunk.text, 'Hello World');
      });

      test('throws TypeError when chunkIndex is missing', () {
        expect(
          () => SourceChunk.fromJson({'text': 'oops'}),
          throwsA(isA<TypeError>()),
        );
      });

      test('throws TypeError when chunkIndex has wrong type', () {
        expect(
          () => SourceChunk.fromJson({'chunkIndex': 'one', 'text': 'bad'}),
          throwsA(isA<TypeError>()),
        );
      });

      test('throws TypeError when text has wrong type', () {
        expect(
          () => SourceChunk.fromJson({'chunkIndex': 1, 'text': 42}),
          throwsA(isA<TypeError>()),
        );
      });

      test('ignores extra unknown fields', () {
        final chunk = SourceChunk.fromJson({
          'chunkIndex': 7,
          'text': 'ignore extra',
          'extraField': 'should be ignored',
        });

        expect(chunk.chunkIndex, 7);
        expect(chunk.text, 'ignore extra');
      });

      test('handles text with unicode characters', () {
        final chunk = SourceChunk.fromJson({
          'chunkIndex': 0,
          'text': 'ñôüé€日本語',
        });

        expect(chunk.text, 'ñôüé€日本語');
      });

      test('handles text with newlines and tabs', () {
        final chunk = SourceChunk.fromJson({
          'chunkIndex': 0,
          'text': 'line1\nline2\tindented',
        });

        expect(chunk.text, 'line1\nline2\tindented');
      });

      test('handles empty string heading', () {
        final chunk = SourceChunk.fromJson({
          'chunkIndex': 0,
          'text': 'text',
          'heading': '',
        });

        expect(chunk.heading, '');
      });

      test('handles negative chunkIndex', () {
        final chunk = SourceChunk.fromJson({
          'chunkIndex': -1,
          'text': 'negative',
        });

        expect(chunk.chunkIndex, -1);
      });

      test('handles very large integer values', () {
        final chunk = SourceChunk.fromJson({
          'chunkIndex': 2147483647,
          'pageStart': 999999,
          'pageEnd': 1000000,
          'text': 'large',
        });

        expect(chunk.chunkIndex, 2147483647);
        expect(chunk.pageStart, 999999);
        expect(chunk.pageEnd, 1000000);
      });
    });

    group('serialization roundtrip', () {
      test('preserves all fields', () {
        final original = SourceChunk(
          chunkIndex: 1,
          pageStart: 10,
          pageEnd: 12,
          text: 'Paragraph text',
          heading: 'Summary',
        );

        final restored = SourceChunk.fromJson(original.toJson());

        expect(restored.chunkIndex, original.chunkIndex);
        expect(restored.pageStart, original.pageStart);
        expect(restored.pageEnd, original.pageEnd);
        expect(restored.text, original.text);
        expect(restored.heading, original.heading);
      });

      test('preserves null optional fields', () {
        final original = SourceChunk(chunkIndex: 0, text: 'minimal');
        final restored = SourceChunk.fromJson(original.toJson());

        expect(restored.chunkIndex, 0);
        expect(restored.text, 'minimal');
        expect(restored.pageStart, isNull);
        expect(restored.pageEnd, isNull);
        expect(restored.heading, isNull);
      });

      test('preserves special characters through roundtrip', () {
        final original = SourceChunk(
          chunkIndex: 0,
          pageStart: 1,
          pageEnd: 3,
          text: 'Unicode: ñôüé€日本語\nNewlines\tand tabs',
          heading: 'Section ñô',
        );
        final restored = SourceChunk.fromJson(original.toJson());

        expect(restored.chunkIndex, original.chunkIndex);
        expect(restored.pageStart, original.pageStart);
        expect(restored.pageEnd, original.pageEnd);
        expect(restored.text, original.text);
        expect(restored.heading, original.heading);
      });

      test('preserves negative values through roundtrip', () {
        final original = SourceChunk(
          chunkIndex: -1,
          pageStart: -2,
          pageEnd: -1,
          text: 'negative',
        );
        final restored = SourceChunk.fromJson(original.toJson());

        expect(restored.chunkIndex, -1);
        expect(restored.pageStart, -2);
        expect(restored.pageEnd, -1);
        expect(restored.text, 'negative');
      });
    });

    group('equality and hashCode', () {
      test('identical instances are equal', () {
        final a = SourceChunk(chunkIndex: 0, text: 'test');
        expect(a == a, isTrue);
      });

      test('different instances with same values are not equal (no == override)', () {
        final a = SourceChunk(chunkIndex: 0, text: 'test');
        final b = SourceChunk(chunkIndex: 0, text: 'test');
        expect(a == b, isFalse);
      });

      test('different instances have different hashCodes', () {
        final a = SourceChunk(chunkIndex: 1, text: 'a');
        final b = SourceChunk(chunkIndex: 2, text: 'b');
        expect(a.hashCode == b.hashCode, isFalse);
      });
    });

    group('toString', () {
      test('includes Instance of SourceChunk', () {
        final chunk = SourceChunk(chunkIndex: 0, text: 'test');
        expect(chunk.toString(), contains('SourceChunk'));
      });
    });

    group('parse', () {
      test('returns no chunks and no corruption for empty string', () {
        final parsed = SourceChunk.parse('');

        expect(parsed.chunks, isEmpty);
        expect(parsed.hasCorruption, isFalse);
        expect(parsed.firstError, isNull);
      });

      test('reports malformed JSON as corruption instead of empty success', () {
        final parsed = SourceChunk.parse('not valid json');

        expect(parsed.chunks, isEmpty);
        expect(parsed.hasCorruption, isTrue);
        expect(parsed.corruptCount, 1);
        expect(parsed.firstError, contains('unreadable chunks JSON'));
      });

      test('reports non-list JSON as corruption', () {
        final parsed = SourceChunk.parse('{"key": "value"}');

        expect(parsed.chunks, isEmpty);
        expect(parsed.hasCorruption, isTrue);
        expect(parsed.firstError, contains('not a list'));
      });

      test('parses a single chunk with all fields', () {
        final json = '[{"chunkIndex":0,"pageStart":1,"pageEnd":5,"text":"Intro","heading":"Introduction"}]';
        final parsed = SourceChunk.parse(json);
        final chunks = parsed.chunks;

        expect(parsed.isComplete, isTrue);
        expect(chunks.length, 1);
        expect(chunks[0].chunkIndex, 0);
        expect(chunks[0].pageStart, 1);
        expect(chunks[0].pageEnd, 5);
        expect(chunks[0].text, 'Intro');
        expect(chunks[0].heading, 'Introduction');
      });

      test('parses multiple chunks preserving order', () {
        final json = '[{"chunkIndex":0,"text":"A","heading":"First"},'
            '{"chunkIndex":1,"text":"B","pageStart":3,"pageEnd":4},'
            '{"chunkIndex":2,"text":"C"}]';
        final chunks = SourceChunk.parse(json).chunks;

        expect(chunks.length, 3);
        expect(chunks[0].text, 'A');
        expect(chunks[0].heading, 'First');
        expect(chunks[1].text, 'B');
        expect(chunks[1].pageStart, 3);
        expect(chunks[1].pageEnd, 4);
        expect(chunks[1].heading, isNull);
        expect(chunks[2].text, 'C');
      });

      test('round-trips through SourceChunk.toJson → parse', () {
        final original = [
          SourceChunk(chunkIndex: 0, text: 'First', heading: 'Intro', pageStart: 1, pageEnd: 3),
          SourceChunk(chunkIndex: 1, text: 'Second', pageStart: 4, pageEnd: 6),
        ];
        final json = jsonEncode(original.map((c) => c.toJson()).toList());
        final parsed = SourceChunk.parse(json).chunks;

        expect(parsed.length, 2);
        expect(parsed[0].chunkIndex, 0);
        expect(parsed[0].text, 'First');
        expect(parsed[0].heading, 'Intro');
        expect(parsed[0].pageStart, 1);
        expect(parsed[0].pageEnd, 3);
        expect(parsed[1].chunkIndex, 1);
        expect(parsed[1].text, 'Second');
        expect(parsed[1].pageStart, 4);
        expect(parsed[1].pageEnd, 6);
      });

      test('keeps valid chunks and counts non-map elements as corrupt', () {
        final json = '[42, "string", {"chunkIndex":0,"text":"valid"}]';
        final parsed = SourceChunk.parse(json);

        expect(parsed.chunks.length, 1);
        expect(parsed.chunks[0].chunkIndex, 0);
        expect(parsed.chunks[0].text, 'valid');
        expect(parsed.corruptCount, 2);
        expect(parsed.hasCorruption, isTrue);
        expect(parsed.firstError, contains('entry 0'));
      });

      test('mixed valid/corrupt entries returns every valid chunk (#1964)', () {
        // Middle entry has pageStart stored as a double, which fromJson
        // rejects; the surrounding valid entries must survive.
        final json = '[{"chunkIndex":0,"text":"A"},'
            '{"chunkIndex":1,"pageStart":2.5,"text":"B"},'
            '{"chunkIndex":2,"text":"C"}]';
        final parsed = SourceChunk.parse(json);

        expect(parsed.chunks.map((c) => c.text).toList(), ['A', 'C']);
        expect(parsed.chunks.map((c) => c.chunkIndex).toList(), [0, 2]);
        expect(parsed.corruptCount, 1);
        expect(parsed.hasCorruption, isTrue);
        expect(parsed.firstError, contains('entry 1'));
      });

      test('entry missing a required field is skipped, not fatal', () {
        final json = '[{"text":"no index"},{"chunkIndex":1,"text":"ok"}]';
        final parsed = SourceChunk.parse(json);

        expect(parsed.chunks.single.text, 'ok');
        expect(parsed.corruptCount, 1);
      });

      test('keeps valid chunks when one map has a malformed field (#1637)',
          () {
        final json = '[{"chunkIndex":0,"text":"valid"},'
            '{"chunkIndex":"not-an-int","text":"bad"},'
            '{"chunkIndex":2,"text":"also valid"}]';
        final parsed = SourceChunk.parse(json);

        // The bad map no longer discards its valid siblings.
        expect(parsed.chunks.length, 2);
        expect(parsed.chunks[0].text, 'valid');
        expect(parsed.chunks[1].text, 'also valid');
      });

      test('handles chunks with empty text', () {
        final json = '[{"chunkIndex":0,"text":""}]';
        final chunks = SourceChunk.parse(json).chunks;

        expect(chunks.length, 1);
        expect(chunks[0].text, '');
      });

      test('handles chunks with empty heading', () {
        final json = '[{"chunkIndex":0,"text":"t","heading":""}]';
        final chunks = SourceChunk.parse(json).chunks;

        expect(chunks.length, 1);
        expect(chunks[0].heading, '');
      });
    });

    group('parseWithFallback', () {
      test('falls back to a single chunk from extractedText when chunks empty (#2026)', () {
        final parsed = SourceChunk.parseWithFallback('', 'abc legacy material');

        expect(parsed.chunks.length, 1);
        expect(parsed.chunks[0].chunkIndex, 0);
        expect(parsed.chunks[0].text, 'abc legacy material');
        expect(parsed.hasCorruption, isFalse);
      });

      test('falls back when chunks JSON is malformed but fallback text present', () {
        final parsed = SourceChunk.parseWithFallback('not valid json', 'abc');

        expect(parsed.chunks.length, 1);
        expect(parsed.chunks[0].text, 'abc');
        // The corruption is preserved so callers can still warn (#1964).
        expect(parsed.hasCorruption, isTrue);
      });

      test('real chunks win over the fallback text', () {
        const json = '[{"chunkIndex":0,"text":"chunk text"}]';
        final parsed = SourceChunk.parseWithFallback(json, 'extracted text');

        expect(parsed.chunks.length, 1);
        expect(parsed.chunks[0].text, 'chunk text');
      });

      test('returns empty when both chunks and fallback are empty', () {
        expect(SourceChunk.parseWithFallback('', '').chunks, isEmpty);
        expect(SourceChunk.parseWithFallback('not valid json', '').chunks, isEmpty);
        expect(SourceChunk.parseWithFallback('not valid json', '').hasCorruption, isTrue);
      });
    });
  });

  group('SourceChunkSearchMatch', () {
    test('creates with all fields', () {
      final match = SourceChunkSearchMatch(
        sourceId: 'src-1',
        sourceTitle: 'Organic Chemistry',
        sourceType: 'pdf',
        subjectId: 'chem',
        topicId: 'orgo',
        topicConfidence: '0.85',
        chunkIndex: 2,
        pageStart: 102,
        pageEnd: 105,
        heading: 'Aldol Condensation',
        excerpt: 'Aldol condensation is a reaction.',
      );

      expect(match.sourceId, 'src-1');
      expect(match.sourceTitle, 'Organic Chemistry');
      expect(match.sourceType, 'pdf');
      expect(match.subjectId, 'chem');
      expect(match.topicId, 'orgo');
      expect(match.topicConfidence, '0.85');
      expect(match.chunkIndex, 2);
      expect(match.pageStart, 102);
      expect(match.pageEnd, 105);
      expect(match.heading, 'Aldol Condensation');
      expect(match.excerpt, 'Aldol condensation is a reaction.');
    });

    test('toMap includes all fields when present', () {
      final match = SourceChunkSearchMatch(
        sourceId: 's1',
        sourceTitle: 'Textbook',
        sourceType: 'textbook',
        subjectId: 'chem',
        topicId: 'orgo',
        chunkIndex: 3,
        pageStart: 50,
        pageEnd: 52,
        heading: 'Introduction',
        excerpt: 'Chapter 1 content',
      );

      final map = match.toMap();

      expect(map['sourceId'], 's1');
      expect(map['title'], 'Textbook');
      expect(map['type'], 'textbook');
      expect(map['chunkIndex'], 3);
      expect(map['pageStart'], 50);
      expect(map['pageEnd'], 52);
      expect(map['heading'], 'Introduction');
      expect(map['excerpt'], 'Chapter 1 content');
      expect(map['subjectId'], 'chem');
      expect(map['topicId'], 'orgo');
    });

    test('toMap includes topicConfidence when present', () {
      final match = SourceChunkSearchMatch(
        sourceId: 's1',
        sourceTitle: 'Textbook',
        sourceType: 'pdf',
        chunkIndex: 0,
        topicId: 'orgo',
        topicConfidence: '0.90',
        excerpt: 'content',
      );

      final map = match.toMap();

      expect(map['topicConfidence'], '0.90');
    });

    test('toMap omits null or empty topicConfidence', () {
      final match = SourceChunkSearchMatch(
        sourceId: 's1',
        sourceTitle: 'Notes',
        sourceType: 'pdf',
        chunkIndex: 0,
        excerpt: 'Some text',
      );

      final map = match.toMap();

      expect(map.containsKey('topicConfidence'), isFalse);
    });

    test('toMap includes empty-string topicConfidence only when non-empty', () {
      final match = SourceChunkSearchMatch(
        sourceId: 's1',
        sourceTitle: 'Notes',
        sourceType: 'pdf',
        chunkIndex: 0,
        topicConfidence: '',
        excerpt: 'Some text',
      );

      final map = match.toMap();

      expect(map.containsKey('topicConfidence'), isFalse);
    });

    test('toMap omits null optional fields', () {
      final match = SourceChunkSearchMatch(
        sourceId: 's1',
        sourceTitle: 'Notes',
        sourceType: 'pdf',
        chunkIndex: 0,
        excerpt: 'Some text',
      );

      final map = match.toMap();

      expect(map['sourceId'], 's1');
      expect(map['title'], 'Notes');
      expect(map['type'], 'pdf');
      expect(map['chunkIndex'], 0);
      expect(map['excerpt'], 'Some text');
      expect(map.containsKey('pageStart'), isFalse);
      expect(map.containsKey('pageEnd'), isFalse);
      expect(map.containsKey('heading'), isFalse);
      expect(map.containsKey('subjectId'), isFalse);
      expect(map.containsKey('topicId'), isFalse);
      expect(map.containsKey('topicConfidence'), isFalse);
    });

    test('toMap omits empty-string subjectId and topicId', () {
      final match = SourceChunkSearchMatch(
        sourceId: 's1',
        sourceTitle: 'Notes',
        sourceType: 'pdf',
        subjectId: '',
        topicId: '',
        chunkIndex: 0,
        excerpt: 'text',
      );

      final map = match.toMap();

      expect(map.containsKey('subjectId'), isFalse);
      expect(map.containsKey('topicId'), isFalse);
    });

    test('toMap omits empty-string heading', () {
      final match = SourceChunkSearchMatch(
        sourceId: 's1',
        sourceTitle: 'Notes',
        sourceType: 'pdf',
        chunkIndex: 0,
        heading: '',
        excerpt: 'text',
      );

      final map = match.toMap();

      expect(map.containsKey('heading'), isFalse);
    });
  });
}
