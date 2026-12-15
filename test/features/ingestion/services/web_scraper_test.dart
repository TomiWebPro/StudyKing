import 'dart:convert' show latin1;
import 'dart:io' show InternetAddress;
import 'dart:typed_data' show Uint8List;

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/ingestion/services/page_metadata.dart';
import 'package:studyking/features/ingestion/services/web_scraper.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' show MockClient;

/// Hand-written fake client that streams a fixed body in chunks, so the
/// mid-stream size-limit path in WebScraper can be exercised (MockClient
/// can only return whole Response objects with a known contentLength).
class _StreamedClient extends http.BaseClient {
  _StreamedClient(this._stream, {this.contentTypeOverride});

  final Stream<List<int>> _stream;

  /// When set, replaces the content-type header after construction
  /// (http response constructors reject an unparseable content-type
  /// eagerly, so it cannot be passed in directly).
  final String? contentTypeOverride;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = http.StreamedResponse(
      _stream,
      200,
      headers: {'content-type': 'text/html; charset=utf-8'},
    );
    if (contentTypeOverride != null) {
      response.headers['content-type'] = contentTypeOverride!;
    }
    return response;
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
      final scraper = WebScraper(httpClient: client);

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, contains('readable web page content'));
      expect(result.data!.metadata.title, 'My Page');
      expect(result.data!.metadata.description, 'desc');
      scraper.dispose();
    });

    test('returns failure for an invalid url', () async {
      final client = MockClient((_) async => http.Response('x', 200));
      final scraper = WebScraper(httpClient: client);

      final result = await scraper.fetchPageContent('not-a-url');

      expect(result.isFailure, isTrue);
      scraper.dispose();
    });

    test('does not send requests for unsupported URL schemes or missing hosts', () async {
      final client = MockClient((_) async => throw StateError('unexpected fetch'));
      final scraper = WebScraper(httpClient: client);
      addTearDown(scraper.dispose);
      for (final url in ['mailto:student@example.com', 'https:/missing-host']) {
        final result = await scraper.fetchPageContent(url);
        expect(result.error, contains('Invalid URL'));
      }
    });

    test('rejects a response that exceeds the download size limit', () async {
      final client = MockClient((_) async =>
          http.Response.bytes(List<int>.filled(8 * 1024 * 1024 + 1, 0), 200));
      final scraper = WebScraper(httpClient: client);
      addTearDown(scraper.dispose);
      final result = await scraper.fetchPageContent('https://example.com');
      expect(result.error, contains('download size limit'));
    });

    test('returns failure for a non-200 response', () async {
      final client = MockClient((_) async => http.Response('err', 404));
      final scraper = WebScraper(httpClient: client);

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
      final scraper = WebScraper(httpClient: client);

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
      final scraper = WebScraper(httpClient: client, cache: cache);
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
        final scraper = WebScraper(httpClient: client);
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
      final scraper = WebScraper(httpClient: client);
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
      final scraper = WebScraper(httpClient: client);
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
      );

      final result = await scraper.fetchPageContent('https://example.com');

      expect(result.isSuccess, isTrue);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
      scraper.dispose();
    });
  });

  group('web scraper ssrf guard', () {
    InternetAddress publicAddress() =>
        InternetAddress.fromRawAddress(Uint8List.fromList([93, 184, 216, 34]));

    Future<List<InternetAddress>> publicLookup(String host) async =>
        [publicAddress()];

    Future<List<InternetAddress>> privateLookup(String host) async =>
        [InternetAddress.fromRawAddress(Uint8List.fromList([10, 1, 2, 3]))];

    Future<List<InternetAddress>> unexpectedLookup(String host) async =>
        throw StateError('unexpected DNS lookup for $host');

    test(
        'rejects loopback, private, link-local and multicast hosts '
        'without sending a request', () async {
      final client =
          MockClient((_) async => throw StateError('unexpected fetch'));
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: unexpectedLookup,
      );
      addTearDown(scraper.dispose);
      const blocked = [
        'http://127.0.0.1/',
        'http://localhost/',
        'http://LOCALHOST/',
        'http://169.254.169.254/',
        'http://[::1]/',
        'http://[::]/',
        'http://10.0.0.5/',
        'http://192.168.1.1/',
        'http://172.16.5.4/',
        'http://172.31.255.255/',
        'http://0.0.0.0/',
        'http://224.0.0.1/',
        'http://255.255.255.255/',
        'http://[fe80::1]/',
        'http://[fc00::1]/',
        'http://[ff02::1]/',
        'http://[::ffff:127.0.0.1]/',
        'http://app.local/',
        'http://service.localhost/',
        'http://localhost./',
        'http://127.0.0.1./',
        // Obfuscated numeric IPv4 forms of 127.0.0.1.
        'http://2130706433/',
        'http://0x7f.0.0.1/',
        'http://0177.0.0.1/',
        'http://127.1/',
        'http://127.0.1/',
        // IPv6 zone identifier: host contains ':' but does not parse
        // as an IP literal, so the guard fails closed.
        'http://[fe80::1%25eth0]/',
      ];
      for (final url in blocked) {
        final result = await scraper.fetchPageContent(url);
        expect(result.isFailure, isTrue, reason: url);
        expect(result.error, contains('Blocked'), reason: url);
      }
    });

    test('rejects a hostname that resolves to a private address', () async {
      final client =
          MockClient((_) async => throw StateError('unexpected fetch'));
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: privateLookup,
      );
      addTearDown(scraper.dispose);

      final result =
          await scraper.fetchPageContent('https://internal.example.com/');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Blocked'));
    });

    test('rejects a redirect from a public host to a private host',
        () async {
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        if (request.url.host == 'example.com') {
          return http.Response('', 302, headers: {
            'location': 'http://169.254.169.254/latest/meta-data/'
          });
        }
        return okResponse();
      });
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: publicLookup,
      );
      addTearDown(scraper.dispose);

      final result =
          await scraper.fetchPageContent('https://example.com/start');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Blocked'));
      expect(requestCount, equals(1));
    });

    test('follows a redirect to another public host', () async {
      final requested = <String>[];
      final client = MockClient((request) async {
        requested.add(request.url.toString());
        if (request.url.host == 'example.com') {
          return http.Response('', 302,
              headers: {'location': 'https://cdn.example.com/page'});
        }
        return okResponse();
      });
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: publicLookup,
      );
      addTearDown(scraper.dispose);

      final result =
          await scraper.fetchPageContent('https://example.com/start');

      expect(result.isSuccess, isTrue);
      expect(requested, equals([
        'https://example.com/start',
        'https://cdn.example.com/page',
      ]));
    });

    test('stops after too many redirects', () async {
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        return http.Response('', 302,
            headers: {'location': 'https://example.com/loop'});
      });
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: publicLookup,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com/loop');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('too many redirects'));
      expect(requestCount, equals(6));
    });

    test('rejects a redirect without a target', () async {
      final client = MockClient((_) async => http.Response('', 302));
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: publicLookup,
      );
      addTearDown(scraper.dispose);

      final result =
          await scraper.fetchPageContent('https://example.com/start');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('invalid redirect'));
    });

    test('rejects a redirect with an unparseable location', () async {
      final client = MockClient((_) async => http.Response('', 302,
          headers: {'location': 'http://[invalid'}));
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: publicLookup,
      );
      addTearDown(scraper.dispose);

      final result =
          await scraper.fetchPageContent('https://example.com/start');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('invalid redirect'));
    });

    test('rejects a redirect to a non-http scheme', () async {
      final client = MockClient((_) async => http.Response('', 302,
          headers: {'location': 'ftp://example.com/file'}));
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: publicLookup,
      );
      addTearDown(scraper.dispose);

      final result =
          await scraper.fetchPageContent('https://example.com/start');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Blocked redirect'));
    });

    test('allows the fetch when DNS lookup fails transiently', () async {
      final client = MockClient((_) async => okResponse());
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: unexpectedLookup,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com/');

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, contains('Readable web page content'));
    });

    test('rejects a hostname that resolves to no addresses', () async {
      Future<List<InternetAddress>> emptyLookup(String host) async => [];
      final client =
          MockClient((_) async => throw StateError('unexpected fetch'));
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: emptyLookup,
      );
      addTearDown(scraper.dispose);

      final result =
          await scraper.fetchPageContent('https://internal.example.com/');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Could not resolve'));
    });

    test('still scrapes valid public urls', () async {
      final client = MockClient((_) async => okResponse());
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: publicLookup,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com/');

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, contains('Readable web page content'));
    });

    test('still scrapes a public IPv6 literal url', () async {
      final client = MockClient((_) async => okResponse());
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: unexpectedLookup,
      );
      addTearDown(scraper.dispose);

      final result =
          await scraper.fetchPageContent('http://[2606:4700:4700::1111]/');

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, contains('Readable web page content'));
    });
  });

  group('web scraper response handling', () {
    Future<List<InternetAddress>> publicLookup(String host) async =>
        [InternetAddress.fromRawAddress(Uint8List.fromList([93, 184, 216, 34]))];

    test('rejects a stream that exceeds the download size limit mid-body',
        () async {
      final client = _StreamedClient(
        Stream<List<int>>.fromIterable([
          List<int>.filled(5 * 1024 * 1024, 97),
          List<int>.filled(4 * 1024 * 1024, 97),
        ]),
      );
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: publicLookup,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com/');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('download size limit'));
    });

    test('returns failure when the http client throws', () async {
      final client =
          MockClient((_) async => throw StateError('boom fetch'));
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: publicLookup,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com/');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('boom fetch'));
    });

    test('falls back to text decoding for an unparseable content-type',
        () async {
      final client = _StreamedClient(
        Stream<List<int>>.value(htmlBody.codeUnits),
        contentTypeOverride: '%%%not a media type%%%',
      );
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: publicLookup,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com/');

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, contains('Readable web page content'));
    });

    test('decodes a latin-1 body using the declared charset', () async {
      const latin1Html = '<html><body><p>Readable café page content '
          'used by scraper tests.</p></body></html>';
      final client = MockClient((_) async => http.Response.bytes(
            latin1.encode(latin1Html),
            200,
            headers: {'content-type': 'text/html; charset=iso-8859-1'},
          ));
      final scraper = WebScraper(
        httpClient: client,
        hostLookup: publicLookup,
      );
      addTearDown(scraper.dispose);

      final result = await scraper.fetchPageContent('https://example.com/');

      expect(result.isSuccess, isTrue);
      expect(result.data!.content, contains('café page content'));
    });
  });
}
