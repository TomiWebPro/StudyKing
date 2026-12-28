import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/services/semantic_chunk_index.dart';

class InMemorySourceRepository extends SourceRepository {
  final Map<String, Source> _store = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Source source) async {
    _store[source.id] = source;
    return Result.success(null);
  }

  @override
  Future<Result<Source?>> get(String id) async {
    return Result.success(_store[id]);
  }

  @override
  Future<Result<List<Source>>> getAll() async {
    return Result.success(_store.values.toList());
  }

  @override
  Future<Result<void>> save(String key, Source item) async {
    _store[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    _store.remove(key);
    return Result.success(null);
  }

  @override
  Future<Result<List<Source>>> getBySubject(String subjectId) async {
    return Result.success(_store.values.where((s) => s.subjectId == subjectId).toList());
  }

  @override
  Future<Result<List<Source>>> getByTopic(String topicId) async {
    return Result.success(_store.values.where((s) => s.topicId == topicId).toList());
  }

  @override
  Future<Result<List<Source>>> getByStudent(String studentId) async {
    return Result.success(_store.values.where((s) => s.studentId == studentId).toList());
  }

  @override
  Future<Result<List<Source>>> getByType(String sourceType) async {
    return Result.success(_store.values.where((s) => s.type.name == sourceType).toList());
  }

  @override
  Future<Result<List<Source>>> getByStatus(ProcessingStatus status) async {
    return Result.success(_store.values.where((s) => s.statusEnum == status).toList());
  }

  @override
  Future<Result<List<Source>>> getPending() async {
    return getByStatus(ProcessingStatus.pending);
  }

  @override
  Future<Result<List<Source>>> getFailed() async {
    return getByStatus(ProcessingStatus.failed);
  }

  @override
  Future<Result<List<Source>>> getCompleted() async {
    return getByStatus(ProcessingStatus.completed);
  }
}

class FailingSaveSourceRepository extends SourceRepository {
  FailingSaveSourceRepository();

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> save(String key, Source item) async =>
      Result.failure('simulated write failure');
}

class ThrowingOpenSourceRepository extends SourceRepository {
  final List<String> savedKeys = [];

  @override
  Future<Result<void>> openBox(String boxName) async {
    return Result.failure('simulated open failure for $boxName');
  }

  @override
  Future<Result<void>> save(String key, Source item) async {
    savedKeys.add(key);
    return Result.success(null);
  }
}

Source createTestSource({
  String id = 'src-1',
  String title = 'Test Source',
  SourceType type = SourceType.pdf,
  String content = '',
  String subjectId = '',
  String topicId = '',
  String syllabusId = '',
  String sourceUrl = '',
  String studentId = '',
  String language = '',
  String summary = '',
  String processingStatus = 'pending',
  String extractedText = '',
  List<String> generatedQuestionIds = const [],
  DateTime? createdAt,
}) {
  return Source(
    id: id,
    title: title,
    type: type,
    content: content,
    subjectId: subjectId,
    topicId: topicId,
    syllabusId: syllabusId,
    sourceUrl: sourceUrl,
    studentId: studentId,
    language: language,
    summary: summary,
    processingStatus: processingStatus,
    extractedText: extractedText,
    generatedQuestionIds: generatedQuestionIds,
    createdAt: createdAt,
  );
}

class _FailingOpenBoxSourceRepository extends SourceRepository {
  @override
  Future<Result<void>> openBox(String boxName) async {
    return Result.failure('Failed to open box');
  }
}

void main() {
  group('InMemorySourceRepository', () {
    late InMemorySourceRepository repo;

    setUp(() {
      repo = InMemorySourceRepository();
    });

    group('create', () {
      test('stores a source', () async {
        final source = Source(id: 's1', title: 'Test', type: SourceType.pdf);
        await repo.create(source);
        final storedResult = await repo.get('s1');
        expect(storedResult.data?.title, 'Test');
      });

      test('overwrites existing source with same id', () async {
        await repo.create(Source(id: 's1', title: 'Original', type: SourceType.pdf));
        await repo.create(Source(id: 's1', title: 'Updated', type: SourceType.pdf));
        expect((await repo.get('s1')).data?.title, 'Updated');
      });

      test('stores source with all fields', () async {
        final source = createTestSource(
          id: 'full-src',
          title: 'Full Source',
          type: SourceType.textbook,
          content: 'Full content',
          subjectId: 'sub-1',
          topicId: 'topic-1',
          syllabusId: 'syl-1',
          sourceUrl: 'https://example.com',
          studentId: 'stu-1',
          language: 'en',
          summary: 'Summary text',
        );
        await repo.create(source);
        final storedResult = await repo.get('full-src');
        expect(storedResult.data, isNotNull);
        final stored = storedResult.data!;
        expect(stored.title, 'Full Source');
        expect(stored.type, SourceType.textbook);
        expect(stored.content, 'Full content');
        expect(stored.subjectId, 'sub-1');
        expect(stored.topicId, 'topic-1');
        expect(stored.syllabusId, 'syl-1');
        expect(stored.sourceUrl, 'https://example.com');
        expect(stored.studentId, 'stu-1');
        expect(stored.language, 'en');
        expect(stored.summary, 'Summary text');
      });
    });

    group('get', () {
      test('returns null for non-existent', () async {
        expect((await repo.get('none')).data, isNull);
      });

      test('returns stored source', () async {
        await repo.create(Source(id: 's1', title: 'Test', type: SourceType.pdf));
        final result = await repo.get('s1');
        expect(result.data, isNotNull);
        expect(result.data?.id, 's1');
      });
    });

    group('getAll', () {
      test('returns all sources', () async {
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.textbook));
        expect((await repo.getAll()).data?.length ?? 0, 2);
      });

      test('returns empty when no sources', () async {
        expect((await repo.getAll()).data ?? [], isEmpty);
      });

      test('sources survive across create calls', () async {
        await repo.create(Source(id: 'a', title: 'A', type: SourceType.pdf));
        await repo.create(Source(id: 'b', title: 'B', type: SourceType.video));
        final allResult = await repo.getAll();
        final all = allResult.data ?? [];
        expect(all.any((s) => s.id == 'a'), isTrue);
        expect(all.any((s) => s.id == 'b'), isTrue);
      });
    });

    group('getBySubject', () {
      test('returns sources for subject', () async {
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf, subjectId: 'sub1'));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.pdf, subjectId: 'sub1'));
        await repo.create(Source(id: 's3', title: 'S3', type: SourceType.pdf, subjectId: 'sub2'));
        expect((await repo.getBySubject('sub1')).data?.length ?? 0, 2);
        expect((await repo.getBySubject('sub1')).data!.every((s) => s.subjectId == 'sub1'), isTrue);
      });

      test('returns empty for non-existent subject', () async {
        expect((await repo.getBySubject('none')).data, isEmpty);
      });
    });

    group('getByTopic', () {
      test('returns sources for topic', () async {
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf, topicId: 't1'));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.pdf, topicId: 't2'));
        expect((await repo.getByTopic('t1')).data?.length ?? 0, 1);
        expect((await repo.getByTopic('t1')).data!.first.topicId, 't1');
      });

      test('returns empty for non-existent topic', () async {
        expect((await repo.getByTopic('none')).data, isEmpty);
      });

      test('returns sources with topicId empty string', () async {
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf, topicId: ''));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.pdf, topicId: 't1'));
        expect((await repo.getByTopic('')).data?.length ?? 0, 1);
      });
    });

    group('getByStudent', () {
      test('returns sources for student', () async {
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf, studentId: 'stu1'));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.pdf, studentId: 'stu2'));
        expect((await repo.getByStudent('stu1')).data?.length ?? 0, 1);
        expect((await repo.getByStudent('stu1')).data!.first.studentId, 'stu1');
      });

      test('returns empty for non-existent student', () async {
        expect((await repo.getByStudent('none')).data, isEmpty);
      });
    });

    group('getByType', () {
      test('returns sources of the given type', () async {
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.textbook));
        await repo.create(Source(id: 's3', title: 'S3', type: SourceType.pdf));
        final pdfSourcesResult = await repo.getByType('pdf');
        final pdfSources = pdfSourcesResult.data!;
        expect(pdfSources.length, 2);
        expect(pdfSources.every((s) => s.type == SourceType.pdf), isTrue);
      });

      test('returns empty when no sources match the type', () async {
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf));
        final result = await repo.getByType('video');
        expect(result.data, isEmpty);
      });

      test('handles all SourceType values', () async {
        for (final type in SourceType.values) {
          await repo.create(Source(id: 'src-${type.name}', title: type.name, type: type));
        }
        for (final type in SourceType.values) {
          final results = await repo.getByType(type.name);
          expect(results.data?.length ?? 0, 1, reason: 'Expected 1 source for type ${type.name}');
          expect(results.data!.first.type, type);
        }
      });

      test('case-sensitive type matching', () async {
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf));
        final result = await repo.getByType('PDF');
        expect(result.data, isEmpty);
      });
    });

    group('getByStatus', () {
      test('returns sources with matching status', () async {
        await repo.create(createTestSource(id: 's1', processingStatus: 'pending'));
        await repo.create(createTestSource(id: 's2', processingStatus: 'completed'));
        final pending = await repo.getByStatus(ProcessingStatus.pending);
        expect(pending.data?.length ?? 0, 1);
        expect(pending.data!.first.id, 's1');
      });

      test('handles all ProcessingStatus values', () async {
        for (final status in ProcessingStatus.values) {
          await repo.create(
            createTestSource(id: 'src-${status.name}', processingStatus: status.name),
          );
        }
        for (final status in ProcessingStatus.values) {
          final results = await repo.getByStatus(status);
          expect(results.data?.length ?? 0, 1,
              reason: 'Expected 1 source for status ${status.name}');
          expect(results.data!.first.processingStatus, status.name);
        }
      });

      test('returns empty for status with no match', () async {
        await repo.create(createTestSource(id: 's1', processingStatus: 'pending'));
        final results = await repo.getByStatus(ProcessingStatus.completed);
        expect(results.data, isEmpty);
      });

      test('statuses are distinct', () async {
        await repo.create(createTestSource(id: 's1', processingStatus: 'pending'));
        await repo.create(createTestSource(id: 's2', processingStatus: 'extracting'));
        await repo.create(createTestSource(id: 's3', processingStatus: 'classifying'));
        await repo.create(createTestSource(id: 's4', processingStatus: 'summarizing'));
        await repo.create(createTestSource(id: 's5', processingStatus: 'generatingQuestions'));
        await repo.create(createTestSource(id: 's6', processingStatus: 'generatingFlashcards'));
        await repo.create(createTestSource(id: 's7', processingStatus: 'validating'));
        await repo.create(createTestSource(id: 's8', processingStatus: 'completed'));
        await repo.create(createTestSource(id: 's9', processingStatus: 'failed'));

        for (final status in ProcessingStatus.values) {
          final results = await repo.getByStatus(status);
          expect(results.data?.length ?? 0, 1,
              reason: 'Expected exactly 1 source for status $status');
          expect(results.data!.first.processingStatus, status.name);
        }
      });
    });

    group('getPending', () {
      test('returns only pending sources', () async {
        await repo.create(createTestSource(id: 's1', processingStatus: 'pending'));
        await repo.create(createTestSource(id: 's2', processingStatus: 'completed'));
        final pending = await repo.getPending();
        expect(pending.data?.length ?? 0, 1);
        expect(pending.data!.first.id, 's1');
      });
    });

    group('getCompleted', () {
      test('returns only completed sources', () async {
        await repo.create(createTestSource(id: 's1', processingStatus: 'completed'));
        await repo.create(createTestSource(id: 's2', processingStatus: 'failed'));
        final completed = await repo.getCompleted();
        expect(completed.data?.length ?? 0, 1);
        expect(completed.data!.first.id, 's1');
      });
    });

    group('getFailed', () {
      test('returns only failed sources', () async {
        await repo.create(createTestSource(id: 's1', processingStatus: 'failed'));
        await repo.create(createTestSource(id: 's2', processingStatus: 'pending'));
        final failed = await repo.getFailed();
        expect(failed.data?.length ?? 0, 1);
        expect(failed.data!.first.id, 's1');
      });
    });

    group('delete', () {
      test('removes a source', () async {
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf));
        await repo.delete('s1');
        expect((await repo.get('s1')).data, isNull);
      });

      test('does nothing for non-existent', () async {
        await repo.delete('none');
      });

      test('does not affect other sources', () async {
        await repo.create(Source(id: 'keep', title: 'Keep', type: SourceType.pdf));
        await repo.create(Source(id: 'remove', title: 'Remove', type: SourceType.pdf));
        await repo.delete('remove');
        final keepResult = await repo.get('keep');
        expect(keepResult.data, isNotNull);
        expect((await repo.get('remove')).data, isNull);
      });
    });

    group('save (update via Repository base)', () {
      test('updates an existing source via save', () async {
        await repo.create(createTestSource(id: 'updatable', title: 'Original'));
        await repo.save('updatable', createTestSource(id: 'updatable', title: 'Updated'));
        final storedResult = await repo.get('updatable');
        expect(storedResult.data?.title, 'Updated');
      });
    });

    group('error-state: store behavior', () {
      test('get on empty store returns null', () async {
        expect((await repo.get('missing')).data, isNull);
      });

      test('delete on missing key does not throw', () async {
        await repo.delete('nonexistent');
      });

      test('getAll on empty store returns empty list', () async {
        final result = await repo.getAll();
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });
    });

    group('searchChunks', () {
      String chunksJson(List<Map<String, dynamic>> chunks) =>
          jsonEncode(chunks);

      test('finds matching chunks by keyword', () async {
        final jsonStr = chunksJson([
          {
            'chunkIndex': 0,
            'pageStart': 102,
            'pageEnd': 105,
            'text': 'Aldol condensation is a carbon-carbon bond-forming reaction.',
            'heading': 'Aldol Condensation',
          },
          {
            'chunkIndex': 1,
            'pageStart': 200,
            'pageEnd': 203,
            'text': 'SN2 reactions proceed through a backside attack.',
          },
        ]);
        await repo.create(Source(
          id: 's1',
          title: 'Organic Chemistry',
          type: SourceType.pdf,
          studentId: 'stu1',
          subjectId: 'chem',
          topicId: 'orgo',
          topicConfidence: '0.85',
          chunks: jsonStr,
        ));

        final result = await repo.searchChunks('aldol', 'stu1');
        expect(result.isSuccess, isTrue);
        final matches = result.data!.matches;
        expect(matches.length, 1);
        expect(matches[0].sourceId, 's1');
        expect(matches[0].sourceTitle, 'Organic Chemistry');
        expect(matches[0].sourceType, 'pdf');
        expect(matches[0].subjectId, 'chem');
        expect(matches[0].topicId, 'orgo');
        expect(matches[0].topicConfidence, '0.85');
        expect(matches[0].chunkIndex, 0);
        expect(matches[0].pageStart, 102);
        expect(matches[0].pageEnd, 105);
        expect(matches[0].heading, 'Aldol Condensation');
        expect(matches[0].excerpt, contains('Aldol condensation'));
      });

      test('search is case- and accent-insensitive', () async {
        await repo.create(Source(
          id: 's1',
          title: 'Org Chem',
          type: SourceType.pdf,
          studentId: 'stu1',
          chunks: chunksJson([
            {'chunkIndex': 0, 'text': 'Áldol condensation mechanism'},
          ]),
        ));

        final result = await repo.searchChunks('ALDOL CONDENSATION', 'stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data!.matches.length, 1);
        expect(result.data!.matches[0].sourceId, 's1');
      });

      test('filters by subjectId when provided', () async {
        await repo.create(Source(
          id: 's1',
          title: 'Chem',
          type: SourceType.pdf,
          studentId: 'stu1',
          subjectId: 'chem',
          chunks: chunksJson([
            {'chunkIndex': 0, 'text': 'aldol condensation'},
          ]),
        ));
        await repo.create(Source(
          id: 's2',
          title: 'Bio',
          type: SourceType.pdf,
          studentId: 'stu1',
          subjectId: 'bio',
          chunks: chunksJson([
            {'chunkIndex': 0, 'text': 'aldol condensation'},
          ]),
        ));

        final result = await repo.searchChunks('aldol', 'stu1', subjectId: 'bio');
        expect(result.data!.matches.length, 1);
        expect(result.data!.matches[0].sourceId, 's2');
      });

      test('returns empty list for non-matching query', () async {
        await repo.create(Source(
          id: 's1',
          title: 'Chem',
          type: SourceType.pdf,
          studentId: 'stu1',
          chunks: chunksJson([
            {'chunkIndex': 0, 'text': 'Some chemistry content'},
          ]),
        ));

        final result = await repo.searchChunks('quantum mechanics', 'stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data!.matches, isEmpty);
      });

      test('bounds the excerpt length to 300 chars + ellipsis', () async {
        final longText = 'Aldol ' * 200; // 1000 chars
        await repo.create(Source(
          id: 'long-1',
          title: 'Long Text',
          type: SourceType.pdf,
          studentId: 'stu1',
          chunks: chunksJson([
            {'chunkIndex': 0, 'pageStart': 1, 'pageEnd': 1, 'text': longText},
          ]),
        ));

        final result = await repo.searchChunks('aldol', 'stu1');
        final excerpt = result.data!.matches[0].excerpt;
        expect(excerpt.length, lessThanOrEqualTo(301));
        expect(excerpt, contains('…'));
      });

      test('windows the excerpt around the match instead of the chunk start',
          () async {
        // The match sits past offset 500: the old leading-window excerpt
        // could never contain it.
        final leading = 'BEGIN-MARKER ${'filler sentence. ' * 35}';
        expect(leading.length, greaterThan(500));
        final text = '${leading}The aldol condensation forms a carbon-carbon '
            'bond.${' trailing sentence.' * 30}';
        await repo.create(Source(
          id: 'deep-match',
          title: 'Deep Match',
          type: SourceType.pdf,
          studentId: 'stu1',
          chunks: chunksJson([
            {'chunkIndex': 0, 'text': text},
          ]),
        ));

        final result = await repo.searchChunks('aldol condensation', 'stu1');
        expect(result.isSuccess, isTrue);
        final excerpt = result.data!.matches.single.excerpt;
        expect(excerpt, contains('aldol condensation'));
        // Context before the match is kept, but not the chunk's start.
        expect(excerpt, startsWith('…'));
        expect(excerpt, isNot(contains('BEGIN-MARKER')));
        expect(excerpt.length, lessThanOrEqualTo(302));
      });

      test('cuts the excerpt on grapheme boundaries', () async {
        // 120 teacher emoji (each a ZWJ sequence of several code units) put
        // the match past the window; a raw code-unit cut would slice one.
        final text = '${'👩🏽‍🏫' * 120} aldol condensation explained.';
        await repo.create(Source(
          id: 'emoji-1',
          title: 'Emoji Text',
          type: SourceType.pdf,
          studentId: 'stu1',
          chunks: chunksJson([
            {'chunkIndex': 0, 'text': text},
          ]),
        ));

        final result = await repo.searchChunks('aldol', 'stu1');
        final excerpt = result.data!.matches.single.excerpt;
        expect(excerpt, contains('aldol condensation'));
        final window = excerpt.replaceAll('…', '');
        expect(text.contains(window), isTrue);
        // No lone surrogate left at either window edge.
        expect(window.codeUnits.first, isNot(inInclusiveRange(0xDC00, 0xDFFF)));
        expect(window.codeUnits.last, isNot(inInclusiveRange(0xD800, 0xDBFF)));
      });

      test('excerpt never ends with an unpaired surrogate (#2824)', () async {
        // 'aldol ' (6 units) + 293 units puts the emoji's surrogate pair
        // astride the 300-unit excerpt limit: units 299,300.
        final text = 'aldol ${'a' * 293}😀${'b' * 50}';
        expect(text.codeUnitAt(299), inInclusiveRange(0xD800, 0xDBFF));
        await repo.create(Source(
          id: 'astral-1',
          title: 'Astral',
          type: SourceType.pdf,
          studentId: 'stu1',
          chunks: chunksJson([
            {'chunkIndex': 0, 'pageStart': 1, 'pageEnd': 1, 'text': text},
          ]),
        ));

        final result = await repo.searchChunks('aldol', 'stu1');
        final excerpt = result.data!.matches[0].excerpt;
        expect(excerpt, endsWith('…'));
        final units = excerpt.codeUnits;
        for (var i = 0; i < units.length; i++) {
          final unit = units[i];
          if (unit >= 0xD800 && unit <= 0xDBFF) {
            expect(i + 1, lessThan(units.length));
            expect(units[i + 1], inInclusiveRange(0xDC00, 0xDFFF));
          } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
            expect(i, greaterThan(0));
            expect(units[i - 1], inInclusiveRange(0xD800, 0xDBFF));
          }
        }
      });

      test('respects the limit parameter', () async {
        final buffer = StringBuffer();
        for (var i = 0; i < 5; i++) {
          buffer.writeln('aldol condensation paragraph $i');
        }
        await repo.create(Source(
          id: 's1',
          title: 'Chem',
          type: SourceType.pdf,
          studentId: 'stu1',
          chunks: chunksJson(List.generate(5, (i) => {
                'chunkIndex': i,
                'text': 'aldol condensation paragraph $i',
              })),
        ));

        final result = await repo.searchChunks('aldol', 'stu1', limit: 2);
        expect(result.data!.matches.length, 2);
      });

      test('returns success with empty list for empty query', () async {
        await repo.create(Source(
          id: 's1',
          title: 'Chem',
          type: SourceType.pdf,
          studentId: 'stu1',
          chunks: chunksJson([{'chunkIndex': 0, 'text': 'content'}]),
        ));

        final result = await repo.searchChunks('   ', 'stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data!.matches, isEmpty);
      });

      test('skips sources with malformed chunks JSON', () async {
        await repo.create(Source(
          id: 'bad',
          title: 'Bad',
          type: SourceType.pdf,
          studentId: 'stu1',
          chunks: 'not valid json',
        ));
        await repo.create(Source(
          id: 'good',
          title: 'Good',
          type: SourceType.pdf,
          studentId: 'stu1',
          chunks: chunksJson([
            {'chunkIndex': 0, 'text': 'aldol condensation here'},
          ]),
        ));

        final result = await repo.searchChunks('aldol', 'stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data!.matches.length, 1);
        expect(result.data!.matches[0].sourceId, 'good');
      });

      test('finds source with empty chunks via extractedText fallback (#827)',
          () async {
        await repo.create(Source(
          id: 's1',
          title: 'Pasted Notes',
          type: SourceType.pdf,
          studentId: 'stu1',
          chunks: '',
          extractedText:
              'The aldol condensation forms a carbon-carbon bond.',
        ));

        final result = await repo.searchChunks('aldol', 'stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data!.matches.length, 1);
        expect(result.data!.matches[0].sourceId, 's1');
        expect(result.data!.matches[0].chunkIndex, 0);
        expect(result.data!.matches[0].excerpt, contains('aldol condensation'));
      });

      test('empty chunks with no extractedText still miss (#827)', () async {
        await repo.create(Source(
          id: 's1',
          title: 'Empty',
          type: SourceType.pdf,
          studentId: 'stu1',
          chunks: '',
          extractedText: '',
        ));

        final result = await repo.searchChunks('aldol', 'stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data!.matches, isEmpty);
      });

      test('returns success for student with no sources', () async {
        final result = await repo.searchChunks('aldol', 'nobody');
        expect(result.isSuccess, isTrue);
        expect(result.data!.matches, isEmpty);
      });
    });
  });

  group('SourceChunkIndex', () {
    String chunksJson(List<Map<String, dynamic>> chunks) => jsonEncode(chunks);

    test('reuses parsed chunks across several queries', () async {
      final index = SourceChunkIndex([
        Source(
          id: 's1',
          title: 'Chem',
          type: SourceType.pdf,
          studentId: 'stu1',
          subjectId: 'chem',
          chunks: chunksJson([
            {'chunkIndex': 0, 'text': 'Aldol condensation mechanism'},
            {'chunkIndex': 1, 'text': 'SN2 backside attack'},
          ]),
        ),
      ]);

      // The same parsed source serves every query instead of being re-read and
      // re-parsed per query (#2309).
      expect((await index.search('aldol')).matches.single.chunkIndex, 0);
      expect((await index.search('sn2')).matches.single.chunkIndex, 1);
      expect((await index.search('missing')).matches, isEmpty);
    });

    test('honours subjectId and limit like searchChunks', () async {
      final index = SourceChunkIndex([
        Source(
          id: 's1',
          title: 'Chem',
          type: SourceType.pdf,
          studentId: 'stu1',
          subjectId: 'chem',
          chunks: chunksJson([
            {'chunkIndex': 0, 'text': 'aldol condensation one'},
            {'chunkIndex': 1, 'text': 'aldol condensation two'},
          ]),
        ),
        Source(
          id: 's2',
          title: 'Bio',
          type: SourceType.pdf,
          studentId: 'stu1',
          subjectId: 'bio',
          chunks: chunksJson([
            {'chunkIndex': 0, 'text': 'aldol in biology'},
          ]),
        ),
      ]);

      expect(
        (await index.search('aldol', subjectId: 'bio')).matches.single.sourceId,
        's2',
      );
      expect((await index.search('aldol', limit: 1)).matches.length, 1);
    });

    test('keeps the extractedText fallback for legacy sources (#827)', () async {
      final index = SourceChunkIndex([
        Source(
          id: 's1',
          title: 'Pasted Notes',
          type: SourceType.pdf,
          studentId: 'stu1',
          chunks: '',
          extractedText: 'The aldol condensation forms a carbon-carbon bond.',
        ),
      ]);

      expect(
        (await index.search('aldol')).matches.single.excerpt,
        contains('aldol condensation'),
      );
    });
  });

  group('SourceRepository.create result propagation', () {
    test('create returns success when the underlying save succeeds', () async {
      final repo = InMemorySourceRepository();
      final result = await repo.create(
        Source(id: 's1', title: 'Test', type: SourceType.pdf),
      );
      expect(result.isSuccess, isTrue);
    });

    test('create propagates save failure instead of masking it as success',
        () async {
      final repo = FailingSaveSourceRepository();
      final result = await repo.create(
        Source(id: 's1', title: 'Test', type: SourceType.pdf),
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated write failure');
    });
  });

  group('SourceRepository.init() with Hive', () {
    late String hivePath;

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('hive_source_test_');
      hivePath = dir.path;
      Hive.init(hivePath);
      if (!Hive.isAdapterRegistered(26)) {
        Hive.registerAdapter(_TestSourceAdapter());
      }
      final box = await Hive.openBox<Source>('sources');
      await box.clear();
    });

    tearDown(() async {
      await Hive.close();
      if (hivePath.isNotEmpty) {
        await Directory(hivePath).delete(recursive: true);
      }
    });

    test('init opens the box and returns empty list', () async {
      final repo = SourceRepository();
      await repo.init();
      final all = await repo.getAll();
      expect(all.data, isEmpty);
    });

    test('init is idempotent when called multiple times', () async {
      final repo = SourceRepository();
      await repo.init();
      await repo.init();
      await repo.create(Source(id: 's1', title: 'Test', type: SourceType.pdf));
      final all = await repo.getAll();
      expect(all.data?.length, 1);
    });

    test('watchChanges emits after a source is written', () async {
      final repo = SourceRepository();
      await repo.init();
      final events = <void>[];
      final subscription = repo.watchChanges().listen(events.add);
      // Let the async* wrapper attach to the box's broadcast stream before
      // the write: Hive drops events emitted with no listener.
      await Future<void>.delayed(Duration.zero);
      await repo.create(Source(id: 's1', title: 'Test', type: SourceType.pdf));
      await Future<void>.delayed(Duration.zero);
      expect(events, isNotEmpty);
      await subscription.cancel();
    });

    test('init returns Result.failure when box open fails', () async {
      final repo = _FailingOpenBoxSourceRepository();
      final result = await repo.init();
      expect(result.isFailure, isTrue);
      expect(result.failure?.technicalDetail, contains('Failed to open box'));
    });

    group('CRUD operations after init', () {
      test('creates and retrieves a source', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 's1', title: 'Test', type: SourceType.pdf));
        final result = await repo.get('s1');
        expect(result.data, isNotNull);
        expect(result.data?.title, 'Test');
      });

      test('updates existing source via create', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 's1', title: 'Original', type: SourceType.pdf));
        await repo.create(Source(id: 's1', title: 'Updated', type: SourceType.pdf));
        final result = await repo.get('s1');
        expect(result.data?.title, 'Updated');
      });

      test('getAll returns all sources', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 'a', title: 'A', type: SourceType.pdf));
        await repo.create(Source(id: 'b', title: 'B', type: SourceType.textbook));
        final all = await repo.getAll();
        expect(all.data?.length, 2);
      });

      test('deletes a source', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 's1', title: 'Test', type: SourceType.pdf));
        await repo.delete('s1');
        final result = await repo.get('s1');
        expect(result.data, isNull);
      });

      test('delete also removes the source chunk embeddings', () async {
        final index = SemanticChunkIndex();
        await index.putEmbedding('s1', 0, const [1.0, 0.0]);
        await index.putEmbedding('s1', 1, const [0.0, 1.0]);
        await index.putEmbedding('s2', 0, const [0.5, 0.5]);
        final repo = SourceRepository(semanticIndex: index);
        await repo.init();
        await repo.create(Source(id: 's1', title: 'Test', type: SourceType.pdf));
        await repo.create(Source(id: 's2', title: 'Other', type: SourceType.pdf));

        final result = await repo.delete('s1');
        expect(result.isSuccess, isTrue);
        expect((await repo.get('s1')).data, isNull);
        // Deleted material must not keep vectors on disk (or in backups).
        expect(index.embeddingFor('s1', 0), isNull);
        expect(index.embeddingFor('s1', 1), isNull);
        expect(index.embeddingFor('s2', 0), [0.5, 0.5]);
      });

      test('get returns null for non-existent', () async {
        final repo = SourceRepository();
        await repo.init();
        final result = await repo.get('nonexistent');
        expect(result.data, isNull);
      });
    });

    group('Query methods after init', () {
      test('getBySubject filters correctly', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf, subjectId: 'sub1'));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.pdf, subjectId: 'sub1'));
        await repo.create(Source(id: 's3', title: 'S3', type: SourceType.pdf, subjectId: 'sub2'));
        final results = await repo.getBySubject('sub1');
        expect(results.isSuccess, isTrue);
        expect(results.data?.length, 2);
      });

      test('getByTopic filters correctly', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf, topicId: 't1'));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.pdf, topicId: 't2'));
        final results = await repo.getByTopic('t1');
        expect(results.isSuccess, isTrue);
        expect(results.data?.length, 1);
        expect(results.data!.first.id, 's1');
      });

      test('getByStudent filters correctly', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf, studentId: 'stu1'));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.pdf, studentId: 'stu2'));
        final results = await repo.getByStudent('stu1');
        expect(results.isSuccess, isTrue);
        expect(results.data?.length, 1);
        expect(results.data!.first.studentId, 'stu1');
      });

      test('getByType filters correctly', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.textbook));
        final results = await repo.getByType('pdf');
        expect(results.isSuccess, isTrue);
        expect(results.data?.length, 1);
        expect(results.data!.first.type, SourceType.pdf);
      });

      test('getByStatus filters correctly', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf, processingStatus: 'pending'));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.pdf, processingStatus: 'completed'));
        final results = await repo.getByStatus(ProcessingStatus.pending);
        expect(results.isSuccess, isTrue);
        expect(results.data?.length, 1);
        expect(results.data!.first.id, 's1');
      });

      test('getPending returns only pending sources', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf, processingStatus: 'pending'));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.pdf, processingStatus: 'completed'));
        final results = await repo.getPending();
        expect(results.isSuccess, isTrue);
        expect(results.data?.length, 1);
        expect(results.data!.first.id, 's1');
      });

      test('getCompleted returns only completed sources', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf, processingStatus: 'completed'));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.pdf, processingStatus: 'failed'));
        final results = await repo.getCompleted();
        expect(results.isSuccess, isTrue);
        expect(results.data?.length, 1);
        expect(results.data!.first.id, 's1');
      });

      test('getFailed returns only failed sources', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 's1', title: 'S1', type: SourceType.pdf, processingStatus: 'failed'));
        await repo.create(Source(id: 's2', title: 'S2', type: SourceType.pdf, processingStatus: 'pending'));
        final results = await repo.getFailed();
        expect(results.isSuccess, isTrue);
        expect(results.data?.length, 1);
        expect(results.data!.first.id, 's1');
      });
    });

    group('reconcileInterruptedSources (#3739)', () {
      test(
        'marks a source left extracting by a killed process as failed',
        () async {
          final repo = SourceRepository();
          await repo.init();
          await repo.create(
            Source(
              id: 'stuck',
              title: 'Stuck',
              type: SourceType.pdf,
              processingStatus: 'extracting',
            ),
          );

          final result = await repo.reconcileInterruptedSources(
            reason: 'Interrupted',
          );

          expect(result.isSuccess, isTrue);
          expect(result.data, 1);
          final stored = (await repo.get('stuck')).data!;
          expect(stored.statusEnum, ProcessingStatus.failed);
          expect(stored.errorMessage, 'Interrupted');
        },
      );

      test(
        'reconciles every non-terminal status, keeps terminal ones',
        () async {
          final repo = SourceRepository();
          await repo.init();
          for (final status in ProcessingStatus.values) {
            await repo.create(
              createTestSource(
                id: 'src-${status.name}',
                processingStatus: status.name,
              ),
            );
          }

          final result = await repo.reconcileInterruptedSources();

          final nonTerminal = ProcessingStatus.values.where(
            (s) =>
                s != ProcessingStatus.completed && s != ProcessingStatus.failed,
          );
          expect(result.data, nonTerminal.length);
          for (final status in ProcessingStatus.values) {
            final stored = (await repo.get('src-${status.name}')).data!;
            if (status == ProcessingStatus.completed ||
                status == ProcessingStatus.failed) {
              expect(
                stored.statusEnum,
                status,
                reason: 'terminal ${status.name} must be untouched',
              );
            } else {
              expect(
                stored.statusEnum,
                ProcessingStatus.failed,
                reason: '${status.name} was stranded by the restart',
              );
            }
          }
        },
      );

      test('keeps sources referenced by queued work', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(
          Source(
            id: 'kept',
            title: 'Kept',
            type: SourceType.pdf,
            processingStatus: 'pending',
          ),
        );
        await repo.create(
          Source(
            id: 'stuck',
            title: 'Stuck',
            type: SourceType.pdf,
            processingStatus: 'summarizing',
          ),
        );

        final result = await repo.reconcileInterruptedSources(
          keepSourceIds: {'kept'},
          reason: 'Interrupted',
        );

        expect(result.data, 1);
        expect(
          (await repo.get('kept')).data!.statusEnum,
          ProcessingStatus.pending,
        );
        expect(
          (await repo.get('stuck')).data!.statusEnum,
          ProcessingStatus.failed,
        );
      });

      test(
        'returns 0 and writes nothing when everything is terminal',
        () async {
          final repo = SourceRepository();
          await repo.init();
          await repo.create(
            Source(
              id: 'done',
              title: 'Done',
              type: SourceType.pdf,
              processingStatus: 'completed',
            ),
          );
          await repo.create(
            Source(
              id: 'bad',
              title: 'Bad',
              type: SourceType.pdf,
              processingStatus: 'failed',
              errorMessage: 'earlier failure',
            ),
          );

          final result = await repo.reconcileInterruptedSources();

          expect(result.isSuccess, isTrue);
          expect(result.data, 0);
          expect((await repo.get('bad')).data!.errorMessage, 'earlier failure');
        },
      );

      test('appends the reason to an earlier error note', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(
          Source(
            id: 'partial',
            title: 'Partial',
            type: SourceType.pdf,
            processingStatus: 'validating',
            errorMessage: 'Partial text kept.',
          ),
        );

        await repo.reconcileInterruptedSources(reason: 'Interrupted');

        final stored = (await repo.get('partial')).data!;
        expect(stored.statusEnum, ProcessingStatus.failed);
        expect(stored.errorMessage, 'Partial text kept. Interrupted');
      });
    });

    group('Data integrity with Hive', () {
      test('round-trip preserves all fields', () async {
        final repo = SourceRepository();
        await repo.init();
        final now = DateTime(2024, 6, 15, 10, 30, 0);
        final source = Source(
          id: 'full',
          title: 'Full Source',
          type: SourceType.textbook,
          content: 'Content',
          subjectId: 'sub-1',
          topicId: 'topic-1',
          syllabusId: 'syl-1',
          sourceUrl: 'https://example.com',
          studentId: 'stu-1',
          language: 'en',
          summary: 'Summary',
          processingStatus: 'completed',
          extractedText: 'Text',
          generatedQuestionIds: ['q1', 'q2'],
          extractionMethod: 'ocr',
          chunks: '[{"idx":0}]',
          extractionMeta: '{"pages":3}',
          createdAt: now,
          topicConfidence: '0.92',
        );
        await repo.create(source);
        final result = await repo.get('full');
        expect(result.data, isNotNull);
        expect(result.data!.id, 'full');
        expect(result.data!.title, 'Full Source');
        expect(result.data!.type, SourceType.textbook);
        expect(result.data!.content, 'Content');
        expect(result.data!.subjectId, 'sub-1');
        expect(result.data!.topicId, 'topic-1');
        expect(result.data!.syllabusId, 'syl-1');
        expect(result.data!.sourceUrl, 'https://example.com');
        expect(result.data!.studentId, 'stu-1');
        expect(result.data!.language, 'en');
        expect(result.data!.summary, 'Summary');
        expect(result.data!.processingStatus, 'completed');
        expect(result.data!.extractedText, 'Text');
        expect(result.data!.generatedQuestionIds, ['q1', 'q2']);
        expect(result.data!.extractionMethod, 'ocr');
        expect(result.data!.chunks, '[{"idx":0}]');
        expect(result.data!.extractionMeta, '{"pages":3}');
        expect(result.data!.createdAt, now);
        expect(result.data!.topicConfidence, '0.92');
      });

      test('empty generatedQuestionIds round-trips', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 'e', title: 'E', type: SourceType.pdf));
        final result = await repo.get('e');
        expect(result.data!.generatedQuestionIds, []);
      });

      test('delete preserves other sources', () async {
        final repo = SourceRepository();
        await repo.init();
        await repo.create(Source(id: 'keep', title: 'Keep', type: SourceType.pdf));
        await repo.create(Source(id: 'remove', title: 'Remove', type: SourceType.pdf));
        await repo.delete('remove');
        expect((await repo.get('keep')).data, isNotNull);
        expect((await repo.get('remove')).data, isNull);
      });

      test('sequential create and delete cycle', () async {
        final repo = SourceRepository();
        await repo.init();
        for (int i = 0; i < 10; i++) {
          await repo.create(Source(id: 's$i', title: 'S$i', type: SourceType.pdf));
        }
        expect((await repo.getAll()).data?.length, 10);

        for (int i = 0; i < 10; i++) {
          await repo.delete('s$i');
        }
        expect((await repo.getAll()).data, isEmpty);
      });
    });

    group('Error handling', () {
      test('save returns success', () async {
        final repo = SourceRepository();
        await repo.init();
        final result = await repo.save('s1', Source(id: 's1', title: 'T', type: SourceType.pdf));
        expect(result.isSuccess, isTrue);
      });

      test('get returns failure result on error', () async {
        // Close Hive to simulate uninitialized state
        await Hive.close();
        final repo = SourceRepository();
        // Don't init - uninitialized box will cause an error
        final result = await repo.get('anything');
        expect(result.isFailure, isTrue);
      });

      test('getAll returns failure on uninitialized box', () async {
        await Hive.close();
        final repo = SourceRepository();
        final result = await repo.getAll();
        expect(result.isFailure, isTrue);
      });

      test('delete returns failure on uninitialized box', () async {
        await Hive.close();
        final repo = SourceRepository();
        final result = await repo.delete('anything');
        expect(result.isFailure, isTrue);
      });

      test('save returns failure on uninitialized box', () async {
        await Hive.close();
        final repo = SourceRepository();
        final result = await repo.save('k', Source(id: 'k', title: 'T', type: SourceType.pdf));
        expect(result.isFailure, isTrue);
      });

      test('getBySubject succeeds after auto-init when box was closed', () async {
        await Hive.close();
        final repo = SourceRepository();
        final result = await repo.getBySubject('sub1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('getByTopic succeeds after auto-init when box was closed', () async {
        await Hive.close();
        final repo = SourceRepository();
        final result = await repo.getByTopic('t1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('getByStudent succeeds after auto-init when box was closed', () async {
        await Hive.close();
        final repo = SourceRepository();
        final result = await repo.getByStudent('stu1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('getByType succeeds after auto-init when box was closed', () async {
        await Hive.close();
        final repo = SourceRepository();
        final result = await repo.getByType('pdf');
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('getByStatus succeeds after auto-init when box was closed', () async {
        await Hive.close();
        final repo = SourceRepository();
        final result = await repo.getByStatus(ProcessingStatus.pending);
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('getPending succeeds after auto-init when box was closed', () async {
        await Hive.close();
        final repo = SourceRepository();
        final result = await repo.getPending();
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('getFailed succeeds after auto-init when box was closed', () async {
        await Hive.close();
        final repo = SourceRepository();
        final result = await repo.getFailed();
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('getCompleted succeeds after auto-init when box was closed', () async {
        await Hive.close();
        final repo = SourceRepository();
        final result = await repo.getCompleted();
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });
    });
  });

  group('SourceRepository ensureOpen boundary', () {
    late String hivePath;

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('hive_source_ensure_test_');
      hivePath = dir.path;
      Hive.init(hivePath);
    });

    tearDown(() async {
      await Hive.close();
      if (hivePath.isNotEmpty) {
        await Directory(hivePath).delete(recursive: true);
      }
    });

    test('create returns failure and never saves when the box cannot be opened', () async {
      final repo = ThrowingOpenSourceRepository();
      final result = await repo.create(
        Source(id: 's1', title: 'Test', type: SourceType.pdf),
      );
      expect(result.isFailure, isTrue);
      expect(result.failure?.technicalDetail, contains('simulated open failure'));
      expect(repo.savedKeys, isEmpty);
      expect(repo.isOpen, isFalse);
    });

    test('create still persists when the box opens', () async {
      if (!Hive.isAdapterRegistered(26)) {
        Hive.registerAdapter(_TestSourceAdapter());
      }
      final repo = SourceRepository();
      final result = await repo.create(
        Source(id: 'ok', title: 'Test', type: SourceType.pdf),
      );
      expect(result.isSuccess, isTrue);
      expect((await repo.get('ok')).data?.id, 'ok');
    });
  });
}

class _TestSourceAdapter extends TypeAdapter<Source> {
  @override
  final int typeId = 26;

  @override
  Source read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return Source(
      id: fields[0] as String,
      title: fields[1] as String,
      type: SourceType.values[fields[2] as int],
      content: fields[3] as String? ?? '',
      subjectId: fields[4] as String? ?? '',
      topicId: fields[5] as String? ?? '',
      syllabusId: fields[6] as String? ?? '',
      sourceUrl: fields[7] as String? ?? '',
      studentId: fields[8] as String? ?? '',
      language: fields[9] as String? ?? '',
      summary: fields[10] as String? ?? '',
      processingStatus: fields[11] as String? ?? 'pending',
      extractedText: fields[12] as String? ?? '',
      generatedQuestionIds: fields[13] != null
          ? List<String>.from(fields[13] as List)
          : const [],
      extractionMethod: fields[14] as String? ?? '',
      chunks: fields[15] as String? ?? '',
      extractionMeta: fields[16] as String? ?? '',
      createdAt: fields[17] as DateTime?,
      errorMessage: fields[18] as String? ?? '',
      topicConfidence: fields[24] as String? ?? '',
    );
  }

  @override
  void write(BinaryWriter writer, Source obj) {
    writer.writeByte(20);
    writer.writeByte(0);
    writer.write(obj.id);
    writer.writeByte(1);
    writer.write(obj.title);
    writer.writeByte(2);
    writer.write(obj.type.index);
    writer.writeByte(3);
    writer.write(obj.content);
    writer.writeByte(4);
    writer.write(obj.subjectId);
    writer.writeByte(5);
    writer.write(obj.topicId);
    writer.writeByte(6);
    writer.write(obj.syllabusId);
    writer.writeByte(7);
    writer.write(obj.sourceUrl);
    writer.writeByte(8);
    writer.write(obj.studentId);
    writer.writeByte(9);
    writer.write(obj.language);
    writer.writeByte(10);
    writer.write(obj.summary);
    writer.writeByte(11);
    writer.write(obj.processingStatus);
    writer.writeByte(12);
    writer.write(obj.extractedText);
    writer.writeByte(13);
    writer.write(obj.generatedQuestionIds);
    writer.writeByte(14);
    writer.write(obj.extractionMethod);
    writer.writeByte(15);
    writer.write(obj.chunks);
    writer.writeByte(16);
    writer.write(obj.extractionMeta);
    writer.writeByte(17);
    writer.write(obj.createdAt);
    writer.writeByte(18);
    writer.write(obj.errorMessage);
    writer.writeByte(24);
    writer.write(obj.topicConfidence);
  }
}
