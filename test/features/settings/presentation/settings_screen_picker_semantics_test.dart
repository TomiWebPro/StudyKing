import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'settings_screen_test_helpers.dart';

void main() {
  setUpAll(() async {
    // Fresh throwaway storage per run, own file so other tests cannot leave a
    // pending Hive write or an open sheet behind. The box is deliberately left
    // open (deleting it in tearDownAll hangs under the widget-test binding).
    Hive.init(Directory.systemTemp.createTempSync('sk_settings_picker_semantics_').path);
    await Hive.openBox(HiveBoxNames.settings);
  });

  testWidgets(
    'single-choice picker rows expose the active option as selected (#3949)',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Mentor check-in frequency'));
      await tester.tap(find.text('Mentor check-in frequency'));
      await tester.pumpAndSettle();

      Finder sheetRow(String label) => find.descendant(
            of: find.byType(BottomSheet),
            matching: find.widgetWithText(ListTile, label),
          );

      // Default cadence is every day: the checked row announces selected:
      // true while every other row announces selected: false (ListTile
      // forwards `selected` to Semantics; the check icon stays decoration).
      expect(
        tester.getSemantics(sheetRow('Every day')),
        isSemantics(hasSelectedState: true, isSelected: true),
      );
      expect(
        tester.getSemantics(sheetRow('Every 7 days')),
        isSemantics(hasSelectedState: true, isSelected: false),
      );
      semantics.dispose();
    },
  );
}
