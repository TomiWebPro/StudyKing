import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';

import 'settings_screen_test_helpers.dart';

void main() {
  SettingsBox baseSettings() => SettingsBox(ocrMode: 'fast');

  Future<void> pumpAt(
    WidgetTester tester, {
    required Size surface,
    double textScale = 1.0,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = surface;
    addTearDown(tester.view.reset);
    if (textScale != 1.0) {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
    await tester.pumpWidget(
      buildSettingsScreen(initialSettings: baseSettings()),
    );
    await tester.pumpAndSettle();
    await scrollToWidget(tester, find.byType(SegmentedButton<OcrMode>));
    await tester.pumpAndSettle();
  }

  SegmentedButton<OcrMode> segmented(WidgetTester tester) => tester
      .widget<SegmentedButton<OcrMode>>(find.byType(SegmentedButton<OcrMode>));

  group('Settings OCR engine mode SegmentedButton layout (#3574)', () {
    testWidgets('stacks vertically at phone width', (tester) async {
      await pumpAt(tester, surface: const Size(375, 812));

      expect(segmented(tester).direction, Axis.vertical);
      expect(tester.takeException(), isNull);
    });

    testWidgets('stacks vertically at 2.0x text scale on a wide surface', (
      tester,
    ) async {
      await pumpAt(tester, surface: const Size(800, 3500), textScale: 2.0);

      expect(segmented(tester).direction, Axis.vertical);
      expect(tester.takeException(), isNull);
    });

    testWidgets('stays horizontal on a wide surface at normal text scale', (
      tester,
    ) async {
      await pumpAt(tester, surface: const Size(800, 3500));

      expect(segmented(tester).direction, Axis.horizontal);
      expect(tester.takeException(), isNull);
    });
  });
}
