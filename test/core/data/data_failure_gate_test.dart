import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Gate for the i18n convergence (architect marker:
/// `hardcoded-english-error-strings`): the data layer must return structured
/// [DataFailure]s, never English prose or locale-blind number formatting.
void main() {
  List<String> scan(String needle) {
    final offenders = <String>[];
    final root = Directory('lib/core/data');
    for (final entity in root.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        if (line.contains(needle)) {
          offenders.add('${entity.path}:${i + 1}: ${line.trim()}');
        }
      }
    }
    return offenders;
  }

  test('lib/core/data never calls Result.failure(String)', () {
    final offenders = scan('Result.failure(');
    expect(
      offenders,
      isEmpty,
      reason: 'Return Result.dataFailure(DataFailure(code, params: ...)) so '
          'the UI can localize it:\n${offenders.join('\n')}',
    );
  });

  test('lib/core/data never formats user-facing numbers with toStringAsFixed', () {
    final offenders = scan('toStringAsFixed(');
    expect(
      offenders,
      isEmpty,
      reason: 'Use the locale-aware helpers in '
          'lib/core/utils/number_format_utils.dart:\n${offenders.join('\n')}',
    );
  });
}
