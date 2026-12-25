import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:studyking/features/settings/presentation/about_version_resolver.dart';

PackageInfo _packageInfo({String version = '2.3.4', String buildNumber = '7'}) {
  return PackageInfo(
    appName: 'StudyKing',
    packageName: 'pro.tomiweb.studyking',
    version: version,
    buildNumber: buildNumber,
  );
}

void main() {
  group('AboutVersionResolver', () {
    test('returns version+buildNumber when package info loads', () async {
      final resolver = AboutVersionResolver(
        loadPackageInfo: () async => _packageInfo(),
      );

      expect(await resolver.resolve('Unknown'), '2.3.4+7');
    });

    test('shows the neutral label on timeout, then the cached real version',
        () async {
      final completer = Completer<PackageInfo>();
      var calls = 0;
      final resolver = AboutVersionResolver(
        loadPackageInfo: () {
          calls++;
          return completer.future;
        },
        timeout: const Duration(milliseconds: 20),
      );

      expect(await resolver.resolve('Unknown'), 'Unknown');

      completer.complete(_packageInfo());
      // A later open awaits the same in-flight lookup instead of
      // restarting it, so the real version finally shows.
      expect(await resolver.resolve('Unknown'), '2.3.4+7');
      expect(calls, 1);
    });

    test('returns the neutral label when the version is empty', () async {
      final resolver = AboutVersionResolver(
        loadPackageInfo: () async => _packageInfo(version: ''),
      );

      expect(await resolver.resolve('Unknown'), 'Unknown');
    });

    test('retries after a failed lookup instead of caching the failure',
        () async {
      var calls = 0;
      final resolver = AboutVersionResolver(
        loadPackageInfo: () async {
          calls++;
          if (calls == 1) throw StateError('platform channel unavailable');
          return _packageInfo(version: '1.0.0', buildNumber: '1');
        },
      );

      expect(await resolver.resolve('Unknown'), 'Unknown');
      expect(await resolver.resolve('Unknown'), '1.0.0+1');
      expect(calls, 2);
    });

    test('caches a successful lookup across calls', () async {
      var calls = 0;
      final resolver = AboutVersionResolver(
        loadPackageInfo: () async {
          calls++;
          return _packageInfo();
        },
      );

      expect(await resolver.resolve('Unknown'), '2.3.4+7');
      expect(await resolver.resolve('Unknown'), '2.3.4+7');
      expect(calls, 1);
    });
  });
}
