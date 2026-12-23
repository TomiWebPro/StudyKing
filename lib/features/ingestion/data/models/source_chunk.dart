import 'dart:convert';

import 'package:studyking/core/utils/element_wise_decode.dart';
import 'package:studyking/core/utils/logger.dart';

class SourceChunk {
  static final Logger _logger = const Logger('SourceChunk');

  final int chunkIndex;
  final int? pageStart;
  final int? pageEnd;
  final String text;
  final String? heading;

  SourceChunk({
    required this.chunkIndex,
    this.pageStart,
    this.pageEnd,
    required this.text,
    this.heading,
  });

  Map<String, dynamic> toJson() => {
    'chunkIndex': chunkIndex,
    'pageStart': pageStart,
    'pageEnd': pageEnd,
    'text': text,
    'heading': heading,
  };

  factory SourceChunk.fromJson(Map<String, dynamic> json) => SourceChunk(
    chunkIndex: json['chunkIndex'] as int,
    pageStart: json['pageStart'] as int?,
    pageEnd: json['pageEnd'] as int?,
    text: json['text'] as String? ?? '',
    heading: json['heading'] as String?,
  );

  /// Parses the persisted `chunks` JSON string of a [Source] back into
  /// [SourceChunk] objects, one entry at a time.
  ///
  /// A single malformed entry no longer discards every valid chunk: each
  /// rejected entry is logged with its index and counted in
  /// [SourceChunkParseResult.corruptCount] while the readable chunks are
  /// kept. The result never pretends corruption is an empty success, so
  /// callers can surface "N chunks unreadable" and offer a re-parse instead
  /// of showing a silently empty source (#1964).
  static SourceChunkParseResult parse(String json) {
    if (json.isEmpty) return const SourceChunkParseResult(chunks: []);

    Object? decoded;
    try {
      decoded = jsonDecode(json);
    } catch (e, stack) {
      _logger.w('Unreadable chunks JSON', e, stack);
      return SourceChunkParseResult(
        chunks: const [],
        corruptCount: 1,
        firstError: 'unreadable chunks JSON: $e',
      );
    }
    if (decoded is! List) {
      final type = decoded.runtimeType;
      _logger.w('Chunks JSON is not a list (got $type)');
      return SourceChunkParseResult(
        chunks: const [],
        corruptCount: 1,
        firstError: 'chunks JSON is not a list (got $type)',
      );
    }

    final chunks = <SourceChunk>[];
    var corruptCount = 0;
    String? firstError;
    for (var i = 0; i < decoded.length; i++) {
      final entry = decoded[i];
      if (entry is! Map<String, dynamic>) {
        corruptCount++;
        firstError ??= 'entry $i: expected an object, got ${entry.runtimeType}';
        _logger.w(
          'Rejected chunk entry $i: expected an object, got ${entry.runtimeType}',
        );
        continue;
      }
      try {
        chunks.add(SourceChunk.fromJson(entry));
      } catch (e, stack) {
        corruptCount++;
        firstError ??= 'entry $i: $e';
        _logger.w('Rejected chunk entry $i', e, stack);
      }
    }
    return SourceChunkParseResult(
      chunks: chunks,
      corruptCount: corruptCount,
      firstError: firstError,
    );
  }

  static Map<String, dynamic> _asChunkMap(dynamic element) {
    if (element is Map<String, dynamic>) return element;
    if (element is Map) return Map<String, dynamic>.from(element);
    throw FormatException(
      'Expected a JSON object for a source chunk, got ${element.runtimeType}',
    );
  }

  /// Parses a source's persisted chunk index ([json]), falling back to a
  /// single synthetic chunk carrying [fallbackText] (the source's
  /// `extractedText`) when the chunk index yielded no chunks but the
  /// fallback text is non-empty.
  ///
  /// Sources persisted before effective chunks were written back (#827) may
  /// carry `chunks: ''` while their `extractedText` is complete. This is the
  /// single shared fallback for every reader of source content
  /// (`SourceRepository.searchChunks` and `read_source_content`), so search
  /// can find such a source and the read tool can actually return its
  /// material instead of an empty successful read (#2026). When real chunks
  /// are present they always win and the fallback is ignored. Corruption
  /// counts are preserved so callers can still warn (#1964).
  static SourceChunkParseResult parseWithFallback(String json, String fallbackText) {
    final parsed = parse(json);
    if (parsed.chunks.isNotEmpty || fallbackText.isEmpty) return parsed;
    return SourceChunkParseResult(
      chunks: [SourceChunk(chunkIndex: 0, text: fallbackText)],
      corruptCount: parsed.corruptCount,
      firstError: parsed.firstError,
    );
  }
}

/// Outcome of decoding a source's persisted chunk JSON.
///
/// A plain chunk list cannot distinguish "nothing stored" from "entries were
/// unreadable and got dropped", so this carries both the readable [chunks]
/// and the [corruptCount] (plus the [firstError]) of entries that were
/// rejected. Callers decide explicitly how to surface partial corruption
/// instead of treating it as an empty successful source (#1964).
class SourceChunkParseResult {
  const SourceChunkParseResult({
    required this.chunks,
    this.corruptCount = 0,
    this.firstError,
  });

  final List<SourceChunk> chunks;

  /// Number of entries (or one unreadable payload) that could not be decoded.
  final int corruptCount;

  /// Human-readable description of the first rejected entry, if any.
  final String? firstError;

  bool get hasCorruption => corruptCount > 0;

  bool get isComplete => corruptCount == 0;
}

/// A single chunk-level search match returned by [SourceRepository.searchChunks].
///
/// Carries enough provenance (source ID + page range + heading) for the mentor
/// LLM to cite where an excerpt came from in its grounded answers. This is the
/// typed analogue of the map produced by `SearchSourcesTool.execute`, so both
/// the reactive agent tool and the proactive mentor-context injection share a
/// single search path (Vision Next-Term §3.1 / §4.1 — the mentor should be
/// able to "find and quote the relevant chunk").
class SourceChunkSearchMatch {
  final String sourceId;
  final String sourceTitle;
  final String sourceType;
  final String? subjectId;
  final String? topicId;
  final String? topicConfidence;
  final int chunkIndex;
  final int? pageStart;
  final int? pageEnd;
  final String? heading;
  final String excerpt;

  SourceChunkSearchMatch({
    required this.sourceId,
    required this.sourceTitle,
    required this.sourceType,
    this.subjectId,
    this.topicId,
    this.topicConfidence,
    required this.chunkIndex,
    this.pageStart,
    this.pageEnd,
    this.heading,
    required this.excerpt,
  });

  /// Serialises to the map format expected by the agent tool result contract
  /// (kept compatible with the previous `SearchSourcesTool` output).
  Map<String, dynamic> toMap() => {
        'sourceId': sourceId,
        'title': sourceTitle,
        'type': sourceType,
        'chunkIndex': chunkIndex,
        if (pageStart != null) 'pageStart': pageStart,
        if (pageEnd != null) 'pageEnd': pageEnd,
        if (heading != null && heading!.isNotEmpty) 'heading': heading,
        'excerpt': excerpt,
        if (subjectId != null && subjectId!.isNotEmpty) 'subjectId': subjectId,
        if (topicId != null && topicId!.isNotEmpty) 'topicId': topicId,
        if (topicConfidence != null && topicConfidence!.isNotEmpty) 'topicConfidence': topicConfidence,
      };
}
