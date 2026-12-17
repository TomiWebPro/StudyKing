import 'dart:convert';
import 'dart:io' show File;
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import 'package:html/dom.dart' show Document, Element;
import 'package:html/parser.dart' show parse;

import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/data/extraction/pdf_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_pipeline.dart';
import 'package:studyking/core/data/models/source_figure.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/features/ingestion/services/extraction_result.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';

class DocumentExtractor {
  static final Logger _logger = const Logger('DocumentExtractor');

  /// Hard ceiling on extracted text length. Files producing more text than
  /// this are truncated so ingestion never loads unbounded content into RAM
  /// or blows the LLM token budget. ~250k chars ≈ 62k tokens, well within
  /// safe limits for downstream classification/summarization/generation.
  static const int maxCharsPerSource = 250000;

  /// Per-chunk ceiling mirroring [ChunkedContentProcessor.maxCharsPerChunk].
  /// Extraction chunks are pre-split to this size so the pipeline never
  /// builds a single giant prompt from one oversized chunk, and the capped
  /// chunk list (not just the text) fits the per-source ceiling above.
  static const int maxCharsPerChunk = 3000;

  static final _headingPatterns = [
    RegExp(r'^#{1,6}\s+(.+)$', multiLine: true),
    RegExp(r'^(.+)\n={3,}$', multiLine: true),
    RegExp(r'^(.+)\n-{3,}$', multiLine: true),
  ];

  /// Matches textbook-style chapter/section headings (case-insensitive).
  /// "Chapter 1", "Section 2.3", "Unit I", "Lesson 3", "Appendix B",
  /// "Chapter 1.2 Title", "Section 3.1 The Methods".
  static final _chapterHeadingRegex = RegExp(
    r'^(?:Chapter|Section|Unit|Lesson|Appendix)\s+[IVXLCDMivxlcdm\d]+(?:\.\d+)*(?:\.|\s+-\s+)?(?:[ \t]+.+)?$',
    caseSensitive: false,
  );

  /// Matches multi-level numbered headings (e.g. "1.1 Intro", "2.3.4 Deep Dive").
  /// Requires at least one decimal sub-level ({1,}) to avoid matching bare
  /// values like "1.5" in running prose.
  static final _numberedHeadingRegex = RegExp(
    r'^[1-9]\d{0,7}(?:\.\d+){1,}\.?\s+\S[^\n]*$',
  );

  final PdfExtractor _pdfExtractor;
  final OcrExtractor _ocrExtractor;
  final TranscriptionExtractor _transcriptionExtractor;
  final TranscriptionPipeline? _transcriptionPipeline;
  final String modelId;

  DocumentExtractor({
    PdfExtractor? pdfExtractor,
    OcrExtractor? ocrExtractor,
    TranscriptionExtractor? transcriptionExtractor,
    TranscriptionPipeline? transcriptionPipeline,
    LlmService? llmService,
    required this.modelId,
    required String localeName,
    OcrMode ocrMode = OcrMode.hybrid,
    AsrEngine? asrEngine,
  })  : _pdfExtractor = pdfExtractor ?? PdfExtractor(),
        _ocrExtractor = ocrExtractor ??
            OcrExtractor(
              mode: ocrMode,
              llmService: llmService,
              modelId: modelId,
              localeName: localeName,
            ),
        _transcriptionExtractor = transcriptionExtractor ??
            TranscriptionExtractor(llmService: llmService, modelId: modelId, localeName: localeName, asrEngine: asrEngine),
        _transcriptionPipeline = transcriptionPipeline;

  Future<ExtractionResult> extractText({
    required String rawContent,
    required SourceType sourceType,
    String? sourceUrl,
  }) async {
    late ExtractionResult result;
    switch (sourceType) {
      case SourceType.pdf:
      case SourceType.document:
      case SourceType.textbook:
      case SourceType.syllabus:
        result = await _extractPdfOrDocument(rawContent, sourceType);
        break;
      case SourceType.lectureNotes:
      case SourceType.externalResource:
        // A bare URL is not readable content: the student must scrape it first
        // (or paste real text). Never persist a URL string as `extractedText`
        // so downstream LLM stages never run on a URL as if it were material.
        // A `file://` URI (e.g. a picked .txt upload) is not readable content
        // either (#2327): read the referenced file instead of storing its path.
        if (_isFileUri(rawContent)) {
          result = _extractTextFile(rawContent);
        } else {
          result = _looksLikeUrl(rawContent)
              ? ExtractionResult(
                  text: '',
                  extractionMethod: 'web_no_content',
                  errorMessage:
                      'This web URL could not be scraped for readable '
                      'content. Fetch the page text first or paste the material '
                      'directly.',
                )
              : ExtractionResult(text: rawContent, extractionMethod: 'direct');
        }
        break;
      case SourceType.webPage:
        result = _extractWebPage(rawContent, sourceUrl);
        break;
      case SourceType.image:
        result = await _extractImage(rawContent);
        break;
      case SourceType.video:
        result = await _extractVideo(rawContent, sourceUrl);
        break;
      case SourceType.audio:
        result = await _extractAudio(rawContent, sourceUrl);
        break;
    }
    return _truncateIfExceeds(result);
  }

  /// Enforces the per-source character ceiling. If the extracted text exceeds
  /// [maxCharsPerSource], it is truncated and a user-visible note is attached
  /// so the student understands content was cut off. The chunk stream is
  /// capped to the same budget (trimming the boundary chunk, dropping the
  /// rest) so the full payload can neither reach the LLM nor be persisted
  /// via `chunksToJson()`. Error results are never truncated — the error
  /// must be surfaced as-is.
  ExtractionResult _truncateIfExceeds(ExtractionResult result) {
    if (result.isError) return result;
    if (result.truncated || result.text.length <= maxCharsPerSource) return result;

    final truncatedText = result.text.substring(0, maxCharsPerSource);
    final cappedChunks = _capChunks(result.chunks, maxCharsPerSource);
    return ExtractionResult(
      text: truncatedText,
      extractionMethod: result.extractionMethod,
      pageCount: result.pageCount,
      ocrConfidence: result.ocrConfidence,
      transcriptionConfidence: result.transcriptionConfidence,
      durationSeconds: result.durationSeconds,
      mimeType: result.mimeType,
      errorMessage: result.errorMessage,
      chunks: cappedChunks,
      figures: result.figures,
      warnings: result.warnings,
      truncated: true,
      truncationNote: 'Content truncated to $maxCharsPerSource characters '
          '(source exceeds token ceiling). Some material may be missing.',
    );
  }

  /// Trims [chunks] so their combined text fits within [budget] characters,
  /// preserving order. The chunk straddling the boundary is trimmed and later
  /// chunks are dropped; surviving indices are re-sequenced from zero.
  static List<SourceChunk> _capChunks(List<SourceChunk> chunks, int budget) {
    if (chunks.isEmpty) return chunks;
    final capped = <SourceChunk>[];
    var used = 0;
    for (final chunk in chunks) {
      if (used >= budget) break;
      final remaining = budget - used;
      final text = chunk.text.length <= remaining
          ? chunk.text
          : chunk.text.substring(0, remaining);
      capped.add(SourceChunk(
        chunkIndex: capped.length,
        pageStart: chunk.pageStart,
        pageEnd: chunk.pageEnd,
        text: text,
        heading: chunk.heading,
      ));
      used += text.length;
    }
    return capped;
  }

  /// True when [value] is a bare, scannable URL (no surrounding prose).
  /// Such values are never readable content and must never be persisted as
  /// `extractedText` (Vision Next-Term §3.1 content grounding).
  static bool _looksLikeUrl(String value) {
    final v = value.trim();
    return v.startsWith('http://') || v.startsWith('https://');
  }

  /// True when [value] is a `file://` URI referencing a local file. Such
  /// references are never readable content themselves (#2327): the file must
  /// be opened, or extraction must fail explicitly, instead of persisting
  /// the URI path as `extractedText`.
  static bool _isFileUri(String value) => value.startsWith('file://');

  /// Reads the plain-text file referenced by the `file://` URI [rawContent]
  /// (#2327). Short files are returned verbatim — there is no minimum-length
  /// gate — while a missing, empty, or unreadable file yields an explicit
  /// error result with empty text rather than the URI itself.
  ExtractionResult _extractTextFile(String rawContent) {
    if (kIsWeb) {
      return ExtractionResult(
        text: '',
        extractionMethod: 'file_web_unsupported',
        errorMessage: 'Files cannot be read directly on web. '
            'Open the file and paste its text instead.',
      );
    }
    final filePath = rawContent.substring(7);
    final file = File(filePath);
    if (!file.existsSync()) {
      _logger.w('Text file not found for file URI: $rawContent');
      return ExtractionResult(
        text: '',
        extractionMethod: 'file_unreadable',
        errorMessage: 'The file could not be found, so its text could not '
            'be extracted. Pick the file again or paste its text directly.',
      );
    }
    try {
      final content = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
      if (content.trim().isEmpty) {
        return ExtractionResult(
          text: '',
          extractionMethod: 'file_empty',
          errorMessage: 'The file is empty, so there is no text to extract.',
        );
      }
      final chunks = _chunkContent(content);
      return ExtractionResult(
        text: content,
        extractionMethod: 'file_read',
        pageCount: chunks.isNotEmpty ? chunks.length : null,
        chunks: chunks,
      );
    } catch (e) {
      _logger.w('Failed to read text file "$filePath": $e');
      return ExtractionResult(
        text: '',
        extractionMethod: 'file_unreadable',
        errorMessage: 'The file could not be read: $e',
      );
    }
  }

  // --- Figure (image/chart/diagram) extraction (Vision Next-Term section 4.1) ---

  /// Converts PDF image XObjects into [SourceFigure]s so figures survive
  /// ingestion. `null`/empty image lists produce an empty list.
  static List<SourceFigure> figuresFromPdfImages(List<PdfPageImage>? images) {
    if (images == null || images.isEmpty) return const [];
    final result = <SourceFigure>[];
    for (final img in images) {
      if (img.bytes.isEmpty) continue;
      result.add(SourceFigure(
        pageNumber: img.pageNumber,
        bytes: img.bytes,
        caption: img.name ?? '',
        mimeType: _mimeTypeForPdfImage(img),
        source: 'pdf',
      ));
    }
    return result;
  }

  /// Derives a MIME type from a [PdfPageImage]'s filter and color space.
  static String _mimeTypeForPdfImage(PdfPageImage img) {
    final filter = img.filter ?? '';
    final f = filter.normalized;
    if (f.contains('dct') || f.contains('jpeg')) return 'image/jpeg';
    if (f.contains('jpx')) return 'image/jp2';
    if (f.contains('jbig')) return 'image/jbig2';
    if (f.contains('ccitt')) return 'image/tiff';
    return 'image/png';
  }

  /// Reads the bytes of an embedded office asset at [resolvedPath] inside the
  /// [archive] and wraps them as a [SourceFigure]. Returns `null` when the
  /// asset is missing or empty so callers can skip it gracefully.
  static SourceFigure? figureFromArchiveAsset(
    Archive archive,
    String resolvedPath, {
    int pageNumber = 0,
    String caption = '',
    String mimeType = '',
  }) {
    if (resolvedPath.isEmpty) return null;
    late final ArchiveFile archiveFile;
    var found = false;
    for (final f in archive.files) {
      if (f.name == resolvedPath) {
        archiveFile = f;
        found = true;
        break;
      }
    }
    if (!found || archiveFile.size == 0) return null;
    final content = archiveFile.content;
    if (content is! List<int>) return null;
    final bytes = Uint8List.fromList(content);
    if (bytes.isEmpty) return null;
    return SourceFigure(
      pageNumber: pageNumber,
      bytes: bytes,
      caption: caption,
      mimeType: mimeType.isNotEmpty ? mimeType : _mimeTypeFromExtension(resolvedPath),
      source: 'office',
    );
  }

  /// Maps a file extension (from an archive asset name) to a MIME type.
  static String _mimeTypeFromExtension(String path) {
    final parts = path.split('.');
    if (parts.length < 2) return 'application/octet-stream';
    final ext = parts.last.normalized;
    if (ext == 'png') return 'image/png';
    if (ext == 'jpg' || ext == 'jpeg') return 'image/jpeg';
    if (ext == 'gif') return 'image/gif';
    if (ext == 'webp') return 'image/webp';
    if (ext == 'bmp') return 'image/bmp';
    if (ext == 'tiff' || ext == 'tif') return 'image/tiff';
    return 'application/octet-stream';
  }

  /// Removes dead image-placeholder strings emitted by office-doc extractors
  /// (`[img:word/media/image1.png]`, `[Image: word/media/image1.png]`) and the
  /// "Embedded Images" reference footer so no raw `[img:]` strings ever leak
  /// into extracted text and downstream LLM prompts
  /// (agent_must_read section 9 / Vision Next-Term section 3.1 content
  /// grounding). Applied as a safety net so the no-leak invariant holds
  /// regardless of extractor path.
  static String stripImagePlaceholders(String text) {
    if (text.isEmpty) return text;
    var cleaned = text;
    cleaned = cleaned.replaceAll(RegExp(r'\[img:[^\]]*\]'), '');
    cleaned = cleaned.replaceAll(RegExp(r'-\s*\[Image:[^\]]*\]'), '');
    cleaned = cleaned.replaceAll(
      RegExp(r'\n---\n\*\*Embedded Images:\*\*.*\n?', dotAll: true),
      '',
    );
    cleaned = cleaned.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return cleaned.trim();
  }

  Future<ExtractionResult> _extractPdfOrDocument(
    String rawContent,
    SourceType sourceType,
  ) async {
    if (kIsWeb && rawContent.startsWith('file://')) {
      // #2327: never persist the `file://` URI itself as extracted text.
      return ExtractionResult(
        text: '',
        extractionMethod: 'pdf_web_unsupported',
        errorMessage: 'Files cannot be read directly on web. '
            'Open the file and paste its text instead.',
      );
    }

    if (rawContent.isEmpty) {
      return ExtractionResult(text: '', extractionMethod: 'pdf_empty');
    }

    if (rawContent.startsWith('file://')) {
      final filePath = rawContent.substring(7);
      final file = File(filePath);
      if (file.existsSync()) {
        try {
          final bytes = file.readAsBytesSync();
          final isZip = bytes.length >= 4 &&
              bytes[0] == 0x50 && bytes[1] == 0x4B &&
              bytes[2] == 0x03 && bytes[3] == 0x04;

          if (isZip) {
            final extension = filePath.split('.').last.normalized;
            try {
              final (text, figures) = _extractFromZip(bytes, extension);
              if (text.isNotEmpty || figures.isNotEmpty) {
                final chunks = _chunkContent(text);
                return ExtractionResult(
                  text: stripImagePlaceholders(text),
                  extractionMethod: '${extension}_parsed',
                  pageCount: chunks.isNotEmpty ? chunks.length : null,
                  chunks: chunks,
                  figures: figures,
                );
              }
            } catch (e) {
              _logger.w('Failed to parse $extension archive: $e');
              return ExtractionResult(
                text: '',
                extractionMethod: '${extension}_parse_failed',
                errorMessage: 'Failed to extract text from $extension file: $e',
              );
            }
          }

          final extension = filePath.split('.').last.normalized;
          if (extension == 'rtf') {
            final content = utf8.decode(bytes, allowMalformed: true);
            if (content.startsWith('{\\rtf') || content.length > 50) {
              final text = _extractRtf(content);
              if (text.isNotEmpty) {
                final chunks = _chunkContent(text);
                return ExtractionResult(
                  text: text,
                  extractionMethod: 'rtf_parsed',
                  pageCount: chunks.isNotEmpty ? chunks.length : null,
                  chunks: chunks,
                );
              }
            }
          }

          // Plain-text files (txt/md) are read verbatim at any length
          // (#2327): the PDF extractor cannot read them, and the generic
          // decode below used to require > 50 chars, letting short notes
          // fall through to the rawContent fallback (the file URI itself).
          if (extension == 'txt' || extension == 'md' || extension == 'markdown') {
            final content = utf8.decode(bytes, allowMalformed: true);
            if (content.trim().isEmpty) {
              return ExtractionResult(
                text: '',
                extractionMethod: 'file_empty',
                errorMessage:
                    'The file is empty, so there is no text to extract.',
              );
            }
            final chunks = _chunkContent(content);
            return ExtractionResult(
              text: content,
              extractionMethod: 'file_read',
              pageCount: chunks.isNotEmpty ? chunks.length : null,
              chunks: chunks,
            );
          }

          if (!isZip) {
            final pdfResult = await _pdfExtractor.extractFromFile(filePath);
            final extracted = pdfResult.fold(
              (data) {
                if (data.text.isNotEmpty) {
                  final chunks = _chunkContent(data.text);
                  return ExtractionResult(
                    text: data.text,
                    extractionMethod: data.extractionMethod,
                    pageCount: data.pageCount,
                    chunks: chunks,
                    figures: figuresFromPdfImages(data.images),
                    // #2226: CID/Type0 text with no /ToUnicode mapping is
                    // dropped by the PDF extractor; carry the flag so the
                    // student is warned instead of silently losing content.
                    warnings: data.hasUnmappedCidText
                        ? const [
                            'Some text in this PDF could not be decoded '
                                '(missing Unicode mapping) and was dropped. '
                                'The extracted content may be incomplete.',
                          ]
                        : const [],
                  );
                }
                return null;
              },
              (_) => null,
            );
            if (extracted != null) return extracted;
          }

          final content = utf8.decode(bytes, allowMalformed: true);
          if (content.length > 50) {
            final chunks = _chunkContent(content);
            return ExtractionResult(
              text: content,
              extractionMethod: 'file_read',
              pageCount: chunks.isNotEmpty ? chunks.length : null,
              chunks: chunks,
            );
          }
        } catch (e) {
          _logger.w('Failed to read file: $e');
        }
      }
    }

    if (_isFileUri(rawContent)) {
      // #2327: the file was missing, unreadable, empty, or decoded to too
      // little text. Never fall back to persisting the `file://` URI itself
      // as extracted text — fail explicitly with empty text instead.
      _logger.w('Could not extract text from file URI: $rawContent');
      return ExtractionResult(
        text: '',
        extractionMethod: 'file_unreadable',
        errorMessage: 'The file could not be read. It may be missing, empty, '
            'or in an unsupported format.',
      );
    }

    final split = _splitFallbackText(rawContent);
    final heading = _detectHeading(rawContent);
    final extractionMethod = 'pdf_text_direct';
    if (split.isNotEmpty) {
      // Preserve the historical single-chunk shape (page range + heading)
      // when the content fits in one chunk.
      final chunks = split.length == 1
          ? <SourceChunk>[
              SourceChunk(
                chunkIndex: 0,
                pageStart: 1,
                pageEnd: 1,
                text: split.first.text,
                heading: heading,
              ),
            ]
          : split;
      return ExtractionResult(
        text: rawContent,
        extractionMethod: extractionMethod,
        pageCount: chunks.length > 1 ? chunks.length : null,
        chunks: chunks,
      );
    }
    return ExtractionResult(
      text: rawContent,
      extractionMethod: extractionMethod,
    );
  }

  /// Splits pasted/plain-document text into chunks of at most
  /// [maxCharsPerChunk] characters. Paragraphs are packed greedily (a blank
  /// line separates paragraphs); a single paragraph larger than the ceiling
  /// is hard-sliced. Previously this path returned one [SourceChunk] holding
  /// the entire raw content, bypassing the per-chunk ceiling downstream.
  List<SourceChunk> _splitFallbackText(String rawContent) {
    final paragraphs = rawContent
        .split(RegExp(r'\n\s*\n'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (paragraphs.isEmpty) return [];
    final chunks = <SourceChunk>[];
    final buffer = StringBuffer();
    void flush() {
      final text = buffer.toString().trim();
      buffer.clear();
      if (text.isEmpty) return;
      chunks.add(SourceChunk(
        chunkIndex: chunks.length,
        text: text,
        heading: _detectHeading(text),
      ));
    }

    for (final paragraph in paragraphs) {
      if (paragraph.length > maxCharsPerChunk) {
        flush();
        var start = 0;
        while (start < paragraph.length) {
          final end = (start + maxCharsPerChunk).clamp(0, paragraph.length);
          chunks.add(SourceChunk(
            chunkIndex: chunks.length,
            text: paragraph.substring(start, end),
            heading: start == 0 ? _detectHeading(paragraph) : null,
          ));
          start = end;
        }
        continue;
      }
      if (buffer.isNotEmpty &&
          buffer.length + paragraph.length + 2 > maxCharsPerChunk) {
        flush();
      }
      if (buffer.isNotEmpty) buffer.write('\n\n');
      buffer.write(paragraph);
    }
    flush();
    return chunks;
  }

  ExtractionResult _extractWebPage(String rawContent, String? sourceUrl) {
    final isHtml = rawContent.trim().startsWith('<') &&
        rawContent.contains('</');
    if (isHtml) {
      final text = stripHtmlToText(rawContent);
      return ExtractionResult(
        text: text,
        extractionMethod: 'html_stripped',
      );
    }
    // A bare URL is not readable content. The upload screen must scrape it
    // first (Fetch) or the student must paste the material directly. Never
    // persist the URL string as `extractedText`.
    if (_looksLikeUrl(rawContent)) {
      return ExtractionResult(
        text: '',
        extractionMethod: 'web_no_content',
        errorMessage: 'This web URL could not be scraped for readable content. '
            'Fetch the page text first or paste the material directly.',
      );
    }
    return ExtractionResult(text: rawContent, extractionMethod: 'web_direct');
  }

  Future<ExtractionResult> _extractImage(String rawContent) async {
    final ocrResult = await _ocrExtractor.extractText(
      rawContent: rawContent,
      sourceUrl: null,
    );

    if (ocrResult.text.isNotEmpty) {
      return ExtractionResult(
        text: ocrResult.text,
        extractionMethod: ocrResult.extractionMethod,
        ocrConfidence: ocrResult.confidence,
        mimeType: rawContent.startsWith('file://')
            ? _detectMimeType(rawContent.substring(7))
            : null,
      );
    }

    if (ocrResult.isError) {
      return ExtractionResult(
        text: rawContent,
        extractionMethod: ocrResult.extractionMethod,
        errorMessage: ocrResult.errorMessage,
      );
    }

    // OCR produced no text (and no explicit error): no readable text layer.
    // Never persist the raw file path/URL as `extractedText` — surface an
    // explicit failure so the pipeline halts with a student-readable reason.
    return ExtractionResult(
      text: '',
      extractionMethod: 'image_unavailable',
      errorMessage: 'No text could be read from this image. Use a clearer '
          'photo/scan or a document with a text layer.',
      mimeType: rawContent.startsWith('file://')
          ? _detectMimeType(rawContent.substring(7))
          : null,
    );
  }

  Future<ExtractionResult> _extractVideo(
    String rawContent,
    String? sourceUrl,
  ) async {
    final pipeline = _transcriptionPipeline;
    final result = pipeline != null
        ? await pipeline.transcribe(rawContent: rawContent, sourceUrl: sourceUrl)
        : await _transcriptionExtractor.transcribeVideo(
            rawContent: rawContent,
            sourceUrl: sourceUrl,
          );

    if (result.text.isNotEmpty) {
      return ExtractionResult(
        text: result.text,
        extractionMethod: result.extractionMethod,
        durationSeconds: result.durationSeconds,
        transcriptionConfidence: result.confidence,
      );
    }

    if (result.isError) {
      return ExtractionResult(
        text: '',
        extractionMethod: result.extractionMethod,
        errorMessage: result.errorMessage ?? 'Transcription failed',
        durationSeconds: result.durationSeconds,
      );
    }
    final effectiveUrl = sourceUrl ?? rawContent;
    if (effectiveUrl.contains('youtube.com') || effectiveUrl.contains('youtu.be')) {
      return ExtractionResult(
        text: '',
        extractionMethod: 'youtube_transcript_missing',
        errorMessage: 'No YouTube transcript was available and no offline ASR '
            'engine is configured. Add an ASR key, upload captions, or paste '
            'the transcript.',
        durationSeconds: null,
      );
    }
    if (effectiveUrl.startsWith('http://') || effectiveUrl.startsWith('https://')) {
      return ExtractionResult(
        text: '',
        extractionMethod: 'video_transcript_missing',
        errorMessage: 'No transcript could be extracted from this video URL. '
            'Transcribe the audio locally or provide a captions URL.',
        durationSeconds: null,
      );
    }
    return ExtractionResult(
      text: '',
      extractionMethod: 'video_no_content',
      errorMessage: 'No transcriptable content was found for this video input.',
    );
  }

  Future<ExtractionResult> _extractAudio(
    String rawContent,
    String? sourceUrl,
  ) async {
    final pipeline = _transcriptionPipeline;
    final result = pipeline != null
        ? await pipeline.transcribe(rawContent: rawContent, sourceUrl: sourceUrl)
        : await _transcriptionExtractor.transcribeAudio(
            rawContent: rawContent,
            sourceUrl: sourceUrl,
          );

    if (result.text.isNotEmpty) {
      return ExtractionResult(
        text: result.text,
        extractionMethod: result.extractionMethod,
        durationSeconds: result.durationSeconds,
        transcriptionConfidence: result.confidence,
      );
    }

    if (result.isError) {
      return ExtractionResult(
        text: '',
        extractionMethod: result.extractionMethod,
        errorMessage: result.errorMessage ?? 'Transcription failed',
        durationSeconds: result.durationSeconds,
      );
    }
    final effectiveUrl = sourceUrl ?? rawContent;
    if (effectiveUrl.startsWith('http://') || effectiveUrl.startsWith('https://')) {
      return ExtractionResult(
        text: '',
        extractionMethod: 'audio_transcript_missing',
        errorMessage: 'No transcript could be extracted from this audio URL. '
            'Transcribe the audio locally or provide a captions URL.',
      );
    }
    return ExtractionResult(
      text: '',
      extractionMethod: 'audio_no_content',
      errorMessage: 'No transcriptable content was found for this audio input.',
    );
  }

  List<SourceChunk> _chunkContent(String text) {
    if (text.trim().isEmpty) return [];

    final chunks = <SourceChunk>[];
    final paragraphs = text.split(RegExp(r'\n\s*\n'));

    for (var i = 0; i < paragraphs.length; i++) {
      final para = paragraphs[i].trim();
      if (para.isEmpty) continue;
      final heading = _detectHeading(para);
      chunks.add(SourceChunk(
        chunkIndex: chunks.length,
        text: para,
        heading: heading,
      ));
    }

    // Enforce the per-chunk ceiling and never yield zero chunks for
    // non-empty text (#1083): a single-paragraph office document (DOCX/
    // PPTX/XLSX/ODT emit single newlines) or any oversized paragraph must
    // fall back to _splitFallbackText, which packs/slices to
    // maxCharsPerChunk.
    if (chunks.isEmpty ||
        chunks.any((c) => c.text.length > maxCharsPerChunk)) {
      return _splitFallbackText(text);
    }
    return chunks;
  }

  String? _detectHeading(String text) {
    for (final pattern in _headingPatterns) {
      final match = pattern.firstMatch(text);
      if (match != null) {
        return match.group(1)?.trim();
      }
    }
    final chapterHeading = _detectChapterHeading(text);
    if (chapterHeading != null) {
      return chapterHeading;
    }
    final lines = text.split('\n');
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty &&
          trimmed.length < 100 &&
          !trimmed.endsWith('.') &&
          trimmed == trimmed.toUpperCase()) {
        return trimmed;
      }
    }
    return null;
  }

  /// Detects textbook-style chapter/section/numbered headings on any line
  /// within [text]. Returns the trimmed heading line, or null if no
  /// chapter or numbered heading is found.
  String? _detectChapterHeading(String text) {
    final lines = text.split('\n');
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (_chapterHeadingRegex.hasMatch(trimmed)) {
        return trimmed;
      }
      if (_numberedHeadingRegex.hasMatch(trimmed)) {
        return trimmed;
      }
    }
    return null;
  }

  /// Converts an HTML document into cleaned main-content text using a proper
  /// DOM parser. This is a Readability-style two-pass extraction: non-content
  /// subtrees (script/style/nav/aside/footer/...) are removed, the most text-
  /// dense block is selected as the main content together with its relevant
  /// sibling candidates and any headings outside it (#2328), and the result
  /// is rendered with empty lines dropped. Falls back to naive tag-stripping
  /// if parsing fails.
  static String stripHtmlToText(String html) {
    try {
      final doc = parse(html);
      final mains = _extractMainContentNodes(doc);
      return mains.map(_renderMainText).join('\n\n').trim();
    } catch (e) {
      _logger.w('HTML DOM parse failed; falling back to tag strip', e);
      return _fallbackStripTags(html);
    }
  }

  static final _removeTags = [
    'script',
    'style',
    'noscript',
    'header',
    'nav',
    'footer',
    'aside',
    'iframe',
    'svg',
    'template',
    'form',
    'button',
  ];

  static const _boilerplateKeywords = [
    'sidebar',
    'side-bar',
    'aside',
    'advert',
    'ad-',
    'adv-',
    'banner',
    'menu',
    'navbar',
    'breadcrumb',
    'comment',
    'promo',
    'social',
    'share',
    'related',
    'popup',
    'cookie',
    'modal',
    'newsletter',
    'footer',
    'header',
    'nav',
  ];

  static const _terminalBlockTags = {
    'p',
    'li',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'blockquote',
    'pre',
    'td',
    'th',
    'dd',
    'dt',
    'address',
    'caption',
    'figcaption',
  };

  /// Minimum fraction of the winning candidate's score for a sibling
  /// candidate to count as relevant main content (#2328).
  static const double _siblingScoreThreshold = 0.2;

  /// Returns the DOM node(s) that hold the article's main content (#2328).
  ///
  /// Rendering only the single top-scoring element silently drops sibling
  /// headings/paragraphs on flat pages, so instead: when the winner holds
  /// less than half of the (cleaned) document text the whole cleaned root is
  /// used; otherwise every candidate scoring at least
  /// [_siblingScoreThreshold] of the winner is kept, plus every heading
  /// outside the kept subtrees, and the kept nodes are rendered via their
  /// lowest common ancestor so document order and intermediate content
  /// survive without duplicating nested candidates.
  static List<Element> _extractMainContentNodes(Document doc) {
    for (final tag in _removeTags) {
      doc.querySelectorAll(tag).forEach((e) => e.remove());
    }
    // Figures are kept so their `<figcaption>` text survives (#2586); only
    // their media descendants are dropped.
    doc
        .querySelectorAll('figure img, figure svg, figure picture, figure video')
        .forEach((e) => e.remove());

    doc.querySelectorAll('[class],[id],[role]').forEach((e) {
      final signature =
          '${e.className} ${e.id} ${e.attributes['role'] ?? ''}'.toLowerCase();
      if (_boilerplateKeywords.any((k) => signature.contains(k))) {
        e.remove();
      }
    });

    final root = doc.body ?? doc.documentElement;
    if (root == null) return [doc.documentElement!];

    final candidates = <Element, double>{};
    final scoreNodes = root.querySelectorAll(
      'p, div, article, section, li, td, th, h1, h2, h3, h4, h5, h6, blockquote, pre, main',
    );
    for (final el in scoreNodes) {
      final text = el.text.trim();
      if (text.length < 25) continue;
      var score = text.length / 25.0;
      final linkTextLen = el
          .querySelectorAll('a')
          .fold(0, (int s, n) => s + n.text.trim().length);
      if (text.isNotEmpty) {
        score *= (1 - (linkTextLen / text.length).clamp(0.0, 1.0));
      }
      if (el.localName == 'article' ||
          el.localName == 'main' ||
          el.localName == 'section') {
        score *= 1.5;
      }
      candidates[el] = score;
    }

    if (candidates.isEmpty) return [root];

    final winner = candidates.entries
        .reduce((a, b) => a.value >= b.value ? a : b)
        .key;
    final rootTextLength = root.text.trim().length;
    if (rootTextLength > 0 &&
        winner.text.trim().length * 2 < rootTextLength) {
      return [root];
    }

    final maxScore = candidates[winner] ?? 0;
    final selected = <Element>[
      for (final entry in candidates.entries)
        if (entry.value >= maxScore * _siblingScoreThreshold) entry.key,
    ];

    // Headings outside every selected subtree (e.g. an `<h1>` before a
    // dominant `<article>`) are main content too and must survive (#2328).
    for (final heading in root.querySelectorAll('h1, h2, h3, h4, h5, h6')) {
      if (heading.text.trim().isEmpty) continue;
      if (selected.any((s) => _isSelfOrAncestor(s, heading))) continue;
      selected.add(heading);
    }

    // Drop candidates nested inside another kept candidate so their text is
    // not rendered twice (document order is preserved by querySelectorAll).
    final deduped = <Element>[];
    for (final el in selected) {
      if (deduped.any((kept) => _isSelfOrAncestor(kept, el))) continue;
      deduped.add(el);
    }
    deduped.removeWhere(
      (el) => deduped.any(
        (other) => !identical(other, el) && _isSelfOrAncestor(other, el),
      ),
    );

    if (deduped.isEmpty) return [winner];
    if (deduped.length == 1) return deduped;

    final ancestor = _lowestCommonAncestor(deduped);
    return ancestor != null ? [ancestor] : deduped;
  }

  /// True when [ancestor] is [node] itself or one of its ancestors.
  static bool _isSelfOrAncestor(Element ancestor, Element node) {
    Element? current = node;
    while (current != null) {
      if (identical(current, ancestor)) return true;
      final parent = current.parentNode;
      current = parent is Element ? parent : null;
    }
    return false;
  }

  /// The deepest element that contains every element in [elements], or null
  /// when they live in disjoint trees.
  static Element? _lowestCommonAncestor(List<Element> elements) {
    if (elements.isEmpty) return null;
    Element? common = elements.first;
    for (final element in elements.skip(1)) {
      Element? ancestor = element;
      while (ancestor != null &&
          common != null &&
          !_isSelfOrAncestor(ancestor, common)) {
        final parent = ancestor.parentNode;
        ancestor = parent is Element ? parent : null;
      }
      common = ancestor;
      if (common == null) return null;
    }
    return common;
  }

  static String _renderMainText(Element root) {
    final blocks = <String>[];

    void collect(Element e) {
      for (final node in e.nodes) {
        if (node is! Element) continue;
        final tag = node.localName?.toLowerCase();
        if (tag == null) continue;
        if (_terminalBlockTags.contains(tag)) {
          final t = node.text.trim();
          if (t.isNotEmpty) blocks.add(t);
        } else {
          collect(node);
        }
      }
    }

    collect(root);
    if (blocks.isEmpty) {
      final t = root.text.trim();
      if (t.isNotEmpty) blocks.add(t);
    }

    final lines = blocks
        .expand((b) => b.split(RegExp(r'\s*\n\s*')))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    return lines.join('\n\n');
  }

  /// Extracts page metadata (title, description, author, publish date, site
  /// name, canonical URL) from an HTML document.
  static PageMetadata extractPageMetadata(String html) {
    try {
      final doc = parse(html);
      final title = doc.querySelector('title')?.text.trim();
      final descriptionMeta = doc.querySelector('meta[name="description"]') ??
          doc.querySelector('meta[property="og:description"]');
      final authorMeta = doc.querySelector('meta[name="author"]') ??
          doc.querySelector('meta[property="article:author"]');
      final dateMeta = doc.querySelector('meta[property="article:published_time"]') ??
          doc.querySelector('meta[itemprop="datePublished"]') ??
          doc.querySelector('meta[name="publish-date"]');
      final siteMeta = doc.querySelector('meta[property="og:site_name"]');
      final canonical = doc.querySelector('link[rel="canonical"]');

      String? oneLine(String? value) {
        if (value == null) return null;
        final trimmed = value.trim();
        return trimmed.isEmpty ? null : trimmed;
      }

      return PageMetadata(
        title: oneLine(title),
        description: oneLine(descriptionMeta?.attributes['content']),
        author: oneLine(authorMeta?.attributes['content']),
        publicationDate: oneLine(dateMeta?.attributes['content']),
        siteName: oneLine(siteMeta?.attributes['content']),
        canonicalUrl: oneLine(canonical?.attributes['href']),
      );
    } catch (e) {
      _logger.w('HTML metadata extraction failed', e);
      return const PageMetadata();
    }
  }

  static String _fallbackStripTags(String html) {
    final buffer = StringBuffer();
    var inTag = false;
    for (var i = 0; i < html.length; i++) {
      final char = html[i];
      if (char == '<') {
        inTag = true;
      } else if (char == '>') {
        inTag = false;
      } else if (!inTag) {
        buffer.write(char);
      }
    }
    final result = buffer.toString().trim();
    final lines = result
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    return lines.join('\n\n');
  }

  (String, List<SourceFigure>) _extractFromZip(List<int> bytes, String extension) {
    final archive = ZipDecoder().decodeBytes(bytes);
    switch (extension) {
      case 'docx':
        return _extractDocx(archive);
      case 'epub':
        return _extractEpub(archive);
      case 'xlsx':
        return _extractXlsx(archive);
      case 'pptx':
        return _extractPptx(archive);
      case 'odt':
        return _extractOdt(archive);
      case 'pages':
        return _extractIwork(archive, 'pages');
      case 'numbers':
        return _extractIwork(archive, 'numbers');
      case 'key':
        return _extractIwork(archive, 'keynote');
      default:
        return ('', const []);
    }
  }

  (String, List<SourceFigure>) _extractDocx(Archive archive) {
    final documentFile = archive.files.firstWhere(
      (f) => f.name == 'word/document.xml',
      orElse: () => ArchiveFile('', 0, 0),
    );
    if (documentFile.size == 0) return ('', const []);

    final document = XmlDocument.parse(utf8.decode(documentFile.content));
    final buffer = StringBuffer();
    final footnoteBuffer = StringBuffer();
    final figures = <SourceFigure>[];

    final body = document.findAllElements('w:body').firstOrNull;
    if (body != null) {
      _walkDocxBody(body, archive, buffer, footnoteBuffer, figures);
    }

    final footnotes = _extractDocxFootnotes(archive);
    if (footnotes.isNotEmpty) {
      buffer.writeln('\n---\n**Footnotes:**');
      for (final entry in footnotes.entries) {
        buffer.writeln('[${entry.key}] ${entry.value}');
      }
    }

    return (stripImagePlaceholders(buffer.toString().trim()), figures);
  }

  /// DOCX body wrappers whose content is still body content: content
  /// controls (`sdt`/`sdtContent`), tracked insertions (`ins`), and
  /// `smartTag`/`customXml` ranges. Paragraphs and tables nested inside
  /// them must be extracted in document order instead of being skipped.
  static const _docxBodyWrappers = {
    'sdt',
    'sdtContent',
    'ins',
    'smartTag',
    'customXml',
  };

  void _walkDocxBody(
    XmlElement parent,
    Archive archive,
    StringBuffer buffer,
    StringBuffer footnoteBuffer,
    List<SourceFigure> figures,
  ) {
    for (final child in parent.childElements) {
      final localName = child.name.local;
      if (localName == 'p') {
        _extractDocxParagraph(archive, child, buffer, footnoteBuffer, figures);
      } else if (localName == 'tbl') {
        // Table-cell paragraphs are rendered by _extractDocxTable only,
        // so they are not visited again here (no duplication).
        buffer.writeln(_extractDocxTable(child));
      } else if (_docxBodyWrappers.contains(localName)) {
        _walkDocxBody(child, archive, buffer, footnoteBuffer, figures);
      } else if (localName == 'altChunk') {
        _extractDocxAltChunk(child, archive, buffer);
      }
    }
  }

  /// Walks a DOCX paragraph in document order: `w:t` text verbatim,
  /// `w:tab` -> tab, `w:br`/`w:cr` -> newline, `w:noBreakHyphen` -> `-`.
  /// Tracked deletions (`w:del`/`w:delText`) are skipped; insertions are
  /// kept because their runs are ordinary children of the walk.
  static String _docxParagraphText(XmlElement paragraph) {
    final buffer = StringBuffer();

    void writeNode(XmlNode node) {
      if (node is! XmlElement) return;
      switch (node.name.local) {
        case 't':
          buffer.write(node.innerText);
          return;
        case 'tab':
          buffer.write('\t');
          return;
        case 'br':
        case 'cr':
          buffer.write('\n');
          return;
        case 'noBreakHyphen':
          buffer.write('-');
          return;
        case 'del':
        case 'delText':
          return;
        case 'pPr':
          // Paragraph properties carry tab-stop definitions (`w:tabs/w:tab`)
          // that are not text; only run-level children produce content.
          return;
        default:
          for (final child in node.nodes) {
            writeNode(child);
          }
      }
    }

    for (final node in paragraph.nodes) {
      writeNode(node);
    }
    return buffer.toString();
  }

  void _extractDocxParagraph(
    Archive archive,
    XmlElement paragraph,
    StringBuffer buffer,
    StringBuffer footnoteBuffer,
    List<SourceFigure> figures,
  ) {
    final hasFootnoteRef = paragraph.findAllElements('w:footnoteReference').isNotEmpty;
    final hasImage = paragraph.findAllElements('a:blip').isNotEmpty ||
        paragraph.findAllElements('wp:inline').isNotEmpty ||
        paragraph.findAllElements('wp:anchor').isNotEmpty;

    buffer.write(_docxParagraphText(paragraph));

    if (hasFootnoteRef) {
      for (final ref in paragraph.findAllElements('w:footnoteReference')) {
        final id = ref.getAttribute('w:id') ?? '?';
        buffer.write(' [$id]');
      }
    }

    if (hasImage) {
      for (final blip in paragraph.findAllElements('a:blip')) {
        final rId = blip.getAttribute('r:embed') ?? '';
        if (rId.isNotEmpty) {
          final imagePath = _resolveDocxImagePath(archive, rId);
          if (imagePath.isNotEmpty) {
            final figure = figureFromArchiveAsset(
              archive,
              imagePath,
              caption: 'Figure (DOCX)',
            );
            if (figure != null) {
              figures.add(figure);
            }
          }
        }
      }
    }

    buffer.writeln();
  }

  String _extractDocxTable(XmlElement table) {
    final rows = <List<String>>[];
    for (final row in table.findAllElements('w:tr')) {
      final cells = <String>[];
      for (final cell in row.findAllElements('w:tc')) {
        final cellText = StringBuffer();
        for (final paragraph in cell.findAllElements('w:p')) {
          cellText.write(_docxParagraphText(paragraph));
        }
        final gridSpan = int.tryParse(
              cell.findAllElements('w:gridSpan').firstOrNull?.getAttribute('w:val') ??
                  '',
            ) ??
            1;
        cells.add(cellText.toString());
        for (var i = 1; i < (gridSpan > 0 ? gridSpan : 1); i++) {
          cells.add('');
        }
      }
      rows.add(cells);
    }

    if (rows.isEmpty) return '';

    final buffer = StringBuffer();
    final maxCols = rows.fold<int>(0, (max, row) => row.length > max ? row.length : max);

    if (rows.isNotEmpty) {
      buffer.writeln('| ${rows[0].join(' | ')} |');
      buffer.writeln('|${List.filled(maxCols, '---').join('|')}|');
    }

    for (var i = 1; i < rows.length; i++) {
      final row = rows[i];
      while (row.length < maxCols) {
        row.add('');
      }
      buffer.writeln('| ${row.join(' | ')} |');
    }

    return buffer.toString();
  }

  String _resolveDocxImagePath(Archive archive, String rId) {
    final relsFile = archive.files.firstWhere(
      (f) => f.name == 'word/_rels/document.xml.rels',
      orElse: () => ArchiveFile('', 0, 0),
    );
    if (relsFile.size == 0) return '';

    try {
      final rels = XmlDocument.parse(utf8.decode(relsFile.content));
      for (final rel in rels.findAllElements('Relationship')) {
        if (rel.getAttribute('Id') == rId) {
          final target = rel.getAttribute('Target') ?? '';
          if (target.isNotEmpty) {
            return target.startsWith('media/') ? 'word/$target' : target;
          }
        }
      }
    } catch (e) {
      _logger.w('Failed to resolve DOCX image relationship: $e');
    }
    return '';
  }

  /// Resolves an embedded `w:altChunk` part through
  /// `word/_rels/document.xml.rels` and appends its text, so assembled DOCX
  /// content is not silently dropped (#2585). HTML chunks go through
  /// [stripHtmlToText], RTF chunks through the RTF extractor, and any other
  /// part is kept as plain text.
  void _extractDocxAltChunk(
    XmlElement altChunk,
    Archive archive,
    StringBuffer buffer,
  ) {
    final rId = altChunk.getAttribute('r:id') ?? '';
    if (rId.isEmpty) return;

    final relsFile = archive.files.firstWhere(
      (f) => f.name == 'word/_rels/document.xml.rels',
      orElse: () => ArchiveFile('', 0, 0),
    );
    if (relsFile.size == 0) {
      _logger.w('DOCX altChunk $rId skipped: document relationships missing');
      return;
    }

    try {
      final rels = XmlDocument.parse(utf8.decode(relsFile.content));
      String? target;
      for (final rel in rels.findAllElements('Relationship')) {
        if (rel.getAttribute('Id') == rId) {
          target = rel.getAttribute('Target');
          break;
        }
      }
      if (target == null || target.isEmpty) {
        _logger.w('DOCX altChunk $rId skipped: relationship target missing');
        return;
      }

      final partPath = _docxPartPath(target);
      final part = archive.files
          .where((f) => _normalizeZipPath(f.name) == partPath)
          .firstOrNull;
      if (part == null || part.size == 0) {
        _logger.w('DOCX altChunk $rId skipped: part $partPath missing');
        return;
      }

      final raw = utf8.decode(part.content, allowMalformed: true);
      final extension = partPath.split('.').last.normalized;
      final text = switch (extension) {
        'html' || 'htm' => stripHtmlToText(raw),
        'rtf' => _extractRtf(raw),
        _ => raw.trim(),
      };
      if (text.isNotEmpty) buffer.writeln(text);
    } catch (e) {
      _logger.w('DOCX altChunk $rId extraction failed', e);
    }
  }

  /// Resolves an OOXML relationship target to a normalized archive path.
  /// Targets are relative to the `word/` part directory.
  static String _docxPartPath(String target) {
    final cleaned = target.startsWith('/') ? target.substring(1) : target;
    return _normalizeZipPath(
      cleaned.startsWith('word/') ? cleaned : 'word/$cleaned',
    );
  }

  Map<int, String> _extractDocxFootnotes(Archive archive) {
    final footnotes = <int, String>{};
    final footnotesFile = archive.files.firstWhere(
      (f) => f.name == 'word/footnotes.xml',
      orElse: () => ArchiveFile('', 0, 0),
    );
    if (footnotesFile.size == 0) return footnotes;

    try {
      final doc = XmlDocument.parse(utf8.decode(footnotesFile.content));
      for (final fn in doc.findAllElements('w:footnote')) {
        final idStr = fn.getAttribute('w:id');
        if (idStr == null) continue;
        final id = int.tryParse(idStr);
        if (id == null || id < 1) continue;

        final text = StringBuffer();
        for (final paragraph in fn.findAllElements('w:p')) {
          text.write(_docxParagraphText(paragraph));
        }
        if (text.isEmpty) {
          for (final t in fn.findAllElements('w:t')) {
            text.write(t.innerText);
          }
        }
        if (text.isNotEmpty) {
          footnotes[id] = text.toString();
        }
      }
    } catch (e) {
      _logger.w('Failed to extract DOCX footnotes: $e');
    }
    return footnotes;
  }

  /// Normalizes a ZIP entry path: drops empty and `.` segments and
  /// resolves `..` segments without escaping above the archive root.
  static String _normalizeZipPath(String path) {
    final segments = <String>[];
    for (final segment in path.split('/')) {
      if (segment.isEmpty || segment == '.') continue;
      if (segment == '..') {
        if (segments.isNotEmpty) segments.removeLast();
        continue;
      }
      segments.add(segment);
    }
    return segments.join('/');
  }

  /// Resolves an EPUB URI reference [href] against [opfDir] to a ZIP entry
  /// name (#820): strips any fragment/query, percent-decodes, treats a
  /// leading `/` as archive-root-relative, and normalizes `.`/`..`.
  /// ZIP entries store literal names (e.g. `Chapter 1.xhtml`), so the
  /// verbatim-concatenation lookup previously missed `Chapter%201.xhtml`,
  /// `./chapter1.xhtml`, `../Text/chapter1.xhtml` and
  /// `chapter1.xhtml#section` and silently dropped those chapters.
  static String _resolveEpubHref(String opfDir, String href) {
    var ref = href.trim();
    final hashIndex = ref.indexOf('#');
    if (hashIndex >= 0) ref = ref.substring(0, hashIndex);
    final queryIndex = ref.indexOf('?');
    if (queryIndex >= 0) ref = ref.substring(0, queryIndex);

    String decoded;
    try {
      decoded = Uri.decodeComponent(ref);
    } catch (e) {
      _logger.w('EPUB href has invalid percent-encoding ($href): $e');
      decoded = ref;
    }

    if (decoded.startsWith('/')) {
      return _normalizeZipPath(decoded);
    }
    return _normalizeZipPath('$opfDir$decoded');
  }

  (String, List<SourceFigure>) _extractEpub(Archive archive) {
    String stripHtmlTags(String html) {
      final buffer = StringBuffer();
      var inTag = false;
      for (var i = 0; i < html.length; i++) {
        final char = html[i];
        if (char == '<') {
          inTag = true;
        } else if (char == '>') {
          inTag = false;
        } else if (!inTag) {
          buffer.write(char);
        }
      }
      return buffer.toString().trim();
    }

    String readFileContent(Archive archive, String path) {
      final file = archive.files.firstWhere(
        (f) => f.name == path,
        orElse: () => ArchiveFile('', 0, 0),
      );
      if (file.size == 0) return '';
      return utf8.decode(file.content, allowMalformed: true);
    }

    try {
      final containerXml = readFileContent(archive, 'META-INF/container.xml');
      if (containerXml.isEmpty) return ('', const []);

      final container = XmlDocument.parse(containerXml);
      final rootfile = container.findAllElements('rootfile').firstOrNull;
      if (rootfile == null) return ('', const []);

      final opfPathRaw = rootfile.getAttribute('full-path') ?? '';
      if (opfPathRaw.isEmpty) return ('', const []);
      // The OPF path is a URI reference too; resolve it the same way so a
      // percent-encoded or `./`-prefixed full-path still matches its entry.
      final opfPath = _resolveEpubHref('', opfPathRaw);
      if (opfPath.isEmpty) return ('', const []);

      final opfContent = readFileContent(archive, opfPath);
      if (opfContent.isEmpty) return ('', const []);

      final opf = XmlDocument.parse(opfContent);
      final opfDir = opfPath.contains('/')
          ? opfPath.substring(0, opfPath.lastIndexOf('/') + 1)
          : '';

      final spineItemRefs = opf.findAllElements('itemref')
          .map((e) => e.getAttribute('idref'))
          .whereType<String>()
          .toList();

      final manifestItems = <String, String>{};
      for (final item in opf.findAllElements('item')) {
        final id = item.getAttribute('id');
        final href = item.getAttribute('href');
        if (id != null && href != null) {
          manifestItems[id] = href;
        }
      }

      final buffer = StringBuffer();
      for (final ref in spineItemRefs) {
        final href = manifestItems[ref];
        if (href == null) {
          _logger.w(
            'EPUB spine itemref "$ref" has no manifest entry; skipping it',
          );
          continue;
        }

        final fullPath = _resolveEpubHref(opfDir, href);
        final content = readFileContent(archive, fullPath);
        if (content.isEmpty) {
          _logger.w(
            'EPUB spine item "$ref" (href "$href") resolved to '
            '"$fullPath" which is missing or empty in the archive; '
            'skipping it',
          );
          continue;
        }
        // XHTML chapters usually carry an <html> root, but spine fragments
        // without one are still text content: strip tags when markup is
        // present and keep the raw text otherwise instead of dropping it.
        final stripped =
            content.contains('<') ? stripHtmlTags(content) : content.trim();
        if (stripped.isEmpty) {
          _logger.w(
            'EPUB spine item "$ref" (href "$href", resolved "$fullPath") '
            'contains no readable text; skipping it',
          );
          continue;
        }
        buffer.writeln(stripped);
      }

      return (buffer.toString().trim(), const []);
    } catch (e) {
      _logger.w('EPUB extraction failed: $e');
      return ('', const []);
    }
  }

  /// Compares OOXML part files (e.g. `slide2.xml` vs `slide10.xml`)
  /// by the trailing number in their name so archives with 10+
  /// parts are processed in their intended order. Plain string
  /// comparison is lexicographic and sorts `slide10.xml`
  /// before `slide2.xml`.
  static int _comparePartNames(ArchiveFile a, ArchiveFile b) {
    final aNumber = _trailingPartNumber(a.name);
    final bNumber = _trailingPartNumber(b.name);
    if (aNumber != null && bNumber != null && aNumber != bNumber) {
      return aNumber.compareTo(bNumber);
    }
    return a.name.compareTo(b.name);
  }

  /// Converts the column letters of an XLSX cell reference (`A1`, `Z3`,
  /// `AA7`) to a 0-based column index (#2329). Returns null when the
  /// reference carries no leading column letters.
  static int? _xlsxColumnIndex(String? cellRef) {
    if (cellRef == null) return null;
    var column = 0;
    var seenLetter = false;
    for (var i = 0; i < cellRef.length; i++) {
      final code = cellRef.codeUnitAt(i);
      final isUpper = code >= 0x41 && code <= 0x5A;
      final isLower = code >= 0x61 && code <= 0x7A;
      if (!isUpper && !isLower) break;
      seenLetter = true;
      final letter = (isUpper ? code - 0x41 : code - 0x61) + 1;
      column = column * 26 + letter;
    }
    return seenLetter ? column - 1 : null;
  }

  /// The number at the end of an OOXML part name
  /// (`ppt/slides/slide10.xml` → 10), or null when the name does
  /// not end with a number.
  static int? _trailingPartNumber(String name) {
    final match = RegExp(r'(\d+)(?=[^/]*$)').firstMatch(name);
    return match != null ? int.parse(match.group(1)!) : null;
  }

  (String, List<SourceFigure>) _extractXlsx(Archive archive) {
    String readFile(Archive archive, String path) {
      final file = archive.files.firstWhere(
        (f) => f.name == path,
        orElse: () => ArchiveFile('', 0, 0),
      );
      if (file.size == 0) return '';
      return utf8.decode(file.content);
    }

    try {
      final sharedStringsXml = readFile(archive, 'xl/sharedStrings.xml');
      final sharedStrings = <int, String>{};
      if (sharedStringsXml.isNotEmpty) {
        final ssDoc = XmlDocument.parse(sharedStringsXml);
        var index = 0;
        for (final si in ssDoc.findAllElements('si')) {
          final textParts = si.findAllElements('t').map((t) => t.innerText).join();
          sharedStrings[index++] = textParts;
        }
      }

      final buffer = StringBuffer();
      final sheetFiles = archive.files
          .where((f) => f.name.startsWith('xl/worksheets/sheet') && f.name.endsWith('.xml'))
          .toList()
        ..sort(_comparePartNames);

      for (final sheetFile in sheetFiles) {
        final sheetXml = utf8.decode(sheetFile.content);
        final sheet = XmlDocument.parse(sheetXml);

        for (final row in sheet.findAllElements('row')) {
          // #2329: place each value at its column index (parsed from the
          // cell reference, e.g. `C1`) and pad gaps with empty strings.
          // Skipping empty cells — or cells with no `<v>` at all — used to
          // shift later values left into the wrong headers. Cells without
          // a usable reference fall back to sequential position.
          final cellsByColumn = <int, String>{};
          var maxColumn = -1;
          var nextColumn = 0;
          for (final cell in row.findAllElements('c')) {
            final column = _xlsxColumnIndex(cell.getAttribute('r')) ?? nextColumn;
            nextColumn = column + 1;
            if (column > maxColumn) maxColumn = column;

            final type = cell.getAttribute('t');
            final String cellText;
            if (type == 's') {
              final value = cell.findElements('v').firstOrNull;
              final ssIndex =
                  value != null ? int.tryParse(value.innerText) ?? -1 : -1;
              cellText = sharedStrings[ssIndex] ?? '';
            } else if (type == 'inlineStr') {
              cellText =
                  cell.findAllElements('t').map((t) => t.innerText).join();
            } else {
              cellText = cell.findElements('v').firstOrNull?.innerText ?? '';
            }
            cellsByColumn[column] = cellText;
          }
          if (maxColumn < 0) continue;
          final cells = List<String>.generate(
            maxColumn + 1,
            (i) => cellsByColumn[i] ?? '',
          );
          if (cells.every((c) => c.isEmpty)) continue;
          buffer.writeln(cells.join('\t'));
        }
      }

      return (buffer.toString().trim(), const []);
    } catch (e) {
      _logger.w('XLSX extraction failed: $e');
      return ('', const []);
    }
  }

  (String, List<SourceFigure>) _extractPptx(Archive archive) {
    String extractSlideText(String xmlContent) {
      try {
        final slide = XmlDocument.parse(xmlContent);
        final buffer = StringBuffer();
        for (final element in slide.descendantElements) {
          if (element.name.local == 't') {
            buffer.write(element.innerText);
            buffer.write(' ');
          }
        }
        return buffer.toString().trim();
      } catch (e, stackTrace) {
        _logger.w('Failed to extract slide text', e, stackTrace);
        return '';
      }
    }

    List<String> extractSlideImages(String xmlContent) {
      final images = <String>[];
      try {
        final slide = XmlDocument.parse(xmlContent);
        for (final element in slide.descendantElements) {
          if (element.name.local == 'blip') {
            final rId = element.getAttribute('r:embed') ?? '';
            if (rId.isNotEmpty) {
              images.add(rId);
            }
          }
        }
      } catch (e, stackTrace) {
        _logger.w('Failed to extract slide images', e, stackTrace);
      }
      return images;
    }

    /// Resolves the slide's speaker-notes part through its relationships
    /// (`.../notesSlide` target, relative to `ppt/slides/`) and returns its
    /// text (#2229). Empty when the slide has no notes part.
    String extractNotesText(String slidePath) {
      final fileName = slidePath.split('/').last;
      final slideDir = slidePath.substring(0, slidePath.length - fileName.length);
      final relsPath = '${slideDir}_rels/$fileName.rels';
      final relsFile = archive.files.firstWhere(
        (f) => f.name == relsPath,
        orElse: () => ArchiveFile('', 0, 0),
      );
      if (relsFile.size == 0) return '';
      try {
        final rels = XmlDocument.parse(utf8.decode(relsFile.content));
        for (final rel in rels.findAllElements('Relationship')) {
          final type = rel.getAttribute('Type') ?? '';
          if (!type.endsWith('/notesSlide')) continue;
          final target = rel.getAttribute('Target') ?? '';
          if (target.isEmpty) return '';
          final notesPath = _normalizeZipPath('$slideDir$target');
          final notesFile = archive.files.firstWhere(
            (f) => f.name == notesPath,
            orElse: () => ArchiveFile('', 0, 0),
          );
          if (notesFile.size == 0) return '';
          return extractSlideText(utf8.decode(notesFile.content));
        }
      } catch (e, stackTrace) {
        _logger.w('Failed to extract PPTX speaker notes for $slidePath', e,
            stackTrace);
      }
      return '';
    }

    final buffer = StringBuffer();
    final figures = <SourceFigure>[];
    final slideFiles = archive.files
        .where((f) => f.name.startsWith('ppt/slides/slide') && f.name.endsWith('.xml'))
        .toList()
      ..sort(_comparePartNames);

    var slideNumber = 0;
    for (final slideFile in slideFiles) {
      slideNumber++;
      final xmlContent = utf8.decode(slideFile.content);
      final text = extractSlideText(xmlContent);
      if (text.isNotEmpty) {
        buffer.writeln(text);
      }

      final notes = extractNotesText(slideFile.name);
      if (notes.isNotEmpty) {
        buffer.writeln(notes);
      }

      final slideImages = extractSlideImages(xmlContent);
      for (final rId in slideImages) {
        final imagePath = _resolvePptxImagePath(archive, rId);
        if (imagePath.isNotEmpty) {
          final figure = figureFromArchiveAsset(
            archive,
            imagePath,
            pageNumber: slideNumber,
            caption: 'Figure (PPTX slide $slideNumber)',
          );
          if (figure != null) {
            figures.add(figure);
          }
        }
      }

      buffer.writeln('---');
    }

    return (stripImagePlaceholders(buffer.toString().trim()), figures);
  }

  String _resolvePptxImagePath(Archive archive, String rId) {
    final relsFile = archive.files.firstWhere(
      (f) => f.name == 'ppt/_rels/presentation.xml.rels',
      orElse: () => ArchiveFile('', 0, 0),
    );
    if (relsFile.size == 0) return '';

    try {
      final rels = XmlDocument.parse(utf8.decode(relsFile.content));
      for (final rel in rels.findAllElements('Relationship')) {
        if (rel.getAttribute('Id') == rId) {
          final target = rel.getAttribute('Target') ?? '';
          if (target.isNotEmpty) {
            return target.startsWith('media/') ? 'ppt/$target' : target;
          }
        }
      }
    } catch (e) {
      _logger.w('Failed to resolve PPTX image relationship: $e');
    }
    return '';
  }

  (String, List<SourceFigure>) _extractOdt(Archive archive) {
    final contentFile = archive.files.firstWhere(
      (f) => f.name == 'content.xml',
      orElse: () => ArchiveFile('', 0, 0),
    );
    if (contentFile.size == 0) return ('', const []);

    try {
      final document = XmlDocument.parse(utf8.decode(contentFile.content));
      final buffer = StringBuffer();
      final figures = <SourceFigure>[];

      // Walk the body in document order emitting paragraphs, headings
      // (#819: ODF stores headings as <text:h>, not <text:p>) and tables
      // where they occur. Tables are terminal here: their cell paragraphs
      // are rendered once by _extractOdtTable (figures inside them are
      // still collected), so cell text is never duplicated.
      final body = document.findAllElements('office:text').firstOrNull;
      final root = body ?? document.rootElement;

      void walkOdtBody(XmlElement element) {
        for (final child in element.childElements) {
          final qualified = child.name.qualified;
          // #2228: tracked changes hold the *deleted* content (changed
          // regions with text:deletion). Only the remaining body content is
          // current text, matching the DOCX walker that skips w:del.
          if (qualified == 'text:tracked-changes' ||
              qualified == 'text:changed-region') {
            continue;
          }
          if (qualified == 'table:table') {
            for (final paragraph in child.findAllElements('text:p')) {
              _collectOdtParagraphFigures(archive, paragraph, figures);
            }
            final tableText = _extractOdtTable(child);
            if (tableText.isNotEmpty) buffer.writeln(tableText);
          } else if (qualified == 'text:h') {
            _extractOdtHeading(archive, child, buffer, figures);
          } else if (qualified == 'text:p') {
            // Defensive: a paragraph reached here outside a table (tables
            // are terminal above) is body content; one inside a table cell
            // would only be collected for figures.
            if (_isInsideOdtTableCell(child)) {
              _collectOdtParagraphFigures(archive, child, figures);
            } else {
              _extractOdtParagraph(archive, child, buffer, figures);
            }
          } else {
            walkOdtBody(child);
          }
        }
      }

      walkOdtBody(root);

      return (stripImagePlaceholders(buffer.toString().trim()), figures);
    } catch (e) {
      _logger.w('ODT extraction failed: $e');
      return ('', const []);
    }
  }

  static bool _isInsideOdtTableCell(XmlElement element) {
    XmlNode? current = element.parent;
    while (current != null) {
      if (current is XmlElement && current.name.local == 'table-cell') {
        return true;
      }
      current = current.parent;
    }
    return false;
  }

  /// Walks [paragraph]'s nodes in document order, writing bare text nodes
  /// verbatim and recursing into inline elements (`span`, `a`, …) so plain
  /// text and link text are not dropped. `text:s`/`text:tab`/
  /// `text:line-break` map to space/tab/newline.
  static String _odtParagraphText(XmlElement paragraph) {
    final buffer = StringBuffer();

    void writeNode(XmlNode node) {
      if (node is XmlText) {
        buffer.write(node.value);
        return;
      }
      if (node is XmlElement) {
        switch (node.name.local) {
          case 'tab':
            buffer.write('\t');
            return;
          case 'line-break':
            buffer.writeln();
            return;
          case 's':
            final count =
                int.tryParse(node.getAttribute('text:c') ?? '') ?? 1;
            buffer.write(' ' * (count > 0 ? count : 1));
            return;
          default:
            for (final child in node.nodes) {
              writeNode(child);
            }
        }
      }
    }

    for (final node in paragraph.nodes) {
      writeNode(node);
    }
    return buffer.toString();
  }

  void _extractOdtParagraph(
    Archive archive,
    XmlElement paragraph,
    StringBuffer buffer,
    List<SourceFigure> figures,
  ) {
    buffer.write(_odtParagraphText(paragraph));
    _collectOdtParagraphFigures(archive, paragraph, figures);
    buffer.writeln();
  }

  /// Emits an ODT heading (`text:h`) as a markdown heading preserving its
  /// outline level (`text:outline-level`, clamped to 1–6) (#819). Inline
  /// content is walked exactly like paragraph text, and embedded figures
  /// are collected the same way.
  void _extractOdtHeading(
    Archive archive,
    XmlElement heading,
    StringBuffer buffer,
    List<SourceFigure> figures,
  ) {
    final text = _odtParagraphText(heading).trim();
    _collectOdtParagraphFigures(archive, heading, figures);
    if (text.isEmpty) return;
    final level =
        int.tryParse(heading.getAttribute('text:outline-level') ?? '') ?? 1;
    final clamped = level.clamp(1, 6);
    buffer.writeln('${'#' * clamped} $text');
  }

  void _collectOdtParagraphFigures(
    Archive archive,
    XmlElement paragraph,
    List<SourceFigure> figures,
  ) {
    for (final image in paragraph.findAllElements('draw:image')) {
      final href = image.getAttribute('xlink:href') ?? '';
      if (href.isNotEmpty && !href.startsWith('data:')) {
        // Resolve the ODT image reference. ODF stores images as either
        // Pictures/PictureXXX (with the actual content in
        // `Pictures/imageXXX`) or as a direct path.
        final resolved = href.startsWith('Pictures/')
            ? href
            : archive.files.any((f) => f.name == 'Pictures/$href')
                ? 'Pictures/$href'
                : href;
        final figure = figureFromArchiveAsset(
          archive,
          resolved,
          caption: 'Figure (ODT)',
        );
        if (figure != null) {
          figures.add(figure);
        }
      }
    }
  }

  String _extractOdtTable(XmlElement table) {
    final rows = <List<String>>[];
    for (final row in table.findAllElements('table:table-row')) {
      final cells = <String>[];
      for (final cell in row.childElements) {
        final cellName = cell.name.local;
        if (cellName != 'table-cell' && cellName != 'covered-table-cell') {
          continue;
        }
        final repeat = int.tryParse(
              cell.getAttribute('table:number-columns-repeated') ?? '1',
            ) ??
            1;
        if (cellName == 'covered-table-cell') {
          // ODF stores the covered half of a merged cell as
          // table:covered-table-cell; emit placeholders so later cells stay
          // under their real columns (#2588).
          for (var i = 0; i < repeat; i++) {
            cells.add('');
          }
          continue;
        }
        final cellText = StringBuffer();
        for (final paragraph in cell.findAllElements('text:p')) {
          cellText.write(_odtParagraphText(paragraph));
        }
        for (var i = 0; i < repeat; i++) {
          cells.add(cellText.toString());
        }
      }
      rows.add(cells);
    }

    if (rows.isEmpty) return '';

    final buffer = StringBuffer();
    final maxCols = rows.fold<int>(0, (max, row) => row.length > max ? row.length : max);

    if (rows.isNotEmpty) {
      buffer.writeln('| ${rows[0].join(' | ')} |');
      buffer.writeln('|${List.filled(maxCols, '---').join('|')}|');
    }

    for (var i = 1; i < rows.length; i++) {
      final row = rows[i];
      while (row.length < maxCols) {
        row.add('');
      }
      buffer.writeln('| ${row.join(' | ')} |');
    }

    return buffer.toString();
  }

  /// Extracts readable text from RTF (#2230) by walking its group tree
  /// instead of stripping markup with regexes:
  /// - destination groups (`\*`, fonttbl, colortbl, stylesheet, info, pict,
  ///   object, headers/footers, …) are skipped entirely;
  /// - control words are interpreted (paragraphs, tabs, line breaks, …);
  /// - `\uN` escapes are normalized through their signed 16-bit
  ///   representation (`code & 0xFFFF`), so `\u-3913` becomes the single code
  ///   unit 0xF0B7 instead of leaking the literal `-3913`, and surrogate
  ///   pairs assemble into astral characters;
  /// - the `\ucN` fallback count is honored (the N characters following a
  ///   `\uN` escape are consumed and discarded), scoped per group.
  String _extractRtf(String rawContent) {
    final buffer = StringBuffer();
    _RtfGroupWalker(rawContent, buffer).walk();

    final lines = buffer
        .toString()
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    return lines.join('\n\n');
  }

  (String, List<SourceFigure>) _extractIwork(Archive archive, String type) {
    String readFile(String path) {
      final file = archive.files.firstWhere(
        (f) => f.name == path,
        orElse: () => ArchiveFile('', 0, 0),
      );
      if (file.size == 0) return '';
      return utf8.decode(file.content);
    }

    try {
      final indexXml = readFile('index.xml');
      if (indexXml.isEmpty) return ('', const []);

      final document = XmlDocument.parse(indexXml);
      final buffer = StringBuffer();

      for (final text in document.findAllElements('t')) {
        final content = text.innerText;
        if (content.isNotEmpty) {
          buffer.write(content);
          buffer.write(' ');
        }
      }

      for (final text in document.findAllElements('text')) {
        final content = text.innerText;
        if (content.isNotEmpty && content.length > 2) {
          buffer.writeln(content);
        }
      }

      final result = buffer.toString().trim();
      if (result.isNotEmpty) return (result, const []);

      final allText = document.toXmlString();
      final textOnly = allText.replaceAll(RegExp(r'<[^>]+>'), ' ');
      final cleaned = textOnly.split(RegExp(r'\s+'))
          .where((w) => w.length > 2)
          .join(' ');
      return (cleaned, const []);
    } catch (e) {
      _logger.w('$type extraction failed: $e');
      return ('', const []);
    }
  }

  void dispose() {
    _ocrExtractor.dispose();
    _transcriptionExtractor.dispose();
    _transcriptionPipeline?.dispose();
  }

  String _detectMimeType(String filePath) {
    final ext = filePath.split('.').last.normalized;
    switch (ext) {
      case 'png':
        return 'image/png';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'gif':
        return 'image/gif';
      case 'webp':
        return 'image/webp';
      case 'bmp':
        return 'image/bmp';
      default:
        return 'application/octet-stream';
    }
  }

  int estimateChunkCount(String text, {int chunkSize = 2000}) {
    if (text.isEmpty) return 0;
    return (text.length / chunkSize).ceil();
  }
}

/// RTF destinations whose group content is metadata, binary payload or
/// layout/style definitions rather than body text. Everything inside such a
/// group (including nested groups) is discarded by [_RtfGroupWalker].
const _rtfDestinationWords = <String>{
  'fonttbl',
  'filetbl',
  'colortbl',
  'stylesheet',
  'info',
  'pict',
  'object',
  'objdata',
  'shppict',
  'nonshppict',
  'header',
  'headerl',
  'headerr',
  'headerf',
  'footer',
  'footerl',
  'footerr',
  'footerf',
  'annotation',
  'fldinst',
  'bkmkstart',
  'bkmkend',
  'xe',
  'tc',
  'txe',
  'private',
  'listtable',
  'listoverridetable',
  'rsidtbl',
  'generator',
  'theme',
  'colorschememapping',
  'latentstyles',
  'datastore',
  'themedata',
  'xmlnstbl',
  'pgptbl',
  'shptxt',
  'mmathPr',
};

/// Single-pass RTF group walker used by `DocumentExtractor._extractRtf`
/// (#2230). The group stack scopes destination skipping, the active `\ucN`
/// fallback length and the pending fallback-character count, so nested groups
/// cannot leak state into their parent.
class _RtfGroupWalker {
  _RtfGroupWalker(this._source, this._output);

  static const int _openBrace = 0x7B;
  static const int _closeBrace = 0x7D;
  static const int _backslash = 0x5C;

  final String _source;
  final StringBuffer _output;

  int _index = 0;

  /// Current `\ucN` fallback length (the RTF default is 1).
  int _ucSkip = 1;

  /// Fallback characters still to consume after a `\uN` escape.
  int _fallbackChars = 0;

  /// True while inside a destination group whose content is discarded.
  bool _skipping = false;

  /// Saved (skipping, ucSkip) state per open group.
  final List<(bool, int)> _groupStack = [];

  void walk() {
    while (_index < _source.length) {
      final char = _source.codeUnitAt(_index);
      switch (char) {
        case _openBrace:
          _groupStack.add((_skipping, _ucSkip));
          _index++;
        case _closeBrace:
          if (_groupStack.isNotEmpty) {
            final (skipping, ucSkip) = _groupStack.removeLast();
            _skipping = skipping;
            _ucSkip = ucSkip;
          }
          // A \u fallback never extends past its group.
          _fallbackChars = 0;
          _index++;
        case _backslash:
          _readControl();
        default:
          _emit(char);
          _index++;
      }
    }
  }

  void _emit(int codeUnit) {
    if (_fallbackChars > 0) {
      _fallbackChars--;
      return;
    }
    if (_skipping) return;
    // Raw CR/LF in the file are insignificant whitespace.
    if (codeUnit == 0x0A || codeUnit == 0x0D) return;
    _output.writeCharCode(codeUnit);
  }

  /// Consumes one `\'hh` hex escape. The byte is interpreted as Latin-1
  /// (RTF's ANSI codepage for the common case); control bytes are dropped
  /// instead of being leaked into the extracted text.
  void _readHexEscape() {
    if (_index + 2 >= _source.length) {
      _index++;
      return;
    }
    final code = int.tryParse(
      _source.substring(_index + 1, _index + 3),
      radix: 16,
    );
    _index += 3;
    if (code == null) return;
    if (_fallbackChars > 0) {
      _fallbackChars--;
      return;
    }
    if (_skipping) return;
    if (code < 0x20 || (code >= 0x7F && code < 0xA0)) return;
    _output.writeCharCode(code);
  }

  void _readControl() {
    _index++; // past the backslash
    if (_index >= _source.length) return;
    final next = _source.codeUnitAt(_index);

    // Escaped literal characters: \\ \{ \}
    if (next == _backslash || next == _openBrace || next == _closeBrace) {
      _emit(next);
      _index++;
      return;
    }

    // Hex escape: \'hh
    if (next == 0x27) {
      _readHexEscape();
      return;
    }

    // Ignorable destination marker: \*
    if (next == 0x2A) {
      _skipping = true;
      _index++;
      return;
    }

    // Control symbols that produce text.
    if (next == 0x7E) {
      // \~ non-breaking space
      _emit(0x20);
      _index++;
      return;
    }
    if (next == 0x2D || next == 0x5F) {
      // \- optional hyphen, \_ non-breaking hyphen
      _emit(0x2D);
      _index++;
      return;
    }
    if (next == 0x0A || next == 0x0D) {
      // Backslash followed by a newline is a line continuation.
      _index++;
      return;
    }

    if (!_isAsciiLetter(next)) {
      // Unknown control symbol: ignore it.
      _index++;
      return;
    }

    // Control word: letters, optional signed numeric parameter, optional
    // single space delimiter.
    final wordStart = _index;
    while (_index < _source.length &&
        _isAsciiLetter(_source.codeUnitAt(_index))) {
      _index++;
    }
    final word = _source.substring(wordStart, _index);

    final paramStart = _index;
    if (_index < _source.length && _source.codeUnitAt(_index) == 0x2D) {
      _index++;
    }
    while (_index < _source.length && _isDigit(_source.codeUnitAt(_index))) {
      _index++;
    }
    final param = _index > paramStart
        ? int.tryParse(_source.substring(paramStart, _index))
        : null;
    if (_index < _source.length && _source.codeUnitAt(_index) == 0x20) {
      _index++; // the space delimits the control word, it is not text
    }

    // Binary payload: skip its bytes even inside a destination group,
    // because arbitrary bytes could otherwise be mistaken for braces.
    if (word == 'bin') {
      _index = (_index + (param ?? 0)).clamp(0, _source.length);
      return;
    }

    if (_skipping) return;

    if (_rtfDestinationWords.contains(word)) {
      // The rest of this group (and its nested groups) is destination
      // content, never body text.
      _skipping = true;
      return;
    }

    switch (word) {
      case 'uc':
        _ucSkip = param ?? 1;
      case 'u':
        // RTF stores \u values as signed 16-bit code units: normalize to
        // unsigned and let surrogate halves assemble into astral chars.
        if (param != null) _output.writeCharCode(param & 0xFFFF);
        _fallbackChars = _ucSkip;
      case 'par':
      case 'line':
        _output.write('\n');
      case 'tab':
        _output.write('\t');
      case 'emdash':
        _output.write('\u2014');
      case 'endash':
        _output.write('\u2013');
      case 'bullet':
        _output.write('\u2022');
      case 'lquote':
        _output.write('\u2018');
      case 'rquote':
        _output.write('\u2019');
      case 'ldblquote':
        _output.write('\u201C');
      case 'rdblquote':
        _output.write('\u201D');
      default:
        // Formatting/property words carry no text.
        break;
    }
  }

  static bool _isAsciiLetter(int codeUnit) =>
      (codeUnit >= 0x41 && codeUnit <= 0x5A) ||
      (codeUnit >= 0x61 && codeUnit <= 0x7A);

  static bool _isDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39;
}
