import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'settings_screen_test_helpers.dart';

void main() {
  setUp(() {
    fakeRepo.settings = SettingsBox();
    fakeRepo.failUpdateSettings = false;
    fakeRepo.failAuxiliaryWrite = false;
    fakeRepo.auxiliaryValues.clear();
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
        'failing daily-cap write is surfaced and sheet stays open (#2265)',
        (tester) async {
      fakeRepo.failAuxiliaryWrite = true;
      addTearDown(() => fakeRepo.failAuxiliaryWrite = false);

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
      expect(fakeRepo.auxiliaryValues.containsKey('dailyCapMinutes'), isFalse);
    });

    testWidgets(
        'awaited daily-cap write persists and closes sheet (#2265)',
        (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox());

      await scrollToWidget(tester, find.text('Daily Study Cap'));
      await tester.tap(find.text('Daily Study Cap'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('30 minutes').last);
      await tester.pumpAndSettle();

      expect(fakeRepo.auxiliaryValues['dailyCapMinutes'], 30);
      // Sheet closed: its options are gone.
      expect(find.text('90 minutes'), findsNothing);
    });

    testWidgets('failing daily-cap read falls back instead of crashing',
        (tester) async {
      fakeRepo.failAuxiliaryRead = true;
      addTearDown(() => fakeRepo.failAuxiliaryRead = false);

      await pumpWithSettings(tester, initialSettings: SettingsBox());

      await scrollToWidget(tester, find.text('Daily Study Cap'));
      expect(tester.takeException(), isNull);
      expect(find.text('No limit'), findsWidgets);
    });

    testWidgets('failing SR config read falls back to the defaults',
        (tester) async {
      fakeRepo.failAuxiliaryRead = true;
      addTearDown(() => fakeRepo.failAuxiliaryRead = false);

      await pumpWithSettings(tester, initialSettings: SettingsBox());

      await scrollToWidget(tester, find.text('Min interval'));
      expect(tester.takeException(), isNull);
      expect(find.text('1 Days'), findsOneWidget);
    });

    testWidgets('failing SR config write is surfaced and keeps the sheet open',
        (tester) async {
      fakeRepo.failAuxiliaryWrite = true;
      addTearDown(() => fakeRepo.failAuxiliaryWrite = false);

      await pumpWithSettings(tester, initialSettings: SettingsBox());

      await scrollToWidget(tester, find.text('Min interval'));
      await tester.tap(find.text('Min interval'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('2 Days').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Something went wrong'), findsOneWidget);
      // Sheet did not close as if saved.
      expect(find.text('2 Days'), findsOneWidget);
    });
  });
}
