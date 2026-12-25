import 'dart:async';
import 'dart:math' as math;

import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_embeddings_service.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/ingestion/data/models/chunk_embedding.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';

/// Hive-backed store + embedding driver for semantic chunk retrieval.
///
/// Chunked at ingest: [indexSourceChunks] embeds each chunk of a [Source]
/// individually via [EmbeddingService] and persists the vectors keyed by
/// `<sourceId>:<chunkIndex>` so [SourceRepository.searchChunks] can rank by
/// cosine similarity. Every embed (chunk or query) runs as an
/// [LlmTaskManager] task under [PrepCategory.embeddings] so embedding work is
/// visible in the task-manager portal. Token accounting stays with
/// [EmbeddingService], the single owner that sees the provider-reported
/// usage; this index never records a second, estimated entry.
///
/// All I/O methods return [Result]; pure helpers ([cosineSimilarity],
/// [embeddingFor], [hasEmbeddings]) return plain values.
class SemanticChunkIndex {
  static final Logger _logger = const Logger('SemanticChunkIndex');

  /// Feature string recorded on tasks/usage for embedding spend.
  static const String embeddingsFeature = 'embeddings';

  /// Task-type key recorded on usage (matches [PrepCategory.embeddings]).
  static const String embeddingsTaskType = 'embeddings';

  /// Default embedding model when the caller does not specify one.
  static const String defaultEmbeddingModelId = 'text-embedding-3-small';

  final EmbeddingService? _embeddingService;
  final LlmTaskManager? _taskManager;
  final String _embeddingModelId;

  final Map<String, List<double>> _embeddings = {};
  final Map<String, String> _modelIds = {};
  Box<dynamic>? _box;

  /// The one in-flight or completed [init] call.
  ///
  /// Memoized so concurrent callers (the eager provider start plus any
  /// put/remove that arrives while the box is still opening) share a single
  /// box open and a single [_loadFromBox] - otherwise a delete or a write
  /// could run against a half-initialized store and be silently skipped,
  /// and a later load could resurrect rows that were already deleted.
  Future<Result<void>>? _initFuture;

  /// Persistence seam: replaces the Hive box write so storage failures can
  /// be simulated with a hand-written fake (AGENTS.md: no mocking framework).
  final Future<void> Function(String key, Map<String, dynamic> value)? _persist;

  /// Per-source epoch, bumped by every [removeForSource].
  ///
  /// [indexSourceChunks] captures the epoch after its own initial clear and
  /// stops as soon as it advances: a delete (or a competing re-index) that
  /// ran meanwhile wins, so no vector for the removed source is written
  /// afterwards - not to memory and not to the box or its backups.
  final Map<String, int> _sourceEpoch = {};

  /// Tail of the serialized operation chain per source id.
  ///
  /// Writes and deletes for one source run one at a time, so a
  /// [putEmbedding] awaiting its box write can never complete after a
  /// concurrent [removeForSource] and resurrect a deleted row.
  final Map<String, Future<void>> _sourceTail = {};

  int _epochOf(String sourceId) => _sourceEpoch[sourceId] ?? 0;

  Future<T> _serializedForSource<T>(
    String sourceId,
    Future<T> Function() action,
  ) async {
    final previous = _sourceTail[sourceId] ?? Future<void>.value();
    final completer = Completer<void>();
    _sourceTail[sourceId] = completer.future;
    try {
      await previous;
      return await action();
    } finally {
      if (identical(_sourceTail[sourceId], completer.future)) {
        // The chain entry is this operation's own tail; the future is
        // completed right below, so nothing waits on the returned handle.
        unawaited(_sourceTail.remove(sourceId));
      }
      completer.complete();
    }
  }

  SemanticChunkIndex({
    EmbeddingService? embeddingService,
    LlmTaskManager? taskManager,
    String embeddingModelId = defaultEmbeddingModelId,
    Map<String, List<double>>? initialEmbeddings,
    Future<void> Function(String key, Map<String, dynamic> value)? persist,
  })  : _embeddingService = embeddingService,
        _taskManager = taskManager,
        _embeddingModelId = embeddingModelId.isNotEmpty
            ? embeddingModelId
            : defaultEmbeddingModelId,
        _persist = persist {
    if (initialEmbeddings != null) {
      _embeddings.addAll(initialEmbeddings);
    }
  }

  /// Embedding model id used for chunk/query embeds.
  String get embeddingModelId => _embeddingModelId;

  /// Whether any chunk vectors are stored (in-memory or loaded from Hive).
  bool get hasEmbeddings => _embeddings.isNotEmpty;

  /// Whether a semantic search can run (service + at least one vector).
  bool get canSearchSemantically =>
      _embeddingService != null && _embeddings.isNotEmpty;

  /// Number of stored chunk vectors (for tests/diagnostics).
  int get embeddingCount => _embeddings.length;

  /// Opens the Hive box and loads persisted vectors into memory.
  ///
  /// Only the first call opens the box; every later call (concurrent or
  /// after completion) gets the same future.
  Future<Result<void>> init() {
    return _initFuture ??= _openBox();
  }

  Future<Result<void>> _openBox() async {
    try {
      _box = await HiveInitializer.box<dynamic>(
        HiveBoxNames.chunkEmbeddings,
      );
      _loadFromBox();
      return Result.success(null);
    } catch (e, stack) {
      _logger.w('Failed to init chunk embedding store', e, stack);
      return Result.failure(e.toString());
    }
  }

  /// Waits for an [init] that was started (eager provider start, or a caller
  /// racing the box open) so persistence decisions never run against a
  /// half-initialized store.
  ///
  /// Returns whether this instance is in true memory-only mode: no box was
  /// ever requested (pure unit tests that never call [init]). When [init]
  /// failed the box stays closed and this returns false, so the caller
  /// reports a failure instead of a silent success.
  Future<bool> _awaitInitIfStarted() async {
    final pending = _initFuture;
    if (pending != null) {
      await pending;
    }
    final box = _box;
    if (box != null && box.isOpen) return true;
    return pending == null;
  }

  void _loadFromBox() {
    final box = _box;
    if (box == null || !box.isOpen) return;
    _embeddings.clear();
    _modelIds.clear();
    for (final entry in box.values) {
      if (entry is Map) {
        final parsed = ChunkEmbedding.tryFromJson(
          Map<String, dynamic>.from(entry),
        );
        if (parsed != null) {
          _embeddings[parsed.key] = parsed.embedding;
          _modelIds[parsed.key] = parsed.modelId;
        }
      }
    }
  }

  Future<Result<void>> _persistEntry(ChunkEmbedding entry) async {
    try {
      final persist = _persist;
      if (persist != null) {
        await persist(entry.key, entry.toJson());
        return Result.success(null);
      }
      final ready = await _awaitInitIfStarted();
      if (!ready) {
        return Result.failure(
          'Chunk embedding store unavailable: init did not open the box',
        );
      }
      final box = _box;
      if (box == null || !box.isOpen) {
        // Memory-only mode (no Hive box opened): nothing to persist.
        return Result.success(null);
      }
      await box.put(entry.key, entry.toJson());
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to persist chunk embedding ${entry.key}', e);
      return Result.failure(e.toString());
    }
  }

  /// In-memory lookup for a chunk vector (null when absent).
  ///
  /// When [modelId] is given, a stored vector produced by a different
  /// embedding model is treated as absent: comparing a query vector with a
  /// vector from another model yields meaningless similarity (same dimension)
  /// or a constant 0 (different dimension), so such rows must never rank.
  /// Rows with no recorded model id (legacy data) are kept - a mismatch must
  /// be known, not assumed.
  List<double>? embeddingFor(
    String sourceId,
    int chunkIndex, {
    String? modelId,
  }) {
    final key = ChunkEmbedding.keyFor(sourceId, chunkIndex);
    final storedModelId = _modelIds[key];
    if (modelId != null &&
        modelId.isNotEmpty &&
        storedModelId != null &&
        storedModelId.isNotEmpty &&
        storedModelId != modelId) {
      return null;
    }
    return _embeddings[key];
  }

  /// Stores a single chunk vector.
  ///
  /// Validates inputs, persists first and only then exposes the vector in
  /// memory: a storage failure is returned as a failure instead of being
  /// masked as success, so callers never count vectors that may vanish on
  /// restart.
  Future<Result<void>> putEmbedding(
    String sourceId,
    int chunkIndex,
    List<double> embedding, {
    String? modelId,
  }) async {
    if (sourceId.isEmpty) {
      return Result.failure('sourceId must not be empty');
    }
    if (embedding.isEmpty) {
      return Result.failure('embedding must not be empty');
    }
    final entry = ChunkEmbedding(
      sourceId: sourceId,
      chunkIndex: chunkIndex,
      embedding: List<double>.unmodifiable(embedding),
      modelId: (modelId != null && modelId.isNotEmpty)
          ? modelId
          : _embeddingModelId,
    );
    final epoch = _epochOf(sourceId);
    return _serializedForSource(sourceId, () async {
      // A delete (or a competing re-index) ran while this write was queued:
      // it owns the source now, so nothing may be persisted or exposed.
      if (_epochOf(sourceId) != epoch) {
        return Result.failure(
          'Source $sourceId was removed or re-indexed; embedding not stored',
        );
      }
      final persisted = await _persistEntry(entry);
      if (persisted.isFailure) {
        return persisted;
      }
      _embeddings[entry.key] = entry.embedding;
      _modelIds[entry.key] = entry.modelId;
      return Result.success(null);
    });
  }

  /// Removes all stored vectors for [sourceId] (e.g. on source re-ingest or
  /// source deletion).
  ///
  /// Every persisted row for the source is deleted, including rows that were
  /// never loaded into memory (corrupt entries skipped at load, or rows
  /// written by another index instance), so nothing survives in the Hive box
  /// or in a backup of it.
  Future<Result<void>> removeForSource(String sourceId) async {
    if (sourceId.isEmpty) {
      return Result.failure('sourceId must not be empty');
    }
    return _serializedForSource(sourceId, () async {
      // Advancing the epoch invalidates every in-flight index/write for this
      // source, including one that is only waiting on its box write.
      _sourceEpoch[sourceId] = _epochOf(sourceId) + 1;
      try {
        final ready = await _awaitInitIfStarted();
        if (!ready) {
          return Result.failure(
            'Chunk embedding store unavailable: init did not open the box',
          );
        }
        final prefix = '$sourceId:';
        final box = _box;
        final persistedKeys = <String>[
          if (box != null && box.isOpen)
            ...box.keys
                .where((k) => k is String && k.startsWith(prefix))
                .cast<String>(),
        ];
        final keySet = <String>{
          ..._embeddings.keys.where((k) => k.startsWith(prefix)),
          ...persistedKeys,
        };
        for (final key in keySet) {
          _embeddings.remove(key);
          _modelIds.remove(key);
        }
        if (box != null && box.isOpen) {
          for (final key in keySet) {
            await box.delete(key);
          }
        }
        return Result.success(null);
      } catch (e) {
        _logger.w('Failed to remove embeddings for source $sourceId', e);
        return Result.failure(e.toString());
      }
    });
  }

  /// Embeds every chunk of [source] (one [EmbeddingService.embed] call per
  /// chunk — chunked at ingest) and persists the vectors.
  ///
  /// Re-indexing replaces the source's stored vectors: existing rows for
  /// [source] are removed before embedding, so a shorter re-extraction (or a
  /// partially failed one) can never leave old positional rows pointing at
  /// different chunk text.
  ///
  /// Returns the number of chunks successfully indexed. Per-chunk failures
  /// are logged and skipped so one bad chunk never fails the whole source;
  /// when no chunk could be embedded a failure is returned (never an
  /// empty-string silent success).
  Future<Result<int>> indexSourceChunks(
    Source source, {
    String? embeddingModelId,
  }) async {
    final chunks = SourceChunk.parseWithFallback(
      source.chunks,
      source.extractedText,
    ).chunks;
    final service = _embeddingService;
    if (chunks.isNotEmpty && service == null) {
      return Result.failure('Embedding service unavailable');
    }
    final cleared = await removeForSource(source.id);
    if (cleared.isFailure) {
      return Result.failure(
        cleared.error ?? 'Failed to clear stored embeddings',
      );
    }
    if (chunks.isEmpty) {
      return Result.success(0);
    }
    // Snapshot after our own clear: any later bump means a delete (or a
    // competing re-index) took over the source, so this run must stop.
    final epoch = _epochOf(source.id);
    final modelId = (embeddingModelId != null && embeddingModelId.isNotEmpty)
        ? embeddingModelId
        : _embeddingModelId;
    var indexed = 0;
    for (final chunk in chunks) {
      if (_epochOf(source.id) != epoch) {
        return Result.failure(
          'Indexing of source ${source.id} was superseded '
          'by a delete or re-index',
        );
      }
      final text = chunk.text;
      if (text.normalized.isEmpty) continue;
      final result = await _embedAndMeter(text: text, modelId: modelId);
      if (_epochOf(source.id) != epoch) {
        // The source was deleted (or re-indexed) while this chunk was
        // embedding: stop before writing its vector.
        return Result.failure(
          'Indexing of source ${source.id} was superseded '
          'by a delete or re-index',
        );
      }
      if (result.isFailure) {
        _logger.w(
          'Failed to embed chunk ${chunk.chunkIndex} of source ${source.id}',
          result.error,
        );
        continue;
      }
      final vector = result.data;
      if (vector == null || vector.isEmpty) continue;
      final putResult = await putEmbedding(
        source.id,
        chunk.chunkIndex,
        vector,
        modelId: modelId,
      );
      if (putResult.isSuccess) {
        indexed++;
      } else if (_epochOf(source.id) != epoch) {
        return Result.failure(
          'Indexing of source ${source.id} was superseded '
          'by a delete or re-index',
        );
      } else {
        _logger.w(
          'Failed to store embedding for chunk ${chunk.chunkIndex} '
          'of source ${source.id}',
          putResult.error,
        );
      }
    }
    if (indexed == 0) {
      return Result.failure(
        'Failed to embed any chunk of source ${source.id}',
      );
    }
    return Result.success(indexed);
  }

  /// Embeds a search [query] for cosine ranking (metered).
  Future<Result<List<double>>> embedQuery(
    String query, {
    String? embeddingModelId,
  }) async {
    final service = _embeddingService;
    if (service == null) {
      return Result.failure('Embedding service unavailable');
    }
    if (query.normalized.isEmpty) {
      return Result.failure('Query must not be empty');
    }
    final modelId = (embeddingModelId != null && embeddingModelId.isNotEmpty)
        ? embeddingModelId
        : _embeddingModelId;
    return _embedAndMeter(text: query, modelId: modelId);
  }

  /// Single embed tracked as an [LlmTaskManager] task: the task is created,
  /// started and completed (or failed) so the portal shows embedding work.
  /// Token accounting is deliberately NOT recorded here - [EmbeddingService]
  /// is the single owner that records the provider-reported usage on the
  /// app-wide meter, and a second estimated entry would double-count spend.
  Future<Result<List<double>>> _embedAndMeter({
    required String text,
    required String modelId,
  }) async {
    final service = _embeddingService;
    if (service == null) {
      return Result.failure('Embedding service unavailable');
    }
    final taskId = _taskManager?.createTask(
          feature: embeddingsFeature,
          modelId: modelId,
          description: 'chunk embedding',
          taskType: PrepCategory.embeddings.taskTypeKey,
        ) ??
        '';
    if (taskId.isNotEmpty) _taskManager?.startTask(taskId);
    try {
      final result = await service.embed(text: text, modelId: modelId);
      // Token heuristic mirrors LlmService (`len ~/ 4`) so embedding spend
      // is estimated consistently with chat usage when the provider does not
      // return usage details (EmbeddingService has no usage payload).
      final inputTokens = text.length ~/ 4;
      if (result.isFailure) {
        if (taskId.isNotEmpty) {
          _taskManager?.failTask(
            taskId,
            result.error ?? 'Embedding request failed',
          );
        }
        return Result.failure(result.error ?? 'Embedding request failed');
      }
      final vector = result.data;
      if (vector == null || vector.isEmpty) {
        if (taskId.isNotEmpty) {
          _taskManager?.failTask(taskId, 'Embedding response was empty');
        }
        return Result.failure('Embedding response was empty');
      }
      if (taskId.isNotEmpty) {
        final cost =
            const TokenPricingConfig().calculateTotalCost(inputTokens, 0, 0);
        _taskManager?.completeTask(
          taskId,
          tokensUsed: inputTokens,
          estimatedCost: cost,
        );
      }
      return Result.success(vector);
    } catch (e) {
      if (taskId.isNotEmpty) {
        _taskManager?.failTask(taskId, e.toString());
      }
      _logger.w('Embedding request failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Cosine similarity in [0, 1] for non-negative embedding spaces
  /// (clamped). Returns 0 for empty vectors, dimension mismatches, or
  /// zero-norm inputs so bad rows rank last instead of crashing search.
  static double cosineSimilarity(List<double> a, List<double> b) {
    if (a.isEmpty || b.isEmpty || a.length != b.length) return 0.0;
    var dot = 0.0;
    var normA = 0.0;
    var normB = 0.0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }
    if (normA == 0.0 || normB == 0.0) return 0.0;
    final similarity = dot / (math.sqrt(normA) * math.sqrt(normB));
    if (similarity.isNaN || similarity.isInfinite) return 0.0;
    return similarity.clamp(0.0, 1.0);
  }
}
