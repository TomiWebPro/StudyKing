import 'package:file_picker/file_picker.dart';
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'settings_screen_test_helpers.dart';

/// File picker stand-in that always returns a backup file path, so the
/// import-backup flow can run without the native picker.
class _FakeFilePickerPlatform extends FilePickerPlatform {
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    bool cancelUploadOnWindowBlur = true,
  }) async {
    return FilePickerResult([
      PlatformFile(name: 'backup.skbak', path: '/tmp/fake_backup.skbak', size: 1),
    ]);
  }
}

/// Backup service stand-in: [restoreData] returns scripted box data and
/// [applyRestore] succeeds without touching Hive, so the test observes the
/// screen's post-restore invalidation behaviour rather than the restore I/O.
class _ScriptedDataBackupService extends DataBackupService {
  Map<String, List<Map<String, dynamic>>> restoredData = {};
  int applyRestoreCalls = 0;

  @override
  Future<Result<Map<String, List<Map<String, dynamic>>>>> restoreData(
    String filePath, {
    String? encryptionPassword,
  }) async {
    return Result.success(restoredData);
  }

  @override
  Future<Result<RestoreOutcome>> applyRestore(
    Map<String, List<Map<String, dynamic>>> data, {
    required bool merge,
    required Object? Function(String, Map<String, dynamic>) deserialize,
    ({String previousId, String currentId})? studentIdRemap,
  }) async {
    applyRestoreCalls++;
    return Result.success(const RestoreOutcome(
      appliedBoxes: 1,
      appliedRecords: 1,
      skippedRecords: 0,
    ));
  }
}

/// The import flow aborts when the current student id cannot be read
/// (#2390, added on master after this test was written); an empty-but-
/// readable id keeps the restore moving without a remap.
class _EmptyStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('');
}

void main() {
  late FilePickerPlatform originalFilePicker;

  setUp(() async {
    fakeRepo.settings = SettingsBox();
    originalFilePicker = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _FakeFilePickerPlatform();
    // The import flow skips boxes that are not open, so open the settings box.
    await Hive.openBox(HiveBoxNames.settings);
  });

  tearDown(() {
    FilePickerPlatform.instance = originalFilePicker;
  });

  testWidgets('restore followed by a prep-budget save keeps restored values',
      (tester) async {
    final prepRepo = FakePrepBudgetRepository()
      ..current = PrepBudget.defaults.copyWith(enabled: true);
    final backupService = _ScriptedDataBackupService()
      ..restoredData = {
        HiveBoxNames.settings: [
          {
            'prepBudgetEnabled': false,
            'prepBudgetCaps': '{"pdfIngestion":55}',
            'prepBudgetQuietHoursStart': 22,
            'prepBudgetQuietHoursEnd': 6,
          },
        ],
      };

    await pumpWithSettings(
      tester,
      backupService: backupService,
      prepBudgetRepository: prepRepo,
      studentIdService: _EmptyStudentIdService(),
    );

    // The restore writes new prep-budget keys into the settings box; the
    // fake repository is that box.
    final restoredBudget = PrepBudget.defaults.copyWith(
      enabled: false,
      caps: const {PrepCategory.lessonPrep: 4242},
      quietHoursStart: 22,
      quietHoursEnd: 6,
    );
    prepRepo.current = restoredBudget;

    // Drive the import-backup flow through its dialogs.
    await scrollToWidget(tester, find.text('Import Backup'));
    await tester.tap(find.text('Import Backup'));
    await tester.pumpAndSettle();

    // Selective restore dialog: every box is selected by default.
    await tester.tap(find.widgetWithText(FilledButton, 'Import Backup'));
    await tester.pumpAndSettle();

    // Restore method dialog.
    await tester.tap(find.widgetWithText(FilledButton, 'Overwrite all'));
    await tester.pumpAndSettle();

    expect(backupService.applyRestoreCalls, 1);

    // Success dialog.
    await tester.tap(find.widgetWithText(FilledButton, 'Close'));
    await tester.pumpAndSettle();

    // Toggle the master switch: the save must carry the restored budget.
    await scrollToWidget(tester, find.text("Prepare while I'm away"));
    final toggle = find.ancestor(
      of: find.text("Prepare while I'm away"),
      matching: find.byType(SwitchListTile),
    );
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(prepRepo.lastSaved, isNotNull);
    expect(prepRepo.lastSaved!.enabled, isTrue);
    expect(prepRepo.lastSaved!.caps, restoredBudget.caps);
    expect(prepRepo.lastSaved!.quietHoursStart, 22);
    expect(prepRepo.lastSaved!.quietHoursEnd, 6);
  });
}
