import 'package:http/http.dart' as http;

/// An [http.Client] decorator that never follows redirects.
///
/// Provider endpoints are validated before a request is sent
/// (`isAllowedEndpoint` in the LLM services, `SsrfGuard` for user-supplied
/// URLs), but `package:http` follows redirects by default: a validated
/// provider URL answering `302 Location: http://127.0.0.1:...` would reach an
/// unvalidated host (blind SSRF, local port scan, CSRF against local admin
/// services - #3692).
///
/// Every request sent through this client is single-hop: [send] forces
/// [http.BaseRequest.followRedirects] to false, so a 3xx response is returned
/// unchanged and the existing status-code branches surface it as a failure.
/// Callers that legitimately need redirects (e.g. `SsrfGuard`'s manual
/// per-hop validation) follow them themselves.
class NoRedirectHttpClient extends http.BaseClient {
  NoRedirectHttpClient(this._inner);

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.followRedirects = false;
    return _inner.send(request);
  }

  @override
  void close() {
    _inner.close();
  }
}
