// Regression tests for the accessibility pass of the screen golden registry
// (issue #3874): the pass must actually catch a too-small tap target, an
// opted-out entry must be skipped loudly, and every opt-out must be backed by
// a tracked issue.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/screen_golden_registry.dart';
import 'screen_golden_matrix_test.dart' show screenGoldenEntries;

/// A synthetic entry whose only control is a 20dp IconButton - far below the
/// 48dp (Android) / 44dp (iOS) tap-target minimums.
ScreenGoldenEntry _tinyTargetEntry({String? optOutReason}) => ScreenGoldenEntry(
  name: 'synthetic_tiny_tap_target',
  accessibilityOptOutReason: optOutReason,
  build: (locale, theme, scale) => Scaffold(
    body: Center(
      child: IconButton(
        onPressed: () {},
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 20, height: 20),
        icon: const Icon(Icons.close),
      ),
    ),
  ),
);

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

  testWidgets('the a11y pass rejects a 20dp tap target', (tester) async {
    await expectLater(
      () => runEntryAccessibility(tester, _tinyTargetEntry()),
      throwsA(isA<TestFailure>()),
    );
  });

  testWidgets('an opted-out entry is skipped and its reason printed', (
    tester,
  ) async {
    const reason =
        'synthetic defect for the harness test: '
        'https://github.com/TomiWebPro/StudyKing/issues/9999';
    await expectLater(
      () =>
          runEntryAccessibility(tester, _tinyTargetEntry(optOutReason: reason)),
      prints(contains('issues/9999')),
    );
  });
}
