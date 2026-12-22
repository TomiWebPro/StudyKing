import 'dart:convert' show Encoding, latin1, utf8;
import 'dart:io' show InternetAddress;
import 'dart:typed_data' show BytesBuilder;

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/ssrf_guard.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/ingestion/services/document_extractor.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';

class WebScraper {
  /// Injected HTTP client (tests / callers that own one). Production leaves
  /// this `null` so each fetch goes through [SsrfGuard.guardedGet], which
  /// pins the connection to the validated address.
  final http.Client? _httpClient;
  final PublicHostResolver _hostResolver;
  final ScrapeCache? _cache;
  final Duration politenessDelay;

  /// Wall-clock deadline for reading a response body. The per-event
  /// [Stream.timeout] only bounds inactivity, so a slow-drip server that
  /// sends a byte just before each timeout could otherwise stream for
  /// hours; this bounds the whole body read (#1642).
  final Duration bodyTimeout;
  static const _maxResponseBytes = 8 * 1024 * 1024;
  static final Logger _logger = const Logger('WebScraper');

  DateTime? _lastFetch;

  /// The scrape cache wired into this scraper, if any. Exposed so
  /// wiring can be verified (e.g. in provider tests).
  ScrapeCache? get cache => _cache;

  WebScraper({
    http.Client? httpClient,
    ScrapeCache? cache,
    PublicHostResolver? hostResolver,
    this.politenessDelay = Duration.zero,
    this.bodyTimeout = Timeouts.apiCall,
  })  : _httpClient = httpClient,
        _hostResolver = hostResolver ?? ((host) => InternetAddress.lookup(host)),
        _cache = cache;

  Future<Result<ScrapedPage>> fetchPageContent(String url) async {
    try {
      final uri = Uri.parse(url);
      if ((uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        return Result.failure('Invalid URL: enter an HTTP or HTTPS web address');
      }

      if (_cache != null) {
        final cached = await _cache.get(url);
        if (cached != null) {
          _logger.i('Scrape cache hit for ${uri.host}');
          return Result.success(cached.copyWith(fromCache: true));
        }
      }

      await _enforcePoliteness();

      // Manual redirect handling (mirroring OcrExtractor._downloadBounded):
      // the HTTP client must not follow redirects itself, because every
      // hop's host has to pass the SSRF guard before a request is sent to
      // it. The cache check above stays first: entries are only ever
      // written below, after the initial URL has passed the guard.
      var current = uri;
      for (var hop = 0; hop <= 5; hop++) {
        final http.StreamedResponse response;
        try {
          response = await SsrfGuard.guardedGet(
            current,
            allowedSchemes: const {'http', 'https'},
            hostResolver: _hostResolver,
            client: _httpClient,
            headers: {'User-Agent': ApiConfig.userAgent},
          ).timeout(Timeouts.apiCall);
        } on SsrfBlockedException {
          _logger.w('Blocked web scrape URL by SSRF guard: ${current.host}');
          return Result.failure(
            'Invalid URL: private or internal addresses are not allowed',
          );
        }
        final isRedirectStatus = response.statusCode == 301 ||
            response.statusCode == 302 ||
            response.statusCode == 303 ||
            response.statusCode == 307 ||
            response.statusCode == 308;
        if (isRedirectStatus) {
          final location = response.headers['location'];
          await response.stream.listen(null).cancel();
          if (location == null || location.normalized.isEmpty) {
            return Result.failure(
              'Failed to fetch page (status code: ${response.statusCode})',
            );
          }
          if (hop == 5) {
            return Result.failure('Failed to fetch page: too many redirects');
          }
          current = current.resolve(location);
          continue;
        }
        if (response.statusCode != 200) {
          await response.stream.listen(null).cancel();
          return Result.failure(
            'Failed to fetch page (status code: ${response.statusCode})',
          );
        }
        if ((response.contentLength ?? 0) > _maxResponseBytes) {
          await response.stream.listen(null).cancel();
          return Result.failure('Web page exceeds the download size limit');
        }
        final mediaType =
            _tryParseMediaType(response.headers['content-type']);
        if (mediaType != null && !_isSupportedMediaType(mediaType)) {
          await response.stream.listen(null).cancel();
          final mimeType = mediaType.mimeType.normalized;
          _logger.w('Rejected unsupported Content-Type: $mimeType');
          return Result.failure('Unsupported content type: $mimeType');
        }
        final bytes = BytesBuilder(copy: false);
        final bodyDeadline = Stopwatch()..start();
        await for (final chunk in response.stream.timeout(Timeouts.apiCall)) {
          // The per-event timeout above restarts on every chunk, so it
          // never fires for a slow-drip server. Check the wall-clock
          // deadline per chunk instead; returning cancels the stream
          // subscription (#1642).
          if (bodyDeadline.elapsed > bodyTimeout) {
            _logger.w(
              'Aborted web page download after ${bodyTimeout.inMilliseconds}ms '
              '(body did not finish within the deadline)',
            );
            return Result.failure('Web page download timed out');
          }
          if (bytes.length + chunk.length > _maxResponseBytes) {
            return Result.failure('Web page exceeds the download size limit');
          }
          bytes.add(chunk);
        }
        final body = _decodeBody(bytes.takeBytes(), mediaType);
        final isPlainText = mediaType?.mimeType.normalized == 'text/plain';
        final extracted = isPlainText
            ? body.trim()
            : DocumentExtractor.stripHtmlToText(body);
        if (extracted.isEmpty) {
          return Result.failure(
            'No readable content found on the page',
          );
        }

        final metadata = isPlainText
            ? const PageMetadata()
            : DocumentExtractor.extractPageMetadata(body);
        final page = ScrapedPage(content: extracted, metadata: metadata);

        if (_cache != null) {
          await _cache.put(url, page);
        }

        return Result.success(page);
      }
      return Result.failure('Failed to fetch page: too many redirects');
    } catch (e) {
      _logger.w('Web scrape error', e);
      return Result.failure(e.toString());
    }
  }

  /// Parses the Content-Type header, or null when it is absent/empty or
  /// unparseable. An absent header keeps the legacy text-decoding behaviour;
  /// an unparseable one is logged and treated the same way.
  MediaType? _tryParseMediaType(String? contentType) {
    if (contentType == null || contentType.normalized.isEmpty) return null;
    try {
      return MediaType.parse(contentType);
    } catch (e) {
      _logger.w('Could not parse Content-Type; treating response as text', e);
      return null;
    }
  }

  /// Whether [mediaType] denotes readable page text rather than a binary
  /// payload. Allows HTML/XHTML/plain text and XML media types (including
  /// structured `+xml` suffix types such as Atom/RSS feeds).
  bool _isSupportedMediaType(MediaType mediaType) {
    final mimeType = mediaType.mimeType.normalized;
    if (mimeType == 'text/html' ||
        mimeType == 'text/plain' ||
        mimeType == 'application/xhtml+xml') {
      return true;
    }
    final slash = mimeType.indexOf('/');
    if (slash < 0) return false;
    final subtype = mimeType.substring(slash + 1);
    return subtype == 'xml' || subtype.endsWith('+xml');
  }

  /// Charset declared by `<meta charset="...">` or
  /// `<meta http-equiv="Content-Type" content="...; charset=...">`. Only the
  /// first 1024 bytes are scanned, as the HTML spec requires the declaration
  /// to appear there.
  static final _metaCharsetRegex = RegExp(
    r'''<meta[^>]{0,1024}?charset\s*=\s*["']?\s*([a-zA-Z0-9._:-]+)''',
    caseSensitive: false,
  );

  /// Labels the WHATWG Encoding standard resolves to windows-1252: the
  /// latin-1/ascii family. Browsers treat them as windows-1252, which differs
  /// from latin-1 only in 0x80-0x9F (punctuation and typographic quotes).
  static const Set<String> _windows1252Labels = {
    'windows-1252',
    'cp1252',
    'x-cp1252',
    'win-1252',
    'ansi_x3.4-1968',
    'ascii',
    'us-ascii',
    'cp819',
    'csisolatin1',
    'ibm819',
    'iso-8859-1',
    'iso-ir-100',
    'iso8859-1',
    'iso88591',
    'iso_8859-1',
    'iso_8859-1:1987',
    'l1',
    'latin1',
  };

  /// windows-1252 mappings for 0x80-0x9F; every other byte matches latin-1.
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

  /// Decodes the response body to text (#1314). The charset comes from the
  /// Content-Type header when declared, otherwise from a `<meta charset>` /
  /// `http-equiv` declaration in the document. windows-1252 (the web's common
  /// legacy charset) gets its proper 0x80-0x9F mapping, unknown labels fall
  /// back to UTF-8 when the bytes are valid UTF-8 and windows-1252 otherwise,
  /// and a decode error never discards a body that was already downloaded.
  String _decodeBody(List<int> bytes, MediaType? mediaType) {
    try {
      final headerCharset = mediaType?.parameters['charset'];
      final charset =
          headerCharset != null && headerCharset.normalized.isNotEmpty
              ? headerCharset
              : _sniffMetaCharset(bytes);
      final label = charset?.normalized ?? '';

      if (_windows1252Labels.contains(label)) {
        return _decodeWindows1252(bytes);
      }
      final encoding = label.isEmpty ? null : Encoding.getByName(label);
      if (encoding == utf8) {
        return utf8.decode(bytes, allowMalformed: true);
      }
      if (encoding == null) {
        return _decodeUtf8OrWindows1252(bytes);
      }
      // Remaining single-byte encodings (latin-1 and friends) map every
      // byte and never throw.
      return latin1.decode(bytes);
    } catch (e) {
      _logger.w('Failed to decode response body; using windows-1252', e);
      return _decodeWindows1252(bytes);
    }
  }

  /// Reads the charset declared in the document itself, or null when the
  /// document declares none.
  String? _sniffMetaCharset(List<int> bytes) {
    final head =
        latin1.decode(bytes.length > 1024 ? bytes.sublist(0, 1024) : bytes);
    return _metaCharsetRegex.firstMatch(head)?.group(1);
  }

  static final _cp1252HighBytes = RegExp(r'[\x80-\x9F]');

  String _decodeWindows1252(List<int> bytes) =>
      latin1.decode(bytes).replaceAllMapped(
            _cp1252HighBytes,
            (match) =>
                _cp1252Chars[match[0]!.codeUnitAt(0)] ?? match[0]!,
          );

  /// Strict UTF-8 first (so correctly tagged modern pages are not mangled),
  /// windows-1252 as the lenient fallback for legacy bytes.
  String _decodeUtf8OrWindows1252(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException catch (e) {
      _logger.w('Body is not valid UTF-8; decoding as windows-1252', e);
      return _decodeWindows1252(bytes);
    }
  }

  /// Simple politeness delay between successive fetches to avoid hammering a
  /// host. Disabled when [politenessDelay] is zero.
  Future<void> _enforcePoliteness() async {
    if (politenessDelay == Duration.zero) return;
    if (_lastFetch != null) {
      final elapsed = DateTime.now().difference(_lastFetch!);
      if (elapsed < politenessDelay) {
        await Future.delayed(politenessDelay - elapsed);
      }
    }
    _lastFetch = DateTime.now();
  }

  void dispose() {
    _httpClient?.close();
  }
}
