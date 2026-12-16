import 'dart:io';

import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Resolves a hostname to its IP addresses for SSRF validation.
typedef SsrfHostResolver = Future<List<InternetAddress>> Function(String host);

/// SSRF host guard shared by user-supplied URL fetchers (OCR image downloads
/// and web scraping).
///
/// Only public addresses are allowed: loopback, private, link-local,
/// unique-local, multicast, documentation/metadata and otherwise
/// non-routable targets are rejected. Literal IPs are checked directly;
/// hostnames are resolved via the injected [SsrfHostResolver] and rejected
/// when any resolved address is blocked (fail closed on DNS errors).
///
/// IPv6 addresses that embed an IPv4 address are judged by the embedded
/// IPv4: IPv4-compatible `::/96`, IPv4-mapped `::ffff:0:0/96`, IPv4-translated
/// `::ffff:0:0:0/96`, NAT64 `64:ff9b::/96` and 6to4 `2002::/16`. Teredo
/// `2001::/32` and local-use NAT64 `64:ff9b:1::/48` are translation prefixes
/// whose embedded address cannot be trusted from the literal alone, so they
/// fail closed entirely.
class SsrfHostGuard {
  static final Logger _logger = const Logger('SsrfHostGuard');

  final SsrfHostResolver _hostResolver;

  SsrfHostGuard({SsrfHostResolver? hostResolver})
    : _hostResolver = hostResolver ?? InternetAddress.lookup;

  /// Whether [uri] may be fetched: scheme (HTTPS only when [httpsOnly]),
  /// no userinfo, non-empty public host. Fails closed on DNS errors.
  Future<bool> isAllowedPublicUrl(Uri uri, {bool httpsOnly = false}) async {
    final schemeOk = httpsOnly
        ? uri.scheme == 'https'
        : uri.scheme == 'http' || uri.scheme == 'https';
    if (!schemeOk || uri.userInfo.isNotEmpty || uri.host.isEmpty) {
      return false;
    }
    final host = uri.host.normalized;
    if (host.isEmpty || isBlockedHostname(host)) return false;

    if (host.contains(':')) {
      try {
        return !isBlockedAddress(InternetAddress(host));
      } catch (e) {
        _logger.w('Blocked URL with unparseable IP host $host: $e');
        return false;
      }
    }
    if (_looksLikeNumericIpForm(host)) {
      final octets = _parseStrictIpv4(host);
      if (octets == null) return false;
      return !isBlockedIpv4Bytes(octets);
    }
    try {
      final addresses = await _hostResolver(host);
      if (addresses.isEmpty) return false;
      return !addresses.any(isBlockedAddress);
    } catch (e) {
      _logger.w('Blocked URL whose host $host failed DNS validation: $e');
      return false;
    }
  }

  static bool isBlockedHostname(String host) {
    return host == 'localhost' ||
        host.endsWith('.localhost') ||
        host == 'metadata' ||
        host == 'metadata.google.com' ||
        host == 'metadata.google.internal' ||
        host.endsWith('.local') ||
        host.endsWith('.internal');
  }

  static bool isBlockedIpv4Bytes(List<int> bytes) {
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

  static bool isBlockedAddress(InternetAddress address) {
    if (address.isLoopback || address.isLinkLocal) return true;
    final raw = address.rawAddress;
    if (raw.length == 4) return isBlockedIpv4Bytes(raw);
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
    if (embedded != null) return isBlockedIpv4Bytes(embedded);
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
}
