// Every screen of the golden registry, and the main tabs, in the
// experimental 1999 interface: nothing may overflow, and text and tap targets
// must meet the same guidelines as in the regular one.
//
// With STUDYKING_SCREENSHOT_OUTPUT set, each cell is also written there as a
// PNG, plates and fonts included.

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/widgets/r99/r99_paper.dart';
import 'package:studyking/core/widgets/r99/r99_press.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';
import 'package:studyking/features/subjects/presentation/subject_list_screen.dart';

import '../helpers/room_screens.dart';
import '../helpers/visual_goldens.dart';

ThemeData _archive(ThemeMode mode, {bool largeTouchTargets = false}) =>
    AppTheme.archive1999Theme(
      brightness: mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
      largeTouchTargets: largeTouchTargets,
    );

final RoomLook _look = RoomLook(
  theme: _archive,
  sheet: (child) => R99Paper(child: child),
);

final Map<String, ScreenBuild> _screens = roomScreens(_look);

void main() {
  setUpAll(() => loadAppFonts(device: true));
  setUp(() {
    goldenTheme = _archive;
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
              RepaintBoundary(key: key, child: build(locale, mode, 1)),
            );
            await tester.pumpAndSettle();
            await hangPictures(tester);
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '$name ${mode.name}',
            );
            await exportScreen(
              tester,
              key,
              '$goldenScreensRoot/themes/r99/${name}_${locale.languageCode}_'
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

  sweepRoomScreens('r99', _screens);

  testWidgets('a confirmation and a message are paper too', (tester) async {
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
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.getSize(find.byType(R99Paper)).width, 1440);
    if (exportingScreenshots) {
      await exportScreen(
        tester,
        key,
        '$goldenScreensRoot/themes/r99/r99_notice_1440_dark.png',
      );
    }

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
    expect(find.byType(R99Paper), findsNothing);
  });

  testWidgets('the shell shows a figure only where there is room', (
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
      expect(
        find.text(R99Plate.subjects.caption),
        aside ? findsOneWidget : findsNothing,
      );
      final page = tester.getRect(find.byType(SubjectListScreen));
      expect(page.left, aside ? greaterThan(400) : 0);
      expect(page.right, size.width);
    }
  });

  testWidgets('the caption of the figure follows the text size (#4218)', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    var last = 0.0;
    for (final scale in [1.0, 1.5, 2.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpWidget(
        _screens['subject_list_screen']!(
          const Locale('en'),
          ThemeMode.dark,
          scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final height = tester
          .getSize(find.text(R99Plate.subjects.caption))
          .height;
      expect(height, greaterThan(last * 1.2));
      last = height;
    }
  });

  testWidgets('practice leads with what is due and covers nothing', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 2300);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      _screens['practice']!(const Locale('en'), ThemeMode.light, 1),
    );
    await tester.pumpAndSettle();
    expect(find.byType(R99Floating), findsNothing);
    final rows = tester
        .widgetList<R99LedgerRow>(find.byType(R99LedgerRow))
        .where((row) => row.order != null);
    expect(rows.map((row) => row.order), [for (var i = 1; i <= 11; i++) i]);
    expect(rows.first.title, 'Spaced Repetition');
    expect(
      tester.getTopLeft(find.text('Start Practice')).dy,
      lessThan(tester.getTopLeft(find.text('Quick Practice')).dy),
    );
  });
}
