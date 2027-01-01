import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/onboarding/presentation/onboarding_dialog.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/main.dart' show StudyKingShell;

import '../helpers/visual_goldens.dart';
import 'dashboard/presentation/dashboard_screen_golden_test.dart'
    show buildDashboardGolden;
import 'screen_golden_matrix_test.dart' show screenGoldenEntries;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final (size, locale, mode, scale) in const [
    (phone, Locale('en'), ThemeMode.light, 1.0),
    (narrow, Locale('es'), ThemeMode.dark, 2.0),
    (landscape, Locale('es'), ThemeMode.light, 1.5),
    (tablet, Locale('en'), ThemeMode.dark, 1.5),
    (desktop, Locale('en'), ThemeMode.light, 1.0),
  ]) {
    testWidgets('onboarding over dashboard $size $locale ${mode.name} $scale', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: buildDashboardGolden(
            locale: locale,
            theme: mode,
            textScale: scale,
            shell: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final entry = screenGoldenEntries.singleWhere(
        (e) => e.name == 'onboarding_dialog',
      );
      final result = showDialog<bool>(
        context: tester.element(find.byType(StudyKingShell)),
        barrierDismissible: false,
        builder: (_) => entry.build(locale, mode, scale),
      );
      await tester.pumpAndSettle();
      final strings = lookupAppLocalizations(locale);
      final titles = [
        strings.subjects,
        strings.practice,
        strings.mentor,
        strings.aiConfiguration,
        strings.focusMode,
        strings.settings,
      ];
      final dialog = find.byType(OnboardingDialog);
      Finder within(String label) =>
          find.descendant(of: dialog, matching: find.text(label));
      for (final (page, title) in titles.indexed) {
        expect(within(title), findsOneWidget);
        final action = within(
          page == titles.length - 1 ? strings.getStarted : strings.next,
        );
        expect(action.hitTestable(), findsOneWidget);
        final viewport = tester.getRect(find.byType(PageView).last);
        expect(viewport.height, greaterThanOrEqualTo(80));
        expect(viewport.width, lessThanOrEqualTo(480));
        await expectAccessible(tester);
        if (page == 3) {
          final disclosure = within(strings.whatIsApiKey);
          await tester.ensureVisible(disclosure);
          await tester.pumpAndSettle();
          await tester.tap(disclosure);
          await tester.pumpAndSettle();
          final description = within(strings.whatIsApiKeyDescription);
          await tester.ensureVisible(description);
          await tester.pumpAndSettle();
          expect(tester.getRect(description).overlaps(viewport), isTrue);
          await expectAccessible(tester);
        }
        if (size == phone || page == 3 || page == titles.length - 1) {
          await expectLocalViewport(
            boundary,
            'onboarding/onboarding_${size.width.toInt()}_$page',
          );
        }
        await tester.tap(action);
        await tester.pumpAndSettle();
      }
      expect(await result, isTrue);
      expect(dialog, findsNothing);
      expect(find.byType(StudyKingShell), findsOneWidget);
    });
  }
}
