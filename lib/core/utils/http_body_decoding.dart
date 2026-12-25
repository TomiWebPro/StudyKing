import 'dart:convert';

import 'package:http/http.dart' as http;

/// Decodes an HTTP text body without package:http's latin1 fallback.
///
/// package:http decodes with the charset declared in `Content-Type`, but
/// falls back to latin1 when the server declares none. Transcript and page
/// bodies are UTF-8 in practice, so that fallback turns accents/CJK/Arabic
/// into mojibake before they are parsed or stored (#2149).
///
/// When a charset is declared the server's declaration is honoured (via
/// [http.Response.body]); otherwise the raw bytes are decoded as UTF-8,
/// tolerating malformed sequences instead of throwing.
String decodeHttpResponseBody(http.Response response) {
  final contentType = _headerValue(response.headers, 'content-type');
  if (contentType.toLowerCase().contains('charset=')) {
    return response.body;
  }
  return utf8.decode(response.bodyBytes, allowMalformed: true);
}

String _headerValue(Map<String, String> headers, String name) {
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == name) return entry.value;
  }
  return '';
}
