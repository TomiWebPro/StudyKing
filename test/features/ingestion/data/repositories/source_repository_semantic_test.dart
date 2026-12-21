import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_embeddings_service.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/services/semantic_chunk_index.dart';

/// Hand-written fake embedding service (no mockito/mocktail) — AGENTS.md.
class FakeEmbeddingService extends EmbeddingService {
  final Map<String, List<double>> vectorsByText;
  final bool alwaysFail;

  FakeEmbeddingService({
    this.vectorsByText = const {},
    this.alwaysFail = false,
  }) : super(apiKey: 'test-key');

  @override
  Future<Result<List<double>>> embed({
    required String text,
    required String modelId,
  }) async {
    if (alwaysFail) return Result.failure('simulated embed failure');
    final hit = vectorsByText[text];
    if (hit != null) return Result.success(hit);
    return Result.success(const [1.0, 0.0]);
  }
}

/// In-memory [SourceRepository] with an injectable semantic index.
class TestSourceRepository extends SourceRepository {
  final Map<String, Source> _store = {};

  TestSourceRepository({super.semanticIndex});

  void add(Source source) => _store[source.id] = source;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Source source) async {
    _store[source.id] = source;
    return Result.success(null);
  }

  @override
  Future<Result<List<Source>>> getByStudent(String studentId) async =>
      Result.success(
        _store.values.where((s) => s.studentId == studentId).toList(),
      );

  @override
  Future<Result<List<Source>>> getAll() async =>
      Result.success(_store.values.toList());
}

class ThrowingSourceRepository extends TestSourceRepository {
  @override
  Future<Result<List<Source>>> getByStudent(String studentId) async {
    throw StateError('sandbox exploded');
  }
}

String _chunksJson(List<Map<String, dynamic>> chunks) =>
    jsonEncode(chunks);

void main() {
  group('SourceRepository semantic retrieval', () {
    test('substring fallback works when no semantic index is wired',
        () async {
      final repo = TestSourceRepository();
      repo.add(Source(
        id: 's1',
        title: 'Chem',
        type: SourceType.pdf,
        studentId: 'stu-1',
        subjectId: 'chem',
        chunks: _chunksJson([
          {'chunkIndex': 0, 'text': 'Aldol condensation mechanism'},
        ]),
      ));
      final result = await repo.searchChunks('aldol', 'stu-1');
      expect(result.isSuccess, isTrue);
      expect(result.data!.matches.length, 1);
      expect(result.data!.matches[0].sourceId, 's1');
    });

    test('semantic ranking wins over substring ordering', () async {
      // Chunk 0 contains the query substring; chunk 1 does not — but the
      // query vector is close to chunk 1. Semantic-first must return chunk 1
      // on top, proving cosine ranking (not substring) drives the order.
      final service = FakeEmbeddingService(vectorsByText: {
        'query about carbonyls': [0.0, 1.0],
        'aldol condensation intro': [1.0, 0.0],
        'carbonyl reactivity deep dive': [0.0, 1.0],
      });
      final index = SemanticChunkIndex(embeddingService: service);
      await index.putEmbedding('s1', 0, const [1.0, 0.0]);
      await index.putEmbedding('s1', 1, const [0.0, 1.0]);
      final repo = TestSourceRepository(semanticIndex: index);
      repo.add(Source(
        id: 's1',
        title: 'Chem',
        type: SourceType.pdf,
        studentId: 'stu-1',
        chunks: _chunksJson([
          {'chunkIndex': 0, 'text': 'aldol condensation intro'},
          {'chunkIndex': 1, 'text': 'carbonyl reactivity deep dive'},
        ]),
      ));
      final result = await repo.searchChunks(
        'query about carbonyls',
        'stu-1',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.matches, isNotEmpty);
      // Behavioral: top hit is the semantically closest chunk (index 1),
      // even though only chunk 0 contains a substring overlap.
      expect(result.data!.matches[0].chunkIndex, 1);
      expect(result.data!.mode, RetrievalMode.semantic);
      expect(result.data!.degraded, isFalse);
    });

    test('ignores stored vectors from a different embedding model',
        () async {
      // The stored chunk vector is close to the query, but it was produced by
      // an older embedding model: comparing them is meaningless, so the
      // semantic path must skip it and keep the lexical match only.
      final service = FakeEmbeddingService(vectorsByText: {
        'carbonyls': [0.0, 1.0],
      });
      final index = SemanticChunkIndex(embeddingService: service);
      await index.putEmbedding(
        's1',
        0,
        const [0.0, 1.0],
        modelId: 'legacy-model',
      );
      final repo = TestSourceRepository(semanticIndex: index);
      repo.add(Source(
        id: 's1',
        title: 'Chem',
        type: SourceType.pdf,
        studentId: 'stu-1',
        chunks: _chunksJson([
          {'chunkIndex': 0, 'text': 'carbonyls intro'},
        ]),
      ));
      final result = await repo.searchChunks('carbonyls', 'stu-1');
      expect(result.isSuccess, isTrue);
      expect(result.data!.mode, RetrievalMode.lexical);
      expect(result.data!.matches.length, 1);
      expect(result.data!.matches[0].chunkIndex, 0);
    });

    test('falls back to substring when embeddings are unavailable', () async {
      final index = SemanticChunkIndex(
        embeddingService: FakeEmbeddingService(),
      );
      // No vectors stored → semantic cannot run → substring fallback.
      final repo = TestSourceRepository(semanticIndex: index);
      repo.add(Source(
        id: 's1',
        title: 'Chem',
        type: SourceType.pdf,
        studentId: 'stu-1',
        chunks: _chunksJson([
          {'chunkIndex': 0, 'text': 'aldol condensation here'},
        ]),
      ));
      final result = await repo.searchChunks('aldol', 'stu-1');
      expect(result.isSuccess, isTrue);
      expect(result.data!.matches.length, 1);
      expect(result.data!.matches[0].chunkIndex, 0);
    });

    test('falls back to substring when query embed fails', () async {
      final index = SemanticChunkIndex(
        embeddingService: FakeEmbeddingService(alwaysFail: true),
        initialEmbeddings: {
          's1:0': [1.0, 0.0],
        },
      );
      final repo = TestSourceRepository(semanticIndex: index);
      repo.add(Source(
        id: 's1',
        title: 'Chem',
        type: SourceType.pdf,
        studentId: 'stu-1',
        chunks: _chunksJson([
          {'chunkIndex': 0, 'text': 'aldol condensation here'},
        ]),
      ));
      final result = await repo.searchChunks('aldol', 'stu-1');
      expect(result.isSuccess, isTrue);
      expect(result.data!.matches.length, 1);
      // The loss of the semantic path is never silent.
      expect(result.data!.mode, RetrievalMode.lexical);
      expect(result.data!.degraded, isTrue);
    });

    test('semantic search respects subject filter and limit', () async {
      final index = SemanticChunkIndex(
        embeddingService: FakeEmbeddingService(),
        initialEmbeddings: {
          'a:0': [1.0, 0.0],
          'b:0': [1.0, 0.0],
        },
      );
      final repo = TestSourceRepository(semanticIndex: index);
      repo.add(Source(
        id: 'a',
        title: 'Chem',
        type: SourceType.pdf,
        studentId: 'stu-1',
        subjectId: 'chem',
        chunks: _chunksJson([
          {'chunkIndex': 0, 'text': 'chunk a'},
        ]),
      ));
      repo.add(Source(
        id: 'b',
        title: 'Bio',
        type: SourceType.pdf,
        studentId: 'stu-1',
        subjectId: 'bio',
        chunks: _chunksJson([
          {'chunkIndex': 0, 'text': 'chunk b'},
        ]),
      ));
      final filtered =
          await repo.searchChunks('anything', 'stu-1', subjectId: 'bio');
      expect(filtered.isSuccess, isTrue);
      expect(filtered.data!.matches.length, 1);
      expect(filtered.data!.matches[0].sourceId, 'b');

      final limited = await repo.searchChunks('anything', 'stu-1', limit: 1);
      expect(limited.data!.matches.length, 1);
    });

    test('semantic matches below the relevance floor are not returned',
        () async {
      // Positive cosine is not relevance: [0.1, 1.0] vs [1.0, 0.0] scores
      // ~0.0995, far below the 0.35 floor, so it must not masquerade as a hit.
      final service = FakeEmbeddingService(vectorsByText: {
        'query text': [1.0, 0.0],
      });
      final index = SemanticChunkIndex(embeddingService: service);
      await index.putEmbedding('s1', 0, const [0.1, 1.0]);
      final repo = TestSourceRepository(semanticIndex: index);
      repo.add(Source(
        id: 's1',
        title: 'Chem',
        type: SourceType.pdf,
        studentId: 'stu-1',
        chunks: _chunksJson([
          {'chunkIndex': 0, 'text': 'unrelated prose'},
        ]),
      ));
      final result = await repo.searchChunks('query text', 'stu-1');
      expect(result.isSuccess, isTrue);
      expect(result.data!.matches, isEmpty);
      expect(result.data!.mode, RetrievalMode.lexical);
      expect(result.data!.degraded, isFalse);
    });

    test('hybrid mode fuses lexical and semantic matches', () async {
      final service = FakeEmbeddingService(vectorsByText: {
        'fused query': [1.0, 0.0],
      });
      final index = SemanticChunkIndex(embeddingService: service);
      await index.putEmbedding('s1', 0, const [1.0, 0.0]);
      await index.putEmbedding('s1', 2, const [0.9, 0.1]);
      final repo = TestSourceRepository(semanticIndex: index);
      repo.add(Source(
        id: 's1',
        title: 'Chem',
        type: SourceType.pdf,
        studentId: 'stu-1',
        chunks: _chunksJson([
          // Both: lexical substring and semantic vector.
          {'chunkIndex': 0, 'text': 'fused query appears here'},
          // Lexical only: no stored vector.
          {'chunkIndex': 1, 'text': 'fused query without vector'},
          // Semantic only: no substring overlap.
          {'chunkIndex': 2, 'text': 'paraphrased concept'},
        ]),
      ));
      final result = await repo.searchChunks('fused query', 'stu-1');
      expect(result.isSuccess, isTrue);
      expect(result.data!.mode, RetrievalMode.hybrid);
      expect(result.data!.degraded, isFalse);
      final indexes =
          result.data!.matches.map((m) => m.chunkIndex).toSet();
      expect(indexes, containsAll(<int>[0, 1, 2]));
      // The match found by both paths ranks first under rank fusion.
      expect(result.data!.matches.first.chunkIndex, 0);
    });

    test('query embedding runs as a task-manager task', () async {
      final tasks = LlmTaskManager();
      final index = SemanticChunkIndex(
        embeddingService: FakeEmbeddingService(),
        taskManager: tasks,
        initialEmbeddings: {
          's1:0': [1.0, 0.0],
        },
      );
      final repo = TestSourceRepository(semanticIndex: index);
      repo.add(Source(
        id: 's1',
        title: 'Chem',
        type: SourceType.pdf,
        studentId: 'stu-1',
        chunks: _chunksJson([
          {'chunkIndex': 0, 'text': 'aldol condensation here'},
        ]),
      ));
      await repo.searchChunks('aldol', 'stu-1');
      expect(tasks.tasks.any((t) => t.feature == 'embeddings'), isTrue);
    });

    test('searchChunks returns failure when loading sources throws',
        () async {
      final repo = ThrowingSourceRepository();
      final result = await repo.searchChunks('aldol', 'stu-1');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('sandbox exploded'));
    });

    test('indexChunkEmbeddings fails when no semantic index is wired',
        () async {
      final repo = TestSourceRepository();
      final result = await repo.indexChunkEmbeddings(Source(
        id: 's1',
        title: 'T',
        type: SourceType.pdf,
      ));
      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('indexChunkEmbeddings delegates chunked indexing to the index',
        () async {
      final service = FakeEmbeddingService(vectorsByText: {
        'chunk one': [1.0, 0.0],
        'chunk two': [0.0, 1.0],
      });
      final index = SemanticChunkIndex(embeddingService: service);
      final repo = TestSourceRepository(semanticIndex: index);
      final source = Source(
        id: 's1',
        title: 'Chem',
        type: SourceType.pdf,
        studentId: 'stu-1',
        chunks: _chunksJson([
          {'chunkIndex': 0, 'text': 'chunk one'},
          {'chunkIndex': 1, 'text': 'chunk two'},
        ]),
      );
      final result = await repo.indexChunkEmbeddings(source);
      expect(result.isSuccess, isTrue);
      expect(result.data, 2);
      expect(index.embeddingFor('s1', 0), [1.0, 0.0]);
      expect(index.embeddingFor('s1', 1), [0.0, 1.0]);
    });
  });
}
