// Guard tests for test/helpers/screen_golden_registry.dart (issue #4071):
// the registry's own assertions must be able to fail. Each fixture below is
// deliberately broken in exactly one way and is run through the real
// [runScreenGoldenEntry] runner.

import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';

import 'screen_golden_registry.dart';
import 'visual_goldens.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);

  testWidgets('width guard fails an entry that ignores the desktop width', (
    tester,
  ) async {
    final entry = ScreenGoldenEntry(
      name: 'non_adaptive_fixture',
      build: (locale, theme, scale) =>
          _Fixture(locale: locale, scale: scale, fillWidth: false),
    );

    final failure = await _capturedFailure(
      () => runScreenGoldenEntry(tester, entry),
    );

    expect(failure, isNotNull);
    expect(failure!.message, contains('lay out identically'));
  });

  testWidgets('width guard passes an entry that reflows at 1200', (
    tester,
  ) async {
    final entry = ScreenGoldenEntry(
      name: 'adaptive_fixture',
      build: (locale, theme, scale) =>
          _Fixture(locale: locale, scale: scale, fillWidth: true),
    );

    final failure = await _capturedFailure(
      () => runScreenGoldenEntry(tester, entry),
    );

    expect(
      failure,
      isNull,
      reason: 'an entry that reflows at 1200 must not trip the width guard',
    );
  });

  testWidgets('RTL-only overflow fails an entry without tolerance', (
    tester,
  ) async {
    final entry = ScreenGoldenEntry(
      name: 'rtl_overflow_fixture',
      directionSensitive: true,
      build: (locale, theme, scale) => _Fixture(
        locale: locale,
        scale: scale,
        fillWidth: true,
        overflowInRtl: true,
      ),
    );

    final failure = await _capturedFailure(
      () => runScreenGoldenEntry(tester, entry),
    );

    expect(failure, isNotNull);
    expect(failure!.message, contains('overflows at'));
  });

  testWidgets('RTL overflow is only printed when tolerated', (tester) async {
    final entry = ScreenGoldenEntry(
      name: 'rtl_overflow_tolerated_fixture',
      directionSensitive: true,
      tolerateLayoutOverflow: true,
      build: (locale, theme, scale) => _Fixture(
        locale: locale,
        scale: scale,
        fillWidth: true,
        overflowInRtl: true,
      ),
    );

    final printed = <String>[];
    final failure = await _capturedFailure(
      () => runZoned(
        () => runScreenGoldenEntry(tester, entry),
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => printed.add(line),
        ),
      ),
    );

    expect(
      failure,
      isNull,
      reason: 'a tolerated overflow must not fail the entry',
    );
    expect(
      printed.join('\n'),
      contains('rtl_overflow_tolerated_fixture: RenderFlex overflow'),
      reason: 'a tolerated overflow must still be reported, not swallowed',
    );
  });
}

/// Runs [body], returning the [TestFailure] it throws (or null on success).
///
/// A plain try/catch instead of `expectLater(..., throwsA(...))`: the latter
/// is itself a guarded test API and conflicts with the guarded rendering
/// APIs the runner awaits internally.
Future<TestFailure?> _capturedFailure(Future<void> Function() body) async {
  try {
    await body();
    return null;
  } on TestFailure catch (failure) {
    return failure;
  }
}

/// Fixture whose content can deliberately ignore the width, overflow in RTL
/// only, or adapt to the width - while still differing across the matrix
/// dimensions the registry asserts before the guards under test.
class _Fixture extends StatelessWidget {
  const _Fixture({
    required this.locale,
    required this.scale,
    required this.fillWidth,
    this.overflowInRtl = false,
  });

  final Locale locale;
  final double scale;
  final bool fillWidth;
  final bool overflowInRtl;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${locale.languageCode} ${scale}x',
              style: TextStyle(fontSize: 10 * scale, color: colors.onSurface),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = rtl && overflowInRtl
                    ? 400.0
                    : fillWidth
                    ? constraints.maxWidth
                    : 100.0;
                return SizedBox(
                  height: 20,
                  child: Row(
                    children: [
                      SizedBox(
                        width: width,
                        height: 20,
                        child: ColoredBox(color: colors.primary),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
