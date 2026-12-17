import 'dart:convert' show Encoding, utf8;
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
  final http.Client _httpClient;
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
  })  : _httpClient = httpClient ?? http.Client(),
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
        if (!await SsrfGuard.isAllowedPublicUrl(
          current,
          allowedSchemes: const {'http', 'https'},
          hostResolver: _hostResolver,
        )) {
          _logger.w('Blocked web scrape URL by SSRF guard: ${current.host}');
          return Result.failure(
            'Invalid URL: private or internal addresses are not allowed',
          );
        }
        final request = http.Request('GET', current);
        request.followRedirects = false;
        request.headers['User-Agent'] = ApiConfig.userAgent;
        final response = await _httpClient.send(request).timeout(Timeouts.apiCall);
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
        final mediaType = _tryParseMediaType(response.headers['content-type']);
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
        final extracted =
            isPlainText ? body.trim() : DocumentExtractor.stripHtmlToText(body);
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

  /// Decodes the response body respecting any charset declared in the
  /// Content-Type header (e.g. ISO-8859-1, windows-1252). Falls back to UTF-8
  /// so non-UTF8 pages render correctly instead of producing mojibake.
  String _decodeBody(List<int> bytes, MediaType? mediaType) {
    Encoding encoding = utf8;
    final charset = mediaType?.parameters['charset'];
    if (charset != null && charset.normalized.isNotEmpty) {
      final resolved = Encoding.getByName(charset);
      if (resolved != null) encoding = resolved;
    }
    return encoding == utf8
        ? utf8.decode(bytes, allowMalformed: true)
        : encoding.decode(bytes);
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
    _httpClient.close();
  }
}
