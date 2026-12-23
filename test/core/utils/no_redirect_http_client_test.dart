import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:studyking/core/utils/no_redirect_http_client.dart';

class _RecordingClient extends http.BaseClient {
  final List<http.BaseRequest> requests = [];
  http.Response response = http.Response('', 200);
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    return http.StreamedResponse(
      Stream.value(utf8.encode(response.body)),
      response.statusCode,
      headers: response.headers,
    );
  }

  @override
  void close() {
    closed = true;
  }
}

void main() {
  group('NoRedirectHttpClient', () {
    test('forces followRedirects false on every request', () async {
      final inner = _RecordingClient();
      final client = NoRedirectHttpClient(inner);
      final request = http.Request('GET', Uri.parse('https://api.example.com'))
        ..followRedirects = true;

      await client.send(request);

      expect(inner.requests.single.followRedirects, isFalse);
    });

    test('returns a 3xx response unchanged instead of following it', () async {
      final inner = _RecordingClient()
        ..response = http.Response(
          '',
          302,
          headers: {'location': 'http://127.0.0.1:8080/admin'},
        );
      final client = NoRedirectHttpClient(inner);

      final response = await client.get(
        Uri.parse('https://api.example.com/models'),
      );

      expect(response.statusCode, 302);
      expect(
        inner.requests,
        hasLength(1),
        reason: 'exactly one request, to the validated host',
      );
      expect(inner.requests.single.url.host, 'api.example.com');
    });

    test('delegates close to the inner client', () {
      final inner = _RecordingClient();
      NoRedirectHttpClient(inner).close();

      expect(inner.closed, isTrue);
    });
  });
}
