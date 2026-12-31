import 'dart:convert';
import 'dart:io' show File;
import 'dart:typed_data';
import 'dart:ui' show Locale;
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import 'package:html/dom.dart' show Document, Element, Text;
import 'package:html/parser.dart' show parse;

import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/local_file_uri.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/utils/transcription_failure_message.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/data/extraction/pdf_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_pipeline.dart';
import 'package:studyking/core/data/models/source_figure.dart';
import 'package:studyking/core/utils/youtube_url_utils.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/features/ingestion/services/compound_file_probe.dart';
import 'package:studyking/features/ingestion/services/extraction_result.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Shared budget for file-driven ODT expansion (`text:s` space runs and
/// `table:number-columns-repeated` cell copies). File-supplied counts are
/// clamped to what fits in [remaining] instead of being allocated verbatim,
/// so a few-KB `content.xml` cannot expand to ~100 MB before the per-source
/// ceiling runs. [_remaining] is only ever decremented by bounded amounts,
/// which keeps the arithmetic in [take] / [takeCopies] overflow-free even
/// for counts near the 64-bit integer edge.
class _OdtExpansionBudget {
  int _remaining;
  bool clamped = false;

  _OdtExpansionBudget(this._remaining);

  /// Grants up to [wanted] units, marking the budget [clamped] when the
  /// request does not fit.
  int take(int wanted) {
    if (wanted <= 0) return 0;
    if (wanted <= _remaining) {
      _remaining -= wanted;
      return wanted;
    }
    clamped = true;
    final allowed = _remaining > 0 ? _remaining : 0;
    _remaining = 0;
    return allowed;
  }

  /// Grants up to [wanted] copies at [perCopyCost] units each, marking the
  /// budget [clamped] when not all copies fit. Leftover units smaller than
  /// one copy stay available for smaller expansions.
  int takeCopies(int wanted, int perCopyCost) {
    if (wanted <= 0) return 0;
    final cost = perCopyCost > 0 ? perCopyCost : 1;
    final affordable =
        _remaining > 0 ? _remaining ~/ cost : 0;
    if (wanted <= affordable) {
      _remaining -= wanted * cost;
      return wanted;
    }
    clamped = true;
    _remaining -= affordable * cost;
    return affordable;
  }
}

/// Thrown when an EPUB spine item is listed in `META-INF/encryption.xml`
/// (DRM/encryption), so its bytes are ciphertext and must never be decoded
/// as text (#2227). Caught in [DocumentExtractor._extractPdfOrDocument] and
/// surfaced as an explicit extraction error.
class _EpubEncryptedException implements Exception {
  final String path;

  const _EpubEncryptedException(this.path);

  @override
  String toString() =>
      'EPUB spine item "$path" is encrypted (DRM-protected)';
}

class DocumentExtractor {
  static final Logger _logger = const Logger('DocumentExtractor');

  /// Hard ceiling on extracted text length. Files producing more text than
  /// this are truncated so ingestion never loads unbounded content into RAM
  /// or blows the LLM token budget. ~250k chars ≈ 62k tokens, well within
  /// safe limits for downstream classification/summarization/generation.
  static const int maxCharsPerSource = 250000;

  /// Ceiling on a single extracted figure's bytes (#1514). Larger figures
  /// (decoded PDF samples or embedded office assets) are skipped with a
  /// warning instead of being persisted.
  static const int maxFigureBytes = PdfExtractor.maxDecodedImageBytes;

  /// Per-chunk ceiling mirroring [ChunkedContentProcessor.maxCharsPerChunk].
  /// Extraction chunks are pre-split to this size so the pipeline never
  /// builds a single giant prompt from one oversized chunk, and the capped
  /// chunk list (not just the text) fits the per-source ceiling above.
  static const int maxCharsPerChunk = 3000;

  /// Per-source figure budget (#937). Figures are base64-persisted (+33%)
  /// into the single `Source.figuresJson` Hive field, so unbounded
  /// embedded images would blow up the record size and the decode/render
  /// cost on every detail-screen build. Figures beyond these caps are
  /// skipped (and logged), never persisted.
  static const int maxFiguresPerSource = 20;
  static const int maxBytesPerFigure = 2 * 1024 * 1024;
  static const int maxTotalFigureBytes = 8 * 1024 * 1024;

  /// Archive declared-size ceilings (#941). ZIP-based formats (DOCX,
  /// EPUB, XLSX, PPTX, ODT, iWork) are inflated lazily via
  /// `ArchiveFile.content`, so the declared uncompressed sizes are
  /// validated before any entry content is touched: a small compressed
  /// file can declare gigabytes uncompressed (zip bomb).
  static const int maxArchiveEntryBytes = 64 * 1024 * 1024;
  static const int maxArchiveTotalBytes = 256 * 1024 * 1024;

  /// Default byte ceiling for a local file read fully into memory for
  /// extraction (#494). A few-hundred-MB scan would otherwise be buffered
  /// whole (plus a second full PDF parse copy) before [maxCharsPerSource]
  /// ever applies, risking OOM on mobile. Oversized inputs are rejected
  /// before any bytes are read.
  static const int maxInputBytesDefault = 100 * 1024 * 1024;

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
  final AsrEngine? _asrEngine;
  final String modelId;

  /// Byte ceiling applied to local files before they are read; see
  /// [maxInputBytesDefault]. Injectable so tests can exercise the guard
  /// without writing a 100 MB fixture.
  final int maxInputBytes;

  /// Locale used to localize typed data-layer failures at this boundary.
  final String _localeName;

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
    int? maxInputBytes,
  })  : _localeName = localeName,
        _pdfExtractor = pdfExtractor ?? PdfExtractor(),
        maxInputBytes = maxInputBytes ?? maxInputBytesDefault,
        _ocrExtractor = ocrExtractor ??
            OcrExtractor(
              mode: ocrMode,
              llmService: llmService,
              modelId: modelId,
              localeName: localeName,
            ),
        _transcriptionExtractor = transcriptionExtractor ??
            TranscriptionExtractor(llmService: llmService, modelId: modelId, localeName: localeName, asrEngine: asrEngine),
        _transcriptionPipeline = transcriptionPipeline,
        _asrEngine = asrEngine;

  Future<Result<ExtractionResult>> extractText({
    required String rawContent,
    required SourceType sourceType,
    String? sourceUrl,
    String? pickedFilePath,
  }) async {
    return Result.capture(() async {
      // #3496: `file://` content is only opened when the app itself got that
      // exact path from the file picker. Pasted text and restored sources can
      // carry arbitrary paths (`file:///home/<user>/.ssh/id_rsa`), so anything
      // not matching the picker path is rejected before any file is touched.
      if (firstUntrustedLocalFileUri([rawContent, sourceUrl], pickedFilePath) !=
          null) {
        _logger.w(
          'Refusing to open a local file reference that did not come from '
          'the file picker',
        );
        return ExtractionResult(
          text: '',
          extractionMethod: 'file_uri_untrusted',
          errorMessage: untrustedLocalFileUriMessage,
        );
      }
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
            result = await _extractTextFile(rawContent);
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
          result = await _extractImage(rawContent, pickedFilePath);
          break;
        case SourceType.video:
          result = await _extractVideo(rawContent, sourceUrl);
          break;
        case SourceType.audio:
          result = await _extractAudio(rawContent, sourceUrl);
          break;
      }
      return _truncateIfExceeds(result);
    }, context: 'DocumentExtractor.extractText');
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
    // Final figure-budget gate (#937): no extraction path may surface
    // more figures than the per-source budget, whatever its text length.
    final cappedFigures = _capFigures(result.figures);
    final figuresDropped = cappedFigures.length != result.figures.length;
    if (result.truncated || result.text.length <= maxCharsPerSource) {
      if (!figuresDropped) return result;
      return _withFigures(result, cappedFigures);
    }

    final truncatedText = result.text.substring(0, maxCharsPerSource);
    final cappedChunks = _capChunks(result.chunks, maxCharsPerSource);
    return ExtractionResult(
      text: truncatedText,
      extractionMethod: result.extractionMethod,
      pageCount: result.pageCount,
      pagesWithoutText: result.pagesWithoutText,
      ocrConfidence: result.ocrConfidence,
      transcriptionConfidence: result.transcriptionConfidence,
      durationSeconds: result.durationSeconds,
      mimeType: result.mimeType,
      errorMessage: result.errorMessage,
      chunks: cappedChunks,
      figures: cappedFigures,
      warnings: result.warnings,
      truncated: true,
      truncationNote: 'Content truncated to $maxCharsPerSource characters '
          '(source exceeds token ceiling). Some material may be missing.',
    );
  }

  /// Copy of [result] with [figures] substituted; all other fields kept.
  static ExtractionResult _withFigures(
    ExtractionResult result,
    List<SourceFigure> figures,
  ) {
    return ExtractionResult(
      text: result.text,
      extractionMethod: result.extractionMethod,
      pageCount: result.pageCount,
      ocrConfidence: result.ocrConfidence,
      transcriptionConfidence: result.transcriptionConfidence,
      durationSeconds: result.durationSeconds,
      mimeType: result.mimeType,
      errorMessage: result.errorMessage,
      chunks: result.chunks,
      figures: figures,
      truncated: result.truncated,
      truncationNote: result.truncationNote,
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
  ///
  /// Only a value that is one link and nothing else counts (#4241): notes that
  /// open with a citation or a shared-document link are material.
  static bool _looksLikeUrl(String value) =>
      _bareUrlRegex.hasMatch(value.trim());

  static final _bareUrlRegex = RegExp(r'^https?://\S*$', caseSensitive: false);

  /// True when [value] is a `file://` URI referencing a local file. Such
  /// references are never readable content themselves (#2327): the file must
  /// be opened, or extraction must fail explicitly, instead of persisting
  /// the URI path as `extractedText`.
  static bool _isFileUri(String value) => value.startsWith('file://');

  /// Rejects a local file above the effective ceiling before any of its
  /// bytes are buffered (#494, #3355, #4140). The effective ceiling is the
  /// smaller of [maxInputBytes] and the optional [formatCeiling]: a parser
  /// limit (e.g. [PdfExtractor.maxFileBytes]) must never be widened by the
  /// generic ingestion ceiling, and a stricter configured ceiling keeps
  /// winning. Returns null when the file is within the ceiling.
  /// The caller must have checked that [file] exists; a stat failure
  /// propagates to the caller's error handling.
  Future<ExtractionResult?> _rejectOversizedFile(
    File file,
    String filePath, {
    int? formatCeiling,
  }) async {
    final fileLength = await file.length();
    final limit = formatCeiling != null && formatCeiling < maxInputBytes
        ? formatCeiling
        : maxInputBytes;
    if (fileLength <= limit) return null;
    _logger.w(
      'Rejecting "$filePath": $fileLength bytes exceeds the '
      '$limit-byte ingestion ceiling',
    );
    return ExtractionResult(
      text: '',
      extractionMethod: 'file_too_large',
      errorMessage: 'This file is ${_formatBytes(fileLength)}, above '
          'the ${_formatBytes(limit)} limit for a single '
          'source. Split or compress it and try again.',
    );
  }

  /// Reads the plain-text file referenced by the `file://` URI [rawContent]
  /// (#2327). Short files are returned verbatim — there is no minimum-length
  /// gate — while a missing, empty, or unreadable file yields an explicit
  /// error result with empty text rather than the URI itself.
  Future<ExtractionResult> _extractTextFile(String rawContent) async {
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
      // #3355: the same ceiling as every other local file path - a .txt pick
      // must not bypass the #494 guard by reading its bytes before any cap.
      final oversized = await _rejectOversizedFile(file, filePath);
      if (oversized != null) return oversized;
      final content = _decodeTextBytes(
        await file.readAsBytes(),
        context: 'Text file "$filePath"',
      );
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

  /// Decodes plain-text bytes preferring UTF-8 and falling back to latin-1
  /// for legacy Windows-encoded files (#1693): a strict UTF-8 decode keeps
  /// real UTF-8 intact, while latin-1 keeps every accented byte instead of
  /// turning it into U+FFFD. A UTF-8 BOM is stripped. The fallback is logged.
  static String _decodeTextBytes(List<int> bytes, {String context = 'text'}) {
    if (bytes.isEmpty) return '';
    final data = bytes.length >= 3 &&
            bytes[0] == 0xEF &&
            bytes[1] == 0xBB &&
            bytes[2] == 0xBF
        ? bytes.sublist(3)
        : bytes;
    try {
      return utf8.decode(data);
    } on FormatException catch (e) {
      _logger.w('$context is not valid UTF-8 ($e); decoding it as latin-1');
      return latin1.decode(data);
    }
  }

  /// Human-readable byte count for user-facing size-limit messages (#494).
  /// Integer arithmetic only, so it needs no locale-specific formatting.
  static String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) return '${bytes ~/ (1024 * 1024)} MB';
    if (bytes >= 1024) return '${bytes ~/ 1024} KB';
    return '$bytes bytes';
  }

  // --- Figure (image/chart/diagram) extraction (Vision Next-Term section 4.1) ---

  /// Converts PDF image XObjects into [SourceFigure]s so figures survive
  /// ingestion. `null`/empty image lists produce an empty list.
  ///
  /// The bytes handed to the renderer must match the declared MIME type
  /// (#1635): `PdfPageImage.bytes` holds *decoded samples* (for
  /// `FlateDecode` and friends, zlib-inflated pixel data), not a PNG file,
  /// so sample data is re-wrapped into a real PNG container whenever its
  /// dimensions allow it. Samples that cannot be wrapped (unknown color
  /// space, missing dimensions, CMYK, CCITT fax data, ...) are labelled
  /// `application/octet-stream` — explicitly non-renderable — instead of
  /// lying about the format. Self-describing streams (`DCTDecode` JPEG,
  /// `JPXDecode`, `JBIG2Decode`) pass through unchanged. Figures above
  /// [maxFigureBytes] are skipped (#1514).
  static List<SourceFigure> figuresFromPdfImages(List<PdfPageImage>? images) {
    if (images == null || images.isEmpty) return const [];
    final result = <SourceFigure>[];
    for (final img in images) {
      if (img.bytes.isEmpty) continue;
      // Per-figure decoded-image ceiling before any re-encoding (#1514).
      if (img.bytes.length > maxFigureBytes) {
        _logger.w(
          'Skipping PDF figure on page ${img.pageNumber}: '
          '${img.bytes.length} bytes exceeds figure limit $maxFigureBytes',
        );
        continue;
      }
      // Honest MIME type and renderer-ready bytes (#1635), then the
      // per-source count/total/duplicate budget (#937).
      final (mimeType, bytes) = _renderablePdfImage(img);
      _addFigureWithinBudget(
        result,
        SourceFigure(
          pageNumber: img.pageNumber,
          bytes: bytes,
          caption: img.name ?? '',
          mimeType: mimeType,
          source: 'pdf',
        ),
      );
    }
    return result;
  }

  /// Maps a [PdfPageImage] to (MIME type, renderer-ready bytes) whose
  /// format honestly matches the bytes (#1635). See [figuresFromPdfImages].
  static (String, Uint8List) _renderablePdfImage(PdfPageImage img) {
    final filters = (img.filter ?? '')
        .split(',')
        .map((f) => f.trim().normalized)
        .where((f) => f.isNotEmpty)
        .toList();
    final last = filters.isEmpty ? '' : filters.last;
    // Self-describing compressed formats: the decoded bytes already are a
    // complete file of the declared type, so they pass through untouched.
    if (last.contains('dct') || last.contains('jpeg')) {
      return ('image/jpeg', img.bytes);
    }
    if (last.contains('jpx')) return ('image/jp2', img.bytes);
    if (last.contains('jbig')) return ('image/jbig2', img.bytes);
    // CCITT fax data is G3/G4 bitonal fax code, not a TIFF (or PNG) file.
    if (filters.any((f) => f.contains('ccitt'))) {
      return ('application/octet-stream', img.bytes);
    }
    // Everything else (Flate/LZW/RunLength/ASCII85/ASCIIHex chains and
    // unfiltered streams) leaves raw pixel samples: wrap them in a PNG.
    final png = _encodePngFromSamples(img);
    if (png != null) return ('image/png', png);
    return ('application/octet-stream', img.bytes);
  }

  /// Wraps raw decoded samples in a PNG container (signature + IHDR +
  /// zlib-compressed IDAT with filter-0 scanlines + IEND), or returns
  /// `null` when the samples cannot be represented as PNG: unknown
  /// geometry, a color space PNG cannot express (CMYK, Lab, Indexed), an
  /// unsupported bit depth combination, or fewer bytes than the declared
  /// dimensions require. Extra trailing bytes are ignored.
  static Uint8List? _encodePngFromSamples(PdfPageImage img) {
    final width = img.width;
    final height = img.height;
    if (width <= 0 || height <= 0) return null;
    final bitsPerComponent = img.bitsPerComponent == 0 ? 8 : img.bitsPerComponent;
    if (!{1, 2, 4, 8, 16}.contains(bitsPerComponent)) return null;

    final colorSpace = img.colorSpace.normalized;
    final (components, pngColorType) = switch (colorSpace) {
      'devicegray' || 'gray' || 'g' => (1, 0),
      'devicergb' || 'rgb' => (3, 2),
      _ => (0, 0),
    };
    if (components == 0) return null;
    // PNG allows only 8/16-bit samples for truecolor data.
    if (pngColorType == 2 && bitsPerComponent != 8 && bitsPerComponent != 16) {
      return null;
    }

    final rowBytes = (width * components * bitsPerComponent + 7) ~/ 8;
    final expected = rowBytes * height;
    if (img.bytes.length < expected) return null;

    final scanlines = BytesBuilder(copy: false);
    for (var row = 0; row < height; row++) {
      scanlines.addByte(0); // PNG filter type None for every row.
      final start = row * rowBytes;
      scanlines.add(img.bytes.sublist(start, start + rowBytes));
    }
    final compressed = ZLibEncoder().encode(scanlines.takeBytes());

    final out = BytesBuilder(copy: false);
    out.add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    final ihdr = BytesBuilder(copy: false)
      ..add(_uint32(width))
      ..add(_uint32(height))
      ..addByte(bitsPerComponent)
      ..addByte(pngColorType)
      ..add(const [0, 0, 0]); // compression, filter, interlace
    out.add(_pngChunk('IHDR', ihdr.takeBytes()));
    out.add(_pngChunk('IDAT', Uint8List.fromList(compressed)));
    out.add(_pngChunk('IEND', Uint8List(0)));
    return out.takeBytes();
  }

  static Uint8List _uint32(int value) => Uint8List.fromList([
        (value >> 24) & 0xFF,
        (value >> 16) & 0xFF,
        (value >> 8) & 0xFF,
        value & 0xFF,
      ]);

  static Uint8List _pngChunk(String type, Uint8List data) {
    final typeBytes = Uint8List.fromList(type.codeUnits);
    final crcInput = BytesBuilder(copy: false)
      ..add(typeBytes)
      ..add(data);
    final chunk = BytesBuilder(copy: false)
      ..add(_uint32(data.length))
      ..add(typeBytes)
      ..add(data)
      ..add(_uint32(_crc32(crcInput.takeBytes())));
    return chunk.takeBytes();
  }

  /// CRC-32 (IEEE, as used by PNG chunks) over [data].
  static int _crc32(Uint8List data) {
    var crc = 0xFFFFFFFF;
    for (final byte in data) {
      crc ^= byte;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
      }
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
  /// Adds [figure] to [figures] only if it fits the per-source figure
  /// budget (#937): non-empty, within the per-figure byte cap, within
  /// the count and total-bytes caps, and not a byte-for-byte duplicate
  /// of a kept figure (office extractors re-reference the same asset,
  /// and DOCX previously added it once per reference). Skips are
  /// logged at `w`. Returns whether the figure was kept.
  static bool _addFigureWithinBudget(
    List<SourceFigure> figures,
    SourceFigure? figure,
  ) {
    if (figure == null || figure.bytes.isEmpty) return false;
    if (figure.bytes.length > maxBytesPerFigure) {
      _logger.w(
        'Skipping oversized figure (${figure.bytes.length} bytes, '
        'budget $maxBytesPerFigure) from ${figure.source}',
      );
      return false;
    }
    if (figures.length >= maxFiguresPerSource) {
      _logger.w(
        'Skipping figure: per-source figure count budget '
        '$maxFiguresPerSource reached',
      );
      return false;
    }
    var totalBytes = figure.bytes.length;
    for (final kept in figures) {
      totalBytes += kept.bytes.length;
      if (kept.bytes.length == figure.bytes.length &&
          _bytesEqual(kept.bytes, figure.bytes)) {
        _logger.w(
          'Skipping duplicate figure (${figure.bytes.length} bytes, '
          'identical to a kept figure)',
        );
        return false;
      }
    }
    if (totalBytes > maxTotalFigureBytes) {
      _logger.w(
        'Skipping figure: total figure bytes would exceed budget '
        '$maxTotalFigureBytes',
      );
      return false;
    }
    figures.add(figure);
    return true;
  }

  /// Reads the archive entry [resolvedPath] only if it can still fit the
  /// per-source figure budget, then applies the same budget gate as every
  /// other extractor (#4026, #937). The count cap and the entry's declared
  /// size against the remaining total-byte budget are checked *before*
  /// `content` inflates the entry, so a document referencing many
  /// over-budget images is never inflated one by one.
  ///
  /// This is the production gate of the DOCX collector; it is
  /// `@visibleForTesting` only so the pre-read bound can be asserted with a
  /// counting byte list.
  @visibleForTesting
  static bool addArchiveFigureWithinBudget(
    Archive archive,
    String resolvedPath,
    List<SourceFigure> figures, {
    int pageNumber = 0,
    String caption = '',
    String mimeType = '',
    String source = 'office',
  }) {
    if (resolvedPath.isEmpty) return false;
    if (figures.length >= maxFiguresPerSource) {
      _logger.w(
        'Skipping archive figure ${redactPath(resolvedPath)}: per-source '
        'figure count budget $maxFiguresPerSource reached',
      );
      return false;
    }
    var totalBytes = 0;
    for (final kept in figures) {
      totalBytes += kept.bytes.length;
    }
    final remainingBytes = maxTotalFigureBytes - totalBytes;
    for (final file in archive.files) {
      if (file.name != resolvedPath) continue;
      if (file.size > remainingBytes) {
        _logger.w(
          'Skipping archive figure ${redactPath(resolvedPath)}: declared '
          '${file.size} bytes exceeds remaining total figure budget '
          '$remainingBytes',
        );
        return false;
      }
      break;
    }
    final figure = _readArchiveFigureSafely(
      archive,
      resolvedPath,
      pageNumber: pageNumber,
      caption: caption,
      mimeType: mimeType,
      source: source,
    );
    return _addFigureWithinBudget(figures, figure);
  }

  /// Applies [_addFigureWithinBudget] to an existing figure list,
  /// preserving order. Used as the final gate in [_truncateIfExceeds]
  /// so no extraction path can persist figures over budget.
  static List<SourceFigure> _capFigures(List<SourceFigure> figures) {
    if (figures.isEmpty) return figures;
    final capped = <SourceFigure>[];
    for (final figure in figures) {
      _addFigureWithinBudget(capped, figure);
    }
    return capped;
  }

  static bool _bytesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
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
    String source = 'office',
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
    // Reject on the declared size before `content` inflates the entry
    // (#937 per-figure cap, #941 declared-size ceiling).
    if (archiveFile.size > maxBytesPerFigure) {
      _logger.w(
        'Skipping archive figure ${redactPath(resolvedPath)}: declared '
        '${archiveFile.size} bytes exceeds per-figure budget '
        '$maxBytesPerFigure',
      );
      return null;
    }
    final content = archiveFile.content;
    if (content is! List<int>) return null;
    final bytes = Uint8List.fromList(content);
    if (bytes.isEmpty || bytes.length > maxBytesPerFigure) {
      if (bytes.length > maxBytesPerFigure) {
        _logger.w(
          'Skipping archive figure ${redactPath(resolvedPath)}: inflated '
          '${bytes.length} bytes exceeds per-figure budget '
          '$maxBytesPerFigure',
        );
      }
      return null;
    }
    return SourceFigure(
      pageNumber: pageNumber,
      bytes: bytes,
      caption: caption,
      mimeType: mimeType.isNotEmpty ? mimeType : _mimeTypeFromExtension(resolvedPath),
      source: source,
    );
  }

  /// [figureFromArchiveAsset] with per-item isolation: reading an embedded
  /// image inflates its archive entry, and a malformed entry throws. One
  /// corrupt image must never discard the document text already extracted
  /// (#822), so the failure is logged at `w` and the figure is skipped.
  static SourceFigure? _readArchiveFigureSafely(
    Archive archive,
    String resolvedPath, {
    int pageNumber = 0,
    String caption = '',
    String mimeType = '',
    String source = 'office',
  }) {
    try {
      return figureFromArchiveAsset(
        archive,
        resolvedPath,
        pageNumber: pageNumber,
        caption: caption,
        mimeType: mimeType,
        source: source,
      );
    } catch (e, stackTrace) {
      _logger.w(
        'Skipping archive figure ${redactPath(resolvedPath)}: '
        'failed to read the embedded image',
        e,
        stackTrace,
      );
      return null;
    }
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

  /// Lowercased extension of [filePath]'s basename, or `''` when it has none.
  /// `split('.').last` would return the whole path for a dotless path.
  static String _extensionOf(String filePath) {
    final name = filePath.split(RegExp(r'[/\\]')).last;
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? '' : name.substring(dot + 1).normalized;
  }

  /// Extensions that are genuinely plain text, so the UTF-8 fallback decode
  /// below is safe for them. Binary containers (pdf/ZIP/office) must never
  /// be decoded as text — that would persist raw binary as `extractedText`.
  static const _plainTextExtensions = {
    'txt',
    'md',
    'markdown',
    'mdown',
    'csv',
    'tsv',
    'json',
    'jsonl',
    'tex',
    'log',
    'srt',
    'vtt',
    'yaml',
    'yml',
    'rtf',
  };

  /// Extensions that are binary containers even when their bytes happen to
  /// look printable: a scanned PDF's header and object dictionaries are
  /// ASCII, so the printable-ratio heuristic must never override the
  /// extension for these. ZIP-based office/epub containers are refused
  /// earlier by the ZIP magic branch; this set also covers the non-ZIP ones.
  static const _binaryContainerExtensions = {
    'pdf',
    'doc',
    'dot',
    'xls',
    'xlt',
    'ppt',
    'pot',
    'docx',
    'docm',
    'xlsx',
    'xlsm',
    'pptx',
    'pptm',
    'odt',
    'ods',
    'odp',
    'epub',
    'zip',
    'rar',
    '7z',
    'gz',
    'tgz',
    'bz2',
    'xz',
    'zst',
    'tar',
  };

  /// Heuristic: true when [bytes] look like human-readable text rather than
  /// a binary container. Any NUL byte disqualifies; otherwise a high
  /// printable ratio over a prefix sample is required.
  static bool _looksLikeText(Uint8List bytes) {
    final sampleLen = bytes.length < 4096 ? bytes.length : 4096;
    if (sampleLen == 0) return false;
    var printable = 0;
    for (var i = 0; i < sampleLen; i++) {
      final b = bytes[i];
      if (b == 0) return false;
      if (b == 0x09 ||
          b == 0x0A ||
          b == 0x0D ||
          (b >= 0x20 && b <= 0x7E) ||
          b >= 0x80) {
        printable++;
      }
    }
    return printable / sampleLen >= 0.85;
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

    if (_looksLikeUrl(rawContent) || rawContent.startsWith('data:')) {
      // A URL, or a web-picked file's base64 data URL, is a reference to
      // content -- not readable content itself (#1393). Persisting it as
      // `extractedText` would feed the URL/encoded blob to the LLM as if it
      // were study material, so fail explicitly with empty text instead.
      _logger.w(
        'Refusing to persist a URL/data URL as extracted document text '
        '(input length ${rawContent.length})',
      );
      return ExtractionResult(
        text: '',
        extractionMethod: 'pdf_url_unsupported',
        errorMessage: 'This input is a URL or an encoded file, not readable '
            'document text. Open or fetch the file first, or paste the '
            'material directly.',
      );
    }

    if (rawContent.isEmpty) {
      return ExtractionResult(text: '', extractionMethod: 'pdf_empty');
    }

    if (rawContent.startsWith('file://')) {
      final filePath = rawContent.substring(7);
      final file = File(filePath);
      if (await file.exists()) {
        try {
          // #494: reject oversized inputs before buffering the whole file
          // (and before the PDF parser makes its second full copy). A .pdf
          // also honors the parser's stricter ceiling (#4140): a 50-100 MB
          // PDF used to be buffered here only to be rejected as unreadable.
          final oversized = await _rejectOversizedFile(
            file,
            filePath,
            formatCeiling: _extensionOf(filePath) == 'pdf'
                ? PdfExtractor.maxFileBytes
                : null,
          );
          if (oversized != null) return oversized;
          final bytes = await file.readAsBytes();
          final isZip = bytes.length >= 4 &&
              bytes[0] == 0x50 && bytes[1] == 0x4B &&
              bytes[2] == 0x03 && bytes[3] == 0x04;

          if (isZip) {
            final extension = _extensionOf(filePath);
            try {
              final extracted = await _extractFromZip(bytes, extension);
              if (extracted.isFailure) {
                final error = extracted.error ?? 'unknown archive error';
                _logger.w('Rejected $extension archive: $error');
                return ExtractionResult(
                  text: '',
                  extractionMethod: '${extension}_no_text',
                  errorMessage: error,
                );
              }
              final (text, figures) = extracted.data!;
              if (text.isNotEmpty) {
                // #4155: chunks feed chunk classification and question
                // generation, so strip image placeholders before chunking --
                // not only on the text field -- to keep the no-leak invariant
                // for every downstream field. Figures stay as collected.
                final cleanText = stripImagePlaceholders(text);
                final chunks = _chunkContent(cleanText);
                return ExtractionResult(
                  text: cleanText,
                  extractionMethod: '${extension}_parsed',
                  pageCount: chunks.isNotEmpty ? chunks.length : null,
                  chunks: chunks,
                  figures: figures,
                );
              }
              if (figures.isNotEmpty) {
                // Figures alone are not a successful text extraction (#3712):
                // reporting success with empty text made ContentPipeline fall
                // back to the `file://` URI as the material for classification
                // and chunking. Keep the figures on the failed result instead.
                _logger.w(
                  'No text extracted from $extension archive '
                  '(${figures.length} figures only); treating as failure',
                );
                return ExtractionResult(
                  text: '',
                  extractionMethod: '${extension}_figures_only',
                  figures: figures,
                  errorMessage: 'No readable text could be extracted from this '
                      '$extension file: it contains images or figures only. '
                      'Use a text-based version or paste the text directly.',
                );
              }
            } on _EpubEncryptedException catch (e) {
              // #2227: never persist ciphertext as a successful extraction.
              _logger.w(
                'EPUB is encrypted/DRM-protected; refusing to decode it as text',
                e,
              );
              return ExtractionResult(
                text: '',
                extractionMethod: 'epub_encrypted',
                errorMessage:
                    'EPUB is encrypted/DRM-protected, so its text cannot be '
                    'extracted. Please use an unencrypted copy.',
              );
            } catch (e) {
              _logger.w('Failed to parse $extension archive: $e');
              return ExtractionResult(
                text: '',
                extractionMethod: '${extension}_parse_failed',
                errorMessage: 'Failed to extract text from $extension file: $e',
              );
            }
            // ZIP bytes are never text: when no extractor produced content
            // (unhandled extension, empty archive, missing parts) fail with a
            // readable error instead of UTF-8 decoding the compressed binary
            // and persisting garbage as study material (#1909).
            _logger.w(
              'No text extracted from $extension archive; '
              'refusing to decode ZIP bytes as text',
            );
            return ExtractionResult(
              text: '',
              extractionMethod: '${extension}_no_text',
              errorMessage: 'No readable text could be extracted from this '
                  '$extension file. It may be empty, corrupt, or in an '
                  'unsupported format.',
            );
          }

          // #4206: Office stores a password-protected DOCX/XLSX/PPTX as a
          // compound file, which no extractor below can read. Say so instead
          // of advising a clearer scan.
          if (CompoundFileProbe.isEncryptedOfficePackage(bytes)) {
            _logger.w(
              'Office document is password-protected: '
              '${redactPath(filePath)}',
            );
            return ExtractionResult(
              text: '',
              extractionMethod: 'office_encrypted',
              errorKind: ResultErrorKind.encryptedFile,
              errorMessage: 'This document is password-protected. Remove the '
                  'password or upload an unlocked copy.',
            );
          }

          final extension = _extensionOf(filePath);
          if (extension == 'rtf') {
            // RTF is byte-oriented (#1910): decode UTF-8 when valid, else
            // latin-1 so cp1252 accents survive instead of becoming U+FFFD.
            final content = _decodeTextBytes(
              bytes,
              context: 'RTF file "$filePath"',
            );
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
            final content = _decodeTextBytes(
              bytes,
              context: 'Text file "$filePath"',
            );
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
            final extracted = pdfResult.fold<ExtractionResult?>(
              (data) {
                if (data.text.isNotEmpty) {
                  // Prefer per-page chunks so pageStart/pageEnd carry the
                  // real PDF page numbers (page-range reads select on them);
                  // fall back to plain paragraph chunking when the extractor
                  // did not report pages.
                  final pages = data.pages;
                  final pageChunks = (pages == null || pages.isEmpty)
                      ? const <SourceChunk>[]
                      : _chunkPdfPages(pages);
                  final chunks =
                      pageChunks.isNotEmpty ? pageChunks : _chunkContent(data.text);
                  return ExtractionResult(
                    text: data.text,
                    extractionMethod: data.extractionMethod,
                    pageCount: data.pageCount,
                    pagesWithoutText: data.pagesWithoutText,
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
            // An encrypted PDF must surface as an error, never fall
            // through to decoding the raw (ciphertext) file as text
            // below (#1087). Branch on the typed failure kind: the
            // human-readable message is not a protocol.
            final pdfErrorKind = pdfResult.errorKind;
            if (pdfErrorKind == ResultErrorKind.encryptedFile) {
              _logger.w(
                'PDF extraction reported an encrypted document; '
                'not falling back to raw file text',
              );
              return ExtractionResult(
                text: '',
                extractionMethod: 'pdf',
                errorKind: pdfErrorKind,
                errorMessage: pdfResult.error ??
                    'The PDF is password-protected and cannot be read.',
              );
            }
            // A known PDF that could not be read (over the parser ceiling,
            // corrupt, or unreadable bytes) must surface the typed failure
            // instead of the binary-container gate's "scanned or image-only"
            // advice, which can never help (#4140). Scoped to .pdf: the
            // probe above also runs for non-ZIP unknown extensions, which
            // legitimately fall back to plain text below.
            if (pdfErrorKind == ResultErrorKind.unreadableFile &&
                extension == 'pdf') {
              _logger.w(
                'PDF extraction reported an unreadable document; '
                'not falling back to raw file text',
              );
              return ExtractionResult(
                text: '',
                extractionMethod: 'pdf',
                errorKind: pdfErrorKind,
                errorMessage: pdfResult.error ??
                    'The PDF could not be read. It may be corrupt, '
                        'password-protected, or too large.',
              );
            }
            if (pdfErrorKind == ResultErrorKind.noTextFound) {
              final figures = figuresFromPdfImages(
                  _pdfExtractor.extractImages(bytes));
              if (figures.isNotEmpty) {
                // As for office files (#3712): not a successful extraction,
                // but the page images are kept (#3926).
                return ExtractionResult(
                  text: '',
                  extractionMethod: 'pdf_figures_only',
                  errorKind: pdfErrorKind,
                  figures: figures,
                  errorMessage: 'No readable text could be extracted from '
                      'this pdf file. It may be a scanned or image-only '
                      'document. Its page images were kept. Try a text-based '
                      'file or paste the text directly.',
                );
              }
            }
          }

          // Structured extraction (PDF text layer) yielded nothing. Never
          // decode binary containers as text: for a scanned/image-only PDF
          // that would persist raw binary as `extractedText` and feed it to
          // every downstream LLM stage. The gate is extension-driven where
          // the extension is known: a binary container always fails, and the
          // printable-text heuristic only decides for unknown extensions
          // (its 4 KB prefix sample cannot see a binary tail).
          final isBinaryContainer =
              _binaryContainerExtensions.contains(extension);
          if (!_plainTextExtensions.contains(extension) &&
              (isBinaryContainer || !_looksLikeText(bytes))) {
            final label = extension.isEmpty ? 'file' : '$extension file';
            _logger.w(
              'No readable text in binary $label: ${redactPath(filePath)}',
            );
            return ExtractionResult(
              text: '',
              extractionMethod:
                  '${extension.isEmpty ? 'file' : extension}_no_text',
              errorKind: ResultErrorKind.noTextFound,
              errorMessage: 'No readable text could be extracted from this '
                  '$label. It may be a scanned or image-only document. Try a '
                  'text-based file or a clearer scan.',
            );
          }

          final content = _decodeTextBytes(
            bytes,
            context: 'File "$filePath"',
          );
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
        errorKind: ResultErrorKind.unreadableFile,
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
    // #2593: any content starting with markup is parsed as HTML, even when it
    // only carries opening tags (the DOM parser closes them). The raw-text
    // path is kept only when stripping yields no readable text.
    if (rawContent.trimLeft().startsWith('<')) {
      final text = stripHtmlToText(rawContent);
      if (text.isNotEmpty) {
        return ExtractionResult(text: text, extractionMethod: 'html_stripped');
      }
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
        errorKind: ResultErrorKind.noTextFound,
      );
    }
    return ExtractionResult(text: rawContent, extractionMethod: 'web_direct');
  }

  Future<ExtractionResult> _extractImage(
    String rawContent,
    String? pickedFilePath,
  ) async {
    final ocrResult = await _ocrExtractor.extractText(
      rawContent: rawContent,
      sourceUrl: null,
      pickedFilePath: pickedFilePath,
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

  /// Resolves a typed transcription failure to a localized message for the
  /// persisted [ExtractionResult.errorMessage] the UI renders verbatim.
  String _transcriptionFailureMessage(TranscriptionFailure failure) {
    final locale = Locale(_localeName);
    final l10n = AppLocalizations.delegate.isSupported(locale)
        ? lookupAppLocalizations(locale)
        : null;
    return transcriptionFailureMessage(failure, l10n);
  }

  Future<ExtractionResult> _extractVideo(
    String rawContent,
    String? sourceUrl,
  ) async {
    final pipeline = _transcriptionPipeline;
    final TranscriptionResult result;
    if (pipeline != null) {
      final pipelineResult = await pipeline.transcribe(
          rawContent: rawContent, sourceUrl: sourceUrl);
      if (pipelineResult.isFailure || pipelineResult.data == null) {
        _logger.w(
            'Transcription pipeline failed for video', pipelineResult.error);
        return ExtractionResult(
          text: '',
          extractionMethod: 'video_transcription_failed',
          errorMessage: pipelineResult.error ?? 'Transcription failed',
        );
      }
      result = pipelineResult.data!;
    } else {
      result = await _transcriptionExtractor.transcribeVideo(
        rawContent: rawContent,
        sourceUrl: sourceUrl,
      );
    }

    if (result.text.isNotEmpty) {
      return ExtractionResult(
        text: result.text,
        extractionMethod: result.extractionMethod,
        durationSeconds: result.durationSeconds,
        transcriptionConfidence: result.confidence,
      );
    }

    if (result.isError) {
      // The pipeline marks a caption-less YouTube video as
      // `youtube_captions_required` when an ASR engine is configured: the
      // engine cannot fetch the YouTube audio stream here, so explain that
      // instead of the generic no-captions failure (#1101).
      if (result.extractionMethod == 'youtube_captions_required') {
        return ExtractionResult(
          text: '',
          extractionMethod: 'youtube_captions_required',
          errorMessage: 'No YouTube transcript was available. An ASR engine '
              'is configured, but the YouTube audio stream cannot be fetched '
              'for ASR transcription. Upload captions, a transcript, or the '
              'audio file.',
          durationSeconds: result.durationSeconds,
        );
      }
      return ExtractionResult(
        text: '',
        extractionMethod: result.extractionMethod,
        errorMessage: _transcriptionFailureMessage(result.failure!),
        durationSeconds: result.durationSeconds,
      );
    }
    // An empty sourceUrl must not shadow a file:// rawContent (#1082).
    final effectiveUrl =
        (sourceUrl != null && sourceUrl.isNotEmpty) ? sourceUrl : rawContent;
    if (isYouTubeUrl(effectiveUrl)) {
      if (result.extractionMethod == 'youtube_invalid_url') {
        return ExtractionResult(
          text: '',
          extractionMethod: 'youtube_invalid_url',
          errorMessage: 'Invalid YouTube URL. Paste a valid '
              'youtube.com/watch?v=... or youtu.be/... link.',
          durationSeconds: null,
        );
      }
      // Only claim no ASR engine is configured when that is actually true
      // (#1101). Caption-less videos with a configured engine arrive as the
      // typed `youtube_captions_required` failure handled above; a non-error
      // empty result here must still not claim ASR is missing when it is
      // available.
      final asrAvailable = _asrEngine?.isAvailable ?? false;
      return ExtractionResult(
        text: '',
        extractionMethod: 'youtube_transcript_missing',
        errorMessage: asrAvailable
            ? 'No YouTube transcript was available. An ASR engine is '
                'configured, but the video audio stream could not be '
                'obtained for ASR transcription. Upload captions, a '
                'transcript, or the audio file.'
            : 'No YouTube transcript was available and no offline ASR '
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
    final TranscriptionResult result;
    if (pipeline != null) {
      final pipelineResult = await pipeline.transcribe(
          rawContent: rawContent, sourceUrl: sourceUrl);
      if (pipelineResult.isFailure || pipelineResult.data == null) {
        _logger.w(
            'Transcription pipeline failed for audio', pipelineResult.error);
        return ExtractionResult(
          text: '',
          extractionMethod: 'audio_transcription_failed',
          errorMessage: pipelineResult.error ?? 'Transcription failed',
        );
      }
      result = pipelineResult.data!;
    } else {
      result = await _transcriptionExtractor.transcribeAudio(
        rawContent: rawContent,
        sourceUrl: sourceUrl,
      );
    }

    if (result.text.isNotEmpty) {
      // #2147: a chunked run can return text AND an error (some chunks failed
      // ASR). Keeping only the text would record the source as a clean success
      // and silently drop the failed-chunk information, so carry it as a
      // warning while keeping the partial transcript.
      return ExtractionResult(
        text: result.text,
        extractionMethod: result.extractionMethod,
        durationSeconds: result.durationSeconds,
        transcriptionConfidence: result.confidence,
        warnings: result.isError
            ? [_transcriptionFailureMessage(result.failure!)]
            : const [],
      );
    }

    if (result.isError) {
      return ExtractionResult(
        text: '',
        extractionMethod: result.extractionMethod,
        errorMessage: _transcriptionFailureMessage(result.failure!),
        durationSeconds: result.durationSeconds,
      );
    }
    // An empty sourceUrl must not shadow a file:// rawContent (#1082).
    final effectiveUrl =
        (sourceUrl != null && sourceUrl.isNotEmpty) ? sourceUrl : rawContent;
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

  /// Builds chunks from per-page PDF text, setting
  /// [SourceChunk.pageStart]/[SourceChunk.pageEnd] to each chunk's source
  /// page so page-range reads select by page rather than chunk index.
  /// Blank pages yield no chunk; later pages keep their true page numbers.
  /// Paragraphs larger than [maxCharsPerChunk] are hard-sliced, with every
  /// slice carrying the same page span.
  List<SourceChunk> _chunkPdfPages(List<PdfPageText> pages) {
    final sorted = [...pages]
      ..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
    final chunks = <SourceChunk>[];
    for (final page in sorted) {
      final pageText = page.text.trim();
      if (pageText.isEmpty) continue;
      for (final rawPara in pageText.split(RegExp(r'\n\s*\n'))) {
        final para = rawPara.trim();
        if (para.isEmpty) continue;
        if (para.length > maxCharsPerChunk) {
          var start = 0;
          while (start < para.length) {
            final end = (start + maxCharsPerChunk).clamp(0, para.length);
            chunks.add(SourceChunk(
              chunkIndex: chunks.length,
              pageStart: page.pageNumber,
              pageEnd: page.pageNumber,
              text: para.substring(start, end),
              heading: start == 0 ? _detectHeading(para) : null,
            ));
            start = end;
          }
          continue;
        }
        chunks.add(SourceChunk(
          chunkIndex: chunks.length,
          pageStart: page.pageNumber,
          pageEnd: page.pageNumber,
          text: para,
          heading: _detectHeading(para),
        ));
      }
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
    // #2592: no case-based fallback. `trimmed == trimmed.toUpperCase()` is
    // always true for uncased scripts (CJK, Arabic, ...), so it labelled
    // every short line a heading. Headings now come from document
    // structure (Markdown/HTML/ODT/DOCX markers) or the explicit
    // chapter/numbered patterns below; anything else returns null.
    return _detectChapterHeading(text);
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

  /// Score multiplier for a candidate whose own or an ancestor's
  /// class/id/role matches a boilerplate signature. A penalty, never a
  /// pre-scoring delete: the keyword list must not be able to remove the
  /// article before the structural scorer has seen it (#1855).
  static const double _boilerplatePenalty = 0.1;

  /// True when [element] or one of its ancestors carries a boilerplate
  /// class/id/role signature (sidebar, comments, header, …).
  static bool _hasBoilerplateSignature(Element element) {
    for (Element? current = element;
        current != null;
        current =
            current.parent is Element ? current.parent as Element : null) {
      final signature =
          '${current.className} ${current.id} ${current.attributes['role'] ?? ''}'
              .normalized;
      if (signature.isEmpty) continue;
      if (_boilerplateKeywords.any(signature.contains)) return true;
    }
    return false;
  }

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
      // Boilerplate signatures lower a candidate's rank instead of deleting
      // it, so the scorer picks the main content and the winner is kept even
      // when its own class/id looks boilerplate-y (#1855).
      if (_hasBoilerplateSignature(el)) {
        score *= _boilerplatePenalty;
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

  /// CSS selector for [_terminalBlockTags], used to tell an inline-only
  /// subtree (its text joins the surrounding run) from one that still holds
  /// block content (it must be walked recursively).
  static final String _terminalBlockSelector = _terminalBlockTags.join(',');

  static String _renderMainText(Element root) {
    final blocks = <String>[];

    // Ordinary text is split into one block per line, as before. Table
    // blocks are added whole so their rows stay adjacent.
    void addText(String text) {
      for (final line in text.split(RegExp(r'\s*\n\s*'))) {
        final t = line.trim();
        if (t.isNotEmpty) blocks.add(t);
      }
    }

    // Emits every piece of text under [e] exactly once, in document order:
    // a terminal block tag is emitted whole and never descended into (its
    // `text` already covers nested content), while direct text nodes,
    // inline wrappers and inline-only subtrees of non-terminal containers
    // are buffered together (#1908, #1096). Previously only text whose
    // parent was a terminal block survived, so
    // `<div><p>Para</p>bare note</div>` dropped the bare note.
    void collect(Element e) {
      final buffer = StringBuffer();

      void flush() {
        // Inline nodes may already include the space between words.
        addText(buffer.toString().replaceAll(RegExp(r'[ \t]+'), ' '));
        buffer.clear();
      }

      for (final node in e.nodes) {
        if (node is Text) {
          buffer.write(node.text);
          buffer.write(' ');
          continue;
        }
        if (node is! Element) continue;
        final tag = node.localName?.toLowerCase();
        if (tag == null) continue;
        if (tag == 'table') {
          flush();
          // #2587: render a whole table as one markdown table instead of
          // emitting every cell as its own paragraph.
          final caption = node.querySelector('caption')?.text.trim();
          if (caption != null && caption.isNotEmpty) blocks.add(caption);
          final rows = <List<String>>[];
          for (final row in node.querySelectorAll('tr')) {
            final cells = <String>[];
            for (final cell in row.children) {
              final cellTag = cell.localName?.toLowerCase();
              if (cellTag == 'td' || cellTag == 'th') {
                cells.add(cell.text.trim());
              }
            }
            if (cells.isNotEmpty) rows.add(cells);
          }
          final tableText = renderMarkdownTable(rows);
          if (tableText.isNotEmpty) blocks.add(tableText.trim());
        } else if (_terminalBlockTags.contains(tag)) {
          flush();
          // Keep the document's own heading structure (#2592): HTML h1-h6
          // become Markdown headings so the chunker can derive headings
          // from structure instead of guessing from casing.
          final level = _htmlHeadingLevel(tag);
          if (level != null) {
            final t = node.text.trim();
            if (t.isNotEmpty) blocks.add('${'#' * level} $t');
          } else {
            addText(node.text);
          }
        } else if (tag == 'br') {
          flush();
        } else if (node.querySelectorAll(_terminalBlockSelector).isEmpty) {
          // Inline content: keep its text in the surrounding run so
          // words split by a <span>/<b> stay together. An inline wrapper
          // that still contains block content (<a><h2>..</h2><p>..</p></a>)
          // is walked below so its blocks stay separated.
          buffer.write(node.text);
          buffer.write(' ');
        } else {
          flush();
          collect(node);
        }
      }
      flush();
    }

    collect(root);
    if (blocks.isEmpty) addText(root.text);

    return blocks.join('\n\n');
  }

  /// Renders [rows] as a GitHub-style markdown table: the first row is the
  /// header, followed by the separator, and every row is padded to the widest
  /// row so cells stay aligned. Shared by the HTML and DOCX table paths
  /// (#2587); the ODT path keeps its budget-aware variant that emits the same
  /// dialect while bounding repeated cells.
  static String renderMarkdownTable(List<List<String>> rows) {
    if (rows.isEmpty) return '';
    final maxCols = rows.fold<int>(
      0,
      (max, row) => row.length > max ? row.length : max,
    );
    if (maxCols == 0) return '';

    final buffer = StringBuffer();
    void writeRow(List<String> row) {
      final cells = List<String>.generate(
        maxCols,
        (i) => i < row.length ? row[i].trim() : '',
      );
      buffer.writeln('| ${cells.join(' | ')} |');
    }

    writeRow(rows.first);
    buffer.writeln('|${List.filled(maxCols, '---').join('|')}|');
    for (final row in rows.skip(1)) {
      writeRow(row);
    }
    return buffer.toString();
  }

  /// Returns 1-6 for an HTML `h1`-`h6` tag, or null for any other tag.
  static int? _htmlHeadingLevel(String tag) {
    if (tag.length != 2 || tag[0] != 'h') return null;
    final level = int.tryParse(tag[1]);
    if (level == null || level < 1 || level > 6) return null;
    return level;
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

  /// Returns a student-readable error when [archive]'s declared
  /// uncompressed sizes exceed the ceilings (#941), or `null` when
  /// within budget. This only inspects `ArchiveFile.size` headers —
  /// no entry `content` is touched, so nothing is inflated before
  /// the check.
  @visibleForTesting
  static String? archiveDeclaredSizeError(Archive archive) {
    var totalBytes = 0;
    for (final file in archive.files) {
      if (file.size < 0 || file.size > maxArchiveEntryBytes) {
        _logger.w(
          'Rejecting archive: entry ${file.name} declares '
          '${file.size} uncompressed bytes (entry budget '
          '$maxArchiveEntryBytes)',
        );
        return 'This document archive is too large to open safely: an '
            'embedded file declares an uncompressed size over the '
            'limit. Try a smaller or differently-saved document.';
      }
      totalBytes += file.size;
      if (totalBytes > maxArchiveTotalBytes) {
        _logger.w(
          'Rejecting archive: declared uncompressed total exceeds '
          '$maxArchiveTotalBytes bytes',
        );
        return 'This document archive is too large to open safely: '
            'its embedded files declare a total uncompressed size '
            'over the limit. Try a smaller or differently-saved '
            'document.';
      }
    }
    return null;
  }

  Future<Result<(String, List<SourceFigure>)>> _extractFromZip(
      List<int> bytes, String extension) async {
    final archive = ZipDecoder().decodeBytes(bytes);
    // #941: the declared-size ceiling is a failure of this extraction, not an
    // exception - the caller turns it into a student-readable error like every
    // other archive parse failure.
    final sizeError = archiveDeclaredSizeError(archive);
    if (sizeError != null) return Result.failure(sizeError);
    // iWork extraction is async (QuickLook preview PDF, #3357) and can fail
    // with its own student-readable error; every other extractor is sync.
    final Result<(String, List<SourceFigure>)> extracted = switch (extension) {
      'docx' => Result.success(_extractDocx(archive)),
      'epub' => Result.success(_extractEpub(archive)),
      'xlsx' => _extractXlsx(archive),
      'pptx' => _extractPptx(archive),
      'odt' => Result.success(_extractOdt(archive)),
      'pages' => await _extractIwork(archive, 'pages'),
      'numbers' => await _extractIwork(archive, 'numbers'),
      'key' => await _extractIwork(archive, 'keynote'),
      _ => Result.success(('', const <SourceFigure>[])),
    };
    return extracted;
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
    // Archive paths already collected as figures, so a repeated image
    // (e.g. the same embedded image in several table cells) is only
    // collected once (#1100).
    final seenImagePaths = <String>{};

    final body = document.findAllElements('w:body').firstOrNull;
    if (body != null) {
      _walkDocxBody(
        body,
        archive,
        buffer,
        footnoteBuffer,
        figures,
        seenImagePaths,
      );
    }

    final footnotes = _extractDocxFootnotes(archive);
    if (footnotes.isNotEmpty) {
      buffer.writeln('\n---\n**Footnotes:**');
      for (final entry in footnotes.entries) {
        buffer.writeln('[${entry.key}] ${entry.value}');
      }
    }

    // Endnotes mirror footnotes (#1783): `word/endnotes.xml` must be
    // read and appended, otherwise endnote text is silently dropped.
    final endnotes = _extractDocxEndnotes(archive);
    if (endnotes.isNotEmpty) {
      buffer.writeln('\n---\n**Endnotes:**');
      for (final entry in endnotes.entries) {
        buffer.writeln('[${entry.key}] ${entry.value}');
      }
    }

    final graphics = _extractOoxmlGraphicTexts(
      archive,
      documentFile.name,
      document,
      <String>{},
    );
    for (final text in graphics) {
      buffer.writeln('\n$text');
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

  /// The single `mc:AlternateContent` branch worth reading: `mc:Choice`
  /// when present, else `mc:Fallback`. Both branches carry the same content
  /// in different markup (DrawingML vs VML), so reading both duplicates it.
  static XmlElement? _docxAlternateContentBranch(
    XmlElement alternateContent,
  ) {
    XmlElement? fallback;
    for (final child in alternateContent.childElements) {
      if (child.name.local == 'Choice') return child;
      if (child.name.local == 'Fallback') fallback = child;
    }
    return fallback;
  }

  /// True when [node] sits inside an `mc:AlternateContent` branch that
  /// [_docxAlternateContentBranch] would not select: the duplicate markup
  /// that text extraction never renders, so auxiliary scans (footnotes,
  /// images) must not count it either.
  static bool _isInUnselectedDocxBranch(XmlNode node) {
    for (XmlNode? current = node.parent;
        current != null;
        current = current.parent) {
      if (current is XmlElement && current.name.local == 'AlternateContent') {
        final branch = _docxAlternateContentBranch(current);
        XmlNode? top = node;
        while (top != null && top.parent != current) {
          top = top.parent;
        }
        if (!identical(top, branch)) return true;
      }
    }
    return false;
  }

  void _walkDocxBody(
    XmlElement parent,
    Archive archive,
    StringBuffer buffer,
    StringBuffer footnoteBuffer,
    List<SourceFigure> figures,
    Set<String> seenImagePaths,
  ) {
    for (final child in parent.childElements) {
      final localName = child.name.local;
      if (localName == 'p') {
        _extractDocxParagraph(
          archive,
          child,
          buffer,
          footnoteBuffer,
          figures,
          seenImagePaths,
        );
      } else if (localName == 'tbl') {
        // Table-cell paragraphs are rendered by _extractDocxTable only,
        // so they are not visited again here (no duplication). Images
        // inside cells are still collected as figures (#1100).
        buffer.writeln(
          _extractDocxTable(child, archive, figures, seenImagePaths),
        );
      } else if (_docxBodyWrappers.contains(localName)) {
        _walkDocxBody(
          child,
          archive,
          buffer,
          footnoteBuffer,
          figures,
          seenImagePaths,
        );
      } else if (localName == 'AlternateContent') {
        // A block-level mc:AlternateContent holds the same paragraphs in
        // its Choice and Fallback branches: walk only the selected one so
        // nothing is dropped (and nothing duplicated) (#1856).
        final branch = _docxAlternateContentBranch(child);
        if (branch != null) {
          _walkDocxBody(
            branch,
            archive,
            buffer,
            footnoteBuffer,
            figures,
            seenImagePaths,
          );
        }
      } else if (localName == 'altChunk') {
        _extractDocxAltChunk(child, archive, buffer);
      }
    }
  }

  /// Walks a DOCX paragraph in document order: `w:t` text verbatim,
  /// `w:tab` -> tab, `w:br`/`w:cr` -> newline, `w:noBreakHyphen` -> `-`.
  /// Tracked deletions (`w:del`/`w:delText`) and the source half of a
  /// tracked move (`w:moveFrom`) are skipped; insertions and `w:moveTo` are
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
        case 'moveFrom':
          // Deleted text, and the source half of a tracked move: `moveTo`
          // holds the same runs at the destination, so reading both would
          // duplicate the moved text (#1856).
          return;
        case 'AlternateContent':
          // Choice (DrawingML) and Fallback (VML) carry the same content:
          // read only the selected branch or it appears twice (#1856).
          final branch = _docxAlternateContentBranch(node);
          if (branch != null) writeNode(branch);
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

  /// Joins the non-empty text of [elements] with [separator] (a space by
  /// default).
  ///
  /// The paragraph text writers add no trailing separator of their own (the
  /// newline is added only by the paragraph-level writers), so writing
  /// several paragraphs back to back glued words together (#2332).
  static String _joinParagraphTexts(
    Iterable<XmlElement> elements,
    String Function(XmlElement) textOf, {
    String separator = ' ',
  }) {
    final parts = <String>[];
    for (final element in elements) {
      final text = textOf(element);
      if (text.trim().isEmpty) continue;
      parts.add(text);
    }
    return parts.join(separator);
  }

  /// Returns 1-6 when [paragraph] carries a Word `Heading N` style, else null.
  static int? _docxHeadingLevel(XmlElement paragraph) {
    final style = paragraph.findAllElements('w:pStyle').firstOrNull;
    final value = style?.getAttribute('w:val')?.trim() ?? '';
    if (value.isEmpty) return null;
    final match = RegExp(r'^heading\s*([1-6])$', caseSensitive: false)
        .firstMatch(value);
    return match == null ? null : int.parse(match.group(1)!);
  }

  void _extractDocxParagraph(
    Archive archive,
    XmlElement paragraph,
    StringBuffer buffer,
    StringBuffer footnoteBuffer,
    List<SourceFigure> figures,
    Set<String> seenImagePaths,
  ) {
    // mc:AlternateContent repeats footnote/endnote refs in both branches:
    // count only the selected branch, matching the text walk (#1856).
    final footnoteRefs = paragraph
        .findAllElements('w:footnoteReference')
        .where((ref) => !_isInUnselectedDocxBranch(ref))
        .toList();
    final endnoteRefs = paragraph
        .findAllElements('w:endnoteReference')
        .where((ref) => !_isInUnselectedDocxBranch(ref))
        .toList();

    // Preserve the document's heading structure (#2592): a Word
    // "Heading N" paragraph style becomes a Markdown heading instead of a
    // bare line the chunker would have to guess about.
    final headingLevel = _docxHeadingLevel(paragraph);
    if (headingLevel != null) {
      buffer.write('${'#' * headingLevel} ');
    }
    buffer.write(_docxParagraphText(paragraph));

    for (final ref in footnoteRefs) {
      final id = ref.getAttribute('w:id') ?? '?';
      buffer.write(' [$id]');
    }

    if (endnoteRefs.isNotEmpty) {
      for (final ref in endnoteRefs) {
        final id = ref.getAttribute('w:id') ?? '?';
        buffer.write(' [$id]');
      }
    }

    _collectDocxParagraphFigures(archive, paragraph, figures, seenImagePaths);

    buffer.writeln();
  }

  /// Whether [ancestor] is the nearest ancestor of [element] with local
  /// name [localName] (#1773). Used to keep rows/cells of a nested table
  /// from also being counted as rows/cells of the outer table (recursive
  /// `findAllElements` would otherwise match them at every level and
  /// emit nested text up to three times).
  static bool _nearestAncestorIs(
    XmlElement element,
    String localName,
    XmlElement ancestor,
  ) {
    for (final node in element.ancestorElements) {
      if (node.name.local == localName) {
        return identical(node, ancestor);
      }
    }
    return false;
  }

  /// Cell text for one DOCX cell (#1773): paragraphs in document order,
  /// with a nested `w:tbl` rendered exactly once via [_extractDocxTable]
  /// instead of also being picked up by the outer row/cell searches.
  String _docxCellText(
    XmlElement cell,
    Archive archive,
    List<SourceFigure> figures,
    Set<String> seenImagePaths,
  ) {
    final cellText = StringBuffer();
    var hasContent = false;

    void writeNode(XmlNode node) {
      if (node is! XmlElement) return;
      switch (node.name.local) {
        case 'tbl':
          final nested =
              _extractDocxTable(node, archive, figures, seenImagePaths);
          if (nested.trim().isNotEmpty) {
            // #2332: keep a word boundary between a nested table and the
            // paragraph text around it.
            if (hasContent) cellText.write(' ');
            cellText.write(nested);
            hasContent = true;
          }
        case 'p':
          final paraText = _docxParagraphText(node);
          if (paraText.trim().isNotEmpty) {
            // #2332: paragraph writers add no separator, so join cell
            // paragraphs explicitly instead of gluing FirstSecond.
            if (hasContent) cellText.write(' ');
            cellText.write(paraText);
            hasContent = true;
          }
          _collectDocxParagraphFigures(
            archive,
            node,
            figures,
            seenImagePaths,
          );
        default:
          for (final child in node.nodes) {
            writeNode(child);
          }
      }
    }

    for (final child in cell.nodes) {
      writeNode(child);
    }
    return cellText.toString();
  }

  /// Collects every `a:blip` image embedded in [paragraph] (body or
  /// table-cell paragraph) as a figure, skipping archive paths already
  /// collected in [seenImagePaths] (#1100).
  void _collectDocxParagraphFigures(
    Archive archive,
    XmlElement paragraph,
    List<SourceFigure> figures,
    Set<String> seenImagePaths,
  ) {
    for (final blip in paragraph.findAllElements('a:blip')) {
      // mc:AlternateContent repeats images in both branches: collect only
      // from the selected branch, matching the text walk (#1856).
      if (_isInUnselectedDocxBranch(blip)) continue;
      // Nothing more can be kept, so do not inflate more (#4026).
      if (figures.length >= maxFiguresPerSource) return;
      final rId = blip.getAttribute('r:embed') ?? '';
      if (rId.isEmpty) continue;
      final imagePath = _resolveDocxImagePath(archive, rId);
      if (imagePath.isEmpty) continue;
      if (!seenImagePaths.add(imagePath)) continue;
      addArchiveFigureWithinBudget(
        archive,
        imagePath,
        figures,
        caption: 'Figure (DOCX)',
      );
    }
  }

  /// Per-row ceiling on DOCX table padding columns (#3954). `w:gridSpan`
  /// is a file-supplied count used directly as a loop bound; a crafted
  /// document could otherwise demand billions of empty cells from a few
  /// bytes. Real tables stay far below this.
  static const int _maxDocxPaddingColumns = 1024;

  String _extractDocxTable(
    XmlElement table,
    Archive archive,
    List<SourceFigure> figures,
    Set<String> seenImagePaths,
  ) {
    final rows = <List<String>>[];
    for (final row in table.findAllElements('w:tr').where(
          (row) => _nearestAncestorIs(row, 'tbl', table),
        )) {
      final cells = <String>[];
      var paddingColumns = 0;
      var warnedSpan = false;
      for (final cell in row.findAllElements('w:tc').where(
            (cell) => _nearestAncestorIs(cell, 'tr', row),
          )) {
        cells.add(
          _docxCellText(cell, archive, figures, seenImagePaths),
        );
        final gridSpan = int.tryParse(
              cell.findAllElements('w:gridSpan').firstOrNull?.getAttribute('w:val') ??
                  '',
            ) ??
            1;
        // #3954: `w:gridSpan` is a file-supplied loop bound. Real tables
        // stay far below the budget; a crafted span is capped (logged
        // once per row) instead of allocating its empty cells.
        final wanted = gridSpan > 1 ? gridSpan - 1 : 0;
        if (wanted > 0) {
          final remaining = _maxDocxPaddingColumns - paddingColumns;
          final allowed = wanted <= remaining
              ? wanted
              : (remaining > 0 ? remaining : 0);
          if (allowed < wanted && !warnedSpan) {
            warnedSpan = true;
            _logger.w(
              'DOCX w:gridSpan="$gridSpan" exceeds the '
              '$_maxDocxPaddingColumns-column per-row padding budget; '
              'extra empty cells dropped',
            );
          }
          for (var i = 0; i < allowed; i++) {
            cells.add('');
          }
          paddingColumns += allowed;
        }
      }
      rows.add(cells);
    }
    return renderMarkdownTable(rows);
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

  /// Texts of the charts and SmartArt diagrams [part] shows, in document
  /// order (#2330). The part itself only names them by relationship id; their
  /// titles, labels and node texts live in parts of their own. Parts listed in
  /// [seenParts] are skipped, so a graphic shown twice is read once. A part
  /// that cannot be read loses only its own text.
  static List<String> _extractOoxmlGraphicTexts(
    Archive archive,
    String partPath,
    XmlDocument part,
    Set<String> seenParts,
  ) {
    final relationshipIds = <String>[
      for (final element in part.descendantElements)
        for (final attribute in element.attributes)
          if ((element.name.local == 'chart' && attribute.name.local == 'id') ||
              (element.name.local == 'relIds' && attribute.name.local == 'dm'))
            attribute.value,
    ];
    if (relationshipIds.isEmpty) return const [];

    final fileName = partPath.split('/').last;
    final directory =
        partPath.substring(0, partPath.length - fileName.length);
    final texts = <String>[];
    try {
      final relsFile = archive.findFile('${directory}_rels/$fileName.rels');
      if (relsFile == null) return const [];
      final targets = <String, String>{};
      for (final rel in XmlDocument.parse(utf8.decode(relsFile.content))
          .findAllElements('Relationship')) {
        final id = rel.getAttribute('Id');
        final target = rel.getAttribute('Target');
        final type = rel.getAttribute('Type') ?? '';
        if (id == null || target == null) continue;
        if (!type.endsWith('/chart') && !type.endsWith('/diagramData')) {
          continue;
        }
        targets[id] = _normalizeZipPath(
          target.startsWith('/') ? target : '$directory$target',
        );
      }
      for (final id in relationshipIds) {
        final target = targets[id];
        if (target == null || !seenParts.add(target)) continue;
        final file = archive.findFile(target);
        if (file == null) continue;
        try {
          final text = _ooxmlGraphicText(
            XmlDocument.parse(utf8.decode(file.content)),
          );
          if (text.isNotEmpty) texts.add(text);
        } catch (e) {
          _logger.w('Skipping unreadable chart or diagram part $target: $e');
        }
      }
    } catch (e) {
      _logger.w('Failed to read the graphics of ${redactPath(partPath)}: $e');
    }
    return texts;
  }

  /// One line per title, label or SmartArt node of a chart or diagram part.
  /// Series names and category labels are repeated for every series, so each
  /// text is kept once. The plotted numbers are left out: without their axis
  /// they are noise.
  static String _ooxmlGraphicText(XmlDocument part) {
    final lines = <String>{};
    for (final element in part.descendantElements) {
      final String text;
      if (element.name.local == 'p') {
        text = element.descendantElements
            .where((e) => e.name.local == 't' && e.childElements.isEmpty)
            .map((e) => e.innerText)
            .join();
      } else if (element.name.local == 'v' &&
          element.ancestorElements.any(
            (e) => e.name.local == 'tx' || e.name.local == 'cat',
          )) {
        text = element.innerText;
      } else {
        continue;
      }
      if (text.trim().isNotEmpty) lines.add(text.trim());
    }
    return lines.join('\n');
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
    return _extractDocxNotes(
      archive,
      'word/footnotes.xml',
      'w:footnote',
      'footnotes',
    );
  }

  Map<int, String> _extractDocxEndnotes(Archive archive) {
    return _extractDocxNotes(
      archive,
      'word/endnotes.xml',
      'w:endnote',
      'endnotes',
    );
  }

  /// Shared footnotes/endnotes reader (#1783): both parts store one
  /// element per note (`w:footnote` / `w:endnote`) keyed by `w:id` with
  /// `w:p` paragraphs, so endnotes are handled exactly like footnotes
  /// instead of being dropped.
  Map<int, String> _extractDocxNotes(
    Archive archive,
    String path,
    String elementName,
    String label,
  ) {
    final notes = <int, String>{};
    final notesFile = archive.files.firstWhere(
      (f) => f.name == path,
      orElse: () => ArchiveFile('', 0, 0),
    );
    if (notesFile.size == 0) return notes;

    try {
      final doc = XmlDocument.parse(utf8.decode(notesFile.content));
      for (final fn in doc.findAllElements(elementName)) {
        final idStr = fn.getAttribute('w:id');
        if (idStr == null) continue;
        final id = int.tryParse(idStr);
        if (id == null || id < 1) continue;

        // Multi-paragraph footnotes must keep their paragraph boundary
        // (#2332); a newline keeps each paragraph readable on its own line.
        final text = _joinParagraphTexts(
          fn.findAllElements('w:p'),
          _docxParagraphText,
          separator: '\n',
        );
        if (text.isEmpty) {
          final fallback = StringBuffer();
          for (final t in fn.findAllElements('w:t')) {
            fallback.write(t.innerText);
          }
          if (fallback.isNotEmpty) {
            notes[id] = fallback.toString();
          }
          continue;
        }
        notes[id] = text;
      }
    } catch (e) {
      _logger.w('Failed to extract DOCX $label: $e');
    }
    return notes;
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
    List<int>? readFileBytes(Archive archive, String path) {
      final file = archive.files.firstWhere(
        (f) => f.name == path,
        orElse: () => ArchiveFile('', 0, 0),
      );
      if (file.size == 0) return null;
      final content = file.content;
      return content is List<int> ? content : null;
    }

    try {
      final containerBytes = readFileBytes(archive, 'META-INF/container.xml');
      if (containerBytes == null) return ('', const []);
      final containerXml = _decodeEpubContent(
        containerBytes,
        path: 'META-INF/container.xml',
      );
      if (containerXml.isEmpty) return ('', const []);

      final container = XmlDocument.parse(containerXml);
      // Match by local name (#1772): a prefixed rootfile must not yield
      // an empty lookup.
      final rootfile = container
          .findAllElements('rootfile', namespace: '*')
          .firstOrNull;
      if (rootfile == null) return ('', const []);

      final opfPathRaw = rootfile.getAttribute('full-path') ?? '';
      if (opfPathRaw.isEmpty) return ('', const []);
      // The OPF path is a URI reference too; resolve it the same way so a
      // percent-encoded or `./`-prefixed full-path still matches its entry.
      final opfPath = _resolveEpubHref('', opfPathRaw);
      if (opfPath.isEmpty) return ('', const []);

      final opfBytes = readFileBytes(archive, opfPath);
      if (opfBytes == null) return ('', const []);
      final opfContent = _decodeEpubContent(opfBytes, path: opfPath);
      if (opfContent.isEmpty) return ('', const []);

      final opf = XmlDocument.parse(opfContent);
      final opfDir = opfPath.contains('/')
          ? opfPath.substring(0, opfPath.lastIndexOf('/') + 1)
          : '';

      // Match by local name (#1772): valid OPFs may prefix every element
      // (`<opf:package><opf:spine><opf:itemref .../>`); a qualified-name
      // search finds nothing and the EPUB falls back to raw ZIP bytes.
      final spineItemRefs = opf.findAllElements('itemref', namespace: '*')
          .map((e) => e.getAttribute('idref'))
          .whereType<String>()
          .toList();

      final manifestItems = <String, String>{};
      final manifestMediaTypes = <String, String>{};
      for (final item in opf.findAllElements('item', namespace: '*')) {
        final id = item.getAttribute('id');
        final href = item.getAttribute('href');
        if (id != null && href != null) {
          manifestItems[id] = href;
          manifestMediaTypes[id] = item.getAttribute('media-type') ?? '';
        }
      }

      // #2227: DRM/encrypted EPUBs list their ciphertext resources in
      // META-INF/encryption.xml. Decoding those bytes as (malformed) UTF-8
      // yields U+FFFD garbage that used to be persisted as a successful
      // extraction. Collect the encrypted entry paths and refuse any spine
      // item among them; obfuscated fonts and other non-spine resources are
      // ignored so a merely font-obfuscated EPUB still extracts.
      final encryptedPaths = <String>{};
      final encryptionXmlBytes =
          readFileBytes(archive, 'META-INF/encryption.xml');
      final encryptionXml = encryptionXmlBytes == null
          ? ''
          : _decodeEpubContent(
              encryptionXmlBytes,
              path: 'META-INF/encryption.xml',
            );
      if (encryptionXml.isNotEmpty) {
        try {
          final encryption = XmlDocument.parse(encryptionXml);
          for (final ref
              in encryption.findAllElements('CipherReference', namespace: '*')) {
            final uri = ref.getAttribute('URI');
            if (uri != null && uri.isNotEmpty) {
              encryptedPaths.add(_resolveEpubHref('', uri));
            }
          }
        } on XmlException catch (e) {
          _logger.w(
            'EPUB encryption.xml is unreadable; assuming no encryption',
            e,
          );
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
        // #822: one bad spine item must never discard the chapters already
        // accumulated. Each item is read, decoded and stripped in isolation;
        // a failing item is logged and skipped, and the buffer is always
        // returned with the partial success that precedes it.
        if (encryptedPaths.contains(fullPath)) {
          throw _EpubEncryptedException(fullPath);
        }
        try {
          final chapterBytes = readFileBytes(archive, fullPath);
          if (chapterBytes == null) {
            _logger.w(
              'EPUB spine item "$ref" (href "$href") resolved to '
              '"$fullPath" which is missing or empty in the archive; '
              'skipping it',
            );
            continue;
          }
          final content = _decodeEpubContent(chapterBytes, path: fullPath);
          if (content.isEmpty) {
            _logger.w(
              'EPUB spine item "$ref" (href "$href", resolved "$fullPath") '
              'is empty; skipping it',
            );
            continue;
          }
          // XHTML chapters usually carry an <html> root, but spine fragments
          // without one are still text content: strip markup with the DOM-based
          // stripper when markup is present (it decodes entities, drops
          // script/style and keeps block boundaries) and keep the raw text
          // otherwise instead of dropping it (#1906).
          // One HTML main-content selection for every HTML ingestion path
          // (#1855): EPUB chapters use the same stripper as .html sources.
          final stripped = content.contains('<')
              ? stripHtmlToText(content)
              : content.trim();
          if (stripped.isEmpty) {
            _logger.w(
              'EPUB spine item "$ref" (href "$href", resolved "$fullPath") '
              'contains no readable text; skipping it',
            );
            continue;
          }
          buffer.writeln(stripped);
        } catch (e, stackTrace) {
          _logger.w(
            'EPUB spine item "$ref" (href "$href", resolved "$fullPath") '
            'failed to extract; skipping it',
            e,
            stackTrace,
          );
        }
      }

      // Embedded figures (#954): walk OPF manifest items with an
      // `image/*` media type, spine order first where resolvable,
      // then remaining manifest images in manifest order. Deduped by
      // resolved archive path (and, via the budget helper, by content).
      final imageIdsByManifestOrder = manifestItems.keys
          .where(
            (id) =>
                (manifestMediaTypes[id] ?? '').normalized.startsWith('image/'),
          )
          .toList();
      final orderedImageIds = <String>[
        for (final ref in spineItemRefs)
          if (imageIdsByManifestOrder.contains(ref)) ref,
        for (final id in imageIdsByManifestOrder)
          if (!spineItemRefs.contains(id)) id,
      ];

      final figures = <SourceFigure>[];
      final seenImagePaths = <String>{};
      for (final id in orderedImageIds) {
        final href = manifestItems[id];
        if (href == null) continue;
        final resolvedPath = _resolveEpubHref(opfDir, href);
        if (resolvedPath.isEmpty || !seenImagePaths.add(resolvedPath)) {
          continue;
        }
        final figure = _readArchiveFigureSafely(
          archive,
          resolvedPath,
          caption: 'Figure (EPUB)',
          mimeType: manifestMediaTypes[id] ?? '',
          source: 'epub',
        );
        _addFigureWithinBudget(figures, figure);
      }

      return (buffer.toString().trim(), figures);
    } on _EpubEncryptedException {
      // #2227: encryption is an explicit failure, not a parse error to
      // swallow into an empty extraction.
      rethrow;
    } catch (e) {
      _logger.w('EPUB extraction failed: $e');
      return ('', const []);
    }
  }

  /// Decodes an EPUB part's bytes to text (#822). XML is UTF-8 by default,
  /// but a spine item may legally be UTF-16 (BOM-prefixed), and one malformed
  /// byte must never discard the whole book: a UTF-8 BOM is dropped, UTF-16
  /// LE/BE BOMs are decoded as UTF-16, and anything else is decoded as UTF-8,
  /// salvaging the readable remainder with U+FFFD when it is not valid UTF-8
  /// (the failure is logged rather than thrown).
  static String _decodeEpubContent(List<int> bytes, {required String path}) {
    if (bytes.isEmpty) return '';
    if (bytes.length >= 2) {
      if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
        return _decodeUtf16(bytes, littleEndian: true);
      }
      if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
        return _decodeUtf16(bytes, littleEndian: false);
      }
    }
    final data = bytes.length >= 3 &&
            bytes[0] == 0xEF &&
            bytes[1] == 0xBB &&
            bytes[2] == 0xBF
        ? bytes.sublist(3)
        : bytes;
    try {
      return utf8.decode(data);
    } on FormatException catch (e) {
      _logger.w(
        'EPUB part "$path" is not valid UTF-8 ($e); '
        'keeping it with replacement characters',
      );
      return utf8.decode(data, allowMalformed: true);
    }
  }

  /// Decodes UTF-16 code units after a BOM (#822). [String.fromCharCodes]
  /// accepts UTF-16 code units, so surrogate pairs survive.
  static String _decodeUtf16(List<int> bytes, {required bool littleEndian}) {
    final units = <int>[];
    for (var i = 2; i + 1 < bytes.length; i += 2) {
      units.add(
        littleEndian
            ? bytes[i] | (bytes[i + 1] << 8)
            : (bytes[i] << 8) | bytes[i + 1],
      );
    }
    return String.fromCharCodes(units);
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

  /// The XLSX format's column ceiling: XFD (16384 columns) is the last
  /// addressable column (#3954). References past it are malformed and are
  /// rejected before they can size a row allocation.
  static const int _xlsxMaxColumns = 16384;

  /// Converts the column letters of an XLSX cell reference (`A1`, `Z3`,
  /// `AA7`) to a 0-based column index (#2329).
  ///
  /// Returns `(null, false)` when the reference carries no leading column
  /// letters, and `(null, true)` when it names a column beyond the XLSX
  /// format maximum (#3954): the caller places the cell in sequence and
  /// logs the malformed reference once per row instead of sizing a row
  /// allocation from it.
  static (int?, bool) _xlsxColumnIndex(String? cellRef) {
    if (cellRef == null) return (null, false);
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
      if (column > _xlsxMaxColumns) return (null, true);
    }
    return (seenLetter ? column - 1 : null, false);
  }

  /// The number at the end of an OOXML part name
  /// (`ppt/slides/slide10.xml` → 10), or null when the name does
  /// not end with a number.
  static int? _trailingPartNumber(String name) {
    final match = RegExp(r'(\d+)(?=[^/]*$)').firstMatch(name);
    return match != null ? int.parse(match.group(1)!) : null;
  }

  Result<(String, List<SourceFigure>)> _extractXlsx(Archive archive) {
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
        // Isolate the shared-string table: when it is malformed the sheets
        // can still be extracted (only `t="s"` cells lose their text), so a
        // bad table must not discard the whole workbook (#4075).
        try {
          final ssDoc = XmlDocument.parse(sharedStringsXml);
          var index = 0;
          for (final si in ssDoc.findAllElements('si')) {
            // Join only base `t` runs (#1784): `<t>` inside `<rPh>`
            // (phonetic/furigana reading) or `<phoneticPr>` is not part of
            // the cell value, e.g.
            // `<si><t>漢字</t><rPh><t>かんじ</t></rPh></si>` must round-trip
            // as `漢字`, not `漢字かんじ`.
            final textParts = StringBuffer();
            void writeSharedStringNode(XmlNode node) {
              if (node is! XmlElement) return;
              final local = node.name.local;
              if (local == 'rPh' || local == 'phoneticPr') return;
              if (local == 't') {
                textParts.write(node.innerText);
                return;
              }
              for (final child in node.nodes) {
                writeSharedStringNode(child);
              }
            }

            for (final child in si.nodes) {
              writeSharedStringNode(child);
            }
            sharedStrings[index++] = textParts.toString();
          }
        } catch (e) {
          _logger.w('Skipping unreadable XLSX shared strings: $e');
        }
      }

      final buffer = StringBuffer();
      final sheetFiles = archive.files
          .where((f) => f.name.startsWith('xl/worksheets/sheet') && f.name.endsWith('.xml'))
          .toList()
        ..sort(_comparePartNames);

      // #2590: keep worksheet boundaries by emitting `## <sheet name>`
      // before each sheet's rows. Sheet names and their order live in
      // xl/workbook.xml, which references the worksheet parts through
      // xl/_rels/workbook.xml.rels. Without that metadata the worksheets
      // are still extracted in part-name order, just unnamed.
      final sheetsInWorkbookOrder = <(String?, ArchiveFile)>[];
      final workbookXml = readFile(archive, 'xl/workbook.xml');
      final workbookRelsXml = readFile(archive, 'xl/_rels/workbook.xml.rels');
      if (workbookXml.isNotEmpty && workbookRelsXml.isNotEmpty) {
        try {
          final targets = <String, String>{};
          for (final rel in XmlDocument.parse(
            workbookRelsXml,
          ).findAllElements('Relationship')) {
            final id = rel.getAttribute('Id');
            final target = rel.getAttribute('Target');
            if (id == null || target == null) continue;
            targets[id] = target.startsWith('/')
                ? target.substring(1)
                : 'xl/$target';
          }
          for (final sheet in XmlDocument.parse(
            workbookXml,
          ).findAllElements('sheet')) {
            final name = sheet.getAttribute('name');
            final rId = sheet.getAttribute('r:id');
            final part = rId != null ? targets[rId] : null;
            if (part == null) continue;
            final file = sheetFiles.firstWhere(
              (f) => f.name == part,
              orElse: () => ArchiveFile('', 0, 0),
            );
            if (file.size > 0) sheetsInWorkbookOrder.add((name, file));
          }
        } catch (e) {
          _logger.w('Failed to read XLSX sheet names: $e');
        }
      }
      final namedParts = sheetsInWorkbookOrder.map((s) => s.$2.name).toSet();
      for (final file in sheetFiles) {
        if (!namedParts.contains(file.name)) {
          sheetsInWorkbookOrder.add((null, file));
        }
      }

      var sheetCount = 0;
      var failedSheets = 0;
      for (final (sheetName, sheetFile) in sheetsInWorkbookOrder) {
        sheetCount++;
        XmlDocument sheet;
        // Decode and parse each sheet on its own: one malformed part must
        // only lose that sheet, not every other sheet in the workbook
        // (#4075).
        try {
          final sheetXml = utf8.decode(sheetFile.content);
          sheet = XmlDocument.parse(sheetXml);
        } catch (e) {
          failedSheets++;
          _logger.w(
            'Skipping unreadable XLSX sheet ${sheetName ?? sheetFile.name}: $e',
          );
          continue;
        }
        if (sheetName != null && sheetName.isNotEmpty) {
          buffer.writeln('## $sheetName');
        }

        for (final row in sheet.findAllElements('row')) {
          // #2329: place each value at its column index (parsed from the
          // cell reference, e.g. `C1`) and pad gaps with empty strings.
          // Skipping empty cells — or cells with no `<v>` at all — used to
          // shift later values left into the wrong headers. Cells without
          // a usable reference fall back to sequential position.
          final cellsByColumn = <int, String>{};
          var maxColumn = -1;
          var nextColumn = 0;
          var warnedOutOfRangeRef = false;
          for (final cell in row.findAllElements('c')) {
            final ref = cell.getAttribute('r');
            final (refColumn, refOutOfRange) = _xlsxColumnIndex(ref);
            if (refOutOfRange && !warnedOutOfRangeRef) {
              warnedOutOfRangeRef = true;
              _logger.w(
                'XLSX cell reference "$ref" is beyond the '
                '$_xlsxMaxColumns-column format limit; placing this cell in '
                'sequence',
              );
            }
            final column = refColumn ?? nextColumn;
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

      if (sheetCount > 0 && failedSheets == sheetCount) {
        return Result.failure(
          'No readable sheets could be extracted from this XLSX file.',
        );
      }
      return Result.success((buffer.toString().trim(), const []));
    } catch (e) {
      _logger.w('XLSX extraction failed: $e');
      return Result.failure('Failed to extract text from this XLSX file: $e');
    }
  }

  Result<(String, List<SourceFigure>)> _extractPptx(Archive archive) {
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
        _logger.w('Failed to extract PPTX speaker notes for '
            '${redactPath(slidePath)}', e, stackTrace);
      }
      return '';
    }

    // #2330: charts and diagrams already read, as several slides may show one.
    final seenGraphics = <String>{};
    List<String> extractGraphicTexts(String slidePath, String xmlContent) {
      try {
        return _extractOoxmlGraphicTexts(
          archive,
          slidePath,
          XmlDocument.parse(xmlContent),
          seenGraphics,
        );
      } catch (e, stackTrace) {
        _logger.w('Failed to extract slide graphics', e, stackTrace);
        return const [];
      }
    }

    final buffer = StringBuffer();
    final figures = <SourceFigure>[];
    final slideFiles = archive.files
        .where((f) => f.name.startsWith('ppt/slides/slide') && f.name.endsWith('.xml'))
        .toList()
      ..sort(_comparePartNames);
    // #4119: part names are creation order; iterate presentation order.
    final orderedSlideFiles = _orderPptxSlides(archive, slideFiles);

    var slideNumber = 0;
    var slideCount = 0;
    var failedSlides = 0;
    for (final slideFile in orderedSlideFiles) {
      slideNumber++;
      slideCount++;
      final String xmlContent;
      // Decode each slide on its own: one slide with malformed bytes must
      // only lose that slide, not every other slide's text and figures
      // (#4075).
      try {
        xmlContent = utf8.decode(slideFile.content);
      } catch (e) {
        failedSlides++;
        _logger.w('Skipping unreadable PPTX slide ${slideFile.name}: $e');
        continue;
      }
      final text = extractSlideText(xmlContent);
      if (text.isNotEmpty) {
        buffer.writeln(text);
      }

      extractGraphicTexts(slideFile.name, xmlContent).forEach(buffer.writeln);

      final notes = extractNotesText(slideFile.name);
      if (notes.isNotEmpty) {
        buffer.writeln(notes);
      }

      final slideImages = extractSlideImages(xmlContent);
      for (final rId in slideImages) {
        final imagePath = _resolvePptxImagePath(archive, slideFile.name, rId);
        if (imagePath.isNotEmpty) {
          final figure = _readArchiveFigureSafely(
            archive,
            imagePath,
            pageNumber: slideNumber,
            caption: 'Figure (PPTX slide $slideNumber)',
          );
          _addFigureWithinBudget(figures, figure);
        }
      }

      buffer.writeln('---');
    }

    if (slideCount > 0 && failedSlides == slideCount) {
      return Result.failure(
        'No readable slides could be extracted from this PPTX file.',
      );
    }
    return Result.success(
      (stripImagePlaceholders(buffer.toString().trim()), figures),
    );
  }

  /// Orders PPTX slide parts the way the deck presents them (#4119).
  ///
  /// PowerPoint keeps part names stable when slides are moved, so
  /// `ppt/slides/slideN.xml` order is creation order, not the order the
  /// student sees. The visible order lives in `ppt/presentation.xml`
  /// `<p:sldIdLst>`, whose `r:id` entries resolve through
  /// `ppt/_rels/presentation.xml.rels` to the slide parts (the XLSX path
  /// resolves workbook order the same way, :2590). Slides that metadata
  /// does not cover keep their part-name order after the resolved ones;
  /// missing or invalid metadata returns [slideFiles] unchanged.
  List<ArchiveFile> _orderPptxSlides(
    Archive archive,
    List<ArchiveFile> slideFiles,
  ) {
    if (slideFiles.length < 2) return slideFiles;
    final presentationFile = archive.files.firstWhere(
      (f) => f.name == 'ppt/presentation.xml',
      orElse: () => ArchiveFile('', 0, 0),
    );
    final relsFile = archive.files.firstWhere(
      (f) => f.name == 'ppt/_rels/presentation.xml.rels',
      orElse: () => ArchiveFile('', 0, 0),
    );
    if (presentationFile.size == 0 || relsFile.size == 0) return slideFiles;
    try {
      final targets = <String, String>{};
      for (final rel in XmlDocument.parse(
        utf8.decode(relsFile.content),
      ).findAllElements('Relationship')) {
        final id = rel.getAttribute('Id');
        final target = rel.getAttribute('Target');
        if (id == null || target == null) continue;
        targets[id] = target.startsWith('/')
            ? _normalizeZipPath(target)
            : _normalizeZipPath('ppt/$target');
      }
      final slidesByName = {for (final file in slideFiles) file.name: file};
      final ordered = <ArchiveFile>[];
      final seen = <String>{};
      // Match the `r:id` (not the numeric `id`) of each listed slide.
      for (final slideId in XmlDocument.parse(
        utf8.decode(presentationFile.content),
      ).findAllElements('sldId', namespace: '*')) {
        final rId = slideId.getAttribute('r:id');
        final part = rId != null ? targets[rId] : null;
        final file = part != null ? slidesByName[part] : null;
        if (file != null && seen.add(file.name)) ordered.add(file);
      }
      if (ordered.isEmpty) return slideFiles;
      for (final file in slideFiles) {
        if (seen.add(file.name)) ordered.add(file);
      }
      return ordered;
    } catch (e) {
      _logger.w('Failed to read PPTX presentation order: $e');
      return slideFiles;
    }
  }

  /// Resolves [rId] from the relationship part of the slide [slidePath]
  /// (`ppt/slides/slideN.xml` → `ppt/slides/_rels/slideN.xml.rels`).
  ///
  /// OOXML relationship ids are scoped to the part that references them:
  /// `rId` from a slide's `<a:blip r:embed>` must never be looked up in
  /// `presentation.xml.rels` (which only covers slides, masters, themes and
  /// props), or figures are lost and unrelated XML parts are stored as
  /// figure bytes (#1905). Targets are URI references resolved against the
  /// slide's directory (`../media/image1.png` → `ppt/media/image1.png`), and
  /// only targets that are actual image parts are returned.
  String _resolvePptxImagePath(Archive archive, String slidePath, String rId) {
    final separator = slidePath.lastIndexOf('/');
    final slideDir = separator >= 0 ? slidePath.substring(0, separator + 1) : '';
    final slideName =
        separator >= 0 ? slidePath.substring(separator + 1) : slidePath;
    final relsFile = archive.files.firstWhere(
      (f) => f.name == '${slideDir}_rels/$slideName.rels',
      orElse: () => ArchiveFile('', 0, 0),
    );
    if (relsFile.size == 0) return '';

    try {
      final rels = XmlDocument.parse(utf8.decode(relsFile.content));
      for (final rel in rels.findAllElements('Relationship')) {
        if (rel.getAttribute('Id') != rId) continue;
        final target = rel.getAttribute('Target') ?? '';
        if (target.isEmpty) continue;
        final resolved = target.startsWith('/')
            ? _normalizeZipPath(target)
            : _normalizeZipPath('$slideDir$target');
        if (resolved.isEmpty) return '';
        // A relationship may point at a theme, master or props part: only
        // real image parts may become figures, never arbitrary XML bytes.
        if (!_mimeTypeFromExtension(resolved).startsWith('image/')) {
          _logger.w(
            'PPTX slide "$slidePath" rId "$rId" targets non-image part '
            '"$resolved"; skipping it',
          );
          return '';
        }
        return resolved;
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
      // One expansion budget for the whole file: file-driven space runs
      // and repeated-cell copies stop expanding once it is spent, keeping
      // the extracted text memory-bounded regardless of the counts in the
      // file.
      final budget = _OdtExpansionBudget(maxCharsPerSource);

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
            final tableText = _extractOdtTable(child, budget);
            if (tableText.isNotEmpty) buffer.writeln(tableText);
          } else if (qualified == 'text:h') {
            _extractOdtHeading(archive, child, buffer, figures, budget);
          } else if (qualified == 'text:p') {
            // Defensive: a paragraph reached here outside a table (tables
            // are terminal above) is body content; one inside a table cell
            // would only be collected for figures.
            if (_isInsideOdtTableCell(child)) {
              _collectOdtParagraphFigures(archive, child, figures);
            } else {
              _extractOdtParagraph(archive, child, buffer, figures, budget);
            }
          } else {
            walkOdtBody(child);
          }
        }
      }

      walkOdtBody(root);

      var text = stripImagePlaceholders(buffer.toString().trim());
      if (budget.clamped) {
        _logger.w(
          'ODT repeated-element expansion clamped to the $maxCharsPerSource '
          'character budget; content after the limit is dropped',
        );
        // The marker pushes the already budget-filling text over the
        // per-source ceiling so the standard truncation path attaches its
        // truncation note; it is itself cut off by that truncation. When
        // the expansion was trimmed away (e.g. a space-only run) the
        // marker remains as the visible explanation instead.
        text = '$text\n[truncated: ODT repeated content exceeded the '
            'size limit]';
      }
      return (text, figures);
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
  /// `text:line-break` map to space/tab/newline. `text:s` runs are drawn
  /// from [budget] so a huge `text:c` count cannot allocate unbounded
  /// whitespace; plain text nodes are already materialised by the XML
  /// parser and are written verbatim.
  static String _odtParagraphText(XmlElement paragraph, _OdtExpansionBudget budget) {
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
            final allowed = budget.take(count > 0 ? count : 1);
            if (allowed > 0) buffer.write(' ' * allowed);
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
    _OdtExpansionBudget budget,
  ) {
    buffer.write(_odtParagraphText(paragraph, budget));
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
    _OdtExpansionBudget budget,
  ) {
    final text = _odtParagraphText(heading, budget).trim();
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
        final figure = _readArchiveFigureSafely(
          archive,
          resolved,
          caption: 'Figure (ODT)',
        );
        _addFigureWithinBudget(figures, figure);
      }
    }
  }

  /// Cell text for one ODT cell (#1773): paragraphs in document order,
  /// with a nested `table:table` rendered exactly once via
  /// [_extractOdtTable] instead of also being picked up by the outer
  /// row/cell searches.
  String _odtCellText(XmlElement cell, _OdtExpansionBudget budget) {
    final cellText = StringBuffer();
    var hasContent = false;

    void writeNode(XmlNode node) {
      if (node is! XmlElement) return;
      switch (node.name.local) {
        case 'table':
          final nested = _extractOdtTable(node, budget);
          if (nested.trim().isNotEmpty) {
            // #2332: word boundary around a nested table, as in DOCX cells.
            if (hasContent) cellText.write(' ');
            cellText.write(nested);
            hasContent = true;
          }
        case 'p':
          final paraText = _odtParagraphText(node, budget);
          if (paraText.trim().isNotEmpty) {
            // #2332: join cell paragraphs instead of gluing AlphaBeta.
            if (hasContent) cellText.write(' ');
            cellText.write(paraText);
            hasContent = true;
          }
        default:
          for (final child in node.nodes) {
            writeNode(child);
          }
      }
    }

    for (final child in cell.nodes) {
      writeNode(child);
    }
    return cellText.toString();
  }

  String _extractOdtTable(XmlElement table, _OdtExpansionBudget budget) {
    // Rows are kept compact as (text, copies) pairs: expanding the repeats
    // into one list entry per copy up front would allocate exactly the
    // unbounded memory the budget exists to prevent. Each copy is charged
    // its rendered width (text plus a ' | ' separator) against [budget];
    // empty cells still cost their separator, so a huge repeat of empty
    // padding cells is bounded too. Total copies across the table are
    // therefore bounded by the budget, which also bounds [maxCols] and
    // the separator line built from it.
    final rows = <List<({String text, int copies})>>[];
    var maxCols = 0;
    for (final row in table.findAllElements('table:table-row').where(
          (row) => _nearestAncestorIs(row, 'table', table),
        )) {
      final cells = <({String text, int copies})>[];
      var cols = 0;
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
          final copies = budget.takeCopies(repeat > 0 ? repeat : 0, 3);
          if (copies > 0) {
            cells.add((text: '', copies: copies));
            cols += copies;
          }
          continue;
        }
        final text = _odtCellText(cell, budget);
        final copies = budget.takeCopies(
          repeat > 0 ? repeat : 0,
          text.length + 3,
        );
        if (copies > 0) {
          cells.add((text: text, copies: copies));
          cols += copies;
        }
      }
      if (cols > maxCols) maxCols = cols;
      rows.add(cells);
    }

    if (rows.isEmpty) return '';

    List<String> expand(List<({String text, int copies})> row) {
      final expanded = <String>[];
      for (final cell in row) {
        for (var i = 0; i < cell.copies; i++) {
          expanded.add(cell.text);
        }
      }
      return expanded;
    }

    final buffer = StringBuffer();
    buffer.writeln('| ${expand(rows[0]).join(' | ')} |');
    buffer.writeln('|${List.filled(maxCols, '---').join('|')}|');

    for (var i = 1; i < rows.length; i++) {
      final expanded = expand(rows[i]);
      // Padding charges the same budget, so one wide row cannot multiply
      // into unbounded padding on every following row.
      final padCopies =
          budget.takeCopies(maxCols - expanded.length, 3);
      for (var j = 0; j < padCopies; j++) {
        expanded.add('');
      }
      buffer.writeln('| ${expanded.join(' | ')} |');
    }

    return buffer.toString();
  }

  /// Windows-1252 differs from latin-1 only in 0x80–0x9F; RTF files written
  /// on Windows declare `\ansicpg1252` and store punctuation there.
  static const Map<int, String> _cp1252Chars = {
    0x80: '\u20AC',
    0x82: '\u201A',
    0x83: '\u0192',
    0x84: '\u201E',
    0x85: '\u2026',
    0x86: '\u2020',
    0x87: '\u2021',
    0x88: '\u02C6',
    0x89: '\u2030',
    0x8A: '\u0160',
    0x8B: '\u2039',
    0x8C: '\u0152',
    0x8E: '\u017D',
    0x91: '\u2018',
    0x92: '\u2019',
    0x93: '\u201C',
    0x94: '\u201D',
    0x95: '\u2022',
    0x96: '\u2013',
    0x97: '\u2014',
    0x98: '\u02DC',
    0x99: '\u2122',
    0x9A: '\u0161',
    0x9B: '\u203A',
    0x9C: '\u0153',
    0x9E: '\u017E',
    0x9F: '\u0178',
  };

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

  Future<Result<(String, List<SourceFigure>)>> _extractIwork(
      Archive archive, String type) async {
    String readFile(String path) {
      final file = archive.files.firstWhere(
        (f) => f.name == path,
        orElse: () => ArchiveFile('', 0, 0),
      );
      if (file.size == 0) return '';
      return utf8.decode(file.content);
    }

    Uint8List? readBytes(String path) {
      final file = archive.files.firstWhere(
        (f) => f.name == path,
        orElse: () => ArchiveFile('', 0, 0),
      );
      if (file.size == 0) return null;
      final content = file.content;
      if (content is! List<int>) return null;
      final bytes = Uint8List.fromList(content);
      return bytes.isEmpty ? null : bytes;
    }

    try {
      final indexXml = readFile('index.xml');
      if (indexXml.isNotEmpty) {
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
        if (result.isNotEmpty) {
          return Result.success((result, const <SourceFigure>[]));
        }

        final allText = document.toXmlString();
        final textOnly = allText.replaceAll(RegExp(r'<[^>]+>'), ' ');
        final cleaned = textOnly
            .split(RegExp(r'\s+'))
            .where((w) => w.length > 2)
            .join(' ');
        return Result.success((cleaned, const <SourceFigure>[]));
      }

      // Modern iWork packages (2013+) carry no index.xml: the body is binary
      // IWA protobuf. The QuickLook preview, however, is a real PDF holding
      // the visible text, so reuse the PDF extractor on it (#3357).
      final previewPdf = readBytes('QuickLook/Preview.pdf');
      if (previewPdf != null) {
        final pdfResult = await _pdfExtractor.extractFromBytes(previewPdf);
        final previewText = pdfResult.fold((data) => data.text, (_) => '');
        if (previewText.trim().isNotEmpty) {
          _logger.w(
            'Read $type text from the QuickLook preview PDF '
            '(modern iWork package has no index.xml)',
          );
          return Result.success((previewText, const <SourceFigure>[]));
        }
        return Result.failure(
          'This $type file is a modern iWork package and its '
          'QuickLook preview PDF has no readable text. Export the '
          'document as a PDF and upload that instead.',
        );
      }

      return Result.failure(
        'This $type file is a modern iWork package, which cannot be '
        'read directly. Only legacy iWork packages are supported - '
        'export the document as a PDF and upload that instead.',
      );
    } catch (e) {
      _logger.w('$type extraction failed: $e');
      return Result.success(('', const <SourceFigure>[]));
    }
  }

  void dispose() {
    _ocrExtractor.dispose();
    _transcriptionExtractor.dispose();
    // The transcription pipeline is injected and owned by
    // transcriptionPipelineProvider, which registers its own onDispose.
    // Disposing it here would close the shared http client and leave the
    // provider handing the same dead instance to the replacement extractor
    // on the next rebuild (#2537).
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

  /// Current ANSI code page (`\ansicpgN`); 1252 is RTF's common default.
  int _codePage = 1252;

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

  /// Consumes one `\'hh` hex escape. The byte is interpreted through the
  /// document's ANSI code page (Windows-1252 by default, which differs from
  /// latin-1 only in 0x80-0x9F); control bytes are dropped instead of being
  /// leaked into the extracted text.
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
    final mapped =
        _codePage == 1252 ? DocumentExtractor._cp1252Chars[code] : null;
    if (mapped != null) {
      _output.write(mapped);
      return;
    }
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
      case 'ansicpg':
        _codePage = param ?? 1252;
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
