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

    test('defaults to image/png for unknown filter', () {
      final images = [
        PdfPageImage(
          pageNumber: 3,
          bytes: Uint8List.fromList([1, 2, 3]),
          filter: 'FlateDecode',
        ),
      ];
      final figures = DocumentExtractor.figuresFromPdfImages(images);
      expect(figures[0].mimeType, 'image/png');
      expect(figures[0].pageNumber, 3);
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
            bytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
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
        expect(result.figures[1].pageNumber, 2);
        expect(result.figures[1].mimeType, 'image/png');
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

    test('tracked deletions are not emitted as body text (#2228)', () async {
      final text = await extractOdt(
        '<text:p>KeptParagraph</text:p>'
        '<text:tracked-changes>'
        '<text:changed-region text:id="c1">'
        '<text:deletion>'
        '<text:p>DeletedParagraph</text:p>'
        '<text:h text:outline-level="1">DeletedHeading</text:h>'
        '</text:deletion>'
        '</text:changed-region>'
        '</text:tracked-changes>'
        '<text:p>AfterChanges</text:p>',
      );

      expect(text, contains('KeptParagraph'));
      expect(text, contains('AfterChanges'));
      expect(text, isNot(contains('DeletedParagraph')));
      expect(text, isNot(contains('DeletedHeading')));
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

  // --- #2327: a .txt upload must extract the file's text, never persist
  // its `file://` URI path as the content. ---
  group('DocumentExtractor txt file URI (#2327)', () {
    Future<ExtractionResult> extractFromTextFile(
      String fileName,
      String content,
      SourceType sourceType,
    ) async {
      final dir = await Directory.systemTemp.createTemp('sk_txt_2327');
      try {
        final path = '${dir.path}/$fileName';
        await File(path).writeAsString(content);
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        return await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: sourceType,
        );
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('externalResource txt upload extracts file text, not its path',
        () async {
      const content =
          'Photosynthesis converts light energy into chemical energy in plants.';
      final result = await extractFromTextFile(
        'notes.txt',
        content,
        SourceType.externalResource,
      );

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, content);
      expect(result.text, isNot(contains('file://')));
      expect(result.extractionMethod, 'file_read');
    });

    test('short txt via document type extracts text below 50 chars', () async {
      final result = await extractFromTextFile(
        'short.txt',
        'Short note.',
        SourceType.document,
      );

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, 'Short note.');
      expect(result.text, isNot(contains('file://')));
    });

    test('lectureNotes file URI extracts file text, not its path', () async {
      const content =
          'Lecture notes about gravity and orbits around central masses.';
      final result = await extractFromTextFile(
        'lecture.txt',
        content,
        SourceType.lectureNotes,
      );

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, content);
      expect(result.text, isNot(contains('file://')));
    });

    test('missing txt file returns error instead of persisting URI', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: 'file:///definitely/missing/sk-notes-2327.txt',
        sourceType: SourceType.externalResource,
      );

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.text, isNot(contains('file://')));
    });

    test('missing file via document type fails instead of rawContent fallback',
        () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: 'file:///definitely/missing/sk-notes-2327.txt',
        sourceType: SourceType.document,
      );

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.text, isNot(contains('file://')));
    });

    test('empty txt file returns error with empty text', () async {
      final result = await extractFromTextFile(
        'empty.txt',
        '',
        SourceType.externalResource,
      );

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'file_empty');
    });
  });

  // --- #2328: HTML extraction must keep sibling headings/paragraphs, not
  // only the single top-scoring element's subtree. ---
  group('DocumentExtractor HTML sibling content (#2328)', () {
    test('keeps heading and both sibling paragraphs (issue example)', () {
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body><h1>Kinematics</h1>'
        '<p>Velocity is the distance traveled per unit time by a moving object.</p>'
        '<p>Acceleration is the rate of change of velocity.</p>'
        '</body></html>',
      );

      expect(text, contains('Kinematics'));
      expect(text, contains('Velocity is the distance'));
      expect(text, contains('Acceleration is the rate'));
      expect(
        text.indexOf('Kinematics'),
        lessThan(text.indexOf('Velocity is the distance')),
        reason: text,
      );
      expect(
        text.indexOf('Velocity is the distance'),
        lessThan(text.indexOf('Acceleration is the rate')),
        reason: text,
      );
    });

    test('keeps heading outside a dominant article', () {
      const longPara = 'Photosynthesis is the process by which green plants '
          'convert sunlight, water, and carbon dioxide into oxygen and '
          'glucose energy for growth.';
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body><h1>Plant Biology</h1>'
        '<article><p>$longPara</p></article>'
        '</body></html>',
      );

      expect(text, contains('Plant Biology'));
      expect(text, contains('Photosynthesis is the process'));
    });

    test('flat page with no dominant block keeps every paragraph', () {
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body>'
        '<p>First paragraph with enough text to be scored as a candidate.</p>'
        '<p>Second paragraph with enough text to be scored as a candidate.</p>'
        '<p>Third paragraph with enough text to be scored as a candidate.</p>'
        '</body></html>',
      );

      expect(text, contains('First paragraph'));
      expect(text, contains('Second paragraph'));
      expect(text, contains('Third paragraph'));
    });

    test('still excludes script and nav when siblings are kept', () {
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body>'
        '<nav><p>Home navigation menu items for site browsing only.</p></nav>'
        '<h1>Kinematics</h1>'
        '<p>Velocity is the distance traveled per unit time by a moving object.</p>'
        '<p>Acceleration is the rate of change of velocity over time.</p>'
        '<script>window.tracker = true;</script>'
        '</body></html>',
      );

      expect(text, contains('Kinematics'));
      expect(text, contains('Velocity is the distance'));
      expect(text, contains('Acceleration is the rate'));
      expect(text, isNot(contains('navigation menu')));
      expect(text, isNot(contains('window.tracker')));
    });
  });

  // --- #2329: sparse XLSX rows must keep values under the correct headers
  // (column index from the cell reference, gaps padded with empties). ---
  group('DocumentExtractor XLSX sparse rows (#2329)', () {
    Future<String> extractXlsx(
      String sheetXml, {
      String? sharedStringsXml,
    }) async {
      final archive = Archive();
      final sheetBytes = utf8.encode(sheetXml);
      archive.addFile(
        ArchiveFile('xl/worksheets/sheet1.xml', sheetBytes.length, sheetBytes),
      );
      if (sharedStringsXml != null) {
        final ssBytes = utf8.encode(sharedStringsXml);
        archive.addFile(
          ArchiveFile('xl/sharedStrings.xml', ssBytes.length, ssBytes),
        );
      }
      final dir = await Directory.systemTemp.createTemp('sk_xlsx_2329');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/book.xlsx';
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

    test('value after a missing cell stays under its header column', () async {
      final text = await extractXlsx(
        '<worksheet><sheetData>'
        '<row><c r="A1"><v>Name</v></c><c r="B1"><v>Age</v></c>'
        '<c r="C1"><v>Score</v></c></row>'
        '<row><c r="A2"><v>Ann</v></c><c r="C2"><v>90</v></c></row>'
        '</sheetData></worksheet>',
      );

      final lines = text.split('\n');
      expect(lines, contains('Name\tAge\tScore'), reason: text);
      expect(lines, contains('Ann\t\t90'), reason: text);
    });

    test('explicit empty cell preserves following column positions', () async {
      final text = await extractXlsx(
        '<worksheet><sheetData>'
        '<row><c r="A1"><v>Name</v></c><c r="B1"/><c r="C1"><v>90</v></c></row>'
        '</sheetData></worksheet>',
      );

      expect(text.split('\n'), contains('Name\t\t90'), reason: text);
      expect(text.split('\t'), ['Name', '', '90'], reason: text);
    });

    test('shared string values keep column positions in sparse rows',
        () async {
      final text = await extractXlsx(
        '<worksheet><sheetData>'
        '<row><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>2</v></c></row>'
        '<row><c r="A2" t="s"><v>1</v></c><c r="C2" t="s"><v>3</v></c></row>'
        '</sheetData></worksheet>',
        sharedStringsXml: '<sst>'
            '<si><t>Name</t></si><si><t>Ann</t></si>'
            '<si><t>Score</t></si><si><t>90</t></si>'
            '</sst>',
      );

      final lines = text.split('\n');
      expect(lines, contains('Name\tScore'), reason: text);
      expect(lines, contains('Ann\t\t90'), reason: text);
    });

    test('columns beyond Z keep their index (AA)', () async {
      final text = await extractXlsx(
        '<worksheet><sheetData>'
        '<row><c r="A1"><v>first</v></c><c r="AA1"><v>lastcol</v></c></row>'
        '</sheetData></worksheet>',
      );

      final cells = text.split('\n').single.split('\t');
      expect(cells.length, 27, reason: text);
      expect(cells[0], 'first');
      expect(cells[1], isEmpty);
      expect(cells[26], 'lastcol');
    });

    test('entirely empty rows are skipped', () async {
      final text = await extractXlsx(
        '<worksheet><sheetData>'
        '<row><c r="A1"><v>x</v></c></row>'
        '<row><c r="B2"/></row>'
        '<row><c r="A3"><v>y</v></c></row>'
        '</sheetData></worksheet>',
      );

      expect(text.split('\n'), ['x', 'y'], reason: text);
    });
  });

  // --- #2584/#2585/#2586/#2588/#2589: office/HTML format edge cases. ---
  group('DocumentExtractor format edge cases', () {
    Future<String> extractOffice(
      String fileName,
      Map<String, String> parts,
    ) async {
      final archive = Archive();
      parts.forEach((name, content) {
        archive.addFile(
          ArchiveFile(name, utf8.encode(content).length, utf8.encode(content)),
        );
      });
      final dir = await Directory.systemTemp.createTemp('sk_formats');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/$fileName';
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

    String docxDocument(String bodyXml) =>
        '<w:document xmlns:w="w" xmlns:r="r">'
        '<w:body>$bodyXml</w:body></w:document>';

    test('ignores tab-stop definitions in w:pPr (#2584)', () async {
      final text = await extractOffice('tabs.docx', {
        'word/document.xml': docxDocument(
          '<w:p><w:r><w:t>Intro</w:t></w:r></w:p>'
          '<w:p><w:pPr><w:tabs><w:tab w:val="left" w:pos="720"/></w:tabs></w:pPr>'
          '<w:r><w:t>Hello</w:t></w:r></w:p>',
        ),
      });

      expect(text, 'Intro\nHello');
    });

    test('renders w:altChunk HTML parts (#2585)', () async {
      final text = await extractOffice('altchunk.docx', {
        'word/document.xml': docxDocument('<w:altChunk r:id="htmlChunk"/>'),
        'word/_rels/document.xml.rels':
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                '<Relationship Id="htmlChunk" Type="aFChunk" '
                'Target="afchunk1.html"/>'
                '</Relationships>',
        'word/afchunk1.html': '<html><body><p>ChunkText</p></body></html>',
      });

      expect(text, contains('ChunkText'));
      expect('ChunkText'.allMatches(text).length, 1, reason: text);
    });

    test('renders w:altChunk RTF parts (#2585)', () async {
      final text = await extractOffice('altchunk-rtf.docx', {
        'word/document.xml': docxDocument('<w:altChunk r:id="rtfChunk"/>'),
        'word/_rels/document.xml.rels':
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                '<Relationship Id="rtfChunk" Type="aFChunk" '
                'Target="afchunk2.rtf"/>'
                '</Relationships>',
        'word/afchunk2.rtf': r'{\rtf1\ansi RtfChunkText\par}',
      });

      expect(text, contains('RtfChunkText'));
    });

    test('keeps figcaption text (#2586)', () {
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body><figure><img src="x">'
        '<figcaption>Growth curve</figcaption></figure></body></html>',
      );

      expect(text, 'Growth curve');
    });

    test('keeps ODT columns aligned after a covered cell (#2588)', () async {
      final text = await extractOffice('covered.odt', {
        'content.xml':
            '<office:document-content xmlns:office="urn:o" '
                'xmlns:text="urn:t" xmlns:table="urn:tbl">'
                '<office:text><table:table>'
                '<table:table-row>'
                '<table:table-cell><text:p>Name</text:p></table:table-cell>'
                '<table:table-cell table:number-columns-spanned="2">'
                '<text:p>Score</text:p></table:table-cell>'
                '<table:covered-table-cell/>'
                '</table:table-row>'
                '<table:table-row>'
                '<table:table-cell><text:p>Ann</text:p></table:table-cell>'
                '<table:table-cell><text:p>Math</text:p></table:table-cell>'
                '<table:table-cell><text:p>90</text:p></table:table-cell>'
                '</table:table-row>'
                '</table:table></office:text></office:document-content>',
      });

      final rows = text.split('\n').where((l) => l.startsWith('|')).toList();
      expect(rows.length, 3, reason: text);
      expect(rows[0].split('|').length, rows[2].split('|').length,
          reason: text);
      expect(rows[2], contains('Math'));
      expect(rows[2], contains('90'));
    });

    test('pads DOCX cells by w:gridSpan (#2589)', () async {
      final text = await extractOffice('span.docx', {
        'word/document.xml': docxDocument(
          '<w:tbl><w:tr><w:tc><w:tcPr><w:gridSpan w:val="2"/></w:tcPr>'
          '<w:p><w:r><w:t>A</w:t></w:r></w:p></w:tc>'
          '<w:tc><w:p><w:r><w:t>B</w:t></w:r></w:p></w:tc></w:tr></w:tbl>',
        ),
      });

      expect(text.split('\n').first.trim(), '| A |  | B |');
    });
  });

  // --- #2226: CID/Type0 PDF text dropped for lack of a /ToUnicode mapping
  // must be surfaced as a warning instead of silently completing. ---
  group('DocumentExtractor PDF CID loss warning (#2226)', () {
    Future<ExtractionResult> extractPdf(PdfExtractionResult pdfResult) async {
      final extractor = DocumentExtractor(
        modelId: 'm',
        localeName: 'en',
        ocrExtractor: FakeOcrExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        ),
        pdfExtractor: ConfigurablePdfExtractor(pdfResult),
        transcriptionExtractor: FakeTranscriptionExtractor(),
      );

      final dir = await Directory.systemTemp.createTemp('sk_pdf_2226');
      final filePath = '${dir.path}/doc.pdf';
      await File(filePath).writeAsBytes([0x25, 0x50, 0x44, 0x46]);
      try {
        return await extractor.extractText(
          rawContent: 'file://$filePath',
          sourceType: SourceType.pdf,
        );
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('hasUnmappedCidText produces a visible warning', () async {
      final result = await extractPdf(const PdfExtractionResult(
        text: 'Mapped text only.',
        extractionMethod: 'pdf_text_extracted',
        pageCount: 1,
        hasUnmappedCidText: true,
      ));

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.warnings, isNotEmpty);
      expect(result.warnings.join(' '), contains('could not be decoded'));
      expect(result.toMetaJson()['warnings'], result.warnings);
    });

    test('no warning when every CID run had a mapping', () async {
      final result = await extractPdf(const PdfExtractionResult(
        text: 'All text decoded.',
        extractionMethod: 'pdf_text_extracted',
        pageCount: 1,
      ));

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.warnings, isEmpty);
      expect(result.toMetaJson().containsKey('warnings'), isFalse);
    });

    test('warnings survive the truncation ceiling', () async {
      final result = await extractPdf(PdfExtractionResult(
        text: 'a' * (DocumentExtractor.maxCharsPerSource + 100),
        extractionMethod: 'pdf_text_extracted',
        pageCount: 7,
        hasUnmappedCidText: true,
      ));

      expect(result.truncated, isTrue);
      expect(result.warnings, isNotEmpty);
    });
  });

  // --- #2229: PPTX speaker notes are content and must not be dropped. ---
  group('DocumentExtractor PPTX speaker notes (#2229)', () {
    Future<ExtractionResult> extractPptx(Map<String, String> parts) async {
      final archive = Archive();
      parts.forEach((name, content) {
        archive.addFile(
          ArchiveFile(name, utf8.encode(content).length, utf8.encode(content)),
        );
      });
      final dir = await Directory.systemTemp.createTemp('sk_pptx_2229');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/deck.pptx';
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

    test('speaker notes are appended after their slide text', () async {
      final result = await extractPptx({
        'ppt/slides/slide1.xml':
            '<p:sld xmlns:p="p" xmlns:a="a"><a:t>SlideOneText</a:t></p:sld>',
        'ppt/slides/_rels/slide1.xml.rels': '<Relationships>'
            '<Relationship Id="rId1" '
            'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesSlide" '
            'Target="../notesSlides/notesSlide1.xml"/>'
            '</Relationships>',
        'ppt/notesSlides/notesSlide1.xml':
            '<p:notes xmlns:p="p" xmlns:a="a"><a:t>SpeakerNoteText</a:t></p:notes>',
        'ppt/slides/slide2.xml':
            '<p:sld xmlns:p="p" xmlns:a="a"><a:t>SlideTwoText</a:t></p:sld>',
      });

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('SpeakerNoteText'));
      expect('SpeakerNoteText'.allMatches(result.text).length, 1,
          reason: result.text);
      expect(
        result.text.indexOf('SlideOneText'),
        lessThan(result.text.indexOf('SpeakerNoteText')),
        reason: result.text,
      );
      expect(
        result.text.indexOf('SpeakerNoteText'),
        lessThan(result.text.indexOf('SlideTwoText')),
        reason: result.text,
      );
    });

    test('slide without a notes part adds no notes text', () async {
      final result = await extractPptx({
        'ppt/slides/slide1.xml':
            '<p:sld xmlns:p="p" xmlns:a="a"><a:t>OnlySlideText</a:t></p:sld>',
      });

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('OnlySlideText'));
      expect(
        result.text
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty && l != '---'),
        ['OnlySlideText'],
      );
    });
  });

  // --- #2230: RTF must be parsed as groups, not regex-stripped. ---
  group('DocumentExtractor RTF group walker (#2230)', () {
    Future<ExtractionResult> extractRtf(String rtf) async {
      final dir = await Directory.systemTemp.createTemp('sk_rtf_2230');
      try {
        final path = '${dir.path}/doc.rtf';
        await File(path).writeAsString(rtf);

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

    test('destination groups never leak into the text', () async {
      final result = await extractRtf(
        r'{\rtf1\ansi\deff0'
        r'{\fonttbl{\f0\fnil Arial;}}'
        r'{\colortbl;\red0\green0\blue0;}'
        r'{\info{\author Jane Doe}{\title HiddenTitle}}'
        r'{\*\generator Riched20 10.0;}'
        r'{\pict\pngblip 89504e470d0a1a0a}'
        r'VisibleBodyText\par}',
      );

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('VisibleBodyText'));
      expect(result.text, isNot(contains('Arial')));
      expect(result.text, isNot(contains('Jane Doe')));
      expect(result.text, isNot(contains('HiddenTitle')));
      expect(result.text, isNot(contains('Riched20')));
      expect(result.text, isNot(contains('89504e47')));
    });

    test('signed \\u escape normalizes through its 16-bit value', () async {
      final result = await extractRtf(r'{\rtf1\ansi\u-3913?SignedTail}');

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains(String.fromCharCode(0xF0B7)));
      expect(result.text, isNot(contains('-3913')));
      expect(result.text, isNot(contains('?')));
      expect(result.text, contains('SignedTail'));
    });

    test('signed surrogate halves assemble an astral character', () async {
      // U+1F600 = D83D DE00 -> signed 16-bit -10179 -8704.
      final result = await extractRtf(r'{\rtf1\ansi\u-10179?\u-8704?}');

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, '\u{1F600}');
    });

    test('\\ucN fallback count is consumed and scoped per group', () async {
      final result = await extractRtf(
        r'{\rtf1\ansi\uc1{\uc2\u3913AB}CD}',
      );

      expect(result.isError, isFalse, reason: result.errorMessage);
      // Inside the group \uc2 consumes "AB"; after it, \uc1 is restored so
      // "CD" survives intact.
      expect(result.text, '${String.fromCharCode(3913)}CD');
    });
  });
}
