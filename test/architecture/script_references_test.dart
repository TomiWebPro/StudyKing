import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Matches a literal (non-glob) Dart test path, e.g.
/// `test/features/screen_golden_matrix_test.dart`.
///
/// The character class excludes `*`, `?` and `[`, so glob references such as
/// `test/core/constants/*_test.dart` or directory references such as
/// `test/core/services/` are not matched - only paths a shell would expand to
/// one exact file. (#1176)
final RegExp _literalTestDartPath = RegExp(r'test/[\w./-]+\.dart');

void main() {
  test('every literal test path referenced by scripts/*.sh exists', () {
    final projectRoot = Directory.current.path.replaceAll(r'\', '/');
    final scriptsDir = Directory('$projectRoot/scripts');
    expect(
      scriptsDir.existsSync(),
      isTrue,
      reason: 'scripts/ is missing - run from the project root',
    );

    final scripts =
        scriptsDir
            .listSync()
            .whereType<File>()
            .where((file) => file.path.endsWith('.sh'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));

    final references = <String, List<String>>{};
    final missing = <String>[];
    for (final script in scripts) {
      final scriptName = script.path.replaceAll(r'\', '/').split('/').last;
      for (final match in _literalTestDartPath.allMatches(
        script.readAsStringSync(),
      )) {
        final path = match.group(0)!;
        references.putIfAbsent(path, () => <String>[]).add(scriptName);
        if (!File('$projectRoot/$path').existsSync()) {
          missing.add('$path (referenced by scripts/$scriptName)');
        }
      }
    }

    // Guard against regex rot: after deleting the dead steps in
    // run_full_coverage.sh, check_screen_goldens.sh still references a real
    // test file. If nothing matches any more, this test would silently pass.
    expect(
      references,
      isNotEmpty,
      reason:
          'no literal test/*.dart reference found in scripts/*.sh - '
          'the scanner regex no longer matches the scripts',
    );
    expect(
      missing,
      isEmpty,
      reason:
          'scripts reference test files that do not exist:\n'
          '${missing.join('\n')}',
    );
  });
}
