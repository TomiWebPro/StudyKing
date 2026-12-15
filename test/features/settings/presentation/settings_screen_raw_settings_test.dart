import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/shared_providers.dart'
    show SettingsController, settingsProvider;
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';
import 'settings_screen_test_helpers.dart';

/// Regression tests for the raw settings-box values edited from the
/// settings screen (daily cap, SR config, auto-backup interval):
/// writes go through the settings repository, are awaited, surface
/// failures without closing the sheet, and never invalidate
/// settingsProvider (#1143/#1144/#1558).
void main() {
  setUp(() {
    fakeRepo.settings = SettingsBox(
      themeMode: ThemeMode.dark.index,
      fontSize: 22.0,
    );
    fakeRepo.rawValues.clear();
    fakeRepo.failSetRawValue = false;
    fakeRepo.failUpdateSettings = false;
    fakeRepo.fontSizeUpdateCount = 0;
    fakeRepo.setRawCallCount = 0;
  });

  SettingsController notifierOf(WidgetTester tester) {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
    );
    return container.read(settingsProvider.notifier);
  }

  SettingsBox settingsOf(WidgetTester tester) {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
    );
    return container.read(settingsProvider);
  }

  testWidgets('SR min interval write persists via repository without resetting settings', (tester) async {
    await pumpWithSettings(tester);
    final notifierBefore = notifierOf(tester);

    await scrollToWidget(tester, find.text('Min interval'));
    await tester.tap(find.text('Min interval'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('3 Days'));
    await tester.pumpAndSettle();

    expect(fakeRepo.rawValues[SrConfig.keyMinIntervalDays], 3);
    expect(find.text('3 Days'), findsWidgets);
    // No invalidation: the same controller instance survives, so theme /
    // font size never flash back to SettingsBox defaults (#1144).
    expect(identical(notifierOf(tester), notifierBefore), isTrue);
    expect(settingsOf(tester).fontSize, 22.0);
    expect(settingsOf(tester).themeModeEnum, ThemeMode.dark);
  });

  testWidgets('failed SR write shows an error and keeps the sheet open', (tester) async {
    fakeRepo.failSetRawValue = true;
    await pumpWithSettings(tester);

    await scrollToWidget(tester, find.text('Min interval'));
    await tester.tap(find.text('Min interval'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('3 Days'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Something went wrong'), findsOneWidget);
    // Sheet stayed open and nothing was persisted.
    expect(find.text('30 Days'), findsOneWidget);
    expect(fakeRepo.rawValues.containsKey(SrConfig.keyMinIntervalDays), isFalse);
  });

  testWidgets('daily cap write persists via repository and updates the tile label', (tester) async {
    await pumpWithSettings(tester);
    final notifierBefore = notifierOf(tester);

    await scrollToWidget(tester, find.text('Daily Study Cap'));
    await tester.tap(find.text('Daily Study Cap'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('60 minutes').last);
    await tester.pumpAndSettle();

    expect(fakeRepo.rawValues['dailyCapMinutes'], 60);
    expect(settingsOf(tester).fontSize, 22.0);
    expect(identical(notifierOf(tester), notifierBefore), isTrue);
    await scrollToWidget(tester, find.text('Daily Study Cap'));
    expect(find.text('60 minutes'), findsWidgets);
  });

  testWidgets('failed daily cap write shows an error and keeps the sheet open', (tester) async {
    fakeRepo.failSetRawValue = true;
    await pumpWithSettings(tester);

    await scrollToWidget(tester, find.text('Daily Study Cap'));
    await tester.tap(find.text('Daily Study Cap'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('60 minutes').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Something went wrong'), findsOneWidget);
    expect(find.text('120 minutes'), findsOneWidget);
    expect(fakeRepo.rawValues.containsKey('dailyCapMinutes'), isFalse);
  });

  testWidgets('auto-backup interval write persists via repository', (tester) async {
    await pumpWithSettings(tester);

    await scrollToWidget(tester, find.text('Automatic Backup'));
    await tester.tap(find.text('Automatic Backup'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Daily'));
    await tester.pumpAndSettle();

    expect(fakeRepo.rawValues['autoBackupIntervalDays'], 1);
    expect(settingsOf(tester).fontSize, 22.0);
  });

  testWidgets('malformed last auto-backup date renders a fallback instead of throwing', (tester) async {
    fakeRepo.rawValues['lastAutoBackupDate'] = 'not-a-date';
    fakeRepo.rawValues['lastAutoBackupPath'] = '/tmp/backup.skbak';
    await pumpWithSettings(tester);

    await scrollToWidget(tester, find.text('Automatic Backup'));
    await tester.tap(find.text('Automatic Backup'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Last backup'), findsNothing);
    expect(find.text('Never'), findsOneWidget);
    expect(find.text('Daily'), findsOneWidget);
  });

  testWidgets('valid last auto-backup date is formatted in the sheet', (tester) async {
    fakeRepo.rawValues['lastAutoBackupDate'] = '2026-01-15T10:00:00.000';
    fakeRepo.rawValues['lastAutoBackupPath'] = '/tmp/backup.skbak';
    await pumpWithSettings(tester);

    await scrollToWidget(tester, find.text('Automatic Backup'));
    await tester.tap(find.text('Automatic Backup'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Last backup: 1/15/2026'), findsOneWidget);
  });
}
