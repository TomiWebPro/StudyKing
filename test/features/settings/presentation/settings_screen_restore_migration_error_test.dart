import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'settings_screen_test_helpers.dart';

/// Restore fake whose writes succeed but whose follow-up legacy session
/// migration fails, as a v1 backup restore on a busy database can.
class _MigrationFailingBackupService extends FakeDataBackupService {
  bool applyRestoreCalled = false;

  @override
  Future<Result<Map<String, List<Map<String, dynamic>>>>> restoreData(
    String filePath, {
    String? encryptionPassword,
  }) async =>
      Result.success({
        HiveBoxNames.settings: [
          {
            'themeMode': 0,
            'fontSize': 16.0,
            '_backupKey': 'settings',
          },
        ],
      });

  @override
  Future<Result<RestoreOutcome>> applyRestore(
    Map<String, List<Map<String, dynamic>>> data, {
    required bool merge,
    required Object? Function(String, Map<String, dynamic>) deserialize,
    ({String previousId, String currentId})? studentIdRemap,
  }) async {
    applyRestoreCalled = true;
    return Result.success(const RestoreOutcome(
      appliedBoxes: 1,
      appliedRecords: 1,
      skippedRecords: 0,
      migrationError: 'Simulated session migration failure',
    ));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pickerChannel = MethodChannel(
    'miguelruivo.flutter.plugins.filepicker',
    StandardMethodCodec(),
  );
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('settings_restore_migration_');
    Hive.init(tempDir.path);
    // The import flow only keeps boxes that are already open.
    await Hive.openBox<dynamic>(HiveBoxNames.settings);
  });

  tearDownAll(() async {
    await Hive.close();
    await Hive.deleteFromDisk();
    await tempDir.delete(recursive: true);
  });

  Future<void> startImport(WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pickerChannel,
      (call) => call.method == 'custom'
          ? Future.value([
              {'name': 'backup.skbak', 'path': '/tmp/backup.skbak', 'size': 1},
            ])
          : null,
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(pickerChannel, null));

    await scrollToWidget(tester, find.widgetWithText(ListTile, 'Import Backup'));
    await tester.tap(find.widgetWithText(ListTile, 'Import Backup'));
    await tester.pumpAndSettle();

    // Selective restore dialog: keep every box selected.
    await tester.tap(find.widgetWithText(FilledButton, 'Import Backup'));
    await tester.pumpAndSettle();

    // Restore strategy dialog.
    await tester.tap(find.text('Overwrite all'));
    await tester.pumpAndSettle();
  }

  setUp(() {
    fakeRepo.settings = SettingsBox(themeMode: 0, fontSize: 16.0);
    fakeRepo.getSettingsCalls = 0;
  });

  testWidgets(
      'a restore whose session migration fails still invalidates the '
      'settings providers and reports partial success', (tester) async {
    final backup = _MigrationFailingBackupService();
    await pumpWithSettings(
      tester,
      backupService: backup,
      studentIdService: ReadyStudentIdService(),
    );
    final callsBefore = fakeRepo.getSettingsCalls;

    await startImport(tester);

    expect(backup.applyRestoreCalled, isTrue);
    // Invalidation re-loads the settings through a fresh controller.
    expect(fakeRepo.getSettingsCalls, greaterThan(callsBefore),
        reason: 'the restored data must be visible despite the migration '
            'failure, so the providers are invalidated anyway');
    expect(
      find.textContaining('Data restored, but legacy sessions could not '
          'be migrated'),
      findsOneWidget,
      reason: 'a successfully applied restore must not be reported as a '
          'failed import',
    );
    expect(find.text('Data restored successfully'), findsNothing,
        reason: 'the migration failure must not be hidden behind a clean '
            'success dialog');
  });
}
