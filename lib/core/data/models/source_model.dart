import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/page_metadata.dart';
import 'package:studyking/core/utils/logger.dart';

@HiveType(typeId: 26)
class Source extends HiveObject {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String title;

  @HiveField(2)
  final SourceType type;

  @HiveField(3, defaultValue: '')
  final String content;

  @HiveField(4, defaultValue: '')
  final String subjectId;

  @HiveField(5, defaultValue: '')
  final String topicId;

  @HiveField(6, defaultValue: '')
  final String syllabusId;

  @HiveField(7, defaultValue: '')
  final String sourceUrl;

  @HiveField(8, defaultValue: '')
  final String studentId;

  @HiveField(9, defaultValue: '')
  final String language;

  @HiveField(10, defaultValue: '')
  final String summary;

  @HiveField(11, defaultValue: 'pending')
  final String processingStatus;

  @HiveField(12, defaultValue: '')
  final String extractedText;

  @HiveField(13, defaultValue: [])
  final List<String> generatedQuestionIds;

  @HiveField(14, defaultValue: '')
  final String extractionMethod;

  @HiveField(15, defaultValue: '')
  final String chunks;

  @HiveField(16, defaultValue: '')
  final String extractionMeta;

  @HiveField(17)
  final DateTime? createdAt;

  @HiveField(18, defaultValue: '')
  final String errorMessage;

  @HiveField(19, defaultValue: '')
  final String contentHash;

  @HiveField(20, defaultValue: [])
  final List<String> generatedFlashcardIds;

  @HiveField(21, defaultValue: '')
  final String generatedStudyGuideId;

  @HiveField(22, defaultValue: '')
  final String generatedConceptMapId;

  /// JSON-serialized figure metadata (bytes base64-encoded) extracted from the
  /// source. Figures are discovered during extraction (PDF `/XObject` images or
  /// embedded office assets) and surfaced in the source-revisit UX so students
  /// and the mentor agent can ground chart reconstruction on the original
  /// visuals (Vision Next-Term §4.1 / §24). Mirrors the `chunks` pattern: a
  /// single text column parsed via [SourceFigure.parse].
  @HiveField(23, defaultValue: '')
  final String figuresJson;

  /// Confidence (0.0–1.0) that the chunk→topic classification assigned to this
  /// source's [topicId] is correct — the winning vote share from
  /// [ChunkedContentProcessor.classifyChunks]. Persisted so the mentor LLM can
  /// hedge low-confidence citations instead of treating every topic link as
  /// authoritative (agent_must_read.md §9 correctness mandate;
  /// vision_next_term.md §4.3 validation status). Empty string when no
  /// classification has run (e.g. single-chunk path or syllabus-only source).
  @HiveField(24, defaultValue: '')
  final String topicConfidence;

  /// Which classifier(s) produced [topicId]'s winning votes: `jev`, `llm`,
  /// `jev+llm`, or empty when no classification produced the topic. Recorded
  /// next to [topicConfidence] so a stored confidence is never anonymous about
  /// the classifier that earned it (#3304).
  @HiveField(25, defaultValue: '')
  final String topicClassifier;

  /// Lessons generated from this source by the ingestion pipeline (#3479).
  /// Replaced (not appended) whenever the source is reprocessed with lesson
  /// generation, so a backlink always describes the latest run and stale
  /// lessons never accumulate here. Empty when no lesson was generated.
  @HiveField(26, defaultValue: [])
  final List<String> generatedLessonIds;

  /// Full multi-topic assignment for this source. [topicId] remains the
  /// primary link for back-compat (first element of [topicIds] when non-empty).
  /// Populated by multi-topic classification (`matchTopicNames` +
  /// `resolveClassifiedTopics`) and by syllabus extraction (all extracted
  /// topics). Empty when no classification has run.
  @HiveField(27, defaultValue: [])
  final List<String> topicIds;

  /// Syllabus→topic edges: when [type] is `SourceType.syllabus`, the topic ids
  /// extracted from the syllabus content. Mirrors the [topicIds] for syllabus
  /// sources so syllabus→topic links are explicit and queryable without
  /// scanning all topics. Empty for non-syllabus sources.
  @HiveField(28, defaultValue: [])
  final List<String> syllabusTopicIds;

  Source({
    required this.id,
    required this.title,
    required this.type,
    this.content = '',
    this.subjectId = '',
    this.topicId = '',
    this.syllabusId = '',
    this.sourceUrl = '',
    this.studentId = '',
    this.language = '',
    this.summary = '',
    this.processingStatus = 'pending',
    this.extractedText = '',
    this.generatedQuestionIds = const [],
    this.extractionMethod = '',
    this.chunks = '',
    this.extractionMeta = '',
    this.createdAt,
    this.errorMessage = '',
    this.contentHash = '',
    this.generatedFlashcardIds = const [],
    this.generatedStudyGuideId = '',
    this.generatedConceptMapId = '',
    this.figuresJson = '',
    this.topicConfidence = '',
    this.topicIds = const [],
    this.syllabusTopicIds = const [],
    this.topicClassifier = '',
    this.generatedLessonIds = const [],
  });

  ProcessingStatus get statusEnum => ProcessingStatus.values.firstWhere(
    (e) => e.name == processingStatus,
    orElse: () => ProcessingStatus.pending,
  );

  static final Logger _logger = const Logger('Source');

  /// Physical page numbers with no extracted text, if recorded (#359).
  List<int> get pagesWithoutText {
    if (extractionMeta.isEmpty) return const [];
    try {
      final meta = jsonDecode(extractionMeta);
      if (meta is Map && meta['pagesWithoutText'] is List) {
        final count = meta['pageCount'];
        return (meta['pagesWithoutText'] as List)
            .whereType<int>()
            .where((page) => page > 0 && count is int && page <= count)
            .toSet()
            .toList();
      }
    } catch (e, stack) {
      _logger.w('Failed to parse PDF page metadata', e, stack);
    }
    return const [];
  }

  /// Reads the recorded page count from the source's `extractionMeta` JSON, if
  /// present. Returns null when the meta is absent or unparseable.
  int? get pageCount =>
      SourceExtractionMeta.decode(extractionMeta, sourceId: id).pageCount;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'type': type.name,
    'content': content,
    'subjectId': subjectId,
    'topicId': topicId,
    'syllabusId': syllabusId,
    'sourceUrl': sourceUrl,
    'studentId': studentId,
    'language': language,
    'summary': summary,
    'processingStatus': processingStatus,
    'extractedText': extractedText,
    'generatedQuestionIds': generatedQuestionIds,
    'extractionMethod': extractionMethod,
    'chunks': chunks,
    'extractionMeta': extractionMeta,
    'createdAt': createdAt?.toIso8601String(),
    'errorMessage': errorMessage,
    'contentHash': contentHash,
    'generatedFlashcardIds': generatedFlashcardIds,
    'generatedStudyGuideId': generatedStudyGuideId,
    'generatedConceptMapId': generatedConceptMapId,
    'figuresJson': figuresJson,
    'topicConfidence': topicConfidence,
    'topicIds': topicIds,
    'syllabusTopicIds': syllabusTopicIds,
    'topicClassifier': topicClassifier,
    'generatedLessonIds': generatedLessonIds,
  };

  factory Source.fromJson(Map<String, dynamic> json) => Source(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    type: SourceType.values.firstWhere(
      (e) => e.name == json['type'],
      orElse: () => SourceType.pdf,
    ),
    content: json['content'] as String? ?? '',
    subjectId: json['subjectId'] as String? ?? '',
    topicId: json['topicId'] as String? ?? '',
    syllabusId: json['syllabusId'] as String? ?? '',
    sourceUrl: json['sourceUrl'] as String? ?? '',
    studentId: json['studentId'] as String? ?? '',
    language: json['language'] as String? ?? '',
    summary: json['summary'] as String? ?? '',
    processingStatus: json['processingStatus'] as String? ?? 'pending',
    extractedText: json['extractedText'] as String? ?? '',
    generatedQuestionIds: (json['generatedQuestionIds'] as List<dynamic>?)
            ?.map((e) => e as String)
            .toList() ??
        [],
    extractionMethod: json['extractionMethod'] as String? ?? '',
    chunks: json['chunks'] as String? ?? '',
    extractionMeta: json['extractionMeta'] as String? ?? '',
    createdAt: json['createdAt'] != null ? DateTime.tryParse(json['createdAt'] as String) : null,
    errorMessage: json['errorMessage'] as String? ?? '',
    contentHash: json['contentHash'] as String? ?? '',
    generatedFlashcardIds: (json['generatedFlashcardIds'] as List<dynamic>?)
            ?.map((e) => e as String)
            .toList() ??
        [],
    generatedStudyGuideId: json['generatedStudyGuideId'] as String? ?? '',
    generatedConceptMapId: json['generatedConceptMapId'] as String? ?? '',
    figuresJson: json['figuresJson'] as String? ?? '',
    topicConfidence: json['topicConfidence'] as String? ?? '',
    topicIds: (json['topicIds'] as List<dynamic>?)?.map((e) => e as String).toList() ?? [],
    syllabusTopicIds: (json['syllabusTopicIds'] as List<dynamic>?)
            ?.map((e) => e as String)
            .toList() ??
        [],
    topicClassifier: json['topicClassifier'] as String? ?? '',
    generatedLessonIds: (json['generatedLessonIds'] as List<dynamic>?)
            ?.map((e) => e as String)
            .toList() ??
        [],
  );

  Source copyWith({
    String? id,
    String? title,
    SourceType? type,
    String? content,
    String? subjectId,
    String? topicId,
    String? syllabusId,
    String? sourceUrl,
    String? studentId,
    String? language,
    String? summary,
    String? processingStatus,
    String? extractedText,
    List<String>? generatedQuestionIds,
    String? extractionMethod,
    String? chunks,
    String? extractionMeta,
    DateTime? createdAt,
    String? errorMessage,
    String? contentHash,
    List<String>? generatedFlashcardIds,
    String? generatedStudyGuideId,
    String? generatedConceptMapId,
    String? figuresJson,
    String? topicConfidence,
    List<String>? topicIds,
    List<String>? syllabusTopicIds,
    String? topicClassifier,
    List<String>? generatedLessonIds,
  }) {
    return Source(
      id: id ?? this.id,
      title: title ?? this.title,
      type: type ?? this.type,
      content: content ?? this.content,
      subjectId: subjectId ?? this.subjectId,
      topicId: topicId ?? this.topicId,
      syllabusId: syllabusId ?? this.syllabusId,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      studentId: studentId ?? this.studentId,
      language: language ?? this.language,
      summary: summary ?? this.summary,
      processingStatus: processingStatus ?? this.processingStatus,
      extractedText: extractedText ?? this.extractedText,
      generatedQuestionIds: generatedQuestionIds ?? this.generatedQuestionIds,
      extractionMethod: extractionMethod ?? this.extractionMethod,
      chunks: chunks ?? this.chunks,
      extractionMeta: extractionMeta ?? this.extractionMeta,
      createdAt: createdAt ?? this.createdAt,
      errorMessage: errorMessage ?? this.errorMessage,
      contentHash: contentHash ?? this.contentHash,
      generatedFlashcardIds: generatedFlashcardIds ?? this.generatedFlashcardIds,
      generatedStudyGuideId: generatedStudyGuideId ?? this.generatedStudyGuideId,
      generatedConceptMapId: generatedConceptMapId ?? this.generatedConceptMapId,
      figuresJson: figuresJson ?? this.figuresJson,
      topicConfidence: topicConfidence ?? this.topicConfidence,
      topicIds: topicIds ?? this.topicIds,
      syllabusTopicIds: syllabusTopicIds ?? this.syllabusTopicIds,
      topicClassifier: topicClassifier ?? this.topicClassifier,
      generatedLessonIds: generatedLessonIds ?? this.generatedLessonIds,
    );
  }
}

/// Typed codec for the JSON stored in [Source.extractionMeta].
///
/// The field is one stringly-typed blob written by several pipeline stages
/// (scraped page metadata, the extracted page count and the extractor's
/// statistics). This class is the single owner of its encode/decode: readers
/// and writers must go through it instead of `jsonDecode`-ing the field by
/// hand, so a malformed or partial value is interpreted the same way
/// everywhere.
class SourceExtractionMeta {
  /// Key holding the scraped [PageMetadata] map.
  static const String pageMetadataKey = 'pageMetadata';

  /// Key holding the extractor's page count.
  static const String pageCountKey = 'pageCount';

  /// Scraped web-page metadata, when the source came from a URL.
  final PageMetadata? pageMetadata;

  /// Number of pages/units reported by the extractor.
  final int? pageCount;

  /// Every other extraction statistic (method, confidences, truncation,
  /// figure count, ...), preserved verbatim.
  final Map<String, dynamic> extraction;

  const SourceExtractionMeta({
    this.pageMetadata,
    this.pageCount,
    this.extraction = const <String, dynamic>{},
  });

  static const SourceExtractionMeta empty = SourceExtractionMeta();

  bool get isEmpty =>
      (pageMetadata == null || pageMetadata!.isEmpty) &&
      pageCount == null &&
      extraction.isEmpty;

  /// Decodes [raw]. Malformed or non-map JSON yields [empty] with a warning
  /// log instead of throwing, so one corrupt source never fails a screen.
  factory SourceExtractionMeta.decode(String raw, {String? sourceId}) {
    if (raw.isEmpty) return empty;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return empty;
      final map = Map<String, dynamic>.from(decoded);
      final pageRaw = map.remove(pageMetadataKey);
      final countRaw = map.remove(pageCountKey);
      return SourceExtractionMeta(
        pageMetadata: pageRaw is Map
            ? PageMetadata.fromMap(Map<String, dynamic>.from(pageRaw))
            : null,
        pageCount: countRaw is int ? countRaw : null,
        extraction: map,
      );
    } catch (e, stack) {
      Source._logger.w(
        'Failed to parse extractionMeta'
        '${sourceId == null ? '' : ' for source $sourceId'}',
        e,
        stack,
      );
      return empty;
    }
  }

  /// Builds the meta from an extractor's `toMetaJson()` map plus optional
  /// scraped [pageMetadata], keeping [pageCountKey] in its typed slot.
  factory SourceExtractionMeta.fromMetaJson(
    Map<String, dynamic> meta, {
    PageMetadata? pageMetadata,
  }) {
    final map = Map<String, dynamic>.from(meta);
    final countRaw = map.remove(pageCountKey);
    return SourceExtractionMeta(
      pageMetadata: pageMetadata,
      pageCount: countRaw is int ? countRaw : null,
      extraction: map,
    );
  }

  SourceExtractionMeta withPageMetadata(PageMetadata? page) {
    if (page == null || page.isEmpty) return this;
    return SourceExtractionMeta(
      pageMetadata: page,
      pageCount: pageCount,
      extraction: extraction,
    );
  }

  /// Returns a copy with [key] set in the extraction statistics, preserving
  /// every other entry.
  SourceExtractionMeta withExtractionEntry(String key, Object? value) {
    return SourceExtractionMeta(
      pageMetadata: pageMetadata,
      pageCount: pageCount,
      extraction: {...extraction, key: value},
    );
  }

  /// Merges [page] into the already-encoded [raw] meta, returning [raw]
  /// unchanged when there is nothing to persist.
  static String mergePageMetadata(String raw, PageMetadata? page) {
    if (page == null || page.isEmpty) return raw;
    return SourceExtractionMeta.decode(raw)
        .withPageMetadata(page)
        .encode();
  }

  /// Encodes to the stored form; the empty meta stays `''` (the storage
  /// default) instead of `'{}'`.
  String encode() => isEmpty ? '' : jsonEncode(toJson());

  Map<String, dynamic> toJson() => {
        ...extraction,
        if (pageCount != null) pageCountKey: pageCount,
        if (pageMetadata != null && !pageMetadata!.isEmpty)
          pageMetadataKey: pageMetadata!.toMap(),
      };
}
