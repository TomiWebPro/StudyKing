import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show selectedModelProvider;
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';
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
        'failing daily-cap write is surfaced and the sheet stays open',
        (tester) async {
      fakeRepo.failUpdateSettings = true;
      addTearDown(() => fakeRepo.failUpdateSettings = false);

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
      expect(fakeRepo.settings.dailyCapMinutes, 0);
    });

    testWidgets(
        'daily-cap selection persists through the controller and closes the sheet',
        (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox());

      await scrollToWidget(tester, find.text('Daily Study Cap'));
      await tester.tap(find.text('Daily Study Cap'));
      await tester.pumpAndSettle();
      expect(find.text('90 minutes'), findsOneWidget);

      await tester.tap(find.text('30 minutes').last);
      await tester.pumpAndSettle();

      expect(fakeRepo.settings.dailyCapMinutes, 30);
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
      expect(find.text('1 day'), findsOneWidget);
    });

    testWidgets('failing SR config write is surfaced and keeps the sheet open',
        (tester) async {
      fakeRepo.failUpdateSettings = true;
      addTearDown(() => fakeRepo.failUpdateSettings = false);

      await pumpWithSettings(tester, initialSettings: SettingsBox());

      await scrollToWidget(tester, find.text('Min interval'));
      await tester.tap(find.text('Min interval'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('2 days').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Something went wrong'), findsOneWidget);
      // Sheet did not close as if saved.
      expect(find.text('2 days'), findsOneWidget);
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
