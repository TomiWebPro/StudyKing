// Isolated golden matrix for the shared widgets in `lib/core/widgets/`.
//
// The fixtures live in `test/helpers/widget_golden_registry.dart` so the
// registry and the completeness lint (`widget_golden_registry_test.dart`)
// share one source of truth. This file only runs the matrix: en/es x
// phone/tablet/desktop widths x light/dark, plus a phone 2.0x text-scale sweep
// that is asserted to differ from the 1.0x render (a vacuous sweep would
// otherwise pass silently because the PNG baselines are untracked local
// fixtures).
//
// See docs/development/visual-testing.md and AGENTS.md (hand-written fakes,
// ProviderScope overrides, no Hive I/O, fixed student id).

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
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
  final phoneSize = Size(phone.width, entry.height);
  final tabletSize = Size(tablet.width, entry.height);
  final desktopSize = Size(desktop.width, entry.height);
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
    sizes: [phoneSize, tabletSize, desktopSize],
    sweep: [phoneSize],
    scales: const [2],
    kind: entry.kind,
    assertTextScaleDiffers: entry.assertTextScaleDiffers,
  );
}
