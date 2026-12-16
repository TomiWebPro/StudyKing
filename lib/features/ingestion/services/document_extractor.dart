import 'dart:convert';
import 'dart:io' show File;
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import 'package:html/dom.dart' show Document, Element;
import 'package:html/parser.dart' show parse;
import 'package:image/image.dart' as img;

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
  ///
  /// For filters whose output already is a standalone file (JPEG, JPX,
  /// JBIG2, CCITT) the bytes are passed through with their real MIME type.
  /// Everything else is raw decoded samples, so it is encoded as a PNG the
  /// renderer can actually decode; images whose sample layout cannot be
  /// encoded are skipped and logged rather than mislabelled (#2331).
  static List<SourceFigure> figuresFromPdfImages(List<PdfPageImage>? images) {
    if (images == null || images.isEmpty) return const [];
    final result = <SourceFigure>[];
    for (final pdfImage in images) {
      if (pdfImage.bytes.isEmpty) continue;
      final figure = _figureFromPdfImage(pdfImage);
      if (figure != null) result.add(figure);
    }
    return result;
  }

  static SourceFigure? _figureFromPdfImage(PdfPageImage pdfImage) {
    final passthroughMimeType = _mimeTypeForPdfImage(pdfImage);
    if (passthroughMimeType != null) {
      return _pdfFigure(pdfImage, pdfImage.bytes, passthroughMimeType);
    }
    final png = _encodePngFromSamples(pdfImage);
    if (png == null) {
      _logger.w(
        'Skipping PDF figure ${pdfImage.name ?? '(unnamed)'} on page '
        '${pdfImage.pageNumber}: decoded samples are not a renderable image',
      );
      return null;
    }
    return _pdfFigure(pdfImage, png, 'image/png');
  }

  static SourceFigure _pdfFigure(
    PdfPageImage pdfImage,
    Uint8List bytes,
    String mimeType,
  ) =>
      SourceFigure(
        pageNumber: pdfImage.pageNumber,
        bytes: bytes,
        caption: pdfImage.name ?? '',
        mimeType: mimeType,
        source: 'pdf',
      );

  /// MIME type of filters whose decoded bytes already form a standalone
  /// file, or `null` when the bytes are raw samples needing a container.
  static String? _mimeTypeForPdfImage(PdfPageImage img) {
    final filter = img.filter ?? '';
    final f = filter.normalized;
    if (f.contains('dct') || f.contains('jpeg')) return 'image/jpeg';
    if (f.contains('jpx')) return 'image/jp2';
    if (f.contains('jbig')) return 'image/jbig2';
    if (f.contains('ccitt')) return 'image/tiff';
    return null;
  }

  /// Encodes a PDF image XObject's raw decoded samples as a PNG (#2331).
  ///
  /// [PdfPageImage] carries width/height/bits per component/color space, so
  /// the samples can be laid out into a real image. Returns `null` when the
  /// layout is unsupported (palette or tint color spaces, odd sample counts,
  /// missing dimensions) so the caller can skip the figure honestly.
  static Uint8List? _encodePngFromSamples(PdfPageImage pdfImage) {
    final width = pdfImage.width;
    final height = pdfImage.height;
    if (width <= 0 || height <= 0) return null;
    final bytes = pdfImage.bytes;
    final bitsPerComponent =
        pdfImage.bitsPerComponent == 0 ? 8 : pdfImage.bitsPerComponent;
    if (bitsPerComponent != 1 &&
        bitsPerComponent != 2 &&
        bitsPerComponent != 4 &&
        bitsPerComponent != 8 &&
        bitsPerComponent != 16) {
      return null;
    }

    final colorSpace = pdfImage.colorSpace.normalized;
    if (colorSpace.contains('indexed') ||
        colorSpace.contains('separation') ||
        colorSpace.contains('devicen') ||
        colorSpace.contains('pattern')) {
      return null;
    }

    final pixelCount = width * height;
    int? components;
    if (colorSpace.contains('gray')) {
      components = 1;
    } else if (colorSpace.contains('cmyk')) {
      components = 4;
    } else if (colorSpace.contains('rgb')) {
      components = 3;
    } else {
      // Unknown space: infer from the sample count when unambiguous.
      final sampleCount = bytes.length * 8 ~/ bitsPerComponent;
      if (sampleCount % pixelCount != 0) return null;
      final inferred = sampleCount ~/ pixelCount;
      if (inferred == 1 || inferred == 3 || inferred == 4) {
        components = inferred;
      }
    }
    if (components == null) return null;

    final bytesPerRow =
        (width * components * bitsPerComponent + 7) ~/ 8;
    if (bytes.length < bytesPerRow * height) return null;

    final maxValue = (1 << bitsPerComponent) - 1;
    final image = img.Image(width: width, height: height);
    for (var y = 0; y < height; y++) {
      final rowStart = y * bytesPerRow;
      for (var x = 0; x < width; x++) {
        final samples = <int>[];
        for (var component = 0; component < components; component++) {
          samples.add(
            _sampleValue(
              bytes,
              rowStart,
              x * components + component,
              bitsPerComponent,
              maxValue,
            ),
          );
        }
        int scale(int value) =>
            bitsPerComponent == 8 || bitsPerComponent == 16
                ? value
                : (value * 255 / maxValue).round();
        final int r;
        final int g;
        final int b;
        if (components == 1) {
          r = g = b = scale(samples[0]);
        } else if (components == 3) {
          r = scale(samples[0]);
          g = scale(samples[1]);
          b = scale(samples[2]);
        } else {
          final c = scale(samples[0]);
          final m = scale(samples[1]);
          final yl = scale(samples[2]);
          final k = scale(samples[3]);
          r = (255 - c) * (255 - k) ~/ 255;
          g = (255 - m) * (255 - k) ~/ 255;
          b = (255 - yl) * (255 - k) ~/ 255;
        }
        image.setPixelRgb(x, y, r, g, b);
      }
    }
    return img.encodePng(image);
  }

  /// Reads the sample at [sampleIndex] of the row starting at [rowStart].
  /// Sub-byte samples are packed MSB-first; 16-bit samples keep their high
  /// byte (the low byte only matters for >8-bit precision, which PNG 8-bit
  /// output cannot carry anyway).
  static int _sampleValue(
    Uint8List bytes,
    int rowStart,
    int sampleIndex,
    int bitsPerComponent,
    int maxValue,
  ) {
    if (bitsPerComponent == 16) {
      return bytes[rowStart + sampleIndex * 2];
    }
    if (bitsPerComponent == 8) {
      return bytes[rowStart + sampleIndex];
    }
    final bitOffset = sampleIndex * bitsPerComponent;
    final byte = bytes[rowStart + (bitOffset >> 3)];
    final shift = 8 - bitsPerComponent - (bitOffset & 7);
    return (byte >> shift) & maxValue;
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
    'figure',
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
          final imagePath = _resolveDocxRelationshipPath(archive, rId);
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

    // Charts are separate parts referenced from the document body; their
    // titles, axis labels and data labels only live there (#2330).
    for (final chartRef in paragraph.findAllElements('c:chart')) {
      final rId = chartRef.getAttribute('r:id') ?? '';
      if (rId.isEmpty) continue;
      final chartPath = _resolveDocxRelationshipPath(archive, rId);
      if (chartPath.isEmpty) continue;
      final chartText = _drawingMlText(_archiveText(archive, chartPath));
      if (chartText.isNotEmpty) {
        buffer.writeln(chartText);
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
        cells.add(cellText.toString());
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

  /// Resolves a relationship id from `word/_rels/document.xml.rels` to the
  /// full path of its target inside the package (images, charts, ...).
  String _resolveDocxRelationshipPath(Archive archive, String rId) {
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
          if (target.isEmpty) return '';
          return _resolvePartPath('word', target);
        }
      }
    } catch (e) {
      _logger.w('Failed to resolve DOCX relationship $rId: $e');
    }
    return '';
  }

  /// Reads a text part from [archive], returning `''` when it is missing
  /// or empty.
  static String _archiveText(Archive archive, String path) {
    if (path.isEmpty) return '';
    for (final file in archive.files) {
      if (file.name != path) continue;
      if (file.size == 0) return '';
      return utf8.decode(file.content, allowMalformed: true);
    }
    return '';
  }

  /// Resolves a relationship [target] against [baseDir] inside an
  /// OOXML/ODF package, following `.`/`..` segments (e.g.
  /// `ppt/slides` + `../charts/chart1.xml` -> `ppt/charts/chart1.xml`).
  static String _resolvePartPath(String baseDir, String target) {
    if (target.startsWith('/')) return target.substring(1);
    final segments = <String>[
      ...baseDir.split('/').where((s) => s.isNotEmpty),
      ...target.split('/'),
    ];
    final resolved = <String>[];
    for (final segment in segments) {
      if (segment.isEmpty || segment == '.') continue;
      if (segment == '..') {
        if (resolved.isNotEmpty) resolved.removeLast();
        continue;
      }
      resolved.add(segment);
    }
    return resolved.join('/');
  }

  /// Relationship targets in [relsPath] whose type ends with one of
  /// [typeSuffixes], resolved against [baseDir].
  static List<String> _relationshipTargets(
    Archive archive,
    String relsPath,
    String baseDir,
    Set<String> typeSuffixes,
  ) {
    final relsXml = _archiveText(archive, relsPath);
    if (relsXml.isEmpty) return const [];
    final targets = <String>[];
    try {
      final rels = XmlDocument.parse(relsXml);
      for (final rel in rels.findAllElements('Relationship')) {
        final type = rel.getAttribute('Type') ?? '';
        if (!typeSuffixes.any(type.endsWith)) continue;
        final target = rel.getAttribute('Target') ?? '';
        if (target.isEmpty) continue;
        targets.add(_resolvePartPath(baseDir, target));
      }
    } catch (e) {
      _logger.w('Failed to parse relationships in $relsPath: $e');
    }
    return targets;
  }

  /// Collects DrawingML run text (`a:t`) from a chart or SmartArt data part.
  /// Only `a:t` runs are read: container elements such as `dgm:t` would
  /// otherwise duplicate the text of their child runs (#2330).
  static String _drawingMlText(String xmlContent) {
    if (xmlContent.isEmpty) return '';
    try {
      final document = XmlDocument.parse(xmlContent);
      final buffer = StringBuffer();
      for (final element in document.descendantElements) {
        if (element.name.local != 't' || element.name.prefix != 'a') continue;
        final text = element.innerText.trim();
        if (text.isEmpty) continue;
        buffer.write(text);
        buffer.write(' ');
      }
      return buffer.toString().trim();
    } catch (e) {
      _logger.w('Failed to extract chart/diagram text: $e');
      return '';
    }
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

      // Chart and SmartArt text lives in separate parts referenced from the
      // slide's relationships, not in the slide XML itself (#2330).
      final slideRels =
          'ppt/slides/_rels/${slideFile.name.split('/').last}.rels';
      final relatedParts = _relationshipTargets(
        archive,
        slideRels,
        'ppt/slides',
        const {'/chart', '/diagramData'},
      );
      for (final partPath in relatedParts) {
        final partText = _drawingMlText(_archiveText(archive, partPath));
        if (partText.isNotEmpty) {
          buffer.writeln(partText);
        }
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
      for (final cell in row.findAllElements('table:table-cell')) {
        final cellText = StringBuffer();
        for (final paragraph in cell.findAllElements('text:p')) {
          cellText.write(_odtParagraphText(paragraph));
        }
        final repeat = int.tryParse(cell.getAttribute('table:number-columns-repeated') ?? '1') ?? 1;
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

  String _extractRtf(String rawContent) {
    var text = rawContent;

    text = text.replaceAllMapped(
      RegExp(r'\\par[d]?[ ]?'),
      (match) => '\n',
    );

    text = text.replaceAllMapped(
      RegExp(r'\\tab[ ]?'),
      (match) => '\t',
    );

    text = text.replaceAllMapped(
      RegExp(r'\\line[ ]?'),
      (match) => '\n',
    );

    text = text.replaceAllMapped(
      RegExp(r"\\'([0-9a-fA-F]{2})"),
      (match) {
        final hex = match.group(1);
        if (hex != null) {
          final code = int.tryParse(hex, radix: 16);
          if (code != null && code >= 32 && code < 127) {
            return String.fromCharCode(code);
          }
        }
        return '';
      },
    );

    text = text.replaceAllMapped(
      RegExp(r'\\u(\d+)\??'),
      (match) {
        final code = int.tryParse(match.group(1) ?? '');
        if (code != null) {
          return String.fromCharCode(code > 32767 ? code - 65536 : code);
        }
        return '';
      },
    );

    text = text.replaceAllMapped(
      RegExp(r'\\[a-zA-Z]+\d*\s?'),
      (match) => '',
    );

    text = text.replaceAll(RegExp(r'[{}]'), '');
    text = text.replaceAll(RegExp(r'\\ '), ' ');

    final lines = text.split('\n')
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
