import 'dart:math' show min;

import 'package:characters/characters.dart';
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

  Future<void> init() async {
    await openBox(HiveBoxNames.sources);
  }

  Future<void> _ensureReady() async {
    if (!isOpen) await init();
  }

  Future<Result<void>> create(Source source) async {
    await _ensureReady();
    final result = await save(source.id, source);
    if (result.isFailure) {
      _logger.w('Failed to create source ${source.id}', result.error);
    }
    return result;
  }

  Future<Result<List<Source>>> getBySubject(String subjectId) async {
    try {
      await _ensureReady();
      return Result.success(filterBy((s) => s.subjectId, subjectId));
    } catch (e) {
      _logger.w('Failed to get sources by subject: $e', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Source>>> getByTopic(String topicId) async {
    try {
      await _ensureReady();
      return Result.success(filterBy((s) => s.topicId, topicId));
    } catch (e) {
      _logger.w('Failed to get sources by topic: $e', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Source>>> getByStudent(String studentId) async {
    try {
      await _ensureReady();
      return Result.success(filterBy((s) => s.studentId, studentId));
    } catch (e) {
      _logger.w('Failed to get sources by student: $e', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Source>>> getByType(String sourceType) async {
    try {
      await _ensureReady();
      return Result.success(box.values.where((s) => s.type.name == sourceType).toList());
    } catch (e) {
      _logger.w('Failed to get sources by type: $e', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Source>>> getByStatus(ProcessingStatus status) async {
    try {
      await _ensureReady();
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

  Future<Result<List<Source>>> getCompleted() async {
    return getByStatus(ProcessingStatus.completed);
  }

  /// Upper bound on the number of excerpt characters injected for a matching
  /// chunk so the mentor prompt stays bounded.
  static const int _maxExcerptLength = 300;

  /// Leading context kept before the first match so the excerpt starts just
  /// before the matching passage instead of at the match itself.
  static const int _excerptLeadContext = 100;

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
      final normalizedQuery = query.normalized;
      if (normalizedQuery.isEmpty || sources.isEmpty) {
        return Result.success(const []);
      }
      return Result.success(
        _searchChunks(sources, normalizedQuery, subjectId, limit),
      );
    } catch (e, stack) {
      _logger.w('Failed to search chunks for query "$query"', e, stack);
      return Result.failure(e.toString());
    }
  }

  List<SourceChunkSearchMatch> _searchChunks(
    List<Source> sources,
    String normalizedQuery,
    String? subjectId,
    int limit,
  ) {
    final matches = <SourceChunkSearchMatch>[];
    for (final source in sources) {
      if (subjectId != null &&
          subjectId.isNotEmpty &&
          source.subjectId != subjectId) {
        continue;
      }
      // Sources persisted before the effective chunks were written back
      // (#827) may carry an empty chunk index while their extractedText is
      // complete. `parseWithFallback` searches that text as a single chunk
      // so such sources stay findable instead of silently invisible (#2026).
      // Corrupt entries are kept out of the search but never hidden: they
      // are logged so a lost citation can be traced (#1964).
      final parsed =
          SourceChunk.parseWithFallback(source.chunks, source.extractedText);
      if (parsed.hasCorruption) {
        _logger.w(
          'Source ${source.id}: ${parsed.corruptCount} unreadable chunk '
          'entries; searching ${parsed.chunks.length} recovered chunks',
          parsed.firstError,
        );
      }
      for (final chunk in parsed.chunks) {
        final text = chunk.text;
        if (text.normalized.contains(normalizedQuery)) {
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
            excerpt: _boundedExcerpt(
              text,
              normalizedQuery,
              _maxExcerptLength,
            ),
          ));
          if (matches.length >= limit) return matches;
        }
      }
    }
    return matches;
  }

  /// Builds a bounded excerpt of [text] windowed around the first match of
  /// [normalizedQuery] (already trimmed/lower-cased).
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

    final matchIndex = text.toLowerCase().indexOf(normalizedQuery);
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
