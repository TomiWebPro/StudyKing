import 'dart:io';

import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Resolves a hostname to its IP addresses for SSRF validation. Injectable
/// so tests can stub DNS without network access.
typedef PublicHostResolver = Future<List<InternetAddress>> Function(String host);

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
