import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/app_providers.dart' show ShellTab;
import 'package:studyking/core/services/llm/llm_provider_profile.dart'
    show LlmProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/main.dart' show StudyKingShell;

import '../helpers/screen_golden_registry.dart';
import '../helpers/visual_goldens.dart';
import 'dashboard/presentation/dashboard_screen_golden_test.dart'
    show buildDashboardGolden;
import 'lessons/presentation/lesson_list_screen_golden_test.dart'
    show buildLessonGolden;
import 'mentor/presentation/mentor_screen_golden_test.dart'
    show buildMentorGolden;
import 'planner/presentation/planner_screen_golden_test.dart'
    show buildPlannerGolden;
import 'practice/presentation/screens/practice_screen_golden_test.dart'
    show buildPracticeGolden;
import 'screen_golden_matrix_test.dart'
    show screenGoldenEntries, buildFocusGolden;
import 'teaching/presentation/tutor_screen_golden_test.dart'
    show buildTutorGolden, loadTutorGoldenFonts, TutorContrastGuideline;

Widget Function(Widget) _tab(ShellTab tab) =>
    (screen) => StudyKingShell(
      selectedIndex: tab.index,
      onSelected: (_) {},
      clock: goldenClock,
      bodyContent: screen,
    );

ScreenGoldenBuilder _route(ScreenGoldenEntry entry) => (locale, theme, scale) {
  final tab = switch (entry.name) {
    'subject_list_screen' => ShellTab.subjects,
    'focus_timer_screen' => ShellTab.focus,
    _ => null,
  };
  final screen = entry.build(locale, theme, scale);
  return screenGoldenApp(
    tab == null ? screen : _tab(tab)(screen),
    locale: locale,
    theme: theme,
    textScale: scale,
    pushed: tab == null,
  );
};

// Use screen file stems for the coverage guard. The two additional states
// exercise content below the default subject and planner tabs.
final responsiveScreens = <String, ScreenGoldenBuilder>{
  for (final entry in screenGoldenEntries)
    if (entry.name != 'onboarding_dialog') entry.name: _route(entry),
  'dashboard_screen': (locale, mode, scale) => buildDashboardGolden(
    locale: locale,
    theme: mode,
    textScale: scale,
    shell: true,
  ),
  'settings_screen': (locale, mode, scale) => buildDashboardGolden(
    locale: locale,
    theme: mode,
    textScale: scale,
    shell: true,
    variant: 'settings',
  ),
  'practice_screen': (locale, mode, scale) => buildPracticeGolden(
    locale: locale,
    theme: mode,
    textScale: scale,
    wrapTab: _tab(ShellTab.practice),
  ),
  'mentor_screen': (locale, mode, scale) =>
      buildMentorGolden(locale, mode, scale, wrapTab: _tab(ShellTab.mentor)),
  'planner_screen': (locale, mode, scale) =>
      buildPlannerGolden(locale, mode, scale, 'student', populated: true),
  'calendar': (locale, mode, scale) => buildPlannerGolden(
    locale,
    mode,
    scale,
    'student',
    tab: 1,
    populated: true,
  ),
  'lesson_list_screen': buildLessonGolden,
  'tutor_screen': buildTutorGolden,
};

/// Contrast checks that need the painted text style instead of 3x3 pixel
/// sampling: a semantic box can span a wide row while the text is only one
/// short line, so the surrounding background outnumbers the glyphs.
AccessibilityGuideline _contrastGuideline(String name, Locale locale) {
  final l10n = lookupAppLocalizations(locale);
  return switch (name) {
    'tutor_screen' => TutorContrastGuideline(),
    'session_tracker_screen' => PaintedTextContrastGuideline({
      l10n.noActiveSession,
      l10n.tapStartToBegin,
    }),
    _ => textContrastGuideline,
  };
}

Widget focusStateGolden({bool interrupted = false, String? cap}) =>
    screenGoldenApp(
      _tab(ShellTab.focus)(
        buildFocusGolden(ThemeMode.light, interrupted: interrupted, cap: cap),
      ),
      locale: const Locale('en'),
      theme: ThemeMode.light,
    );

Future<void> loadVisualFonts() async {
  await loadTutorGoldenFonts();
  // The test engine has no OS fallback for symbols such as the arrows in
  // the API setup guide. Keep Roboto first and use a bundled fallback.
  final symbols = FontLoader('GoldenSymbols')
    ..addFont(rootBundle.load('assets/fonts/NotoSerifText.ttf'));
  await symbols.load();
  final han = FontLoader('GoldenHan')
    ..addFont(rootBundle.load('assets/fonts/NotoSerifHans.ttf'));
  await han.load();
  final originalTheme = goldenTheme;
  addTearDown(() => goldenTheme = originalTheme);
  goldenTheme = (mode, {bool largeTouchTargets = false}) {
    final theme = originalTheme(mode, largeTouchTargets: largeTouchTargets);
    return theme.copyWith(
      textTheme: theme.textTheme.apply(
        fontFamilyFallback: const ['GoldenSymbols', 'GoldenHan'],
      ),
    );
  };
}

void main() {
  setUpAll(loadVisualFonts);
  for (final MapEntry(key: name, value: build) in responsiveScreens.entries) {
    for (final (size, locale, mode, scale) in const [
      (phone, Locale('en'), ThemeMode.light, 1.0),
      (landscape, Locale('en'), ThemeMode.light, 1.0),
      (tablet, Locale('en'), ThemeMode.light, 1.0),
      (tablet, Locale('es'), ThemeMode.dark, 1.5),
      (desktop, Locale('en'), ThemeMode.light, 1.0),
      (desktop, Locale('es'), ThemeMode.dark, 1.5),
    ]) {
      testWidgets('$name $size $locale ${mode.name} $scale', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(key: boundary, child: build(locale, mode, scale)),
        );
        await tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 5),
        );
        expect(tester.takeException(), isNull);
        await expectLocalViewport(
          boundary,
          'responsive/${name}_${size.width.toInt()}_'
          '${locale.languageCode}_${mode.name}_${scale.toStringAsFixed(1)}x',
        );
        // Measure tap targets and labels on the actual size first, then check
        // contrast on a larger painting when the Windows rasteriser would
        // otherwise let antialiased edge pixels outnumber the text colour.
        await expectAccessible(tester, checkContrast: false);
        if (contrastSupersampling > 1) {
          await pumpForContrast(
            tester,
            build(locale, mode, scale),
            size,
            factor: contrastSupersampling,
          );
        }
        await expectLater(
          tester,
          meetsGuideline(_contrastGuideline(name, locale)),
        );
      });
    }
  }

  testWidgets('provider menu fits at 2x in Spanish', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phone;
    addTearDown(tester.view.reset);
    final boundary = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: responsiveScreens['api_config_screen']!(
          const Locale('es'),
          ThemeMode.light,
          2,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byType(DropdownButtonFormField<LlmProvider>).first;
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    expect(
      tester.getSize(field).height,
      greaterThanOrEqualTo(kMinInteractiveDimension),
    );
    await expectLocalViewport(boundary, 'responsive/provider_2x');
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(find.text('OpenRouter').hitTestable(), findsOneWidget);
    await expectLocalViewport(boundary, 'responsive/provider_menu_2x');
  });
}
