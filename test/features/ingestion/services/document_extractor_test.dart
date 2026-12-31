import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/extraction/asr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/data/extraction/pdf_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_extractor.dart';
import 'package:studyking/core/data/extraction/transcription_pipeline.dart';
import 'package:studyking/core/data/models/source_figure.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/local_file_uri.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/features/ingestion/services/document_extractor.dart';
import 'package:studyking/features/ingestion/services/extraction_result.dart';

import '../../../helpers/compound_file_builder.dart';

/// Read-only [List] of identical bytes that counts element reads, so a test
/// can prove an archive entry was never inflated (#4026).
class _CountingImageBytes extends ListBase<int> {
  _CountingImageBytes(this.length, this.value);

  @override
  final int length;
  final int value;
  int reads = 0;

  @override
  set length(int newLength) => throw UnsupportedError('read-only');

  @override
  int operator [](int index) {
    reads++;
    return value;
  }

  @override
  void operator []=(int index, int newValue) =>
      throw UnsupportedError('read-only');
}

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
    String? pickedFilePath,
  }) async => resultToReturn;
}

class FakePdfExtractor extends PdfExtractor {
  @override
  Future<Result<PdfExtractionResult>> extractFromFile(String filePath) async =>
      Result.success(
        const PdfExtractionResult(text: '', extractionMethod: 'fake_pdf'),
      );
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

/// PDF extractor fake that records invocations and returns a canned
/// [Result], so tests can prove a file was rejected before the parser was
/// reached and that a typed failure survives the PDF branch (#4140).
class RecordingPdfExtractor extends PdfExtractor {
  final Result<PdfExtractionResult> result;
  int callCount = 0;

  RecordingPdfExtractor(this.result);

  @override
  Future<Result<PdfExtractionResult>> extractFromFile(String filePath) async {
    callCount++;
    return result;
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

/// PDF extractor that always reports an encrypted document (#1087), as
/// the real [PdfExtractor] now does for `/Encrypt`-bearing files.
class EncryptedPdfExtractor extends PdfExtractor {
  @override
  Future<Result<PdfExtractionResult>> extractFromFile(String filePath) async =>
      Result.failure(
        'PDF is encrypted and cannot be extracted without the document '
        'password',
        errorKind: ResultErrorKind.encryptedFile,
      );
}

/// PDF extractor whose failure message is unrelated but whose typed kind is
/// [ResultErrorKind.encryptedFile]: proves callers branch on the kind, not
/// on the message text (#1087).
class MisleadingMessageEncryptedPdfExtractor extends PdfExtractor {
  @override
  Future<Result<PdfExtractionResult>> extractFromFile(String filePath) async =>
      Result.failure(
        'unrelated human-readable text',
        errorKind: ResultErrorKind.encryptedFile,
      );
}

/// PDF extractor that still emits the legacy `pdf_encrypted:` message prefix
/// without a typed kind: the prefix alone is not a protocol (#1087).
class LegacyPrefixOnlyPdfExtractor extends PdfExtractor {
  @override
  Future<Result<PdfExtractionResult>> extractFromFile(String filePath) async =>
      Result.failure('pdf_encrypted: legacy message-prefix protocol');
}

class FakeTranscriptionExtractor extends TranscriptionExtractor {
  FakeTranscriptionExtractor() : super(modelId: 'm', localeName: 'en');

  @override
  Future<TranscriptionResult> transcribeVideo({
    required String rawContent,
    required String? sourceUrl,
  }) async => const TranscriptionResult(
    text: '',
    extractionMethod: 'fake_transcription',
  );

  @override
  Future<TranscriptionResult> transcribeAudio({
    required String rawContent,
    required String? sourceUrl,
  }) async => const TranscriptionResult(
    text: '',
    extractionMethod: 'fake_transcription',
  );
}

DocumentExtractor buildExtractor(
  OcrExtractionResult ocrResult, {
  int? maxInputBytes,
}) {
  return DocumentExtractor(
    modelId: 'm',
    localeName: 'en',
    ocrExtractor: FakeOcrExtractor(ocrResult),
    pdfExtractor: FakePdfExtractor(),
    transcriptionExtractor: FakeTranscriptionExtractor(),
    maxInputBytes: maxInputBytes,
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
  }) async => resultToReturn;

  @override
  Future<TranscriptionResult> transcribeAudio({
    required String rawContent,
    required String? sourceUrl,
  }) async => resultToReturn;
}

class FakeAsrEngine implements AsrEngine {
  final bool available;

  FakeAsrEngine({required this.available});

  @override
  bool get isAvailable => available;

  @override
  Future<TranscriptionResult> transcribeFile({
    required String filePath,
    String? language,
  }) async =>
      const TranscriptionResult(text: '', extractionMethod: 'fake_asr');
}

DocumentExtractor buildExtractorWithTranscription(
  TranscriptionResult transcriptionResult, {
  AsrEngine? asrEngine,
}) {
  return DocumentExtractor(
    modelId: 'm',
    localeName: 'en',
    ocrExtractor: FakeOcrExtractor(
      const OcrExtractionResult(text: '', extractionMethod: 'x'),
    ),
    pdfExtractor: FakePdfExtractor(),
    transcriptionExtractor: ConfigurableTranscriptionExtractor(
      transcriptionResult,
    ),
    asrEngine: asrEngine,
  );
}

class _FakeTranscriptionPipeline extends TranscriptionPipeline {
  final Result<TranscriptionResult> outcome;

  _FakeTranscriptionPipeline(this.outcome)
    : super(extractor: FakeTranscriptionExtractor());

  @override
  Future<Result<TranscriptionResult>> transcribe({
    required String rawContent,
    String? sourceUrl,
  }) async => outcome;
}

DocumentExtractor buildExtractorWithPipeline(
  Result<TranscriptionResult> outcome,
) {
  return DocumentExtractor(
    modelId: 'm',
    localeName: 'en',
    ocrExtractor: FakeOcrExtractor(
      const OcrExtractionResult(text: '', extractionMethod: 'x'),
    ),
    pdfExtractor: FakePdfExtractor(),
    transcriptionExtractor: FakeTranscriptionExtractor(),
    transcriptionPipeline: _FakeTranscriptionPipeline(outcome),
  );
}

DocumentExtractor buildExtractorWithRealPdf() {
  // Real PdfExtractor (no fake) so binary/scanned-PDF behaviour is exercised
  // end to end; OCR/transcription stay faked because those paths are not
  // reached for pdf/document inputs.
  return DocumentExtractor(
    modelId: 'm',
    localeName: 'en',
    ocrExtractor: FakeOcrExtractor(
      const OcrExtractionResult(text: '', extractionMethod: 'x'),
    ),
    transcriptionExtractor: FakeTranscriptionExtractor(),
  );
}

void main() {
  group('DocumentExtractor.extractText', () {
    test('constructs default sub-extractors when none are injected', () {
      final extractor = DocumentExtractor(modelId: 'm', localeName: 'en');
      expect(extractor, isNotNull);
    });

    test('returns direct text for lecture notes', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'My lecture notes',
        sourceType: SourceType.lectureNotes,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.text, 'My lecture notes');
      expect(result.extractionMethod, 'direct');
      expect(result.isError, isFalse);
    });

    test('strips html for web pages', () async {
      final html =
          '<html><head><title>T</title></head><body>'
          '<p>This is a reasonably long piece of web page content that should '
          'be extracted by the readability style parser in tests.</p>'
          '</body></html>';
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: html,
        sourceType: SourceType.webPage,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.extractionMethod, 'html_stripped');
      expect(result.text, contains('reasonably long'));
    });

    test('treats plain pdf text as direct extraction', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'Plain pdf text content here.',
        sourceType: SourceType.pdf,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.extractionMethod, 'pdf_text_direct');
      expect(result.text, 'Plain pdf text content here.');
    });

    test(
      'rejects an http URL for a pdf source instead of persisting it',
      () async {
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );

        final result = (await extractor.extractText(
          rawContent: 'https://example.com/paper.pdf',
          sourceType: SourceType.pdf,
        )).data!;

        // A URL is a reference, not readable content (#1393): it must never
        // be persisted as extractedText and sent to the LLM as study material.
        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'pdf_url_unsupported');
      },
    );

    test(
      'rejects a web data URL for a document source instead of persisting it',
      () async {
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );

        final result = (await extractor.extractText(
          rawContent: 'data:application/pdf;base64,JVBERi0xLjQK',
          sourceType: SourceType.document,
        )).data!;

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'pdf_url_unsupported');
      },
    );

    test('returns extracted text on a successful OCR image', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(
          text: 'OCR extracted text',
          extractionMethod: 'ocr',
          confidence: 0.9,
        ),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'file:///x.png',
        pickedFilePath: '/x.png',
        sourceType: SourceType.image,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.text, 'OCR extracted text');
      expect(result.extractionMethod, 'ocr');
      expect(result.ocrConfidence, 0.9);
      expect(result.isError, isFalse);
    });

    test(
      'returns an error-carrying result (not a throw) when OCR fails',
      () async {
        final extractor = buildExtractor(
          const OcrExtractionResult(
            text: '',
            extractionMethod: 'ocr_failed',
            errorMessage: 'boom',
          ),
        );

        final resultOutcome = await extractor.extractText(
          rawContent: 'file:///x.png',
          pickedFilePath: '/x.png',
          sourceType: SourceType.image,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        expect(result.isError, isTrue);
        expect(result.errorMessage, 'boom');
        // The raw reference is preserved as a fallback rather than crashing.
        expect(result.text, 'file:///x.png');
      },
    );

    test(
      'truncates text exceeding maxCharsPerSource with user-visible note',
      () async {
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );

        final longText = 'a' * (DocumentExtractor.maxCharsPerSource + 100);

        final resultOutcome = await extractor.extractText(
          rawContent: longText,
          sourceType: SourceType.lectureNotes,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        expect(result.truncated, isTrue);
        expect(result.truncationNote, isNotNull);
        expect(result.truncationNote, contains('truncated'));
        expect(result.text.length, DocumentExtractor.maxCharsPerSource);
      },
    );

    test('does not truncate text within maxCharsPerSource', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final shortText = 'a' * (DocumentExtractor.maxCharsPerSource - 1);

      final resultOutcome = await extractor.extractText(
        rawContent: shortText,
        sourceType: SourceType.lectureNotes,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.truncated, isFalse);
      expect(result.truncationNote, isNull);
      expect(result.text.length, shortText.length);
    });

    test(
      'does not truncate error results even if text exceeds ceiling',
      () async {
        final extractor = buildExtractor(
          const OcrExtractionResult(
            text: '',
            extractionMethod: 'ocr_failed',
            errorMessage: 'boom',
          ),
        );

        final resultOutcome = await extractor.extractText(
          rawContent: 'file:///x.png',
          pickedFilePath: '/x.png',
          sourceType: SourceType.image,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        expect(result.isError, isTrue);
        expect(result.truncated, isFalse);
      },
    );
  });

  group('DocumentExtractor input byte ceiling (#1993)', () {
    test('rejects an oversized file before its bytes are loaded', () async {
      final dir = await Directory.systemTemp.createTemp('sk_size_ceiling');
      final filePath = '${dir.path}/big.pdf';
      await File(filePath).writeAsBytes(
        Uint8List.fromList('%PDF-1.4\n${'x' * 512}'.codeUnits),
      );
      final extractor = DocumentExtractor(
        modelId: 'm',
        localeName: 'en',
        ocrExtractor: FakeOcrExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        ),
        pdfExtractor: FakePdfExtractor(),
        transcriptionExtractor: FakeTranscriptionExtractor(),
        maxInputBytes: 128,
      );
      try {
        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$filePath',
          pickedFilePath: filePath,
          sourceType: SourceType.pdf,
        );

        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;
        expect(result.extractionMethod, 'file_too_large');
        expect(result.errorMessage, contains('limit'));
        expect(result.text, isEmpty);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('extracts a file within the ceiling', () async {
      final dir = await Directory.systemTemp.createTemp('sk_size_ok');
      final filePath = '${dir.path}/doc.pdf';
      await File(filePath).writeAsBytes([0x25, 0x50, 0x44, 0x46]);
      final extractor = DocumentExtractor(
        modelId: 'm',
        localeName: 'en',
        ocrExtractor: FakeOcrExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        ),
        pdfExtractor: ConfigurablePdfExtractor(
          const PdfExtractionResult(
            text: 'UnderLimit',
            extractionMethod: 'pdf_parsed',
          ),
        ),
        transcriptionExtractor: FakeTranscriptionExtractor(),
        maxInputBytes: 128,
      );
      try {
        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$filePath',
          pickedFilePath: filePath,
          sourceType: SourceType.pdf,
        );

        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;
        expect(result.isError, isFalse);
        expect(result.text, contains('UnderLimit'));
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  group('DocumentExtractor size ceiling (chunks)', () {
    test(
      'caps chunks to maxCharsPerSource for oversized single-paragraph pdf text',
      () async {
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );

        // No blank lines: previously this path wrapped everything in one
        // giant SourceChunk holding the entire raw content.
        final longText = 'a' * (DocumentExtractor.maxCharsPerSource + 5000);

        final resultOutcome = await extractor.extractText(
          rawContent: longText,
          sourceType: SourceType.pdf,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        expect(result.truncated, isTrue);
        expect(result.text.length, DocumentExtractor.maxCharsPerSource);
        expect(result.chunks.length, greaterThan(1));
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
        expect(total, lessThanOrEqualTo(DocumentExtractor.maxCharsPerSource));
        // The persisted JSON payload respects the same ceiling.
        final persisted = SourceChunk.parse(result.chunksToJson()).chunks;
        expect(
          persisted.fold<int>(0, (sum, c) => sum + c.text.length),
          lessThanOrEqualTo(DocumentExtractor.maxCharsPerSource),
        );
      },
    );

    test(
      'packs oversized multi-paragraph pdf text into per-chunk pieces',
      () async {
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );

        final paragraph = 'w' * 2000;
        final longText = List.filled(150, paragraph).join('\n\n');

        final resultOutcome = await extractor.extractText(
          rawContent: longText,
          sourceType: SourceType.pdf,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        expect(result.truncated, isTrue);
        expect(result.text.length, DocumentExtractor.maxCharsPerSource);
        expect(result.chunks.length, greaterThan(1));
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
        expect(total, lessThanOrEqualTo(DocumentExtractor.maxCharsPerSource));
      },
    );

    test('keeps the single-chunk shape for short pdf text', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'Plain pdf text content here.',
        sourceType: SourceType.pdf,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.truncated, isFalse);
      expect(result.chunks.length, 1);
      expect(result.chunks.single.text, 'Plain pdf text content here.');
    });
  });

  // --- #494: oversized local files are rejected before being buffered. ---
  group('DocumentExtractor input size guard (#494)', () {
    test('rejects an oversized local file before reading it', () async {
      final dir = await Directory.systemTemp.createTemp('sk_input_494');
      try {
        final path = '${dir.path}/big.txt';
        await File(path).writeAsString('x' * 4096);
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
          maxInputBytes: 1024,
        );

        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;

        expect(result.isError, isTrue);
        expect(result.extractionMethod, 'file_too_large');
        expect(result.text, isEmpty);
        expect(result.text, isNot(contains('file://')));
        expect(result.errorMessage, contains('4 KB'));
        expect(result.errorMessage, contains('1 KB'));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('reads a local file at or below the ceiling', () async {
      final dir = await Directory.systemTemp.createTemp('sk_input_494_ok');
      try {
        final path = '${dir.path}/notes.txt';
        const content = 'Below the ceiling, this text still reads fine.';
        await File(path).writeAsString(content);
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
          maxInputBytes: 1024,
        );

        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.text, content);
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  // --- #4140: the PDF parser ceiling applies before the file is buffered. ---
  group('DocumentExtractor PDF size ceiling (#4140)', () {
    Future<void> writeSparseFile(String path, int length) async {
      final raf = await File(path).open(mode: FileMode.write);
      try {
        await raf.truncate(length);
      } finally {
        await raf.close();
      }
    }

    DocumentExtractor extractorWithPdf(
      PdfExtractor pdfExtractor, {
      int? maxInputBytes,
    }) =>
        DocumentExtractor(
          modelId: 'm',
          localeName: 'en',
          ocrExtractor: FakeOcrExtractor(
            const OcrExtractionResult(text: '', extractionMethod: 'x'),
          ),
          pdfExtractor: pdfExtractor,
          transcriptionExtractor: FakeTranscriptionExtractor(),
          maxInputBytes: maxInputBytes,
        );

    test('rejects a .pdf above the parser ceiling before it is read',
        () async {
      final dir = await Directory.systemTemp.createTemp('sk_pdf_4140');
      try {
        final path = '${dir.path}/big.pdf';
        await writeSparseFile(path, PdfExtractor.maxFileBytes + 1);
        final pdf = RecordingPdfExtractor(
          Result.success(
            const PdfExtractionResult(text: 'never', extractionMethod: 'fake'),
          ),
        );
        final extractor = extractorWithPdf(pdf);

        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.pdf,
        )).data!;

        expect(pdf.callCount, 0, reason: 'the parser must not be reached');
        expect(result.isError, isTrue);
        expect(result.extractionMethod, 'file_too_large');
        expect(result.text, isEmpty);
        expect(result.errorMessage, contains('50 MB'));
        expect(result.errorMessage, isNot(contains('scanned')));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('keeps a stricter configured ceiling for .pdf files', () async {
      final dir = await Directory.systemTemp.createTemp('sk_pdf_4140_min');
      try {
        final path = '${dir.path}/small.pdf';
        await writeSparseFile(path, 1025);
        final pdf = RecordingPdfExtractor(
          Result.success(
            const PdfExtractionResult(text: 'never', extractionMethod: 'fake'),
          ),
        );
        final extractor = extractorWithPdf(pdf, maxInputBytes: 1024);

        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.pdf,
        )).data!;

        expect(pdf.callCount, 0);
        expect(result.extractionMethod, 'file_too_large');
        expect(result.errorMessage, contains('1 KB'));
        expect(result.errorMessage, isNot(contains('50 MB')));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('parses a .pdf exactly at the effective ceiling', () async {
      final dir = await Directory.systemTemp.createTemp('sk_pdf_4140_eq');
      try {
        final path = '${dir.path}/at-limit.pdf';
        await writeSparseFile(path, 1024);
        final pdf = RecordingPdfExtractor(
          Result.success(
            const PdfExtractionResult(
              text: 'At the limit.',
              extractionMethod: 'fake',
            ),
          ),
        );
        final extractor = extractorWithPdf(pdf, maxInputBytes: 1024);

        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.pdf,
        )).data!;

        expect(pdf.callCount, 1);
        expect(result.isError, isFalse);
        expect(result.text, 'At the limit.');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('surfaces a typed unreadableFile failure without scan advice',
        () async {
      final dir = await Directory.systemTemp.createTemp('sk_pdf_4140_kind');
      try {
        final path = '${dir.path}/broken.pdf';
        await File(path).writeAsString('%PDF-1.4 broken body');
        final pdf = RecordingPdfExtractor(
          Result.failure(
            'file_too_large: PDF file exceeds the 52428800-byte limit',
            errorKind: ResultErrorKind.unreadableFile,
          ),
        );
        final extractor = extractorWithPdf(pdf);

        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.pdf,
        )).data!;

        expect(result.errorKind, ResultErrorKind.unreadableFile);
        expect(result.extractionMethod, 'pdf');
        expect(result.errorMessage, contains('file_too_large'));
        expect(result.errorMessage, isNot(contains('scanned')));
        expect(result.errorMessage, isNot(contains('image-only')));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('unknown-extension text still falls back when the probe is unreadable',
        () async {
      final dir = await Directory.systemTemp.createTemp('sk_pdf_4140_fb');
      try {
        final path = '${dir.path}/notes.xyz';
        const content =
            'Plain text notes that are not a PDF, long enough to decode.';
        await File(path).writeAsString(content);
        final pdf = RecordingPdfExtractor(
          Result.failure(
            'not a PDF document',
            errorKind: ResultErrorKind.unreadableFile,
          ),
        );
        final extractor = extractorWithPdf(pdf);

        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;

        expect(pdf.callCount, 1);
        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.extractionMethod, 'file_read');
        expect(result.text, content);
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  // --- #3355: a .txt upload must not bypass the local-file size ceiling. ---
  group('DocumentExtractor txt file URI size guard (#3355)', () {
    test(
      'rejects an oversized txt before reading it for every text source',
      () async {
        final dir = await Directory.systemTemp.createTemp('sk_txt_3355');
        try {
          final path = '${dir.path}/big-notes.txt';
          await File(path).writeAsString('x' * 4096);
          final extractor = buildExtractor(
            const OcrExtractionResult(text: '', extractionMethod: 'x'),
            maxInputBytes: 1024,
          );

          for (final sourceType in [
            SourceType.externalResource,
            SourceType.lectureNotes,
          ]) {
            final result = (await extractor.extractText(
              rawContent: 'file://$path',
              pickedFilePath: path,
              sourceType: sourceType,
            )).data!;

            expect(result.isError, isTrue, reason: '$sourceType');
            expect(
              result.extractionMethod,
              'file_too_large',
              reason: '$sourceType',
            );
            expect(result.text, isEmpty, reason: '$sourceType');
            expect(
              result.text,
              isNot(contains('file://')),
              reason: '$sourceType',
            );
            expect(
              result.errorMessage,
              contains('4 KB'),
              reason: '$sourceType',
            );
            expect(
              result.errorMessage,
              contains('1 KB'),
              reason: '$sourceType',
            );
          }
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );

    test('reads a txt at or below the ceiling', () async {
      final dir = await Directory.systemTemp.createTemp('sk_txt_3355_ok');
      try {
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
          maxInputBytes: 1024,
        );

        final belowPath = '${dir.path}/notes.txt';
        const below = 'Below the ceiling, this text still reads fine.';
        await File(belowPath).writeAsString(below);
        final belowResult = (await extractor.extractText(
          rawContent: 'file://$belowPath',
          pickedFilePath: belowPath,
          sourceType: SourceType.externalResource,
        )).data!;
        expect(belowResult.isError, isFalse, reason: belowResult.errorMessage);
        expect(belowResult.text, below);

        // Exactly at the ceiling is still accepted (`<=` in the guard).
        final atPath = '${dir.path}/at-ceiling.txt';
        await File(atPath).writeAsString('y' * 1024);
        final atResult = (await extractor.extractText(
          rawContent: 'file://$atPath',
          pickedFilePath: atPath,
          sourceType: SourceType.externalResource,
        )).data!;
        expect(atResult.isError, isFalse, reason: atResult.errorMessage);
        expect(atResult.text.length, 1024);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('rejects an oversized txt without reading any of its bytes', () async {
      if (Platform.isWindows) {
        markTestSkipped('POSIX file permissions are required');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('sk_txt_3355_noread');
      try {
        final path = '${dir.path}/unreadable.txt';
        await File(path).writeAsString('x' * 4096);
        final chmod = await Process.run('chmod', ['000', path]);
        expect(chmod.exitCode, 0, reason: '${chmod.stderr}');
        try {
          var readable = true;
          try {
            await File(path).readAsBytes();
          } on FileSystemException {
            readable = false;
          }
          if (readable) {
            // Running as root: permissions cannot prove the bytes were not
            // read, so the ceiling assertions above are the only evidence.
            markTestSkipped('file stays readable (running as root?)');
            return;
          }

          final extractor = buildExtractor(
            const OcrExtractionResult(text: '', extractionMethod: 'x'),
            maxInputBytes: 1024,
          );
          final result = (await extractor.extractText(
            rawContent: 'file://$path',
            pickedFilePath: path,
            sourceType: SourceType.externalResource,
          )).data!;

          // `length()` is a stat and still works on the unreadable file; any
          // attempt to buffer the bytes would surface as file_unreadable.
          expect(
            result.extractionMethod,
            'file_too_large',
            reason: result.errorMessage,
          );
        } finally {
          await Process.run('chmod', ['644', path]);
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  group('DocumentExtractor chapter heading detection', () {
    test('detects chapter heading with title in PDF text', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final textbookText =
          'Chapter 1 Introduction to Biology\n\n'
          'This chapter covers cell biology fundamentals.\n\n'
          'Section 1.1 The Scientific Method\n\n'
          'The scientific method is a systematic approach.';

      final resultOutcome = await extractor.extractText(
        rawContent: textbookText,
        sourceType: SourceType.pdf,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.chunks, isNotEmpty);
      expect(result.chunks.first.heading, 'Chapter 1 Introduction to Biology');
    });

    test('detects chapter heading without title', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final textbookText =
          'Chapter 1\n\n'
          'Content of the first chapter in the textbook.';

      final resultOutcome = await extractor.extractText(
        rawContent: textbookText,
        sourceType: SourceType.pdf,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.chunks, isNotEmpty);
      expect(result.chunks.first.heading, 'Chapter 1');
    });

    test('detects section heading with sub-number', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final textbookText =
          'Section 2.3 The Cell Structure\n\n'
          'Cells have a nucleus and cytoplasm.';

      final resultOutcome = await extractor.extractText(
        rawContent: textbookText,
        sourceType: SourceType.pdf,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.chunks, isNotEmpty);
      expect(result.chunks.first.heading, 'Section 2.3 The Cell Structure');
    });

    test('detects case-insensitive Chapter heading', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final textbookText =
          'chapter 1 introduction\n\n'
          'Some content here.';

      final resultOutcome = await extractor.extractText(
        rawContent: textbookText,
        sourceType: SourceType.pdf,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.chunks, isNotEmpty);
      expect(result.chunks.first.heading, 'chapter 1 introduction');
    });

    test('detects numbered section heading (1.1 style)', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final textbookText =
          '1.1 The Scientific Method\n\n'
          'This section describes the scientific method in detail.';

      final resultOutcome = await extractor.extractText(
        rawContent: textbookText,
        sourceType: SourceType.pdf,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.chunks, isNotEmpty);
      expect(result.chunks.first.heading, '1.1 The Scientific Method');
    });

    test('ignores decimal value in prose as heading', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final textbookText =
          'The value of pi is 3.14 and is irrational.\n\n'
          'Some content here.';

      final resultOutcome = await extractor.extractText(
        rawContent: textbookText,
        sourceType: SourceType.pdf,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.chunks, isNotEmpty);
      // "3.14" starts mid-line, not at start of a paragraph, so should not be a heading
      expect(result.chunks.first.heading, isNull);
    });

    test('does not treat uncased-script lines as headings (#2592)', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      // None of these scripts has upper/lower case, so the old
      // `line == line.toUpperCase()` fallback labelled every short line a
      // heading.
      final text = 'これは日本語の普通の段落です。次の文も続きます。\n\n'
          '短い行\n\n'
          'مرحبا بالعالم هذا نص عادي';

      final outcome = await extractor.extractText(
        rawContent: text,
        sourceType: SourceType.pdf,
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(result.chunks, isNotEmpty);
      for (final chunk in result.chunks) {
        expect(chunk.heading, isNull, reason: 'chunk: ${chunk.text}');
      }
    });

    test('keeps a CJK chapter title that comes from document structure (#2592)',
        () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      // HTML headings survive as Markdown structure, and the chunker then
      // reads the CJK title as a heading without any locale keyword table.
      final structured = DocumentExtractor.stripHtmlToText(
        '<html><body><h1>第1章 導入</h1>'
        '<p>この章では基礎を学びます。</p></body></html>',
      );
      expect(structured, contains('# 第1章 導入'));

      final outcome = await extractor.extractText(
        rawContent: structured,
        sourceType: SourceType.pdf,
      );
      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;

      expect(result.chunks, isNotEmpty);
      expect(result.chunks.first.heading, '第1章 導入');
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

    test(
      'stripHtmlToText keeps short headings, list items and cells (#688)',
      () {
        final text = DocumentExtractor.stripHtmlToText(
          '<html><body><h2>Setup</h2><ul><li>Yes</li></ul>'
          '<table><tr><td>42</td></tr></table></body></html>',
        );

        expect(text, contains('Setup'));
        expect(text, contains('Yes'));
        expect(text, contains('42'));
      },
    );

    test('stripHtmlToText keeps words joined inside inline wrappers', () {
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body><div>Hello <b>bold</b> <span>note</span>!</div>'
        '</body></html>',
      );

      expect(text, contains('Hello'));
      expect(text, contains('bold'));
      expect(text, contains('note'));
    });

    test('stripHtmlToText separates blocks wrapped in an inline <a>', () {
      // HTML5 allows <a> to wrap flow content; its blocks must not be glued
      // into the surrounding run as one paragraph.
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body><div><a href="#"><h2>Title</h2><p>Link body</p></a>'
        '</div></body></html>',
      );

      expect(text, isNot(contains('TitleLink body')));
      expect(text, contains('Title'));
      expect(text, contains('Link body'));
      expect(text.indexOf('Title'), lessThan(text.indexOf('Link body')));
    });

    test('stripHtmlToText separates blocks wrapped in a <span>', () {
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body><div><span>before<p>inside</p>after</span></div>'
        '</body></html>',
      );

      expect(text, isNot(contains('beforeinsideafter')));
      expect(text, contains('before'));
      expect(text, contains('inside'));
      expect(text, contains('after'));
      expect(text.indexOf('before'), lessThan(text.indexOf('inside')));
      expect(text.indexOf('inside'), lessThan(text.indexOf('after')));
    });

    test('stripHtmlToText keeps <br> as a break in mixed content', () {
      // In the recursive path (a container with block siblings) a <br> still
      // separates the surrounding loose text into its own paragraph.
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body><div><p>head</p>alpha<br>beta</div></body></html>',
      );

      expect(text, 'head\n\nalpha\n\nbeta');
    });

    test('stripHtmlToText keeps the article when its id merely contains a '
        'boilerplate keyword (#1855)', () {
      const article = 'Photosynthesis converts sunlight into chemical energy '
          'stored as glucose inside chloroplasts of green plants.';
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body><div id="commentary"><p>$article</p></div></body></html>',
      );

      expect(text, contains('Photosynthesis'));
    });

    test('stripHtmlToText still drops a comments block next to real content '
        '(#1855)', () {
      const article = 'Kinematics describes motion using displacement, '
          'velocity and acceleration vectors measured relative to a frame.';
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body>'
        '<article><p>$article</p></article>'
        '<div class="comments">'
        '<p>Great article, thanks for sharing it with everyone here.</p>'
        '</div></body></html>',
      );

      expect(text, contains('Kinematics'));
      expect(text, isNot(contains('Great article')));
    });

    test('stripHtmlToText keeps heading structure as Markdown (#2592)', () {
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body><h2>第2章</h2><p>Body text.</p></body></html>',
      );

      expect(text, contains('## 第2章'));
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
    Archive archiveWithParts(
      String prefix,
      int count,
      String Function(int i) xmlFor,
    ) {
      final archive = Archive();
      for (var i = 1; i <= count; i++) {
        final xml = xmlFor(i);
        archive.addFile(
          ArchiveFile('$prefix$i.xml', xml.length, utf8.encode(xml)),
        );
      }
      return archive;
    }

    Future<String> extractZipFromTemp(Archive archive, String fileName) async {
      final dir = await Directory.systemTemp.createTemp('sk_ooxml');
      try {
        final path = '${dir.path}/$fileName';
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;
        return result.text;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('extracts pptx slides in numeric order with 10+ slides', () async {
      final archive = archiveWithParts(
        'ppt/slides/slide',
        12,
        (i) =>
            '<p:sld xmlns:p="p" xmlns:a="a">'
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
        expect(
          index,
          greaterThan(lastIndex),
          reason: '$marker is out of order in:\n$text',
        );
        lastIndex = index;
      }
    });

    group('charts and SmartArt (#2330)', () {
      const relationships =
          'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
      const chart = '<c:chartSpace xmlns:c="c" xmlns:a="a"><c:chart>'
          '<c:title><c:tx><c:rich><a:p><a:r><a:t>Energy </a:t></a:r>'
          '<a:r><a:t>by source</a:t></a:r></a:p></c:rich></c:tx></c:title>'
          '<c:plotArea><c:ser>'
          '<c:tx><c:strRef><c:f>Sheet1!B1</c:f><c:strCache>'
          '<c:pt idx="0"><c:v>Year 2025</c:v></c:pt></c:strCache></c:strRef></c:tx>'
          '<c:cat><c:strRef><c:strCache><c:pt idx="0"><c:v>Solar</c:v></c:pt>'
          '<c:pt idx="1"><c:v>Wind</c:v></c:pt></c:strCache></c:strRef></c:cat>'
          '<c:val><c:numRef><c:numCache><c:pt idx="0"><c:v>41.7</c:v></c:pt>'
          '</c:numCache></c:numRef></c:val>'
          '</c:ser></c:plotArea></c:chart></c:chartSpace>';
      const diagram = '<dgm:dataModel xmlns:dgm="d" xmlns:a="a"><dgm:ptLst>'
          '<dgm:pt><dgm:t><a:p><a:r><a:t>Evaporation</a:t></a:r></a:p></dgm:t>'
          '</dgm:pt><dgm:pt><dgm:t><a:p><a:r><a:t>Condensation</a:t></a:r>'
          '</a:p></dgm:t></dgm:pt></dgm:ptLst></dgm:dataModel>';

      void add(Archive archive, String name, String xml) {
        final bytes = utf8.encode(xml);
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      }

      String rels(Map<String, (String, String)> entries) => '<Relationships>'
          '${entries.entries.map((e) => '<Relationship Id="${e.key}" '
              'Type="$relationships/${e.value.$1}" '
              'Target="${e.value.$2}"/>').join()}'
          '</Relationships>';

      test('PPTX keeps their text with the slide that shows them', () async {
        final archive = Archive();
        const chartFrame = '<c:chart xmlns:c="c" r:id="rId2"/>';
        add(
          archive,
          'ppt/slides/slide1.xml',
          '<p:sld xmlns:p="p" xmlns:a="a" xmlns:r="r">'
              '<a:t>FIRST</a:t>$chartFrame'
              '<dgm:relIds xmlns:dgm="d" r:dm="rId3" r:lo="rId4"/></p:sld>',
        );
        add(
          archive,
          'ppt/slides/slide2.xml',
          '<p:sld xmlns:p="p" xmlns:a="a" xmlns:r="r">'
              '<a:t>SECOND</a:t>$chartFrame</p:sld>',
        );
        for (final slide in [1, 2]) {
          add(
            archive,
            'ppt/slides/_rels/slide$slide.xml.rels',
            rels({
              'rId2': ('chart', '../charts/chart1.xml'),
              'rId3': ('diagramData', '../diagrams/data1.xml'),
              'rId4': ('diagramLayout', '../diagrams/layout1.xml'),
            }),
          );
        }
        add(archive, 'ppt/charts/chart1.xml', chart);
        add(archive, 'ppt/diagrams/data1.xml', diagram);

        final text = await extractZipFromTemp(archive, 'deck.pptx');

        final lines = text.split('\n').map((l) => l.trim()).toList();
        expect(lines, [
          'FIRST',
          'Energy by source',
          'Year 2025',
          'Solar',
          'Wind',
          'Evaporation',
          'Condensation',
          '---',
          'SECOND',
          '---',
        ]);
      });

      test('a damaged chart part loses only its own text', () async {
        final archive = Archive();
        add(
          archive,
          'ppt/slides/slide1.xml',
          '<p:sld xmlns:p="p" xmlns:a="a" xmlns:r="r"><a:t>FIRST</a:t>'
              '<c:chart xmlns:c="c" r:id="rId2"/>'
              '<dgm:relIds xmlns:dgm="d" r:dm="rId3"/></p:sld>',
        );
        add(
          archive,
          'ppt/slides/_rels/slide1.xml.rels',
          rels({
            'rId2': ('chart', '/ppt/charts/chart1.xml'),
            'rId3': ('diagramData', '/ppt/diagrams/data1.xml'),
          }),
        );
        add(archive, 'ppt/charts/chart1.xml', '<c:chartSpace');
        add(archive, 'ppt/diagrams/data1.xml', diagram);

        final text = await extractZipFromTemp(archive, 'deck.pptx');

        expect(text, contains('FIRST'));
        expect(text, contains('Evaporation'));
      });

      test('DOCX appends their text after the body', () async {
        final archive = Archive();
        add(
          archive,
          'word/document.xml',
          '<w:document xmlns:w="w" xmlns:r="r"><w:body>'
              '<w:p><w:r><w:t>Body text</w:t></w:r></w:p>'
              '<w:p><w:r><w:drawing><c:chart xmlns:c="c" r:id="rId7"/>'
              '</w:drawing></w:r></w:p></w:body></w:document>',
        );
        add(
          archive,
          'word/_rels/document.xml.rels',
          rels({'rId7': ('chart', 'charts/chart1.xml')}),
        );
        add(archive, 'word/charts/chart1.xml', chart);

        final text = await extractZipFromTemp(archive, 'report.docx');

        expect(text, startsWith('Body text'));
        expect(text, endsWith('Energy by source\nYear 2025\nSolar\nWind'));
      });
    });

    test('extracts pptx slides in presentation order, not part order', () async {
      // #4119: PowerPoint keeps part names stable when slides are moved, so
      // slide1/2/3 is creation order; sldIdLst is what the student sees.
      final archive = Archive();
      void addTextPart(String name, String xml) {
        archive.addFile(ArchiveFile(name, xml.length, utf8.encode(xml)));
      }

      for (final index in [1, 2, 3]) {
        addTextPart(
          'ppt/slides/slide$index.xml',
          '<p:sld xmlns:p="p" xmlns:a="a">'
              '<p:sp><a:t>SLIDE-$index</a:t></p:sp></p:sld>',
        );
      }
      addTextPart(
        'ppt/presentation.xml',
        '<p:presentation xmlns:p="p" xmlns:r="r"><p:sldIdLst>'
            '<p:sldId id="256" r:id="rId3"/>'
            '<p:sldId id="257" r:id="rId1"/>'
            '<p:sldId id="258" r:id="rId2"/>'
            '</p:sldIdLst></p:presentation>',
      );
      addTextPart(
        'ppt/_rels/presentation.xml.rels',
        '<Relationships xmlns="r">'
            '<Relationship Id="rId1" Target="slides/slide1.xml"/>'
            '<Relationship Id="rId2" Target="slides/slide2.xml"/>'
            '<Relationship Id="rId3" Target="slides/slide3.xml"/>'
            '</Relationships>',
      );

      final text = await extractZipFromTemp(archive, 'deck.pptx');

      expect(text.indexOf('SLIDE-3'), lessThan(text.indexOf('SLIDE-1')));
      expect(text.indexOf('SLIDE-1'), lessThan(text.indexOf('SLIDE-2')));
    });

    test(
      'extracts pptx slides in numeric order when presentation.xml is '
      'malformed',
      () async {
        final archive = archiveWithParts(
          'ppt/slides/slide',
          12,
          (i) =>
              '<p:sld xmlns:p="p" xmlns:a="a">'
              '<p:sp><a:t>SLIDE-${i.toString().padLeft(2, '0')}</a:t>'
              '</p:sp></p:sld>',
        );
        final broken = utf8.encode('<p:presentation><p:sldIdLst>');
        archive.addFile(
          ArchiveFile('ppt/presentation.xml', broken.length, broken),
        );
        final rels = utf8.encode(
          '<Relationships xmlns="r">'
          '<Relationship Id="rId1" Target="slides/slide1.xml"/>'
          '</Relationships>',
        );
        archive.addFile(
          ArchiveFile(
            'ppt/_rels/presentation.xml.rels',
            rels.length,
            rels,
          ),
        );

        final text = await extractZipFromTemp(archive, 'deck.pptx');

        var lastIndex = -1;
        for (var i = 1; i <= 12; i++) {
          final marker = 'SLIDE-${i.toString().padLeft(2, '0')}';
          final index = text.indexOf(marker);
          expect(
            index,
            greaterThan(lastIndex),
            reason: '$marker is out of order in:\n$text',
          );
          lastIndex = index;
        }
      },
    );

    test('extracts xlsx sheets in numeric order with 10+ sheets', () async {
      final archive = archiveWithParts(
        'xl/worksheets/sheet',
        12,
        (i) =>
            '<worksheet><sheetData><row><c><v>$i</v></c></row>'
            '</sheetData></worksheet>',
      );

      final text = await extractZipFromTemp(archive, 'book.xlsx');

      final lines = text.split('\n').where((l) => l.trim().isNotEmpty).toList();
      expect(lines, [
        '1',
        '2',
        '3',
        '4',
        '5',
        '6',
        '7',
        '8',
        '9',
        '10',
        '11',
        '12',
      ]);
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

      final resultOutcome = await extractor.extractText(
        rawContent: 'https://example.com/lecture-notes',
        sourceType: SourceType.lectureNotes,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'web_no_content');
      expect(result.errorMessage, isNotNull);
    });

    test('returns error for external resource with bare URL', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'http://example.com/resource',
        sourceType: SourceType.externalResource,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'web_no_content');
      expect(result.errorMessage, isNotNull);
    });

    test('notes that open with a link are material, not a URL (#4241)',
        () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );
      const link = 'https://en.wikipedia.org/wiki/Photosynthesis';
      for (final type in [
        SourceType.externalResource,
        SourceType.lectureNotes,
        SourceType.webPage,
        SourceType.document,
      ]) {
        for (final notes in [
          '$link\n\nPhotosynthesis converts light energy.',
          '$link explains how plants convert light energy.',
        ]) {
          final result = (await extractor.extractText(
            rawContent: notes,
            sourceType: type,
          )).data!;
          expect(result.isError, isFalse, reason: '$type: $notes');
          expect(result.text, notes, reason: '$type');
        }

        final bare = (await extractor.extractText(
          rawContent: '  $link\n',
          sourceType: type,
        )).data!;
        expect(bare.isError, isTrue, reason: '$type');
        expect(bare.text, isEmpty);
        expect(
          bare.extractionMethod,
          type == SourceType.document
              ? 'pdf_url_unsupported'
              : 'web_no_content',
        );
      }
    });

    test('returns error for web page with bare URL', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'https://example.com/article',
        sourceType: SourceType.webPage,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'web_no_content');
      expect(result.errorMessage, isNotNull);
    });

    test('returns error for pdf URL instead of persisting it as text (#496)',
        () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'https://example.com/notes.pdf',
        sourceType: SourceType.pdf,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      // Master's #1393 URL guard owns this rejection; #496 only requires
      // that the URL itself is never persisted as extracted text.
      expect(result.extractionMethod, 'pdf_url_unsupported');
    });

    test('returns error for document URL instead of persisting it (#496)',
        () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'https://example.com/notes.docx',
        sourceType: SourceType.document,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'pdf_url_unsupported');
    });

    test('returns error for YouTube video URL', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        sourceType: SourceType.video,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'youtube_transcript_missing');
      expect(result.errorMessage, isNotNull);
    });

    test('invalid YouTube URL reports invalid URL, not missing ASR (#1101)',
        () async {
      final extractor = buildExtractorWithTranscription(
        const TranscriptionResult(
          text: '',
          extractionMethod: 'youtube_invalid_url',
        ),
        asrEngine: FakeAsrEngine(available: true),
      );

      final result = (await extractor.extractText(
        rawContent: 'https://youtube.com/',
        sourceType: SourceType.video,
      )).data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'youtube_invalid_url');
      expect(result.errorMessage, contains('Invalid YouTube URL'));
      expect(result.errorMessage, isNot(contains('no offline ASR')));
    });

    test('YouTube captions-required failure explains the configured ASR '
        'engine instead of claiming it is missing (#1101)', () async {
      // The pipeline returns this exact typed failure for a caption-less
      // YouTube video when an ASR engine is configured.
      final extractor = buildExtractorWithTranscription(
        const TranscriptionResult(
          text: '',
          extractionMethod: 'youtube_captions_required',
          failure: TranscriptionFailure(
            TranscriptionErrorCode.youtubeNoCaptions,
          ),
        ),
        asrEngine: FakeAsrEngine(available: true),
      );

      final result = (await extractor.extractText(
        rawContent: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        sourceType: SourceType.video,
      )).data!;

      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'youtube_captions_required');
      expect(result.errorMessage, contains('ASR engine is configured'));
      expect(result.errorMessage, isNot(contains('no offline ASR')));
    });

    test('returns error for non-YouTube video URL', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'https://example.com/video.mp4',
        sourceType: SourceType.video,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'video_transcript_missing');
      expect(result.errorMessage, isNotNull);
    });

    test('returns error for non-URL video input without transcript', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'file:///path/to/video.mp4',
        pickedFilePath: '/path/to/video.mp4',
        sourceType: SourceType.video,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'video_no_content');
      expect(result.errorMessage, isNotNull);
    });

    test('returns error for audio URL', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'https://example.com/audio.mp3',
        sourceType: SourceType.audio,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'audio_transcript_missing');
      expect(result.errorMessage, isNotNull);
    });

    test('returns error for non-URL audio input without transcript', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'file:///path/to/audio.mp3',
        pickedFilePath: '/path/to/audio.mp3',
        sourceType: SourceType.audio,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'audio_no_content');
      expect(result.errorMessage, isNotNull);
    });

    test(
      'propagates transcription error instead of falling back to URL',
      () async {
        final extractor = buildExtractorWithTranscription(
          const TranscriptionResult(
            text: '',
            extractionMethod: 'transcription_llm_failed',
            failure: TranscriptionFailure(TranscriptionErrorCode.llmFailed),
          ),
        );

        final resultOutcome = await extractor.extractText(
          rawContent: 'https://example.com/video.mp4',
          sourceType: SourceType.video,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'transcription_llm_failed');
        // The data-layer code is localized at the document-extractor boundary.
        expect(
          result.errorMessage,
          'The transcription service failed. Try again later.',
        );
      },
    );

    test('falls back to English for an unsupported locale', () async {
      final extractor = DocumentExtractor(
        modelId: 'm',
        localeName: 'fr',
        ocrExtractor: FakeOcrExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        ),
        pdfExtractor: FakePdfExtractor(),
        transcriptionExtractor: ConfigurableTranscriptionExtractor(
          const TranscriptionResult(
            text: '',
            extractionMethod: 'transcription_llm_failed',
            failure: TranscriptionFailure(TranscriptionErrorCode.llmFailed),
          ),
        ),
      );

      final result = (await extractor.extractText(
        rawContent: 'https://example.com/video.mp4',
        sourceType: SourceType.video,
      )).data!;

      expect(result.isError, isTrue);
      expect(
        result.errorMessage,
        'The transcription service failed. Try again later.',
      );
    });

    test('propagates an audio transcription failure to the boundary', () async {
      final extractor = buildExtractorWithTranscription(
        const TranscriptionResult(
          text: '',
          extractionMethod: 'whisper_api_error',
          failure: TranscriptionFailure(
            TranscriptionErrorCode.asrHttpError,
            params: {'statusCode': 429},
          ),
        ),
      );

      final result = (await extractor.extractText(
        rawContent: 'https://example.com/audio.mp3',
        sourceType: SourceType.audio,
      )).data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'whisper_api_error');
      expect(
        result.errorMessage,
        'The transcription service failed. Try again later.',
      );
    });

    test(
      'uses transcription text when available, ignoring URL format',
      () async {
        final extractor = buildExtractorWithTranscription(
          const TranscriptionResult(
            text: 'Real transcript content from the video',
            extractionMethod: 'transcribed_llm',
          ),
        );

        final resultOutcome = await extractor.extractText(
          rawContent: 'https://example.com/video.mp4',
          sourceType: SourceType.video,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        expect(result.isError, isFalse);
        expect(result.text, 'Real transcript content from the video');
        expect(result.extractionMethod, 'transcribed_llm');
      },
    );

    test('video uses injected transcription pipeline success', () async {
      final extractor = buildExtractorWithPipeline(
        Result.success(
          const TranscriptionResult(
            text: 'Pipeline video transcript',
            extractionMethod: 'chunked_asr',
          ),
        ),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'file:///tmp/clip.mp4',
        pickedFilePath: '/tmp/clip.mp4',
        sourceType: SourceType.video,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isFalse);
      expect(result.text, 'Pipeline video transcript');
      expect(result.extractionMethod, 'chunked_asr');
    });

    test('video surfaces transcription pipeline failure', () async {
      final extractor = buildExtractorWithPipeline(
        Result.failure('pipeline exploded'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'file:///tmp/clip.mp4',
        pickedFilePath: '/tmp/clip.mp4',
        sourceType: SourceType.video,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'video_transcription_failed');
      expect(result.errorMessage, contains('pipeline exploded'));
    });

    test('audio uses injected transcription pipeline success', () async {
      final extractor = buildExtractorWithPipeline(
        Result.success(
          const TranscriptionResult(
            text: 'Pipeline audio transcript',
            extractionMethod: 'chunked_asr',
          ),
        ),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'file:///tmp/audio.mp3',
        pickedFilePath: '/tmp/audio.mp3',
        sourceType: SourceType.audio,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isFalse);
      expect(result.text, 'Pipeline audio transcript');
      expect(result.extractionMethod, 'chunked_asr');
    });

    test('audio surfaces transcription pipeline failure', () async {
      final extractor = buildExtractorWithPipeline(
        Result.failure('pipeline exploded'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'file:///tmp/audio.mp3',
        pickedFilePath: '/tmp/audio.mp3',
        sourceType: SourceType.audio,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'audio_transcription_failed');
      expect(result.errorMessage, contains('pipeline exploded'));
    });

    test('keeps a partial transcript and surfaces the ASR failure as a warning (#2147)',
        () async {
      const failure = TranscriptionFailure(
        TranscriptionErrorCode.chunkedAsrPartial,
        params: {'failedChunks': 1, 'totalChunks': 3, 'statusCode': 429},
      );
      final extractor = buildExtractorWithTranscription(
        const TranscriptionResult(
          text: 'Partial transcript from the recording',
          extractionMethod: 'chunked_asr_partial',
          failure: failure,
        ),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'https://example.com/audio.mp3',
        sourceType: SourceType.audio,
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      // The text is kept instead of being turned into an error...
      expect(result.isError, isFalse);
      expect(result.text, 'Partial transcript from the recording');
      expect(result.extractionMethod, 'chunked_asr_partial');
      // ...but the failed chunk is not silently discarded.
      expect(result.warnings, hasLength(1));
      expect(result.warnings.single, isNotEmpty);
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
        PdfPageImage(
          pageNumber: 2,
          bytes: Uint8List.fromList([1, 2, 3]),
          name: 'fig2',
        ),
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
        PdfPageImage(pageNumber: 1, bytes: Uint8List.fromList([1]), name: null),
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
        DocumentExtractor.figureFromArchiveAsset(archive, 'nonexistent.png'),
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
      archive.addFile(
        ArchiveFile('media/image1.png', pngBytes.length, pngBytes),
      );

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
      final text =
          'Content here\n\n'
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
        pages: const [
          PdfPageText(pageNumber: 1, text: 'Some text', charCount: 9),
          PdfPageText(pageNumber: 2, text: '', charCount: 0),
          PdfPageText(pageNumber: 3, text: 'A chart', charCount: 7),
        ],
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
        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$filePath',
          pickedFilePath: filePath,
          sourceType: SourceType.pdf,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        expect(result.isError, isFalse);
        expect(result.toMetaJson()['pagesWithoutText'], [2]);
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
      final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      final extractor = DocumentExtractor(
        modelId: 'm',
        localeName: 'en',
        ocrExtractor: FakeOcrExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        ),
        pdfExtractor: ConfigurablePdfExtractor(
          PdfExtractionResult(
            text: 'a' * (DocumentExtractor.maxCharsPerSource + 100),
            extractionMethod: 'pdf_text',
            pageCount: 1,
            images: [
              PdfPageImage(
                pageNumber: 1,
                bytes: jpegBytes,
                filter: 'DCTDecode',
                name: 'Figure 1',
              ),
            ],
          ),
        ),
        transcriptionExtractor: FakeTranscriptionExtractor(),
      );
      final dir = await Directory.systemTemp.createTemp('sk_pdf_long');
      addTearDown(() => dir.delete(recursive: true));
      final filePath = '${dir.path}/doc.pdf';
      await File(filePath).writeAsBytes([0x25, 0x50, 0x44, 0x46]);

      final outcome = await extractor.extractText(
        rawContent: 'file://$filePath',
        pickedFilePath: filePath,
        sourceType: SourceType.pdf,
      );

      expect(outcome.isSuccess, isTrue);
      final result = outcome.data!;
      expect(result.truncated, isTrue);
      expect(result.text, hasLength(DocumentExtractor.maxCharsPerSource));
      expect(result.figures.single.pageNumber, 1);
      expect(result.figures.single.mimeType, 'image/jpeg');
      expect(result.figures.single.bytes, jpegBytes);
    });
  });

  group('DocumentExtractor DOCX walker/tab-br/truncation (#689, #690, #691)', () {
    Future<String> extractDocx(String bodyXml) async {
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
      final dir = await Directory.systemTemp.createTemp('sk_docx_689');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/test.docx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;
        expect(result.isError, isFalse, reason: result.errorMessage);
        return result.text;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('Heading N paragraph styles become Markdown headings (#2592)',
        () async {
      final text = await extractDocx(
        '<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr>'
        '<w:r><w:t>第1章 導入</w:t></w:r></w:p>'
        '<w:p><w:r><w:t>Body paragraph.</w:t></w:r></w:p>',
      );

      expect(text, contains('# 第1章 導入'));
      expect(text, contains('Body paragraph.'));
    });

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

    test('extracts mc:AlternateContent text box text once (#1856)', () async {
      final text = await extractDocx(
        '<w:p><w:r><w:t>Before</w:t></w:r></w:p>'
        '<w:p><w:r><mc:AlternateContent xmlns:mc="urn:mc">'
        '<mc:Choice Requires="wps"><w:drawing><w:txbxContent>'
        '<w:p><w:r><w:t>BoxText</w:t></w:r></w:p>'
        '</w:txbxContent></w:drawing></mc:Choice>'
        '<mc:Fallback><w:pict><w:txbxContent>'
        '<w:p><w:r><w:t>BoxText</w:t></w:r></w:p>'
        '</w:txbxContent></w:pict></mc:Fallback>'
        '</mc:AlternateContent></w:r></w:p>',
      );

      expect(text, contains('Before'));
      expect('BoxText'.allMatches(text).length, 1, reason: text);
    });

    test('extracts moved text once from w:moveTo, not w:moveFrom (#1856)',
        () async {
      final text = await extractDocx(
        '<w:p><w:moveFrom><w:r><w:t>MovedText</w:t></w:r></w:moveFrom>'
        '<w:moveTo><w:r><w:t>MovedText</w:t></w:r></w:moveTo></w:p>',
      );

      expect('MovedText'.allMatches(text).length, 1, reason: text);
    });

    test('extracts a block-level mc:AlternateContent paragraph once (#1856)',
        () async {
      final text = await extractDocx(
        '<mc:AlternateContent xmlns:mc="urn:mc">'
        '<mc:Choice Requires="wps">'
        '<w:p><w:r><w:t>BlockText</w:t></w:r></w:p></mc:Choice>'
        '<mc:Fallback>'
        '<w:p><w:r><w:t>BlockText</w:t></w:r></w:p></mc:Fallback>'
        '</mc:AlternateContent>',
      );

      expect('BlockText'.allMatches(text).length, 1, reason: text);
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
        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$filePath',
          pickedFilePath: filePath,
          sourceType: SourceType.pdf,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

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
    test(
      'extracts DOCX embedded image as figure and strips [img:] placeholders',
      () async {
        final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
        final archive = Archive()
          ..addFile(
            ArchiveFile(
              'word/document.xml',
              utf8
                  .encode(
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
                  )
                  .length,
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
            ),
          )
          ..addFile(
            ArchiveFile(
              'word/_rels/document.xml.rels',
              utf8
                  .encode(
                    '<Relationships xmlns="r">'
                    '<Relationship Id="rId1" Type="image" Target="media/image1.png"/>'
                    '</Relationships>',
                  )
                  .length,
              utf8.encode(
                '<Relationships xmlns="r">'
                '<Relationship Id="rId1" Type="image" Target="media/image1.png"/>'
                '</Relationships>',
              ),
            ),
          )
          ..addFile(
            ArchiveFile('word/media/image1.png', pngBytes.length, pngBytes),
          );

        final dir = await Directory.systemTemp.createTemp('sk_docx_figure');
        try {
          final zipBytes = ZipEncoder().encode(archive);
          expect(zipBytes, isNotNull);
          final path = '${dir.path}/test.docx';
          await File(path).writeAsBytes(zipBytes!);

          final extractor = buildExtractor(
            const OcrExtractionResult(text: '', extractionMethod: 'x'),
          );

          final resultOutcome = await extractor.extractText(
            rawContent: 'file://$path',
            pickedFilePath: path,
            sourceType: SourceType.document,
          );
          expect(resultOutcome.isSuccess, isTrue);
          final result = resultOutcome.data!;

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
      },
    );

    test('image-only DOCX fails extraction and keeps its figures', () async {
      final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      final documentXml =
          '<w:document xmlns:w="w" xmlns:r="r" xmlns:a="a" xmlns:wp="wp">'
          '<w:body>'
          '<w:p><w:r><w:drawing><wp:inline>'
          '<a:blip r:embed="rId1"/>'
          '</wp:inline></w:drawing></w:r></w:p>'
          '</w:body>'
          '</w:document>';
      final relsXml =
          '<Relationships xmlns="r">'
          '<Relationship Id="rId1" Type="image" Target="media/image1.png"/>'
          '</Relationships>';
      final archive = Archive()
        ..addFile(
          ArchiveFile(
            'word/document.xml',
            documentXml.length,
            utf8.encode(documentXml),
          ),
        )
        ..addFile(
          ArchiveFile(
            'word/_rels/document.xml.rels',
            relsXml.length,
            utf8.encode(relsXml),
          ),
        )
        ..addFile(
          ArchiveFile('word/media/image1.png', pngBytes.length, pngBytes),
        );

      final dir = await Directory.systemTemp.createTemp('sk_docx_img_only');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/image_only.docx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );

        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        // A figures-only office document is not a successful text
        // extraction (#3712): success with empty text made the pipeline
        // classify/chunk the `file://` URI instead.
        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.chunks, isEmpty);
        expect(result.extractionMethod, 'docx_figures_only');
        expect(result.figures.length, 1);
        expect(result.figures[0].mimeType, 'image/png');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    void addTextFile(Archive archive, String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    Future<ExtractionResult> extractPptx(Archive archive) async {
      final dir = await Directory.systemTemp.createTemp('sk_pptx_figure');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/deck.pptx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final outcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(outcome.isSuccess, isTrue);
        return outcome.data!;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('extracts PPTX embedded image with page number from slide', () async {
      final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      final archive = Archive();
      addTextFile(
        archive,
        'ppt/slides/slide1.xml',
        '<p:sld xmlns:p="p" xmlns:a="a">'
            '<p:sp><a:t>Slide 1 text</a:t></p:sp>'
            '<p:pic><a:blip r:embed="rId2"/></p:pic>'
            '</p:sld>',
      );
      // Decoy: relationship ids in presentation.xml.rels are scoped to the
      // presentation part and must never resolve a slide's rId (#1905).
      addTextFile(
        archive,
        'ppt/_rels/presentation.xml.rels',
        '<Relationships xmlns="r">'
            '<Relationship Id="rId2" Type="theme" Target="theme/theme1.xml"/>'
            '</Relationships>',
      );
      // Spec-conformant: the slide's own relationship part, with a target
      // relative to ppt/slides/ (../media/...).
      addTextFile(
        archive,
        'ppt/slides/_rels/slide1.xml.rels',
        '<Relationships xmlns="r">'
            '<Relationship Id="rId2" Type="image" Target="../media/image1.jpeg"/>'
            '</Relationships>',
      );
      addTextFile(archive, 'ppt/theme/theme1.xml', '<theme/>');
      archive.addFile(
        ArchiveFile('ppt/media/image1.jpeg', jpegBytes.length, jpegBytes),
      );

      final result = await extractPptx(archive);

      expect(result.isError, isFalse);
      expect(result.figures.length, 1);
      expect(result.figures[0].pageNumber, 1);
      expect(result.figures[0].source, 'office');
      expect(result.figures[0].bytes, jpegBytes);
      expect(result.figures[0].mimeType, 'image/jpeg');
    });

    test('PPTX slide rel targeting a non-image part yields no figure', () async {
      final archive = Archive();
      addTextFile(
        archive,
        'ppt/slides/slide1.xml',
        '<p:sld xmlns:p="p" xmlns:a="a">'
            '<p:sp><a:t>Slide with a theme rel</a:t></p:sp>'
            '<p:pic><a:blip r:embed="rId3"/></p:pic>'
            '</p:sld>',
      );
      addTextFile(
        archive,
        'ppt/slides/_rels/slide1.xml.rels',
        '<Relationships xmlns="r">'
            '<Relationship Id="rId3" Type="theme" Target="../theme/theme1.xml"/>'
            '</Relationships>',
      );
      addTextFile(
        archive,
        'ppt/theme/theme1.xml',
        '<theme>not an image</theme>',
      );

      final result = await extractPptx(archive);

      expect(result.isError, isFalse);
      expect(result.figures, isEmpty);
      expect(result.text, contains('Slide with a theme rel'));
    });

    test('PPTX slide rel with an absolute target resolves to a figure', () async {
      final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      final archive = Archive();
      addTextFile(
        archive,
        'ppt/slides/slide1.xml',
        '<p:sld xmlns:p="p" xmlns:a="a">'
            '<p:sp><a:t>Slide with absolute image target</a:t></p:sp>'
            '<p:pic><a:blip r:embed="rId4"/></p:pic>'
            '</p:sld>',
      );
      addTextFile(
        archive,
        'ppt/slides/_rels/slide1.xml.rels',
        '<Relationships xmlns="r">'
            '<Relationship Id="rId4" Type="image" Target="/ppt/media/image2.jpeg"/>'
            '</Relationships>',
      );
      archive.addFile(
        ArchiveFile('ppt/media/image2.jpeg', jpegBytes.length, jpegBytes),
      );

      final result = await extractPptx(archive);

      expect(result.isError, isFalse);
      expect(result.figures.length, 1);
      expect(result.figures[0].bytes, jpegBytes);
      expect(result.text, contains('Slide with absolute image target'));
    });

    test('PPTX presentation order drives text, figures, pages and captions', () async {
      // #4119: slides named 1/2/3 are presented 3,1,2. Every slide reuses the
      // same slide-local relationship id, so the image must resolve against
      // each slide's own rels, and page numbers/captions must follow the
      // presentation order rather than the part names.
      final imageBytes = <int, Uint8List>{
        1: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1]),
        2: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 2]),
        3: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 3]),
      };
      final archive = Archive();
      for (final index in [1, 2, 3]) {
        addTextFile(
          archive,
          'ppt/slides/slide$index.xml',
          '<p:sld xmlns:p="p" xmlns:a="a">'
              '<p:sp><a:t>SLIDE-$index</a:t></p:sp>'
              '<p:pic><a:blip r:embed="rId2"/></p:pic>'
              '</p:sld>',
        );
        addTextFile(
          archive,
          'ppt/slides/_rels/slide$index.xml.rels',
          '<Relationships xmlns="r">'
              '<Relationship Id="rId2" Type="image" '
              'Target="../media/image$index.jpeg"/>'
              '</Relationships>',
        );
        final bytes = imageBytes[index]!;
        archive.addFile(ArchiveFile('ppt/media/image$index.jpeg', bytes.length, bytes));
      }
      addTextFile(
        archive,
        'ppt/presentation.xml',
        '<p:presentation xmlns:p="p" xmlns:r="r"><p:sldIdLst>'
            '<p:sldId id="256" r:id="rId3"/>'
            '<p:sldId id="257" r:id="rId1"/>'
            '<p:sldId id="258" r:id="rId2"/>'
            '</p:sldIdLst></p:presentation>',
      );
      addTextFile(
        archive,
        'ppt/_rels/presentation.xml.rels',
        '<Relationships xmlns="r">'
            '<Relationship Id="rId1" Target="slides/slide1.xml"/>'
            '<Relationship Id="rId2" Target="slides/slide2.xml"/>'
            '<Relationship Id="rId3" Target="slides/slide3.xml"/>'
            '</Relationships>',
      );

      final result = await extractPptx(archive);

      expect(result.isError, isFalse);
      expect(result.text.indexOf('SLIDE-3'), lessThan(result.text.indexOf('SLIDE-1')));
      expect(result.text.indexOf('SLIDE-1'), lessThan(result.text.indexOf('SLIDE-2')));
      expect(result.figures.length, 3);
      expect(result.figures[0].bytes, orderedEquals(imageBytes[3]!));
      expect(result.figures[1].bytes, orderedEquals(imageBytes[1]!));
      expect(result.figures[2].bytes, orderedEquals(imageBytes[2]!));
      expect(result.figures.map((f) => f.pageNumber), [1, 2, 3]);
      expect(result.figures.map((f) => f.caption), [
        'Figure (PPTX slide 1)',
        'Figure (PPTX slide 2)',
        'Figure (PPTX slide 3)',
      ]);
    });
  });

  group('DocumentExtractor ODT text completeness (#686, #687)', () {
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
      final dir = await Directory.systemTemp.createTemp('sk_odt');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/doc.odt';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;
        expect(result.isError, isFalse, reason: result.errorMessage);
        return result;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    Future<String> extractOdt(String officeBodyXml) async =>
        (await extractOdtResult(officeBodyXml)).text;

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
    test('bounds huge text:s space runs and truncates (#1098)', () async {
      final result = await extractOdtResult(
        '<text:p>Before<text:s text:c="100000000"/>After</text:p>',
      );

      expect(result.isError, isFalse);
      expect(result.truncated, isTrue);
      expect(result.truncationNote, contains('truncated'));
      expect(result.text.length,
          lessThanOrEqualTo(DocumentExtractor.maxCharsPerSource));
      expect(result.text, startsWith('Before'));
    });

    test('bounds huge repeated table cells and truncates (#1098)', () async {
      final result = await extractOdtResult(
        '<table:table>'
        '<table:table-row>'
        '<table:table-cell table:number-columns-repeated="100000000">'
        '<text:p>x</text:p>'
        '</table:table-cell>'
        '</table:table-row>'
        '</table:table>',
      );

      expect(result.isError, isFalse);
      expect(result.truncated, isTrue);
      expect(result.truncationNote, contains('truncated'));
      expect(result.text.length,
          lessThanOrEqualTo(DocumentExtractor.maxCharsPerSource));
      expect(result.text, contains('x'));
    });

    test('keeps modest space runs and repeated cells (#1098)', () async {
      final text = await extractOdt(
        '<text:p>a<text:s text:c="3"/>b</text:p>'
        '<table:table>'
        '<table:table-row>'
        '<table:table-cell table:number-columns-repeated="3">'
        '<text:p>A</text:p></table:table-cell>'
        '<table:table-cell><text:p>B</text:p></table:table-cell>'
        '</table:table-row>'
        '</table:table>',
      );

      expect(text, contains('a   b'));
      expect(text, contains('| A | A | A | B |'));
    });
  });

  group('DocumentExtractor PDF page spans (#1097)', () {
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

      // The ConfigurablePdfExtractor is only reached through the file://
      // path, so create a dummy file whose existence gates entry to it.
      final dir = await Directory.systemTemp.createTemp('sk_pdf_pages');
      final filePath = '${dir.path}/doc.pdf';
      await File(filePath).writeAsBytes([0x25, 0x50, 0x44, 0x46]);
      try {
        final outcome = await extractor.extractText(
          rawContent: 'file://$filePath',
          pickedFilePath: filePath,
          sourceType: SourceType.pdf,
        );
        expect(outcome.isSuccess, isTrue, reason: '${outcome.error}');
        return outcome.data!;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('PDF chunks carry the page span of their source pages', () async {
      final page1 = 'Alpha page one.\n\nAlpha continued.';
      final page3 = 'Gamma page three.';
      final result = await extractPdf(
        PdfExtractionResult(
          text: '$page1\n\n$page3',
          extractionMethod: 'pdf_parsed',
          pageCount: 3,
          pages: [
            PdfPageText(pageNumber: 1, text: page1, charCount: page1.length),
            const PdfPageText(pageNumber: 2, text: '', charCount: 0),
            PdfPageText(pageNumber: 3, text: page3, charCount: page3.length),
          ],
        ),
      );

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.pageCount, 3);
      expect(result.chunks.length, 3);
      expect(result.chunks.map((c) => c.chunkIndex), [0, 1, 2]);
      expect(result.chunks[0].text, 'Alpha page one.');
      expect(result.chunks[0].pageStart, 1);
      expect(result.chunks[0].pageEnd, 1);
      expect(result.chunks[1].text, 'Alpha continued.');
      expect(result.chunks[1].pageStart, 1);
      expect(result.chunks[1].pageEnd, 1);
      // The blank page 2 yields no chunk, but page 3 keeps its true number
      // instead of collapsing to chunk-index-derived page 3-by-position.
      expect(result.chunks[2].text, page3);
      expect(result.chunks[2].pageStart, 3);
      expect(result.chunks[2].pageEnd, 3);

      // A page-range read selects by page span, not chunk index: pages
      // 3-3 must select only the Gamma chunk (chunk index 2), and pages
      // 1-1 must select both Alpha chunks.
      (bool, int) overlaps(SourceChunk c, int start, int end) {
        final lo = c.pageStart ?? c.chunkIndex + 1;
        final hi = c.pageEnd ?? c.pageStart ?? lo;
        return (lo <= end && hi >= start, c.chunkIndex);
      }

      final page3Only = result.chunks
          .where((c) => overlaps(c, 3, 3).$1)
          .map((c) => c.text)
          .toList();
      expect(page3Only, [page3]);
      final page1Only = result.chunks
          .where((c) => overlaps(c, 1, 1).$1)
          .map((c) => c.text)
          .toList();
      expect(page1Only, ['Alpha page one.', 'Alpha continued.']);
    });

    test('oversized page paragraph slices keep the page span', () async {
      final longPara = 'a' * (DocumentExtractor.maxCharsPerChunk + 10);
      final result = await extractPdf(
        PdfExtractionResult(
          text: longPara,
          extractionMethod: 'pdf_parsed',
          pageCount: 5,
          pages: [
            PdfPageText(
              pageNumber: 5,
              text: longPara,
              charCount: longPara.length,
            ),
          ],
        ),
      );

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.chunks.length, 2);
      expect(result.chunks.every((c) => c.pageStart == 5 && c.pageEnd == 5),
          isTrue);
      expect(result.chunks[0].text.length,
          DocumentExtractor.maxCharsPerChunk);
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
        final outcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(outcome.isSuccess, isTrue, reason: '${outcome.error}');
        return outcome.data!;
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
        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$filePath',
          pickedFilePath: filePath,
          sourceType: SourceType.pdf,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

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
        final outcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(outcome.isSuccess, isTrue, reason: '${outcome.error}');
        return outcome.data!;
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

  // --- #4155: chunks feed classification and question generation, so the
  // [img:] no-leak invariant must hold for them and not only for `text`. ---
  group('DocumentExtractor placeholder-free chunks (#4155)', () {
    test('EPUB chunks carry no [img:] placeholders and figures are kept',
        () async {
      final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      final archive = Archive();
      void addTextFile(String name, String content) {
        final bytes = utf8.encode(content);
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      }

      addTextFile(
        'META-INF/container.xml',
        '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" '
            'version="1.0"><rootfiles>'
            '<rootfile full-path="OEBPS/content.opf" '
            'media-type="application/oebps-package+xml"/>'
            '</rootfiles></container>',
      );
      addTextFile(
        'OEBPS/content.opf',
        '<package xmlns="http://www.idpf.org/2007/opf" version="3.0">'
            '<manifest>'
            '<item id="c1" href="chapter1.xhtml" '
            'media-type="application/xhtml+xml"/>'
            '<item id="i1" href="image1.png" media-type="image/png"/>'
            '</manifest>'
            '<spine><itemref idref="c1"/></spine></package>',
      );
      addTextFile(
        'OEBPS/chapter1.xhtml',
        '<html><body><p>Some text [img:word/media/image1.png] more</p>'
            '</body></html>',
      );
      archive.addFile(
        ArchiveFile('OEBPS/image1.png', pngBytes.length, pngBytes),
      );

      final dir = await Directory.systemTemp.createTemp('sk_epub_4155');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/book.epub';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final outcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(outcome.isSuccess, isTrue, reason: '${outcome.error}');
        final result = outcome.data!;

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.extractionMethod, 'epub_parsed');
        // Figures are still collected from the archive.
        expect(result.figures, isNotEmpty);
        expect(result.text, isNot(contains('[img:')));
        // Every returned chunk is placeholder-free too.
        expect(result.chunks, isNotEmpty);
        for (final chunk in result.chunks) {
          expect(chunk.text, isNot(contains('[img:')), reason: chunk.text);
        }
      } finally {
        await dir.delete(recursive: true);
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
        final outcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(outcome.isSuccess, isTrue, reason: '${outcome.error}');
        return outcome.data!;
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

    test('uses the shared HTML main-content selection for EPUB chapters '
        '(#1855)', () async {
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
            '<item id="c1" href="chapter1.xhtml" '
            'media-type="application/xhtml+xml"/>'
            '</manifest>'
            '<spine><itemref idref="c1"/></spine></package>',
      );
      addTextFile(
        archive,
        'OEBPS/chapter1.xhtml',
        '<html xmlns="http://www.w3.org/1999/xhtml"><body>'
            '<nav><p>Site navigation menu items for browsing only.</p></nav>'
            '<p>Real chapter content that is long enough to be scored.</p>'
            '</body></html>',
      );

      final result = await extractEpubResult(archive);

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('Real chapter content'));
      expect(result.text, isNot(contains('Site navigation')));
    });
  });

  // --- #2227: DRM/encrypted EPUBs must fail explicitly instead of having
  // their ciphertext decoded as (malformed) text and persisted as a source. ---
  group('DocumentExtractor EPUB encryption (#2227)', () {
    Future<ExtractionResult> extractEpubResult(Archive archive) async {
      final dir = await Directory.systemTemp.createTemp('sk_epub_2227');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/book.epub';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final outcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(outcome.isSuccess, isTrue, reason: '${outcome.error}');
        return outcome.data!;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    void addTextFile(Archive archive, String name, String content) {
      archive.addFile(
        ArchiveFile(name, utf8.encode(content).length, utf8.encode(content)),
      );
    }

    void addBook(Archive archive, {required String encryptionXml}) {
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
            '<item id="c1" href="chapter1.xhtml" '
            'media-type="application/xhtml+xml"/>'
            '</manifest>'
            '<spine><itemref idref="c1"/></spine></package>',
      );
      addTextFile(
        archive,
        'OEBPS/chapter1.xhtml',
        '<html xmlns="http://www.w3.org/1999/xhtml"><body>'
            '<p>Readable chapter text</p></body></html>',
      );
      addTextFile(archive, 'META-INF/encryption.xml', encryptionXml);
    }

    test('encrypted spine item returns an explicit error, not garbage text',
        () async {
      final archive = Archive();
      addBook(
        archive,
        encryptionXml:
            '<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" '
                'xmlns:enc="http://www.w3.org/2001/04/xmlenc#">'
                '<enc:EncryptedData><enc:CipherData>'
                '<enc:CipherReference URI="OEBPS/chapter1.xhtml"/>'
                '</enc:CipherData></enc:EncryptedData></encryption>',
      );

      final result = await extractEpubResult(archive);

      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'epub_encrypted');
      expect(result.text, isEmpty);
      expect(result.errorMessage, contains('encrypted'));
    });

    test('encrypted non-spine resource (font obfuscation) does not block',
        () async {
      final archive = Archive();
      addBook(
        archive,
        encryptionXml:
            '<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" '
                'xmlns:enc="http://www.w3.org/2001/04/xmlenc#">'
                '<enc:EncryptedData><enc:CipherData>'
                '<enc:CipherReference URI="OEBPS/fonts/font.ttf"/>'
                '</enc:CipherData></enc:EncryptedData></encryption>',
      );

      final result = await extractEpubResult(archive);

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.extractionMethod, 'epub_parsed');
      expect(result.text, contains('Readable chapter text'));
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
        return (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: sourceType,
        )).data!;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test(
      'externalResource txt upload extracts file text, not its path',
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
      },
    );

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

    test(
      'unknown text extension above 50 chars is read as plain text',
      () async {
        const content =
            'Log line one with enough characters to exceed the '
            'fifty character threshold of the generic decode path.';
        final result = await extractFromTextFile(
          'trace.log',
          content,
          SourceType.document,
        );

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.text, content);
        expect(result.extractionMethod, 'file_read');
      },
    );

    test('missing txt file returns error instead of persisting URI', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = (await extractor.extractText(
        rawContent: 'file:///definitely/missing/sk-notes-2327.txt',
        pickedFilePath: '/definitely/missing/sk-notes-2327.txt',
        sourceType: SourceType.externalResource,
      )).data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.text, isNot(contains('file://')));
    });

    test(
      'missing file via document type fails instead of rawContent fallback',
      () async {
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );

        final result = (await extractor.extractText(
          rawContent: 'file:///definitely/missing/sk-notes-2327.txt',
          pickedFilePath: '/definitely/missing/sk-notes-2327.txt',
          sourceType: SourceType.document,
        )).data!;

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.text, isNot(contains('file://')));
      },
    );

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
      const longPara =
          'Photosynthesis is the process by which green plants '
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
        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;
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

    test('shared string values keep column positions in sparse rows', () async {
      final text = await extractXlsx(
        '<worksheet><sheetData>'
        '<row><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>2</v></c></row>'
        '<row><c r="A2" t="s"><v>1</v></c><c r="C2" t="s"><v>3</v></c></row>'
        '</sheetData></worksheet>',
        sharedStringsXml:
            '<sst>'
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

    test('rejects column references beyond the XLSX limit (#3954)', () async {
      // XFE is one column past the format maximum (XFD = 16384): the
      // reference is malformed, so it must fall back to sequential
      // placement instead of sizing the row to 16385 columns.
      final text = await extractXlsx(
        '<worksheet><sheetData>'
        '<row><c r="XFE1"><v>overflow</v></c><c r="B1"><v>second</v></c></row>'
        '</sheetData></worksheet>',
      );

      expect(text.split('\t'), ['overflow', 'second'], reason: text);
    });

    test('accepts the last valid column (XFD) (#3954)', () async {
      final text = await extractXlsx(
        '<worksheet><sheetData>'
        '<row><c r="A1"><v>first</v></c><c r="XFD1"><v>edge</v></c></row>'
        '</sheetData></worksheet>',
      );

      final cells = text.split('\t');
      expect(cells.length, 16384, reason: 'cells=${cells.length}');
      expect(cells.first, 'first');
      expect(cells.last, 'edge');
    });

    test('crafted huge column reference cannot size the row (#3954)', () async {
      // `ZZZZZZZZZZ1` parses to ~1.4e14 without a cap: generating that
      // many row cells would OOM the app from a few KB of XML.
      final text = await extractXlsx(
        '<worksheet><sheetData>'
        '<row><c r="ZZZZZZZZZZ1"><v>crafted</v></c><c r="B1"><v>kept</v></c>'
        '</row></sheetData></worksheet>',
      );

      expect(text.split('\t'), ['crafted', 'kept'], reason: text);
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

  // --- #1906: EPUB chapters go through the DOM stripper: entities decoded,
  // script/style excluded, adjacent blocks keep word boundaries. ---
  group('DocumentExtractor EPUB chapter text (#1906)', () {
    Future<ExtractionResult> extractEpub(Archive archive) async {
      final dir = await Directory.systemTemp.createTemp('sk_epub_1906');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/book.epub';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        return (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    void addTextFile(Archive archive, String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    Archive buildEpub(String chapterXhtml) {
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
            '<item id="c1" href="chapter1.xhtml" '
            'media-type="application/xhtml+xml"/>'
            '</manifest>'
            '<spine><itemref idref="c1"/></spine></package>',
      );
      addTextFile(archive, 'OEBPS/chapter1.xhtml', chapterXhtml);
      return archive;
    }

    test(
      'decodes entities, drops script/style and keeps block boundaries',
      () async {
        final result = await extractEpub(
          buildEpub(
            '<html><head><title>HiddenTitle</title>'
            '<style>.x{color:red}</style></head><body>'
            '<p>First paragraph</p><p>Second &amp; third</p>'
            '<script>window.tracker = true;</script>'
            '<p>Caf&#233; done</p>'
            '</body></html>',
          ),
        );

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.extractionMethod, 'epub_parsed');
        expect(result.text, contains('First paragraph'));
        expect(result.text, contains('Second & third'));
        expect(result.text, contains('Café'));
        expect(result.text, isNot(contains('paragraphSecond')));
        expect(result.text, isNot(contains('window.tracker')));
        expect(result.text, isNot(contains('color:red')));
        expect(result.text, isNot(contains('HiddenTitle')));
      },
    );

    test('spine fragment without markup keeps its raw text', () async {
      final result = await extractEpub(buildEpub('Plain chapter text & more'));

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('Plain chapter text & more'));
    });
  });

  // --- #822: one undecodable chapter must not discard the whole book. ---
  group('DocumentExtractor EPUB per-chapter resilience (#822)', () {
    Future<ExtractionResult> extractEpub(Archive archive) async {
      final dir = await Directory.systemTemp.createTemp('sk_epub_822');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/book.epub';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        return (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    void addRawFile(Archive archive, String name, List<int> bytes) {
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    Archive buildEpub(Map<String, List<int>> chapters) {
      final archive = Archive();
      addRawFile(
        archive,
        'META-INF/container.xml',
        utf8.encode(
          '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" '
          'version="1.0"><rootfiles>'
          '<rootfile full-path="OEBPS/content.opf" '
          'media-type="application/oebps-package+xml"/>'
          '</rootfiles></container>',
        ),
      );
      final manifest = StringBuffer();
      final spine = StringBuffer();
      var index = 0;
      for (final name in chapters.keys) {
        index++;
        manifest.write(
          '<item id="c$index" href="$name" '
          'media-type="application/xhtml+xml"/>',
        );
        spine.write('<itemref idref="c$index"/>');
      }
      addRawFile(
        archive,
        'OEBPS/content.opf',
        utf8.encode(
          '<package xmlns="http://www.idpf.org/2007/opf" version="3.0">'
          '<manifest>$manifest</manifest>'
          '<spine>$spine</spine></package>',
        ),
      );
      chapters.forEach((name, bytes) {
        addRawFile(archive, 'OEBPS/$name', bytes);
      });
      return archive;
    }

    test(
      'one malformed chapter does not empty the book and is logged',
      () async {
        final malformed = <int>[
          ...utf8.encode('<html><body><p>Salvaged'),
          0xFF, // invalid UTF-8 byte
          ...utf8.encode(' chapter</p></body></html>'),
        ];
        final logs = <String>[];
        final originalPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) =>
            logs.add(message ?? '');
        try {
          final result = await extractEpub(
            buildEpub({
              'chapter1.xhtml': utf8.encode(
                '<html><body><p>Good chapter</p></body></html>',
              ),
              'chapter2.xhtml': malformed,
              'chapter3.xhtml': utf8.encode(
                '<html><body><p>Last chapter</p></body></html>',
              ),
            }),
          );

          expect(result.isError, isFalse, reason: result.errorMessage);
          expect(result.text, contains('Good chapter'));
          expect(result.text, contains('Salvaged'));
          expect(result.text, contains('Last chapter'));
          expect(
            logs.any((line) => line.contains('not valid UTF-8')),
            isTrue,
            reason: logs.join('\n'),
          );
        } finally {
          debugPrint = originalPrint;
        }
      },
    );

    test(
      'UTF-16 BOM chapter decodes instead of polluting the result',
      () async {
        const utf16Text = 'UTF16 chapter text';
        final utf16Bytes = <int>[0xFF, 0xFE]; // UTF-16 LE BOM
        for (final unit in utf16Text.codeUnits) {
          utf16Bytes
            ..add(unit & 0xFF)
            ..add(unit >> 8);
        }

        final result = await extractEpub(
          buildEpub({
            'chapter1.xhtml': utf8.encode(
              '<html><body><p>UTF-8 chapter</p></body></html>',
            ),
            'chapter2.xhtml': utf16Bytes,
          }),
        );

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.text, contains('UTF-8 chapter'));
        expect(result.text, contains(utf16Text));
      },
    );
  });

  // --- #954: a corrupt embedded figure must not discard the extracted text
  // (the #822 per-item isolation invariant applies to image entries too). ---
  group('DocumentExtractor corrupt archive figure isolation (#954)', () {
    Future<ExtractionResult> extractEpubBytes(List<int> zipBytes) async {
      final dir = await Directory.systemTemp.createTemp('sk_epub_954');
      try {
        final path = '${dir.path}/book.epub';
        await File(path).writeAsBytes(zipBytes);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        return (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    int u16(List<int> bytes, int offset) =>
        bytes[offset] | (bytes[offset + 1] << 8);
    int u32(List<int> bytes, int offset) =>
        u16(bytes, offset) | (u16(bytes, offset + 2) << 16);

    /// Overwrites the compressed payload of [entryName] with bytes that are
    /// not a valid DEFLATE stream, leaving the central directory intact so
    /// the entry still lists with its declared name and size.
    List<int> corruptEntryPayload(List<int> zipBytes, String entryName) {
      final nameBytes = utf8.encode(entryName);
      final corrupted = List<int>.from(zipBytes);
      var offset = 0;
      while (offset + 4 <= corrupted.length &&
          corrupted[offset] == 0x50 &&
          corrupted[offset + 1] == 0x4B &&
          corrupted[offset + 2] == 0x03 &&
          corrupted[offset + 3] == 0x04) {
        final nameLength = u16(corrupted, offset + 26);
        final extraLength = u16(corrupted, offset + 28);
        final compressedSize = u32(corrupted, offset + 18);
        final nameStart = offset + 30;
        final dataStart = nameStart + nameLength + extraLength;
        final matches =
            nameLength == nameBytes.length &&
            List.generate(
              nameBytes.length,
              (i) => corrupted[nameStart + i] == nameBytes[i],
            ).every((same) => same);
        if (matches) {
          for (var i = 0; i < compressedSize; i++) {
            corrupted[dataStart + i] = 0xFF;
          }
          return corrupted;
        }
        offset = dataStart + compressedSize;
      }
      fail('entry $entryName not found in the ZIP bytes');
    }

    Archive buildEpubWithImage(List<int> imageBytes) {
      final archive = Archive();
      void addText(String name, String content) {
        final bytes = utf8.encode(content);
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      }

      addText(
        'META-INF/container.xml',
        '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" '
            'version="1.0"><rootfiles>'
            '<rootfile full-path="OEBPS/content.opf" '
            'media-type="application/oebps-package+xml"/>'
            '</rootfiles></container>',
      );
      addText(
        'OEBPS/content.opf',
        '<package xmlns="http://www.idpf.org/2007/opf" version="3.0">'
            '<manifest>'
            '<item id="c1" href="chapter1.xhtml" '
            'media-type="application/xhtml+xml"/>'
            '<item id="i1" href="images/pic.png" media-type="image/png"/>'
            '</manifest>'
            '<spine><itemref idref="c1"/></spine></package>',
      );
      addText(
        'OEBPS/chapter1.xhtml',
        '<html><body><p>Chapter one survives</p></body></html>',
      );
      archive.addFile(
        ArchiveFile('OEBPS/images/pic.png', imageBytes.length, imageBytes),
      );
      return archive;
    }

    // Compressible bytes so the encoder DEFLATEs the image entry (a stored
    // entry would not inflate and could not be corrupted this way).
    final imageBytes = utf8.encode('figure-bytes ' * 200);

    test(
      'a corrupt embedded image keeps the book text and is skipped',
      () async {
        final zipBytes = ZipEncoder().encode(buildEpubWithImage(imageBytes))!;
        final corrupted = corruptEntryPayload(zipBytes, 'OEBPS/images/pic.png');
        expect(corrupted, isNot(equals(zipBytes)));

        final result = await extractEpubBytes(corrupted);

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.extractionMethod, 'epub_parsed');
        expect(result.text, contains('Chapter one survives'));
        expect(result.figures, isEmpty);
      },
    );

    test('an intact embedded image is still collected', () async {
      final zipBytes = ZipEncoder().encode(buildEpubWithImage(imageBytes))!;

      final result = await extractEpubBytes(zipBytes);

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('Chapter one survives'));
      expect(result.figures, hasLength(1));
      expect(result.figures.single.source, 'epub');
    });
  });

  // --- #1907: inline-string cells (t="inlineStr") carry text in <is><t>.
  group('DocumentExtractor XLSX inline strings (#1907)', () {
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
      final dir = await Directory.systemTemp.createTemp('sk_xlsx_1907');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/book.xlsx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;
        expect(result.isError, isFalse, reason: result.errorMessage);
        return result.text;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test(
      'extracts inline strings (rich-text runs), shared strings and numbers',
      () async {
        final text = await extractXlsx(
          '<worksheet><sheetData><row>'
          '<c r="A1" t="inlineStr"><is><t>Inline</t></is></c>'
          '<c r="B1" t="inlineStr"><is><r><t>Rich</t></r><r><t> Text</t></r></is></c>'
          '<c r="C1" t="s"><v>0</v></c>'
          '<c r="D1"><v>42</v></c>'
          '</row></sheetData></worksheet>',
          sharedStringsXml: '<sst><si><t>Shared</t></si></sst>',
        );

        expect(text.split('\t'), ['Inline', 'Rich Text', 'Shared', '42']);
      },
    );
  });

  // --- #2587: HTML/DOCX/ODT tables share one markdown renderer. ---
  group('DocumentExtractor table markdown (#2587)', () {
    Future<String> extractZip(
      String fileName,
      Map<String, String> files,
    ) async {
      final archive = Archive();
      files.forEach((path, xml) {
        archive.addFile(
          ArchiveFile(path, utf8.encode(xml).length, utf8.encode(xml)),
        );
      });
      final dir = await Directory.systemTemp.createTemp('sk_table_2587');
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
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(result.isSuccess, isTrue, reason: result.error);
        return result.data!.text;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('renders an HTML table as markdown rows instead of loose cells', () {
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body><table>'
        '<tr><th>Name</th><th>Age</th></tr>'
        '<tr><td>Ann</td><td>30</td></tr>'
        '</table></body></html>',
      );

      expect(text, '| Name | Age |\n|---|---|\n| Ann | 30 |');
    });

    test('keeps inline prose in order around a captioned table', () {
      final text = DocumentExtractor.stripHtmlToText(
        '<article>Before <span>class</span>'
        '<table><caption>Units</caption><tr><th>Time</th></tr>'
        '<tr><td>Seconds</td></tr></table>After class</article>',
      );

      expect(
        text,
        'Before class\n\nUnits\n\n| Time |\n|---|\n| Seconds |\n\nAfter class',
      );
    });

    test('HTML and DOCX tables produce identical markdown', () async {
      final html = DocumentExtractor.stripHtmlToText(
        '<html><body><table>'
        '<tr><td>Name</td><td>Age</td></tr>'
        '<tr><td>Ann</td><td>30</td></tr>'
        '</table></body></html>',
      );
      const docxBody =
          '<w:tbl>'
          '<w:tr><w:tc><w:p><w:r><w:t>Name</w:t></w:r></w:p></w:tc>'
          '<w:tc><w:p><w:r><w:t>Age</w:t></w:r></w:p></w:tc></w:tr>'
          '<w:tr><w:tc><w:p><w:r><w:t>Ann</w:t></w:r></w:p></w:tc>'
          '<w:tc><w:p><w:r><w:t>30</w:t></w:r></w:p></w:tc></w:tr>'
          '</w:tbl>';
      final docx = await extractZip('table.docx', {
        'word/document.xml':
            '<w:document xmlns:w="w" xmlns:r="r">'
            '<w:body>$docxBody</w:body></w:document>',
      });

      expect(docx.trim(), html);
    });

    test('ODT tables use the same markdown renderer', () async {
      final odt = await extractZip('table.odt', {
        'content.xml':
            '<office:document-content xmlns:office="urn:o" '
            'xmlns:text="urn:t" xmlns:table="urn:tbl" xmlns:xlink="urn:x">'
            '<office:text>'
            '<table:table>'
            '<table:table-row>'
            '<table:table-cell><text:p>Name</text:p></table:table-cell>'
            '<table:table-cell><text:p>Age</text:p></table:table-cell>'
            '</table:table-row>'
            '<table:table-row>'
            '<table:table-cell><text:p>Ann</text:p></table:table-cell>'
            '<table:table-cell><text:p>30</text:p></table:table-cell>'
            '</table:table-row>'
            '</table:table>'
            '</office:text></office:document-content>',
      });

      expect(odt.trim(), '| Name | Age |\n|---|---|\n| Ann | 30 |');
    });

    test('pads short rows to the widest row', () {
      final text = DocumentExtractor.renderMarkdownTable([
        ['A', 'B', 'C'],
        ['1'],
        ['2', '3'],
      ]);

      expect(text, '| A | B | C |\n|---|---|---|\n| 1 |  |  |\n| 2 | 3 |  |\n');
    });

    test('returns empty for no rows', () {
      expect(DocumentExtractor.renderMarkdownTable([]), '');
      expect(DocumentExtractor.renderMarkdownTable([[]]), '');
    });
  });

  // --- #2590: worksheet boundaries keep their sheet names in workbook order.
  group('DocumentExtractor XLSX sheet boundaries (#2590)', () {
    Future<String> extractXlsx(Archive archive) async {
      final dir = await Directory.systemTemp.createTemp('sk_xlsx_2590');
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
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(result.isSuccess, isTrue, reason: result.error);
        return result.data!.text;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test(
      'two-sheet workbook keeps both sheet names in workbook order',
      () async {
        final archive = Archive();
        void addXml(String path, String xml) {
          archive.addFile(
            ArchiveFile(path, utf8.encode(xml).length, utf8.encode(xml)),
          );
        }

        addXml(
          'xl/workbook.xml',
          '<workbook xmlns:r="r"><sheets>'
              '<sheet name="Answers" sheetId="2" r:id="rId2"/>'
              '<sheet name="Questions" sheetId="1" r:id="rId1"/>'
              '</sheets></workbook>',
        );
        addXml(
          'xl/_rels/workbook.xml.rels',
          '<Relationships>'
              '<Relationship Id="rId1" Target="worksheets/sheet1.xml"/>'
              '<Relationship Id="rId2" Target="worksheets/sheet2.xml"/>'
              '</Relationships>',
        );
        addXml(
          'xl/worksheets/sheet1.xml',
          '<worksheet><sheetData><row><c r="A1"><v>Q1</v></c></row>'
              '</sheetData></worksheet>',
        );
        addXml(
          'xl/worksheets/sheet2.xml',
          '<worksheet><sheetData><row><c r="A1"><v>A1</v></c></row>'
              '</sheetData></worksheet>',
        );

        final text = await extractXlsx(archive);

        expect(text, contains('## Answers'), reason: text);
        expect(text, contains('## Questions'), reason: text);
        // Workbook order (Answers first), not worksheet part order.
        expect(
          text.indexOf('## Answers'),
          lessThan(text.indexOf('## Questions')),
          reason: text,
        );
        expect(
          text.indexOf('## Answers'),
          lessThan(text.indexOf('A1')),
          reason: text,
        );
        expect(
          text.indexOf('## Questions'),
          lessThan(text.indexOf('Q1')),
          reason: text,
        );
      },
    );
  });

  // --- #2593: markup starting with `<` is parsed even without a closing tag.
  group('DocumentExtractor web page markup detection (#2593)', () {
    test('strips unclosed markup that only has opening tags', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: '<p>Hello <b>world',
        sourceType: SourceType.webPage,
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(result.data!.extractionMethod, 'html_stripped');
      expect(result.data!.text, contains('Hello'));
      expect(result.data!.text, contains('world'));
      expect(result.data!.text, isNot(contains('<p>')));
      expect(result.data!.text, isNot(contains('<b>')));
    });

    test('keeps raw text when markup carries no readable text', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final result = await extractor.extractText(
        rawContent: '<div></div>',
        sourceType: SourceType.webPage,
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(result.data!.extractionMethod, 'web_direct');
      expect(result.data!.text, '<div></div>');
    });
  });

  // --- #2745: bare text in non-terminal containers must not be dropped just
  // because a terminal block exists elsewhere in the selected root. ---
  group('DocumentExtractor mixed bare text (#2745)', () {
    test('keeps div-wrapped prose next to a paragraph', () {
      final text = DocumentExtractor.stripHtmlToText(
        '<html><body>'
        '<div>Plain sentence</div>'
        '<p>Short.</p>'
        '</body></html>',
      );

      expect(text, contains('Plain sentence'));
      expect(text, contains('Short.'));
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
        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;
        expect(result.isError, isFalse, reason: result.errorMessage);
        return result.text;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    // --- #1908: text nodes inside div/span/section must not be dropped when
    // terminal block elements exist elsewhere on the page. ---
    group('DocumentExtractor HTML mixed text nodes (#1908)', () {
      test('keeps bare div/span text next to terminal blocks', () {
        final text = DocumentExtractor.stripHtmlToText(
          '<html><body><div>'
          '<p>First paragraph with enough text to be scored as a candidate block.</p>'
          '<span>Inline span text directly inside the div without a paragraph.</span>'
          'Bare div note that has no paragraph wrapper at all.'
          '</div></body></html>',
        );

        expect(text, contains('First paragraph'));
        expect(text, contains('Inline span text'));
        expect(text, contains('Bare div note'));
      });

      test('issue example: mixed <p> and bare div text returns both', () {
        final text = DocumentExtractor.stripHtmlToText(
          '<html><body><div><p>Para</p>Important note without p</div></body></html>',
        );

        expect(text, contains('Para'));
        expect(text, contains('Important note without p'));
      });

      test('nested terminal tags are not duplicated', () {
        const para =
            'Nested terminal paragraph text that is long enough to score.';
        final text = DocumentExtractor.stripHtmlToText(
          '<html><body><div><p>$para</p><div><p>$para</p></div></div></body></html>',
        );

        expect(para.allMatches(text).length, 2, reason: text);
      });
    });

    // --- #1909: ZIP bytes must never be UTF-8 decoded and persisted as text. ---
    group('DocumentExtractor ZIP fallback (#1909)', () {
      Future<ExtractionResult> extractZip(
        Archive archive,
        String extension,
      ) async {
        final dir = await Directory.systemTemp.createTemp('sk_zip_1909');
        try {
          final zipBytes = ZipEncoder().encode(archive);
          expect(zipBytes, isNotNull);
          final path = '${dir.path}/upload.$extension';
          await File(path).writeAsBytes(zipBytes!);

          final extractor = buildExtractor(
            const OcrExtractionResult(text: '', extractionMethod: 'x'),
          );
          return (await extractor.extractText(
            rawContent: 'file://$path',
            pickedFilePath: path,
            sourceType: SourceType.document,
          )).data!;
        } finally {
          await dir.delete(recursive: true);
        }
      }

      test(
        'unhandled ZIP extension returns an error result, not binary text',
        () async {
          final archive = Archive()
            ..addFile(ArchiveFile('word/document.xml', 4, utf8.encode('text')));
          final result = await extractZip(archive, 'docm');

          expect(result.isError, isTrue);
          expect(result.text, isEmpty);
          expect(result.extractionMethod, 'docm_no_text');
        },
      );

      test(
        'DOCX archive without document.xml returns an error result',
        () async {
          final archive = Archive()
            ..addFile(
              ArchiveFile('[Content_Types].xml', 4, utf8.encode('<x/>')),
            );
          final result = await extractZip(archive, 'docx');

          expect(result.isError, isTrue);
          expect(result.text, isEmpty);
          expect(result.errorMessage, isNotNull);
        },
      );
    });

    // --- #1910: RTF is byte-oriented; non-ASCII text must survive. ---
    group('DocumentExtractor RTF text (#1910)', () {
      Future<ExtractionResult> extractRtfBytes(List<int> bytes) async {
        final dir = await Directory.systemTemp.createTemp('sk_rtf_1910');
        try {
          final path = '${dir.path}/notes.rtf';
          await File(path).writeAsBytes(bytes);
          final extractor = buildExtractor(
            const OcrExtractionResult(text: '', extractionMethod: 'x'),
          );
          return (await extractor.extractText(
            rawContent: 'file://$path',
            pickedFilePath: path,
            sourceType: SourceType.document,
          )).data!;
        } finally {
          await dir.delete(recursive: true);
        }
      }

      test(
        'cp1252 hex escapes and unicode escapes keep accented characters',
        () async {
          final bytes = latin1.encode(
            r"{\rtf1\ansi\ansicpg1252 caf\'e9 na\'efve \'93quoted\'94 \u233?}",
          );
          final result = await extractRtfBytes(bytes);

          expect(result.isError, isFalse, reason: result.errorMessage);
          expect(result.text, contains('café'));
          expect(result.text, contains('naïve'));
          expect(result.text, contains('“quoted”'));
          expect(result.text, contains('é'));
        },
      );

      test('raw cp1252 bytes outside escapes survive decoding', () async {
        final bytes = <int>[
          ...latin1.encode(r'{\rtf1\ansi\ansicpg1252 R'),
          0xE9, // 'é' in cp1252/latin-1, invalid as standalone UTF-8
          ...latin1.encode(r"sum\'e9 done\par}"),
        ];
        final result = await extractRtfBytes(bytes);

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.text, contains('Résumé done'));
        expect(result.text, isNot(contains('\uFFFD')));
      });
    });

    // --- #1693: plain-text files fall back to latin-1 instead of U+FFFD. ---
    group('DocumentExtractor text charset fallback (#1693)', () {
      Future<ExtractionResult> extractTxtBytes(List<int> bytes) async {
        final dir = await Directory.systemTemp.createTemp('sk_txt_1693');
        try {
          final path = '${dir.path}/notes.txt';
          await File(path).writeAsBytes(bytes);
          final extractor = buildExtractor(
            const OcrExtractionResult(text: '', extractionMethod: 'x'),
          );
          return (await extractor.extractText(
            rawContent: 'file://$path',
            pickedFilePath: path,
            sourceType: SourceType.externalResource,
          )).data!;
        } finally {
          await dir.delete(recursive: true);
        }
      }

      test('latin-1 file keeps its accented characters', () async {
        final result = await extractTxtBytes(
          latin1.encode('Café résumé naïve'),
        );

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.text, 'Café résumé naïve');
        expect(result.text, isNot(contains('\uFFFD')));
      });

      test('UTF-8 file is unchanged', () async {
        final result = await extractTxtBytes(utf8.encode('Café résumé'));

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.text, 'Café résumé');
      });

      test('UTF-8 BOM is stripped', () async {
        final result = await extractTxtBytes([
          0xEF,
          0xBB,
          0xBF,
          ...utf8.encode('Bom-prefixed text'),
        ]);

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.text, 'Bom-prefixed text');
      });
    });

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

    test(
      'altChunk without document relationships is skipped (#2585)',
      () async {
        final text = await extractOffice('altchunk-norels.docx', {
          'word/document.xml': docxDocument(
            '<w:p><w:r><w:t>Body text</w:t></w:r></w:p>'
            '<w:altChunk r:id="missingRels"/>',
          ),
        });

        expect(text, contains('Body text'));
      },
    );

    test('altChunk with an unknown relationship id is skipped (#2585)', () async {
      final text = await extractOffice('altchunk-unknown-id.docx', {
        'word/document.xml': docxDocument(
          '<w:p><w:r><w:t>Body text</w:t></w:r></w:p>'
          '<w:altChunk r:id="ghost"/>',
        ),
        'word/_rels/document.xml.rels':
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="other" Type="aFChunk" '
            'Target="afchunk1.html"/>'
            '</Relationships>',
      });

      expect(text, contains('Body text'));
    });

    test('altChunk whose target part is missing is skipped (#2585)', () async {
      final text = await extractOffice('altchunk-missing-part.docx', {
        'word/document.xml': docxDocument(
          '<w:p><w:r><w:t>Body text</w:t></w:r></w:p>'
          '<w:altChunk r:id="gonePart"/>',
        ),
        'word/_rels/document.xml.rels':
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="gonePart" Type="aFChunk" '
            'Target="nope.html"/>'
            '</Relationships>',
      });

      expect(text, contains('Body text'));
    });

    test('altChunk plain-text part is kept as text (#2585)', () async {
      final text = await extractOffice('altchunk-text.docx', {
        'word/document.xml': docxDocument('<w:altChunk r:id="txtChunk"/>'),
        'word/_rels/document.xml.rels':
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="txtChunk" Type="aFChunk" '
            'Target="afchunk1.txt"/>'
            '</Relationships>',
        'word/afchunk1.txt': 'Plain chunk text',
      });

      expect(text, contains('Plain chunk text'));
    });

    test(
      'altChunk with malformed relationships XML does not fail (#2585)',
      () async {
        final text = await extractOffice('altchunk-bad-rels.docx', {
          'word/document.xml': docxDocument(
            '<w:p><w:r><w:t>Body text</w:t></w:r></w:p>'
            '<w:altChunk r:id="broken"/>',
          ),
          'word/_rels/document.xml.rels': '<Relationships><unclosed>',
        });

        expect(text, contains('Body text'));
      },
    );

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
      expect(
        rows[0].split('|').length,
        rows[2].split('|').length,
        reason: text,
      );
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

    test('caps an oversized DOCX w:gridSpan (#3954)', () async {
      // A billion-column span used as a loop bound would OOM the app; the
      // per-row padding budget caps each cell and does not reset between
      // cells, and both real cell texts survive.
      final text = await extractOffice('span-huge.docx', {
        'word/document.xml': docxDocument(
          '<w:tbl><w:tr>'
          '<w:tc><w:tcPr><w:gridSpan w:val="1000000000"/></w:tcPr>'
          '<w:p><w:r><w:t>A</w:t></w:r></w:p></w:tc>'
          '<w:tc><w:tcPr><w:gridSpan w:val="1000000000"/></w:tcPr>'
          '<w:p><w:r><w:t>B</w:t></w:r></w:p></w:tc>'
          '</w:tr></w:tbl>',
        ),
      });

      final firstRow = text.split('\n').first.trim();
      final cells = firstRow.split('|').length - 2;
      // 1024 budgeted padding columns plus the two real cells; the lower
      // bound proves padding still happens for the first span.
      expect(cells, inInclusiveRange(1001, 1026), reason: 'cells=$cells');
      expect(firstRow, contains('A'));
      expect(firstRow, contains('B'));
    });

    test('separates paragraphs inside a DOCX table cell (#2332)', () async {
      final text = await extractOffice('cells.docx', {
        'word/document.xml': docxDocument(
          '<w:tbl><w:tr><w:tc>'
          '<w:p><w:r><w:t>First</w:t></w:r></w:p>'
          '<w:p><w:r><w:t>Second</w:t></w:r></w:p>'
          '</w:tc></w:tr></w:tbl>',
        ),
      });

      expect(text, contains(RegExp(r'First\s+Second')), reason: text);
      expect(text, isNot(contains('FirstSecond')), reason: text);
    });

    test('separates paragraphs inside an ODT table cell (#2332)', () async {
      final text = await extractOffice('cells.odt', {
        'content.xml':
            '<office:document-content xmlns:office="urn:o" '
                'xmlns:text="urn:t" xmlns:table="urn:tbl">'
                '<office:text><table:table><table:table-row>'
                '<table:table-cell>'
                '<text:p>Alpha</text:p><text:p>Beta</text:p>'
                '</table:table-cell>'
                '</table:table-row></table:table></office:text>'
                '</office:document-content>',
      });

      expect(text, contains(RegExp(r'Alpha\s+Beta')), reason: text);
      expect(text, isNot(contains('AlphaBeta')), reason: text);
    });

    test('separates paragraphs inside a DOCX footnote (#2332)', () async {
      final text = await extractOffice('footnote.docx', {
        'word/document.xml': docxDocument(
          '<w:p><w:r><w:t>Body</w:t></w:r>'
          '<w:r><w:footnoteReference w:id="1"/></w:r></w:p>',
        ),
        'word/footnotes.xml':
            '<w:footnotes xmlns:w="w">'
                '<w:footnote w:id="1">'
                '<w:p><w:r><w:t>Note one</w:t></w:r></w:p>'
                '<w:p><w:r><w:t>Note two</w:t></w:r></w:p>'
                '</w:footnote>'
                '</w:footnotes>',
      });

      expect(text, contains(RegExp(r'Note one\s+Note two')), reason: text);
      expect(text, isNot(contains('oneNote')), reason: text);
    });
  });
  // --- Binary-container fallback (issue: failed PDF extraction persists
  // raw binary as text) ---
  // A failed/empty PDF or ZIP/office extraction must surface an explicit
  // error with empty text — never `utf8.decode`d binary — so the pipeline
  // halts instead of running LLM stages on binary garbage. Plain `.txt`/`.md`
  // uploads keep working through the UTF-8 fallback.
  group('DocumentExtractor binary containers never decoded as text', () {
    test('a scanned PDF keeps its page images on the error (#3926)', () async {
      final dir = await Directory.systemTemp.createTemp('sk_scan_images');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/scan.pdf';
      // One page that only draws a JPEG: no text layer.
      const draw = 'q 1 0 0 1 0 0 cm /Im0 Do Q';
      await File(path).writeAsString(
        '%PDF-1.4\n'
        '1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n'
        '2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n'
        '3 0 obj << /Type /Page /Parent 2 0 R /Contents 4 0 R '
        '/Resources << /XObject << /Im0 5 0 R >> >> >> endobj\n'
        '4 0 obj << /Length ${draw.length} >>\nstream\n$draw\nendstream endobj\n'
        '5 0 obj << /Type /XObject /Subtype /Image /Width 1 /Height 1 '
        '/ColorSpace /DeviceGray /BitsPerComponent 8 /Filter /DCTDecode '
        '/Length 4 >>\nstream\nJPEG\nendstream endobj\n'
        'trailer << /Root 1 0 R >>\n%%EOF\n',
      );

      final result = (await buildExtractorWithRealPdf().extractText(
        rawContent: 'file://$path',
        pickedFilePath: path,
        sourceType: SourceType.pdf,
      )).data!;

      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'pdf_figures_only');
      expect(result.figures, isNotEmpty);
    });

    test('scanned/image-only PDF returns an error with empty text', () async {
      final dir = await Directory.systemTemp.createTemp('sk_scan_pdf');
      try {
        final path = '${dir.path}/scan.pdf';
        // PDF header + binary payload with NUL bytes (no text layer), well
        // over 50 chars so the old `file_read` fallback would have fired.
        final bytes = <int>[
          ...utf8.encode('%PDF-1.4\n'),
          ...List<int>.filled(200, 0),
          ...List<int>.filled(200, 0xFF),
        ];
        await File(path).writeAsBytes(bytes);

        final extractor = buildExtractorWithRealPdf();
        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.pdf,
        )).data!;

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.errorMessage, isNotNull);
        expect(result.extractionMethod, 'pdf');
        expect(result.errorKind, ResultErrorKind.unreadableFile);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('empty-text DOCX returns an error instead of ZIP bytes', () async {
      final docXml = utf8.encode(
        '<w:document xmlns:w="w"><w:body></w:body></w:document>',
      );
      final archive = Archive()
        ..addFile(ArchiveFile('word/document.xml', docXml.length, docXml));

      final dir = await Directory.systemTemp.createTemp('sk_empty_docx');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/empty.docx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.errorMessage, isNotNull);
        expect(result.extractionMethod, 'docx_no_text');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('empty-text EPUB returns an error instead of ZIP bytes', () async {
      final containerXml = utf8.encode(
        '<container version="1.0" '
        'xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
        '<rootfiles><rootfile full-path="OEBPS/content.opf" '
        'media-type="application/oebps-package+xml"/>'
        '</rootfiles></container>',
      );
      final opfXml = utf8.encode(
        '<package xmlns="http://www.idpf.org/2007/opf" version="2.0">'
        '<manifest></manifest><spine></spine></package>',
      );
      final archive = Archive()
        ..addFile(
          ArchiveFile(
            'META-INF/container.xml',
            containerXml.length,
            containerXml,
          ),
        )
        ..addFile(ArchiveFile('OEBPS/content.opf', opfXml.length, opfXml));

      final dir = await Directory.systemTemp.createTemp('sk_empty_epub');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/empty.epub';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.textbook,
        )).data!;

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.errorMessage, isNotNull);
        expect(result.extractionMethod, 'epub_no_text');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('plain .txt file still extracts via the UTF-8 fallback', () async {
      final dir = await Directory.systemTemp.createTemp('sk_txt_fallback');
      try {
        final content = 'These are my study notes on cell biology. ' * 10;
        final path = '${dir.path}/notes.txt';
        await File(path).writeAsString(content);

        final extractor = buildExtractorWithRealPdf();
        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;

        expect(result.isError, isFalse);
        expect(result.text, content);
        expect(result.extractionMethod, 'file_read');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('plain .md file still extracts via the UTF-8 fallback', () async {
      final dir = await Directory.systemTemp.createTemp('sk_md_fallback');
      try {
        final content =
            '# Study Notes\n\nCell biology covers cells, tissues, and organs. '
            '* 20';
        final path = '${dir.path}/notes.md';
        await File(path).writeAsString(content);

        final extractor = buildExtractorWithRealPdf();
        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;

        expect(result.isError, isFalse);
        expect(result.text, content);
        expect(result.extractionMethod, 'file_read');
      } finally {
        await dir.delete(recursive: true);
      }
    });
    test(
      'text-like PDF bytes are still rejected as a binary container',
      () async {
        final dir = await Directory.systemTemp.createTemp('sk_textlike_pdf');
        try {
          // No NUL bytes and >=85% printable (incl. tab/CR/LF and UTF-8
          // bytes >= 0x80): the printable-text heuristic alone would let the
          // gated UTF-8 fallback run, but .pdf is a known binary container, so
          // the extension must win (gate-1/gate-2 REWORK at 28b3ad19).
          final content =
              '%PDF-1.4\r\nCafé notes:\tcell biology covers cells.\n' * 4;
          final path = '${dir.path}/notes_body.pdf';
          await File(path).writeAsString(content);

          final extractor = buildExtractorWithRealPdf();
          final result = (await extractor.extractText(
            rawContent: 'file://$path',
            pickedFilePath: path,
            sourceType: SourceType.pdf,
          )).data!;

          expect(result.isError, isTrue);
          expect(result.text, isEmpty);
          expect(result.extractionMethod, 'pdf');
          expect(result.errorKind, ResultErrorKind.unreadableFile);
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );

    test(
      'PDF with a printable >4 KB prefix and a binary tail is rejected',
      () async {
        final dir = await Directory.systemTemp.createTemp('sk_prefix_pdf');
        try {
          // A scanned PDF: printable object dictionaries in the first 4 KB
          // (the heuristic's whole sample), then the image stream. The old
          // heuristic-first gate decoded this whole file as latin-1 text.
          final bytes = <int>[
            ...utf8.encode('%PDF-1.4\n'),
            ...utf8.encode('%${' ' * 4200}obj stream /Filter /FlateDecode\n'),
            ...List<int>.filled(400, 0),
            ...List<int>.filled(400, 0xFF),
          ];
          final path = '${dir.path}/scan.pdf';
          await File(path).writeAsBytes(bytes);

          final extractor = buildExtractorWithRealPdf();
          final result = (await extractor.extractText(
            rawContent: 'file://$path',
            pickedFilePath: path,
            sourceType: SourceType.pdf,
          )).data!;

          expect(result.isError, isTrue);
          expect(result.text, isEmpty);
          expect(result.extractionMethod, 'pdf');
          expect(result.errorKind, ResultErrorKind.unreadableFile);
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );

    test('printable office container is rejected by its extension', () async {
      final dir = await Directory.systemTemp.createTemp('sk_textlike_doc');
      try {
        // Fully printable bytes, so only the extension can reject it.
        final path = '${dir.path}/notes.doc';
        await File(path).writeAsString('cell biology notes ' * 20);

        final extractor = buildExtractorWithRealPdf();
        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'doc_no_text');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('unknown extension with text-like bytes still decodes', () async {
      final dir = await Directory.systemTemp.createTemp('sk_unknown_ext');
      try {
        // The heuristic stays the fallback for extensions that are neither
        // known text nor known binary containers.
        final content = 'These are my study notes on cell biology. ' * 10;
        final path = '${dir.path}/notes.dat';
        await File(path).writeAsString(content);

        final extractor = buildExtractorWithRealPdf();
        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.text, content);
        expect(result.extractionMethod, 'file_read');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test(
      'non-printable payload without NULs is rejected by the heuristic',
      () async {
        final dir = await Directory.systemTemp.createTemp('sk_lowprint_pdf');
        try {
          final path = '${dir.path}/payload.pdf';
          final bytes = <int>[
            ...utf8.encode('%PDF-1.4\n'),
            ...List<int>.filled(200, 0x01),
            ...utf8.encode('some text'),
          ];
          await File(path).writeAsBytes(bytes);

          final extractor = buildExtractorWithRealPdf();
          final result = (await extractor.extractText(
            rawContent: 'file://$path',
            pickedFilePath: path,
            sourceType: SourceType.pdf,
          )).data!;

          expect(result.isError, isTrue);
          expect(result.text, isEmpty);
          expect(result.extractionMethod, 'pdf');
          expect(result.errorKind, ResultErrorKind.unreadableFile);
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );

    test('empty PDF file returns an error instead of decoded text', () async {
      final dir = await Directory.systemTemp.createTemp('sk_empty_pdf');
      try {
        final path = '${dir.path}/empty.pdf';
        await File(path).writeAsBytes(<int>[]);

        final extractor = buildExtractorWithRealPdf();
        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.pdf,
        )).data!;

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'pdf_no_text');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('extensionless binary file returns a file-level error', () async {
      final dir = await Directory.systemTemp.createTemp('sk_noext_blob');
      try {
        final path = '${dir.path}/blob.';
        final bytes = <int>[
          ...utf8.encode('blob'),
          ...List<int>.filled(100, 0),
        ];
        await File(path).writeAsBytes(bytes);

        final extractor = buildExtractorWithRealPdf();
        final result = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'file_no_text');
        expect(result.errorMessage, contains('this file.'));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test(
      'dotless path is treated as extensionless, not as an extension',
      () async {
        final dir = await Directory.systemTemp.createTemp('sk_noext_blob2');
        try {
          // No dot at all: `split('.').last` used to return the whole path and
          // interpolate it into the method name and the error message.
          final path = '${dir.path}/blob';
          final bytes = <int>[
            ...utf8.encode('blob'),
            ...List<int>.filled(100, 0),
          ];
          await File(path).writeAsBytes(bytes);

          final extractor = buildExtractorWithRealPdf();
          final result = (await extractor.extractText(
            rawContent: 'file://$path',
            pickedFilePath: path,
            sourceType: SourceType.document,
          )).data!;

          expect(result.isError, isTrue);
          expect(result.text, isEmpty);
          expect(result.extractionMethod, 'file_no_text');
          expect(result.errorMessage, isNot(contains(dir.path)));
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );
  });
  // --- #937: figure budget (count / per-figure / total bytes / dedupe) ---
  group('DocumentExtractor figure budget (#937)', () {
    PdfPageImage pdfImage(int i, Uint8List bytes) =>
        PdfPageImage(pageNumber: i + 1, bytes: bytes, name: 'fig$i');

    test('caps figure count per source', () {
      final images = [
        for (var i = 0; i < DocumentExtractor.maxFiguresPerSource + 5; i++)
          pdfImage(i, Uint8List.fromList([i + 1])),
      ];

      final figures = DocumentExtractor.figuresFromPdfImages(images);

      expect(figures.length, DocumentExtractor.maxFiguresPerSource);
    });

    test('skips a figure over the per-figure byte cap', () {
      final images = [
        pdfImage(0, Uint8List(DocumentExtractor.maxBytesPerFigure + 1)),
      ];

      expect(DocumentExtractor.figuresFromPdfImages(images), isEmpty);
    });

    test('caps total figure bytes per source', () {
      const oneMiB = 1024 * 1024;
      final images = [
        for (var i = 0; i < 9; i++)
          pdfImage(i, Uint8List(oneMiB)..fillRange(0, oneMiB, i + 1)),
      ];

      final figures = DocumentExtractor.figuresFromPdfImages(images);

      final total = figures.fold<int>(0, (sum, f) => sum + f.bytes.length);
      expect(total, lessThanOrEqualTo(DocumentExtractor.maxTotalFigureBytes));
      expect(figures.length, DocumentExtractor.maxTotalFigureBytes ~/ oneMiB);
    });

    test('dedupes byte-identical figures', () {
      final bytes = Uint8List.fromList([1, 2, 3, 4]);
      final images = [pdfImage(0, bytes), pdfImage(1, bytes)];

      final figures = DocumentExtractor.figuresFromPdfImages(images);

      expect(figures.length, 1);
    });

    test('figureFromArchiveAsset rejects declared-oversize entry', () {
      final archive = Archive();
      archive.addFile(
        ArchiveFile(
          'media/big.png',
          DocumentExtractor.maxBytesPerFigure + 1,
          Uint8List.fromList([1, 2, 3]),
        ),
      );

      expect(
        DocumentExtractor.figureFromArchiveAsset(archive, 'media/big.png'),
        isNull,
      );
    });

    test(
      'DOCX adds the same image once per source, not once per reference',
      () async {
        final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
        const documentXml =
            '<w:document xmlns:w="w" xmlns:r="r" xmlns:a="a" xmlns:wp="wp">'
            '<w:body>'
            '<w:p><w:r><w:drawing><wp:inline>'
            '<a:blip r:embed="rId1"/>'
            '</wp:inline></w:drawing></w:r><w:r><w:t>First</w:t></w:r></w:p>'
            '<w:p><w:r><w:drawing><wp:inline>'
            '<a:blip r:embed="rId1"/>'
            '</wp:inline></w:drawing></w:r><w:r><w:t>Second</w:t></w:r></w:p>'
            '</w:body></w:document>';
        const relsXml =
            '<Relationships xmlns="r">'
            '<Relationship Id="rId1" Type="image" Target="media/image1.png"/>'
            '</Relationships>';
        final archive = Archive()
          ..addFile(
            ArchiveFile(
              'word/document.xml',
              utf8.encode(documentXml).length,
              utf8.encode(documentXml),
            ),
          )
          ..addFile(
            ArchiveFile(
              'word/_rels/document.xml.rels',
              utf8.encode(relsXml).length,
              utf8.encode(relsXml),
            ),
          )
          ..addFile(
            ArchiveFile('word/media/image1.png', pngBytes.length, pngBytes),
          );

        final dir = await Directory.systemTemp.createTemp('sk_docx_dedupe_937');
        try {
          final zipBytes = ZipEncoder().encode(archive);
          expect(zipBytes, isNotNull);
          final path = '${dir.path}/test.docx';
          await File(path).writeAsBytes(zipBytes!);

          final extractor = buildExtractor(
            const OcrExtractionResult(text: '', extractionMethod: 'x'),
          );
          final resultOutcome = await extractor.extractText(
            rawContent: 'file://$path',
            pickedFilePath: path,
            sourceType: SourceType.document,
          );
          expect(resultOutcome.isSuccess, isTrue);
          final result = resultOutcome.data!;

          expect(result.isError, isFalse, reason: result.errorMessage);
          expect(result.figures.length, 1);
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );
  });

  // --- #4026: DOCX figure collection goes through the per-source budget ---
  group('DocumentExtractor DOCX figure budget (#4026)', () {
    test('figures-only DOCX dedupes identical bytes from different media '
        'paths', () async {
      // No text paragraph on purpose: a figures-only DOCX returns an error
      // result that still carries the figures, and that result bypasses the
      // final _capFigures gate - so this assertion observes the collector
      // itself, not the last-line dedupe of a successful result.
      final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D]);
      const documentXml =
          '<w:document xmlns:w="w" xmlns:r="r" xmlns:a="a" xmlns:wp="wp">'
          '<w:body>'
          '<w:p><w:r><w:drawing><wp:inline>'
          '<a:blip r:embed="rId1"/>'
          '</wp:inline></w:drawing></w:r></w:p>'
          '<w:p><w:r><w:drawing><wp:inline>'
          '<a:blip r:embed="rId2"/>'
          '</wp:inline></w:drawing></w:r></w:p>'
          '</w:body></w:document>';
      const relsXml =
          '<Relationships xmlns="r">'
          '<Relationship Id="rId1" Type="image" Target="media/image1.png"/>'
          '<Relationship Id="rId2" Type="image" Target="media/image2.png"/>'
          '</Relationships>';
      final archive = Archive()
        ..addFile(
          ArchiveFile(
            'word/document.xml',
            utf8.encode(documentXml).length,
            utf8.encode(documentXml),
          ),
        )
        ..addFile(
          ArchiveFile(
            'word/_rels/document.xml.rels',
            utf8.encode(relsXml).length,
            utf8.encode(relsXml),
          ),
        )
        ..addFile(
          ArchiveFile('word/media/image1.png', pngBytes.length, pngBytes),
        )
        ..addFile(
          ArchiveFile('word/media/image2.png', pngBytes.length, pngBytes),
        );

      final dir = await Directory.systemTemp.createTemp('sk_docx_budget_4026');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/test.docx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        expect(result.isError, isTrue);
        expect(
          result.figures.length,
          1,
          reason: 'the budget gate dedupes identical bytes even when they '
              'are referenced through different media paths',
        );
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('archive figure reads stop before the total-byte budget is '
        'exceeded', () {
      const entryBytes = 1024 * 1024;
      final counters = List.generate(
        30,
        (i) => _CountingImageBytes(entryBytes, i),
      );
      final archive = Archive();
      for (var i = 0; i < counters.length; i++) {
        archive.addFile(
          ArchiveFile(
            'word/media/image$i.png',
            counters[i].length,
            counters[i],
          ),
        );
      }

      final figures = <SourceFigure>[];
      for (var i = 0; i < counters.length; i++) {
        DocumentExtractor.addArchiveFigureWithinBudget(
          archive,
          'word/media/image$i.png',
          figures,
        );
      }

      final retainedBytes = figures.fold<int>(
        0,
        (sum, f) => sum + f.bytes.length,
      );
      final inflatedEntries = counters.where((c) => c.reads > 0).length;
      expect(
        counters.first.reads,
        entryBytes,
        reason: 'the counting list measures a full inflation',
      );
      expect(
        figures.length,
        lessThanOrEqualTo(DocumentExtractor.maxFiguresPerSource),
      );
      expect(
        retainedBytes,
        lessThanOrEqualTo(DocumentExtractor.maxTotalFigureBytes),
      );
      expect(
        inflatedEntries,
        lessThanOrEqualTo(DocumentExtractor.maxTotalFigureBytes ~/ entryBytes),
        reason: 'entries beyond the total-byte budget must be skipped before '
            'their content is inflated',
      );
    });

    test('count cap is checked before an archive entry is inflated', () {
      final counting = _CountingImageBytes(1024, 1);
      final archive = Archive()
        ..addFile(ArchiveFile('word/media/a.png', counting.length, counting));
      final figures = <SourceFigure>[
        for (var i = 0; i < DocumentExtractor.maxFiguresPerSource; i++)
          SourceFigure(
            pageNumber: 0,
            bytes: Uint8List.fromList([i]),
            source: 'office',
          ),
      ];

      expect(
        DocumentExtractor.addArchiveFigureWithinBudget(
          archive,
          'word/media/a.png',
          figures,
        ),
        isFalse,
      );
      expect(counting.reads, 0);
    });
  });

  // --- #941: declared-size ceiling before inflation ---
  group('DocumentExtractor archive declared-size ceiling (#941)', () {
    test('within-budget archive has no size error', () {
      final archive = Archive()
        ..addFile(ArchiveFile('word/document.xml', 4, utf8.encode('<x/>')));

      expect(DocumentExtractor.archiveDeclaredSizeError(archive), isNull);
    });

    test('entry declaring over the per-entry ceiling is rejected', () {
      final archive = Archive()
        ..addFile(
          ArchiveFile(
            'word/document.xml',
            DocumentExtractor.maxArchiveEntryBytes + 1,
            utf8.encode('<x/>'),
          ),
        );

      final error = DocumentExtractor.archiveDeclaredSizeError(archive);

      expect(error, isNotNull);
      expect(error, contains('too large'));
    });

    test('entries whose declared total exceeds the ceiling are rejected', () {
      final archive = Archive();
      for (var i = 0; i < 5; i++) {
        archive.addFile(
          ArchiveFile(
            'entry$i.bin',
            DocumentExtractor.maxArchiveEntryBytes,
            Uint8List.fromList([1]),
          ),
        );
      }

      final error = DocumentExtractor.archiveDeclaredSizeError(archive);

      expect(error, isNotNull);
      expect(error, contains('total'));
    });

    test('crafted zip-bomb DOCX is rejected before inflation with a '
        'student-readable error', () async {
      const documentXml =
          '<w:document xmlns:w="w"><w:body>'
          '<w:p><w:r><w:t>Bomb</w:t></w:r></w:p>'
          '</w:body></w:document>';
      final archive = Archive()
        ..addFile(
          ArchiveFile(
            'word/document.xml',
            // Declared size lies: tiny actual content, huge header size.
            DocumentExtractor.maxArchiveEntryBytes + 1,
            utf8.encode(documentXml),
          ),
        );

      final dir = await Directory.systemTemp.createTemp('sk_zipbomb_941');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/bomb.docx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        expect(result.isError, isTrue);
        expect(result.errorMessage, contains('too large'));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    DocumentExtractor extractorWithPdf(PdfExtractor pdfExtractor) =>
        DocumentExtractor(
          modelId: 'm',
          localeName: 'en',
          ocrExtractor: FakeOcrExtractor(
            const OcrExtractionResult(text: '', extractionMethod: 'x'),
          ),
          pdfExtractor: pdfExtractor,
          transcriptionExtractor: FakeTranscriptionExtractor(),
        );

    test('password-protected Office file says so, without scan advice (#4206)',
        () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );
      final dir = await Directory.systemTemp.createTemp('sk_office_encrypted');
      try {
        for (final extension in ['docx', 'xlsx', 'pptx']) {
          final path = '${dir.path}/secret.$extension';
          await File(path).writeAsBytes(buildEncryptedOfficeFile());
          final result = (await extractor.extractText(
            rawContent: 'file://$path',
            pickedFilePath: path,
            sourceType: SourceType.document,
          )).data!;
          expect(result.text, isEmpty);
          expect(result.errorKind, ResultErrorKind.encryptedFile);
          expect(result.errorMessage, contains('password'));
          expect(result.errorMessage, isNot(contains('scan')));
        }

        // An old binary document is a compound file as well, but not locked.
        final path = '${dir.path}/old.doc';
        await File(path).writeAsBytes(
          buildCompoundFile(rootStreams: const ['WordDocument', '1Table']),
        );
        final old = (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        )).data!;
        expect(old.isError, isTrue);
        expect(old.errorKind, isNot(ResultErrorKind.encryptedFile));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('encrypted PDF surfaces typed error, never raw ciphertext (#1087)',
        () async {
      final extractor = extractorWithPdf(EncryptedPdfExtractor());
      final dir = await Directory.systemTemp.createTemp('sk_pdf_encrypted');
      final filePath = '${dir.path}/secret.pdf';
      await File(filePath).writeAsString(
        '%PDF-1.4 RAWSECRET-CIPHERTEXT-MARKER-0123456789 trailing padding',
      );
      try {
        final outcome = await extractor.extractText(
          rawContent: 'file://$filePath',
          pickedFilePath: filePath,
          sourceType: SourceType.pdf,
        );
        final result = outcome.data!;
        expect(result.errorKind, ResultErrorKind.encryptedFile);
        expect(result.errorMessage, contains('encrypted'));
        expect(result.extractionMethod, isNot(contains('encrypted')));
        expect(result.text, isNot(contains('RAWSECRET')));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('encrypted handling keys on errorKind, not on the message text',
        () async {
      final extractor = extractorWithPdf(MisleadingMessageEncryptedPdfExtractor());
      final dir = await Directory.systemTemp.createTemp('sk_pdf_encrypted_kind');
      final filePath = '${dir.path}/secret.pdf';
      await File(filePath).writeAsString(
        '%PDF-1.4 RAWSECRET-CIPHERTEXT-MARKER-0123456789 trailing padding',
      );
      try {
        final outcome = await extractor.extractText(
          rawContent: 'file://$filePath',
          pickedFilePath: filePath,
          sourceType: SourceType.pdf,
        );
        final result = outcome.data!;
        expect(result.errorKind, ResultErrorKind.encryptedFile);
        expect(result.text, isNot(contains('RAWSECRET')));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('legacy pdf_encrypted message prefix alone is not a protocol',
        () async {
      final extractor = extractorWithPdf(LegacyPrefixOnlyPdfExtractor());
      final dir = await Directory.systemTemp.createTemp('sk_pdf_encrypted_msg');
      final filePath = '${dir.path}/secret.pdf';
      await File(filePath).writeAsString(
        '%PDF-1.4 RAWSECRET-CIPHERTEXT-MARKER-0123456789 trailing padding',
      );
      try {
        final outcome = await extractor.extractText(
          rawContent: 'file://$filePath',
          pickedFilePath: filePath,
          sourceType: SourceType.pdf,
        );
        final result = outcome.data!;
        expect(result.errorKind, isNot(ResultErrorKind.encryptedFile));
        expect(result.extractionMethod, 'pdf_no_text');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('extracts DOCX image embedded in a table cell as a figure (#1100)',
        () async {
      final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      final documentXml =
          '<w:document xmlns:w="w" xmlns:r="r" xmlns:a="a" xmlns:wp="wp">'
          '<w:body>'
          '<w:tbl><w:tr>'
          '<w:tc><w:p><w:r><w:t>CellHeader</w:t></w:r></w:p></w:tc>'
          '<w:tc>'
          '<w:p><w:r><w:t>ChartCell</w:t></w:r></w:p>'
          '<w:p><w:r><w:drawing><wp:inline>'
          '<a:blip r:embed="rId1"/>'
          '</wp:inline></w:drawing></w:r></w:p>'
          '</w:tc>'
          '</w:tr></w:tbl>'
          '</w:body></w:document>';
      final relsXml = '<Relationships xmlns="r">'
          '<Relationship Id="rId1" Type="image" Target="media/image1.png"/>'
          '</Relationships>';
      final archive = Archive()
        ..addFile(ArchiveFile(
          'word/document.xml',
          utf8.encode(documentXml).length,
          utf8.encode(documentXml),
        ))
        ..addFile(ArchiveFile(
          'word/_rels/document.xml.rels',
          utf8.encode(relsXml).length,
          utf8.encode(relsXml),
        ))
        ..addFile(ArchiveFile(
          'word/media/image1.png',
          pngBytes.length,
          pngBytes,
        ));

      final dir = await Directory.systemTemp.createTemp('sk_docx_table_fig');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/table.docx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final outcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        final result = outcome.data!;

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.text, contains('ChartCell'));
        expect(result.figures.length, 1);
        expect(result.figures.single.bytes, pngBytes);
        expect(result.figures.single.mimeType, 'image/png');
        expect(result.figures.single.source, 'office');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test(
        'same DOCX image in two table cells yields exactly one figure '
        '(#1100)', () async {
      final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      final cellWithImage = '<w:tc>'
          '<w:p><w:r><w:drawing><wp:inline>'
          '<a:blip r:embed="rId1"/>'
          '</wp:inline></w:drawing></w:r></w:p>'
          '</w:tc>';
      final documentXml =
          '<w:document xmlns:w="w" xmlns:r="r" xmlns:a="a" xmlns:wp="wp">'
          '<w:body><w:tbl><w:tr>'
          '$cellWithImage$cellWithImage'
          '</w:tr></w:tbl></w:body></w:document>';
      final relsXml = '<Relationships xmlns="r">'
          '<Relationship Id="rId1" Type="image" Target="media/image1.png"/>'
          '</Relationships>';
      final archive = Archive()
        ..addFile(ArchiveFile(
          'word/document.xml',
          utf8.encode(documentXml).length,
          utf8.encode(documentXml),
        ))
        ..addFile(ArchiveFile(
          'word/_rels/document.xml.rels',
          utf8.encode(relsXml).length,
          utf8.encode(relsXml),
        ))
        ..addFile(ArchiveFile(
          'word/media/image1.png',
          pngBytes.length,
          pngBytes,
        ));

      final dir = await Directory.systemTemp.createTemp('sk_docx_table_dup');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/table-dup.docx';
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final outcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        final result = outcome.data!;

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.figures.length, 1);
        expect(result.figures.single.bytes, pngBytes);
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  // --- #1784, #1783, #1773, #1772: document_extractor hardening. ---
  group('DocumentExtractor phonetic/endnotes/nested-table/epub-ns batch', () {
    void addTextFile(Archive archive, String name, String content) {
      archive.addFile(
        ArchiveFile(name, utf8.encode(content).length, utf8.encode(content)),
      );
    }

    Future<ExtractionResult> extractArchive(
      Archive archive,
      String fileName,
    ) async {
      final dir = await Directory.systemTemp.createTemp('sk_doc_1784');
      try {
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        final path = '${dir.path}/$fileName';
        await File(path).writeAsBytes(zipBytes!);
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final outcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        return outcome.requireData(
          context: 'DocumentExtractor.extractArchive test helper',
        );
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('xlsx shared string excludes phonetic rPh/phoneticPr text (#1784)',
        () async {
      final archive = Archive();
      addTextFile(
        archive,
        'xl/sharedStrings.xml',
        '<sst><si><t>漢字</t><rPh sb="0" eb="2"><t>かんじ</t></rPh></si>'
        '<si><r><t>Plain</t></r><r><t>Text</t></r></si>'
        '<si><t>Base</t><phoneticPr><t>phoneticjunk</t></phoneticPr></si>'
        '</sst>',
      );
      addTextFile(
        archive,
        'xl/worksheets/sheet1.xml',
        '<worksheet><sheetData><row>'
        '<c t="s"><v>0</v></c><c t="s"><v>1</v></c><c t="s"><v>2</v></c>'
        '</row></sheetData></worksheet>',
      );

      final result = await extractArchive(archive, 'book.xlsx');

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('漢字'));
      expect(result.text, isNot(contains('かんじ')));
      expect(result.text, isNot(contains('漢字かんじ')));
      expect(result.text, contains('PlainText'));
      expect(result.text, contains('Base'));
      expect(result.text, isNot(contains('phoneticjunk')));
    });

    test('docx endnotes are extracted with an [id] marker (#1783)', () async {
      final archive = Archive();
      addTextFile(
        archive,
        'word/document.xml',
        '<w:document xmlns:w="urn:w"><w:body>'
        '<w:p><w:r><w:t>BodyText</w:t></w:r>'
        '<w:r><w:endnoteReference w:id="1"/></w:r></w:p>'
        '</w:body></w:document>',
      );
      addTextFile(
        archive,
        'word/endnotes.xml',
        '<w:endnotes xmlns:w="urn:w">'
        '<w:endnote w:id="1"><w:p><w:r><w:t>EndnoteTextHere</w:t></w:r>'
        '</w:p></w:endnote>'
        '<w:endnote w:id="0"><w:p><w:r><w:t>SeparatorJunk</w:t></w:r>'
        '</w:p></w:endnote>'
        '</w:endnotes>',
      );

      final result = await extractArchive(archive, 'test.docx');

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('BodyText'));
      expect(result.text, contains('[1]'));
      expect(result.text, contains('**Endnotes:**'));
      expect(result.text, contains('EndnoteTextHere'));
      expect(result.text, isNot(contains('SeparatorJunk')));
    });

    test('docx nested table text appears exactly once (#1773)', () async {
      final archive = Archive();
      addTextFile(
        archive,
        'word/document.xml',
        '<w:document xmlns:w="urn:w"><w:body>'
        '<w:tbl><w:tr><w:tc>'
        '<w:p><w:r><w:t>OuterText</w:t></w:r></w:p>'
        '<w:tbl><w:tr><w:tc>'
        '<w:p><w:r><w:t>NestedText</w:t></w:r></w:p>'
        '</w:tc></w:tr></w:tbl>'
        '</w:tc></w:tr></w:tbl>'
        '</w:body></w:document>',
      );

      final result = await extractArchive(archive, 'test.docx');

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect('NestedText'.allMatches(result.text).length, 1,
          reason: result.text);
      expect('OuterText'.allMatches(result.text).length, 1,
          reason: result.text);
    });

    test('odt nested table text appears exactly once (#1773)', () async {
      final archive = Archive();
      addTextFile(
        archive,
        'content.xml',
        '<office:document-content xmlns:office="urn:o" '
        'xmlns:text="urn:t" xmlns:table="urn:tbl" xmlns:xlink="urn:x">'
        '<office:text>'
        '<table:table><table:table-row><table:table-cell>'
        '<text:p>OuterOdt</text:p>'
        '<table:table><table:table-row><table:table-cell>'
        '<text:p>NestedOdtText</text:p>'
        '</table:table-cell></table:table-row></table:table>'
        '</table:table-cell></table:table-row></table:table>'
        '</office:text></office:document-content>',
      );

      final result = await extractArchive(archive, 'doc.odt');

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect('NestedOdtText'.allMatches(result.text).length, 1,
          reason: result.text);
      expect('OuterOdt'.allMatches(result.text).length, 1,
          reason: result.text);
    });

    test('epub with prefixed OPF parses chapters (#1772)', () async {
      final archive = Archive();
      addTextFile(
        archive,
        'META-INF/container.xml',
        '<opf:container xmlns:opf="urn:container"><opf:rootfiles>'
        '<opf:rootfile full-path="OEBPS/content.opf" '
        'media-type="application/oebps-package+xml"/>'
        '</opf:rootfiles></opf:container>',
      );
      addTextFile(
        archive,
        'OEBPS/content.opf',
        '<opf:package xmlns:opf="http://www.idpf.org/2007/opf" '
        'version="3.0"><opf:manifest>'
        '<opf:item id="c1" href="chapter1.xhtml" '
        'media-type="application/xhtml+xml"/>'
        '</opf:manifest><opf:spine><opf:itemref idref="c1"/></opf:spine>'
        '</opf:package>',
      );
      addTextFile(
        archive,
        'OEBPS/chapter1.xhtml',
        '<html><body><p>PrefixedChapterText</p></body></html>',
      );

      final result = await extractArchive(archive, 'book.epub');

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.extractionMethod, 'epub_parsed');
      expect(result.text, contains('PrefixedChapterText'));
    });
  });


  group('DocumentExtractor iWork packages (#3357)', () {
    /// Minimal uncompressed PDF with one text-bearing page, matching what the
    /// real PdfExtractor can parse (same shape as the pdf_extractor tests).
    Uint8List previewPdf(String text) {
      const fontNum = 5;
      final content = 'BT /F1 12 Tf 72 720 Td ($text) Tj ET';
      final buffer = StringBuffer('%PDF-1.4\n');
      buffer.writeln('1 0 obj');
      buffer.writeln('<< /Type /Catalog /Pages 2 0 R >>');
      buffer.writeln('endobj');
      buffer.writeln('2 0 obj');
      buffer.writeln('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
      buffer.writeln('endobj');
      buffer.writeln('3 0 obj');
      buffer.writeln('<< /Type /Page /Parent 2 0 R /Contents 4 0 R '
          '/Resources << /Font << /F1 $fontNum 0 R >> >> >>');
      buffer.writeln('endobj');
      buffer.writeln('4 0 obj');
      buffer.writeln('<< /Length ${content.length} >>');
      buffer.writeln('stream');
      buffer.write(content);
      buffer.writeln();
      buffer.writeln('endstream');
      buffer.writeln('endobj');
      buffer.writeln('$fontNum 0 obj');
      buffer.writeln(
          '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
      buffer.writeln('endobj');
      buffer.writeln('trailer');
      buffer.writeln('<< /Root 1 0 R >>');
      buffer.writeln('startxref');
      buffer.writeln('0');
      buffer.writeln('%%EOF');
      return Uint8List.fromList(buffer.toString().codeUnits);
    }

    Future<Result<ExtractionResult>> extractIwork(
      Archive archive,
      String fileName, {
      bool realPdf = false,
    }) async {
      final dir = await Directory.systemTemp.createTemp('sk_iwork');
      try {
        final path = '${dir.path}/$fileName';
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        await File(path).writeAsBytes(zipBytes!);
        final extractor = realPdf
            ? buildExtractorWithRealPdf()
            : buildExtractor(
                const OcrExtractionResult(text: '', extractionMethod: 'x'),
              );
        return await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
      } finally {
        await dir.delete(recursive: true);
      }
    }

    test('extracts text from a legacy package (index.xml)', () async {
      final archive = Archive()
        ..addFile(ArchiveFile(
          'index.xml',
          utf8.encode(
            '<document><body><t>Legacy Pages Heading</t>'
            '<t>Legacy body paragraph.</t></body></document>',
          ).length,
          utf8.encode(
            '<document><body><t>Legacy Pages Heading</t>'
            '<t>Legacy body paragraph.</t></body></document>',
          ),
        ));

      final resultOutcome = await extractIwork(archive, 'legacy.pages');
      expect(resultOutcome.isSuccess, isTrue, reason: resultOutcome.error);
      final result = resultOutcome.data!;

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('Legacy Pages Heading'));
      expect(result.extractionMethod, 'pages_parsed');
    });

    test('extracts the QuickLook preview PDF of a modern package', () async {
      final pdf = previewPdf('Modern Preview Text');
      final archive = Archive()
        ..addFile(ArchiveFile(
          'Index/Document.iwa',
          4,
          Uint8List.fromList([1, 2, 3, 4]),
        ))
        ..addFile(ArchiveFile('QuickLook/Preview.pdf', pdf.length, pdf));

      final resultOutcome =
          await extractIwork(archive, 'modern.pages', realPdf: true);
      expect(resultOutcome.isSuccess, isTrue, reason: resultOutcome.error);
      final result = resultOutcome.data!;

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('Modern Preview Text'));
      expect(result.extractionMethod, 'pages_parsed');
    });

    test('a modern package without a preview gets a precise error', () async {
      final archive = Archive()
        ..addFile(ArchiveFile(
          'Index/Document.iwa',
          4,
          Uint8List.fromList([1, 2, 3, 4]),
        ));

      final resultOutcome = await extractIwork(archive, 'modern.key');
      // The extractor reports this as an extraction-level failure carried by
      // a successful Result (nothing threw), so assert both layers.
      expect(resultOutcome.isSuccess, isTrue, reason: resultOutcome.error);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'key_no_text');
      expect(result.errorMessage, contains('modern iWork package'));
      expect(result.errorMessage, contains('export'));
      expect(
        result.errorMessage,
        isNot(contains('empty, corrupt, or in an unsupported format')),
      );
    });
  });

  // --- #954: EPUB embedded images ---
  group('DocumentExtractor EPUB figures (#954)', () {
    test(
      'EPUB with embedded images yields figures like the equivalent DOCX',
      () async {
        final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1]);
        final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 2]);
        const containerXml =
            '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
            '<rootfiles><rootfile full-path="OEBPS/content.opf"/>'
            '</rootfiles></container>';
        const opfXml =
            '<package xmlns="http://www.idpf.org/2007/opf">'
            '<manifest>'
            '<item id="ch1" href="Text/ch1.xhtml" '
            'media-type="application/xhtml+xml"/>'
            '<item id="img1" href="Images/pic1.png" media-type="image/png"/>'
            '<item id="img2" href="Images/pic2.jpg" media-type="image/jpeg"/>'
            '<item id="img1dup" href="Images/pic1.png" media-type="image/png"/>'
            '</manifest>'
            '<spine><itemref idref="ch1"/></spine>'
            '</package>';
        const chapterXml =
            '<html><body><p>Chapter one text about cells and diagrams.</p>'
            '</body></html>';
        final archive = Archive()
          ..addFile(
            ArchiveFile(
              'META-INF/container.xml',
              utf8.encode(containerXml).length,
              utf8.encode(containerXml),
            ),
          )
          ..addFile(
            ArchiveFile(
              'OEBPS/content.opf',
              utf8.encode(opfXml).length,
              utf8.encode(opfXml),
            ),
          )
          ..addFile(
            ArchiveFile(
              'OEBPS/Text/ch1.xhtml',
              utf8.encode(chapterXml).length,
              utf8.encode(chapterXml),
            ),
          )
          ..addFile(
            ArchiveFile('OEBPS/Images/pic1.png', pngBytes.length, pngBytes),
          )
          ..addFile(
            ArchiveFile('OEBPS/Images/pic2.jpg', jpegBytes.length, jpegBytes),
          );

        final dir = await Directory.systemTemp.createTemp('sk_epub_954');
        try {
          final zipBytes = ZipEncoder().encode(archive);
          expect(zipBytes, isNotNull);
          final path = '${dir.path}/book.epub';
          await File(path).writeAsBytes(zipBytes!);

          final extractor = buildExtractor(
            const OcrExtractionResult(text: '', extractionMethod: 'x'),
          );
          final resultOutcome = await extractor.extractText(
            rawContent: 'file://$path',
            pickedFilePath: path,
            sourceType: SourceType.document,
          );
          expect(resultOutcome.isSuccess, isTrue);
          final result = resultOutcome.data!;

          expect(result.isError, isFalse, reason: result.errorMessage);
          expect(result.text, contains('Chapter one text'));
          // pic1 appears twice in the manifest (img1 + img1dup) but is
          // collected once; pic2 is the only other image.
          expect(result.figures.length, 2);
          expect(result.figures[0].bytes, pngBytes);
          expect(result.figures[0].mimeType, 'image/png');
          expect(result.figures[0].source, 'epub');
          expect(result.figures[1].bytes, jpegBytes);
          expect(result.figures[1].mimeType, 'image/jpeg');
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );
  });

  // --- #4075: one undecodable OOXML part must not discard the document ---
  group('DocumentExtractor OOXML part isolation (#4075)', () {
    Future<ExtractionResult> extractArchive(
      Archive archive,
      String fileName,
    ) async {
      final dir = await Directory.systemTemp.createTemp('sk_ooxml_4075');
      try {
        final path = '${dir.path}/$fileName';
        final zipBytes = ZipEncoder().encode(archive);
        expect(zipBytes, isNotNull);
        await File(path).writeAsBytes(zipBytes!);

        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );
        final outcome = await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        );
        expect(outcome.isSuccess, isTrue, reason: outcome.error);
        return outcome.data!;
      } finally {
        await dir.delete(recursive: true);
      }
    }

    ArchiveFile badPart(String name) => ArchiveFile(name, 2, [0xFF, 0xFE]);

    ArchiveFile goodPart(String name, String xml) {
      final bytes = utf8.encode(xml);
      return ArchiveFile(name, bytes.length, bytes);
    }

    test('XLSX keeps readable sheets when one sheet is undecodable', () async {
      final archive = Archive()
        ..addFile(badPart('xl/worksheets/sheet1.xml'))
        ..addFile(
          goodPart(
            'xl/worksheets/sheet2.xml',
            '<worksheet><sheetData><row><c><v>KEPT-SHEET</v></c></row>'
                '</sheetData></worksheet>',
          ),
        );

      final result = await extractArchive(archive, 'book.xlsx');

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('KEPT-SHEET'));
    });

    test(
      'XLSX reports a typed failure when every sheet is undecodable',
      () async {
        final archive = Archive()..addFile(badPart('xl/worksheets/sheet1.xml'));

        final result = await extractArchive(archive, 'book.xlsx');

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.errorMessage, contains('XLSX'));
      },
    );

    test('PPTX keeps readable slides when one slide is undecodable', () async {
      final archive = Archive()
        ..addFile(badPart('ppt/slides/slide1.xml'))
        ..addFile(
          goodPart(
            'ppt/slides/slide2.xml',
            '<p:sld xmlns:p="p" xmlns:a="a"><p:sp><a:t>KEPT-SLIDE</a:t>'
                '</p:sp></p:sld>',
          ),
        );

      final result = await extractArchive(archive, 'deck.pptx');

      expect(result.isError, isFalse, reason: result.errorMessage);
      expect(result.text, contains('KEPT-SLIDE'));
    });

    test(
      'PPTX keeps presentation page numbers around an undecodable slide',
      () async {
        // #4119: presented 3,1,2 with the middle slide (slide1) corrupt. The
        // surviving slides must keep pages 1 and 3 of the presentation, not
        // the part-name order, and the corrupt slide must not shift them.
        final jpegA = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0xA]);
        final jpegB = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0xB]);
        final archive = Archive()
          ..addFile(badPart('ppt/slides/slide1.xml'))
          ..addFile(
            goodPart(
              'ppt/slides/slide2.xml',
              '<p:sld xmlns:p="p" xmlns:a="a"><p:sp><a:t>LAST-SLIDE</a:t>'
                  '</p:sp><p:pic><a:blip r:embed="rId2"/></p:pic></p:sld>',
            ),
          )
          ..addFile(
            goodPart(
              'ppt/slides/slide3.xml',
              '<p:sld xmlns:p="p" xmlns:a="a"><p:sp><a:t>FIRST-SLIDE</a:t>'
                  '</p:sp><p:pic><a:blip r:embed="rId2"/></p:pic></p:sld>',
            ),
          )
          ..addFile(
            goodPart(
              'ppt/slides/_rels/slide2.xml.rels',
              '<Relationships xmlns="r">'
                  '<Relationship Id="rId2" Type="image" '
                  'Target="../media/image-b.jpeg"/>'
                  '</Relationships>',
            ),
          )
          ..addFile(
            goodPart(
              'ppt/slides/_rels/slide3.xml.rels',
              '<Relationships xmlns="r">'
                  '<Relationship Id="rId2" Type="image" '
                  'Target="../media/image-a.jpeg"/>'
                  '</Relationships>',
            ),
          )
          ..addFile(
            ArchiveFile('ppt/media/image-a.jpeg', jpegA.length, jpegA),
          )
          ..addFile(
            ArchiveFile('ppt/media/image-b.jpeg', jpegB.length, jpegB),
          )
          ..addFile(
            goodPart(
              'ppt/presentation.xml',
              '<p:presentation xmlns:p="p" xmlns:r="r"><p:sldIdLst>'
                  '<p:sldId id="256" r:id="rId3"/>'
                  '<p:sldId id="257" r:id="rId1"/>'
                  '<p:sldId id="258" r:id="rId2"/>'
                  '</p:sldIdLst></p:presentation>',
            ),
          )
          ..addFile(
            goodPart(
              'ppt/_rels/presentation.xml.rels',
              '<Relationships xmlns="r">'
                  '<Relationship Id="rId1" Target="slides/slide1.xml"/>'
                  '<Relationship Id="rId2" Target="slides/slide2.xml"/>'
                  '<Relationship Id="rId3" Target="slides/slide3.xml"/>'
                  '</Relationships>',
            ),
          );

        final result = await extractArchive(archive, 'deck.pptx');

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.text, contains('FIRST-SLIDE'));
        expect(result.text, contains('LAST-SLIDE'));
        expect(result.figures.length, 2);
        expect(result.figures.first.pageNumber, 1);
        expect(result.figures.first.bytes, orderedEquals(jpegA));
        expect(result.figures.last.pageNumber, 3);
        expect(result.figures.last.bytes, orderedEquals(jpegB));
      },
    );

    test(
      'PPTX reports a typed failure when every slide is undecodable',
      () async {
        final archive = Archive()..addFile(badPart('ppt/slides/slide1.xml'));

        final result = await extractArchive(archive, 'deck.pptx');

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.errorMessage, contains('PPTX'));
      },
    );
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
        return (await extractor.extractText(
          rawContent: 'file://$filePath',
          pickedFilePath: filePath,
          sourceType: SourceType.pdf,
        ))
            .data!;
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
        return (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        ))
            .data!;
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
        return (await extractor.extractText(
          rawContent: 'file://$path',
          pickedFilePath: path,
          sourceType: SourceType.document,
        ))
            .data!;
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

  // --- #3496: file:// content is only opened for the picker-provided path. ---
  group('DocumentExtractor local file trust (#3496)', () {
    test('rejects a pasted file:// reference without reading it', () async {
      final dir = await Directory.systemTemp.createTemp('sk_trust_3496');
      try {
        final path = '${dir.path}/secret.txt';
        await File(path).writeAsString('TOP SECRET CONTENT');
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );

        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.lectureNotes,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.text, isNot(contains('TOP SECRET')));
        expect(result.extractionMethod, 'file_uri_untrusted');
        expect(result.errorMessage, untrustedLocalFileUriMessage);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('rejects a file:// path that is not the picked one', () async {
      final dir = await Directory.systemTemp.createTemp('sk_trust_3496_mismatch');
      try {
        final secret = '${dir.path}/secret.txt';
        final picked = '${dir.path}/picked.txt';
        await File(secret).writeAsString('TOP SECRET CONTENT');
        await File(picked).writeAsString('picked content');
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );

        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$secret',
          sourceType: SourceType.document,
          pickedFilePath: picked,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        expect(result.isError, isTrue);
        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'file_uri_untrusted');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('still extracts the picked .txt file', () async {
      final dir = await Directory.systemTemp.createTemp('sk_trust_3496_ok');
      try {
        final path = '${dir.path}/notes.txt';
        await File(path).writeAsString('Readable picked notes.');
        final extractor = buildExtractor(
          const OcrExtractionResult(text: '', extractionMethod: 'x'),
        );

        final resultOutcome = await extractor.extractText(
          rawContent: 'file://$path',
          sourceType: SourceType.lectureNotes,
          pickedFilePath: path,
        );
        expect(resultOutcome.isSuccess, isTrue);
        final result = resultOutcome.data!;

        expect(result.isError, isFalse, reason: result.errorMessage);
        expect(result.text, 'Readable picked notes.');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('rejects a file:// source URL even with plain text content', () async {
      final extractor = buildExtractor(
        const OcrExtractionResult(text: '', extractionMethod: 'x'),
      );

      final resultOutcome = await extractor.extractText(
        rawContent: 'plain pasted notes',
        sourceType: SourceType.audio,
        sourceUrl: 'file:///etc/passwd',
      );
      expect(resultOutcome.isSuccess, isTrue);
      final result = resultOutcome.data!;

      expect(result.isError, isTrue);
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'file_uri_untrusted');
    });
  });

}
