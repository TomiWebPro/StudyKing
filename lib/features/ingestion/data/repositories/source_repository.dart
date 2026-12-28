import 'dart:math' show min;

import 'package:characters/characters.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/text_retrieval.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/features/ingestion/services/semantic_chunk_index.dart';

class SourceRepository extends Repository<Source> {
  SourceRepository({SemanticChunkIndex? semanticIndex})
      : _semanticIndex = semanticIndex,
        super(boxName: HiveBoxNames.sources);

  static final Logger _logger = const Logger('SourceRepository');

  /// Optional embeddings-backed index. When null (or without vectors) search
  /// degrades to the legacy normalised-substring path so existing callers
  /// keep working without an [EmbeddingService] configured.
  final SemanticChunkIndex? _semanticIndex;

  /// Wired semantic index (null when substring-only mode is active).
  SemanticChunkIndex? get semanticIndex => _semanticIndex;

  Future<Result<void>> init() async {
    return Result.capture(() async {
      await openBox(HiveBoxNames.sources);
    }, context: 'SourceRepository.init');
  }

  Future<Result<void>> _ensureReady() => ensureOpen();

  Future<Result<void>> create(Source source) async {
    // A public Result-returning method must never leak a box-open
    // exception (AGENTS.md); convert any unexpected throw here like the
    // sibling read methods do (#2413).
    try {
      final ready = await _ensureReady();
      if (ready.isFailure) {
        _logger.w('Failed to open sources box for create ${source.id}', ready.error);
        return Result.failure(ready.error);
      }
      final result = await save(source.id, source);
      if (result.isFailure) {
        _logger.w('Failed to create source ${source.id}', result.error);
      }
      return result;
    } catch (e, stack) {
      _logger.w('Failed to create source ${source.id}', e, stack);
      return Result.failure(e.toString());
    }
  }

  /// Deletes [key] and the chunk vectors stored for it.
  ///
  /// The vectors are removed first: if that fails nothing is deleted, so a
  /// source never disappears while its embeddings stay on disk (and in every
  /// backup of the embeddings box). A failure to delete the source afterwards
  /// costs only vectors, which re-ingest rebuilds.
  @override
  Future<Result<void>> delete(String key) async {
    final index = _semanticIndex;
    if (index != null) {
      final removed = await index.removeForSource(key);
      if (removed.isFailure) {
        _logger.w(
          'Failed to remove chunk embeddings for source $key; source kept',
          removed.error,
        );
        return removed;
      }
    }
    final result = await super.delete(key);
    if (result.isFailure) {
      _logger.w('Failed to delete source $key', result.error);
    }
    return result;
  }

  Future<Result<List<Source>>> getBySubject(String subjectId) async {
    try {
      final ready = await _ensureReady();
      if (ready.isFailure) {
        _logger.w('Failed to initialize sources box', ready.error);
        return Result.failure(ready.error);
      }
      return Result.success(filterBy((s) => s.subjectId, subjectId));
    } catch (e) {
      _logger.w('Failed to get sources by subject: $e', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Source>>> getByTopic(String topicId) async {
    try {
      final ready = await _ensureReady();
      if (ready.isFailure) {
        _logger.w('Failed to initialize sources box', ready.error);
        return Result.failure(ready.error);
      }
      return Result.success(filterBy((s) => s.topicId, topicId));
    } catch (e) {
      _logger.w('Failed to get sources by topic: $e', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Source>>> getByStudent(String studentId) async {
    try {
      final ready = await _ensureReady();
      if (ready.isFailure) {
        _logger.w('Failed to initialize sources box', ready.error);
        return Result.failure(ready.error);
      }
      return Result.success(filterBy((s) => s.studentId, studentId));
    } catch (e) {
      _logger.w('Failed to get sources by student: $e', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Source>>> getByType(String sourceType) async {
    try {
      final ready = await _ensureReady();
      if (ready.isFailure) {
        _logger.w('Failed to initialize sources box', ready.error);
        return Result.failure(ready.error);
      }
      return Result.success(box.values.where((s) => s.type.name == sourceType).toList());
    } catch (e) {
      _logger.w('Failed to get sources by type: $e', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Source>>> getByStatus(ProcessingStatus status) async {
    try {
      final ready = await _ensureReady();
      if (ready.isFailure) {
        _logger.w('Failed to initialize sources box', ready.error);
        return Result.failure(ready.error);
      }
      return Result.success(box.values.where((s) => s.statusEnum == status).toList());
    } catch (e) {
      _logger.w('Failed to get sources by status: $e', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Source>>> getPending() async {
    return getByStatus(ProcessingStatus.pending);
  }

  Future<Result<List<Source>>> getFailed() async {
    return getByStatus(ProcessingStatus.failed);
  }

  /// Emits whenever a record in the sources box changes (create, update,
  /// delete), so reactive UI can refresh derived counts instead of showing a
  /// one-shot snapshot taken in initState (#611).
  Stream<void> watchChanges() async* {
    await _ensureReady();
    yield* box.watch().map((_) {});
  }

  Future<Result<List<Source>>> getCompleted() async {
    return getByStatus(ProcessingStatus.completed);
  }

  /// Embeds and persists chunk vectors for [source] (chunked at ingest).
  ///
  /// Delegates to the wired [SemanticChunkIndex]; returns a failure when no
  /// semantic index is configured so callers can distinguish "not indexed"
  /// from "indexed 0 chunks" (see [SemanticChunkIndex.indexSourceChunks]).
  Future<Result<int>> indexChunkEmbeddings(Source source) async {
    final index = _semanticIndex;
    if (index == null) {
      return Result.failure('Semantic index unavailable');
    }
    return index.indexSourceChunks(source);
  }

  /// Reconciles sources left in a non-terminal processing status by a
  /// previous process (#3739).
  ///
  /// The pipeline rewrites the Source row per stage, so a process killed
  /// mid-run (OOM, swipe-away, crash) leaves the last stage behind: no
  /// `finally` path runs on process death. Nothing reads those rows on the
  /// next launch ([getPending] has no production caller) and the library
  /// renders them as in progress forever. At startup nothing can still be
  /// processing them, so they are marked [ProcessingStatus.failed] - the
  /// library and detail screens already offer Reprocess for failed sources -
  /// with [reason] as the retryable explanation.
  ///
  /// Sources in [keepSourceIds] are skipped: they belong to work that is
  /// restored and continues after startup (a queued bulk-ingestion job).
  ///
  /// Returns the number of sources reconciled.
  Future<Result<int>> reconcileInterruptedSources({
    Set<String> keepSourceIds = const {},
    String reason = 'Processing was interrupted by an app restart',
  }) async {
    try {
      await _ensureReady();
      final interrupted = box.values.where((source) {
        if (keepSourceIds.contains(source.id)) return false;
        final status = source.statusEnum;
        return status != ProcessingStatus.completed &&
            status != ProcessingStatus.failed;
      }).toList();
      var reconciled = 0;
      for (final source in interrupted) {
        final saved = await save(
          source.id,
          source.copyWith(
            processingStatus: ProcessingStatus.failed.name,
            errorMessage: source.errorMessage.isEmpty
                ? reason
                : '${source.errorMessage} $reason',
          ),
        );
        if (saved.isFailure) {
          _logger.w(
            'Failed to reconcile interrupted source ${source.id}',
            saved.error,
          );
          return Result.failure(
            saved.error ?? 'Failed to save interrupted source ${source.id}',
          );
        }
        reconciled++;
      }
      if (reconciled > 0) {
        _logger.i('Marked $reconciled interrupted source(s) as failed');
      }
      return Result.success(reconciled);
    } catch (e) {
      _logger.w('Failed to reconcile interrupted sources', e);
      return Result.failure(e.toString());
    }
  }

  /// Searches the chunks of all of a student's ingested sources for [query].
  ///
  /// Returns bounded excerpts (source ID + page range + heading) so the mentor
  /// context builder can proactively inject relevant textbook material —
  /// Vision Next-Term §3.1 / §4.1 (scenario_ingestion_pdf_to_knowledge_base
  /// Step 3: "the mentor should find and quote the relevant chunk").
  ///
  /// Delegates to [SourceChunkIndex], the single retrieval owner: the result
  /// reports the [RetrievalMode] that ranked it and a `degraded` flag when the
  /// configured semantic path could not run, instead of silently swapping
  /// rankers (see [SourceChunkIndex.search] for the policy).
  Future<Result<SourceChunkSearchResults>> searchChunks(
    String query,
    String studentId, {
    String? subjectId,
    int limit = 10,
  }) async {
    try {
      final result = await getByStudent(studentId);
      if (result.isFailure) {
        return Result.failure(result.error ?? 'Failed to load sources for search');
      }
      final sources = result.data ?? [];
      return Result.success(
        await SourceChunkIndex(sources, semanticIndex: _semanticIndex).search(
          query,
          subjectId: subjectId,
          limit: limit,
        ),
      );
    } catch (e, stack) {
      _logger.w('Failed to search chunks for query "$query"', e, stack);
      return Result.failure(e.toString());
    }
  }
}

/// How a chunk search ranked its matches.
enum RetrievalMode {
  /// Normalised-substring matching only.
  lexical,

  /// Embedding cosine ranking only.
  semantic,

  /// Both paths contributed, fused by reciprocal rank fusion.
  hybrid,
}

/// Outcome of a chunk search: the matches plus how they were produced.
class SourceChunkSearchResults {
  const SourceChunkSearchResults({
    required this.matches,
    required this.mode,
    this.degraded = false,
  });

  final List<SourceChunkSearchMatch> matches;

  /// The ranking that produced [matches].
  final RetrievalMode mode;

  /// True when a semantic index was configured but the semantic path could
  /// not run (e.g. query embed failure), so matches are lexical-only. Callers
  /// that show search results to the student can surface this loss.
  final bool degraded;
}

/// A reusable, in-memory search index over a student's source chunks.
///
/// Single retrieval owner for source-chunk search: [SourceRepository],
/// mentor grounding and the source tools all go through [search], which
/// decides once how semantic and lexical ranking combine and reports the
/// [RetrievalMode] and `degraded` state instead of silently swapping rankers.
///
/// Parsing each source's persisted chunk JSON is the expensive part of a
/// chunk search, and one mentor turn runs many queries (the full message, its
/// significant terms, every upcoming lesson title). Building this index once
/// per context build keeps that work to a single source read and a single
/// parse per source instead of repeating both for every query (#2309).
class SourceChunkIndex {
  SourceChunkIndex(
    List<Source> sources, {
    SemanticChunkIndex? semanticIndex,
    double relevanceFloor = defaultRelevanceFloor,
  })  : _sources = List<Source>.unmodifiable(sources),
        _semanticIndex = semanticIndex,
        _relevanceFloor = relevanceFloor;

  /// Minimum cosine similarity for a semantic match to count as relevant.
  /// A positive cosine is not relevance - unrelated text scores above zero -
  /// so "nothing relevant" is representable on the semantic path too.
  static const double defaultRelevanceFloor = 0.35;

  /// Reciprocal-rank-fusion constant (the standard RRF k = 60).
  static const int _rrfK = 60;

  static final Logger _logger = const Logger('SourceChunkIndex');

  final List<Source> _sources;
  final SemanticChunkIndex? _semanticIndex;
  final double _relevanceFloor;

  /// Parsed chunks per source id, filled lazily on first search so a source
  /// after the match limit is never parsed at all.
  final Map<String, List<SourceChunk>> _chunksBySourceId = {};

  /// Upper bound on the number of excerpt characters injected for a matching
  /// chunk so the mentor prompt stays bounded.
  static const int _maxExcerptLength = 300;

  /// Leading context kept before the first match so the excerpt starts just
  /// before the matching passage instead of at the match itself.
  static const int _excerptLeadContext = 100;

  List<SourceChunk> _chunksFor(Source source) {
    final cached = _chunksBySourceId[source.id];
    if (cached != null) return cached;
    final parsed = SourceChunk.parseWithFallback(
      source.chunks,
      source.extractedText,
    );
    // Corrupt entries are kept out of the search but never hidden: they
    // are logged once per source so a lost citation can be traced (#1964).
    if (parsed.hasCorruption) {
      _logger.w(
        'Source ${source.id}: ${parsed.corruptCount} unreadable chunk '
        'entries; searching ${parsed.chunks.length} recovered chunks',
        parsed.firstError,
      );
    }
    return _chunksBySourceId[source.id] = parsed.chunks;
  }

  /// Searches the parsed chunks for [query] and returns matches with the
  /// ranking that produced them.
  ///
  /// Fallback policy (decided here, tested once):
  /// - no semantic index or no stored vectors -> lexical only, not degraded;
  /// - semantic index configured but the query embed fails -> lexical only,
  ///   `degraded: true` so the loss is never silent;
  /// - semantic path ran -> matches above [relevanceFloor] are fused with the
  ///   lexical matches by reciprocal rank fusion; [RetrievalMode] reports
  ///   which paths contributed.
  ///
  /// Repeated searches reuse the chunks parsed by earlier ones.
  Future<SourceChunkSearchResults> search(
    String query, {
    String? subjectId,
    int limit = 10,
  }) async {
    final normalizedQuery = TextRetrieval.normalizeQuery(query);
    if (normalizedQuery.isEmpty) {
      return const SourceChunkSearchResults(
        matches: [],
        mode: RetrievalMode.lexical,
      );
    }
    final lexical = _searchLexical(
      normalizedQuery,
      subjectId: subjectId,
      limit: limit,
    );
    final index = _semanticIndex;
    if (index == null || !index.hasEmbeddings) {
      return SourceChunkSearchResults(
        matches: lexical,
        mode: RetrievalMode.lexical,
      );
    }
    final queryEmbed = await index.embedQuery(query);
    if (queryEmbed.isFailure) {
      _logger.w(
        'Semantic query embed failed; returning lexical matches',
        queryEmbed.error,
      );
      return SourceChunkSearchResults(
        matches: lexical,
        mode: RetrievalMode.lexical,
        degraded: true,
      );
    }
    final queryVector = queryEmbed.data ?? const <double>[];
    final semantic = _searchSemantic(
      queryVector,
      normalizedQuery: normalizedQuery,
      subjectId: subjectId,
      limit: limit,
    );
    if (semantic.isEmpty) {
      return SourceChunkSearchResults(
        matches: lexical,
        mode: RetrievalMode.lexical,
      );
    }
    if (lexical.isEmpty) {
      return SourceChunkSearchResults(
        matches: semantic,
        mode: RetrievalMode.semantic,
      );
    }
    return SourceChunkSearchResults(
      matches: _fuse(lexical, semantic, limit),
      mode: RetrievalMode.hybrid,
    );
  }

  List<SourceChunkSearchMatch> _searchLexical(
    String normalizedQuery, {
    String? subjectId,
    required int limit,
  }) {
    final matches = <SourceChunkSearchMatch>[];
    for (final source in _sources) {
      if (subjectId != null &&
          subjectId.isNotEmpty &&
          source.subjectId != subjectId) {
        continue;
      }
      // Sources persisted before the effective chunks were written back
      // (#827) may carry an empty chunk index while their extractedText is
      // complete. `parseWithFallback` searches that text as a single chunk
      // so such sources stay findable instead of silently invisible (#2026).
      for (final chunk in _chunksFor(source)) {
        final text = chunk.text;
        if (TextRetrieval.matches(text, normalizedQuery)) {
          matches.add(_matchFor(source, chunk, normalizedQuery));
          if (matches.length >= limit) return matches;
        }
      }
    }
    return matches;
  }

  List<SourceChunkSearchMatch> _searchSemantic(
    List<double> queryVector, {
    String normalizedQuery = '',
    String? subjectId,
    required int limit,
  }) {
    final index = _semanticIndex;
    if (index == null || queryVector.isEmpty) return const [];
    final scored = <({double score, SourceChunkSearchMatch match})>[];
    for (final source in _sources) {
      if (subjectId != null &&
          subjectId.isNotEmpty &&
          source.subjectId != subjectId) {
        continue;
      }
      for (final chunk in _chunksFor(source)) {
        final vector = index.embeddingFor(
          source.id,
          chunk.chunkIndex,
          modelId: index.embeddingModelId,
        );
        if (vector == null) continue;
        final score = SemanticChunkIndex.cosineSimilarity(
          queryVector,
          vector,
        );
        if (score < _relevanceFloor) continue;
        scored.add((
          score: score,
          match: _matchFor(source, chunk, normalizedQuery),
        ));
      }
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(limit).map((s) => s.match).toList();
  }

  /// Reciprocal rank fusion: each list contributes 1/(k + rank), so a match
  /// found by both paths outranks one found by a single path while each
  /// path's ordering is preserved. Deduplicated by source id + chunk index.
  List<SourceChunkSearchMatch> _fuse(
    List<SourceChunkSearchMatch> lexical,
    List<SourceChunkSearchMatch> semantic,
    int limit,
  ) {
    final scores = <String, double>{};
    final byKey = <String, SourceChunkSearchMatch>{};
    void addRanks(List<SourceChunkSearchMatch> ranked) {
      for (var rank = 0; rank < ranked.length; rank++) {
        final match = ranked[rank];
        final key = '${match.sourceId}:${match.chunkIndex}';
        byKey[key] = match;
        scores[key] = (scores[key] ?? 0) + 1 / (_rrfK + rank + 1);
      }
    }

    addRanks(lexical);
    addRanks(semantic);
    final keys = scores.keys.toList()
      ..sort((a, b) => scores[b]!.compareTo(scores[a]!));
    return keys.take(limit).map((key) => byKey[key]!).toList();
  }

  SourceChunkSearchMatch _matchFor(
    Source source,
    SourceChunk chunk,
    String normalizedQuery,
  ) =>
      SourceChunkSearchMatch(
        sourceId: source.id,
        sourceTitle: source.title,
        sourceType: source.type.name,
        subjectId: source.subjectId.isNotEmpty ? source.subjectId : null,
        topicId: source.topicId.isNotEmpty ? source.topicId : null,
        topicConfidence:
            source.topicConfidence.isNotEmpty ? source.topicConfidence : null,
        chunkIndex: chunk.chunkIndex,
        pageStart: chunk.pageStart,
        pageEnd: chunk.pageEnd,
        heading: chunk.heading,
        excerpt: _boundedExcerpt(
          chunk.text,
          normalizedQuery,
          _maxExcerptLength,
        ),
      );

  /// Builds a bounded excerpt of [text] windowed around the first match of
  /// [normalizedQuery] (already folded for search).
  ///
  /// Chunks are packed up to several thousand characters, so keeping only the
  /// chunk's leading [maxLength] characters usually hides the passage that
  /// matched the query (#1850). The window starts [_excerptLeadContext]
  /// characters before the match and spans at most [maxLength] characters;
  /// `…` marks omitted text on either side and both cuts snap to grapheme
  /// cluster boundaries so surrogate pairs, combining marks and emoji are
  /// never split.
  static String _boundedExcerpt(
    String text,
    String normalizedQuery,
    int maxLength,
  ) {
    if (text.length <= maxLength) return text;
    if (maxLength <= 0) return '…';

    final matchIndex = text.searchFold.indexOf(normalizedQuery);
    final start = matchIndex > _excerptLeadContext
        ? _graphemeBoundaryBefore(text, matchIndex - _excerptLeadContext)
        : 0;
    var end = min(text.length, start + maxLength);
    if (end < text.length) end = _graphemeBoundaryBefore(text, end);
    if (end <= start) {
      // Degenerate case: a single grapheme cluster longer than the window.
      end = min(text.length, start + maxLength);
    }

    final prefix = start > 0 ? '…' : '';
    final suffix = end < text.length ? '…' : '';
    return '$prefix${text.substring(start, end).trimRight()}$suffix';
  }

  /// Returns the code-unit offset of the grapheme-cluster boundary at or
  /// before [offset], so slicing never splits a multi-code-unit character.
  static int _graphemeBoundaryBefore(String text, int offset) {
    if (offset <= 0) return 0;
    if (offset >= text.length) return text.length;
    var boundary = 0;
    for (final cluster in text.characters) {
      final next = boundary + cluster.length;
      if (next > offset) break;
      boundary = next;
    }
    return boundary;
  }
}
