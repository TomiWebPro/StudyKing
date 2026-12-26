import 'dart:convert';

import 'package:studyking/core/data/models/source_figure.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';

class ExtractionResult {
  final String text;
  final String extractionMethod;
  final int? pageCount;
  final List<int> pagesWithoutText;
  final double? ocrConfidence;
  final double? transcriptionConfidence;
  final int? durationSeconds;
  final String? mimeType;
  final String? errorMessage;

  /// Structured classification of [errorMessage] (#1087).
  ///
  /// Callers must branch on this kind, never on the human-readable
  /// [errorMessage]: messages are localized/rewritten freely, kinds are the
  /// protocol. `null` for a non-error result or an unclassified failure.
  final ResultErrorKind? errorKind;
  final List<SourceChunk> chunks;

  /// Images (figures, charts, diagrams) discovered during extraction. `null`
  /// when the extractor does not collect figures; an empty list when the
  /// source had no figures. Persisted onto [Source.figuresJson] so figures
  /// survive ingestion (Vision Next-Term §4.1 / agent_must_read.md §24).
  final List<SourceFigure> figures;

  /// When `true`, the text was truncated to fit within the configured
  /// per-source character ceiling. The student should be told that content
  /// was cut off.
  final bool truncated;

  /// User-visible note explaining why truncation occurred (e.g. file too
  /// large). Set when [truncated] is `true`.
  final String? truncationNote;

  /// Non-fatal problems that did not discard the extracted text (e.g. some
  /// ASR chunks failed but the rest transcribed, or PDF text dropped because
  /// it had no Unicode mapping). Unlike [errorMessage] these keep the result
  /// successful; the pipeline persists them into `extractionMeta` and
  /// surfaces them on [Source.errorMessage] so the student is told part of
  /// the material failed (#2147, #2226).
  final List<String> warnings;

  ExtractionResult({
    required this.text,
    this.extractionMethod = 'direct',
    this.pageCount,
    this.pagesWithoutText = const [],
    this.ocrConfidence,
    this.transcriptionConfidence,
    this.durationSeconds,
    this.mimeType,
    this.errorMessage,
    this.errorKind,
    this.chunks = const [],
    this.figures = const [],
    this.truncated = false,
    this.truncationNote,
    this.warnings = const [],
  });

  bool get isError => errorMessage != null;

  Map<String, dynamic> toMetaJson() {
    final meta = <String, dynamic>{
      'extractionMethod': extractionMethod,
    };
    if (pageCount != null) meta['pageCount'] = pageCount;
    if (pagesWithoutText.isNotEmpty) meta['pagesWithoutText'] = pagesWithoutText;
    if (ocrConfidence != null) meta['ocrConfidence'] = ocrConfidence;
    if (transcriptionConfidence != null) meta['transcriptionConfidence'] = transcriptionConfidence;
    if (durationSeconds != null) meta['durationSeconds'] = durationSeconds;
    if (mimeType != null) meta['mimeType'] = mimeType;
    if (errorMessage != null) meta['errorMessage'] = errorMessage;
    if (warnings.isNotEmpty) meta['warnings'] = warnings;
    if (errorKind != null) meta['errorKind'] = errorKind!.name;
    if (truncated) {
      meta['truncated'] = true;
      if (truncationNote != null) meta['truncationNote'] = truncationNote;
    }
    // Vision integrity: record how many figures survived extraction so the
    // mentor pipeline and tests can audit figure retention (agent_must_read.md
    // §24 / Vision Next-Term §4.1).
    if (figures.isNotEmpty) meta['figureCount'] = figures.length;
    return meta;
  }

  /// Serializes figures to a JSON string that [SourceFigure.parse] can
  /// round-trip. Returns `''` when there are no figures so the storage column
  /// stays empty (not `'[]'`), matching [SourceChunk] conventions.
  String figuresToJson() {
    if (figures.isEmpty) return '';
    return SourceFigure.encode(figures);
  }
  String chunksToJson() {
    if (chunks.isEmpty) return '';
    return jsonEncode(chunks.map((c) => c.toJson()).toList());
  }
}
