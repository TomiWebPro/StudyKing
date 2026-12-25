// Completeness gate for the shared-widget golden registry (issue #281).
//
// The golden fixtures themselves live in
// `test/helpers/widget_golden_registry.dart`; this file enforces that the
// registry stays in sync with `lib/core/widgets/`: no file may ship without an
// isolated golden (or a documented exemption), and no registry entry may point
// at a file that no longer exists.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../helpers/widget_golden_registry.dart';

Set<String> _filesOnDisk() => {
  for (final entity in Directory('lib/core/widgets').listSync())
    if (entity is File && entity.path.endsWith('.dart'))
      entity.uri.pathSegments.last,
};

void main() {
  group('shared widget golden registry', () {
    test('every lib/core/widgets file has a golden entry or exemption', () {
      final files = _filesOnDisk();
      expect(files, isNotEmpty, reason: 'run the suite from the package root');
      expect(
        unregisteredWidgetFiles(files),
        isEmpty,
        reason:
            'Add an isolated fixture to widgetGoldenEntries (or a documented '
            'exemption for a non-renderable file) for every shared widget.',
      );
    });

    test('registry has no stale entries for removed files', () {
      expect(staleWidgetRegistryEntries(_filesOnDisk()), isEmpty);
    });

    test('fixture names are unique and every entry covers a file', () {
      final names = [for (final entry in widgetGoldenEntries) entry.name];
      expect(
        names.toSet().length,
        names.length,
        reason: 'duplicate golden fixture name',
      );
      for (final entry in widgetGoldenEntries) {
        expect(entry.name, isNotEmpty);
        expect(entry.files, isNotEmpty, reason: entry.name);
        expect(entry.height, greaterThan(0), reason: entry.name);
      }
    });

    test('every documented exemption states a reason', () {
      widgetGoldenExemptions.forEach((file, reason) {
        expect(reason, isNotEmpty, reason: file);
      });
    });
  });
}
