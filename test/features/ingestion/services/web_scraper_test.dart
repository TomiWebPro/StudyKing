import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';
import 'package:studyking/features/ingestion/services/web_scraper.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' show MockClient;

/// Stub DNS resolver returning a public address so scraper tests stay
/// hermetic (no real DNS/network) while exercising the SSRF host guard.
Future<List<InternetAddress>> _publicHostResolver(String host) async => [
      InternetAddress('93.184.216.34'),
    ];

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
      final scraper = WebScraper(
        httpClient: client,
        cache: cache,
        hostResolver: _publicHostResolver,
      );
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
        cache: InMemoryScrapeCache(),
        hostResolver: _publicHostResolver,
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
        cache: InMemoryScrapeCache(ttl: const Duration(milliseconds: 100)),
        hostResolver: _publicHostResolver,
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
        politenessDelay: const Duration(milliseconds: 400),
        hostResolver: _publicHostResolver,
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
        politenessDelay: const Duration(seconds: 5),
        hostResolver: _publicHostResolver,
      );

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isSuccess, isTrue);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
      scraper.dispose();
    });
  });

  group('web scraper SSRF host guard (#2333)', () {
    test('rejects loopback/private/metadata hosts with zero requests sent',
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
      for (final url in [
        'http://127.0.0.1:8790/api/jobs',
        'https://[::1]/',
        'http://10.0.0.5/page',
        'https://192.168.1.10/page',
        'http://169.254.169.254/latest/meta-data',
        'https://localhost/page',
        'https://[64:ff9b::a9fe:a9fe]/page',
        'https://[2002:7f00:1::]/page',
      ]) {
        final result = await scraper.fetchPageContent(url);
        expect(result.isFailure, isTrue, reason: url);
        expect(result.error, contains('Blocked URL'), reason: url);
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
        hostResolver: (host) async => [InternetAddress('192.168.1.10')],
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Blocked URL'));
      expect(requestCount, 0);
    });

    test('rejects a redirect to a metadata address without requesting it',
        () async {
      final requestedUrls = <Uri>[];
      final followedRedirects = <bool>[];
      final client = MockClient((request) async {
        requestedUrls.add(request.url);
        followedRedirects.add(request.followRedirects);
        return http.Response(
          '',
          302,
          headers: {
            'location': 'http://169.254.169.254/latest/meta-data',
          },
        );
      });
      final scraper = WebScraper(
        httpClient: client,
        hostResolver: _publicHostResolver,
      );
      addTearDown(scraper.dispose);

      final result =
          await scraper.fetchPageContent('https://example.com/start');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Blocked URL'));
      // Only the initial public request was sent (with redirects disabled);
      // the metadata hop was re-validated and never requested.
      expect(requestedUrls, hasLength(1));
      expect(requestedUrls.single.host, 'example.com');
      expect(followedRedirects, [false]);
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
      expect(result.data!.content, contains('web page content used by'));
      expect(requestCount, 2);
    });
  });
}
