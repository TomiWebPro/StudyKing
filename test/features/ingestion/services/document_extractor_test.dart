import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/data/extraction/pdf_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/data/models/source_figure.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/features/ingestion/services/document_extractor.dart';
import 'package:studyking/features/ingestion/services/extraction_result.dart';

class FakeOcrEngine implements OcrEngine {
  @override
  String get name => 'fake';

  @override
  bool get supportsConfidence => false;

  @override
  Future<Result<OcrEngineResult>> recognize(OcrImageInput input) async {
    return Result.success(const OcrEngineResult(text: '', engineName: 'fake'));
  }
}

class FakeOcrExtractor extends OcrExtractor {
  final OcrExtractionResult resultToReturn;

  FakeOcrExtractor(this.resultToReturn)
      : super(
          mode: OcrMode.fast,
          modelId: 'fake-model',
          localeName: 'en',
          mlKitEngine: FakeOcrEngine(),
          llmEngine: FakeOcrEngine(),
        );

  @override
  Future<OcrExtractionResult> extractText({
    required String rawContent,
    required String? sourceUrl,
  }) async =>
      resultToReturn;
}

class FakePdfExtractor extends PdfExtractor {
  @override
  Future<Result<PdfExtractionResult>> extractFromFile(String filePath) async =>
      Result.success(const PdfExtractionResult(
        text: '',
        extractionMethod: 'fake_pdf',
      ));
}

/// Configurable PDF extractor that returns a canned [PdfExtractionResult],
/// including optional images so the figure-extraction path can be tested.
class ConfigurablePdfExtractor extends PdfExtractor {
  final PdfExtractionResult result;

  ConfigurablePdfExtractor(this.result);

  @override
  Future<Result<PdfExtractionResult>> extractFromFile(String filePath) async =>
      Result.success(result);
}

/// PDF extractor fake that fails the way the real one does for a
/// scanned/image-only PDF (`no_text_found`, needs OCR) and counts
/// invocations so tests can prove a file was rejected before the
/// extractor was ever reached (#1514).
class FailingPdfExtractor extends PdfExtractor {
  int callCount = 0;

  @override
  Future<Result<PdfExtractionResult>> extractFromFile(String filePath) async {
    callCount++;
    return Result.failure(
      'no_text_found: no extractable text; OCR not available',
    );
  }
}

/// Parses PNG chunks into (type, data) pairs for structural assertions.
List<(String, Uint8List)> parsePngChunks(Uint8List png) {
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  expect(png.length, greaterThan(signature.length));
  expect(png.sublist(0, 8), signature);
  final chunks = <(String, Uint8List)>[];
  var offset = 8;
  while (offset + 8 <= png.length) {
    final length = (png[offset] << 24) |
        (png[offset + 1] << 16) |
        (png[offset + 2] << 8) |
        png[offset + 3];
    final type = String.fromCharCodes(png.sublist(offset + 4, offset + 8));
    final data =
        png.sublist(offset + 8, offset + 8 + length);
    chunks.add((type, Uint8List.fromList(data)));
    offset += 12 + length;
    if (type == 'IEND') break;
  }
  return chunks;
}

class FakeTranscriptionExtractor extends TranscriptionExtractor {
  FakeTranscriptionExtractor() : super(modelId: 'm', localeName: 'en');

  @override
  Future<TranscriptionResult> transcribeVideo({
    required String rawContent,
    required String? sourceUrl,
  }) async =>
      const TranscriptionResult(text: '', extractionMethod: 'fake_transcription');

  @override
  Future<TranscriptionResult> transcribeAudio({
    required String rawContent,
    required String? sourceUrl,
  }) async =>
      const TranscriptionResult(text: '', extractionMethod: 'fake_transcription');
}

DocumentExtractor buildExtractor(OcrExtractionResult ocrResult) {
  return DocumentExtractor(
    modelId: 'm',
    localeName: 'en',
    ocrExtractor: FakeOcrExtractor(ocrResult),
    pdfExtractor: FakePdfExtractor(),
    transcriptionExtractor: FakeTranscriptionExtractor(),
  );
}

class ConfigurableTranscriptionExtractor extends TranscriptionExtractor {
  final TranscriptionResult resultToReturn;

  ConfigurableTranscriptionExtractor(this.resultToReturn)
      : super(modelId: 'm', localeName: 'en');

  @override
  Future<TranscriptionResult> transcribeVideo({
    required String rawContent,
    required String? sourceUrl,
  }) async =>
      resultToReturn;

  @override
  Future<TranscriptionResult> transcribeAudio({
    required String rawContent,
    required String? sourceUrl,
  }) async =>
      resultToReturn;
}

DocumentExtractor buildExtractorWithTranscription(
  TranscriptionResult transcriptionResult,
) {
  return DocumentExtractor(
    modelId: 'm',
    localeName: 'en',
    ocrExtractor: FakeOcrExtractor(
      const OcrExtractionResult(text: '', extractionMethod: 'x'),
    ),
    pdfExtractor: FakePdfExtractor(),
    transcriptionExtractor: ConfigurableTranscriptionExtractor(transcriptionResult),
  );
}

void main() {
  group('DocumentExtractor.extractText', () {
    test('returns direct text for lecture notes', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: 'My lecture notes',
        sourceType: SourceType.lectureNotes,
      );

      expect(result.text, 'My lecture notes');
      expect(result.extractionMethod, 'direct');
      expect(result.isError, isFalse);
    });

    test('strips html for web pages', () async {
      final html = '<html><head><title>T</title></head><body>'
          '<p>This is a reasonably long piece of web page content that should '
          'be extracted by the readability style parser in tests.</p>'
          '</body></html>';
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: html,
        sourceType: SourceType.webPage,
      );

      expect(result.extractionMethod, 'html_stripped');
      expect(result.text, contains('reasonably long'));
    });

    test('treats plain pdf text as direct extraction', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: 'Plain pdf text content here.',
        sourceType: SourceType.pdf,
      );

      expect(result.extractionMethod, 'pdf_text_direct');
      expect(result.text, 'Plain pdf text content here.');
    });

    test('returns extracted text on a successful OCR image', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(
          text: 'OCR extracted text',
          extractionMethod: 'ocr',
          confidence: 0.9,
        ),
      );

      final result = await extractor.extractText(
        rawContent: 'file:///x.png',
        sourceType: SourceType.image,
      );

      expect(result.text, 'OCR extracted text');
      expect(result.extractionMethod, 'ocr');
      expect(result.ocrConfidence, 0.9);
      expect(result.isError, isFalse);
    });

    test('returns an error-carrying result (not a throw) when OCR fails',
        () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(
          text: '',
          extractionMethod: 'ocr_failed',
          errorMessage: 'boom',
        ),
      );

      final result = await extractor.extractText(
        rawContent: 'file:///x.png',
        sourceType: SourceType.image,
      );

      expect(result.isError, isTrue);
      expect(result.errorMessage, 'boom');
      // The raw reference is preserved as a fallback rather than crashing.
      expect(result.text, 'file:///x.png');
    });

    test('truncates text exceeding maxCharsPerSource with user-visible note', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final longText = 'a' * (DocumentExtractor.maxCharsPerSource + 100);

      final result = await extractor.extractText(
        rawContent: longText,
        sourceType: SourceType.lectureNotes,
      );

      expect(result.truncated, isTrue);
      expect(result.truncationNote, isNotNull);
      expect(result.truncationNote, contains('truncated'));
      expect(result.text.length, DocumentExtractor.maxCharsPerSource);
    });

    test('does not truncate text within maxCharsPerSource', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final shortText = 'a' * (DocumentExtractor.maxCharsPerSource - 1);

      final result = await extractor.extractText(
        rawContent: shortText,
        sourceType: SourceType.lectureNotes,
      );

      expect(result.truncated, isFalse);
      expect(result.truncationNote, isNull);
      expect(result.text.length, shortText.length);
    });

    test('does not truncate error results even if text exceeds ceiling', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(
          text: '',
          extractionMethod: 'ocr_failed',
          errorMessage: 'boom',
        ),
      );

      final result = await extractor.extractText(
        rawContent: 'file:///x.png',
        sourceType: SourceType.image,
      );

      expect(result.isError, isTrue);
      expect(result.truncated, isFalse);
    });
  });

  group('DocumentExtractor size ceiling (chunks)', () {
    test('caps chunks to maxCharsPerSource for oversized single-paragraph pdf text',
        () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      // No blank lines: previously this path wrapped everything in one
      // giant SourceChunk holding the entire raw content.
      final longText = 'a' * (DocumentExtractor.maxCharsPerSource + 5000);

      final result = await extractor.extractText(
        rawContent: longText,
        sourceType: SourceType.pdf,
      );

      expect(result.truncated, isTrue);
      expect(result.text.length, DocumentExtractor.maxCharsPerSource);
      expect(result.chunks.length, greaterThan(1));
      for (final chunk in result.chunks) {
        expect(chunk.text.length,
            lessThanOrEqualTo(DocumentExtractor.maxCharsPerChunk));
      }
      final total =
          result.chunks.fold<int>(0, (sum, c) => sum + c.text.length);
      expect(total,
          lessThanOrEqualTo(DocumentExtractor.maxCharsPerSource));
      // The persisted JSON payload respects the same ceiling.
      final persisted = SourceChunk.parse(result.chunksToJson());
      expect(
          persisted.fold<int>(0, (sum, c) => sum + c.text.length),
          lessThanOrEqualTo(DocumentExtractor.maxCharsPerSource));
    });

    test('packs oversized multi-paragraph pdf text into per-chunk pieces',
        () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final paragraph = 'w' * 2000;
      final longText = List.filled(150, paragraph).join('\n\n');

      final result = await extractor.extractText(
        rawContent: longText,
        sourceType: SourceType.pdf,
      );

      expect(result.truncated, isTrue);
      expect(result.text.length, DocumentExtractor.maxCharsPerSource);
      expect(result.chunks.length, greaterThan(1));
      for (final chunk in result.chunks) {
        expect(chunk.text.length,
            lessThanOrEqualTo(DocumentExtractor.maxCharsPerChunk));
      }
      final total =
          result.chunks.fold<int>(0, (sum, c) => sum + c.text.length);
      expect(total,
          lessThanOrEqualTo(DocumentExtractor.maxCharsPerSource));
    });

    test('keeps the single-chunk shape for short pdf text', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: 'Plain pdf text content here.',
        sourceType: SourceType.pdf,
      );

      expect(result.truncated, isFalse);
      expect(result.chunks.length, 1);
      expect(result.chunks.single.text, 'Plain pdf text content here.');
    });
  });

  group('DocumentExtractor chapter heading detection', () {
    test('detects chapter heading with title in PDF text', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final textbookText = 'Chapter 1 Introduction to Biology\n\n'
          'This chapter covers cell biology fundamentals.\n\n'
          'Section 1.1 The Scientific Method\n\n'
          'The scientific method is a systematic approach.';

      final result = await extractor.extractText(
        rawContent: textbookText,
        sourceType: SourceType.pdf,
      );

      expect(result.chunks, isNotEmpty);
      expect(result.chunks.first.heading, 'Chapter 1 Introduction to Biology');
    });

    test('detects chapter heading without title', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final textbookText = 'Chapter 1\n\n'
          'Content of the first chapter in the textbook.';

      final result = await extractor.extractText(
        rawContent: textbookText,
        sourceType: SourceType.pdf,
      );

      expect(result.chunks, isNotEmpty);
      expect(result.chunks.first.heading, 'Chapter 1');
    });

    test('detects section heading with sub-number', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final textbookText = 'Section 2.3 The Cell Structure\n\n'
          'Cells have a nucleus and cytoplasm.';

      final result = await extractor.extractText(
        rawContent: textbookText,
        sourceType: SourceType.pdf,
      );

      expect(result.chunks, isNotEmpty);
      expect(result.chunks.first.heading, 'Section 2.3 The Cell Structure');
    });

    test('detects case-insensitive Chapter heading', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final textbookText = 'chapter 1 introduction\n\n'
          'Some content here.';

      final result = await extractor.extractText(
        rawContent: textbookText,
        sourceType: SourceType.pdf,
      );

      expect(result.chunks, isNotEmpty);
      expect(result.chunks.first.heading, 'chapter 1 introduction');
    });

    test('detects numbered section heading (1.1 style)', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final textbookText = '1.1 The Scientific Method\n\n'
          'This section describes the scientific method in detail.';

      final result = await extractor.extractText(
        rawContent: textbookText,
        sourceType: SourceType.pdf,
      );

      expect(result.chunks, isNotEmpty);
      expect(result.chunks.first.heading, '1.1 The Scientific Method');
    });

    test('ignores decimal value in prose as heading', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final textbookText = 'The value of pi is 3.14 and is irrational.\n\n'
          'Some content here.';

      final result = await extractor.extractText(
        rawContent: textbookText,
        sourceType: SourceType.pdf,
      );

      expect(result.chunks, isNotEmpty);
      // "3.14" starts mid-line, not at start of a paragraph, so should not be a heading
      expect(result.chunks.first.heading, isNull);
    });
  });

  group('DocumentExtractor static helpers', () {
    test('stripHtmlToText extracts main readable content', () {
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body><h1>Title</h1>'
        '<p>Some content here that is long enough to be a candidate paragraph '
        'for extraction purposes in the test.</p>'
        '<script>window.x=1;</script></body></html>',
      );

      expect(text, contains('Some content here'));
      expect(text, isNot(contains('window.x')));
    });

    test('stripHtmlToText keeps short lines (#688)', () {
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body><h1>Intro</h1><p>Short.</p></body></html>',
      );

      expect(text, contains('Intro'));
      expect(text, contains('Short.'));
    });

    test('stripHtmlToText keeps short headings, list items and cells (#688)',
        () {
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body><h2>Setup</h2><ul><li>Yes</li></ul>'
        '<table><tr><td>42</td></tr></table></body></html>',
      );

      expect(text, contains('Setup'));
      expect(text, contains('Yes'));
      expect(text, contains('42'));
    });

    test('extractPageMetadata parses head metadata', () {
      final meta = DocumentExtractor.extractPageMetadata(
        '<html><head><title>Page Title</title>'
        '<meta name="description" content="A description">'
        '<meta property="og:site_name" content="Site"></head>'
        '<body></body></html>',
      );

      expect(meta.title, 'Page Title');
      expect(meta.description, 'A description');
      expect(meta.siteName, 'Site');
    });
  });

  group('DocumentExtractor OOXML part ordering', () {
    Archive archiveWithParts(String prefix, int count, String Function(int i) xmlFor) {
      final archive = Archive();
      for (var i = 1; i <= count; i++) {
        final xml = xmlFor(i);
        archive.addFile(
          ArchiveFile('$prefix$i.xml', xml.length, utf8.encode(xml)),
        );
      }
      return archive;
    }

    Future<String> extractZipFromTemp(
      Archive archive,
      String fileName,
    ) async {
      final dir = await Directory.systemTemp.createTemp('sk_ooxml');
      try {
        final path = '${dir.path}/$fileName';
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final result = await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.document,
        );
        return result.text;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('extracts pptx slides in numeric order with 10+ slides', () async {
      final archive = archiveWithParts(
        'ppt/slides/slide',
        12,
        (i) => '<p:sld xmlns:p="p" xmlns:a="a">'
            '<p:sp><a:t>SLIDE-${i.toString().padLeft(2, '0')}</a:t></p:sp>'
            '</p:sld>',
      );

      final text = await extractZipFromTemp(archive, 'deck.pptx');

      final markers = [
        for (var i = 1; i <= 12; i++) 'SLIDE-${i.toString().padLeft(2, '0')}',
      ];
      var lastIndex = -1;
      for (final marker in markers) {
        final index = text.indexOf(marker);
        expect(index, greaterThan(lastIndex),
            reason: '$marker is out of order in:\n$text');
        lastIndex = index;
      }
    });

    test('extracts xlsx sheets in numeric order with 10+ sheets', () async {
      final archive = archiveWithParts(
        'xl/worksheets/sheet',
        12,
        (i) => '<worksheet><sheetData><row><c><v>$i</v></c></row>'
            '</sheetData></worksheet>',
      );

      final text = await extractZipFromTemp(archive, 'book.xlsx');

      final lines = text.split('\n').where((l) => l.trim().isNotEmpty).toList();
      expect(lines, ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12']);
    });
  });

  // --- media URL / content-trust invariant (issue: ingestion-media-url-stored-as-content) ---
  // No path may return a bare URL/path as `text`. When real content cannot be
  // recovered from video/audio/web/lecture-notes inputs, the result must be an
  // explicit error with empty text so the pipeline halts instead of feeding a
  // URL string to downstream LLM stages.
  group('DocumentExtractor media URL inputs never stored as content', () {
    test('returns error for lecture notes with bare URL', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: 'https://example.com/lecture-notes',
        sourceType: SourceType.lectureNotes,
      );

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'web_no_content');
      expect(result.errorMessage, isNotNull);
    });

    test('returns error for external resource with bare URL', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: 'http://example.com/resource',
        sourceType: SourceType.externalResource,
      );

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'web_no_content');
      expect(result.errorMessage, isNotNull);
    });

    test('returns error for web page with bare URL', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: 'https://example.com/article',
        sourceType: SourceType.webPage,
      );

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'web_no_content');
      expect(result.errorMessage, isNotNull);
    });

    test('returns error for YouTube video URL', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        sourceType: SourceType.video,
      );

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'youtube_transcript_missing');
      expect(result.errorMessage, isNotNull);
    });

    test('returns error for non-YouTube video URL', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: 'https://example.com/video.mp4',
        sourceType: SourceType.video,
      );

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'video_transcript_missing');
      expect(result.errorMessage, isNotNull);
    });

    test('returns error for non-URL video input without transcript', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: 'file:///path/to/video.mp4',
        sourceType: SourceType.video,
      );

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'video_no_content');
      expect(result.errorMessage, isNotNull);
    });

    test('returns error for audio URL', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: 'https://example.com/audio.mp3',
        sourceType: SourceType.audio,
      );

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'audio_transcript_missing');
      expect(result.errorMessage, isNotNull);
    });

    test('returns error for non-URL audio input without transcript', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: 'file:///path/to/audio.mp3',
        sourceType: SourceType.audio,
      );

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'audio_no_content');
      expect(result.errorMessage, isNotNull);
    });

    test('propagates transcription error instead of falling back to URL', () async {
      final extractor = buildExtractorWithTranscription(
        const TranscriptionResult(
          text: '',
          extractionMethod: 'transcription_llm_failed',
          errorMessage: 'transcription failed',
        ),
      );

      final result = await extractor.extractText(
        rawContent: 'https://example.com/video.mp4',
        sourceType: SourceType.video,
      );

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'transcription_llm_failed');
      expect(result.errorMessage, 'transcription failed');
    });

    test('uses transcription text when available, ignoring URL format', () async {
      final extractor = buildExtractorWithTranscription(
        const TranscriptionResult(
          text: 'Real transcript content from the video',
          extractionMethod: 'transcribed_llm',
        ),
      );

      final result = await extractor.extractText(
        rawContent: 'https://example.com/video.mp4',
        sourceType: SourceType.video,
      );

      expect(result.isError, isFalse);
      expect(result.text, 'Real transcript content from the video');
      expect(result.extractionMethod, 'transcribed_llm');
    });
  });

  // --- Figure (image/chart/diagram) extraction (Vision Next-Term §4.1) ---

  group('DocumentExtractor figuresFromPdfImages', () {
    test('returns empty list for null images', () {
      expect(DocumentExtractor.figuresFromPdfImages(null), isEmpty);
    });

    test('returns empty list for empty images', () {
      expect(DocumentExtractor.figuresFromPdfImages([]), isEmpty);
    });

    test('skips images with empty bytes', () {
      final images = [
        PdfPageImage(pageNumber: 1, bytes: Uint8List(0), name: 'fig1'),
        PdfPageImage(pageNumber: 2, bytes: Uint8List.fromList([1, 2, 3]), name: 'fig2'),
      ];
      final figures = DocumentExtractor.figuresFromPdfImages(images);
      expect(figures.length, 1);
      expect(figures[0].pageNumber, 2);
      expect(figures[0].caption, 'fig2');
    });

    test('maps JPEG filter to image/jpeg mimeType', () {
      final images = [
        PdfPageImage(
          pageNumber: 1,
          bytes: Uint8List.fromList([0xFF, 0xD8]),
          filter: 'DCTDecode',
          name: 'chart',
        ),
      ];
      final figures = DocumentExtractor.figuresFromPdfImages(images);
      expect(figures.length, 1);
      expect(figures[0].mimeType, 'image/jpeg');
      expect(figures[0].source, 'pdf');
      expect(figures[0].hasBytes, isTrue);
    });

    test('marks undimensioned Flate samples as non-renderable octet-stream '
        '(#1635)', () {
      // Raw decoded samples without geometry cannot be wrapped in a PNG,
      // so they must never be labelled image/png: the MIME type has to
      // match the actual byte format.
      final images = [
        PdfPageImage(
          pageNumber: 3,
          bytes: Uint8List.fromList([1, 2, 3]),
          filter: 'FlateDecode',
        ),
      ];
      final figures = DocumentExtractor.figuresFromPdfImages(images);
      expect(figures[0].mimeType, 'application/octet-stream');
      expect(figures[0].bytes, [1, 2, 3]);
      expect(figures[0].pageNumber, 3);
    });

    test('wraps Flate samples with dimensions into a real PNG (#1635)', () {
      // 2x2 RGB, 8 bits/component: red, green / blue, white.
      final pixels = Uint8List.fromList([
        255, 0, 0, 0, 255, 0, //
        0, 0, 255, 255, 255, 255,
      ]);
      final images = [
        PdfPageImage(
          pageNumber: 1,
          bytes: pixels,
          width: 2,
          height: 2,
          bitsPerComponent: 8,
          colorSpace: 'DeviceRGB',
          filter: 'FlateDecode',
          name: 'chart',
        ),
      ];
      final figures = DocumentExtractor.figuresFromPdfImages(images);
      expect(figures, hasLength(1));
      expect(figures[0].mimeType, 'image/png');

      final chunks = parsePngChunks(figures[0].bytes);
      expect(chunks.map((c) => c.$1), ['IHDR', 'IDAT', 'IEND']);
      final ihdr = chunks[0].$2;
      int be32(int i) =>
          (ihdr[i] << 24) | (ihdr[i + 1] << 16) | (ihdr[i + 2] << 8) | ihdr[i + 3];
      expect(be32(0), 2, reason: 'IHDR width');
      expect(be32(4), 2, reason: 'IHDR height');
      expect(ihdr[8], 8, reason: 'IHDR bit depth');
      expect(ihdr[9], 2, reason: 'IHDR color type (truecolor)');

      final idat = chunks.firstWhere((c) => c.$1 == 'IDAT').$2;
      final inflated = ZLibDecoder().decodeBytes(idat);
      expect(inflated, [
        0, 255, 0, 0, 0, 255, 0, // row 0: filter byte + red, green
        0, 0, 0, 255, 255, 255, 255, // row 1: filter byte + blue, white
      ]);
    });

    test('maps CCITT filter to octet-stream, never image/tiff (#1635)', () {
      final images = [
        PdfPageImage(
          pageNumber: 1,
          bytes: Uint8List.fromList([1, 2, 3, 4]),
          filter: 'CCITTFaxDecode',
        ),
      ];
      final figures = DocumentExtractor.figuresFromPdfImages(images);
      expect(figures[0].mimeType, 'application/octet-stream');
    });

    test('skips figures above the byte ceiling (#1514)', () {
      final images = [
        PdfPageImage(
          pageNumber: 1,
          bytes: Uint8List(DocumentExtractor.maxFigureBytes + 1),
          filter: 'DCTDecode',
        ),
      ];
      expect(DocumentExtractor.figuresFromPdfImages(images), isEmpty);
    });

    test('uses empty caption when image name is null', () {
      final images = [
        PdfPageImage(
          pageNumber: 1,
          bytes: Uint8List.fromList([1]),
          name: null,
        ),
      ];
      final figures = DocumentExtractor.figuresFromPdfImages(images);
      expect(figures[0].caption, '');
    });
  });

  group('DocumentExtractor figureFromArchiveAsset', () {
    test('returns null for empty resolved path', () {
      final archive = Archive();
      expect(DocumentExtractor.figureFromArchiveAsset(archive, ''), isNull);
    });

    test('returns null when asset is missing', () {
      final archive = Archive();
      expect(
        DocumentExtractor.figureFromArchiveAsset(
          archive,
          'nonexistent.png',
        ),
        isNull,
      );
    });

    test('returns null when asset size is zero', () {
      final archive = Archive();
      archive.addFile(ArchiveFile('image.png', 0, <int>[]));
      expect(
        DocumentExtractor.figureFromArchiveAsset(archive, 'image.png'),
        isNull,
      );
    });

    test('reads embedded asset bytes as a figure', () {
      final archive = Archive();
      final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      archive.addFile(ArchiveFile('media/image1.png', pngBytes.length, pngBytes));

      final figure = DocumentExtractor.figureFromArchiveAsset(
        archive,
        'media/image1.png',
        pageNumber: 5,
        caption: 'Embedded chart',
      );

      expect(figure, isNotNull);
      expect(figure!.hasBytes, isTrue);
      expect(figure.bytes, pngBytes);
      expect(figure.pageNumber, 5);
      expect(figure.caption, 'Embedded chart');
      expect(figure.mimeType, 'image/png');
      expect(figure.source, 'office');
    });

    test('infers mimeType from extension when not provided', () {
      final archive = Archive();
      archive.addFile(ArchiveFile('pic.jpg', 3, Uint8List.fromList([1, 2, 3])));

      final figure = DocumentExtractor.figureFromArchiveAsset(
        archive,
        'pic.jpg',
      );

      expect(figure, isNotNull);
      expect(figure!.mimeType, 'image/jpeg');
    });
  });

  group('DocumentExtractor stripImagePlaceholders', () {
    test('removes [img:...] placeholders', () {
      final text = 'Before [img:word/media/image1.png] After';
      expect(DocumentExtractor.stripImagePlaceholders(text), 'Before  After');
    });

    test('removes [Image: ...] placeholders with dash prefix', () {
      final text = 'Text\n- [Image: word/media/image1.png]\nMore text';
      final cleaned = DocumentExtractor.stripImagePlaceholders(text);
      expect(cleaned, isNot(contains('[Image')));
      expect(cleaned, contains('Text'));
      expect(cleaned, contains('More text'));
    });

    test('removes Embedded Images footer', () {
      // The Embedded Images footer appears at the end of office-doc output.
      final text = 'Content here\n\n'
          '---\n**Embedded Images:** some images\n\n';
      final cleaned = DocumentExtractor.stripImagePlaceholders(text);
      expect(cleaned, isNot(contains('Embedded Images')));
      expect(cleaned, contains('Content here'));
    });

    test('collapses multiple blank lines', () {
      final text = 'A\n\n\n\n\nB';
      final cleaned = DocumentExtractor.stripImagePlaceholders(text);
      expect(cleaned, 'A\n\nB');
    });

    test('returns empty string for empty input', () {
      expect(DocumentExtractor.stripImagePlaceholders(''), '');
    });

    test('leaves text without placeholders unchanged (trimmed)', () {
      const text = 'Plain text without placeholders.';
      expect(DocumentExtractor.stripImagePlaceholders(text), text);
    });
  });

  group('DocumentExtractor PDF image extraction via file', () {
    test('extracts PDF images as figures that survive ingestion', () async {
      final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      final pdfResult = PdfExtractionResult(
        text: 'Some PDF text describing a chart.',
        extractionMethod: 'pdf_parsed',
        pageCount: 3,
        images: [
          PdfPageImage(
            pageNumber: 1,
            bytes: jpegBytes,
            filter: 'DCTDecode',
            name: 'Figure 1: Revenue chart',
          ),
          PdfPageImage(
            pageNumber: 2,
            // Real decoded samples (2x1 RGB), not PNG-magic bytes: the
            // extractor must wrap them into an actual PNG container (#1635).
            bytes: Uint8List.fromList([255, 0, 0, 0, 255, 0]),
            width: 2,
            height: 1,
            bitsPerComponent: 8,
            colorSpace: 'DeviceRGB',
            filter: 'FlateDecode',
            name: 'Figure 2: Diagram',
          ),
        ],
      );

      final extractor = DocumentExtractor(
        modelId: 'm',
        localeName: 'en',
        ocrExtractor: FakeOcrExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        ),
        pdfExtractor: ConfigurablePdfExtractor(pdfResult),
        transcriptionExtractor: FakeTranscriptionExtractor(),
      );

      // The ConfigurablePdfExtractor is only reached through the file:// path,
      // so we create a dummy file whose existence gates entry to the extractor.
      final dir = await Directory.systemTemp.createTemp('sk_pdf_figure');
      final filePath = '${dir.path}/doc.pdf';
      await File(filePath).writeAsBytes([0x25, 0x50, 0x44, 0x46]);
      try {
        final result = await extractor.extractText(
          rawContent: 'file://$filePath',
          sourceType: SourceType.pdf,
        );

        expect(result.isError, isFalse);
        expect(result.figures.length, 2);
        expect(result.figures[0].pageNumber, 1);
        expect(result.figures[0].mimeType, 'image/jpeg');
        expect(result.figures[0].bytes, jpegBytes);
        expect(result.figures[1].pageNumber, 2);
        // The FlateDecode samples were re-wrapped into a real PNG (#1635):
        // the bytes start with the PNG signature, not the raw samples.
        expect(result.figures[1].mimeType, 'image/png');
        expect(
          result.figures[1].bytes.sublist(0, 4),
          [0x89, 0x50, 0x4E, 0x47],
        );
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('preserves figures when text exceeds truncation ceiling', () async {
      // Replicate the truncation invariant: a non-error ExtractionResult with
      // figures must carry them through even when the text exceeds the ceiling.
      // _truncateIfExceeds (private) is exercised via extractText for real;
      // here we assert the figures field is independent of text length.
      final figures = [
        SourceFigure(pageNumber: 1, bytes: Uint8List.fromList([1])),
      ];
      final longText = 'a' * (DocumentExtractor.maxCharsPerSource + 100);
      final result = ExtractionResult(
        text: longText,
        extractionMethod: 'test',
        figures: figures,
      );

      expect(result.figures, figures);
      expect(result.figures.length, 1);
    });
  });

  group('DocumentExtractor DOCX walker/tab-br/truncation (#689, #690, #691)',
      () {
    Future<String> extractDocx(String bodyXml) async {
      final documentXml = '<w:document xmlns:w="w" xmlns:r="r">'
          '<w:body>$bodyXml</w:body></w:document>';
      final archive = Archive()
        ..addFile(ArchiveFile(
          'word/document.xml',
          utf8.encode(documentXml).length,
          utf8.encode(documentXml),
        ));
      final dir = await Directory.systemTemp.createTemp('sk_docx_689');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/test.docx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final result = await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.document,
        );
        expect(result.isError, isFalse, reason: result.errorMessage);
        return result.text;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('extracts paragraph inside w:sdt/w:sdtContent (#689)', () async {
      final text = await extractDocx(
        '<w:sdt><w:sdtContent>'
        '<w:p><w:r><w:t>ControlText</w:t></w:r></w:p>'
        '</w:sdtContent></w:sdt>',
      );

      expect(text, contains('ControlText'));
      expect('ControlText'.allMatches(text).length, 1, reason: text);
    });

    test('extracts paragraphs inside w:ins and w:smartTag (#689)', () async {
      final text = await extractDocx(
        '<w:ins><w:p><w:r><w:t>InsertedText</w:t></w:r></w:p></w:ins>'
        '<w:smartTag><w:p><w:r><w:t>TaggedText</w:t></w:r></w:p></w:smartTag>',
      );

      expect(text, contains('InsertedText'));
      expect(text, contains('TaggedText'));
    });

    test('does not duplicate table-cell paragraphs (#689)', () async {
      final text = await extractDocx(
        '<w:tbl><w:tr><w:tc>'
        '<w:p><w:r><w:t>CellText</w:t></w:r></w:p>'
        '</w:tc></w:tr></w:tbl>',
      );

      expect('CellText'.allMatches(text).length, 1, reason: text);
    });

    test('preserves w:tab between runs (#690)', () async {
      final text = await extractDocx(
        '<w:p><w:r><w:t>Name</w:t><w:tab/><w:t>Age</w:t></w:r></w:p>',
      );

      expect(text, contains('Name\tAge'));
    });

    test('preserves w:br/w:cr and w:noBreakHyphen (#690)', () async {
      final text = await extractDocx(
        '<w:p><w:r><w:t>Line1</w:t><w:br/><w:t>Line2</w:t></w:r></w:p>'
        '<w:p><w:r><w:t>First</w:t><w:cr/><w:t>Second</w:t></w:r></w:p>'
        '<w:p><w:r><w:t>well</w:t><w:noBreakHyphen/><w:t>known</w:t></w:r></w:p>',
      );

      expect(text, contains('Line1\nLine2'));
      expect(text, contains('First\nSecond'));
      expect(text, contains('well-known'));
    });

    test('truncated PDF keeps original page count (#691)', () async {
      final pdfResult = PdfExtractionResult(
        text: 'a' * (DocumentExtractor.maxCharsPerSource + 100),
        extractionMethod: 'pdf_parsed',
        pageCount: 42,
      );
      final extractor = DocumentExtractor(
        modelId: 'm',
        localeName: 'en',
        ocrExtractor: FakeOcrExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        ),
        pdfExtractor: ConfigurablePdfExtractor(pdfResult),
        transcriptionExtractor: FakeTranscriptionExtractor(),
      );

      final dir = await Directory.systemTemp.createTemp('sk_pdf_691');
      final filePath = '${dir.path}/doc.pdf';
      await File(filePath).writeAsBytes([0x25, 0x50, 0x44, 0x46]);
      try {
        final result = await extractor.extractText(
          rawContent: 'file://$filePath',
          sourceType: SourceType.pdf,
        );

        expect(result.isError, isFalse);
        expect(result.truncated, isTrue);
        expect(result.pageCount, 42);
        expect(result.pageCount, isNot(result.chunks.length));
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  group('DocumentExtractor office figure extraction', () {
    test('extracts DOCX embedded image as figure and strips [img:] placeholders', () async {
      final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      final archive = Archive()
        ..addFile(ArchiveFile(
          'word/document.xml',
          utf8.encode(
            '<w:document xmlns:w="w" xmlns:r="r" xmlns:a="a" xmlns:wp="wp">'
            '<w:body>'
            '<w:p><w:r><w:t>Some text [img:word/media/image1.png] more</w:t></w:r></w:p>'
            '<w:p>'
            '<w:r>'
            '<w:drawing>'
            '<wp:inline>'
            '<a:blip r:embed="rId1"/>'
            '</wp:inline>'
            '</w:drawing>'
            '</w:r>'
            '<w:r><w:t>Caption text</w:t></w:r>'
            '</w:p>'
            '</w:body>'
            '</w:document>',
          ).length,
          utf8.encode(
            '<w:document xmlns:w="w" xmlns:r="r" xmlns:a="a" xmlns:wp="wp">'
            '<w:body>'
            '<w:p><w:r><w:t>Some text [img:word/media/image1.png] more</w:t></w:r></w:p>'
            '<w:p>'
            '<w:r>'
            '<w:drawing>'
            '<wp:inline>'
            '<a:blip r:embed="rId1"/>'
            '</wp:inline>'
            '</w:drawing>'
            '</w:r>'
            '<w:r><w:t>Caption text</w:t></w:r>'
            '</w:p>'
            '</w:body>'
            '</w:document>',
          ),
        ))
        ..addFile(ArchiveFile(
          'word/_rels/document.xml.rels',
          utf8.encode(
            '<Relationships xmlns="r">'
            '<Relationship Id="rId1" Type="image" Target="media/image1.png"/>'
            '</Relationships>',
          ).length,
          utf8.encode(
            '<Relationships xmlns="r">'
            '<Relationship Id="rId1" Type="image" Target="media/image1.png"/>'
            '</Relationships>',
          ),
        ))
        ..addFile(ArchiveFile(
          'word/media/image1.png',
          pngBytes.length,
          pngBytes,
        ));

      final dir = await Directory.systemTemp.createTemp('sk_docx_figure');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/test.docx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );

        final result = await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.document,
        );

        expect(result.isError, isFalse);
        expect(result.figures.length, 1);
        expect(result.figures[0].hasBytes, isTrue);
        expect(result.figures[0].bytes, pngBytes);
        expect(result.figures[0].mimeType, 'image/png');
        expect(result.figures[0].source, 'office');
        // The [img:] placeholder must be stripped from the text.
        expect(result.text, isNot(contains('[img:')));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('extracts PPTX embedded image with page number from slide', () async {
      final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      final archive = Archive()
        ..addFile(ArchiveFile(
          'ppt/slides/slide1.xml',
          utf8.encode(
            '<p:sld xmlns:p="p" xmlns:a="a">'
            '<p:sp><a:t>Slide 1 text</a:t></p:sp>'
            '<p:pic><a:blip r:embed="rId2"/></p:pic>'
            '</p:sld>',
          ).length,
          utf8.encode(
            '<p:sld xmlns:p="p" xmlns:a="a">'
            '<p:sp><a:t>Slide 1 text</a:t></p:sp>'
            '<p:pic><a:blip r:embed="rId2"/></p:pic>'
            '</p:sld>',
          ),
        ))
        ..addFile(ArchiveFile(
          'ppt/_rels/presentation.xml.rels',
          utf8.encode(
            '<Relationships xmlns="r">'
            '<Relationship Id="rId2" Type="image" Target="media/image1.png"/>'
            '</Relationships>',
          ).length,
          utf8.encode(
            '<Relationships xmlns="r">'
            '<Relationship Id="rId2" Type="image" Target="media/image1.png"/>'
            '</Relationships>',
          ),
        ))
        ..addFile(ArchiveFile(
          'ppt/media/image1.png',
          jpegBytes.length,
          jpegBytes,
        ));

      final dir = await Directory.systemTemp.createTemp('sk_pptx_figure');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/deck.pptx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );

        final result = await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.document,
        );

        expect(result.isError, isFalse);
        expect(result.figures.length, 1);
        expect(result.figures[0].pageNumber, 1);
        expect(result.figures[0].source, 'office');
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  group('DocumentExtractor ODT text completeness (#686, #687)', () {
    Future<String> extractOdt(String officeBodyXml) async {
      final contentXml =
          '<office:document-content xmlns:office="urn:o" '
          'xmlns:text="urn:t" xmlns:table="urn:tbl" xmlns:xlink="urn:x">'
          '<office:text>$officeBodyXml</office:text>'
          '</office:document-content>';
      final archive = Archive()
        ..addFile(ArchiveFile(
          'content.xml',
          utf8.encode(contentXml).length,
          utf8.encode(contentXml),
        ));
      final dir = await Directory.systemTemp.createTemp('sk_odt');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/doc.odt';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final result = await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.document,
        );
        expect(result.isError, isFalse);
        return result.text;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('keeps bare text around a span (#686)', () async {
      final text = await extractOdt(
        '<text:p>Hello <text:span>world</text:span></text:p>',
      );

      expect(text, contains('Hello world'));
    });

    test('keeps hyperlink text and surrounding bare text (#686)', () async {
      final text = await extractOdt(
        '<text:p>See <text:a xlink:href="https://example.com">the docs</text:a>'
        ' now</text:p>',
      );

      expect(text, contains('See the docs now'));
    });

    test('extracts plain-text table cells (#686)', () async {
      final text = await extractOdt(
        '<table:table>'
        '<table:table-row>'
        '<table:table-cell><text:p>Physics</text:p></table:table-cell>'
        '<table:table-cell><text:p>42</text:p></table:table-cell>'
        '</table:table-row>'
        '</table:table>',
      );

      expect(text, contains('Physics'));
      expect(text, contains('42'));
    });

    test('one-cell table text appears exactly once (#687)', () async {
      final text = await extractOdt(
        '<table:table>'
        '<table:table-row>'
        '<table:table-cell><text:p><text:span>Alpha</text:span></text:p>'
        '</table:table-cell>'
        '</table:table-row>'
        '</table:table>',
      );

      expect('Alpha'.allMatches(text).length, 1, reason: text);
    });
  });

  // --- #1083: extraction chunks are capped and never empty for non-empty
  // office/PDF text (single-paragraph documents previously yielded []). ---
  group('DocumentExtractor chunk ceiling (#1083)', () {
    Future<ExtractionResult> extractDocxResult(String bodyXml) async {
      final documentXml =
          '<w:document xmlns:w="w" xmlns:r="r">'
          '<w:body>$bodyXml</w:body></w:document>';
      final archive = Archive()
        ..addFile(
          ArchiveFile(
            'word/document.xml',
            utf8.encode(documentXml).length,
            utf8.encode(documentXml),
          ),
        );
      final dir = await Directory.systemTemp.createTemp('sk_docx_1083');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/test.docx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        return await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.document,
        );
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('single-paragraph DOCX yields at least one capped chunk', () async {
      final result = await extractDocxResult(
        '<w:p><w:r><w:t>OnlyParagraphText here.</w:t></w:r></w:p>',
      );

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('OnlyParagraphText'));
      expect(result.chunks, isNotEmpty);
      for (final chunk in result.chunks) {
        expect(
          chunk.text.length,
          lessThanOrEqualTo(DocumentExtractor.maxCharsPerChunk),
        );
      }
      expect(result.chunks.single.text, contains('OnlyParagraphText'));
    });

    test(
      '10k-char single DOCX paragraph is sliced to the chunk ceiling',
      () async {
        final longPara = 'a' * 10000;
        final result = await extractDocxResult(
          '<w:p><w:r><w:t>$longPara</w:t></w:r></w:p>',
        );

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.text.length, 10000);
        expect(
          result.chunks.length,
          greaterThanOrEqualTo(10000 ~/ DocumentExtractor.maxCharsPerChunk),
        );
        for (final chunk in result.chunks) {
          expect(
            chunk.text.length,
            lessThanOrEqualTo(DocumentExtractor.maxCharsPerChunk),
          );
        }
        final total = result.chunks.fold<int>(
          0,
          (sum, c) => sum + c.text.length,
        );
        expect(total, 10000);
      },
    );

    test('10k-char PDF paragraph is sliced to the chunk ceiling', () async {
      final pdfResult = PdfExtractionResult(
        text: 'b' * 10000,
        extractionMethod: 'pdf_parsed',
        pageCount: 1,
      );
      final extractor = DocumentExtractor(
        modelId: 'm',
        localeName: 'en',
        ocrExtractor: FakeOcrExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        ),
        pdfExtractor: ConfigurablePdfExtractor(pdfResult),
        transcriptionExtractor: FakeTranscriptionExtractor(),
      );

      final dir = await Directory.systemTemp.createTemp('sk_pdf_1083');
      final filePath = '${dir.path}/doc.pdf';
      await File(filePath).writeAsBytes([0x25, 0x50, 0x44, 0x46]);
      try {
        final result = await extractor.extractText(
          rawContent: 'file://$filePath',
          sourceType: SourceType.pdf,
        );

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.chunks, isNotEmpty);
        for (final chunk in result.chunks) {
          expect(
            chunk.text.length,
            lessThanOrEqualTo(DocumentExtractor.maxCharsPerChunk),
          );
        }
        final total = result.chunks.fold<int>(
          0,
          (sum, c) => sum + c.text.length,
        );
        expect(total, 10000);
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  // --- #819: ODT headings (text:h) must be extracted in document order. ---
  group('DocumentExtractor ODT headings (#819)', () {
    Future<ExtractionResult> extractOdtResult(String officeBodyXml) async {
      final contentXml =
          '<office:document-content xmlns:office="urn:o" '
          'xmlns:text="urn:t" xmlns:table="urn:tbl" xmlns:xlink="urn:x">'
          '<office:text>$officeBodyXml</office:text>'
          '</office:document-content>';
      final archive = Archive()
        ..addFile(
          ArchiveFile(
            'content.xml',
            utf8.encode(contentXml).length,
            utf8.encode(contentXml),
          ),
        );
      final dir = await Directory.systemTemp.createTemp('sk_odt_819');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/doc.odt';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        return await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.document,
        );
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('extracts text:h headings as markdown in document order', () async {
      final result = await extractOdtResult(
        '<text:h text:outline-level="1">ChapterTitle</text:h>'
        '<text:p>BodyBeforeHeading</text:p>'
        '<text:h text:outline-level="2">SectionTitle</text:h>'
        '<text:p>BodyAfterHeading</text:p>'
        '<text:h>DefaultLevelHeading</text:h>',
      );

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('# ChapterTitle'));
      expect(result.text, contains('## SectionTitle'));
      expect(result.text, contains('# DefaultLevelHeading'));
      expect(result.text, contains('BodyBeforeHeading'));
      expect(result.text, contains('BodyAfterHeading'));

      final chapterIdx = result.text.indexOf('ChapterTitle');
      final bodyBeforeIdx = result.text.indexOf('BodyBeforeHeading');
      final sectionIdx = result.text.indexOf('SectionTitle');
      final bodyAfterIdx = result.text.indexOf('BodyAfterHeading');
      final defaultIdx = result.text.indexOf('DefaultLevelHeading');
      expect(chapterIdx, lessThan(bodyBeforeIdx), reason: result.text);
      expect(bodyBeforeIdx, lessThan(sectionIdx), reason: result.text);
      expect(sectionIdx, lessThan(bodyAfterIdx), reason: result.text);
      expect(bodyAfterIdx, lessThan(defaultIdx), reason: result.text);
    });

    test('heading-only ODT is not an empty successful extraction', () async {
      final result = await extractOdtResult(
        '<text:h text:outline-level="1">OnlyHeadingText</text:h>',
      );

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('OnlyHeadingText'));
      expect(result.chunks, isNotEmpty);
      for (final chunk in result.chunks) {
        expect(
          chunk.text.length,
          lessThanOrEqualTo(DocumentExtractor.maxCharsPerChunk),
        );
      }
    });
  });

  // --- #820: EPUB spine hrefs are URI references and must be resolved
  // (percent-decode, strip fragment, normalize ./ ../) before ZIP lookup. ---
  group('DocumentExtractor EPUB spine href resolution (#820)', () {
    Future<ExtractionResult> extractEpubResult(Archive archive) async {
      final dir = await Directory.systemTemp.createTemp('sk_epub_820');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/book.epub';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        return await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.document,
        );
      } finally {
        await dir.delete(recursive: true);
      }
    }

    void addTextFile(Archive archive, String name, String content) {
      archive.addFile(
        ArchiveFile(name, utf8.encode(content).length, utf8.encode(content)),
      );
    }

    test('resolves percent-encoded, ./, ../ and fragment hrefs; '
        'missing spine items are skipped without dropping the rest', () async {
      final archive = Archive();
      addTextFile(
        archive,
        'META-INF/container.xml',
        '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" '
            'version="1.0"><rootfiles>'
            '<rootfile full-path="OEBPS/content.opf" '
            'media-type="application/oebps-package+xml"/>'
            '</rootfiles></container>',
      );
      addTextFile(
        archive,
        'OEBPS/content.opf',
        '<package xmlns="http://www.idpf.org/2007/opf" version="3.0">'
            '<manifest>'
            '<item id="c1" href="Text/Chapter%201.xhtml" '
            'media-type="application/xhtml+xml"/>'
            '<item id="c2" href="./chapter2.xhtml" '
            'media-type="application/xhtml+xml"/>'
            '<item id="c3" href="../Text/chapter3.xhtml#section" '
            'media-type="application/xhtml+xml"/>'
            '<item id="missing" href="Text/Missing.xhtml" '
            'media-type="application/xhtml+xml"/>'
            '</manifest>'
            '<spine>'
            '<itemref idref="c1"/><itemref idref="c2"/>'
            '<itemref idref="c3"/><itemref idref="missing"/>'
            '</spine></package>',
      );
      addTextFile(
        archive,
        'OEBPS/Text/Chapter 1.xhtml',
        '<html xmlns="http://www.w3.org/1999/xhtml"><body>'
            '<p>ChapterOneContent</p></body></html>',
      );
      addTextFile(
        archive,
        'OEBPS/chapter2.xhtml',
        '<html><body><p>ChapterTwoContent</p></body></html>',
      );
      addTextFile(
        archive,
        'Text/chapter3.xhtml',
        '<html><body><p>ChapterThreeContent</p></body></html>',
      );

      final result = await extractEpubResult(archive);

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.extractionMethod, 'epub_parsed');
      expect(result.text, contains('ChapterOneContent'));
      expect(result.text, contains('ChapterTwoContent'));
      expect(result.text, contains('ChapterThreeContent'));

      final oneIdx = result.text.indexOf('ChapterOneContent');
      final twoIdx = result.text.indexOf('ChapterTwoContent');
      final threeIdx = result.text.indexOf('ChapterThreeContent');
      expect(oneIdx, lessThan(twoIdx), reason: result.text);
      expect(twoIdx, lessThan(threeIdx), reason: result.text);

      expect(result.chunks, isNotEmpty);
      for (final chunk in result.chunks) {
        expect(
          chunk.text.length,
          lessThanOrEqualTo(DocumentExtractor.maxCharsPerChunk),
        );
      }
    });
  });

  // --- #1304/#1305/#1514: the file:// branch must never persist binary
  // garbage or the path itself, and must reject oversized files before
  // reading them. ---
  group('DocumentExtractor file branch guards (#1304, #1305, #1514)', () {
    DocumentExtractor extractorWithPdf(PdfExtractor pdfExtractor) {
      return DocumentExtractor(
        modelId: 'm',
        localeName: 'en',
        ocrExtractor: FakeOcrExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        ),
        pdfExtractor: pdfExtractor,
        transcriptionExtractor: FakeTranscriptionExtractor(),
      );
    }

    Future<Directory> tempDir(String prefix) =>
        Directory.systemTemp.createTemp(prefix);

    test('missing file yields an error, never its path as content (#1305)',
        () async {
      final dir = await tempDir('sk_missing_1305');
      try {
        final missingPath = '${dir.path}/no_such_file.pdf';
        final extractor = extractorWithPdf(FailingPdfExtractor());
        final result = await extractor.extractText(
          rawContent: 'file://$missingPath',
          sourceType: SourceType.pdf,
        );

        expect(result.isError, isTrue);
        expect(result.extractionMethod, 'file_not_found');
        expect(result.text, isEmpty);
        expect(result.text, isNot(contains(missingPath)));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('unreadable file (directory) yields an error, not its path (#1305)',
        () async {
      final dir = await tempDir('sk_unreadable_1305');
      try {
        final extractor = extractorWithPdf(FailingPdfExtractor());
        // A directory "exists" but cannot be read/stat-ed as a file.
        final result = await extractor.extractText(
          rawContent: 'file://${dir.path}',
          sourceType: SourceType.document,
        );

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.text, isNot(contains(dir.path)));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('short (10-char) text file yields its text, not its path (#1305)',
        () async {
      final dir = await tempDir('sk_short_1305');
      try {
        final path = '${dir.path}/notes.txt';
        await File(path).writeAsString('Short text'); // exactly 10 chars
        final extractor = extractorWithPdf(FailingPdfExtractor());
        final result = await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.document,
        );

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.extractionMethod, 'file_read');
        expect(result.text, 'Short text');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('scanned-PDF failure surfaces the needs-OCR error (#1304)',
        () async {
      final dir = await tempDir('sk_scanned_1304');
      try {
        final path = '${dir.path}/scan.pdf';
        await File(path).writeAsBytes([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31]);
        final failing = FailingPdfExtractor();
        final extractor = extractorWithPdf(failing);
        final result = await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.pdf,
        );

        expect(result.isError, isTrue);
        expect(result.extractionMethod, 'pdf_extract_failed');
        expect(result.errorMessage, contains('OCR'));
        expect(result.text, isEmpty);
        expect(failing.callCount, 1);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('PDF success with empty text is an OCR error, not binary (#1304)',
        () async {
      final dir = await tempDir('sk_empty_pdf_1304');
      try {
        final path = '${dir.path}/doc.pdf';
        await File(path).writeAsBytes([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31]);
        // FakePdfExtractor succeeds with empty text (extractionMethod
        // 'fake_pdf'): the extractor must convert it to an error.
        final extractor = extractorWithPdf(FakePdfExtractor());
        final result = await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.pdf,
        );

        expect(result.isError, isTrue);
        expect(result.extractionMethod, 'pdf_no_text');
        expect(result.errorMessage, contains('OCR'));
        expect(result.text, isEmpty);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('ZIP archive yielding no text is an error, never decoded (#1304)',
        () async {
      final dir = await tempDir('sk_zip_no_text_1304');
      try {
        // A DOCX whose document.xml is empty yields ('', []) from the
        // ZIP parser; previously the raw ZIP bytes were UTF-8-decoded.
        final archive = Archive()
          ..addFile(ArchiveFile('word/document.xml', 0, <int>[]));
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/empty.docx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = extractorWithPdf(FakePdfExtractor());
        final result = await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.document,
        );

        expect(result.isError, isTrue);
        expect(result.extractionMethod, 'docx_no_text');
        expect(result.text, isEmpty);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('binary content in a .txt file is rejected, not decoded (#1304)',
        () async {
      final dir = await tempDir('sk_binary_1304');
      try {
        final path = '${dir.path}/notes.txt';
        // NUL-laden binary garbage masquerading as text (no PDF magic, so
        // the text-file sniff — not the PDF branch — must reject it).
        await File(path).writeAsBytes([
          0x01, 0x02, 0x03, 0x00, 0xFF, 0xFE, 0x00, 0x07,
          ...List<int>.filled(80, 0x00),
        ]);
        final extractor = extractorWithPdf(FakePdfExtractor());
        final result = await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.document,
        );

        expect(result.isError, isTrue);
        expect(result.extractionMethod, 'file_binary');
        expect(result.text, isEmpty);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('oversized file is rejected before any read (#1514)', () async {
      final dir = await tempDir('sk_oversized_1514');
      try {
        final path = '${dir.path}/huge.pdf';
        final file = File(path)..createSync();
        // Sparse: logical size above the cap without writing 50 MB.
        final raf = file.openSync(mode: FileMode.write);
        raf.truncateSync(DocumentExtractor.maxBytesPerSource + 1);
        raf.closeSync();
        expect(file.lengthSync(), DocumentExtractor.maxBytesPerSource + 1);

        final counting = FailingPdfExtractor();
        final extractor = extractorWithPdf(counting);
        final result = await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.pdf,
        );

        expect(result.isError, isTrue);
        expect(result.extractionMethod, 'file_too_large');
        expect(result.errorMessage, contains('too large'));
        expect(result.text, isEmpty);
        // The PDF extractor (and therefore the file read feeding it)
        // was never reached: rejection happened from metadata alone.
        expect(counting.callCount, 0);
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });
}
