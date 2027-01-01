import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'settings_screen_test_helpers.dart';

/// Returns one backup record for the (open) settings box so the import flow
/// reaches the selective-restore dialog.
class _SelectiveRestoreBackupService extends FakeDataBackupService {
  @override
  Future<Result<Map<String, List<Map<String, dynamic>>>>> restoreData(
    String filePath, {
    String? encryptionPassword,
  }) async =>
      Result.success({
        HiveBoxNames.settings: [
          {'themeMode': 2},
        ],
      });
}

void main() {
  setUp(() {
    fakeRepo.auxiliaryValues.clear();
    fakeRepo.settings = SettingsBox(
      themeMode: 0,
      fontSize: 16.0,
      totalSessionCount: 5,
      totalStudyTimeMs: 3600000,
      totalQuestions: 100,
    );
  });

  group('SettingsScreen - Dialogs', () {
    testWidgets('tapping theme tile opens theme dialog', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(themeMode: 0));

      await tester.tap(find.text('Theme'));
      await tester.pumpAndSettle();

      expect(find.text('Light'), findsOneWidget);
      expect(find.text('Dark'), findsOneWidget);
    });

    testWidgets('can select dark theme from dialog', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(themeMode: 0));

      await tester.tap(find.text('Theme'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Dark').last);
      await tester.pumpAndSettle();

      expect(find.text('Dark'), findsWidgets);
    });

    testWidgets('can select system theme from dialog', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(themeMode: 0));

      await tester.tap(find.text('Theme'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('System').last);
      await tester.pumpAndSettle();

      expect(find.text('System'), findsWidgets);
    });

    testWidgets('theme options stay reachable on a short viewport at 2x text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpWithSettings(tester, initialSettings: SettingsBox(themeMode: 0));

      // A short landscape phone: the sheet is capped at 9/16 of the viewport,
      // so the options must scroll instead of overflowing (#2712).
      tester.view.physicalSize = const Size(800, 360);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pump();

      await scrollToWidget(tester, find.text('Theme'));
      await tester.tap(find.text('Theme'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      final sheetScrollable = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      );
      for (final label in ['Light', 'Dark', 'System']) {
        await tester.scrollUntilVisible(
          find.text(label).last,
          50,
          scrollable: sheetScrollable,
        );
        expect(find.text(label).last.hitTestable(), findsOneWidget);
      }
    });

    testWidgets('tapping font size tile opens font size dialog', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(fontSize: 16.0));

      await tester.tap(find.text('Font Size'));
      await tester.pumpAndSettle();

      expect(find.text('Font Size'), findsWidgets);
      expect(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Slider),
      ), findsOneWidget);
    });

    testWidgets('tapping session duration opens duration dialog', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(sessionDurationMinutes: 30));

      await scrollToWidget(tester, find.text('Session Duration'));
      await tester.tap(find.text('Session Duration'));
      await tester.pumpAndSettle();

      expect(find.text('15 minutes'), findsOneWidget);
      expect(find.text('30 minutes'), findsWidgets);
      expect(find.text('45 minutes'), findsOneWidget);
      expect(find.text('60 minutes'), findsOneWidget);
      expect(find.text('90 minutes'), findsOneWidget);
    });

    testWidgets('tapping analytics shows analytics sheet', (tester) async {
      await pumpWithSettings(tester, readStudyTotals: () async =>
          (sessions: 5, questions: 100, time: Duration.zero));

      await scrollToWidget(tester, find.text('Total Study Sessions'));
      await tester.tap(find.text('Total Study Sessions'));
      await tester.pumpAndSettle();

      expect(find.text('Sessions'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('Questions'), findsOneWidget);
      expect(find.text('100'), findsOneWidget);
    });

    testWidgets('tapping about shows about dialog', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.widgetWithText(ListTile, 'About StudyKing'));
      await tester.tap(find.widgetWithText(ListTile, 'About StudyKing'));
      await tester.pumpAndSettle();

      expect(find.byType(AboutDialog), findsOneWidget);
      expect(find.text('StudyKing'), findsWidgets);
    });

    testWidgets('tapping sign out shows confirmation dialog', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Sign Out'));
      await tester.tap(find.text('Sign Out').last);
      await tester.pumpAndSettle();

      expect(find.text('Sign Out'), findsWidgets);
      expect(find.text('Are you sure you want to sign out?'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
    });

    testWidgets('cancel sign out closes dialog', (tester) async {
      await pumpWithSettings(tester, apiKey: 'test-key');

      await scrollToWidget(tester, find.text('Sign Out'));
      await tester.tap(find.text('Sign Out').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Cancel'), findsNothing);
    });

    testWidgets('sign out settings-write failure shows error, no success', (tester) async {
      fakeRepo.setFailUpdateSettings(true);
      addTearDown(() => fakeRepo.setFailUpdateSettings(false));
      await pumpWithSettings(tester, apiKey: 'test-key');

      await scrollToWidget(tester, find.text('Sign Out'));
      await tester.tap(find.text('Sign Out').last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Sign Out'));
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Sign out – Done'), findsNothing);
    });

    testWidgets(
        'sign out dialog stops claiming study data is preserved once '
        '"Clear all study data" is checked (#1442)', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Sign Out'));
      await tester.tap(find.text('Sign Out').last);
      await tester.pumpAndSettle();

      // Default: signing out keeps study data.
      expect(find.text('Your study data will be preserved.'), findsOneWidget);
      expect(find.text('Removes all subjects, questions, attempts, and progress'),
          findsOneWidget);

      // Checking "Clear all study data" must drop the preserve claim and
      // show the removal warning instead.
      await tester.tap(find.text('Clear all study data'));
      await tester.pumpAndSettle();

      expect(find.text('Your study data will be preserved.'), findsNothing);
      expect(find.text('Removes all subjects, questions, attempts, and progress'),
          findsNWidgets(2));

      // Unchecking restores the preserve row.
      await tester.tap(find.text('Clear all study data'));
      await tester.pumpAndSettle();

      expect(find.text('Your study data will be preserved.'), findsOneWidget);
    });

    testWidgets('tapping timeout shows timeout dialog with slider', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(requestTimeoutSeconds: 120));

      await scrollToWidget(tester, find.text('Request Timeout'));
      await tester.tap(find.text('Request Timeout'));
      await tester.pumpAndSettle();

      expect(find.text('Request Timeout'), findsWidgets);
      expect(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Slider),
      ), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
    });

    testWidgets('timeout dialog cancel button closes dialog', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(requestTimeoutSeconds: 120));

      await scrollToWidget(tester, find.text('Request Timeout'));
      await tester.tap(find.text('Request Timeout'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Save'), findsNothing);
    });

    testWidgets('timeout dialog has slider that can be adjusted', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(requestTimeoutSeconds: 120));

      await scrollToWidget(tester, find.text('Request Timeout'));
      await tester.tap(find.text('Request Timeout'));
      await tester.pumpAndSettle();

      final slider = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Slider),
      );
      expect(slider, findsOneWidget);

      final saveButton = find.widgetWithText(FilledButton, 'Save');
      expect(saveButton, findsOneWidget);
    });

    testWidgets(
        'out-of-range stored timeout is shown as-is with a warning and Save disabled (#2705)',
        (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(requestTimeoutSeconds: 600));

      await scrollToWidget(tester, find.text('Request Timeout'));
      await tester.tap(find.text('Request Timeout'));
      await tester.pumpAndSettle();

      // The real stored value is displayed, never the slider clamp.
      expect(find.text('600 seconds'), findsWidgets);
      expect(find.textContaining('outside the supported'), findsOneWidget);

      final saveButton = find.widgetWithText(FilledButton, 'Save');
      expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);

      // The slider itself stays within its own range.
      final slider = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Slider),
      );
      expect(tester.widget<Slider>(slider).value, 300);

      // Moving the slider is an explicit choice and re-enables Save.
      await tester.drag(slider, const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
    });

    testWidgets('opens min interval dialog with correct options', (tester) async {
      await pumpWithSettings(tester);
      await scrollToWidget(tester, find.text('Min interval'));

      await tester.tap(find.text('Min interval'));
      await tester.pumpAndSettle();

      expect(find.text('1 day'), findsWidgets);
      expect(find.text('2 days'), findsOneWidget);
      expect(find.text('3 days'), findsOneWidget);
      expect(find.text('5 days'), findsOneWidget);
    });

    testWidgets('selecting min interval option closes dialog', (tester) async {
      await pumpWithSettings(tester);
      await scrollToWidget(tester, find.text('Min interval'));

      await tester.tap(find.text('Min interval'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('3 days').last);
      await tester.pumpAndSettle();

      expect(find.text('Min interval'), findsOneWidget);
    });

    testWidgets('opens max interval dialog with correct options', (tester) async {
      await pumpWithSettings(tester);
      await scrollToWidget(tester, find.text('Max interval'));

      await tester.tap(find.text('Max interval'));
      await tester.pumpAndSettle();

      expect(find.text('30 days'), findsOneWidget);
      expect(find.text('60 days'), findsOneWidget);
      expect(find.text('90 days'), findsOneWidget);
      expect(find.text('180 days'), findsOneWidget);
      expect(find.text('365 days'), findsWidgets);
    });

    testWidgets('selecting max interval option closes dialog', (tester) async {
      await pumpWithSettings(tester);
      await scrollToWidget(tester, find.text('Max interval'));

      await tester.tap(find.text('Max interval'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('90 days').last);
      await tester.pumpAndSettle();

      expect(find.text('Max interval'), findsOneWidget);
    });

    testWidgets('opens daily review limit dialog with correct options', (tester) async {
      await pumpWithSettings(tester);
      await scrollToWidget(tester, find.text('Daily review limit'));

      await tester.tap(find.text('Daily review limit'));
      await tester.pumpAndSettle();

      expect(find.text('No limit'), findsWidgets);
      expect(find.text('Questions: 5'), findsOneWidget);
      expect(find.text('Questions: 10'), findsOneWidget);
      expect(find.text('Questions: 15'), findsOneWidget);
      expect(find.text('Questions: 20'), findsOneWidget);
      expect(find.text('Questions: 30'), findsOneWidget);
      expect(find.text('Questions: 50'), findsOneWidget);
    });

    testWidgets('selecting daily review limit option closes dialog', (tester) async {
      await pumpWithSettings(tester);
      await scrollToWidget(tester, find.text('Daily review limit'));

      await tester.tap(find.text('Daily review limit'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Questions: 10'));
      await tester.pumpAndSettle();

      expect(find.text('Daily review limit'), findsOneWidget);
    });

    testWidgets('tapping daily study cap opens bottom sheet', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Daily Study Cap'));
      await tester.tap(find.text('Daily Study Cap'));
      await tester.pumpAndSettle();

      expect(find.text('No limit'), findsWidgets);
      expect(find.text('30 minutes'), findsWidgets);
      expect(find.text('60 minutes'), findsWidgets);
    });

    testWidgets('daily cap dialog shows cap options', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Daily Study Cap'));
      await tester.tap(find.text('Daily Study Cap'));
      await tester.pumpAndSettle();

      expect(find.text('No limit'), findsWidgets);
      expect(find.text('30 minutes'), findsWidgets);
      expect(find.text('60 minutes'), findsWidgets);
      expect(find.text('90 minutes'), findsOneWidget);
      expect(find.text('120 minutes'), findsOneWidget);
      expect(find.text('180 minutes'), findsOneWidget);
      expect(find.text('240 minutes'), findsOneWidget);
    });

    testWidgets('selecting daily cap closes dialog', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Daily Study Cap'));
      await tester.tap(find.text('Daily Study Cap'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('No limit').last);
      await tester.pumpAndSettle();

      expect(find.text('Daily Study Cap'), findsOneWidget);
    });

    testWidgets('tapping Export Backup opens dialog with explicit actions', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.widgetWithText(ListTile, 'Export Backup'));
      await tester.tap(find.widgetWithText(ListTile, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Include sensitive data'), findsOneWidget);
      expect(find.text('Export Backup'), findsWidgets);
    });

    testWidgets('Cancel button closes the export dialog', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.widgetWithText(ListTile, 'Export Backup'));
      await tester.tap(find.widgetWithText(ListTile, 'Export Backup'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Include sensitive data'), findsNothing);
    });

    testWidgets('primary Export Backup button shows the export summary dialog', (tester) async {
      await pumpWithSettings(tester, backupService: FakeDataBackupService());

      await scrollToWidget(tester, find.widgetWithText(ListTile, 'Export Backup'));
      await tester.tap(find.widgetWithText(ListTile, 'Export Backup'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(find.text('Export Backup'), findsWidgets);
      expect(find.textContaining('Sensitive data will be excluded'), findsOneWidget);
    });

    testWidgets('about dialog shows app information', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.widgetWithText(ListTile, 'About StudyKing'));
      await tester.tap(find.widgetWithText(ListTile, 'About StudyKing'));
      await tester.pumpAndSettle();

      final aboutDialog = find.byType(AboutDialog);
      expect(aboutDialog, findsOneWidget);
      expect(find.text('StudyKing'), findsWidgets);
      // #1877: package info is unavailable in tests, so the dialog must
      // show the neutral label instead of the fabricated hardcoded version.
      expect(
        find.descendant(of: aboutDialog, matching: find.text('Version unavailable')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: aboutDialog, matching: find.text('v1.0.0')),
        findsNothing,
      );
    });

    testWidgets('include sensitive data action shows the sensitive data warning dialog', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.widgetWithText(ListTile, 'Export Backup'));
      await tester.tap(find.widgetWithText(ListTile, 'Export Backup'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'Include sensitive data'));
      await tester.pumpAndSettle();

      expect(find.text('Export Backup'), findsWidgets);
      expect(find.textContaining('contains sensitive data'), findsWidgets);
    });

    testWidgets('OK button on API key dialog navigates to api config', (tester) async {
      await pumpWithSettings(tester, apiKey: '', selectedModel: '');

      await scrollToWidget(tester, find.text('AI Model'));
      await tester.tap(find.text('AI Model'));
      await tester.pumpAndSettle();

      expect(find.text('OK'), findsOneWidget);

      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.text('API Key Required'), findsNothing);
    });

    testWidgets('font size dialog clamps a restored size above the slider range', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(fontSize: 32.0));

      await tester.tap(find.text('Font Size'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final slider = tester.widget<Slider>(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Slider),
      ));
      expect(slider.value, 30.0);
      expect(slider.min, 10.0);
      expect(slider.max, 30.0);
    });

    testWidgets('failed accessibility switch write surfaces an error and keeps the old value', (tester) async {
      fakeRepo.failUpdateSettings = true;
      addTearDown(() => fakeRepo.failUpdateSettings = false);
      await pumpWithSettings(tester, initialSettings: SettingsBox(boldText: false));

      final switchTile = find.widgetWithText(SwitchListTile, 'Bold Text');
      await tester.tap(switchTile);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(fakeRepo.settings.boldText, isFalse);
      expect(tester.widget<SwitchListTile>(switchTile).value, isFalse);
    });

    testWidgets('failed theme write surfaces an error and keeps the theme sheet open', (tester) async {
      fakeRepo.failUpdateSettings = true;
      addTearDown(() => fakeRepo.failUpdateSettings = false);
      await pumpWithSettings(tester, initialSettings: SettingsBox(themeMode: 0));

      await tester.tap(find.text('Theme'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Light'), findsOneWidget);
      expect(fakeRepo.settings.themeMode, 0);
    });

    testWidgets('sign-out does not report success when clearing settings fails', (tester) async {
      fakeRepo.failUpdateSettings = true;
      addTearDown(() => fakeRepo.failUpdateSettings = false);
      final secureApiKeyService = FakeSecureApiKeyService();
      await pumpWithSettings(
        tester,
        initialSettings: SettingsBox(apiKey: 'test-key', selectedModel: 'test-model'),
        secureApiKeyService: secureApiKeyService,
      );

      await scrollToWidget(tester, find.text('Sign Out'));
      await tester.tap(find.text('Sign Out').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign Out'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(secureApiKeyService.clearAllCalled, isTrue);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Sign out – Done'), findsNothing);
      expect(fakeRepo.settings.selectedModel, 'test-model');
    });

    testWidgets('sign-out dialog scrolls without overflow at 2x text on a narrow viewport', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(buildSettingsScreen(initialSettings: SettingsBox(fontSize: 16.0)));
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(
        find.text('Sign Out'),
        find.byType(Scrollable).first,
        const Offset(0, -1000),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign Out').last);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final dialogs = find.byType(AlertDialog);
      expect(dialogs, findsOneWidget);
      expect(tester.widget<AlertDialog>(dialogs).scrollable, isTrue);

      await tester.ensureVisible(find.text('Clear all study data'));
      await tester.pumpAndSettle();
      expect(find.text('Clear all study data'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('export backup dialog scrolls and keeps actions in landscape at 2x text', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(640, 360);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(buildSettingsScreen(initialSettings: SettingsBox(fontSize: 16.0)));
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(
        find.widgetWithText(ListTile, 'Export Backup'),
        find.byType(Scrollable).first,
        // Less than the window shows, or the row is jumped over.
        const Offset(0, -300),
        maxIteration: 200,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final dialogs = find.byType(AlertDialog);
      expect(dialogs, findsOneWidget);
      expect(tester.widget<AlertDialog>(dialogs).scrollable, isTrue);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Include sensitive data'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Export Backup'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // Real Hive/file IO inside testWidgets must go through
    // tester.runAsync: the fake-async zone never completes real IO
    // futures. Points the documents directory at a temp dir so the
    // auto-backup sheet can resolve trusted paths.
    Future<(Directory, Future<void> Function())> setUpDocsDir(WidgetTester tester) async {
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('sk1523_settings_'),
      ))!;
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        if (call.method == 'getApplicationDocumentsDirectory') {
          return dir.path;
        }
        return null;
      });
      // Make SharePlus fail so the share error paths are exercised.
      const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(shareChannel, (MethodCall call) async {
        throw PlatformException(code: 'unavailable', message: 'no share sheet');
      });
      Future<void> cleanup() async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(shareChannel, null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        await tester.runAsync(() async {
          await Hive.close();
          if (await dir.exists()) await dir.delete(recursive: true);
        });
      }
      return (dir, cleanup);
    }

    Future<Box<dynamic>> openSettingsBox(WidgetTester tester, Directory dir) async {
      return (await tester.runAsync(() async {
        Hive.init(dir.path);
        return Hive.openBox<dynamic>(HiveBoxNames.settings);
      }))!;
    }

    testWidgets('auto-backup dialog tolerates wrong-typed restored values (#1116, #1118)', (tester) async {
      final (dir, cleanup) = await setUpDocsDir(tester);
      final box = await openSettingsBox(tester, dir);
      await tester.runAsync(() => box.putAll({
            'autoBackupIntervalDays': 'weekly',
            'lastAutoBackupDate': 42,
            'lastAutoBackupPath': '/etc/passwd',
          }));

      await pumpWithSettings(tester);
      await scrollToWidget(tester, find.widgetWithText(ListTile, 'Automatic Backup'));
      await tester.tap(find.widgetWithText(ListTile, 'Automatic Backup'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ListTile, 'Daily'), findsOneWidget);
      expect(find.text('Share last backup'), findsNothing);
      expect(find.textContaining('Last backup'), findsNothing);
      expect(tester.takeException(), isNull);
      await cleanup();
    });

    testWidgets('auto-backup dialog shares only a documents-dir file and survives share failure (#1116)', (tester) async {
      final (dir, cleanup) = await setUpDocsDir(tester);
      await tester.runAsync(
        () => File('${dir.path}/passwd').writeAsString('fake-backup'),
      );
      final box = await openSettingsBox(tester, dir);
      await tester.runAsync(() => box.putAll({
            'autoBackupIntervalDays': 7,
            'lastAutoBackupDate': '2026-01-15T10:00:00.000',
            'lastAutoBackupPath': '/foreign-device/passwd',
          }));

      await pumpWithSettings(tester);
      await scrollToWidget(tester, find.widgetWithText(ListTile, 'Automatic Backup'));
      await tester.tap(find.widgetWithText(ListTile, 'Automatic Backup'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Last backup:'), findsOneWidget);
      expect(find.text('Share last backup'), findsOneWidget);

      // The handler does real file IO (XFile.length) before sharing, which
      // never completes in the fake-async zone: drive it in the real zone.
      await tester.runAsync(() async {
        await tester.tap(find.text('Share last backup'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await cleanup();
    });

    testWidgets('backup-completed share action failure is caught (#1116)', (tester) async {
      final (dir, _) = await setUpDocsDir(tester);
      await openSettingsBox(tester, dir);

      await pumpWithSettings(tester, backupService: FakeDataBackupService());
      await scrollToWidget(tester, find.widgetWithText(ListTile, 'Automatic Backup'));
      await tester.tap(find.widgetWithText(ListTile, 'Automatic Backup'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Back Up Now'));
      // The handler writes to a real Hive box: wait in the real zone for
      // the IO to finish and the snackbar to appear.
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(deadline) &&
            find.text('Backup completed automatically').evaluate().isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await tester.pumpAndSettle();

      expect(find.text('Backup completed automatically'), findsOneWidget);
      await tester.tap(find.text('Share'));
      // Bounded pumps instead of pumpAndSettle: mixing runAsync above
      // with the snackbar ticker can keep pumpAndSettle busy forever.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(tester.takeException(), isNull);
      // No cleanup(): Hive.close() via runAsync after the snackbar
      // interaction deadlocks against fake-async timers. This is the
      // last test in the file; the temp dir/Hive state die with it.
    });
  });

  group('SettingsScreen - mentor check-in frequency (#317)', () {
    setUpAll(() async {
      // Fresh throwaway storage per run. The box is deliberately left open:
      // awaiting deleteFromDisk in tearDownAll did not complete under the
      // widget-test binding and hung the run.
      Hive.init(Directory.systemTemp.createTempSync('sk_settings_widget_').path);
      await Hive.openBox(HiveBoxNames.settings);
    });

    testWidgets('tile opens the cadence sheet with every option',
        (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Mentor check-in frequency'));
      await tester.tap(find.text('Mentor check-in frequency'));
      await tester.pumpAndSettle();

      expect(find.text('Off'), findsOneWidget);
      expect(find.text('Every day'), findsWidgets);
      expect(find.text('Every 3 days'), findsOneWidget);
      expect(find.text('Every 7 days'), findsOneWidget);
      expect(find.text('Every 14 days'), findsOneWidget);
      expect(find.text('Every 30 days'), findsOneWidget);
    });

    testWidgets('selecting a cadence persists it', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Mentor check-in frequency'));
      await tester.tap(find.text('Mentor check-in frequency'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Every 7 days'));
      await tester.pumpAndSettle();

      expect(
        Hive.box(HiveBoxNames.settings).get('mentorCheckinFrequencyDays'),
        7,
      );
    });
  });

  group('SettingsScreen - selective restore dialog (#3511)', () {
    const pickerChannel = MethodChannel(
      'miguelruivo.flutter.plugins.filepicker',
      StandardMethodCodec(),
    );

    setUpAll(() async {
      // The #317 group above normally opens this box already; guard anyway so
      // the group also works when run alone.
      if (!Hive.isBoxOpen(HiveBoxNames.settings)) {
        Hive.init(
          Directory.systemTemp.createTempSync('sk_selective_restore_').path,
        );
        await Hive.openBox(HiveBoxNames.settings);
      }
    });

    Future<void> pumpRestoreDialog(
      WidgetTester tester, {
      required Locale locale,
      double textScale = 1.0,
    }) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(375, 800);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pickerChannel,
        (call) async => call.method == 'custom'
            ? <Map>[
                {'name': 'backup.skbak', 'path': '/tmp/backup.skbak', 'size': 1},
              ]
            : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(pickerChannel, null),
      );

      await tester.pumpWidget(buildSettingsScreen(
        backupService: _SelectiveRestoreBackupService(),
        locale: locale,
        openBackupImport: true,
      ));
      await tester.pumpAndSettle();
      final l10n = await AppLocalizations.delegate.load(locale);
      await tester.tap(find.text(l10n.browseFiles));
      await tester.pumpAndSettle();
    }

    testWidgets('es at 1.0x on a 375dp phone renders both bulk actions '
        'without overflow', (tester) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('es'));
      await pumpRestoreDialog(tester, locale: const Locale('es'));

      expect(tester.takeException(), isNull);
      expect(find.text(l10n.selectAll), findsOneWidget);
      expect(find.text(l10n.deselectAll), findsOneWidget);
    });

    testWidgets('en at 2.0x on a 375dp phone renders both bulk actions '
        'without overflow', (tester) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      await pumpRestoreDialog(
        tester,
        locale: const Locale('en'),
        textScale: 2.0,
      );

      expect(tester.takeException(), isNull);
      expect(find.text(l10n.selectAll), findsOneWidget);
      expect(find.text(l10n.deselectAll), findsOneWidget);
    });
  });
}
