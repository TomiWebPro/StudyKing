// Isolated golden matrix for the shared widgets in `lib/core/widgets/`.
//
// The fixtures live in `test/helpers/widget_golden_registry.dart` so the
// registry and the completeness lint (`widget_golden_registry_test.dart`)
// share one source of truth. This file only runs the matrix: en/es x
// 375/1200 x light/dark, plus a 375px 2.0x text-scale sweep that is asserted
// to differ from the 1.0x render (a vacuous sweep would otherwise pass
// silently because the PNG baselines are untracked local fixtures).
//
// See docs/development/visual-testing.md and AGENTS.md (hand-written fakes,
// ProviderScope overrides, no Hive I/O, fixed student id).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import '../../helpers/visual_goldens.dart';
import '../../helpers/widget_golden_registry.dart';

void main() {
  setUpAll(loadScreenshotFonts);

  for (final entry in widgetGoldenEntries) {
    _widgetGoldens(entry);
  }
}

void _widgetGoldens(WidgetGoldenEntry entry) {
  final phone = Size(375, entry.height);
  visualMatrix(
    entry.name,
    (locale, theme, scale) => visualApp(
      Align(
        alignment: AlignmentDirectional.topStart,
        child: Padding(
          padding: entry.inset ? const EdgeInsets.all(16) : EdgeInsets.zero,
          child: Builder(
            builder: (context) =>
                entry.build(context, AppLocalizations.of(context)!),
          ),
        ),
      ),
      locale,
      theme,
      scale,
    ),
    sizes: [phone, Size(1200, entry.height)],
    sweep: [phone],
    scales: const [2],
    assertScaleVariantsDiffer: entry.assertScaleVariantsDiffer,
  );
}
