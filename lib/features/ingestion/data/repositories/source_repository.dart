import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';

class SourceRepository extends Repository<Source> {
  SourceRepository() : super(boxName: HiveBoxNames.sources);

  static final Logger _logger = const Logger('SourceRepository');

  Future<Result<void>> init() async {
    return Result.capture(() async {
      await openBox(HiveBoxNames.sources);
    }, context: 'SourceRepository.init');
  }

  Future<Result<void>> _ensureReady() async {
    if (isOpen) return Result.success(null);
    return init();
  }

  Future<Result<void>> create(Source source) async {
    final readyResult = await _ensureReady();
    if (readyResult.isFailure) {
      _logger.w('Failed to initialize sources box', readyResult.error);
      return Result.failure(readyResult.error);
    }
    final result = await save(source.id, source);
    if (result.isFailure) {
      _logger.w('Failed to create source ${source.id}', result.error);
    }
    return result;
  }

  Future<Result<List<Source>>> getBySubject(String subjectId) async {
    try {
      final readyResult = await _ensureReady();
      if (readyResult.isFailure) {
        _logger.w('Failed to initialize sources box', readyResult.error);
        return Result.failure(readyResult.error);
      }
      return Result.success(filterBy((s) => s.subjectId, subjectId));
    } catch (e) {
      _logger.w('Failed to get sources by subject: $e', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Source>>> getByTopic(String topicId) async {
    try {
      final readyResult = await _ensureReady();
      if (readyResult.isFailure) {
        _logger.w('Failed to initialize sources box', readyResult.error);
        return Result.failure(readyResult.error);
      }
      return Result.success(filterBy((s) => s.topicId, topicId));
    } catch (e) {
      _logger.w('Failed to get sources by topic: $e', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Source>>> getByStudent(String studentId) async {
    try {
      final readyResult = await _ensureReady();
      if (readyResult.isFailure) {
        _logger.w('Failed to initialize sources box', readyResult.error);
        return Result.failure(readyResult.error);
      }
      return Result.success(filterBy((s) => s.studentId, studentId));
    } catch (e) {
      _logger.w('Failed to get sources by student: $e', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Source>>> getByType(String sourceType) async {
    try {
      final readyResult = await _ensureReady();
      if (readyResult.isFailure) {
        _logger.w('Failed to initialize sources box', readyResult.error);
        return Result.failure(readyResult.error);
      }
      return Result.success(box.values.where((s) => s.type.name == sourceType).toList());
    } catch (e) {
      _logger.w('Failed to get sources by type: $e', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Source>>> getByStatus(ProcessingStatus status) async {
    try {
      final readyResult = await _ensureReady();
      if (readyResult.isFailure) {
        _logger.w('Failed to initialize sources box', readyResult.error);
        return Result.failure(readyResult.error);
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
  /// Uses normalised-substring matching over chunk text — the same strategy as
  /// `SearchSourcesTool` — so the repository and the agent tool share one search
  /// path. Semantic / embedding search is a planned future enhancement.
  Future<Result<List<SourceChunkSearchMatch>>> searchChunks(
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
        SourceChunkIndex(sources).search(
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

/// A reusable, in-memory search index over a student's source chunks.
///
/// Parsing each source's persisted chunk JSON is the expensive part of a
/// chunk search, and one mentor turn runs many queries (the full message, its
/// significant terms, every upcoming lesson title). Building this index once
/// per context build keeps that work to a single source read and a single
/// parse per source instead of repeating both for every query (#2309).
class SourceChunkIndex {
  SourceChunkIndex(List<Source> sources)
      : _sources = List<Source>.unmodifiable(sources);

  static final Logger _logger = const Logger('SourceChunkIndex');

  final List<Source> _sources;

  /// Parsed chunks per source id, filled lazily on first search so a source
  /// after the match limit is never parsed at all.
  final Map<String, List<SourceChunk>> _chunksBySourceId = {};

  /// Upper bound on the number of excerpt characters injected for a matching
  /// chunk so the mentor prompt stays bounded.
  static const int _maxExcerptLength = 300;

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

  /// Searches the parsed chunks for [query] (normalised-substring matching,
  /// the same strategy as [SourceRepository.searchChunks]). Repeated searches
  /// reuse the chunks parsed by earlier ones.
  List<SourceChunkSearchMatch> search(
    String query, {
    String? subjectId,
    int limit = 10,
  }) {
    final normalizedQuery = query.searchFold;
    if (normalizedQuery.isEmpty) return const [];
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
        if (text.searchFold.contains(normalizedQuery)) {
          matches.add(SourceChunkSearchMatch(
            sourceId: source.id,
            sourceTitle: source.title,
            sourceType: source.type.name,
            subjectId: source.subjectId.isNotEmpty ? source.subjectId : null,
            topicId: source.topicId.isNotEmpty ? source.topicId : null,
            topicConfidence: source.topicConfidence.isNotEmpty ? source.topicConfidence : null,
            chunkIndex: chunk.chunkIndex,
            pageStart: chunk.pageStart,
            pageEnd: chunk.pageEnd,
            heading: chunk.heading,
            excerpt: _boundedExcerpt(text, _maxExcerptLength),
          ));
          if (matches.length >= limit) return matches;
        }
      }
    }
    return matches;
  }

  /// Truncates [text] to [maxLength] characters (trimmed) and appends an
  /// ellipsis so chunk excerpts stay digestible for the agent prompt.
  static String _boundedExcerpt(String text, int maxLength) {
    if (text.length <= maxLength) return text;
    if (maxLength <= 0) return '…';
    var end = maxLength;
    // Back off a trailing high surrogate so the cut never splits an
    // astral (non-BMP) character into an unpaired surrogate (#2824).
    final lastUnit = text.codeUnitAt(end - 1);
    if (lastUnit >= 0xD800 && lastUnit <= 0xDBFF) end--;
    return '${text.substring(0, end).trimRight()}…';
  }
}
