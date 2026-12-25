import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';

/// Lets the mentor agent **read ingested source material** — the actual
/// chapters, sections, and page-cited chunks that lessons and question banks
/// should be grounded in.
///
/// Context: Vision Next-Term §3.1 (context the LLM needed vs. what the prompt
/// provides) and §4.1 (PDF/textbook parsing → knowledge base: chunk → embed →
/// link to topics/syllabi). The mentor prompt already surfaces a *source
/// inventory* (titles only); this tool closes the gap by letting the agent open
/// a source and read its organised chunks with page references. Without it the
/// agent plans lessons and question banks from metadata while the material it
/// needs sits behind an unreadable JSON string (see
/// `issues/open/ingestion-no-source-content-reader-tool`).
///
/// This is a read-only lookup tool (no LLM spend), so it extends [AgentTool]
/// directly rather than [PrepTool].
class ReadSourceContentTool extends AgentTool {
  static final Logger _logger = const Logger('ReadSourceContentTool');

  final SourceRepository _sourceRepo;
  final StudentIdService _studentIdService;

  ReadSourceContentTool({
    required SourceRepository sourceRepo,
    required StudentIdService studentIdService,
  })  : _sourceRepo = sourceRepo,
        _studentIdService = studentIdService;

  @override
  String get name => 'read_source_content';

  @override
  String get description =>
      "List the student's ingested study materials or read the organised "
      'chunks/pages of a specific source so lessons and questions can be '
      'grounded in the actual material. Provide a sourceId to read content; '
      "omit it to list the student's sources.";

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'sourceId': {
            'type': 'string',
            'description':
                'ID of the source to read. Omit to list the student\'s sources.',
          },
          'startPage': {
            'type': 'integer',
            'description':
                'First page to read (1-based, inclusive). Requires sourceId.',
          },
          'endPage': {
            'type': 'integer',
            'description':
                'Last page to read (1-based, inclusive). Requires sourceId.',
          },
          'chunkIndex': {
            'type': 'integer',
            'description':
                'Read a single chunk by its index. Requires sourceId.',
          },
          'maxChunks': {
            'type': 'integer',
            'description': 'Maximum chunks to return when reading a range.',
            'default': 20,
          },
        },
        'required': [],
      };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final sourceId = (args['sourceId'] as String?)?.trim() ?? '';

    if (sourceId.isEmpty) {
      return _listSources();
    }
    return _readSource(sourceId, args);
  }

  /// Lists the current student's ingested sources with bounded metadata so the
  /// agent can decide which source to open.
  Future<Map<String, dynamic>> _listSources() async {
    // A failed/empty student id is an error, never a query id.
    final (:studentId, :error) = AgentTool.readStudentId(
      _studentIdService.getStudentId(),
      tool: name,
    );
    if (error != null) return error;

    final result = await _sourceRepo.getByStudent(studentId!);
    if (result.isFailure) {
      _logger.w('Failed to load sources for student $studentId', result.error);
      return {
        'success': false,
        'error': result.error ?? 'Failed to load sources',
      };
    }

    final sources = result.data ?? [];
    final entries = sources.map(_sourceEntry).toList();
    return {
      'success': true,
      'sourceCount': entries.length,
      'sources': entries,
    };
  }

  /// Reads chunks/pages of a single source, optionally filtered by page range
  /// or a specific chunk index.
  Future<Map<String, dynamic>> _readSource(
    String sourceId,
    Map<String, dynamic> args,
  ) async {
    // `sourceId` is untrusted LLM-supplied JSON. Scope the read to the
    // current student exactly like list mode (#1046): a source owned by
    // another student (or by nobody, e.g. a legacy empty studentId) is
    // indistinguishable from a missing source, so ids cannot be probed
    // across students. A failed student-id read is a read error, not a
    // missing source.
    final (:studentId, :error) = AgentTool.readStudentId(
      _studentIdService.getStudentId(),
      tool: name,
    );
    if (error != null) return error;

    final result = await _sourceRepo.get(sourceId);
    if (result.isFailure || result.data == null) {
      _logger.w('Source not found: $sourceId', result.error);
      return {'error': 'Source not found: $sourceId'};
    }

    final source = result.data!;
    if (source.studentId.normalized != studentId!.normalized) {
      _logger.w('Source not found: $sourceId (not owned by current student)');
      return {'error': 'Source not found: $sourceId'};
    }
    // Legacy sources persisted before effective chunks were written back
    // (#827) carry an empty chunk index but a complete `extractedText`;
    // the shared fallback surfaces that text as one chunk instead of an
    // empty successful read (#2026). Unreadable entries are reported to the
    // agent instead of silently shrinking the source (#1964).
    final parsed =
        SourceChunk.parseWithFallback(source.chunks, source.extractedText);
    final chunks = parsed.chunks;
    if (parsed.hasCorruption) {
      _logger.w(
        'Source $sourceId: ${parsed.corruptCount} unreadable chunk entries; '
        '${chunks.length} chunks recovered',
        parsed.firstError,
      );
    }

    // Single-chunk read by index.
    final requestedIndex = AgentTool.intArg(args, 'chunkIndex');
    if (requestedIndex != null) {
      final match = chunks
          .where((c) => c.chunkIndex == requestedIndex)
          .firstOrNull;
      if (match == null) {
        return {
          'error': 'chunkIndex $requestedIndex not found in source $sourceId '
              '(chunkCount: ${chunks.length})',
        };
      }
      return _buildReadResult(
        source,
        [match],
        unreadableChunkCount: parsed.corruptCount,
      );
    }

    // Page-range read. A chunk is included when its page span overlaps the
    // requested range. When per-page info is absent, fall back to chunk index.
    final startPage = AgentTool.intArg(args, 'startPage');
    final endPage = AgentTool.intArg(args, 'endPage');
    final maxChunks = AgentTool.boundedIntArg(
      args,
      'maxChunks',
      fallback: 20,
      min: 1,
      max: 100,
    );

    Iterable<SourceChunk> filtered = chunks;
    if (startPage != null || endPage != null) {
      final start = startPage ?? 1;
      final end = endPage ?? start;
      filtered = chunks.where((c) => _pageOverlapsRange(c, start, end));
    }

    final matched = filtered.length;
    final selected = filtered.take(maxChunks).toList();
    return _buildReadResult(
      source,
      selected,
      totalMatched: matched,
      unreadableChunkCount: parsed.corruptCount,
    );
  }

  /// True when the chunk's page span overlaps [start, end] (1-based inclusive).
  bool _pageOverlapsRange(SourceChunk chunk, int start, int end) {
    final lo = chunk.pageStart ?? chunk.chunkIndex + 1;
    final hi = chunk.pageEnd ?? chunk.pageStart ?? lo;
    return lo <= end && hi >= start;
  }

  Map<String, dynamic> _buildReadResult(
    Source source,
    List<SourceChunk> chunks, {
    int? totalMatched,
    int unreadableChunkCount = 0,
  }) {
    final pageCount = source.pageCount;
    final matched = totalMatched ?? chunks.length;
    final truncated = matched > chunks.length;
    return {
      'success': true,
      'sourceId': source.id,
      'title': source.title,
      'type': source.type.name,
      'subjectId': source.subjectId,
      'topicId': source.topicId,
      'status': source.processingStatus,
      if (pageCount != null) 'pageCount': pageCount,
      'chunkCount': chunks.length,
      if (unreadableChunkCount > 0)
        'unreadableChunkCount': unreadableChunkCount,
      'totalMatched': matched,
      'truncated': truncated,
      if (truncated)
        'hint': 'Read truncated at maxChunks: request the next page '
            'range (or a higher maxChunks) to read the remaining '
            '$matched matched chunks.',
      'chunks': chunks.map(_chunkEntry).toList(),
    };
  }

  Map<String, dynamic> _chunkEntry(SourceChunk chunk) => {
        'chunkIndex': chunk.chunkIndex,
        if (chunk.pageStart != null) 'pageStart': chunk.pageStart,
        if (chunk.pageEnd != null) 'pageEnd': chunk.pageEnd,
        if (chunk.heading != null && chunk.heading!.isNotEmpty)
          'heading': chunk.heading,
        'text': chunk.text,
      };

  Map<String, dynamic> _sourceEntry(Source source) {
    // Derive both fields from the same effective chunks the read mode
    // returns, so a legacy extractedText-only source lists as having
    // content (#2026) and a chunked source with empty extractedText is
    // not listed as content-free.
    final parsed =
        SourceChunk.parseWithFallback(source.chunks, source.extractedText);
    return {
      'id': source.id,
      'title': source.title,
      'type': source.type.name,
      'subjectId': source.subjectId,
      'topicId': source.topicId,
      'status': source.processingStatus,
      'chunkCount': parsed.chunks.length,
      if (parsed.hasCorruption) 'unreadableChunkCount': parsed.corruptCount,
      'hasContent': parsed.chunks.isNotEmpty,
    };
  }

}
