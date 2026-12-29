import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/data/extraction/ml_kit_ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/utils/local_file_uri.dart';
import 'package:studyking/core/errors/result.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

class FakeOcrEngine implements OcrEngine {
  final String engineName;
  final Result<OcrEngineResult> Function(OcrImageInput input)? handler;
  final List<OcrImageInput> calls = [];

  FakeOcrEngine(this.engineName, [this.handler]);

  @override
  String get name => engineName;

  @override
  bool get supportsConfidence => true;

  @override
  Future<Result<OcrEngineResult>> recognize(OcrImageInput input) async {
    calls.add(input);
    if (handler != null) return handler!(input);
    return Result.failure('not configured');
  }
}

String base64Image(String content) => base64Encode(utf8.encode(content));

// ---------------------------------------------------------------------------
// OcrMode
// ---------------------------------------------------------------------------

void main() {
  group('OcrMode', () {
    test('fromString maps known values case-insensitively', () {
      expect(OcrMode.fromString('FAST'), OcrMode.fast);
      expect(OcrMode.fromString('accurate'), OcrMode.accurate);
      expect(OcrMode.fromString(' hybrid '), OcrMode.hybrid);
    });

    test('fromString defaults to hybrid for unknown/null', () {
      expect(OcrMode.fromString(null), OcrMode.hybrid);
      expect(OcrMode.fromString('bogus'), OcrMode.hybrid);
    });

    test('prefersOnDeviceFirst is false only for accurate', () {
      expect(OcrMode.fast.prefersOnDeviceFirst, isTrue);
      expect(OcrMode.hybrid.prefersOnDeviceFirst, isTrue);
      expect(OcrMode.accurate.prefersOnDeviceFirst, isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // OcrExtractionResult
  // -------------------------------------------------------------------------

  group('OcrExtractionResult', () {
    test('isError reflects errorMessage', () {
      expect(
        const OcrExtractionResult(
          text: '',
          extractionMethod: 't',
          errorMessage: 'e',
        ).isError,
        isTrue,
      );
      expect(
        const OcrExtractionResult(text: 'x', extractionMethod: 't').isError,
        isFalse,
      );
    });

    test('stores and omits confidence', () {
      expect(
        const OcrExtractionResult(
          text: 'x',
          confidence: 0.9,
          extractionMethod: 't',
        ).confidence,
        0.9,
      );
      expect(
        const OcrExtractionResult(text: 'x', extractionMethod: 't').confidence,
        isNull,
      );
    });
  });

  // -------------------------------------------------------------------------
  // OcrExtractor orchestration
  // -------------------------------------------------------------------------

  group('OcrExtractor', () {
    late FakeOcrEngine mlKit;
    late FakeOcrEngine llm;

    OcrExtractor runWith({
      required OcrMode mode,
      Result<OcrEngineResult>? mlKitResult,
      Result<OcrEngineResult>? llmResult,
    }) {
      mlKit = FakeOcrEngine(
        'ml_kit',
        (_) => mlKitResult ?? Result.failure('ml_kit_unavailable'),
      );
      llm = FakeOcrEngine('llm', (_) => llmResult ?? Result.failure('no_llm'));
      final extractor = OcrExtractor(
        mode: mode,
        mlKitEngine: mlKit,
        llmEngine: llm,
        modelId: 'm',
        localeName: 'en',
      );
      return extractor;
    }

    final highConf = OcrEngineResult(
      text: 'on-device text',
      confidence: 0.95,
      segments: const [OcrSegment('on-device text', 0.95)],
      engineName: 'ml_kit',
    );
    final lowConf = OcrEngineResult(
      text: 'fuzzy text',
      confidence: 0.3,
      segments: const [OcrSegment('fuzzy text', 0.3)],
      engineName: 'ml_kit',
    );
    final llmResult = OcrEngineResult(
      text: 'ai text',
      confidence: 0.7,
      segments: const [OcrSegment('ai text', 0.7)],
      engineName: 'llm',
    );

    test('fast mode uses the on-device result when it succeeds', () async {
      final extractor = runWith(
        mode: OcrMode.fast,
        mlKitResult: Result.success(highConf),
      );
      final result = await extractor.extractText(
        rawContent: base64Image('scan'),
        sourceUrl: null,
      );
      expect(result.text, 'on-device text');
      expect(result.confidence, 0.95);
      expect(result.extractionMethod, 'ml_kit');
      expect(llm.calls, isEmpty);
    });

    test(
      'fast mode falls back to the LLM when on-device is unavailable (#1515)',
      () async {
        final extractor = runWith(
          mode: OcrMode.fast,
          mlKitResult: Result.failure('ml_kit_unavailable'),
          llmResult: Result.success(llmResult),
        );
        final result = await extractor.extractText(
          rawContent: base64Image('scan'),
          sourceUrl: null,
        );
        expect(result.text, 'ai text');
        expect(result.extractionMethod, 'llm_fallback');
        expect(mlKit.calls, isNotEmpty);
        expect(llm.calls, isNotEmpty);
      },
    );

    test('fast mode does not escalate on low confidence (#1515)', () async {
      final extractor = runWith(
        mode: OcrMode.fast,
        mlKitResult: Result.success(lowConf),
        llmResult: Result.success(llmResult),
      );
      final result = await extractor.extractText(
        rawContent: base64Image('scan'),
        sourceUrl: null,
      );
      // Fast mode stays cheap: a successful on-device read is final even
      // when its confidence is low - only hybrid re-runs the LLM.
      expect(result.text, 'fuzzy text');
      expect(result.extractionMethod, 'ml_kit');
      expect(llm.calls, isEmpty);
    });

    test(
      'fast mode does not escalate when on-device succeeds with no text (#1515)',
      () async {
        final blank = OcrEngineResult(
          text: '',
          confidence: null,
          segments: const [],
          engineName: 'ml_kit',
        );
        final extractor = runWith(
          mode: OcrMode.fast,
          mlKitResult: Result.success(blank),
          llmResult: Result.success(llmResult),
        );
        final result = await extractor.extractText(
          rawContent: base64Image('blank scan'),
          sourceUrl: null,
        );
        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'ocr_no_text');
        expect(llm.calls, isEmpty);
      },
    );

    test('fast mode reports an error when both engines fail (#1515)', () async {
      final extractor = runWith(
        mode: OcrMode.fast,
        mlKitResult: Result.failure('ml_kit_unavailable'),
        llmResult: Result.failure('no_llm_missing_key'),
      );
      final result = await extractor.extractText(
        rawContent: base64Image('scan'),
        sourceUrl: null,
      );
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'ocr_error');
      expect(result.errorMessage, contains('no_llm_missing_key'));
    });

    test('accurate mode uses only the LLM engine', () async {
      final extractor = runWith(
        mode: OcrMode.accurate,
        llmResult: Result.success(llmResult),
      );
      final result = await extractor.extractText(
        rawContent: base64Image('scan'),
        sourceUrl: null,
      );
      expect(result.text, 'ai text');
      expect(result.extractionMethod, 'llm');
      expect(mlKit.calls, isEmpty);
    });

    test('hybrid uses on-device result when confidence is high', () async {
      final extractor = runWith(
        mode: OcrMode.hybrid,
        mlKitResult: Result.success(highConf),
      );
      final result = await extractor.extractText(
        rawContent: base64Image('scan'),
        sourceUrl: null,
      );
      expect(result.text, 'on-device text');
      expect(result.extractionMethod, 'ml_kit_primary');
      expect(llm.calls, isEmpty);
    });

    test('hybrid falls back to LLM when on-device confidence is low', () async {
      final extractor = runWith(
        mode: OcrMode.hybrid,
        mlKitResult: Result.success(lowConf),
        llmResult: Result.success(llmResult),
      );
      final result = await extractor.extractText(
        rawContent: base64Image('scan'),
        sourceUrl: null,
      );
      expect(result.text, 'ai text');
      expect(result.extractionMethod, 'llm_fallback');
      expect(mlKit.calls, isNotEmpty);
      expect(llm.calls, isNotEmpty);
    });

    test('hybrid falls back to LLM when on-device engine fails', () async {
      final extractor = runWith(
        mode: OcrMode.hybrid,
        mlKitResult: Result.failure('ml_kit_unavailable'),
        llmResult: Result.success(llmResult),
      );
      final result = await extractor.extractText(
        rawContent: base64Image('scan'),
        sourceUrl: null,
      );
      expect(result.text, 'ai text');
      expect(result.extractionMethod, 'llm_fallback');
    });

    test(
      'returns ocr_error with last engine message when both engines fail',
      () async {
        final extractor = runWith(
          mode: OcrMode.hybrid,
          mlKitResult: Result.failure('unavailable'),
          llmResult: Result.failure('no_llm_missing_key'),
        );
        final result = await extractor.extractText(
          rawContent: base64Image('scan'),
          sourceUrl: null,
        );
        expect(result.text, isEmpty);
        expect(result.isError, isTrue);
        expect(result.extractionMethod, 'ocr_error');
        // The last engine's underlying message is surfaced, not swallowed.
        expect(result.errorMessage, contains('no_llm_missing_key'));
        expect(result.errorMessage, contains('llm'));
      },
    );

    test('blank image yields a non-error empty result', () async {
      final blank = OcrEngineResult(
        text: '',
        confidence: null,
        segments: const [],
        engineName: 'ml_kit',
      );
      final extractor = runWith(
        mode: OcrMode.fast,
        mlKitResult: Result.success(blank),
      );
      final result = await extractor.extractText(
        rawContent: base64Image('blank scan'),
        sourceUrl: null,
      );
      expect(result.text, isEmpty);
      expect(result.isError, isFalse);
      expect(result.errorMessage, isNull);
      expect(result.extractionMethod, 'ocr_no_text');
    });

    test(
      'one engine fails and the other succeeds empty is not an error',
      () async {
        final blank = OcrEngineResult(
          text: '',
          confidence: null,
          segments: const [],
          engineName: 'llm',
        );
        final extractor = runWith(
          mode: OcrMode.hybrid,
          mlKitResult: Result.failure('ml_kit_unavailable'),
          llmResult: Result.success(blank),
        );
        final result = await extractor.extractText(
          rawContent: base64Image('blank scan'),
          sourceUrl: null,
        );
        expect(result.text, isEmpty);
        expect(result.isError, isFalse);
        expect(result.extractionMethod, 'ocr_no_text');
      },
    );

    test('reports actual (non-hardcoded) confidence from the engine', () async {
      final custom = OcrEngineResult(
        text: 'x',
        confidence: 0.42,
        segments: const [OcrSegment('x', 0.42)],
        engineName: 'ml_kit',
      );
      final extractor = runWith(
        mode: OcrMode.fast,
        mlKitResult: Result.success(custom),
      );
      final result = await extractor.extractText(
        rawContent: base64Image('scan'),
        sourceUrl: null,
      );
      expect(result.confidence, 0.42);
    });

    test('resolves file input to bytes before calling engines', () async {
      final dir = Directory.systemTemp.createTempSync('ocr_in_test_');
      try {
        final file = File('${dir.path}/img.png');
        await file.writeAsBytes([1, 2, 3, 4]);
        final extractor = runWith(
          mode: OcrMode.fast,
          mlKitResult: Result.success(highConf),
        );
        await extractor.extractText(
          rawContent: 'file://${file.path}',
          pickedFilePath: file.path,
          sourceUrl: null,
        );
        expect(mlKit.calls.single.bytes, isNotEmpty);
        expect(mlKit.calls.single.filePath, file.path);
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('valid long base64 is decoded and passed to the engine', () async {
      final payload = 'x' * 200;
      final extractor = runWith(
        mode: OcrMode.fast,
        mlKitResult: Result.success(highConf),
      );
      final result = await extractor.extractText(
        rawContent: base64Image(payload),
        sourceUrl: null,
      );
      expect(result.text, 'on-device text');
      expect(mlKit.calls.single.bytes, utf8.encode(payload));
    });

    test('oversized base64 is rejected before decode/engine call', () async {
      final limit = 4 * ((OcrExtractor.maxImageBytes + 2) ~/ 3);
      final extractor = runWith(
        mode: OcrMode.fast,
        mlKitResult: Result.success(highConf),
      );
      final result = await extractor.extractText(
        rawContent: 'A' * (limit + 4),
        sourceUrl: null,
      );
      expect(mlKit.calls, isEmpty);
      expect(result.text, isEmpty);
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'ocr_input_too_large');
      expect(result.extractionMethod, isNot('ocr_input_unreadable'));
      expect(result.errorMessage, contains('size ceiling'));
    });

    test(
      'malformed base64 tail yields a distinct invalid-base64 error',
      () async {
        final extractor = runWith(
          mode: OcrMode.fast,
          mlKitResult: Result.success(highConf),
        );
        final result = await extractor.extractText(
          // First 100 chars are valid base64; the tail is not.
          rawContent: '${'A' * 120}!!!not-base64!!!',
          sourceUrl: null,
        );
        expect(mlKit.calls, isEmpty);
        expect(result.text, isEmpty);
        expect(result.isError, isTrue);
        expect(result.extractionMethod, 'ocr_input_invalid_base64');
        expect(result.extractionMethod, isNot('ocr_input_unreadable'));
        expect(result.errorMessage, contains('Invalid base64'));
      },
    );

    test('accepts a base64 payload decoding to exactly the ceiling', () async {
      // 4 * ceil(n / 3) chars with '==' padding decodes to exactly n bytes.
      final maxBase64Length = 4 * ((OcrExtractor.maxImageBytes + 2) ~/ 3);
      final payload = '${'A' * (maxBase64Length - 2)}==';
      final extractor = runWith(
        mode: OcrMode.fast,
        mlKitResult: Result.success(highConf),
      );
      final result = await extractor.extractText(
        rawContent: payload,
        sourceUrl: null,
      );
      expect(result.text, 'on-device text');
      expect(mlKit.calls.single.bytes, hasLength(OcrExtractor.maxImageBytes));
    });

    test('rejects a base64 payload one byte past the ceiling', () async {
      final maxBase64Length = 4 * ((OcrExtractor.maxImageBytes + 2) ~/ 3);
      // '=' padding: the same char count as the exactly-at-ceiling payload
      // decodes to one byte more, so the padding-aware check must reject it.
      final payload = '${'A' * (maxBase64Length - 1)}=';
      final extractor = runWith(
        mode: OcrMode.fast,
        mlKitResult: Result.success(highConf),
      );
      final result = await extractor.extractText(
        rawContent: payload,
        sourceUrl: null,
      );
      expect(mlKit.calls, isEmpty);
      expect(result.text, isEmpty);
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'ocr_input_too_large');
      expect(result.errorMessage, contains('size ceiling'));
    });

    test('rejects an oversized data: image URL before the engine call',
        () async {
      final maxBase64Length = 4 * ((OcrExtractor.maxImageBytes + 2) ~/ 3);
      final dataUrl = 'data:image/png;base64,${'A' * (maxBase64Length + 4)}';
      final extractor = runWith(
        mode: OcrMode.fast,
        mlKitResult: Result.success(highConf),
      );
      final result = await extractor.extractText(
        rawContent: dataUrl,
        sourceUrl: null,
      );
      expect(mlKit.calls, isEmpty);
      expect(result.text, isEmpty);
      expect(result.isError, isTrue);
      expect(result.extractionMethod, 'ocr_input_too_large');
      expect(result.extractionMethod, isNot('ocr_input_unreadable'));
      expect(result.errorMessage, contains('size ceiling'));
    });

    test('rejects a data: image URL one byte past the ceiling', () async {
      final maxBase64Length = 4 * ((OcrExtractor.maxImageBytes + 2) ~/ 3);
      final dataUrl = 'data:image/png;base64,${'A' * (maxBase64Length - 1)}=';
      final extractor = runWith(
        mode: OcrMode.fast,
        mlKitResult: Result.success(highConf),
      );
      final result = await extractor.extractText(
        rawContent: dataUrl,
        sourceUrl: null,
      );
      expect(mlKit.calls, isEmpty);
      expect(result.extractionMethod, 'ocr_input_too_large');
      expect(result.errorMessage, contains('size ceiling'));
    });

    test('passes a valid small data: URL to the engine unchanged', () async {
      final imageBytes = utf8.encode('tiny image payload');
      final dataUrl = 'data:image/png;base64,${base64Encode(imageBytes)}';
      final extractor = runWith(
        mode: OcrMode.fast,
        mlKitResult: Result.success(highConf),
      );
      final result = await extractor.extractText(
        rawContent: dataUrl,
        sourceUrl: null,
      );
      expect(result.text, 'on-device text');
      // Engines forwarding the original string (LLM vision) must still see
      // the data URL verbatim, while on-device engines get decoded bytes.
      expect(mlKit.calls.single.rawContent, dataUrl);
      expect(mlKit.calls.single.bytes, imageBytes);
    });

    test('rejects a malformed data: URL base64 payload distinctly', () async {
      final dataUrl = 'data:image/png;base64,${'A' * 120}!!!not-base64!!!';
      final extractor = runWith(
        mode: OcrMode.fast,
        mlKitResult: Result.success(highConf),
      );
      final result = await extractor.extractText(
        rawContent: dataUrl,
        sourceUrl: null,
      );
      expect(mlKit.calls, isEmpty);
      expect(result.extractionMethod, 'ocr_input_invalid_base64');
      expect(result.extractionMethod, isNot('ocr_input_unreadable'));
      expect(result.errorMessage, contains('Invalid base64'));
    });
  });

  // -------------------------------------------------------------------------
  // Bounded image downloads
  // -------------------------------------------------------------------------

  group('OcrExtractor local file trust (#3496)', () {
    late FakeOcrEngine mlKit;

    OcrExtractor buildTrustExtractor() {
      mlKit = FakeOcrEngine(
        'ml_kit',
        (_) => Result.failure('engine must not be reached'),
      );
      return OcrExtractor(
        mode: OcrMode.fast,
        mlKitEngine: mlKit,
        llmEngine: FakeOcrEngine('llm', (_) => Result.failure('no_llm')),
        modelId: 'm',
        localeName: 'en',
      );
    }

    test('rejects an untrusted file:// path without reading it', () async {
      final dir = Directory.systemTemp.createTempSync('ocr_trust_3496');
      try {
        final file = File('${dir.path}/img.png');
        await file.writeAsBytes([1, 2, 3, 4]);
        final extractor = buildTrustExtractor();

        final result = await extractor.extractText(
          rawContent: 'file://${file.path}',
          sourceUrl: null,
        );

        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'ocr_file_uri_untrusted');
        expect(result.errorMessage, untrustedLocalFileUriMessage);
        expect(mlKit.calls, isEmpty);
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('rejects a path that is not the picked one', () async {
      final dir = Directory.systemTemp.createTempSync('ocr_trust_3496_mismatch');
      try {
        final file = File('${dir.path}/img.png');
        await file.writeAsBytes([1, 2, 3, 4]);
        final other = File('${dir.path}/other.png');
        await other.writeAsBytes([5, 6]);
        final extractor = buildTrustExtractor();

        final result = await extractor.extractText(
          rawContent: 'file://${file.path}',
          sourceUrl: null,
          pickedFilePath: other.path,
        );

        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'ocr_file_uri_untrusted');
        expect(mlKit.calls, isEmpty);
      } finally {
        dir.deleteSync(recursive: true);
      }
    });
  });

  group('OcrExtractor bounded downloads', () {
    OcrExtractor runBounded({
      required _CappedFakeHttpClient client,
      Result<OcrEngineResult>? mlKitResult,
      OcrHostResolver? hostResolver,
    }) {
      final mlKit = FakeOcrEngine(
        'ml_kit',
        (_) => mlKitResult ?? Result.failure('ml_kit_unavailable'),
      );
      return OcrExtractor(
        mode: OcrMode.fast,
        mlKitEngine: mlKit,
        llmEngine: FakeOcrEngine('llm'),
        modelId: 'm',
        localeName: 'en',
        httpClient: client,
        hostResolver: hostResolver ?? _publicHostResolver,
      );
    }

    test(
      'rejects an oversized image URL without materializing the body',
      () async {
        final client = _CappedFakeHttpClient(
          contentLength: OcrExtractor.maxImageBytes + 1,
          chunks: [Uint8List.fromList(List.filled(1024, 0xFF))],
        );
        final extractor = runBounded(client: client);

        final result = await extractor.extractText(
          rawContent: 'https://example.com/huge.png',
          sourceUrl: null,
        );

        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'ocr_input_too_large');
        expect(result.extractionMethod, isNot('ocr_input_unreadable'));
        expect(result.errorMessage, contains('size ceiling'));
        // The content-length pre-check fires before a single body byte flows.
        expect(client.consumedBytes, 0);
        extractor.dispose();
      },
    );

    test('aborts a mid-stream oversize image with unknown length', () async {
      final chunk = Uint8List.fromList(List.filled(1024 * 1024, 0xFF));
      final client = _CappedFakeHttpClient(
        contentLength: null,
        chunks: List.filled(20, chunk),
      );
      final extractor = runBounded(client: client);

      final result = await extractor.extractText(
        rawContent: 'https://example.com/huge.png',
        sourceUrl: null,
      );

      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'ocr_input_too_large');
      expect(result.errorMessage, contains('size ceiling'));
      // Aborted at the ceiling instead of buffering all 20MB.
      expect(
        client.consumedBytes,
        lessThanOrEqualTo(OcrExtractor.maxImageBytes + chunk.length),
      );
      extractor.dispose();
    });

    test('aborts a slow-drip image download at the wall-clock deadline',
        () async {
      // One chunk every 5ms: each gap is far below the per-chunk timeout,
      // so only the wall-clock deadline can stop the read.
      final chunk = Uint8List.fromList(List.filled(1024, 0xFF));
      final client = _CappedFakeHttpClient(
        contentLength: null,
        chunks: List.filled(1000, chunk),
        chunkDelay: const Duration(milliseconds: 5),
      );
      final extractor = OcrExtractor(
        mode: OcrMode.fast,
        mlKitEngine: FakeOcrEngine('ml_kit', (_) => Result.failure('unavailable')),
        llmEngine: FakeOcrEngine('llm'),
        modelId: 'm',
        localeName: 'en',
        httpClient: client,
        hostResolver: _publicHostResolver,
        downloadTimeout: const Duration(seconds: 1),
        downloadDeadline: const Duration(milliseconds: 50),
      );

      final stopwatch = Stopwatch()..start();
      await extractor.extractText(
        rawContent: 'https://example.com/slow-drip.png',
        sourceUrl: null,
      );
      stopwatch.stop();

      // Cut off long before the whole 1000-chunk body was consumed.
      expect(client.consumedBytes, lessThan(1000 * chunk.length));
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
      extractor.dispose();
    });

    test('downloads an image within the ceiling', () async {
      final mlKitResult = OcrEngineResult(
        text: 'seen',
        confidence: 0.9,
        segments: const [OcrSegment('seen', 0.9)],
        engineName: 'ml_kit',
      );
      final body = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0x00, 0x01]);
      final client = _CappedFakeHttpClient(
        contentLength: body.length,
        chunks: [body],
      );
      final extractor = runBounded(
        client: client,
        mlKitResult: Result.success(mlKitResult),
      );

      final result = await extractor.extractText(
        rawContent: 'https://example.com/small.jpg',
        sourceUrl: null,
      );

      expect(result.text, 'seen');
      expect(client.consumedBytes, body.length);
      extractor.dispose();
    });

    test('rejects an oversized local image file before reading it', () async {
      final dir = Directory.systemTemp.createTempSync('ocr_big_test_');
      try {
        final file = File('${dir.path}/big.png');
        await file.writeAsBytes(Uint8List(OcrExtractor.maxImageBytes + 1));
        final extractor = runBounded(
          client: _CappedFakeHttpClient(contentLength: 0, chunks: const []),
        );

        final result = await extractor.extractText(
          rawContent: 'file://${file.path}',
          pickedFilePath: file.path,
          sourceUrl: null,
        );

        expect(result.text, isEmpty);
        expect(result.extractionMethod, 'ocr_input_too_large');
        expect(result.extractionMethod, isNot('ocr_input_unreadable'));
        expect(result.errorMessage, contains('size ceiling'));
        extractor.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test(
      'blocks non-public/non-https image URLs with zero requests sent',
      () async {
        const blockedUrls = [
          'http://127.0.0.1:8080/x.png',
          'https://127.0.0.1/x.png',
          'https://10.0.0.5/x.png',
          'https://192.168.1.10/x.png',
          'https://172.16.0.9/x.png',
          'https://169.254.169.254/latest/meta-data',
          'https://[::1]/x.png',
          'https://[fe80::1]/x.png',
          'https://[fd00::1]/x.png',
          // IPv6 forms embedding a loopback/private IPv4 (#2221).
          'https://[::127.0.0.1]/x.png',
          'https://[::ffff:127.0.0.1]/x.png',
          'https://[::ffff:0:7f00:1]/x.png',
          'https://[64:ff9b::7f00:1]/x.png',
          'https://[64:ff9b::a9fe:a9fe]/x.png',
          'https://[2002:7f00:1::]/x.png',
          'https://[2001:0:4137:9e76:0:0:7f00:1]/x.png',
          'https://user:pass@example.com/x.png',
          'http://example.com/x.png',
          'https://localhost/x.png',
        ];
        for (final url in blockedUrls) {
          final client = _CappedFakeHttpClient(
            contentLength: 0,
            chunks: const [],
          );
          final extractor = runBounded(client: client);
          final result = await extractor.extractText(
            rawContent: url,
            sourceUrl: null,
          );
          expect(result.text, isEmpty, reason: url);
          expect(result.extractionMethod, 'ocr_input_unreadable', reason: url);
          expect(
            client.requestedUrls,
            isEmpty,
            reason: 'no request may be sent for $url',
          );
          extractor.dispose();
        }
      },
    );

    test('allows an ordinary public IPv6 image URL', () async {
      final mlKitResult = OcrEngineResult(
        text: 'seen',
        confidence: 0.9,
        segments: const [OcrSegment('seen', 0.9)],
        engineName: 'ml_kit',
      );
      final body = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0x00, 0x01]);
      final client = _CappedFakeHttpClient(
        contentLength: body.length,
        chunks: [body],
      );
      final extractor = runBounded(
        client: client,
        mlKitResult: Result.success(mlKitResult),
      );
      final result = await extractor.extractText(
        rawContent: 'https://[2606:4700:4700::1111]/x.png',
        sourceUrl: null,
      );
      expect(result.text, 'seen');
      expect(client.requestedUrls, hasLength(1));
      expect(client.requestedUrls.single.host, '2606:4700:4700::1111');
      extractor.dispose();
    });

    test('blocks a hostname resolving to a private address', () async {
      final client = _CappedFakeHttpClient(contentLength: 0, chunks: const []);
      final extractor = runBounded(
        client: client,
        hostResolver: (host) async => [InternetAddress('10.1.2.3')],
      );
      final result = await extractor.extractText(
        rawContent: 'https://images.example.com/x.png',
        sourceUrl: null,
      );
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'ocr_input_unreadable');
      expect(client.requestedUrls, isEmpty);
      extractor.dispose();
    });

    test('blocks a public-to-private redirect without requesting it', () async {
      final client = _CappedFakeHttpClient(
        contentLength: 0,
        chunks: const [],
        queue: const [
          _FakeResponse(
            statusCode: 302,
            headers: {'location': 'https://127.0.0.1:8080/evil.png'},
          ),
        ],
      );
      final extractor = runBounded(client: client);
      final result = await extractor.extractText(
        rawContent: 'https://example.com/start.png',
        sourceUrl: null,
      );
      expect(result.text, isEmpty);
      expect(result.extractionMethod, 'ocr_input_unreadable');
      // Only the initial public request was sent; the private hop was
      // re-validated and never requested, and redirects are never followed
      // automatically by the HTTP client.
      expect(client.requestedUrls, hasLength(1));
      expect(client.requestedUrls.single.host, 'example.com');
      expect(client.requestedFollowRedirects, [false]);
      extractor.dispose();
    });

    test('follows a public-to-public redirect after re-validation', () async {
      final mlKitResult = OcrEngineResult(
        text: 'seen',
        confidence: 0.9,
        segments: const [OcrSegment('seen', 0.9)],
        engineName: 'ml_kit',
      );
      final body = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0x00, 0x01]);
      final client = _CappedFakeHttpClient(
        contentLength: 0,
        chunks: const [],
        queue: [
          const _FakeResponse(
            statusCode: 302,
            headers: {'location': 'https://example.com/real.jpg'},
          ),
          _FakeResponse(
            statusCode: 200,
            contentLength: body.length,
            chunks: [body],
          ),
        ],
      );
      final extractor = runBounded(
        client: client,
        mlKitResult: Result.success(mlKitResult),
      );
      final result = await extractor.extractText(
        rawContent: 'https://example.com/start.png',
        sourceUrl: null,
      );
      expect(result.text, 'seen');
      expect(client.requestedUrls, hasLength(2));
      expect(client.requestedUrls.last.path, '/real.jpg');
      expect(client.requestedFollowRedirects, [false, false]);
      extractor.dispose();
    });
  });

  // -------------------------------------------------------------------------
  // Locale -> on-device engine wiring (#1516)
  // -------------------------------------------------------------------------

  group('OcrExtractor locale wiring', () {
    test('default on-device engine resolves its script from the locale', () {
      const cases = {
        'en': TextRecognitionScript.latin,
        'en_US': TextRecognitionScript.latin,
        'zh': TextRecognitionScript.chinese,
        'zh_CN': TextRecognitionScript.chinese,
        'ja': TextRecognitionScript.japanese,
        'ko': TextRecognitionScript.korean,
        'hi': TextRecognitionScript.devanagiri,
        'xx': TextRecognitionScript.latin,
      };
      cases.forEach((locale, expected) {
        final extractor = OcrExtractor(
          mode: OcrMode.fast,
          modelId: 'm',
          localeName: locale,
          llmEngine: FakeOcrEngine('llm'),
        );
        expect(
          (extractor.mlKitEngine as MlKitOcrEngine).script,
          expected,
          reason: 'locale $locale must select $expected',
        );
        extractor.dispose();
      });
    });

    test('an injected on-device engine keeps its own script', () {
      final injected = MlKitOcrEngine(
        script: TextRecognitionScript.korean,
      );
      final extractor = OcrExtractor(
        mode: OcrMode.fast,
        modelId: 'm',
        localeName: 'zh',
        mlKitEngine: injected,
        llmEngine: FakeOcrEngine('llm'),
      );
      expect(extractor.mlKitEngine, same(injected));
      expect(
        (extractor.mlKitEngine as MlKitOcrEngine).script,
        TextRecognitionScript.korean,
      );
      extractor.dispose();
    });
  });

  // -------------------------------------------------------------------------
  // HTTP client ownership (#1603)
  // -------------------------------------------------------------------------

  group('OcrExtractor http client ownership', () {
    OcrExtractor runWithClient({
      http.Client? httpClient,
      http.Client Function()? httpClientFactory,
    }) {
      return OcrExtractor(
        mode: OcrMode.fast,
        mlKitEngine: FakeOcrEngine('ml_kit'),
        llmEngine: FakeOcrEngine('llm'),
        modelId: 'm',
        localeName: 'en',
        httpClient: httpClient,
        httpClientFactory: httpClientFactory,
      );
    }

    test('dispose closes a client created through the factory', () {
      final client = _TrackingHttpClient();
      final extractor = runWithClient(httpClientFactory: () => client);
      extractor.dispose();
      expect(client.closed, isTrue);
    });

    test('dispose leaves an injected client open (caller owns it)', () {
      final client = _TrackingHttpClient();
      final extractor = runWithClient(httpClient: client);
      extractor.dispose();
      expect(client.closed, isFalse);
    });
  });
}

/// Stub DNS resolver returning a public address so URL tests stay hermetic
/// (no real DNS/network) while still exercising the SSRF host guard.
Future<List<InternetAddress>> _publicHostResolver(String host) async => [
  InternetAddress('93.184.216.34'),
];

/// One scripted response for [_CappedFakeHttpClient]'s response queue.
class _FakeResponse {
  final int statusCode;
  final Map<String, String> headers;
  final List<Uint8List> chunks;
  final int? contentLength;

  const _FakeResponse({
    this.statusCode = 200,
    this.headers = const {},
    this.chunks = const [],
    this.contentLength,
  });
}

/// Hand-written fake [http.BaseClient] serving a scripted streamed response
/// while counting consumed body bytes, so ceiling tests can prove the stream
/// is aborted early instead of buffered. Records every requested URL (and
/// its follow-redirects flag) so SSRF tests can prove blocked hosts and
/// redirect hops are never requested. When [queue] is non-empty each send
/// consumes the next queued response; otherwise the default 200 response
/// ([contentLength]/[chunks]) is served.
class _CappedFakeHttpClient extends http.BaseClient {
  final int? contentLength;
  final List<Uint8List> chunks;
  final List<_FakeResponse> queue;

  /// Delay between chunks, so a slow-drip server can be simulated.
  final Duration chunkDelay;
  int consumedBytes = 0;
  final List<Uri> requestedUrls = [];
  final List<bool> requestedFollowRedirects = [];
  int _queueIndex = 0;

  _CappedFakeHttpClient({
    required this.contentLength,
    required this.chunks,
    this.queue = const [],
    this.chunkDelay = Duration.zero,
  });

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requestedUrls.add(request.url);
    requestedFollowRedirects.add(request.followRedirects);
    final scripted = _queueIndex < queue.length ? queue[_queueIndex++] : null;
    final responseChunks = scripted?.chunks ?? chunks;
    Stream<List<int>> stream = Stream<List<int>>.fromIterable(responseChunks);
    if (chunkDelay > Duration.zero) {
      stream = stream.asyncMap((chunk) async {
        await Future<void>.delayed(chunkDelay);
        return chunk;
      });
    }
    stream = stream.map((chunk) {
      consumedBytes += chunk.length;
      return chunk;
    });
    return http.StreamedResponse(
      stream,
      scripted?.statusCode ?? 200,
      contentLength: scripted?.contentLength ?? contentLength,
      headers: scripted?.headers ?? const {},
    );
  }
}

/// Hand-written fake [http.BaseClient] that records whether it was closed, so
/// ownership tests can prove who disposes the OCR HTTP client.
class _TrackingHttpClient extends http.BaseClient {
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(Stream<List<int>>.empty(), 200);

  @override
  void close() {
    closed = true;
    super.close();
  }
}
