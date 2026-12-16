import 'dart:io';
import 'dart:typed_data' show Uint8List;

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOClient;
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Resolves a hostname to its IP addresses for SSRF validation. Injectable
/// so tests can stub DNS without network access.
typedef PublicHostResolver = Future<List<InternetAddress>> Function(String host);

/// Opens the TCP connection (and, for `https`, performs the TLS handshake)
/// to [address] for [uri]. Injectable so tests can observe which address a
/// guarded fetch pins without real network I/O.
typedef PinnedConnector =
    Future<ConnectionTask<Socket>> Function(Uri uri, InternetAddress address);

/// Thrown when a URL fails the SSRF guard: no request was sent for it.
class SsrfBlockedException implements Exception {
  final Uri uri;

  const SsrfBlockedException(this.uri);

  @override
  String toString() => 'SSRF guard blocked $uri';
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
///
/// [guardedGet] closes the DNS-rebinding TOCTOU window of a pure validator:
/// the host is resolved exactly once, every address is validated, and the
/// connection is pinned to the validated address while the `Host` header
/// and TLS SNI keep the original hostname.
class SsrfGuard {
  static final Logger _logger = const Logger('SsrfGuard');

  SsrfGuard._();

  static Future<bool> isAllowedPublicUrl(
    Uri uri, {
    required Set<String> allowedSchemes,
    PublicHostResolver? hostResolver,
  }) async {
    final address = await resolveAllowedAddress(
      uri,
      allowedSchemes: allowedSchemes,
      hostResolver: hostResolver,
    );
    return address != null;
  }

  /// Resolves [uri]'s host exactly once and validates every resolved
  /// address. Returns the address a connection must be pinned to, or `null`
  /// when the URL is blocked. Nothing may re-resolve the host after this:
  /// a second lookup is exactly the rebinding window this guard closes.
  static Future<InternetAddress?> resolveAllowedAddress(
    Uri uri, {
    required Set<String> allowedSchemes,
    PublicHostResolver? hostResolver,
  }) async {
    if (!allowedSchemes.contains(uri.scheme) ||
        uri.userInfo.isNotEmpty ||
        uri.host.isEmpty) {
      return null;
    }
    final host = uri.host.normalized;
    if (host.isEmpty || _isBlockedHostname(host)) return null;

    if (host.contains(':')) {
      try {
        final address = InternetAddress(host);
        return _isBlockedAddress(address) ? null : address;
      } catch (e) {
        _logger.w('Blocked URL with unparseable IP host $host: $e');
        return null;
      }
    }
    if (_looksLikeNumericIpForm(host)) {
      final octets = _parseStrictIpv4(host);
      if (octets == null || _isBlockedIpv4Bytes(octets)) return null;
      return InternetAddress.fromRawAddress(Uint8List.fromList(octets));
    }
    try {
      final resolver = hostResolver ?? (host) => InternetAddress.lookup(host);
      final addresses = await resolver(host);
      if (addresses.isEmpty) return null;
      if (addresses.any(_isBlockedAddress)) return null;
      return addresses.first;
    } catch (e) {
      _logger.w('Blocked URL whose host $host failed DNS validation: $e');
      return null;
    }
  }

  /// Sends a `GET` for [uri] over a connection pinned to the address that
  /// passed validation, so the address actually connected to is the one that
  /// was checked (no second DNS lookup a hostile resolver could answer
  /// differently).
  ///
  /// Redirects are never followed: callers re-validate every hop. The
  /// returned response stream must be consumed or cancelled; a client
  /// created internally is closed when it is.
  ///
  /// [client] is for callers/tests that already own an HTTP client: the URL
  /// is still guard-validated, but requests go through that client (no
  /// socket pinning applies). [connector] overrides the socket connect step
  /// (tests).
  static Future<http.StreamedResponse> guardedGet(
    Uri uri, {
    required Set<String> allowedSchemes,
    PublicHostResolver? hostResolver,
    http.Client? client,
    PinnedConnector? connector,
    Map<String, String>? headers,
  }) async {
    final address = await resolveAllowedAddress(
      uri,
      allowedSchemes: allowedSchemes,
      hostResolver: hostResolver,
    );
    if (address == null) throw SsrfBlockedException(uri);

    final request = http.Request('GET', uri)..followRedirects = false;
    if (headers != null) request.headers.addAll(headers);

    if (client != null) return client.send(request);

    final ioClient = IOClient(
      HttpClient()
        ..findProxy = ((_) => 'DIRECT')
        ..connectionFactory = (url, proxyHost, proxyPort) =>
            (connector ?? _connectPinned)(url, address),
    );
    try {
      final response = await ioClient.send(request);
      return http.StreamedResponse(
        _closingStream(response.stream, ioClient),
        response.statusCode,
        contentLength: response.contentLength,
        request: response.request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: false,
        reasonPhrase: response.reasonPhrase,
      );
    } catch (e) {
      ioClient.close();
      rethrow;
    }
  }

  /// Connects to the already-validated [address]. For `https` the TLS
  /// handshake is done here (HttpClient does not wrap factory-provided
  /// sockets) with the original hostname so SNI and certificate checks still
  /// target the URL's host, never the pinned address.
  static Future<ConnectionTask<Socket>> _connectPinned(
    Uri uri,
    InternetAddress address,
  ) async {
    final task = await Socket.startConnect(address, uri.port);
    if (uri.scheme != 'https') return task;
    final secure = task.socket.then(
      (socket) => SecureSocket.secure(socket, host: uri.host),
    );
    return ConnectionTask.fromSocket(secure, task.cancel);
  }

  /// Closes [client] when [source] completes, errors, or is cancelled.
  static Stream<List<int>> _closingStream(
    Stream<List<int>> source,
    http.Client client,
  ) async* {
    try {
      yield* source;
    } finally {
      client.close();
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
