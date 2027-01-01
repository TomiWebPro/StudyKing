// Every screen of the golden registry, and the main tabs, in Chinese and in
// German, in each of the three interfaces: nothing may overflow. German has
// the long words, Chinese the high and wide letters.
//
// With STUDYKING_SCREENSHOT_OUTPUT set, each cell is also written there as a
// PNG. For Chinese name a face that has it in STUDYKING_DEVICE_FONT.

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_paper.dart';

import '../helpers/room_screens.dart';
import '../helpers/visual_goldens.dart';

Brightness _of(ThemeMode mode) =>
    mode == ThemeMode.dark ? Brightness.dark : Brightness.light;

final Map<String, RoomLook> _looks = {
  'standard': RoomLook(
    theme: regularGoldenTheme,
    sheet: (child) => Card(child: child),
  ),
  '1999': RoomLook(
    theme: (mode, {largeTouchTargets = false}) => AppTheme.archive1999Theme(
      brightness: _of(mode),
      largeTouchTargets: largeTouchTargets,
    ),
    sheet: (child) => R99Paper(child: child),
  ),
  '2077': RoomLook(
    theme: (mode, {largeTouchTargets = false}) => AppTheme.city2077Theme(
      brightness: _of(mode),
      largeTouchTargets: largeTouchTargets,
    ),
    sheet: (child) => Builder(
      builder: (context) => N77Panel(
        style: N77Style.maybeOf(context)!,
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    ),
  ),
};

void main() {
  setUpAll(() async {
    await loadAppFonts(device: true);
    await loadGoldenFallbackFonts();
  });
  tearDown(() {
    goldenTheme = regularGoldenTheme;
    AppRadius.squareCorners = false;
  });

  for (final MapEntry(key: style, value: look) in _looks.entries) {
    for (final language in ['zh', 'de']) {
      for (final MapEntry(key: name, value: build) in roomScreens(
        look,
      ).entries) {
        // What only the rooms show.
        if (style == 'standard' && name == 'states') continue;
        testWidgets('$style $language $name', (tester) async {
          goldenTheme = (mode, {largeTouchTargets = false}) =>
              withGoldenFallback(
                look.theme(mode, largeTouchTargets: largeTouchTargets),
              );
          AppRadius.squareCorners = style != 'standard';
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearAllTestValues);
          for (final (size, mode) in [
            (phone, ThemeMode.dark),
            (tablet, ThemeMode.light),
            (desktop, ThemeMode.light),
          ]) {
            tester.view.physicalSize = size;
            final key = GlobalKey();
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpWidget(
              RepaintBoundary(
                key: key,
                child: build(Locale(language), mode, 1),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '$style $language $name ${size.width.toInt()}',
            );
            await hangPictures(tester);
            await tester.pumpAndSettle();
            await exportScreen(
              tester,
              key,
              '$goldenScreensRoot/languages/${style}_${language}_${name}_'
              '${size.width.toInt()}_${mode.name}.png',
              pixelRatio: goldenPixelRatioFor(size),
            );
          }
        });
      }
    }
  }
}
