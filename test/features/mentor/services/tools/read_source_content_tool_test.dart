import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/mentor/services/tools/read_source_content_tool.dart';
import 'test_helpers.dart';

/// Hand-written fake [SourceRepository] (no mockito/mocktail) — AGENTS.md.
class FakeSourceRepository extends SourceRepository {
  final Map<String, Source> _byId = {};
  final List<Source> _all = [];
  bool failByStudent = false;
  bool failGet = false;

  FakeSourceRepository() : super();

  void add(Source source) {
    _byId[source.id] = source;
    _all.add(source);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Source?>> get(String key) async {
    if (failGet) return Result.failure('simulated get failure');
    return Result.success(_byId[key]);
  }

  @override
  Future<Result<List<Source>>> getByStudent(String studentId) async {
    if (failByStudent) return Result.failure('simulated getByStudent failure');
    return Result.success(
      _all.where((s) => s.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<List<Source>>> getAll() async => Result.success(_all);
}

Source _source(
  String id,
  String title, {
  String chunks = '',
  String? extractionMeta,
  String extractedText = '',
  String studentId = 'student-1',
  String subjectId = '',
  String topicId = '',
}) =>
    Source(
      id: id,
      title: title,
      type: SourceType.pdf,
      chunks: chunks,
      extractionMeta: extractionMeta ?? '',
      extractedText: extractedText,
      studentId: studentId,
      subjectId: subjectId,
      topicId: topicId,
    );

List<Map<String, dynamic>> _chunkJson(
  int idx,
  int pageStart,
  int pageEnd,
  String text, {
  String? heading,
}) =>
    [
      {
        'chunkIndex': idx,
        'pageStart': pageStart,
        'pageEnd': pageEnd,
        'text': text,
        if (heading != null) 'heading': heading,
      },
    ];

String _chunksJson(List<Map<String, dynamic>> chunks) =>
    jsonEncode(chunks);

void main() {
  group('ReadSourceContentTool', () {
    late FakeSourceRepository sourceRepo;
    late FakeStudentIdService studentIdService;

    setUp(() {
      sourceRepo = FakeSourceRepository();
      studentIdService = FakeStudentIdService('student-1');
    });

    test('list mode returns an error when the student id read fails', () async {
      final tool = ReadSourceContentTool(
        sourceRepo: sourceRepo,
        studentIdService:
            FakeStudentIdService('student-1', 'student box unavailable'),
      );

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['error'], contains('student box unavailable'));
      expect(result.containsKey('sources'), isFalse);
    });

    test('read mode returns an error when the student id read fails', () async {
      sourceRepo.add(_source('s1', 'Math Notes'));
      final tool = ReadSourceContentTool(
        sourceRepo: sourceRepo,
        studentIdService:
            FakeStudentIdService('student-1', 'student box unavailable'),
      );

      final result = await tool.execute({'sourceId': 's1'});

      expect(result['success'], isFalse);
      expect(result['error'], contains('student box unavailable'));
      expect(result.containsKey('chunks'), isFalse);
    });

    group('tool metadata', () {
      test('name returns read_source_content', () {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        expect(tool.name, 'read_source_content');
      });

      test('description is not empty and mentions sources', () {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        expect(tool.description, isNotEmpty);
        expect(tool.description.toLowerCase(), contains('source'));
      });

      test('parameters declares all optional fields and no required', () {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final params = tool.parameters;
        expect(params['type'], 'object');
        expect(params['required'], isEmpty);
        final props = params['properties'] as Map<String, dynamic>;
        expect(
          props.keys.toSet(),
          containsAll(
            <String>{
              'sourceId',
              'startPage',
              'endPage',
              'chunkIndex',
              'maxChunks',
            },
          ),
        );
        expect((props['maxChunks'] as Map)['default'], 20);
      });
    });

    group('list mode (no sourceId)', () {
      test('lists the student sources with chunk counts and content flag', () async {
        sourceRepo.add(_source(
          's1',
          'Math Notes',
          chunks: _chunksJson([
            ..._chunkJson(0, 1, 3, 'Introduction'),
            ..._chunkJson(1, 4, 6, 'Algebra'),
          ]),
          extractedText: 'some extracted text',
          subjectId: 'subj1',
        ));
        sourceRepo.add(_source('s2', 'Chem Notes', chunks: _chunksJson([
          ..._chunkJson(0, 1, 2, 'Atoms'),
        ])));

        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({});

        expect(result['success'], isTrue);
        expect(result['sourceCount'], 2);
        final sources = result['sources'] as List;
        expect(sources[0]['id'], 's1');
        expect(sources[0]['title'], 'Math Notes');
        expect(sources[0]['chunkCount'], 2);
        expect(sources[0]['hasContent'], isTrue);
        expect(sources[0]['subjectId'], 'subj1');
        expect(sources[1]['chunkCount'], 1);
      });

      // #2026: hasContent must reflect the effective chunks a read would
      // return — legacy extractedText-only sources and chunked sources
      // with empty extractedText both have content.
      test('hasContent covers legacy extractedText-only and chunked-only sources', () async {
        sourceRepo.add(_source(
          'legacy',
          'Legacy Notes',
          chunks: '',
          extractedText: 'abc legacy material',
        ));
        sourceRepo.add(_source(
          'chunked',
          'Chunked Notes',
          chunks: _chunksJson([
            ..._chunkJson(0, 1, 2, 'Atoms'),
          ]),
          extractedText: '',
        ));
        sourceRepo.add(_source('empty', 'Empty Notes'));

        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({});

        expect(result['success'], isTrue);
        final sources = result['sources'] as List;
        final byId = {for (final s in sources) s['id'] as String: s};
        expect(byId['legacy']!['chunkCount'], 1);
        expect(byId['legacy']!['hasContent'], isTrue);
        expect(byId['chunked']!['chunkCount'], 1);
        expect(byId['chunked']!['hasContent'], isTrue);
        expect(byId['empty']!['chunkCount'], 0);
        expect(byId['empty']!['hasContent'], isFalse);
      });

      test('returns empty list when student has no sources', () async {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({});

        expect(result['success'], isTrue);
        expect(result['sourceCount'], 0);
        expect(result['sources'], isEmpty);
      });

      test('surfaces repo failure as success:false', () async {
        sourceRepo.failByStudent = true;
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({});

        expect(result['success'], isFalse);
        expect(result['error'], isNotEmpty);
      });
    });

    group('read mode', () {
      setUp(() {
        sourceRepo.add(_source(
          's1',
          'Math Textbook',
          chunks: _chunksJson([
            ..._chunkJson(0, 1, 3, 'Intro content', heading: 'Introduction'),
            ..._chunkJson(1, 4, 6, 'Algebra content', heading: 'Algebra'),
            ..._chunkJson(2, 7, 9, 'Conclusion content', heading: 'Conclusion'),
          ]),
          extractionMeta: jsonEncode({'pageCount': 9}),
          extractedText: 'full text',
          subjectId: 'subj1',
          topicId: 't1',
        ));
      });

      test('reads all chunks for a source with page refs', () async {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({'sourceId': 's1'});

        expect(result['success'], isTrue);
        expect(result['sourceId'], 's1');
        expect(result['title'], 'Math Textbook');
        expect(result['type'], 'pdf');
        expect(result['subjectId'], 'subj1');
        expect(result['topicId'], 't1');
        expect(result['pageCount'], 9);
        expect(result['chunkCount'], 3);
        final chunks = result['chunks'] as List;
        expect(chunks.length, 3);
        expect(chunks[0]['chunkIndex'], 0);
        expect(chunks[0]['pageStart'], 1);
        expect(chunks[0]['pageEnd'], 3);
        expect(chunks[0]['heading'], 'Introduction');
        expect(chunks[0]['text'], 'Intro content');
      });

      test('filters by page range (inclusive)', () async {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({
          'sourceId': 's1',
          'startPage': 4,
          'endPage': 6,
        });

        final chunks = result['chunks'] as List;
        expect(chunks.length, 1);
        expect(chunks[0]['pageStart'], 4);
        expect(chunks[0]['heading'], 'Algebra');
      });

      test('includes a chunk whose page span overlaps the range', () async {
        // A wide chunk spanning pages 1-6 should be returned for pages 3-4.
        sourceRepo = FakeSourceRepository()
          ..add(_source(
            'wide',
            'Wide',
            chunks: _chunksJson([
              ..._chunkJson(0, 1, 6, 'wide chunk', heading: 'Wide'),
            ]),
          ));
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({
          'sourceId': 'wide',
          'startPage': 3,
          'endPage': 4,
        });

        expect(result['success'], isTrue);
        expect((result['chunks'] as List).length, 1);
      });

      test('reads a single chunk by index', () async {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({
          'sourceId': 's1',
          'chunkIndex': 1,
        });

        expect(result['success'], isTrue);
        final chunks = result['chunks'] as List;
        expect(chunks.length, 1);
        expect(chunks[0]['chunkIndex'], 1);
        expect(chunks[0]['heading'], 'Algebra');
      });

      test('returns error when chunkIndex is out of range', () async {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({
          'sourceId': 's1',
          'chunkIndex': 99,
        });

        expect(result['success'], isNull);
        expect(result['error'], contains('not found'));
        expect(result['error'], contains('99'));
      });

      test('respects the maxChunks cap', () async {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({
          'sourceId': 's1',
          'maxChunks': 2,
        });

        expect((result['chunks'] as List).length, 2);
      });

      test('reports truncated when maxChunks drops matched chunks', () async {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({
          'sourceId': 's1',
          'maxChunks': 2,
        });

        expect(result['truncated'], isTrue);
        expect(result['totalMatched'], 3);
        expect(result['chunkCount'], 2);
        expect(result['totalMatched'] as int,
            greaterThan(result['chunkCount'] as int));
        expect(result['hint'], contains('next page'));
      });

      test('reports truncated:false on a full read', () async {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({'sourceId': 's1'});

        expect(result['truncated'], isFalse);
        expect(result['totalMatched'], 3);
        expect(result['chunkCount'], 3);
        expect(result.containsKey('hint'), isFalse);
      });

      test('clamps maxChunks -5 and 0 to 1 without throwing', () async {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        for (final value in [-5, 0]) {
          final result = await tool.execute({
            'sourceId': 's1',
            'maxChunks': value,
          });
          expect(result['chunkCount'], 1, reason: 'maxChunks=$value');
          expect(result['totalMatched'], 3);
          expect(result['truncated'], isTrue);
        }
      });

      test('clamps maxChunks 10^6 to 100', () async {
        final many = <Map<String, dynamic>>[
          for (var i = 0; i < 150; i++)
            {
              'chunkIndex': i,
              'pageStart': i + 1,
              'pageEnd': i + 1,
              'text': 'chunk $i',
            },
        ];
        sourceRepo = FakeSourceRepository()
          ..add(_source('many', 'Many', chunks: _chunksJson(many)));
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({
          'sourceId': 'many',
          'maxChunks': 1000000,
        });

        expect(result['chunkCount'], 100);
        expect(result['totalMatched'], 150);
        expect(result['truncated'], isTrue);
      });

      test('returns error when source is not found', () async {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({'sourceId': 'missing'});

        expect(result['error'], contains('not found'));
        expect(result['error'], contains('missing'));
      });

      // #1046: a source owned by another student must be
      // indistinguishable from a missing source — same shape/value
      // modulo the probed id, and no title/chunk content leaks.
      test('denies another student\'s source exactly like a missing one',
          () async {
        sourceRepo.add(_source(
          'other-1',
          'Other Student Textbook',
          chunks: _chunksJson([
            ..._chunkJson(0, 1, 3, 'Secret other-student content'),
          ]),
          studentId: 'other-student',
        ));
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );

        final foreign = await tool.execute({'sourceId': 'other-1'});
        final missing = await tool.execute({'sourceId': 'missing-1'});

        expect(foreign, {'error': 'Source not found: other-1'});
        expect(missing, {'error': 'Source not found: missing-1'});
        expect(foreign.keys, missing.keys);
        expect(foreign.containsKey('success'), isFalse);
        expect(foreign.containsKey('title'), isFalse);
        expect(foreign.containsKey('chunks'), isFalse);
        expect(foreign.toString(), isNot(contains('Secret')));
        expect(foreign.toString(), isNot(contains('Other Student')));
      });

      test('still reads the current student\'s source by id', () async {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({'sourceId': 's1'});

        expect(result['success'], isTrue);
        expect(result['title'], 'Math Textbook');
      });

      test('denies a source with no owner when a student is current',
          () async {
        sourceRepo.add(_source('legacy-1', 'Legacy', studentId: ''));
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({'sourceId': 'legacy-1'});

        expect(result, {'error': 'Source not found: legacy-1'});
      });

      test('reports the id read failure instead of a missing source',
          () async {
        // An unresolvable student id is a read error, not evidence that the
        // source is missing: the model must retry or report the failure
        // rather than tell the student their material is gone (#3967).
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: FakeStudentIdService(''),
        );
        final result = await tool.execute({'sourceId': 's1'});

        expect(result['success'], isFalse);
        expect(result['error'], contains('student id'));
        expect('${result['error']}', isNot(contains('Source not found')));
      });

      test('parses pageCount from extractionMeta', () async {
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({'sourceId': 's1'});

        expect(result['pageCount'], 9);
      });

      test('omits pageCount when extractionMeta is absent', () async {
        sourceRepo = FakeSourceRepository()
          ..add(_source('bare', 'Bare', chunks: ''));
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({'sourceId': 'bare'});

        expect(result['success'], isTrue);
        expect(result.containsKey('pageCount'), isFalse);
        expect(result['chunkCount'], 0);
      });

      // #2026 acceptance: chunks:'' + extractedText:'abc' must not read
      // back as an empty successful read.
      test('reads legacy extractedText-only source as a single chunk (#2026)', () async {
        sourceRepo = FakeSourceRepository()
          ..add(_source(
            'legacy',
            'Legacy',
            chunks: '',
            extractedText: 'abc legacy material',
          ));
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({'sourceId': 'legacy'});

        expect(result['success'], isTrue);
        expect(result['chunkCount'], 1);
        expect(result['totalMatched'], 1);
        final chunks = result['chunks'] as List;
        expect(chunks.length, 1);
        expect(chunks[0]['chunkIndex'], 0);
        expect(chunks[0]['text'], contains('abc'));

        final single = await tool.execute({
          'sourceId': 'legacy',
          'chunkIndex': 0,
        });
        expect(single['success'], isTrue);
        expect((single['chunks'] as List)[0]['text'], contains('abc'));
      });

      test('chunked source reads its chunks, not the extractedText fallback', () async {
        sourceRepo = FakeSourceRepository()
          ..add(_source(
            'chunked',
            'Chunked',
            chunks: _chunksJson([
              ..._chunkJson(0, 1, 2, 'real chunk text'),
            ]),
            extractedText: 'fallback extracted text',
          ));
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({'sourceId': 'chunked'});

        expect(result['success'], isTrue);
        expect(result['chunkCount'], 1);
        expect((result['chunks'] as List)[0]['text'], 'real chunk text');
      });

      test('gracefully handles malformed chunks JSON', () async {
        sourceRepo = FakeSourceRepository()
          ..add(_source('corrupt', 'Corrupt', chunks: 'not valid json'));
        final tool = ReadSourceContentTool(
          sourceRepo: sourceRepo,
          studentIdService: studentIdService,
        );
        final result = await tool.execute({'sourceId': 'corrupt'});

        expect(result['success'], isTrue);
        expect(result['chunkCount'], 0);
        expect(result['chunks'], isEmpty);
      });
    });
  });
}
