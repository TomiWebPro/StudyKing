import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/services/auto_backup_settings.dart';

import 'settings_screen_test_helpers.dart';

void main() {
  late Directory hiveDir;
  late Box box;

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('settings_auto_backup_');
    Hive.init(hiveDir.path);
    box = await Hive.openBox(HiveBoxNames.settings);
  });

  tearDown(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  Future<void> openAutoBackupSheet(WidgetTester tester) async {
    await pumpWithSettings(tester);
    await scrollToWidget(tester, find.text('Automatic Backup'));
    await tester.tap(find.text('Automatic Backup'));
    await tester.pumpAndSettle();
  }

  Finder option(String label) => find.descendant(
        of: find.byType(BottomSheet),
        matching: find.widgetWithText(ListTile, label),
      );

  testWidgets('the sheet offers every interval, never selected by default',
      (tester) async {
    fakeRepo.settings = SettingsBox();
    await openAutoBackupSheet(tester);

    expect(find.text('Back Up Now'), findsOneWidget);
    expect(tester.widget<ListTile>(option('Never')).selected, isTrue);
    expect(tester.widget<ListTile>(option('Daily')).selected, isFalse);
    expect(tester.widget<ListTile>(option('Weekly')).selected, isFalse);
  });

  testWidgets('selecting the daily interval saves it and closes the sheet',
      (tester) async {
    fakeRepo.settings = SettingsBox();
    addTearDown(() => fakeRepo.settings = SettingsBox());
    await openAutoBackupSheet(tester);
    expect(fakeRepo.settings.autoBackupIntervalDays, 0);

    await tester.tap(option('Daily'));
    await tester.pumpAndSettle();

    expect(fakeRepo.settings.autoBackupIntervalDays, 1);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets(
    'auto-backup dialog opens with malformed persisted values (#1488)',
    (tester) async {
      await tester.runAsync(() async {
        await box.putAll({
          AutoBackupSettings.intervalDaysKey: 7.0,
          AutoBackupSettings.lastBackupDateKey: 'x',
          AutoBackupSettings.lastBackupPathKey: 42,
        });
      });

      await openAutoBackupSheet(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('Back Up Now'), findsOneWidget);
      // A malformed date and a non-string path hide their rows instead of
      // making the whole sheet fail to open.
      expect(find.textContaining('Last backup'), findsNothing);
      expect(find.text('Share last backup'), findsNothing);
    },
  );

  testWidgets(
    'a missing backup file offers no share instead of throwing (#1116, #1488)',
    (tester) async {
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        if (call.method == 'getApplicationDocumentsDirectory') {
          return hiveDir.path;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });
      await tester.runAsync(() async {
        await box.putAll({
          AutoBackupSettings.lastBackupDateKey:
              DateTime.utc(2026, 12, 15).toIso8601String(),
          AutoBackupSettings.lastBackupPathKey:
              '/nonexistent/studyking_backup.skbak',
        });
      });

      await openAutoBackupSheet(tester);

      // The stored absolute path is never trusted: only a file that exists
      // inside the app documents directory is offered for sharing, so a
      // missing file hides the action instead of failing on tap.
      expect(find.textContaining('Last backup'), findsOneWidget);
      expect(find.text('Share last backup'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a successful backup persists its date and path', (tester) async {
    fakeRepo.auxiliaryValues.clear();
    final backupService = FakeDataBackupService();
    await pumpWithSettings(tester, backupService: backupService);
    await scrollToWidget(tester, find.text('Automatic Backup'));
    await tester.tap(find.text('Automatic Backup'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Back Up Now'));
    await tester.pumpAndSettle();

    expect(backupService.exportAllDataCalled, isTrue);
    expect(fakeRepo.auxiliaryValues['lastAutoBackupPath'], '/tmp/test_backup.skbak');
    expect(fakeRepo.auxiliaryValues['lastAutoBackupDate'], isNotNull);
  });

  testWidgets('a failing metadata write does not fail the backup itself',
      (tester) async {
    fakeRepo.auxiliaryValues.clear();
    fakeRepo.failAuxiliaryWrite = true;
    addTearDown(() => fakeRepo.failAuxiliaryWrite = false);
    final backupService = FakeDataBackupService();
    await pumpWithSettings(tester, backupService: backupService);
    await scrollToWidget(tester, find.text('Automatic Backup'));
    await tester.tap(find.text('Automatic Backup'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Back Up Now'));
    await tester.pumpAndSettle();

    expect(backupService.exportAllDataCalled, isTrue);
    expect(fakeRepo.auxiliaryValues['lastAutoBackupPath'], isNull);
  });

  testWidgets('a failing interval write keeps the sheet open and reports it',
      (tester) async {
    fakeRepo.failUpdateSettings = true;
    addTearDown(() => fakeRepo.failUpdateSettings = false);

    await openAutoBackupSheet(tester);

    await tester.tap(find.text('Weekly'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Something went wrong'), findsOneWidget);
    // Sheet stayed open instead of pretending the interval was saved.
    expect(find.text('Weekly'), findsOneWidget);
  });
}
