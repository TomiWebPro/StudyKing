import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_embeddings_service.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/services/semantic_chunk_index.dart';

/// Hand-written fake HTTP client (no mockito/mocktail) - AGENTS.md.
class _FakeHttpClient extends http.BaseClient {
  Future<http.Response> Function(http.Request)? handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final req = request is http.Request
        ? request
        : http.Request(request.method, request.url)
          ..headers.addAll(request.headers);
    final response = await handler!(req);
    return http.StreamedResponse(
      Stream.fromIterable([utf8.encode(response.body)]),
      response.statusCode,
      contentLength: response.contentLength,
      headers: response.headers,
    );
  }
}

/// Hand-written fake (no mockito/mocktail) — AGENTS.md.
class FakeEmbeddingService extends EmbeddingService {
  final Map<String, List<double>> vectorsByText;
  final bool alwaysFail;
  final bool alwaysThrow;
  int calls = 0;
  String? lastModelId;

  /// When set, every embed waits for this future - a test can hold a chunk
  /// embed in flight while it runs another operation.
  Completer<void>? gate;

  /// Completed when the first embed call starts, so a test can await the
  /// in-flight window deterministically.
  Completer<void>? started;

  FakeEmbeddingService({
    this.vectorsByText = const {},
    this.alwaysFail = false,
    this.alwaysThrow = false,
  }) : super(apiKey: 'test-key');

  @override
  Future<Result<List<double>>> embed({
    required String text,
    required String modelId,
  }) async {
    calls++;
    lastModelId = modelId;
    final started = this.started;
    if (started != null && !started.isCompleted) started.complete();
    final gate = this.gate;
    if (gate != null) await gate.future;
    if (alwaysThrow) throw StateError('simulated embed throw');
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

  group('diagnostic getters', () {
    test('embeddingModelId, canSearchSemantically and embeddingCount', () {
      final bare = SemanticChunkIndex(embeddingModelId: 'emb-model');
      expect(bare.embeddingModelId, 'emb-model');
      expect(bare.canSearchSemantically, isFalse);
      expect(bare.embeddingCount, 0);
      expect(bare.hasEmbeddings, isFalse);

      final wired = SemanticChunkIndex(
        embeddingService: FakeEmbeddingService(),
        initialEmbeddings: {
          's:0': [1.0],
        },
      );
      expect(wired.canSearchSemantically, isTrue);
      expect(wired.embeddingCount, 1);
      expect(
        SemanticChunkIndex().embeddingModelId,
        SemanticChunkIndex.defaultEmbeddingModelId,
      );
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

    test('propagates a persist failure instead of reporting success',
        () async {
      final index = SemanticChunkIndex(
        persist: (key, value) async => throw StateError('disk full'),
      );
      final result = await index.putEmbedding('s1', 0, const [1.0, 0.0]);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('disk full'));
      // The vector is not exposed in memory when it may vanish on restart.
      expect(index.embeddingFor('s1', 0), isNull);
      expect(index.hasEmbeddings, isFalse);
    });

    test('embeddingFor hides vectors stored by another model', () async {
      final index = SemanticChunkIndex(
        embeddingModelId: 'new-model',
        initialEmbeddings: {
          'legacy:0': [0.5],
        },
      );
      await index.putEmbedding('s1', 0, const [1.0, 0.0], modelId: 'old-model');
      // No model filter: the raw vector is still readable (diagnostics).
      expect(index.embeddingFor('s1', 0), [1.0, 0.0]);
      // A query embedded by another model must never be compared with it:
      // same dimension would give meaningless similarity.
      expect(index.embeddingFor('s1', 0, modelId: 'new-model'), isNull);
      expect(index.embeddingFor('s1', 0, modelId: 'old-model'), [1.0, 0.0]);
      // Empty model id means "no filter" (legacy callers).
      expect(index.embeddingFor('s1', 0, modelId: ''), [1.0, 0.0]);
      // A row without a recorded model id is unknown, not a mismatch.
      expect(index.embeddingFor('legacy', 0, modelId: 'new-model'), [0.5]);
    });
  });

  group('indexSourceChunks (chunked at ingest)', () {
    test('embeds each chunk individually and persists vectors', () async {
      final service = FakeEmbeddingService(vectorsByText: {
        'alpha text': [1.0, 0.0],
        'beta text': [0.0, 1.0],
      });
      final tasks = LlmTaskManager();
      final index = SemanticChunkIndex(
        embeddingService: service,
        taskManager: tasks,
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

    test('re-indexing a source replaces its vectors (no stale positions)',
        () async {
      final service = FakeEmbeddingService(vectorsByText: {
        'old a': [1.0, 0.0],
        'old b': [0.0, 1.0],
        'old c': [0.5, 0.5],
        'old d': [0.2, 0.9],
        'new a': [0.9, 0.1],
        'new b': [0.1, 0.9],
      });
      final index = SemanticChunkIndex(embeddingService: service);
      await index.indexSourceChunks(_source('src-1', [
        {'chunkIndex': 0, 'text': 'old a'},
        {'chunkIndex': 1, 'text': 'old b'},
        {'chunkIndex': 2, 'text': 'old c'},
        {'chunkIndex': 3, 'text': 'old d'},
      ]));
      expect(index.embeddingCount, 4);

      // Re-extraction produced fewer chunks: the positional rows 2 and 3
      // must be gone or new text would be ranked with the old vector.
      await index.indexSourceChunks(_source('src-1', [
        {'chunkIndex': 0, 'text': 'new a'},
        {'chunkIndex': 1, 'text': 'new b'},
      ]));
      expect(index.embeddingCount, 2);
      expect(index.embeddingFor('src-1', 2), isNull);
      expect(index.embeddingFor('src-1', 3), isNull);
      expect(index.embeddingFor('src-1', 0), [0.9, 0.1]);
    });

    test('records the embedding task on the task manager', () async {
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
      // Behavioral: embedding work is now visible in the portal (previously
      // invisible). Token accounting belongs to EmbeddingService, so the
      // index must not add a usage entry of its own.
      final task = tasks.tasks.singleWhere((t) => t.feature == 'embeddings');
      expect(task.status, LlmTaskStatus.done);
      expect(task.tokensUsed, greaterThan(0));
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

    test('passes an explicit embedding model id through to the service',
        () async {
      final service = FakeEmbeddingService(vectorsByText: {
        'alpha text': [1.0, 0.0],
      });
      final index = SemanticChunkIndex(embeddingService: service);
      final source = _source('src-1', [
        {'chunkIndex': 0, 'text': 'alpha text'},
      ]);
      final result = await index.indexSourceChunks(
        source,
        embeddingModelId: 'custom-emb',
      );
      expect(result.isSuccess, isTrue);
      expect(service.lastModelId, 'custom-emb');

      // Empty override falls back to the configured default model.
      await index.indexSourceChunks(source, embeddingModelId: '');
      expect(
        service.lastModelId,
        SemanticChunkIndex.defaultEmbeddingModelId,
      );
    });

    test('logs and fails when storing a chunk vector is rejected', () async {
      final service = FakeEmbeddingService(vectorsByText: {
        'alpha text': [1.0, 0.0],
      });
      // Persistence rejects every write: the embed succeeds but the vector
      // cannot be stored, so indexing reports failure instead of success.
      final index = SemanticChunkIndex(
        embeddingService: service,
        persist: (key, value) async => throw StateError('disk full'),
      );
      final source = _source('src-1', [
        {'chunkIndex': 0, 'text': 'alpha text'},
      ]);
      final result = await index.indexSourceChunks(source);
      expect(result.isFailure, isTrue);
      expect(service.calls, 1);
      expect(index.hasEmbeddings, isFalse);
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

    test('tracks query embeds on the task manager', () async {
      final service = FakeEmbeddingService(vectorsByText: {
        'hello': [0.0, 1.0],
      });
      final tasks = LlmTaskManager();
      final index = SemanticChunkIndex(
        embeddingService: service,
        taskManager: tasks,
      );
      final result = await index.embedQuery('hello');
      expect(result.isSuccess, isTrue);
      expect(result.data, [0.0, 1.0]);
      final task = tasks.tasks.singleWhere((t) => t.feature == 'embeddings');
      expect(task.status, LlmTaskStatus.done);
    });

    test('records exactly one usage entry per embed (service owns accounting)',
        () async {
      final client = _FakeHttpClient();
      client.handler = (_) async => http.Response(
            jsonEncode({
              'data': [
                {'embedding': [0.1, 0.2]}
              ],
              'usage': {'prompt_tokens': 7, 'total_tokens': 7},
            }),
            200,
            headers: {'Content-Type': 'application/json'},
          );
      final meter = LlmUsageMeter();
      addTearDown(meter.dispose);
      final service = EmbeddingService(
        apiKey: 'key',
        httpClient: client,
        usageMeter: meter,
      );
      final index = SemanticChunkIndex(
        embeddingService: service,
        taskManager: LlmTaskManager(),
      );

      final result = await index.embedQuery('hello world');

      expect(result.isSuccess, isTrue);
      final records = meter.getRecords();
      // The index used to record a second, heuristic (len ~/ 4) entry for the
      // same embed on top of the service's provider-reported one.
      expect(records, hasLength(1));
      expect(records.single.inputTokens, 7);
      expect(meter.getTotalTokensPerTaskType()['embeddings'], 7);
    });

    test('passes an explicit embedding model id through to the service',
        () async {
      final service = FakeEmbeddingService();
      final index = SemanticChunkIndex(embeddingService: service);
      final result = await index.embedQuery(
        'hello',
        embeddingModelId: 'query-emb',
      );
      expect(result.isSuccess, isTrue);
      expect(service.lastModelId, 'query-emb');
    });

    test('failing embed marks the metering task failed', () async {
      final tasks = LlmTaskManager();
      final index = SemanticChunkIndex(
        embeddingService: FakeEmbeddingService(alwaysFail: true),
        taskManager: tasks,
      );
      final result = await index.embedQuery('hello');
      expect(result.isFailure, isTrue);
      final task =
          tasks.tasks.singleWhere((t) => t.feature == 'embeddings');
      expect(task.status, LlmTaskStatus.failed);
      expect(task.error, contains('simulated embed failure'));
    });

    test('empty embedding vector fails the task and the query', () async {
      final tasks = LlmTaskManager();
      final index = SemanticChunkIndex(
        embeddingService: FakeEmbeddingService(vectorsByText: {
          'hello': [],
        }),
        taskManager: tasks,
      );
      final result = await index.embedQuery('hello');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('empty'));
      final task =
          tasks.tasks.singleWhere((t) => t.feature == 'embeddings');
      expect(task.status, LlmTaskStatus.failed);
      expect(task.error, contains('empty'));
    });

    test('throwing embed service fails the task instead of propagating',
        () async {
      final tasks = LlmTaskManager();
      final index = SemanticChunkIndex(
        embeddingService: FakeEmbeddingService(alwaysThrow: true),
        taskManager: tasks,
      );
      final result = await index.embedQuery('hello');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('simulated embed throw'));
      final task =
          tasks.tasks.singleWhere((t) => t.feature == 'embeddings');
      expect(task.status, LlmTaskStatus.failed);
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

  group('Hive-backed persistence', () {
    late Directory hiveDir;

    setUp(() async {
      hiveDir = await Directory.systemTemp.createTemp('semantic_index_test_');
      Hive.init(hiveDir.path);
      FlutterSecureStorage.setMockInitialValues({});
    });

    tearDown(() async {
      await HiveInitializer.closeAll();
      if (hiveDir.existsSync()) {
        await hiveDir.delete(recursive: true);
      }
    });

    test('init loads persisted vectors and skips malformed rows', () async {
      final box = await HiveInitializer.box<dynamic>(
        HiveBoxNames.chunkEmbeddings,
      );
      await box.put('s1:0', {
        'sourceId': 's1',
        'chunkIndex': 0,
        'embedding': [1.0, 0.0],
        'modelId': 'm1',
      });
      await box.put('bad:0', {'oops': true});
      await box.put('junk', 'not-a-map');

      final index = SemanticChunkIndex();
      final result = await index.init();
      expect(result.isSuccess, isTrue);
      expect(index.embeddingFor('s1', 0), [1.0, 0.0]);
      expect(index.embeddingCount, 1);
    });

    test('putEmbedding persists to the box and removeForSource deletes it',
        () async {
      final index = SemanticChunkIndex();
      expect((await index.init()).isSuccess, isTrue);

      await index.putEmbedding('s9', 3, const [0.25, 0.75]);
      final box = Hive.box<dynamic>(HiveBoxNames.chunkEmbeddings);
      expect(box.get('s9:3'), isNotNull);

      final removed = await index.removeForSource('s9');
      expect(removed.isSuccess, isTrue);
      expect(index.embeddingFor('s9', 3), isNull);
      expect(box.get('s9:3'), isNull);
    });

    test('re-indexing deletes stale rows from the box', () async {
      final service = FakeEmbeddingService(vectorsByText: {
        'a': [1.0, 0.0],
        'b': [0.0, 1.0],
        'c': [0.5, 0.5],
        'd': [0.2, 0.9],
      });
      final index = SemanticChunkIndex(embeddingService: service);
      expect((await index.init()).isSuccess, isTrue);
      final box = Hive.box<dynamic>(HiveBoxNames.chunkEmbeddings);
      await index.indexSourceChunks(_source('s1', [
        {'chunkIndex': 0, 'text': 'a'},
        {'chunkIndex': 1, 'text': 'b'},
        {'chunkIndex': 2, 'text': 'c'},
        {'chunkIndex': 3, 'text': 'd'},
      ]));
      expect(
        box.keys.where((k) => '$k'.startsWith('s1:')).toSet(),
        {'s1:0', 's1:1', 's1:2', 's1:3'},
      );

      await index.indexSourceChunks(_source('s1', [
        {'chunkIndex': 0, 'text': 'a'},
        {'chunkIndex': 1, 'text': 'b'},
      ]));
      // Persisted rows match exactly the current chunk indices: nothing
      // from the longer old extraction survives in the box or its backups.
      expect(
        box.keys.where((k) => '$k'.startsWith('s1:')).toSet(),
        {'s1:0', 's1:1'},
      );
    });

    test(
        'delete during in-flight indexSourceChunks leaves no orphaned rows',
        () async {
      // PROBE3 convergence: a source is deleted while chunk 0 of its
      // re-index is still embedding. The in-flight run must not write the
      // deleted source's vectors afterwards - not to memory, not to the box
      // (and therefore not to any backup of it).
      final gate = Completer<void>();
      final started = Completer<void>();
      final service = FakeEmbeddingService(vectorsByText: {
        'a': [1.0, 0.0],
        'b': [0.0, 1.0],
      })
        ..gate = gate
        ..started = started;
      final index = SemanticChunkIndex(embeddingService: service);
      expect((await index.init()).isSuccess, isTrue);
      HiveInitializer.registerAdapters();
      final repo = SourceRepository(semanticIndex: index);
      expect((await repo.init()).isSuccess, isTrue);
      final source = _source('src-del', [
        {'chunkIndex': 0, 'text': 'a'},
        {'chunkIndex': 1, 'text': 'b'},
      ]);
      expect((await repo.create(source)).isSuccess, isTrue);

      final indexing = index.indexSourceChunks(source);
      await started.future; // chunk 0's embed is now in flight
      final deleted = await repo.delete('src-del');
      expect(deleted.isSuccess, isTrue);

      gate.complete();
      final indexed = await indexing;
      // The delete wins: the superseded run is a failure, not a success.
      expect(indexed.isFailure, isTrue);

      final box = Hive.box<dynamic>(HiveBoxNames.chunkEmbeddings);
      expect(index.embeddingCount, 0);
      expect(box.keys.where((k) => '$k'.startsWith('src-del:')), isEmpty);
      final sources = await repo.getAll();
      expect(sources.data!.where((s) => s.id == 'src-del'), isEmpty);
    });

    test('removeForSource deletes persisted rows not loaded in memory',
        () async {
      final index = SemanticChunkIndex();
      expect((await index.init()).isSuccess, isTrue);
      final box = Hive.box<dynamic>(HiveBoxNames.chunkEmbeddings);
      // A row written by another instance after this index loaded: it is not
      // in memory, but it must still be deleted from the box.
      await box.put('orphan:7', {
        'sourceId': 'orphan',
        'chunkIndex': 7,
        'embedding': [1.0],
        'modelId': 'm1',
      });
      final removed = await index.removeForSource('orphan');
      expect(removed.isSuccess, isTrue);
      expect(box.get('orphan:7'), isNull);
    });

    test(
        'removeForSource awaits a pending init and deletes the rows it loads',
        () async {
      final box = await HiveInitializer.box<dynamic>(
        HiveBoxNames.chunkEmbeddings,
      );
      await box.put('src-1:0', {
        'sourceId': 'src-1',
        'chunkIndex': 0,
        'embedding': [1.0, 0.0],
        'modelId': 'm1',
      });

      final index = SemanticChunkIndex();
      // Eager provider start: init is in flight but not awaited.
      final initFuture = index.init();
      final removed = await index.removeForSource('src-1');
      expect(removed.isSuccess, isTrue);
      expect((await initFuture).isSuccess, isTrue);

      // The row is gone from disk and was not resurrected into memory by the
      // load that finished after the delete request.
      expect(box.get('src-1:0'), isNull);
      expect(index.embeddingFor('src-1', 0), isNull);
      expect(index.embeddingCount, 0);
    });

    test(
        'putEmbedding awaits a pending init and persists before exposing',
        () async {
      final box = await HiveInitializer.box<dynamic>(
        HiveBoxNames.chunkEmbeddings,
      );
      await box.put('src-old:0', {
        'sourceId': 'src-old',
        'chunkIndex': 0,
        'embedding': [1.0, 0.0],
        'modelId': 'm1',
      });

      final index = SemanticChunkIndex();
      final initFuture = index.init();
      final put = await index.putEmbedding(
        'src-new',
        0,
        const [0.0, 1.0],
        modelId: 'm2',
      );
      expect(put.isSuccess, isTrue);
      expect((await initFuture).isSuccess, isTrue);

      // Persisted in the box, not only exposed in memory.
      expect(box.get('src-new:0'), isNotNull);
      expect(index.embeddingFor('src-new', 0), [0.0, 1.0]);
    });

    test('concurrent init calls share one box open', () async {
      final index = SemanticChunkIndex();
      final first = index.init();
      final second = index.init();
      expect(identical(first, second), isTrue);
      expect((await first).isSuccess, isTrue);
      expect((await second).isSuccess, isTrue);
    });

    test('putEmbedding and removeForSource fail when init failed', () async {
      // Force an init failure the same way as the vault-key test: open the
      // encrypted box, close it, then swap the stored key so reopening fails.
      final box = await HiveInitializer.box<dynamic>(
        HiveBoxNames.chunkEmbeddings,
      );
      await box.put('src-1:0', {
        'sourceId': 'src-1',
        'chunkIndex': 0,
        'embedding': [1.0],
        'modelId': 'm1',
      });
      await HiveInitializer.closeAll();

      const storage = FlutterSecureStorage();
      const name = 'studyking_data_key_v1';
      final original = await storage.read(key: name);
      expect(original, isNotNull);
      await storage.write(
        key: name,
        value: base64Encode(Hive.generateSecureKey()),
      );

      final index = SemanticChunkIndex();
      final init = await index.init();
      expect(init.isFailure, isTrue);

      final put = await index.putEmbedding('s1', 0, const [1.0]);
      expect(put.isFailure, isTrue);
      expect(put.error, isNotEmpty);
      expect(index.embeddingFor('s1', 0), isNull);

      final removed = await index.removeForSource('src-1');
      expect(removed.isFailure, isTrue);
      expect(removed.error, isNotEmpty);

      if (original != null) {
        await storage.write(key: name, value: original);
      }
    });

    test('init returns failure when the vault key no longer matches',
        () async {      // Provision an encrypted box with the generated key (same pattern as
      // hive_encryption_test), close everything, then swap the stored key:
      // reopening the encrypted box must fail instead of truncating it.
      final box = await HiveInitializer.box<dynamic>(
        HiveBoxNames.chunkEmbeddings,
      );
      await box.put('probe', 'value');
      await HiveInitializer.closeAll();

      const storage = FlutterSecureStorage();
      const name = 'studyking_data_key_v1';
      final original = await storage.read(key: name);
      expect(original, isNotNull);
      await storage.write(
        key: name,
        value: base64Encode(Hive.generateSecureKey()),
      );

      final index = SemanticChunkIndex();
      final result = await index.init();
      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);

      if (original != null) {
        await storage.write(key: name, value: original);
      }
    });
  });
}
