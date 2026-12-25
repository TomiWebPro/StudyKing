import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/utils/http_body_decoding.dart';

void main() {
  group('decodeHttpResponseBody', () {
    test('decodes UTF-8 bytes when no charset is declared (#2149)', () {
      const text = 'transcripción de la clase';
      final response = http.Response.bytes(
        utf8.encode(text),
        200,
        headers: {'content-type': 'text/plain'},
      );

      // package:http falls back to latin1 without a declared charset.
      expect(response.body, isNot(text));
      expect(decodeHttpResponseBody(response), text);
    });

    test('honours a declared utf-8 charset', () {
      const text = 'transcripción';
      final response = http.Response.bytes(
        utf8.encode(text),
        200,
        headers: {'content-type': 'text/plain; charset=utf-8'},
      );

      expect(decodeHttpResponseBody(response), text);
    });

    test('honours a declared latin1 charset', () {
      const text = 'transcripción';
      final response = http.Response.bytes(
        latin1.encode(text),
        200,
        headers: {'content-type': 'text/plain; charset=iso-8859-1'},
      );

      expect(decodeHttpResponseBody(response), text);
    });

    test('finds Content-Type regardless of header name casing', () {
      const text = 'transcripción';
      final response = http.Response.bytes(
        utf8.encode(text),
        200,
        headers: {'Content-Type': 'text/plain'},
      );

      expect(decodeHttpResponseBody(response), text);
    });

    test('does not throw on malformed UTF-8 bytes', () {
      final response = http.Response.bytes([0xff, 0xfe, 0x41], 200);

      expect(() => decodeHttpResponseBody(response), returnsNormally);
    });
  });
}
