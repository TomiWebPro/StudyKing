import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Resolves a hostname to its IP addresses for SSRF validation. Injectable
/// so tests can stub DNS without network access.
typedef PublicHostResolver = Future<List<InternetAddress>> Function(String host);

/// Terminal (non-redirect) HTTP response reached through
/// [SsrfGuard.fetchFollowingRedirects], carrying the final hop URI so callers
/// can resolve content-type extensions against the URL that actually answered.
class GuardedHttpResponse {
  final Uri uri;
  final http.StreamedResponse response;

  const GuardedHttpResponse({required this.uri, required this.response});
}

/// SSRF guard shared by user-supplied URL downloads (OCR image URLs,
/// web-scrape page URLs).
///
/// Only URLs whose scheme is in the caller's allowed set, without userinfo,
/// and whose host is public are allowed. Literal IPs are checked directly
/// (no DNS, no request); hostnames are resolved via the supplied resolver
/// and rejected when any resolved address is
/// loopback/private/link-local/unique-local/metadata or otherwise
/// non-routable. Fails closed on DNS errors.
class SsrfGuard {
  static final Logger _logger = const Logger('SsrfGuard');

  /// Prefix of the failure message [fetchFollowingRedirects] returns when a
  /// hop fails the host guard, so callers can map it to their own wording
  /// without parsing free text.
  static const blockedHostFailure = 'Blocked private or internal address';

  SsrfGuard._();

  static Future<bool> isAllowedPublicUrl(
    Uri uri, {
    required Set<String> allowedSchemes,
    PublicHostResolver? hostResolver,
  }) async {
    if (!allowedSchemes.contains(uri.scheme) ||
        uri.userInfo.isNotEmpty ||
        uri.host.isEmpty) {
      return false;
    }
    final host = uri.host.normalized;
    if (host.isEmpty || _isBlockedHostname(host)) return false;

    if (host.contains(':')) {
      try {
        return !_isBlockedAddress(InternetAddress(host));
      } catch (e) {
        _logger.w('Blocked URL with unparseable IP host $host: $e');
        return false;
      }
    }
    if (_looksLikeNumericIpForm(host)) {
      final octets = _parseStrictIpv4(host);
      if (octets == null) return false;
      return !_isBlockedIpv4Bytes(octets);
    }
    try {
      final resolver = hostResolver ?? (host) => InternetAddress.lookup(host);
      final addresses = await resolver(host);
      if (addresses.isEmpty) return false;
      return !addresses.any(_isBlockedAddress);
    } catch (e) {
      _logger.w('Blocked URL whose host $host failed DNS validation: $e');
      return false;
    }
  }

  /// Opens a GET request to [uri] and follows redirects manually, validating
  /// every hop with [isAllowedPublicUrl] before a request is sent to it.
  ///
  /// The single shared implementation of the "validate each redirect hop"
  /// pattern used by user-supplied URL downloads (OCR images, web scraping,
  /// audio URLs). Redirect responses are cancelled; the terminal response is
  /// returned with the final hop URI. The caller owns the returned stream and
  /// must drain or cancel it.
  static Future<Result<GuardedHttpResponse>> fetchFollowingRedirects({
    required Uri uri,
    required http.Client client,
    required Set<String> allowedSchemes,
    PublicHostResolver? hostResolver,
    int maxRedirects = 5,
    Map<String, String> headers = const {},
    Duration? timeout,
  }) async {
    var current = uri;
    for (var hop = 0; hop <= maxRedirects; hop++) {
      if (!await isAllowedPublicUrl(
        current,
        allowedSchemes: allowedSchemes,
        hostResolver: hostResolver,
      )) {
        return Result.failure('$blockedHostFailure: ${current.host}');
      }
      final http.StreamedResponse response;
      try {
        final request = http.Request('GET', current)
          ..followRedirects = false
          ..headers.addAll(headers);
        final send = client.send(request);
        response = await (timeout == null ? send : send.timeout(timeout));
      } catch (e) {
        return Result.failure(
          'Request to ${current.host} failed: $e',
          errorKind: classifyResultError(e),
        );
      }
      if (!_isRedirectStatus(response.statusCode)) {
        return Result.success(
          GuardedHttpResponse(uri: current, response: response),
        );
      }
      final location = response.headers['location'];
      await response.stream.listen(null).cancel();
      if (location == null || location.trim().isEmpty) {
        return Result.failure(
          'Redirect without a location (status ${response.statusCode}) '
          'from ${current.host}',
        );
      }
      if (hop == maxRedirects) {
        return Result.failure('Too many redirects (limit $maxRedirects)');
      }
      current = current.resolve(location);
    }
    return Result.failure('Too many redirects (limit $maxRedirects)');
  }

  static bool _isRedirectStatus(int statusCode) =>
      statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;

  static bool _isBlockedHostname(String host) {
    return host == 'localhost' ||
        host.endsWith('.localhost') ||
        host == 'metadata' ||
        host == 'metadata.google.com' ||
        host == 'metadata.google.internal' ||
        host.endsWith('.local') ||
        host.endsWith('.internal');
  }

  static bool _looksLikeNumericIpForm(String host) {
    if (host.startsWith('0x')) return true;
    if (host.isEmpty) return false;
    final firstCode = host.codeUnitAt(0);
    final firstIsDigit = firstCode >= 0x30 && firstCode <= 0x39;
    return firstIsDigit && RegExp(r'^[0-9.]+$').hasMatch(host);
  }

  /// Strict dotted-quad parse; ambiguous forms (leading-zero/octal-style
  /// octets, part counts other than 4, out-of-range octets) return null so
  /// the caller blocks them instead of guessing how a resolver reads them.
  static List<int>? _parseStrictIpv4(String host) {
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

  static bool _isBlockedIpv4Bytes(List<int> bytes) {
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

  static bool _isBlockedAddress(InternetAddress address) {
    if (address.isLoopback || address.isLinkLocal) return true;
    final raw = address.rawAddress;
    if (raw.length == 4) return _isBlockedIpv4Bytes(raw);
    if (raw.length != 16) return true;
    // Teredo (2001::/32) and local-use NAT64 (64:ff9b:1::/48): fail closed.
    if (raw[0] == 0x20 && raw[1] == 0x01 && raw[2] == 0x00 && raw[3] == 0x00) {
      return true;
    }
    if (raw[0] == 0x00 &&
        raw[1] == 0x64 &&
        raw[2] == 0xff &&
        raw[3] == 0x9b &&
        raw[4] == 0x00 &&
        raw[5] == 0x01) {
      return true;
    }
    // IPv6 forms embedding an IPv4 address: judge the embedded address.
    final embedded = _embeddedIpv4Bytes(raw);
    if (embedded != null) return _isBlockedIpv4Bytes(embedded);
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

  /// The IPv4 address embedded in a 16-byte IPv6 address, or null when the
  /// address embeds none.
  static List<int>? _embeddedIpv4Bytes(List<int> raw) {
    bool allZero(int from, int to) {
      for (var i = from; i < to; i++) {
        if (raw[i] != 0) return false;
      }
      return true;
    }

    // IPv4-compatible ::/96 (also covers unspecified :: and loopback ::1,
    // whose embedded forms 0.0.0.0/0.0.0.1 are blocked as a == 0).
    if (allZero(0, 12)) return raw.sublist(12);
    // IPv4-mapped ::ffff:a.b.c.d.
    if (allZero(0, 10) && raw[10] == 0xff && raw[11] == 0xff) {
      return raw.sublist(12);
    }
    // IPv4-translated ::ffff:0:a.b.c.d (::ffff:0:0/96).
    if (allZero(0, 8) &&
        raw[8] == 0xff &&
        raw[9] == 0xff &&
        raw[10] == 0x00 &&
        raw[11] == 0x00) {
      return raw.sublist(12);
    }
    // NAT64 well-known prefix 64:ff9b::/96.
    if (raw[0] == 0x00 &&
        raw[1] == 0x64 &&
        raw[2] == 0xff &&
        raw[3] == 0x9b &&
        allZero(4, 12)) {
      return raw.sublist(12);
    }
    // 6to4 2002:<ipv4>::/16 embeds the IPv4 in bytes 2..6.
    if (raw[0] == 0x20 && raw[1] == 0x02) return raw.sublist(2, 6);
    return null;
  }
}
