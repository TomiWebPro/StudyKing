import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder, Uint8List;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:studyking/core/data/extraction/llm_ocr_engine.dart';
import 'package:studyking/core/data/extraction/locale_capabilities.dart';
import 'package:studyking/core/data/extraction/ml_kit_ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/bounded_body_stream.dart';
import 'package:studyking/core/utils/local_file_uri.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/ssrf_guard.dart';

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

/// Resolves a hostname to its IP addresses for SSRF validation of OCR image
/// URLs. Injectable so tests can stub DNS without network access.
typedef OcrHostResolver = Future<List<InternetAddress>> Function(String host);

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

  /// Size-ceiling message shared by every oversized input path (file, URL,
  /// bare base64 and `data:` URL) so callers can never misreport a merely
  /// too-big image as unreadable.
  static const String _sizeCeilingMessage =
      'OCR image exceeds the ${maxImageBytes ~/ (1024 * 1024)}MB size ceiling';

  /// Largest base64 character count that can decode to [maxImageBytes]:
  /// `4 * ceil(n / 3)`, already a multiple of 4, so a payload of exactly
  /// this length with `==` padding decodes to exactly the ceiling.
  static const int _maxBase64Length = 4 * ((maxImageBytes + 2) ~/ 3);

  final OcrMode mode;
  final OcrEngine _mlKitEngine;
  final OcrEngine _llmEngine;
  final double _lowConfidenceThreshold;

  /// Injected HTTP client (tests / callers that own one). Production leaves
  /// this `null` so downloads go through [SsrfGuard.guardedGet], which pins
  /// each connection to the address that passed validation.
  final http.Client? _httpClient;

  /// True only for a client created via the injectable factory, which the
  /// extractor owns and closes in [dispose]. Injected clients stay owned by
  /// their caller, and the default `null` path goes through
  /// [SsrfGuard.guardedGet]'s per-request pinned client, which it closes
  /// itself - so production ownership stays with the guard (#1603).
  final bool _ownsClient;
  final OcrHostResolver _hostResolver;

  /// Idle gap bound for the image request send and body read; a stalled
  /// server fails the download instead of holding it open.
  final Duration _downloadChunkTimeout;

  /// Total wall-clock deadline for the image body read. The per-chunk
  /// timeout restarts on every chunk, so a slow-drip server needs this
  /// deadline to be bounded (#3478).
  final Duration _downloadDeadline;

  OcrExtractor({
    this.mode = OcrMode.hybrid,
    LlmService? llmService,
    required String modelId,
    required String localeName,
    OcrEngine? mlKitEngine,
    OcrEngine? llmEngine,
    double lowConfidenceThreshold = 0.6,
    http.Client? httpClient,
    http.Client Function()? httpClientFactory,
    OcrHostResolver? hostResolver,
    Duration? downloadTimeout,
    Duration? downloadDeadline,
  }) : _hostResolver = hostResolver ?? ((host) => InternetAddress.lookup(host)),
       _downloadChunkTimeout = downloadTimeout ?? Timeouts.apiCall,
       _downloadDeadline = downloadDeadline ?? Timeouts.fiveMinutes,
       // Resolve the on-device script from the locale instead of keeping an
       // English-only default (#1516).
       _mlKitEngine =
           mlKitEngine ?? MlKitOcrEngine(script: ocrScriptForLocale(localeName)),
       _llmEngine =
           llmEngine ??
           LlmOcrEngine(
             llmService: llmService,
             modelId: modelId,
             localeName: localeName,
           ),
       _lowConfidenceThreshold = lowConfidenceThreshold,
       // [httpClientFactory] is only consulted when no client is injected;
       // the extractor then owns the created client and closes it in
       // [dispose] (#1603). With neither, _httpClient stays null so guarded
       // downloads pin the socket and close their own per-request client.
       _httpClient = httpClient ?? httpClientFactory?.call(),
       _ownsClient = httpClient == null && httpClientFactory != null {
    if (modelId.isEmpty && mode != OcrMode.fast) {
      _logger.w(
        'OcrExtractor created with empty modelId - '
        'LLM OCR fallback will fail',
      );
    }
  }

  /// Closes the HTTP client only when this extractor created it through the
  /// injectable factory. Guarded downloads create (and close) their own
  /// client per request and injected clients stay owned by their caller.
  void dispose() {
    if (_ownsClient) _httpClient?.close();
  }

  /// The on-device engine, exposed so tests can assert the locale-derived
  /// script is actually wired into the default engine (#1516).
  @visibleForTesting
  OcrEngine get mlKitEngine => _mlKitEngine;

  /// Engines to try, in order.
  ///
  /// Fast mode lists the LLM as a last resort so platforms without ML Kit
  /// (desktop/web) can still OCR, but [extractText] only escalates to it when
  /// the on-device engine *fails* - never for blank or low-confidence text -
  /// so fast mode stays cheap (#1515).
  List<OcrEngine> get _orderedEngines {
    switch (mode) {
      case OcrMode.fast:
        return [_mlKitEngine, _llmEngine];
      case OcrMode.accurate:
        return [_llmEngine];
      case OcrMode.hybrid:
        return [_mlKitEngine, _llmEngine];
    }
  }

  Future<OcrExtractionResult> extractText({
    required String rawContent,
    required String? sourceUrl,
    String? pickedFilePath,
  }) async {
    final resolution =
        await _resolveInput(rawContent, sourceUrl, pickedFilePath);
    final input = resolution.input;
    if (input == null) {
      // Treat unreadable input as "no text" so callers can fall back to
      // embedding the raw reference (e.g. the file path) instead of failing.
      // Distinct base64 errors carry their own message/method instead.
      return OcrExtractionResult(
        text: '',
        extractionMethod: resolution.extractionMethod ?? 'ocr_input_unreadable',
        errorMessage: resolution.errorMessage,
      );
    }

    final engines = _orderedEngines;
    OcrExtractionResult? lowConfidenceBest;
    String? lastEngineError;
    var anyEngineSucceeded = false;

    for (var i = 0; i < engines.length; i++) {
      final engine = engines[i];
      final result = await engine.recognize(input);

      if (result.isFailure) {
        lastEngineError =
            '${engine.name}: ${result.failure?.debugDescription ?? result.error ?? 'unknown error'}';
        _logger.w(
          'OCR engine ${engine.name} failed: '
          '${result.failure?.debugDescription ?? result.error}',
        );
        continue;
      }
      anyEngineSucceeded = true;

      final data = result.data!;
      if (!data.hasText) {
        // Fast mode never escalates after a successful on-device call: there
        // the LLM is a fallback for unavailability, not for blank scans.
        if (mode == OcrMode.fast && i == 0) break;
        continue;
      }

      final extractionMethod = i == 0
          ? (mode == OcrMode.hybrid
                ? '${engine.name}_primary'
                : engine.name)
          : '${engine.name}_fallback';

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

    // Every engine failed: surface the last underlying error instead of
    // masquerading a configuration/network failure as "no text". A
    // genuinely blank image (at least one engine succeeded with no text)
    // still falls through to the non-error empty result below.
    if (!anyEngineSucceeded && lastEngineError != null) {
      return OcrExtractionResult(
        text: '',
        extractionMethod: 'ocr_error',
        errorMessage: lastEngineError,
      );
    }

    return const OcrExtractionResult(text: '', extractionMethod: 'ocr_no_text');
  }

  Future<_InputResolution> _resolveInput(
    String rawContent,
    String? sourceUrl,
    String? pickedFilePath,
  ) async {
    try {
      if (rawContent.startsWith('file://')) {
        // #3496: only the exact path the file picker provided may be opened;
        // pasted/restored `file://` strings are rejected before any read.
        if (!isTrustedLocalFileUri(rawContent, pickedFilePath)) {
          _logger.w(
            'Refusing to open a local image path that did not come from '
            'the file picker',
          );
          return const _InputResolution.error(
            untrustedLocalFileUriMessage,
            'ocr_file_uri_untrusted',
          );
        }
        final filePath = rawContent.substring(7);
        final file = File(filePath);
        if (!file.existsSync()) {
          return const _InputResolution.unreadable();
        }
        // Bound local files before buffering: a mounted/giant image must not
        // be read fully into memory (or base64-inflated for the LLM).
        if (await file.length() > maxImageBytes) {
          _logger.w(
            'OCR image file exceeds the '
            '${maxImageBytes ~/ (1024 * 1024)}MB download ceiling: $filePath',
          );
          // A merely-too-big image is not unreadable: report the size
          // ceiling so callers do not tell the student to retake the photo.
          return const _InputResolution.error(
            _sizeCeilingMessage,
            'ocr_input_too_large',
          );
        }
        final bytes = await file.readAsBytes();
        return _InputResolution.input(
          OcrImageInput(
            rawContent: rawContent,
            bytes: bytes,
            filePath: filePath,
            sourceUrl: sourceUrl,
          ),
        );
      }

      final lowerPrefix = rawContent.length >= 8
          ? rawContent.substring(0, 8).toLowerCase()
          : '';
      if (lowerPrefix.startsWith('http://') ||
          lowerPrefix.startsWith('https://')) {
        final uri = Uri.tryParse(rawContent);
        if (uri == null) {
          _logger.w('Failed to parse OCR image URL: $rawContent');
          return const _InputResolution.unreadable();
        }
        try {
          final bytes = await _downloadBounded(uri);
          if (bytes != null) {
            return _InputResolution.input(
              OcrImageInput(
                rawContent: rawContent,
                bytes: bytes,
                sourceUrl: sourceUrl,
              ),
            );
          }
        } on _OversizeDownload {
          _logger.w(
            'OCR image URL exceeds the '
            '${maxImageBytes ~/ (1024 * 1024)}MB download ceiling: $rawContent',
          );
          // Reject outright: falling back to URL passthrough would hand the
          // same oversized payload to the LLM (plus ~33% base64 inflation).
          return const _InputResolution.error(
            _sizeCeilingMessage,
            'ocr_input_too_large',
          );
        } on _BlockedDownload {
          _logger.w('Blocked OCR image URL by host guard: $rawContent');
          // Reject outright: falling back to URL passthrough would hand the
          // same internal URL to the LLM engine.
          return const _InputResolution.unreadable();
        } catch (e) {
          _logger.w('Failed to download image for OCR: $e');
        }
        // Fall back to letting the LLM resolve the URL directly. Blocked
        // and oversized URLs never reach this passthrough (handled above).
        return _InputResolution.input(
          OcrImageInput(rawContent: rawContent, sourceUrl: sourceUrl),
        );
      }

      // `data:` URLs embed the image inline; enforce the same byte ceiling
      // (and base64 validity) as every other input before any engine sees it.
      if (lowerPrefix.startsWith('data:')) {
        final commaIndex = rawContent.indexOf(',');
        if (commaIndex < 0) {
          _logger.w('Malformed OCR data URL: missing comma separator');
          return const _InputResolution.unreadable();
        }
        final metadata = rawContent.substring(5, commaIndex).toLowerCase();
        final payload = rawContent.substring(commaIndex + 1);
        if (metadata.endsWith(';base64')) {
          if (payload.isEmpty) {
            _logger.w('Empty base64 payload in OCR data URL');
            return const _InputResolution.unreadable();
          }
          return _decodeBase64Image(
            payload,
            rawContent: rawContent,
            sourceUrl: sourceUrl,
          );
        }
        // Percent-encoded data URL: the decoded bytes can never exceed the
        // payload length, so that length is a safe ceiling proxy.
        if (payload.length > maxImageBytes) {
          _logger.w(
            'OCR data URL exceeds the '
            '${maxImageBytes ~/ (1024 * 1024)}MB size ceiling '
            '(${payload.length} chars)',
          );
          return const _InputResolution.error(
            _sizeCeilingMessage,
            'ocr_input_too_large',
          );
        }
        return _InputResolution.input(
          OcrImageInput(rawContent: rawContent, sourceUrl: sourceUrl),
        );
      }

      // Base64 detection: the first 100 chars look like base64, so this
      // string is an attempted base64 payload (not plain passthrough text).
      final looksLikeBase64 =
          rawContent.length > 100 &&
          RegExp(r'^[A-Za-z0-9+/=]{100}').hasMatch(rawContent);
      if (looksLikeBase64) {
        return _decodeBase64Image(
          rawContent,
          rawContent: rawContent,
          sourceUrl: sourceUrl,
        );
      }

      return _InputResolution.input(
        OcrImageInput(rawContent: rawContent, sourceUrl: sourceUrl),
      );
    } catch (e) {
      _logger.w('Failed to resolve OCR input: $e');
      return const _InputResolution.unreadable();
    }
  }

  /// Validates [payload] as base64 and enforces [maxImageBytes] on its
  /// decoded length before materializing it. Shared by bare-base64 and
  /// `data:` URL inputs so every encoding path honours the same ceiling.
  /// [rawContent] is preserved verbatim on the resulting input so engines
  /// that forward the original string keep receiving it unchanged.
  _InputResolution _decodeBase64Image(
    String payload, {
    required String rawContent,
    String? sourceUrl,
  }) {
    if (payload.length > _maxBase64Length) {
      _logger.w(
        'OCR base64 image exceeds the '
        '${maxImageBytes ~/ (1024 * 1024)}MB size ceiling '
        '(${payload.length} chars)',
      );
      return const _InputResolution.error(
        _sizeCeilingMessage,
        'ocr_input_too_large',
      );
    }
    // Validate the WHOLE payload, not just the first 100 chars, so a
    // malformed tail is a distinct error rather than a decode throw.
    if (payload.length % 4 != 0 ||
        !RegExp(r'^[A-Za-z0-9+/]*={0,2}$').hasMatch(payload)) {
      _logger.w('Malformed base64 OCR image input (length ${payload.length})');
      return const _InputResolution.error(
        'Invalid base64 image data',
        'ocr_input_invalid_base64',
      );
    }
    // The character count alone is ambiguous by up to two bytes because of
    // padding, so derive the exact decoded length and reject before
    // materializing anything past the documented ceiling.
    final padding = payload.endsWith('==')
        ? 2
        : payload.endsWith('=')
        ? 1
        : 0;
    final decodedLength = payload.length ~/ 4 * 3 - padding;
    if (decodedLength > maxImageBytes) {
      _logger.w(
        'OCR base64 image decodes past the '
        '${maxImageBytes ~/ (1024 * 1024)}MB size ceiling '
        '($decodedLength bytes)',
      );
      return const _InputResolution.error(
        _sizeCeilingMessage,
        'ocr_input_too_large',
      );
    }
    try {
      final bytes = base64Decode(payload);
      return _InputResolution.input(
        OcrImageInput(
          rawContent: rawContent,
          bytes: bytes,
          sourceUrl: sourceUrl,
        ),
      );
    } on FormatException catch (e) {
      _logger.w('Malformed base64 OCR image input: $e');
      return _InputResolution.error(
        'Invalid base64 image data: $e',
        'ocr_input_invalid_base64',
      );
    }
  }

  /// Streams the image at [url], aborting as soon as the accumulated bytes
  /// exceed [maxImageBytes]. Returns `null` when the download fails so the
  /// caller can fall back to URL passthrough; throws [_OversizeDownload]
  /// when the ceiling is breached so the caller can reject the input instead
  /// of handing the same oversized payload to the LLM, and throws
  /// [_BlockedDownload] when the URL (or any redirect hop) fails the SSRF
  /// host guard. Redirects are followed manually (`followRedirects = false`)
  /// so every hop is re-validated before a request is sent to it. The request
  /// itself goes through [SsrfGuard.guardedGet], which pins the connection to
  /// the validated address instead of re-resolving the host. Mirrors the
  /// bounded pattern in `WebScraper.fetchPageContent`.
  Future<Uint8List?> _downloadBounded(Uri uri) async {
    var current = uri;
    for (var hop = 0; hop <= 5; hop++) {
      final http.StreamedResponse response;
      try {
        response = await SsrfGuard.guardedGet(
          current,
          allowedSchemes: const {'https'},
          hostResolver: _hostResolver,
          client: _httpClient,
        ).timeout(_downloadChunkTimeout);
      } on SsrfBlockedException {
        throw _BlockedDownload();
      }
      // Note: `response.isRedirect` reports whether the client already
      // followed redirects, which is false here because followRedirects is
      // disabled — detect the redirect from the status code instead.
      final isRedirectStatus =
          response.statusCode == 301 ||
          response.statusCode == 302 ||
          response.statusCode == 303 ||
          response.statusCode == 307 ||
          response.statusCode == 308;
      if (isRedirectStatus) {
        final location = response.headers['location'];
        await response.stream.listen(null).cancel();
        if (location == null || location.isEmpty || hop == 5) {
          return null;
        }
        current = current.resolve(location);
        continue;
      }
      if (response.statusCode != 200) {
        await response.stream.listen(null).cancel();
        return null;
      }
      if ((response.contentLength ?? 0) > maxImageBytes) {
        await response.stream.listen(null).cancel();
        throw _OversizeDownload();
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in boundedBodyStream(
        response.stream,
        chunkTimeout: _downloadChunkTimeout,
        deadline: _downloadDeadline,
      )) {
        if (bytes.length + chunk.length > maxImageBytes) {
          throw _OversizeDownload();
        }
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    }
    return null;
  }

}

/// Sentinel thrown when a bounded download breaches its byte ceiling, so the
/// caller can distinguish "reject this input" from "download failed, retry
/// another way".
class _OversizeDownload implements Exception {
  @override
  String toString() => 'download exceeds size ceiling';
}

/// Sentinel thrown when an image URL fails the SSRF host guard, so the
/// caller can reject the input without any URL-passthrough fallback.
class _BlockedDownload implements Exception {
  @override
  String toString() => 'download blocked by host guard';
}

/// Outcome of resolving raw input into an [OcrImageInput]: either an input,
/// a plain unreadable input, or a distinct error (oversized/malformed
/// base64) that must not be reported as generic unreadable input.
class _InputResolution {
  final OcrImageInput? input;
  final String? errorMessage;
  final String? extractionMethod;

  const _InputResolution.input(this.input)
    : errorMessage = null,
      extractionMethod = null;
  const _InputResolution.unreadable()
    : input = null,
      errorMessage = null,
      extractionMethod = 'ocr_input_unreadable';
  const _InputResolution.error(this.errorMessage, this.extractionMethod)
    : input = null;
}
