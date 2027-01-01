// Every screen of the golden registry, and the main tabs, in the
// experimental 2077 interface: nothing may overflow, and text and tap targets
// must meet the same guidelines as in the regular one.
//
// With STUDYKING_SCREENSHOT_OUTPUT set, each cell is also written there as a
// PNG, with the room, the city and the thing on the projector.

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/utils/sun.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/n77/n77_room.dart';
import 'package:studyking/core/widgets/n77/n77_scene.dart';
import 'package:studyking/core/widgets/r99/r99_surroundings.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';
import 'package:studyking/features/subjects/presentation/subject_list_screen.dart';

import '../helpers/room_screens.dart';
import '../helpers/visual_goldens.dart';

ThemeData _city(ThemeMode mode, {bool largeTouchTargets = false}) =>
    AppTheme.city2077Theme(
      brightness: mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
      largeTouchTargets: largeTouchTargets,
    );

final RoomLook _look = RoomLook(
  theme: _city,
  sheet: (child) => Builder(
    builder: (context) => N77Panel(
      style: N77Style.maybeOf(context)!,
      padding: const EdgeInsets.all(16),
      child: child,
    ),
  ),
);

final Map<String, ScreenBuild> _screens = roomScreens(_look);

/// Somewhere where it is about half past ten now, in the morning or at night,
/// so that the light is the same at whatever hour this runs.
GeoPlace _where(ThemeMode mode) {
  final now = DateTime.now().toUtc();
  final then = mode == ThemeMode.light ? 10.5 : 22.5;
  return (latitude: 40, longitude: (then - now.hour - now.minute / 60) * 15);
}

final _shown = ValueNotifier(false);

/// The pictures come from files, which the clock of a test does not wait for.
Future<void> _lightRoom(WidgetTester tester) async {
  if (find.byType(N77Room).evaluate().isEmpty) return;
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  await tester.pump();
}

void main() {
  setUpAll(() async {
    // With the face of the device: the boxes a test shows otherwise are twice
    // as wide as its letters.
    await loadAppFonts(device: true);
    // Held here, so that it is not read again for every screen.
    await N77Scene.take(rootBundle);
  });
  setUp(() {
    goldenTheme = _city;
    AppRadius.squareCorners = true;
  });
  tearDown(() {
    goldenTheme = regularGoldenTheme;
    AppRadius.squareCorners = false;
  });

  for (final MapEntry(key: name, value: build) in _screens.entries) {
    for (final locale in const [Locale('en'), Locale('es')]) {
      for (final size in [phone, tablet, desktop]) {
        testWidgets('$name ${locale.languageCode} ${size.width.toInt()}', (
          tester,
        ) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearAllTestValues);
          for (final mode in [ThemeMode.dark, ThemeMode.light]) {
            final key = GlobalKey();
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpWidget(
              RepaintBoundary(
                key: key,
                child: R99Surroundings(
                  place: _where(mode),
                  hidden: _shown,
                  child: build(locale, mode, 1),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '$name ${mode.name}',
            );
            await _lightRoom(tester);
            await tester.pumpAndSettle();
            await exportScreen(
              tester,
              key,
              '$goldenScreensRoot/themes/n77/${name}_${locale.languageCode}_'
              '${size.width.toInt()}_${mode.name}.png',
              pixelRatio: goldenPixelRatioFor(size),
            );
            if (!exportingScreenshots) {
              await expectLater(
                tester,
                meetsGuideline(androidTapTargetGuideline),
              );
            }
          }
        });
      }
    }
  }

  sweepRoomScreens(
    'n77',
    _screens,
    wrap: (mode, app) =>
        R99Surroundings(place: _where(mode), hidden: _shown, child: app),
  );

  testWidgets('a confirmation is asked in a frame', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final key = GlobalKey();
    bool? answer;
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: roomApp(
          _look,
          ThemeMode.dark,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  showSuccessSnackBar(context, 'Saved to your plan');
                  answer = await showConfirmationDialog(
                    context,
                    title: 'Delete this session?',
                    message: 'Its answers stay in your history.',
                    destructive: true,
                  );
                },
                child: const Text('ask'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(AlertDialog), findsOneWidget);
    if (exportingScreenshots) {
      await exportScreen(
        tester,
        key,
        '$goldenScreensRoot/themes/n77/n77_notice_1440_dark.png',
      );
    }

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });

  testWidgets('a page is read beside the projector where there is room', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final subjects = _screens['subject_list_screen']!;
    for (final (size, aside) in [
      (phone, false),
      (const Size(1440, 900), true),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(subjects(const Locale('en'), ThemeMode.dark, 1));
      await tester.pumpAndSettle();
      final page = tester.getRect(find.byType(SubjectListScreen));
      expect(page.left, aside ? greaterThan(400) : 0);
      expect(page.right, size.width);
    }
  });

  testWidgets('a subject keeps its due count at 2x text', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phone;
    tester.platformDispatcher
      ..textScaleFactorTestValue = 2
      ..accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      _screens['subject_list_screen']!(const Locale('en'), ThemeMode.dark, 2),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('12'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
