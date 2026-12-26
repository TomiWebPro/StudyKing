import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mirror guard detects missing tests and skips generated parts', () async {
    final root = await Directory.systemTemp.createTemp('mirror_guard_');
    addTearDown(() => root.delete(recursive: true));
    final scripts = await Directory('${root.path}/scripts').create();
    final source = await Directory('${root.path}/lib/core/utils')
        .create(recursive: true);
    final tests = await Directory('${root.path}/test/core/utils')
        .create(recursive: true);
    final script = await File('scripts/check_test_conventions.sh')
        .copy('${scripts.path}/check_test_conventions.sh');
    await File('${tests.path}/placeholder_test.dart').writeAsString('void main() {}\n');
    await File('${source.path}/example.dart').writeAsString('class Example {}\n');
    await File('${source.path}/example.mocks.dart').writeAsString('// generated\n');
    await File('${source.path}/part.dart').writeAsString("part of 'example.dart';\n");

    Future<ProcessResult> runGuard() => Process.run('bash', [script.path]);
    final missing = await runGuard();
    expect(missing.exitCode, isNot(0));
    expect(missing.stdout, contains('MISSING: test/core/utils/example_test.dart'));
    expect(missing.stdout, isNot(contains('example.mocks_test.dart')));
    expect(missing.stdout, isNot(contains('part_test.dart')));

    await File('${tests.path}/example_test.dart').writeAsString('void main() {}\n');
    final complete = await runGuard();
    expect(complete.exitCode, 0, reason: '${complete.stdout}\n${complete.stderr}');
  });
}
