// The buttons of the 1999 interface in every state. With
// STUDYKING_SCREENSHOT_OUTPUT set they are written there, three times as large.

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/r99_controls.dart';
import '../../helpers/room_screens.dart';
import '../../helpers/visual_goldens.dart';

void main() {
  setUpAll(() => loadAppFonts());

  for (final brightness in Brightness.values) {
    testWidgets('the buttons in ${brightness.name}', (tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(920, 620) * 3;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      debugDisableShadows = false;
      await tester.pumpWidget(
        RepaintBoundary(key: key, child: r99Controls(brightness)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (exportingScreenshots) {
        await exportScreen(
          tester,
          key,
          '$goldenWidgetsRoot/r99/controls_${brightness.name}.png',
          pixelRatio: 3,
        );
      }
      debugDisableShadows = true;
    });

    testWidgets('a quick tap in steps, in ${brightness.name}', (tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(420, 100) * 3;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      debugDisableShadows = false;
      await tester.pumpWidget(
        RepaintBoundary(key: key, child: r99Trio(brightness)),
      );
      await tester.pumpAndSettle();
      final labels = [
        find.text('开始练习'),
        find.text('学习计划'),
        find.byIcon(Icons.add),
      ];
      final rest = [for (final label in labels) tester.getTopLeft(label)];
      Future<void> shoot(int time) => exportingScreenshots
          ? exportScreen(
              tester,
              key,
              '$goldenWidgetsRoot/r99/tap_${brightness.name}_$time.png',
              pixelRatio: 3,
            )
          : Future.value();

      await shoot(0);
      // The finger is up again after a twentieth of a second.
      final fingers = [
        for (final (index, label) in labels.indexed)
          await tester.startGesture(
            tester.getCenter(label),
            pointer: 20 + index,
          ),
      ];
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      for (final finger in fingers) {
        await finger.up();
      }
      await tester.pump();
      // The page did not know before that whether it would be scrolled, so the
      // buttons go down only now.
      var time = 50;
      for (final next in [60, 110, 200, 300, 400]) {
        while (time < next) {
          await tester.pump(const Duration(milliseconds: 10));
          time += 10;
        }
        await shoot(next);
        if (next != 200) continue;
        const board = Offset(0.5, 1.25);
        expect(tester.getTopLeft(labels[0]), rest[0] + board);
        expect(tester.getTopLeft(labels[1]), rest[1] + const Offset(0.5, 1));
        expect(tester.getTopLeft(labels[2]), rest[2] + board);
      }
      await tester.pumpAndSettle();
      expect([for (final label in labels) tester.getTopLeft(label)], rest);
      debugDisableShadows = true;
    });
  }
}
