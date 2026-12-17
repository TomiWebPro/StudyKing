import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'settings_screen_test_helpers.dart';

void main() {
  setUp(() {
    fakeRepo.settings = SettingsBox();
    fakeRepo.failUpdateSettings = false;
  });

  group('SettingsScreen write failures', () {
    testWidgets(
        'failing toggle write is surfaced and does not imply persistence (#2261)',
        (tester) async {
      fakeRepo.failUpdateSettings = true;
      addTearDown(() => fakeRepo.failUpdateSettings = false);

      await pumpWithSettings(
        tester,
        initialSettings: SettingsBox(boldText: false),
      );

      final tile = find.widgetWithText(SwitchListTile, 'Bold Text');
      expect(tile, findsOneWidget);
      await tester.tap(tile);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(fakeRepo.settings.boldText, isFalse);
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    });

    testWidgets(
        'null-error failure shows the generic message instead of crashing (#2381)',
        (tester) async {
      fakeRepo.failUpdateSettings = true;
      fakeRepo.updateFailureError = null;
      addTearDown(() {
        fakeRepo.failUpdateSettings = false;
        fakeRepo.updateFailureError = 'Simulated update failure';
      });

      await pumpWithSettings(
        tester,
        initialSettings: SettingsBox(boldText: false),
      );

      final tile = find.widgetWithText(SwitchListTile, 'Bold Text');
      expect(tile, findsOneWidget);
      await tester.tap(tile);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(fakeRepo.settings.boldText, isFalse);
    });

    testWidgets(
        'failing theme write is surfaced and dialog does not close as saved (#2261)',
        (tester) async {
      fakeRepo.failUpdateSettings = true;
      addTearDown(() => fakeRepo.failUpdateSettings = false);

      await pumpWithSettings(
        tester,
        initialSettings: SettingsBox(themeMode: 0),
      );

      await tester.tap(find.text('Theme'));
      await tester.pumpAndSettle();
      expect(find.text('Dark'), findsOneWidget);

      await tester.tap(find.text('Dark'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Something went wrong'), findsOneWidget);
      // The sheet is still open ('Dark' only exists as a sheet option)...
      expect(find.text('Dark'), findsOneWidget);
      // ...and nothing was persisted.
      expect(fakeRepo.settings.themeMode, 0);
    });

    testWidgets(
        'failed daily-cap write through the settings API is surfaced and sheet stays open (#2694)',
        (tester) async {
      fakeRepo.failScalarWrites = true;
      addTearDown(() => fakeRepo.failScalarWrites = false);

      await pumpWithSettings(tester, initialSettings: SettingsBox());

      await scrollToWidget(tester, find.text('Daily Study Cap'));
      await tester.tap(find.text('Daily Study Cap'));
      await tester.pumpAndSettle();
      expect(find.text('90 minutes'), findsOneWidget);

      await tester.tap(find.text('30 minutes').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Something went wrong'), findsOneWidget);
      // Sheet did not close as if saved.
      expect(find.text('90 minutes'), findsOneWidget);
      expect(fakeRepo.scalarValues['dailyCapMinutes'], isNull);
    });

    testWidgets(
        'awaited daily-cap write with an open box persists and closes sheet (#2265)',
        (tester) async {
      late Directory directory;
      late Box<dynamic> box;
      // Real I/O only completes while the real event loop runs.
      await tester.runAsync(() async {
        directory =
            await Directory.systemTemp.createTemp('settings_write_failure_');
        Hive.init(directory.path);
        box = await Hive.openBox(HiveBoxNames.settings);
      });

      try {
        await pumpWithSettings(tester, initialSettings: SettingsBox());

        await scrollToWidget(tester, find.text('Daily Study Cap'));
        await tester.tap(find.text('Daily Study Cap'));
        await tester.pumpAndSettle();
        expect(find.text('90 minutes'), findsOneWidget);

        await tester.tap(find.text('30 minutes').last);
        // The handler awaits the repository write (mirrored into the open
        // Hive box by the fake): pump and run the real event loop until the
        // write lands and the sheet closes.
        for (
          var i = 0;
          i < 600 &&
              (box.get('dailyCapMinutes') == null ||
                  find.text('90 minutes').evaluate().isNotEmpty);
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 10));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        await tester.pumpAndSettle();

        expect(box.get('dailyCapMinutes'), 30);
        expect(fakeRepo.scalarValues['dailyCapMinutes'], 30);
        // Sheet closed and the tile shows the persisted cap.
        expect(find.text('90 minutes'), findsNothing);
        expect(find.text('30 minutes'), findsOneWidget);
      } finally {
        // Best-effort cleanup. Hive.close() does not complete inside
        // the widget-test zone, so just remove the temp directory
        // (unlinking the open box file is fine on this platform) and
        // leave the box for process teardown.
        await tester.runAsync(
          () => directory.delete(recursive: true),
        );
      }
    });
  });
}
