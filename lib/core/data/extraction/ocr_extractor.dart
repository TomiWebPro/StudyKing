import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder, Uint8List;

import 'package:http/http.dart' as http;
import 'package:studyking/core/data/extraction/llm_ocr_engine.dart';
import 'package:studyking/core/data/extraction/ml_kit_ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';

class OcrExtractionResult {
  final String text;
  final double? confidence;
  final String extractionMethod;
  final String? errorMessage;

  const OcrExtractionResult({
    required this.text,
    this.confidence,
    required this.extractionMethod,
    this.errorMessage,
  });

  bool get isError => errorMessage != null;
}

/// Orchestrates OCR extraction across one or more [OcrEngine] backends.
///
/// The on-device [MlKitOcrEngine] is the primary, offline engine. The
/// [LlmOcrEngine] is used as a fallback for complex/low-confidence cases or
/// when on-device OCR is unavailable. The active engines and the fallback
/// behavior are driven by [mode].
class OcrExtractor {
  static final Logger _logger = const Logger('OcrExtractor');

  /// Hard ceiling on downloaded image payloads. Anything larger is rejected
  /// before its bytes are materialized, so a hostile/oversized image URL can
  /// neither OOM the app nor inflate ~33% further in base64 for the LLM.
  static const int maxImageBytes = 10 * 1024 * 1024;

  final OcrMode mode;
  final OcrEngine _mlKitEngine;
  final OcrEngine _llmEngine;
  final double _lowConfidenceThreshold;
  final http.Client _httpClient;

  /// Whether [_httpClient] was created internally (and must be closed by
  /// [dispose]) rather than injected by the caller.
  final bool _ownsClient;

  OcrExtractor({
    this.mode = OcrMode.hybrid,
    LlmService? llmService,
    required String modelId,
    required String localeName,
    OcrEngine? mlKitEngine,
    OcrEngine? llmEngine,
    double lowConfidenceThreshold = 0.6,
    http.Client? httpClient,
  })  : _mlKitEngine = mlKitEngine ?? MlKitOcrEngine(),
        _llmEngine = llmEngine ??
            LlmOcrEngine(
              llmService: llmService,
              modelId: modelId,
              localeName: localeName,
            ),
        _lowConfidenceThreshold = lowConfidenceThreshold,
        _httpClient = httpClient ?? http.Client(),
        _ownsClient = httpClient == null {
    if (modelId.isEmpty && mode != OcrMode.fast) {
      _logger.w('OcrExtractor created with empty modelId - '
          'LLM OCR fallback will fail');
    }
  }

  /// Closes the internally created HTTP client, if any. Injected clients
  /// remain owned (and closed) by their caller.
  void dispose() {
    if (_ownsClient) _httpClient.close();
  }

  List<OcrEngine> get _orderedEngines {
    switch (mode) {
      case OcrMode.fast:
        return [_mlKitEngine];
      case OcrMode.accurate:
        return [_llmEngine];
      case OcrMode.hybrid:
        return [_mlKitEngine, _llmEngine];
    }
  }

  Future<OcrExtractionResult> extractText({
    required String rawContent,
    required String? sourceUrl,
  }) async {
    final input = await _resolveInput(rawContent, sourceUrl);
    if (input == null) {
      // Treat unreadable input as "no text" so callers can fall back to
      // embedding the raw reference (e.g. the file path) instead of failing.
      return const OcrExtractionResult(
        text: '',
        extractionMethod: 'ocr_input_unreadable',
      );
    }

    final engines = _orderedEngines;
    OcrExtractionResult? lowConfidenceBest;

    for (var i = 0; i < engines.length; i++) {
      final engine = engines[i];
      final result = await engine.recognize(input);

      if (result.isFailure) {
        _logger.w('OCR engine ${engine.name} failed: ${result.error}');
        continue;
      }

      final data = result.data!;
      if (!data.hasText) continue;

      final extractionMethod = engines.length == 1
          ? engine.name
          : (i == 0 ? '${engine.name}_primary' : '${engine.name}_fallback');

      // Hybrid mode: when the on-device engine produced low-confidence text,
      // attempt the next (LLM) engine and keep whichever result is produced.
      if (mode == OcrMode.hybrid &&
          i == 0 &&
          engine.name == _mlKitEngine.name &&
          engines.length > 1 &&
          (data.confidence == null ||
              data.confidence! < _lowConfidenceThreshold)) {
        lowConfidenceBest = OcrExtractionResult(
          text: data.text,
          confidence: data.confidence,
          extractionMethod: extractionMethod,
        );
        continue;
      }

      return OcrExtractionResult(
        text: data.text,
        confidence: data.confidence,
        extractionMethod: extractionMethod,
      );
    }

    if (lowConfidenceBest != null) return lowConfidenceBest;

    return const OcrExtractionResult(
      text: '',
      extractionMethod: 'ocr_no_text',
    );
  }

  Future<OcrImageInput?> _resolveInput(String rawContent, String? sourceUrl) async {
    try {
      if (rawContent.startsWith('file://')) {
        final filePath = rawContent.substring(7);
        final file = File(filePath);
        if (!file.existsSync()) {
          return null;
        }
        // Bound local files before buffering: a mounted/giant image must not
        // be read fully into memory (or base64-inflated for the LLM).
        if (await file.length() > maxImageBytes) {
          _logger.w('OCR image file exceeds the '
              '${maxImageBytes ~/ (1024 * 1024)}MB download ceiling: $filePath');
          return null;
        }
        final bytes = await file.readAsBytes();
        return OcrImageInput(
          rawContent: rawContent,
          bytes: bytes,
          filePath: filePath,
          sourceUrl: sourceUrl,
        );
      }

      if (rawContent.startsWith('http://') ||
          rawContent.startsWith('https://')) {
        try {
          final bytes = await _downloadBounded(rawContent);
          if (bytes != null) {
            return OcrImageInput(
              rawContent: rawContent,
              bytes: bytes,
              sourceUrl: sourceUrl,
            );
          }
        } on _OversizeDownload {
          _logger.w('OCR image URL exceeds the '
              '${maxImageBytes ~/ (1024 * 1024)}MB download ceiling: $rawContent');
          // Reject outright: falling back to URL passthrough would hand the
          // same oversized payload to the LLM (plus ~33% base64 inflation).
          return null;
        } catch (e) {
          _logger.w('Failed to download image for OCR: $e');
        }
        // Fall back to letting the LLM resolve the URL directly.
        return OcrImageInput(
          rawContent: rawContent,
          sourceUrl: sourceUrl,
        );
      }

      final isBase64 = rawContent.length > 100 &&
          RegExp(r'^[A-Za-z0-9+/=]+$').hasMatch(rawContent.substring(0, 100));
      if (isBase64) {
        return OcrImageInput(
          rawContent: rawContent,
          bytes: base64Decode(rawContent),
          sourceUrl: sourceUrl,
        );
      }

      return OcrImageInput(
        rawContent: rawContent,
        sourceUrl: sourceUrl,
      );
    } catch (e) {
      _logger.w('Failed to resolve OCR input: $e');
      return null;
    }
  }

  /// Streams the image at [url], aborting as soon as the accumulated bytes
  /// exceed [maxImageBytes]. Returns `null` when the download fails so the
  /// caller can fall back to URL passthrough; throws [_OversizeDownload]
  /// when the ceiling is breached so the caller can reject the input instead
  /// of handing the same oversized payload to the LLM. Mirrors the bounded
  /// pattern in `WebScraper.fetchPageContent`.
  Future<Uint8List?> _downloadBounded(String url) async {
    final request = http.Request('GET', Uri.parse(url));
    final response = await _httpClient.send(request);
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      return null;
    }
    if ((response.contentLength ?? 0) > maxImageBytes) {
      await response.stream.listen(null).cancel();
      throw _OversizeDownload();
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > maxImageBytes) {
        throw _OversizeDownload();
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }
}

/// Sentinel thrown when a bounded download breaches its byte ceiling, so the
/// caller can distinguish "reject this input" from "download failed, retry
/// another way".
class _OversizeDownload implements Exception {
  @override
  String toString() => 'download exceeds size ceiling';
}
