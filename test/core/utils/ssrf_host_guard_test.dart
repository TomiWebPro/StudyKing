import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/ssrf_host_guard.dart';

/// Stub DNS resolver returning a public address so guard tests stay hermetic
/// (no real DNS/network).
Future<List<InternetAddress>> _publicHostResolver(String host) async => [
  InternetAddress('93.184.216.34'),
];

void main() {
  group('SsrfHostGuard embedded IPv4 forms (#2221)', () {
    const blockedEmbeddings = <String, String>{
      'IPv4-compatible ::/96': '::7f00:0001',
      'IPv4-compatible dotted': '::127.0.0.1',
      'IPv4-mapped ::ffff/96': '::ffff:7f00:0001',
      'IPv4-mapped dotted': '::ffff:127.0.0.1',
      'IPv4-translated ::ffff:0/96': '::ffff:0:7f00:0001',
      'NAT64 64:ff9b::/96': '64:ff9b::7f00:0001',
      '6to4 2002::/16': '2002:7f00:0001::',
      'Teredo 2001::/32': '2001:0000:4137:9e76:0000:0000:7f00:0001',
      'NAT64 local-use 64:ff9b:1::/48': '64:ff9b:0001::7f00:0001',
    };

    for (final entry in blockedEmbeddings.entries) {
      test('blocks ${entry.key} embedding loopback', () {
        expect(
          SsrfHostGuard.isBlockedAddress(InternetAddress(entry.value)),
          isTrue,
          reason: entry.value,
        );
      });
    }

    const allowedEmbeddings = <String, String>{
      'IPv4-compatible public': '::0808:0808',
      'IPv4-mapped public': '::ffff:0808:0808',
      'NAT64 public': '64:ff9b::0808:0808',
      '6to4 public': '2002:0808:0808::',
    };

    for (final entry in allowedEmbeddings.entries) {
      test('allows ${entry.key} embedding a public IPv4', () {
        expect(
          SsrfHostGuard.isBlockedAddress(InternetAddress(entry.value)),
          isFalse,
          reason: entry.value,
        );
      });
    }

    test('blocks metadata/link-local embeddings', () {
      expect(
        SsrfHostGuard.isBlockedAddress(InternetAddress('64:ff9b::a9fe:a9fe')),
        isTrue,
      );
      expect(
        SsrfHostGuard.isBlockedAddress(InternetAddress('2002:a9fe:a9fe::')),
        isTrue,
      );
    });

    test('allows ordinary public IPv6 addresses', () {
      for (final host in ['2606:4700:4700::1111', '2001:4860:4860::8888']) {
        expect(
          SsrfHostGuard.isBlockedAddress(InternetAddress(host)),
          isFalse,
          reason: host,
        );
      }
    });

    test('blocks non-routable IPv6 addresses', () {
      for (final host in [
        '::',
        '::1',
        'fe80::1',
        'fec0::1',
        'fd00::1',
        'ff02::1',
        '2001:db8::1',
      ]) {
        expect(
          SsrfHostGuard.isBlockedAddress(InternetAddress(host)),
          isTrue,
          reason: host,
        );
      }
    });
  });

  group('SsrfHostGuard.isAllowedPublicUrl', () {
    test('allows a public hostname and literal public IPs', () async {
      final guard = SsrfHostGuard(hostResolver: _publicHostResolver);
      expect(
        await guard.isAllowedPublicUrl(Uri.parse('https://example.com/x')),
        isTrue,
      );
      expect(
        await guard.isAllowedPublicUrl(Uri.parse('https://8.8.8.8/x')),
        isTrue,
      );
      expect(
        await guard.isAllowedPublicUrl(
          Uri.parse('https://[2606:4700:4700::1111]/x'),
        ),
        isTrue,
      );
    });

    test('blocks literal private/loopback/metadata hosts', () async {
      final guard = SsrfHostGuard(hostResolver: _publicHostResolver);
      for (final url in [
        'https://127.0.0.1/x',
        'https://10.0.0.5/x',
        'https://192.168.1.10/x',
        'https://169.254.169.254/latest/meta-data',
        'https://[::1]/x',
        'https://[::7f00:1]/x',
        'https://[64:ff9b::7f00:1]/x',
        'https://[2002:7f00:1::]/x',
        'https://localhost/x',
        'https://metadata.google.internal/x',
        'https://user:pass@example.com/x',
      ]) {
        expect(
          await guard.isAllowedPublicUrl(Uri.parse(url)),
          isFalse,
          reason: url,
        );
      }
    });

    test('blocks a hostname resolving to a private address', () async {
      final guard = SsrfHostGuard(
        hostResolver: (host) async => [InternetAddress('10.1.2.3')],
      );
      expect(
        await guard.isAllowedPublicUrl(Uri.parse('https://example.com/x')),
        isFalse,
      );
    });

    test('fails closed when DNS resolution throws', () async {
      final guard = SsrfHostGuard(
        hostResolver: (host) async => throw const SocketException('no dns'),
      );
      expect(
        await guard.isAllowedPublicUrl(Uri.parse('https://example.com/x')),
        isFalse,
      );
    });

    test('httpsOnly rejects plain http', () async {
      final guard = SsrfHostGuard(hostResolver: _publicHostResolver);
      expect(
        await guard.isAllowedPublicUrl(
          Uri.parse('http://example.com/x'),
          httpsOnly: true,
        ),
        isFalse,
      );
      expect(
        await guard.isAllowedPublicUrl(Uri.parse('http://example.com/x')),
        isTrue,
      );
    });
  });
}
