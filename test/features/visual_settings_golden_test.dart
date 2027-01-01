// Golden coverage for the app's visual settings beyond light/dark + text
// scale: high contrast, bold text, large touch targets, reduced motion and a
// larger base font size, across the main tabs/settings at modern phone,
// tablet and desktop widths in English and Spanish.
//
// The screens come from the shared room screen catalogue so they are the same
// real, fully pumped app trees used by the interface-style and language
// suites. Baselines live under `test/goldens/screens/settings/`.

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_theme.dart';

import '../helpers/room_screens.dart';
import '../helpers/visual_goldens.dart';

class _VisualVariant {
  const _VisualVariant({required this.mode, required this.look});

  final ThemeMode mode;
  final RoomLook look;
}

RoomLook _look({
  required GoldenTheme theme,
  bool boldText = false,
  bool highContrast = false,
  bool disableAnimations = false,
  Widget Function(Widget child)? sheet,
}) => RoomLook(
  theme: theme,
  sheet: sheet ?? (child) => Card(child: child),
  boldText: boldText,
  highContrast: highContrast,
  disableAnimations: disableAnimations,
);

final Map<String, _VisualVariant> _variants = {
  'high_contrast_light': _VisualVariant(
    mode: ThemeMode.light,
    look: _look(
      highContrast: true,
      theme: (mode, {largeTouchTargets = false}) =>
          AppTheme.highContrastLightTheme(largeTouchTargets: largeTouchTargets),
    ),
  ),
  'high_contrast_dark': _VisualVariant(
    mode: ThemeMode.dark,
    look: _look(
      highContrast: true,
      theme: (mode, {largeTouchTargets = false}) =>
          AppTheme.highContrastDarkTheme(largeTouchTargets: largeTouchTargets),
    ),
  ),
  'bold_text_light': _VisualVariant(
    mode: ThemeMode.light,
    look: _look(
      boldText: true,
      theme: (mode, {largeTouchTargets = false}) =>
          regularGoldenTheme(mode, largeTouchTargets: largeTouchTargets),
    ),
  ),
  'bold_text_dark': _VisualVariant(
    mode: ThemeMode.dark,
    look: _look(
      boldText: true,
      theme: (mode, {largeTouchTargets = false}) =>
          regularGoldenTheme(mode, largeTouchTargets: largeTouchTargets),
    ),
  ),
  'large_touch_targets_light': _VisualVariant(
    mode: ThemeMode.light,
    look: _look(
      theme: (mode, {largeTouchTargets = false}) =>
          regularGoldenTheme(mode, largeTouchTargets: true),
    ),
  ),
  'large_touch_targets_dark': _VisualVariant(
    mode: ThemeMode.dark,
    look: _look(
      theme: (mode, {largeTouchTargets = false}) =>
          regularGoldenTheme(mode, largeTouchTargets: true),
    ),
  ),
  'reduce_motion_light': _VisualVariant(
    mode: ThemeMode.light,
    look: _look(
      disableAnimations: true,
      theme: (mode, {largeTouchTargets = false}) =>
          regularGoldenTheme(mode, largeTouchTargets: largeTouchTargets),
    ),
  ),
  'font_size_large_light': _VisualVariant(
    mode: ThemeMode.light,
    look: _look(
      theme: (mode, {largeTouchTargets = false}) =>
          AppTheme.lightTheme(fontSize: 24),
    ),
  ),
  'font_size_large_dark': _VisualVariant(
    mode: ThemeMode.dark,
    look: _look(
      theme: (mode, {largeTouchTargets = false}) =>
          AppTheme.darkTheme(fontSize: 24),
    ),
  ),
};

/// Main app tabs plus Settings and Profile: the surfaces most likely to expose
/// a visual-settings regression.
const _screens = [
  'home',
  'subject_list_screen',
  'practice',
  'mentor',
  'planner',
  'focus_timer_screen',
  'settings_screen',
  'profile_screen',
];

void main() {
  setUpAll(() => loadAppFonts(device: true));

  for (final MapEntry(key: variantName, value: variant) in _variants.entries) {
    final screens = roomScreens(variant.look);
    for (final screenName in _screens) {
      for (final locale in const [Locale('en'), Locale('es')]) {
        testWidgets('$variantName $screenName ${locale.languageCode}', (
          tester,
        ) async {
          goldenTheme = variant.look.theme;
          AppRadius.squareCorners = false;
          addTearDown(() => goldenTheme = regularGoldenTheme);
          tester.view.devicePixelRatio = 1;
          // Disable running animations for deterministic frames; the
          // reduce_motion variant also carries the setting through
          // RoomLook.disableAnimations.
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearAllTestValues);
          for (final size in [phone, tablet, desktop]) {
            tester.view.physicalSize = size;
            final key = GlobalKey();
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpWidget(
              RepaintBoundary(
                key: key,
                child: screens[screenName]!(locale, variant.mode, 1),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason:
                  '$variantName $screenName ${locale.languageCode} '
                  '${size.width.toInt()}',
            );
            await hangPictures(tester);
            await tester.pumpAndSettle();
            await exportScreen(
              tester,
              key,
              '$goldenScreensRoot/settings/${variantName}_${screenName}_'
              '${locale.languageCode}_${size.width.toInt()}.png',
              pixelRatio: goldenPixelRatioFor(size),
            );
          }
        });
      }
    }
  }
}
