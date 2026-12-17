import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show selectedModelProvider;
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';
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
        'closed settings box daily-cap write is surfaced and sheet stays open (#2265)',
        (tester) async {
      if (Hive.isBoxOpen(HiveBoxNames.settings)) {
        await tester.runAsync(() => Hive.box(HiveBoxNames.settings).close());
      }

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
      expect(Hive.isBoxOpen(HiveBoxNames.settings), isFalse);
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
        // The handler awaits a real Hive put: pump and run the real
        // event loop until the write lands and the sheet closes.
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
        // Sheet closed: its options are gone.
        expect(find.text('90 minutes'), findsNothing);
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

    testWidgets(
        'failing bottom-sheet option write is surfaced and keeps the sheet open (#1630)',
        (tester) async {
      fakeRepo.failUpdateSettings = true;
      addTearDown(() => fakeRepo.failUpdateSettings = false);

      await pumpWithSettings(
        tester,
        initialSettings: SettingsBox(sessionDurationMinutes: 45),
      );

      await scrollToWidget(tester, find.text('Session Duration'));
      await tester.tap(find.text('Session Duration'));
      await tester.pumpAndSettle();
      expect(find.text('90 minutes'), findsOneWidget);

      await tester.tap(find.text('90 minutes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Something went wrong'), findsOneWidget);
      // The sheet stayed open instead of closing as if saved...
      expect(find.text('90 minutes'), findsOneWidget);
      // ...and nothing was persisted.
      expect(fakeRepo.settings.sessionDurationMinutes, 45);
    });

    testWidgets(
        'a failed model write keeps the router provider and the tile on the persisted model (#1606)',
        (tester) async {
      HttpOverrides.global = FakeSettingsHttpOverride(
        responseStatusCode: 200,
        responseBody: jsonEncode({
          'data': [
            {
              'id': 'anthropic/claude-3',
              'name': 'Claude 3',
              'providers': {
                'anthropic': {'id': 'anthropic'},
              },
            },
          ],
        }),
      );
      addTearDown(() => HttpOverrides.global = null);
      fakeRepo.failUpdateSettings = true;
      addTearDown(() => fakeRepo.failUpdateSettings = false);

      await pumpWithSettings(
        tester,
        apiKey: 'sk-test-key',
        selectedModel: 'openai/gpt-4',
        initialSettings: SettingsBox(selectedModel: 'openai/gpt-4'),
      );

      await scrollToWidget(tester, find.text('AI Model'));
      expect(find.text('Gpt 4'), findsOneWidget);

      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Claude 3'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Something went wrong'), findsOneWidget);
      // The sheet stays open: the candidate is still listed...
      expect(find.text('Claude 3'), findsOneWidget);
      // ...the persisted model did not move...
      expect(fakeRepo.settings.selectedModel, 'openai/gpt-4');
      // ...and the router model did not diverge from it.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      expect(container.read(selectedModelProvider), 'openai/gpt-4');
    });
  });
}
