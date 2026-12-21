import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards Spanish terminology consistency for "accuracy" (#249): the rest of
/// the es UI already says "precisión" (heatmap tooltip, weak areas, trend,
/// digest, recap, CSV column), so "exactitud" must not creep back into the ARB.
void main() {
  group('es accuracy terminology (#249)', () {
    late Map<String, dynamic> es;

    setUp(() {
      es =
          jsonDecode(File('lib/l10n/app_es.arb').readAsStringSync())
              as Map<String, dynamic>;
    });

    test('no es ARB value uses "exactitud"', () {
      final offenders = <String>[];
      for (final entry in es.entries) {
        if (entry.key.startsWith('@') || entry.value is! String) continue;
        if ((entry.value as String).toLowerCase().contains('exactitud')) {
          offenders.add('${entry.key}: ${entry.value}');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            'The es UI standardises on "precisión" for accuracy (#249); '
            'fix these instead: $offenders',
      );
    });

    test(
      'accuracy, mentorAccuracy and topicAccuracySemantics say "precisión"',
      () {
        expect(es['accuracy'], 'Precisión');
        expect(es['mentorAccuracy'], 'Precisión');
        expect(es['topicAccuracySemantics'], contains('precisión'));
      },
    );
  });
}
