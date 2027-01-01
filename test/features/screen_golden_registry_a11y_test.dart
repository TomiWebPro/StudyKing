// Regression tests for the accessibility pass of the screen golden registry
// (issue #3874): the pass must actually catch a too-small tap target and an
// opted-out entry must be skipped loudly. The opt-out bookkeeping check lives
// in screen_golden_registry_opt_out_test.dart (unit vs widget separation).
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/screen_golden_registry.dart';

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
