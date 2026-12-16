import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/ssrf_guard.dart';

Future<List<InternetAddress>> _publicResolver(String host) async =>
    [InternetAddress('93.184.216.34')];

Future<List<InternetAddress>> _privateResolver(String host) async =>
    [InternetAddress('10.1.2.3')];

Future<List<InternetAddress>> _failingResolver(String host) async =>
    throw const SocketException('dns failed');

void main() {
  group('SsrfGuard.isAllowedPublicUrl', () {
    test('allows public http and https hostnames resolving publicly',
        () async {
      for (final url in ['http://example.com/a', 'https://example.com/a']) {
        expect(
          await SsrfGuard.isAllowedPublicUrl(
            Uri.parse(url),
            allowedSchemes: const {'http', 'https'},
            hostResolver: _publicResolver,
          ),
          isTrue,
          reason: url,
        );
      }
    });

    test('rejects schemes outside the allowed set', () async {
      expect(
        await SsrfGuard.isAllowedPublicUrl(
          Uri.parse('http://example.com/a.png'),
          allowedSchemes: const {'https'},
          hostResolver: _publicResolver,
        ),
        isFalse,
      );
      expect(
        await SsrfGuard.isAllowedPublicUrl(
          Uri.parse('https://user:pass@example.com/a'),
          allowedSchemes: const {'https'},
          hostResolver: _publicResolver,
        ),
        isFalse,
      );
    });

    test('rejects direct private/loopback/link-local literal hosts', () async {
      const blocked = [
        'https://127.0.0.1/x',
        'https://10.0.0.5/x',
        'https://192.168.1.10/x',
        'https://172.16.0.9/x',
        'https://169.254.169.254/latest/meta-data',
        'https://[::1]/x',
        'https://[fe80::1]/x',
        'https://[fd00::1]/x',
        'https://localhost/x',
        'https://metadata.google.internal/x',
      ];
      for (final url in blocked) {
        expect(
          await SsrfGuard.isAllowedPublicUrl(
            Uri.parse(url),
            allowedSchemes: const {'http', 'https'},
            hostResolver: _publicResolver,
          ),
          isFalse,
          reason: url,
        );
      }
    });

    test('rejects hostnames resolving to a private address', () async {
      expect(
        await SsrfGuard.isAllowedPublicUrl(
          Uri.parse('https://images.example.com/x.png'),
          allowedSchemes: const {'http', 'https'},
          hostResolver: _privateResolver,
        ),
        isFalse,
      );
    });

    test('fails closed when DNS resolution fails', () async {
      expect(
        await SsrfGuard.isAllowedPublicUrl(
          Uri.parse('https://example.com/x'),
          allowedSchemes: const {'http', 'https'},
          hostResolver: _failingResolver,
        ),
        isFalse,
      );
    });

    test('allows a public literal IP without DNS', () async {
      var resolverCalls = 0;
      final allowed = await SsrfGuard.isAllowedPublicUrl(
        Uri.parse('https://93.184.216.34/x'),
        allowedSchemes: const {'https'},
        hostResolver: (host) async {
          resolverCalls++;
          return [InternetAddress('93.184.216.34')];
        },
      );
      expect(allowed, isTrue);
      expect(resolverCalls, 0);
    });
  });

  group('SsrfGuard.guardedGet', () {
    late HttpServer server;
    String? receivedHostHeader;

    setUp(() async {
      receivedHostHeader = null;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        receivedHostHeader = request.headers.value(HttpHeaders.hostHeader);
        request.response
          ..statusCode = HttpStatus.ok
          ..write('guarded body');
        request.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test(
      'pins the connection to the first validated address instead of '
      're-resolving the host',
      () async {
        var resolverCalls = 0;
        // A rebinding resolver: public on the first lookup, loopback on any
        // later one. A fetch that resolves again would connect to loopback.
        Future<List<InternetAddress>> rebindingResolver(String host) async {
          resolverCalls++;
          return resolverCalls == 1
              ? [InternetAddress('93.184.216.34')]
              : [InternetAddress('127.0.0.1')];
        }

        InternetAddress? connectedTo;
        Future<ConnectionTask<Socket>> connector(
          Uri uri,
          InternetAddress address,
        ) {
          connectedTo = address;
          return Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
        }

        final response = await SsrfGuard.guardedGet(
          Uri.parse('http://rebind.example.com/asset'),
          allowedSchemes: const {'http'},
          hostResolver: rebindingResolver,
          connector: connector,
        );
        final body = await response.stream.bytesToString();

        expect(response.statusCode, 200);
        expect(body, 'guarded body');
        expect(
          resolverCalls,
          1,
          reason: 'the host must be resolved exactly once',
        );
        expect(
          connectedTo,
          InternetAddress('93.184.216.34'),
          reason:
              'the connect step must receive the validated address, never '
              'the loopback answer of a second lookup',
        );
        expect(
          receivedHostHeader,
          'rebind.example.com',
          reason: 'the Host header must keep the original hostname',
        );
      },
    );

    test('blocks without connecting when the first resolution is private',
        () async {
      var connectorCalls = 0;
      await expectLater(
        SsrfGuard.guardedGet(
          Uri.parse('http://internal.example.com/asset'),
          allowedSchemes: const {'http'},
          hostResolver: (_) async => [InternetAddress('127.0.0.1')],
          connector: (uri, address) {
            connectorCalls++;
            return Socket.startConnect(
              InternetAddress.loopbackIPv4,
              server.port,
            );
          },
        ),
        throwsA(isA<SsrfBlockedException>()),
      );
      expect(connectorCalls, 0);
    });
  });
}
