import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';
import 'package:studyking/features/ingestion/services/web_scraper.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' show MockClient;

Future<List<InternetAddress>> _publicHostResolver(String host) async => [
      InternetAddress('93.184.216.34'),
    ];

/// Hand-written fake that drips the body one small chunk at a time, like a
/// slow-drip server, so the wall-clock body deadline can be exercised (#1642).
class _SlowDripClient extends http.BaseClient {
  _SlowDripClient({required this.chunkCount, required this.chunkInterval});

  final int chunkCount;
  final Duration chunkInterval;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    Stream<List<int>> body() async* {
      for (var i = 0; i < chunkCount; i++) {
        await Future<void>.delayed(chunkInterval);
        yield '<p>chunk $i</p>'.codeUnits;
      }
    }

    return http.StreamedResponse(
      body(),
      200,
      headers: {'content-type': 'text/html; charset=utf-8'},
    );
  }
}

void main() {
  const htmlBody = '<html><head><title>Page</title></head>'
      '<body><p>Readable web page content used by scraper tests.</p></body></html>';

  http.Response okResponse() => http.Response(
        htmlBody,
        200,
        headers: {'content-type': 'text/html; charset=utf-8'},
      );

  group('web scraper fetch', () {
    test('extracts content and metadata from html', () async {
      final client = MockClient((request) async {
        final body = '<html><head><title>My Page</title>'
            '<meta name="description" content="desc"></head>'
            '<body><p>This is some readable web page content that should be '
            'extracted properly by the scraper implementation in tests.</p>'
            '</body></html>';
        return http.Response(
          body,
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      });
      final scraper = WebScraper(httpClient: client, hostResolver: _publicHostResolver);

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, contains('readable web page content'));
      expect(result.data!.metadata.title, 'My Page');
      expect(result.data!.metadata.description, 'desc');
      scraper.dispose();
    });

    test('returns failure for an invalid url', () async {
      final client = MockClient((_) async => http.Response('x', 200));
      final scraper = WebScraper(httpClient: client, hostResolver: _publicHostResolver);

      final result = await scraper.fetchPageContent('not-a-url');

      expect(result.isFailure, isTrue);
      scraper.dispose();
    });

    test('does not send requests for unsupported URL schemes or missing hosts', () async {
      final client = MockClient((_) async => throw StateError('unexpected fetch'));
      final scraper = WebScraper(httpClient: client, hostResolver: _publicHostResolver);
      addTearDown(scraper.dispose);
      for (final url in ['mailto:student@example.com', 'https:/missing-host']) {
        final result = await scraper.fetchPageContent(url);
        expect(result.error, contains('Invalid URL'));
      }
    });

    test('rejects a response that exceeds the download size limit', () async {
      final client = MockClient((_) async =>
          http.Response.bytes(List<int>.filled(8 * 1024 * 1024 + 1, 0), 200));
      final scraper = WebScraper(httpClient: client, hostResolver: _publicHostResolver);
      addTearDown(scraper.dispose);
      final result = await scraper.fetchPageContent('https://example.com');
      expect(result.error, contains('download size limit'));
    });

    test('aborts a slow-drip body at the wall-clock deadline (#1642)',
        () async {
      // 100 chunks x 10ms would stream for about a second; the per-event
      // timeout never fires because each chunk arrives well within it.
      final client = _SlowDripClient(
        chunkCount: 100,
        chunkInterval: const Duration(milliseconds: 10),
      );
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
        bodyTimeout: const Duration(milliseconds: 80),
      );
      addTearDown(scraper.dispose);

      final stopwatch = Stopwatch()..start();
      final result = await scraper.fetchPageContent('https://example.com');
      stopwatch.stop();

      expect(result.isFailure, isTrue);
      expect(result.error, contains('timed out'));
      // Proves the read was cut short instead of consuming the whole body.
      expect(stopwatch.elapsed, lessThan(const Duration(milliseconds: 800)));
    });

    test('reads a normal body within the deadline', () async {
      final client = MockClient((_) async => okResponse());
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
        bodyTimeout: const Duration(seconds: 5),
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isSuccess, isTrue);
    });

    test('returns failure for a non-200 response', () async {
      final client = MockClient((_) async => http.Response('err', 404));
      final scraper = WebScraper(httpClient: client, hostResolver: _publicHostResolver);

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isFailure, isTrue);
      scraper.dispose();
    });

    test('returns failure when no readable content is found', () async {
      final client = MockClient((_) async => http.Response(
        '<html><body></body></html>',
        200,
        headers: {'content-type': 'text/html'},
      ));
      final scraper = WebScraper(httpClient: client, hostResolver: _publicHostResolver);

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isFailure, isTrue);
      scraper.dispose();
    });

    test('rejects a binary application/pdf response instead of caching it',
        () async {
      var requestCount = 0;
      final client = MockClient((_) async {
        requestCount++;
        return http.Response.bytes(
          List<int>.from('%PDF-1.4 binary payload bytes here'.codeUnits),
          200,
          headers: {'content-type': 'application/pdf'},
        );
      });
      final cache = InMemoryScrapeCache();
      final scraper = WebScraper(httpClient: client, cache: cache, hostResolver: _publicHostResolver);
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com/doc.pdf');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Unsupported content type'));
      expect(result.error, contains('application/pdf'));
      expect(await cache.get('https://example.com/doc.pdf'), isNull);

      // Not cached: a second fetch hits the network again.
      final second =
          await scraper.fetchPageContent('https://example.com/doc.pdf');
      expect(second.isFailure, isTrue);
      expect(requestCount, equals(2));
    });

    test('rejects other binary content types', () async {
      for (final contentType in [
        'image/png',
        'application/json',
        'application/zip',
        'audio/mpeg',
      ]) {
        final client = MockClient((_) async => http.Response.bytes(
              List<int>.filled(64, 7),
              200,
              headers: {'content-type': contentType},
            ));
        final scraper = WebScraper(httpClient: client, hostResolver: _publicHostResolver);
        addTearDown(scraper.dispose);
        final result =
            await scraper.fetchPageContent('https://example.com/resource');
        expect(result.isFailure, isTrue, reason: contentType);
        expect(result.error, contains('Unsupported content type'),
            reason: contentType);
      }
    });

    test('returns text/plain content verbatim without tag stripping',
        () async {
      const plain = 'Plain notes <not-a-tag> stay intact here.\nSecond line.';
      final client = MockClient((_) async => http.Response(
            plain,
            200,
            headers: {'content-type': 'text/plain; charset=utf-8'},
          ));
      final scraper = WebScraper(httpClient: client, hostResolver: _publicHostResolver);
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com/notes.txt');

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, equals(plain));
      expect(result.data!.metadata.isEmpty, isTrue);
    });

    test('accepts XML content types', () async {
      final client = MockClient((_) async => http.Response(
            '<feed><title>Example feed title with enough readable text</title></feed>',
            200,
            headers: {'content-type': 'application/atom+xml; charset=utf-8'},
          ));
      final scraper = WebScraper(httpClient: client, hostResolver: _publicHostResolver);
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com/feed');

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, contains('Example feed title'));
    });
  });

  group('web scraper charset handling (#1314)', () {
    http.Response bytesResponse(List<int> body, {String? contentType}) =>
        http.Response.bytes(
          body,
          200,
          headers: {
            if (contentType != null) 'content-type': contentType,
          },
        );

    test('decodes a windows-1252 page with accents and smart quotes',
        () async {
      final body = ('<html><body><p>caf\u00e9 na\u00efve \u0093quoted\u0094 '
              'readable page content for the scraper.</p></body></html>')
          .codeUnits;
      final client = MockClient((_) async => bytesResponse(
            body,
            contentType: 'text/html; charset=windows-1252',
          ));
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, contains('café naïve'));
      expect(result.data!.content, contains('“quoted”'),
          reason: '0x93/0x94 are windows-1252 quotes, not U+FFFD or controls');
    });

    test('sniffs <meta charset> when the header declares none', () async {
      final body = ('<html><head><meta charset="iso-8859-1"></head>'
              '<body><p>caf\u00e9 na\u00efve readable page content.</p>'
              '</body></html>')
          .codeUnits;
      final client = MockClient(
          (_) async => bytesResponse(body, contentType: 'text/html'));
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, contains('café naïve'));
    });

    test('sniffs the charset from <meta http-equiv="Content-Type">',
        () async {
      final body = ('<html><head><meta http-equiv="Content-Type" '
              'content="text/html; charset=windows-1252"></head>'
              '<body><p>caf\u00e9 na\u00efve readable page content.</p>'
              '</body></html>')
          .codeUnits;
      final client = MockClient(
          (_) async => bytesResponse(body, contentType: 'text/html'));
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, contains('café naïve'));
    });

    test('a header charset wins over the meta declaration (#2338)',
        () async {
      // Declares ISO-8859-1 in the meta tag but the header says UTF-8 and
      // the bytes really are UTF-8: the header must win.
      const body = '<html><head><meta charset="iso-8859-1"></head>'
          '<body><p>caf\u00e9 served here readable page content.</p>'
          '</body></html>';
      final client = MockClient((_) async => bytesResponse(
            utf8.encode(body),
            contentType: 'text/html; charset=utf-8',
          ));
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(result.data!.content, contains('caf\u00e9'));
      expect(result.data!.content, isNot(contains('\uFFFD')));
    });

    test('a non-ASCII byte in a us-ascii page does not fail the fetch',
        () async {
      final body = 'caf\u00e9 notes with plain readable text'.codeUnits;
      final client = MockClient((_) async => bytesResponse(
            body,
            contentType: 'text/plain; charset=us-ascii',
          ));
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com/notes.txt');

      expect(result.isSuccess, isTrue,
          reason: 'the body was downloaded; a decode error must not discard it');
      expect(result.data!.content, contains('café'));
    });

    test('invalid UTF-8 without a declared charset decodes leniently',
        () async {
      final body = 'caf\u00e9 legacy bytes'.codeUnits;
      final client = MockClient(
          (_) async => bytesResponse(body, contentType: 'text/plain'));
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com/notes.txt');

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, contains('café'));
    });
  });

  group('web scraper SSRF guard (#1690)', () {
    test('rejects direct private/loopback/metadata hosts with no request sent',
        () async {
      var requestCount = 0;
      final client = MockClient((_) async {
        requestCount++;
        return okResponse();
      });
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
      );
      addTearDown(scraper.dispose);

      const blocked = [
        'http://127.0.0.1/admin',
        'https://10.0.0.5/page',
        'https://192.168.1.10/page',
        'https://172.16.0.9/page',
        'https://169.254.169.254/latest/meta-data',
        'https://[::1]/page',
        'https://localhost/page',
        'https://user:pass@example.com/page',
      ];
      for (final url in blocked) {
        final result = await scraper.fetchPageContent(url);
        expect(result.isFailure, isTrue, reason: url);
        expect(result.error, contains('Invalid URL'), reason: url);
      }
      expect(requestCount, 0);
    });

    test('rejects a hostname resolving to a private address', () async {
      var requestCount = 0;
      final client = MockClient((_) async {
        requestCount++;
        return okResponse();
      });
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: (host) async => [InternetAddress('10.1.2.3')],
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('private or internal'));
      expect(requestCount, 0);
    });

    test('rejects a public-to-private redirect per hop', () async {
      final requestedHosts = <String>[];
      final client = MockClient((request) async {
        requestedHosts.add(request.url.host);
        if (request.url.host == 'example.com') {
          return http.Response(
            '',
            302,
            headers: {'location': 'http://127.0.0.1/evil'},
          );
        }
        return okResponse();
      });
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('private or internal'));
      // Only the initial public request was sent; the private hop was
      // re-validated and never requested.
      expect(requestedHosts, ['example.com']);
    });

    test('follows a public-to-public redirect after re-validation', () async {
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        if (request.url.path == '/start') {
          return http.Response(
            '',
            302,
            headers: {'location': 'https://example.com/real'},
          );
        }
        return okResponse();
      });
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
      );
      addTearDown(scraper.dispose);

      final result =
          await scraper.fetchPageContent('https://example.com/start');

      expect(result.isSuccess, isTrue);
      expect(requestCount, 2);
    });
  });

  group('web scraper cache', () {
    test('serves repeat fetches from cache without a second HTTP call',
        () async {
      var requestCount = 0;
      final client = MockClient((_) async {
        requestCount++;
        return okResponse();
      });
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
        cache: InMemoryScrapeCache(),
      );

      final first = await scraper.fetchPageContent('https://example.com');
      final second = await scraper.fetchPageContent('https://example.com');

      expect(first.isSuccess, isTrue);
      expect(second.isSuccess, isTrue);
      expect(second.data!.fromCache, isTrue);
      expect(second.data!.content, equals(first.data!.content));
      expect(requestCount, equals(1));
      scraper.dispose();
    });

    test('refetches after the cache entry expires', () async {
      var requestCount = 0;
      final client = MockClient((_) async {
        requestCount++;
        return okResponse();
      });
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
        cache: InMemoryScrapeCache(ttl: const Duration(milliseconds: 100)),
      );

      final first = await scraper.fetchPageContent('https://example.com');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final second = await scraper.fetchPageContent('https://example.com');

      expect(first.isSuccess, isTrue);
      expect(second.isSuccess, isTrue);
      expect(second.data!.fromCache, isFalse);
      expect(requestCount, equals(2));
      scraper.dispose();
    });
  });

  group('web scraper politeness', () {
    test('enforces the politeness delay between successive fetches',
        () async {
      final requestTimes = <DateTime>[];
      final client = MockClient((_) async {
        requestTimes.add(DateTime.now());
        return okResponse();
      });
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
        politenessDelay: const Duration(milliseconds: 400),
      );

      await scraper.fetchPageContent('https://example.com/first');
      await scraper.fetchPageContent('https://example.com/second');

      expect(requestTimes, hasLength(2));
      final gap = requestTimes[1].difference(requestTimes[0]);
      expect(gap, greaterThanOrEqualTo(const Duration(milliseconds: 350)));
      scraper.dispose();
    });

    test('does not delay the first fetch', () async {
      final stopwatch = Stopwatch()..start();
      final client = MockClient((_) async => okResponse());
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
        politenessDelay: const Duration(seconds: 5),
      );

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isSuccess, isTrue);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
      scraper.dispose();
    });
  });
}
