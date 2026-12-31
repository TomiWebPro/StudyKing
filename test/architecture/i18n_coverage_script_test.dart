import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // #4067: the script used to print a warning and exit 0.
  test('toStringAsFixed in a presentation file fails the i18n check', () async {
    final fixture = Directory.systemTemp.createTempSync('i18n_coverage_');
    addTearDown(() => fixture.deleteSync(recursive: true));
    File('${fixture.path}/lib/l10n/app_en.arb')
      ..createSync(recursive: true)
      ..writeAsStringSync('{}');
    File('${fixture.path}/lib/features/demo/presentation/demo.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('final s = 1.5.toStringAsFixed(1);\n');

    final result = await Process.run('bash', [
      File('scripts/check_i18n_coverage.sh').absolute.path.replaceAll(r'\', '/'),
    ], workingDirectory: fixture.path);

    expect(result.exitCode, 1);
    expect(result.stdout, contains('demo.dart'));
    expect(result.stdout, contains('ERROR: toStringAsFixed'));
  });
}
