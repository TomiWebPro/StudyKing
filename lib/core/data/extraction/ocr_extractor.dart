import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder, Uint8List;

import 'package:http/http.dart' as http;
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/data/extraction/llm_ocr_engine.dart';
import 'package:studyking/core/data/extraction/ml_kit_ocr_engine.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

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

  final OcrMode mode;
  final OcrEngine _mlKitEngine;
  final OcrEngine _llmEngine;
  final double _lowConfidenceThreshold;
  final http.Client _httpClient;
  final OcrHostResolver _hostResolver;

  /// Deadline for each OCR image URL download attempt (send and body
  /// stream), so a server that accepts but never responds cannot hang
  /// ingestion forever (#1104). Injectable for tests.
  final Duration _downloadTimeout;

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
    OcrHostResolver? hostResolver,
    Duration downloadTimeout = Timeouts.apiCall,
  }) : _downloadTimeout = downloadTimeout,
       _hostResolver = hostResolver ?? ((host) => InternetAddress.lookup(host)),
       _mlKitEngine = mlKitEngine ?? MlKitOcrEngine(),
       _llmEngine =
           llmEngine ??
           LlmOcrEngine(
             llmService: llmService,
             modelId: modelId,
             localeName: localeName,
           ),
       _lowConfidenceThreshold = lowConfidenceThreshold,
       _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null {
    if (modelId.isEmpty && mode != OcrMode.fast) {
      _logger.w(
        'OcrExtractor created with empty modelId - '
        'LLM OCR fallback will fail',
      );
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
    final resolution = await _resolveInput(rawContent, sourceUrl);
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
        lastEngineError = '${engine.name}: ${result.error ?? 'unknown error'}';
        _logger.w('OCR engine ${engine.name} failed: ${result.error}');
        continue;
      }
      anyEngineSucceeded = true;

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
  ) async {
    try {
      if (rawContent.startsWith('file://')) {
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
          return const _InputResolution.unreadable();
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
          return const _InputResolution.unreadable();
        } on _BlockedDownload {
          _logger.w('Blocked OCR image URL by host guard: $rawContent');
          // Reject outright: falling back to URL passthrough would hand the
          // same internal URL to the LLM engine.
          return const _InputResolution.unreadable();
        } on TimeoutException catch (e) {
          _logger.w(
            'Timed out after $_downloadTimeout downloading OCR image '
            'URL $rawContent: $e',
          );
        } catch (e) {
          _logger.w('Failed to download image for OCR: $e');
        }
        // Fall back to letting the LLM resolve the URL directly. Blocked
        // and oversized URLs never reach this passthrough (handled above).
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
        // Enforce the same byte ceiling as file/URL inputs BEFORE decoding:
        // for an n-byte image the base64 form is ~4n/3 chars, so anything
        // longer than that cannot decode to within the ceiling.
        final maxBase64Length = maxImageBytes * 4 ~/ 3;
        if (rawContent.length > maxBase64Length) {
          _logger.w(
            'OCR base64 image exceeds the '
            '${maxImageBytes ~/ (1024 * 1024)}MB size ceiling '
            '(${rawContent.length} chars)',
          );
          return _InputResolution.error(
            'OCR image exceeds the '
                '${maxImageBytes ~/ (1024 * 1024)}MB size ceiling',
            'ocr_input_too_large',
          );
        }
        // Validate the WHOLE string, not just the first 100 chars, so a
        // malformed tail is a distinct error rather than a decode throw.
        if (rawContent.length % 4 != 0 ||
            !RegExp(r'^[A-Za-z0-9+/]*={0,2}$').hasMatch(rawContent)) {
          _logger.w(
            'Malformed base64 OCR image input '
            '(length ${rawContent.length})',
          );
          return const _InputResolution.error(
            'Invalid base64 image data',
            'ocr_input_invalid_base64',
          );
        }
        try {
          final bytes = base64Decode(rawContent);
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

      return _InputResolution.input(
        OcrImageInput(rawContent: rawContent, sourceUrl: sourceUrl),
      );
    } catch (e) {
      _logger.w('Failed to resolve OCR input: $e');
      return const _InputResolution.unreadable();
    }
  }

  /// Streams the image at [url], aborting as soon as the accumulated bytes
  /// exceed [maxImageBytes]. Returns `null` when the download fails so the
  /// caller can fall back to URL passthrough; throws [_OversizeDownload]
  /// when the ceiling is breached so the caller can reject the input instead
  /// of handing the same oversized payload to the LLM, and throws
  /// [_BlockedDownload] when the URL (or any redirect hop) fails the SSRF
  /// host guard. Redirects are followed manually (`followRedirects = false`)
  /// so every hop is re-validated before a request is sent to it. Mirrors
  /// the bounded pattern in `WebScraper.fetchPageContent`.
  Future<Uint8List?> _downloadBounded(Uri uri) async {
    var current = uri;
    for (var hop = 0; hop <= 5; hop++) {
      if (!await _isAllowedPublicHttpsUrl(current)) {
        throw _BlockedDownload();
      }
      final request = http.Request('GET', current);
      request.followRedirects = false;
      final response = await _httpClient.send(request).timeout(_downloadTimeout);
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
      await for (final chunk in response.stream.timeout(_downloadTimeout)) {
        if (bytes.length + chunk.length > maxImageBytes) {
          throw _OversizeDownload();
        }
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    }
    return null;
  }

  /// SSRF guard for OCR image URLs: only public HTTPS URLs without userinfo
  /// are fetched. Literal IPs are checked directly (no DNS, no request);
  /// hostnames are resolved via [_hostResolver] and rejected when any
  /// resolved address is loopback/private/link-local/unique-local/metadata
  /// or otherwise non-routable. Fails closed on DNS errors.
  Future<bool> _isAllowedPublicHttpsUrl(Uri uri) async {
    if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.host.isEmpty) {
      return false;
    }
    final host = uri.host.normalized;
    if (host.isEmpty || _isBlockedHostname(host)) return false;

    if (host.contains(':')) {
      try {
        return !_isBlockedAddress(InternetAddress(host));
      } catch (e) {
        _logger.w('Blocked OCR image URL with unparseable IP host $host: $e');
        return false;
      }
    }
    if (_looksLikeNumericIpForm(host)) {
      final octets = _parseStrictIpv4(host);
      if (octets == null) return false;
      return !_isBlockedIpv4Bytes(octets);
    }
    try {
      final addresses = await _hostResolver(host);
      if (addresses.isEmpty) return false;
      return !addresses.any(_isBlockedAddress);
    } catch (e) {
      _logger.w(
        'Blocked OCR image URL whose host $host failed DNS validation: $e',
      );
      return false;
    }
  }

  bool _isBlockedHostname(String host) {
    return host == 'localhost' ||
        host.endsWith('.localhost') ||
        host == 'metadata' ||
        host == 'metadata.google.com' ||
        host == 'metadata.google.internal' ||
        host.endsWith('.local') ||
        host.endsWith('.internal');
  }

  bool _looksLikeNumericIpForm(String host) {
    if (host.startsWith('0x')) return true;
    if (host.isEmpty) return false;
    final firstCode = host.codeUnitAt(0);
    final firstIsDigit = firstCode >= 0x30 && firstCode <= 0x39;
    return firstIsDigit && RegExp(r'^[0-9.]+$').hasMatch(host);
  }

  /// Strict dotted-quad parse; ambiguous forms (leading-zero/octal-style
  /// octets, part counts other than 4, out-of-range octets) return null so
  /// the caller blocks them instead of guessing how a resolver reads them.
  List<int>? _parseStrictIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return null;
    final octets = <int>[];
    for (final part in parts) {
      if (part.isEmpty || part.length > 3) return null;
      if (part.length > 1 && part.startsWith('0')) return null;
      if (!RegExp(r'^[0-9]+$').hasMatch(part)) return null;
      final value = int.parse(part);
      if (value > 255) return null;
      octets.add(value);
    }
    return octets;
  }

  bool _isBlockedIpv4Bytes(List<int> bytes) {
    if (bytes.length != 4) return true;
    final a = bytes[0];
    final b = bytes[1];
    final c = bytes[2];
    if (a == 0 || a == 10 || a == 127) return true;
    if (a == 100 && b >= 64 && b <= 127) return true;
    if (a == 169 && b == 254) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    if (a == 192 && b == 0 && (c == 0 || c == 2)) return true;
    if (a == 198 && (b == 18 || b == 19 || (b == 51 && c == 100))) return true;
    if (a == 203 && b == 0 && c == 113) return true;
    if (a >= 224) return true;
    return false;
  }

  bool _isBlockedAddress(InternetAddress address) {
    if (address.isLoopback || address.isLinkLocal) return true;
    final raw = address.rawAddress;
    if (raw.length == 4) return _isBlockedIpv4Bytes(raw);
    if (raw.length != 16) return true;
    // IPv4-mapped IPv6 (::ffff:a.b.c.d): judge the embedded IPv4 address.
    var isMapped = raw[10] == 0xff && raw[11] == 0xff;
    if (isMapped) {
      for (var i = 0; i < 10; i++) {
        if (raw[i] != 0) isMapped = false;
      }
    }
    if (isMapped) return _isBlockedIpv4Bytes(raw.sublist(12));
    // Unspecified :: and loopback ::1.
    var prefixZero = true;
    for (var i = 0; i < 15; i++) {
      if (raw[i] != 0) prefixZero = false;
    }
    if (prefixZero && (raw[15] == 0 || raw[15] == 1)) return true;
    final b0 = raw[0];
    final b1 = raw[1];
    if (b0 == 0xff) return true;
    if ((b0 & 0xfe) == 0xfc) return true;
    if (b0 == 0xfe && (b1 & 0xc0) == 0x80) return true;
    if (b0 == 0xfe && (b1 & 0xc0) == 0xc0) return true;
    if (b0 == 0x20 && b1 == 0x01 && raw[2] == 0x0d && raw[3] == 0xb8) {
      return true;
    }
    return false;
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
