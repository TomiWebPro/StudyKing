// Golden (visual) tests for `DashboardNavCard` using the `flutter_to_image`
// package — the first consumer of the package inside the StudyKing app test tree.
//
// These goldens catch pixel-level regressions (overflow, contrast, density,
// stale l10n, RTL chevron placement) that the structural widget tests in
// `dashboard_nav_card_test.dart` cannot.
//
// See: docs/development/visual-testing.md

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_to_image/flutter_to_image.dart';
import 'package:studyking/features/dashboard/presentation/widgets/dashboard_nav_card.dart';

import '../../../../helpers/visual_goldens.dart';

void main() {
  setUpAll(loadScreenshotFonts);
  // Widget goldens are written under `test/goldens/widgets/` with
  // root-relative paths such as
  // `test/goldens/widgets/dashboard_nav_card_en_390_light.png`. The default
  // `GoldenFileComparator` roots relative golden keys at the *test file's*
  // directory, so from `test/features/dashboard/.../widgets/` that would look
  // in the wrong place. Override it to root lookups at the project root.

  group('DashboardNavCard goldens', () {
    // Locale-appropriate strings so the en/es matrix is visually meaningful
    // (different glyphs / layout), which is what catches stale-l10n regressions.
    // DashboardNavCard takes plain strings (no AppLocalizations lookup), so the
    // locale is exercised through the injected text + the package's Localizations
    // wrapper.
    DashboardNavCard buildCard(Locale locale, {VoidCallback? onTap}) {
      final isEs = locale.languageCode == 'es';
      return DashboardNavCard(
        icon: Icons.school,
        iconColor: Colors.blue,
        title: isEs ? 'Estudiar' : 'Study',
        subtitle: isEs ? 'Siga su progreso' : 'Track your progress',
        onTap: onTap,
      );
    }

    // Disabled stand-in: no chevron, not announced as a button.
    // Modern phone, tablet and desktop widths, en/es x light/dark.
    final phoneCard = Size(phone.width, 120);
    final tabletCard = Size(tablet.width, 120);
    final desktopCard = Size(desktop.width, 120);
    visualMatrix(
      'dashboard_nav_card',
      (locale, mode, scale) =>
          visualApp(buildCard(locale), locale, mode, scale),
      kind: GoldenKind.widget,
      sizes: [phoneCard, tabletCard, desktopCard],
      sweep: [phoneCard, tabletCard, desktopCard],
    );

    // Enabled: the interactive affordance (chevron, ink) must be golden too,
    // at scale 1 in both locales/modes and all three widths.
    visualMatrix(
      'dashboard_nav_card_enabled',
      (locale, mode, scale) =>
          visualApp(buildCard(locale, onTap: () {}), locale, mode, scale),
      kind: GoldenKind.widget,
      sizes: [phoneCard, tabletCard, desktopCard],
      sweep: const [],
    );
    for (final width in [phone.width.toInt(), desktop.width.toInt()]) {
      final cardSize = Size(width.toDouble(), 120);
      testWidgets('RTL navigation card $width', (tester) async {
        final png = await renderWidgetToPng(
          visualApp(
            Directionality(
              textDirection: TextDirection.rtl,
              child: buildCard(const Locale('en')),
            ),
            const Locale('en'),
            ThemeMode.light,
            1,
          ),
          size: cardSize,
          pixelRatio: goldenPixelRatioFor(cardSize),
        );
        await expectLater(
          expectVisualGolden(
            png,
            goldenPath(
              'dashboard_nav_card',
              const Locale('en'),
              cardSize,
              ThemeMode.light,
              kind: GoldenKind.widget,
              textDirection: TextDirection.rtl,
            ),
          ),
          completes,
        );
      });
      testWidgets('RTL enabled navigation card $width', (tester) async {
        final png = await renderWidgetToPng(
          visualApp(
            Directionality(
              textDirection: TextDirection.rtl,
              child: buildCard(const Locale('en'), onTap: () {}),
            ),
            const Locale('en'),
            ThemeMode.light,
            1,
          ),
          size: cardSize,
          pixelRatio: goldenPixelRatioFor(cardSize),
        );
        await expectLater(
          expectVisualGolden(
            png,
            goldenPath(
              'dashboard_nav_card_enabled',
              const Locale('en'),
              cardSize,
              ThemeMode.light,
              kind: GoldenKind.widget,
              textDirection: TextDirection.rtl,
            ),
          ),
          completes,
        );
      });
    }
  });
}
