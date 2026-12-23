// Regression test for the accessibility pass of the screen golden registry
// (issue #3874): every opt-out must be backed by a tracked issue.
//
// Kept separate from screen_golden_registry_a11y_test.dart so the pure data
// check (test) and the harness widget checks (testWidgets) do not share one
// file, per the repo's unit-vs-widget convention.
import 'package:flutter_test/flutter_test.dart';

import 'screen_golden_matrix_test.dart' show screenGoldenEntries;

void main() {
  test('every accessibility opt-out carries a reason and an issue link', () {
    final optedOut = screenGoldenEntries
        .where((entry) => entry.accessibilityOptOutReason != null)
        .toList();
    for (final entry in optedOut) {
      final reason = entry.accessibilityOptOutReason!;
      expect(reason.trim(), isNotEmpty, reason: entry.name);
      expect(
        reason,
        contains('https://github.com/TomiWebPro/StudyKing/issues/'),
        reason: '${entry.name}: opt-out must link its tracking issue',
      );
      // ignore: avoid_print
      print('[a11y opt-out] ${entry.name}: $reason');
    }
  });
}
