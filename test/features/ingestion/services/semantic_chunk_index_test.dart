import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_embeddings_service.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/features/ingestion/services/semantic_chunk_index.dart';

/// Hand-written fake (no mockito/mocktail) — AGENTS.md.
class FakeEmbeddingService extends EmbeddingService {
  final Map<String, List<double>> vectorsByText;
  final bool alwaysFail;
  int calls = 0;

  FakeEmbeddingService({
    this.vectorsByText = const {},
    this.alwaysFail = false,
  }) : super(apiKey: 'test-key');

  @override
  Future<Result<List<double>>> embed({
    required String text,
    required String modelId,
  }) async {
    calls++;
    if (alwaysFail) return Result.failure('simulated embed failure');
    final vector = vectorsByText[text];
    if (vector != null) return Result.success(vector);
    // Default deterministic vector so unmapped texts still embed.
    return Result.success(const [1.0, 0.0]);
  }
}

String _chunksJson(List<Map<String, dynamic>> chunks) {
  final parts = chunks
      .map((c) =>
          '{"chunkIndex":${c['chunkIndex']},"text":"${c['text']}"}')
      .join(',');
  return '[$parts]';
}

Source _source(String id, List<Map<String, dynamic>> chunks) => Source(
      id: id,
      title: 'Title $id',
      type: SourceType.pdf,
      studentId: 'stu-1',
      chunks: _chunksJson(chunks),
    );

void main() {
  group('SemanticChunkIndex.cosineSimilarity', () {
    test('identical vectors score ~1', () {
      expect(
        SemanticChunkIndex.cosineSimilarity([1.0, 0.0], [1.0, 0.0]),
        closeTo(1.0, 1e-9),
      );
    });

    test('orthogonal vectors score 0', () {
      expect(
        SemanticChunkIndex.cosineSimilarity([1.0, 0.0], [0.0, 1.0]),
        closeTo(0.0, 1e-9),
      );
    });

    test('dimension mismatch scores 0 instead of throwing', () {
      expect(SemanticChunkIndex.cosineSimilarity([1.0], [1.0, 2.0]), 0.0);
    });

    test('empty and zero-norm vectors score 0', () {
      expect(SemanticChunkIndex.cosineSimilarity([], [1.0]), 0.0);
      expect(SemanticChunkIndex.cosineSimilarity([0.0, 0.0], [1.0, 0.0]), 0.0);
    });
  });

  group('putEmbedding validation', () {
    test('rejects empty sourceId with non-empty error', () async {
      final index = SemanticChunkIndex();
      final result = await index.putEmbedding('', 0, const [1.0]);
      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('rejects empty vector with non-empty error', () async {
      final index = SemanticChunkIndex();
      final result = await index.putEmbedding('s', 0, const []);
      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('stores and retrieves via embeddingFor', () async {
      final index = SemanticChunkIndex();
      final put = await index.putEmbedding('s', 2, const [0.5, 0.5]);
      expect(put.isSuccess, isTrue);
      expect(index.embeddingFor('s', 2), [0.5, 0.5]);
      expect(index.hasEmbeddings, isTrue);
      expect(index.embeddingFor('s', 99), isNull);
    });
  });

  group('indexSourceChunks (chunked at ingest)', () {
    test('embeds each chunk individually and persists vectors', () async {
      final service = FakeEmbeddingService(vectorsByText: {
        'alpha text': [1.0, 0.0],
        'beta text': [0.0, 1.0],
      });
      final tasks = LlmTaskManager();
      final meter = LlmUsageMeter();
      final index = SemanticChunkIndex(
        embeddingService: service,
        taskManager: tasks,
        usageMeter: meter,
      );
      final source = _source('src-1', [
        {'chunkIndex': 0, 'text': 'alpha text'},
        {'chunkIndex': 1, 'text': 'beta text'},
      ]);
      final result = await index.indexSourceChunks(source);
      expect(result.isSuccess, isTrue);
      expect(result.data, 2);
      // Chunked: one embed call per chunk.
      expect(service.calls, 2);
      expect(index.embeddingFor('src-1', 0), [1.0, 0.0]);
      expect(index.embeddingFor('src-1', 1), [0.0, 1.0]);
    });

    test('metering records embedding spend on task manager and usage meter',
        () async {
      final service = FakeEmbeddingService(vectorsByText: {
        'alpha text': [1.0, 0.0],
      });
      final tasks = LlmTaskManager();
      final meter = LlmUsageMeter();
      final index = SemanticChunkIndex(
        embeddingService: service,
        taskManager: tasks,
        usageMeter: meter,
      );
      final source = _source('src-1', [
        {'chunkIndex': 0, 'text': 'alpha text'},
      ]);
      await index.indexSourceChunks(source);
      // Behavioral: embedding spend is now visible (previously invisible).
      expect(
        tasks.tasks.any((t) => t.feature == 'embeddings'),
        isTrue,
      );
      final byType = meter.getTotalTokensPerTaskType();
      expect(byType['embeddings'] ?? 0, greaterThan(0));
    });

    test('completed embedding task carries the core-priced estimated cost',
        () async {
      final service = FakeEmbeddingService(vectorsByText: {
        'alpha text': [1.0, 0.0],
      });
      final tasks = LlmTaskManager();
      final index = SemanticChunkIndex(
        embeddingService: service,
        taskManager: tasks,
      );
      final source = _source('src-1', [
        {'chunkIndex': 0, 'text': 'alpha text'},
      ]);
      await index.indexSourceChunks(source);
      final task =
          tasks.tasks.singleWhere((t) => t.feature == 'embeddings');
      // inputTokens heuristic is text.length ~/ 4 ('alpha text' -> 2); the
      // cost must match the core pricing config exactly (no settings import).
      final expected = const TokenPricingConfig().calculateTotalCost(2, 0, 0);
      expect(task.tokensUsed, 2);
      expect(task.estimatedCost, expected);
      expect(task.estimatedCost, greaterThan(0));
    });

    test('returns failure when no embedding service is wired', () async {
      final index = SemanticChunkIndex();
      final source = _source('src-1', [
        {'chunkIndex': 0, 'text': 'alpha text'},
      ]);
      final result = await index.indexSourceChunks(source);
      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('returns failure when every chunk embed fails', () async {
      final service = FakeEmbeddingService(alwaysFail: true);
      final index = SemanticChunkIndex(embeddingService: service);
      final source = _source('src-1', [
        {'chunkIndex': 0, 'text': 'alpha text'},
      ]);
      final result = await index.indexSourceChunks(source);
      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
      expect(index.hasEmbeddings, isFalse);
    });

    test('skips blank chunks and succeeds with zero when nothing to index',
        () async {
      final service = FakeEmbeddingService();
      final index = SemanticChunkIndex(embeddingService: service);
      final source = _source('src-empty', []);
      final result = await index.indexSourceChunks(source);
      expect(result.isSuccess, isTrue);
      expect(result.data, 0);
      expect(service.calls, 0);
    });
  });

  group('embedQuery', () {
    test('rejects empty query with non-empty error', () async {
      final index = SemanticChunkIndex(
        embeddingService: FakeEmbeddingService(),
      );
      final result = await index.embedQuery('   ');
      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('fails when service unavailable', () async {
      final index = SemanticChunkIndex();
      final result = await index.embedQuery('hello');
      expect(result.isFailure, isTrue);
    });

    test('meters query embeds under the embeddings task type', () async {
      final service = FakeEmbeddingService(vectorsByText: {
        'hello': [0.0, 1.0],
      });
      final meter = LlmUsageMeter();
      final index = SemanticChunkIndex(
        embeddingService: service,
        usageMeter: meter,
      );
      final result = await index.embedQuery('hello');
      expect(result.isSuccess, isTrue);
      expect(result.data, [0.0, 1.0]);
      expect(meter.getTotalTokensPerTaskType()['embeddings'] ?? 0,
          greaterThan(0));
    });
  });

  group('removeForSource', () {
    test('removes only the matching source vectors', () async {
      final index = SemanticChunkIndex();
      await index.putEmbedding('a', 0, const [1.0]);
      await index.putEmbedding('b', 0, const [0.5]);
      final result = await index.removeForSource('a');
      expect(result.isSuccess, isTrue);
      expect(index.embeddingFor('a', 0), isNull);
      expect(index.embeddingFor('b', 0), isNotNull);
    });

    test('rejects empty sourceId', () async {
      final index = SemanticChunkIndex();
      final result = await index.removeForSource('');
      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });
  });
}
