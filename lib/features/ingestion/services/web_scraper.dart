import 'dart:convert' show Encoding, utf8;
import 'dart:io' show InternetAddress;
import 'dart:typed_data' show BytesBuilder, Uint8List;

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/ingestion/services/document_extractor.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';

/// Resolves [host] to its DNS addresses. Injectable so tests can fake DNS
/// without network access.
typedef HostLookup = Future<List<InternetAddress>> Function(String host);

Future<List<InternetAddress>> _defaultHostLookup(String host) =>
    InternetAddress.lookup(host);

class WebScraper {
  final http.Client _httpClient;
  final ScrapeCache? _cache;
  final HostLookup _hostLookup;
  final Duration politenessDelay;
  static const _maxResponseBytes = 8 * 1024 * 1024;
  static const _maxRedirects = 5;
  static final Logger _logger = const Logger('WebScraper');

  DateTime? _lastFetch;

  /// The scrape cache wired into this scraper, if any. Exposed so
  /// wiring can be verified (e.g. in provider tests).
  ScrapeCache? get cache => _cache;

  WebScraper({
    http.Client? httpClient,
    ScrapeCache? cache,
    HostLookup? hostLookup,
    this.politenessDelay = Duration.zero,
  })  : _httpClient = httpClient ?? http.Client(),
        _cache = cache,
        _hostLookup = hostLookup ?? _defaultHostLookup;

  Future<Result<ScrapedPage>> fetchPageContent(String url) async {
    try {
      final uri = Uri.parse(url);
      if ((uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        return Result.failure('Invalid URL: enter an HTTP or HTTPS web address');
      }

      final blocked = await _blockReason(uri);
      if (blocked != null) {
        _logger.w('Blocked scrape of unsafe host ${uri.host}');
        return Result.failure(blocked);
      }

      if (_cache != null) {
        final cached = await _cache.get(url);
        if (cached != null) {
          _logger.i('Scrape cache hit for ${uri.host}');
          return Result.success(cached.copyWith(fromCache: true));
        }
      }

      await _enforcePoliteness();

      // Automatic redirects are disabled so every hop is validated against
      // the SSRF guard before the next request is dispatched. A public URL
      // must not be able to redirect into an internal service whose
      // response would later be sent to the external LLM.
      var current = uri;
      http.StreamedResponse? streamed;
      for (var hop = 0; ; hop++) {
        final request = http.Request('GET', current);
        request.followRedirects = false;
        request.headers['User-Agent'] = ApiConfig.userAgent;
        streamed = await _httpClient.send(request).timeout(Timeouts.apiCall);
        if (!_isRedirect(streamed.statusCode)) break;
        final location = streamed.headers['location'];
        await streamed.stream.listen(null).cancel();
        streamed = null;
        if (hop >= _maxRedirects) {
          return Result.failure('Failed to fetch page (too many redirects)');
        }
        if (location == null || location.isEmpty) {
          return Result.failure('Failed to fetch page (invalid redirect)');
        }
        final target = Uri.tryParse(location);
        if (target == null) {
          return Result.failure('Failed to fetch page (invalid redirect)');
        }
        final next = current.resolveUri(target);
        if ((next.scheme != 'http' && next.scheme != 'https') ||
            next.host.isEmpty ||
            next.userInfo.isNotEmpty) {
          return Result.failure('Blocked redirect to an unsafe address');
        }
        final redirectBlocked = await _blockReason(next);
        if (redirectBlocked != null) {
          _logger.w('Blocked redirect to unsafe host ${next.host}');
          return Result.failure(redirectBlocked);
        }
        current = next;
      }
      final response = streamed;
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
      await for (final chunk in response.stream.timeout(Timeouts.apiCall)) {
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

  /// SSRF guard: rejects URLs whose host is an internal name, an IP literal
  /// in a non-public range, an obfuscated numeric IPv4 form, or a hostname
  /// that resolves to such an address. Returns the failure message, or null
  /// when the URI is safe to fetch.
  Future<String?> _blockReason(Uri uri) async {
    const blockedMessage =
        'Blocked address: scraping internal network addresses is not allowed';
    var host = uri.host.normalized;
    if (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local')) {
      return blockedMessage;
    }
    final literal = InternetAddress.tryParse(host) ?? _parseNumericIPv4(host);
    if (literal != null) {
      return _isBlockedAddress(literal) ? blockedMessage : null;
    }
    if (host.contains(':')) {
      // Looks like an IPv6 literal but does not parse: fail closed.
      return blockedMessage;
    }
    List<InternetAddress> addresses;
    try {
      addresses = await _hostLookup(host);
    } catch (e) {
      // Transient DNS failure: allow the attempt so the error surfaces from
      // the connection itself instead of inventing a misleading verdict.
      _logger.w('DNS lookup failed for scrape host $host', e);
      return null;
    }
    if (addresses.isEmpty) {
      return 'Could not resolve host address';
    }
    for (final address in addresses) {
      if (_isBlockedAddress(address)) return blockedMessage;
    }
    return null;
  }

  bool _isBlockedAddress(InternetAddress address) {
    final raw = address.rawAddress;
    if (raw.length == 4) {
      return _isBlockedIPv4(raw[0], raw[1], raw[2], raw[3]);
    }
    if (raw.length == 16) {
      const v4MappedPrefix = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255, 255];
      var mapped = true;
      for (var i = 0; i < v4MappedPrefix.length; i++) {
        if (raw[i] != v4MappedPrefix[i]) {
          mapped = false;
          break;
        }
      }
      if (mapped) {
        return _isBlockedIPv4(raw[12], raw[13], raw[14], raw[15]);
      }
      return _isBlockedIPv6(raw);
    }
    return true;
  }

  static bool _isBlockedIPv4(int a, int b, int c, int d) {
    if (a == 127) return true; // loopback 127.0.0.0/8
    if (a == 10) return true; // private 10.0.0.0/8
    if (a == 172 && b >= 16 && b <= 31) return true; // private 172.16/12
    if (a == 192 && b == 168) return true; // private 192.168/16
    if (a == 169 && b == 254) return true; // link-local 169.254/16
    if (a == 0) return true; // software scope 0.0.0.0/8
    if (a >= 224 && a <= 239) return true; // multicast 224.0.0.0/4
    if (a == 255 && b == 255 && c == 255 && d == 255) return true; // broadcast
    return false;
  }

  static bool _isBlockedIPv6(List<int> raw) {
    var allZero = true;
    for (final byte in raw) {
      if (byte != 0) {
        allZero = false;
        break;
      }
    }
    if (allZero) return true; // unspecified ::
    var isLoopback = raw[15] == 1;
    for (var i = 0; i < 15; i++) {
      if (raw[i] != 0) {
        isLoopback = false;
        break;
      }
    }
    if (isLoopback) return true; // loopback ::1
    if (raw[0] == 0xfe && (raw[1] & 0xc0) == 0x80) return true; // fe80::/10
    if ((raw[0] & 0xfe) == 0xfc) return true; // unique local fc00::/7
    if (raw[0] == 0xff) return true; // multicast ff00::/8
    return false;
  }

  /// Parses obfuscated numeric IPv4 forms (`2130706433`, `0x7f.0.0.1`,
  /// `0177.0.0.1`) that [InternetAddress.tryParse] does not accept but that
  /// network stacks may still interpret as IP addresses.
  static InternetAddress? _parseNumericIPv4(String host) {
    int parsePart(String part) {
      if (part.startsWith('0x') || part.startsWith('0X')) {
        return int.parse(part.substring(2), radix: 16);
      }
      if (part.length > 1 &&
          part.startsWith('0') &&
          RegExp(r'^[0-7]+$').hasMatch(part)) {
        return int.parse(part, radix: 8);
      }
      return int.parse(part);
    }

    final single = RegExp(r'^(0[xX][0-9a-fA-F]+|[0-9]+)$').hasMatch(host);
    final dotted = host.split('.');
    final allNumeric = dotted.length >= 2 &&
        dotted.length <= 4 &&
        dotted.every(
            (part) =>
                part.isNotEmpty &&
                RegExp(r'^(0[xX][0-9a-fA-F]+|0[0-7]*|[0-9]+)$')
                    .hasMatch(part));
    if (!single && !allNumeric) return null;
    final values = single ? [host] : dotted;
    final numbers = values.map(parsePart).toList();
    List<int> bytes;
    if (numbers.length == 1) {
      final value = numbers[0];
      if (value < 0 || value > 0xffffffff) return null;
      bytes = [
        (value >> 24) & 0xff,
        (value >> 16) & 0xff,
        (value >> 8) & 0xff,
        value & 0xff,
      ];
    } else {
      final lastMax = numbers.length == 4
          ? 255
          : numbers.length == 3
              ? 65535
              : 0xffffff;
      for (var i = 0; i < numbers.length - 1; i++) {
        if (numbers[i] < 0 || numbers[i] > 255) return null;
      }
      final last = numbers.last;
      if (last < 0 || last > lastMax) return null;
      bytes = numbers.sublist(0, numbers.length - 1);
      // Forms with fewer than 4 parts pack the remaining bits of the
      // address into the last part (24 bits for 2-part hosts, 16 bits
      // for 3-part hosts), matching inet_aton semantics.
      final tailBytes = numbers.length == 4
          ? [last]
          : numbers.length == 3
              ? [(last >> 8) & 0xff, last & 0xff]
              : [
                  (last >> 16) & 0xff,
                  (last >> 8) & 0xff,
                  last & 0xff,
                ];
      bytes = [...bytes, ...tailBytes];
    }
    return InternetAddress.fromRawAddress(Uint8List.fromList(bytes));
  }

  static bool _isRedirect(int statusCode) =>
      statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;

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
